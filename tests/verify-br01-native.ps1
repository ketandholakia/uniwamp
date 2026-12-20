<#
.SYNOPSIS
Runs UniWamp BR01 verification with full host isolation on a normal,
non-elevated Windows machine and exits nonzero on any mandatory failure.

.DESCRIPTION
Verifies repository identity, creates a unique disposable run directory,
redirects TEMP/TMP/LOCALAPPDATA/UNIWAMP_HOSTS_FILE into it for every child
process, runs build, DUnitX, runner exit-contract self-tests, ConfigHarness,
ProcessHarness and RegTest independently, restores the environment in a finally
block, confirms the system hosts file and the committed distribution manifest
are unchanged, and removes the run directory.
Does not regenerate installer/distribution-manifest.json.
#>
[CmdletBinding()]
param(
  [string]$Root = (Split-Path -Parent $PSScriptRoot),
  [string]$ExpectedOrigin = 'https://github.com/ketandholakia/uniwamp.git',
  [string]$ExpectedBaseline = ''
)

$ErrorActionPreference = 'Stop'

function Normalize-Remote {
  param([string]$Url)
  if ($null -eq $Url) { return '' }
  $value = $Url.Trim()
  if ($value -match '^git@github\.com:(.+)$') {
    $value = 'https://github.com/' + $Matches[1]
  }
  $value = $value -replace '\.git$', ''
  $value = $value.TrimEnd('/')
  return $value.ToLowerInvariant()
}

function Get-FileSha256 {
  param([string]$Path)
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
  return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Invoke-GitQuiet {
  param([string]$RepoRoot, [string[]]$Arguments)
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $output = & git -C $RepoRoot @Arguments 2>&1
    $code = $LASTEXITCODE
  }
  finally {
    $ErrorActionPreference = $previous
  }
  return [pscustomobject]@{ ExitCode = $code; Output = (($output | Out-String).Trim()) }
}

function Assert-RepoIdentity {
  param([string]$RepoRoot, [string]$ExpectedOriginUrl, [string]$Baseline)
  if (-not (Test-Path -LiteralPath $RepoRoot -PathType Container)) {
    throw "Repository root does not exist: $RepoRoot"
  }
  $markers = @(
    'src\build.bat',
    'tests\run-all.ps1',
    'tests\RegTest.dpr',
    'src\tests\UniWampTests.dpr',
    'installer\distribution-manifest.json'
  )
  foreach ($marker in $markers) {
    if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $marker) -PathType Leaf)) {
      throw "Repository marker missing (wrong directory?): $marker"
    }
  }
  if ($null -eq (Get-Command git -ErrorAction SilentlyContinue)) {
    throw 'git is required to verify repository identity.'
  }
  $top = Invoke-GitQuiet -RepoRoot $RepoRoot -Arguments @('rev-parse', '--show-toplevel')
  if ($top.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($top.Output)) {
    throw 'Root is not a git working tree.'
  }
  $topFull = [System.IO.Path]::GetFullPath($top.Output).TrimEnd('\')
  $rootFull = [System.IO.Path]::GetFullPath($RepoRoot).TrimEnd('\')
  if (-not [string]::Equals($topFull, $rootFull, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw 'Root is not the top level of its git working tree.'
  }
  $remote = Invoke-GitQuiet -RepoRoot $RepoRoot -Arguments @('remote', 'get-url', 'origin')
  if ($remote.ExitCode -ne 0) {
    throw 'git remote origin is not configured.'
  }
  $actual = Normalize-Remote -Url $remote.Output
  $expected = Normalize-Remote -Url $ExpectedOriginUrl
  if ($actual -ne $expected) {
    throw "Repository origin mismatch. Expected $expected, found $actual."
  }
  $head = Invoke-GitQuiet -RepoRoot $RepoRoot -Arguments @('rev-parse', 'HEAD')
  if ($head.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($head.Output)) {
    throw 'Cannot resolve repository HEAD.'
  }
  if (-not [string]::IsNullOrWhiteSpace($Baseline)) {
    if (-not [string]::Equals($head.Output.Trim(), $Baseline.Trim(), [System.StringComparison]::OrdinalIgnoreCase)) {
      Write-Host ("NOTE: HEAD {0} differs from requested baseline {1}." -f $head.Output.Trim(), $Baseline.Trim())
    }
  }
  return $head.Output.Trim()
}

function ConvertTo-SanitizedText {
  param([string]$Text, [string]$RunDirectory)
  if ($null -eq $Text) { return '' }
  $value = $Text
  $replacements = @(
    @($RunDirectory, '<run-dir>'),
    @($env:USERPROFILE, '<profile>'),
    @($env:LOCALAPPDATA, '<localappdata>'),
    @($env:TEMP, '<temp>'),
    @($env:USERNAME, '<user>'),
    @($env:COMPUTERNAME, '<host>')
  )
  foreach ($pair in $replacements) {
    if (-not [string]::IsNullOrWhiteSpace($pair[0])) {
      $value = [System.Text.RegularExpressions.Regex]::Replace(
        $value,
        [System.Text.RegularExpressions.Regex]::Escape($pair[0]),
        $pair[1],
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    }
  }
  $value = [System.Text.RegularExpressions.Regex]::Replace($value, '(?i)(install\.hash)[^\r\n]*', '$1 <redacted>')
  return $value
}

function Get-TailText {
  param([string]$Path, [int]$Lines = 25)
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
  $all = @(Get-Content -LiteralPath $Path -ErrorAction SilentlyContinue)
  if ($all.Count -eq 0) { return '' }
  if ($all.Count -le $Lines) { return ($all -join [Environment]::NewLine) }
  $start = $all.Count - $Lines
  return (($all[$start..($all.Count - 1)]) -join [Environment]::NewLine)
}

$script:Root = $Root
$script:RunDirectory = ''
$script:OverallFailed = $false
$script:Results = New-Object System.Collections.ArrayList

function Add-Result {
  param([string]$Name, [string]$Expected, [string]$Actual, [string]$Outcome, [string]$Detail)
  $null = $script:Results.Add([pscustomobject]@{
    Name = $Name; Expected = $Expected; Actual = $Actual; Outcome = $Outcome; Detail = $Detail
  })
  if ($Outcome -ne 'PASS') { $script:OverallFailed = $true }
}

function Invoke-ChildProcess {
  param([string]$FilePath, [string[]]$Arguments, [string]$WorkingDirectory, [string]$Name)
  $logDir = Join-Path $script:RunDirectory 'logs'
  $safeName = ($Name -replace '[^A-Za-z0-9._-]', '_')
  $stdoutPath = Join-Path $logDir ($safeName + '.out.txt')
  $stderrPath = Join-Path $logDir ($safeName + '.err.txt')
  $startParams = @{
    FilePath = $FilePath
    WorkingDirectory = $WorkingDirectory
    NoNewWindow = $true
    PassThru = $true
    Wait = $true
    RedirectStandardOutput = $stdoutPath
    RedirectStandardError = $stderrPath
  }
  if ($null -ne $Arguments -and $Arguments.Count -gt 0) {
    $startParams['ArgumentList'] = $Arguments
  }
  $process = Start-Process @startParams
  return [pscustomobject]@{
    ExitCode = $process.ExitCode
    StdOut   = $stdoutPath
    StdErr   = $stderrPath
  }
}

function Invoke-Step {
  param(
    [string]$Name,
    [string]$FilePath,
    [string[]]$Arguments,
    [string]$WorkingDirectory,
    [int]$ExpectedExit = 0,
    [string[]]$DependsOn = @()
  )
  $runDirectory = $script:RunDirectory
  foreach ($dependency in $DependsOn) {
    $failedDependency = $false
    foreach ($existing in $script:Results) {
      if ($existing.Name -eq $dependency -and $existing.Outcome -ne 'PASS') { $failedDependency = $true }
    }
    if ($failedDependency) {
      Add-Result -Name $Name -Expected ("exit " + $ExpectedExit) -Actual 'not run' -Outcome 'FAIL' `
        -Detail ("skipped because dependency '{0}' did not pass" -f $dependency)
      Write-Host ("[FAIL] {0}: dependency {1} did not pass" -f $Name, $dependency)
      return
    }
  }
  $outcome = Invoke-ChildProcess -FilePath $FilePath -Arguments $Arguments -WorkingDirectory $WorkingDirectory -Name $Name
  if ($outcome.ExitCode -eq $ExpectedExit) {
    Add-Result -Name $Name -Expected ("exit " + $ExpectedExit) -Actual ("exit " + $outcome.ExitCode) -Outcome 'PASS' -Detail ''
    Write-Host ("[PASS] {0} (exit {1})" -f $Name, $outcome.ExitCode)
    return
  }
  $stdoutTail = ConvertTo-SanitizedText -Text (Get-TailText -Path $outcome.StdOut) -RunDirectory $runDirectory
  $stderrTail = ConvertTo-SanitizedText -Text (Get-TailText -Path $outcome.StdErr) -RunDirectory $runDirectory
  Add-Result -Name $Name -Expected ("exit " + $ExpectedExit) -Actual ("exit " + $outcome.ExitCode) -Outcome 'FAIL' -Detail ($stdoutTail + "`n" + $stderrTail).Trim()
  Write-Host ("[FAIL] {0}: expected exit {1}, got {2}" -f $Name, $ExpectedExit, $outcome.ExitCode)
  if (-not [string]::IsNullOrWhiteSpace($stdoutTail)) {
    Write-Host '--- sanitized stdout tail ---'
    Write-Host $stdoutTail
  }
  if (-not [string]::IsNullOrWhiteSpace($stderrTail)) {
    Write-Host '--- sanitized stderr tail ---'
    Write-Host $stderrTail
  }
}

try {
  $headCommit = Assert-RepoIdentity -RepoRoot $Root -ExpectedOriginUrl $ExpectedOrigin -Baseline $ExpectedBaseline
  Write-Host ("Repository verified: origin {0}, HEAD {1}" -f (Normalize-Remote -Url $ExpectedOrigin), $headCommit)

  $manifestPath = Join-Path $Root 'installer\distribution-manifest.json'
  $manifestHashBefore = Get-FileSha256 -Path $manifestPath
  $systemHostsPath = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
  $systemHostsHashBefore = Get-FileSha256 -Path $systemHostsPath

  $runBase = [System.IO.Path]::GetTempPath()
  $script:RunDirectory = Join-Path $runBase ('UniWamp-br01-native-' + [Guid]::NewGuid().ToString('N'))
  $RunDirectory = $script:RunDirectory
  $null = New-Item -ItemType Directory -Path $RunDirectory -Force
  $logDir = Join-Path $RunDirectory 'logs'
  $tempDir = Join-Path $RunDirectory 'temp'
  $localAppDataDir = Join-Path $RunDirectory 'localappdata'
  $hostsDir = Join-Path $RunDirectory 'hosts'
  foreach ($dir in @($logDir, $tempDir, $localAppDataDir, $hostsDir)) {
    $null = New-Item -ItemType Directory -Path $dir -Force
  }
  $isolatedHostsFile = Join-Path $hostsDir 'hosts'
  Set-Content -LiteralPath $isolatedHostsFile -Value "127.0.0.1 localhost`r`n" -Encoding Ascii

  Write-Host ("Disposable run directory created: {0}" -f (ConvertTo-SanitizedText -Text $RunDirectory -RunDirectory $RunDirectory))

  $environmentNames = @('TEMP', 'TMP', 'LOCALAPPDATA', 'UNIWAMP_HOSTS_FILE')
  $savedEnvironment = @{}
  foreach ($name in $environmentNames) {
    $item = Get-Item -Path ("Env:" + $name) -ErrorAction SilentlyContinue
    if ($null -eq $item) {
      $savedEnvironment[$name] = @{ Existed = $false; Value = $null }
    }
    else {
      $savedEnvironment[$name] = @{ Existed = $true; Value = [string]$item.Value }
    }
  }

  $srcDir = Join-Path $Root 'src'
  $testsDir = Join-Path $Root 'tests'
  $runnerExe = Join-Path $srcDir 'tests\UniWampTests.exe'

  try {
    $env:TEMP = $tempDir
    $env:TMP = $tempDir
    $env:LOCALAPPDATA = $localAppDataDir
    $env:UNIWAMP_HOSTS_FILE = $isolatedHostsFile

    Invoke-Step -Name 'build-app' -FilePath 'cmd.exe' -Arguments @('/c', 'build.bat') -WorkingDirectory $srcDir
    Invoke-Step -Name 'dunitx-tests' -FilePath 'cmd.exe' -Arguments @('/c', 'test.bat') -WorkingDirectory $srcDir

    $selfTestCases = @(
      @{ Name = 'self-test-passing'; Args = @(); Expected = 0 },
      @{ Name = 'self-test-failed-assertion'; Args = @('--self-test-failed-assertion'); Expected = 1 },
      @{ Name = 'self-test-test-exception'; Args = @('--self-test-test-exception'); Expected = 1 },
      @{ Name = 'self-test-runner-exception'; Args = @('--self-test-runner-exception'); Expected = 2 },
      @{ Name = 'self-test-zero-tests'; Args = @('--self-test-zero-tests'); Expected = 3 },
      @{ Name = 'self-test-allowed-zero-tests'; Args = @('--self-test-zero-tests', '--allow-zero-tests'); Expected = 0 }
    )
    foreach ($case in $selfTestCases) {
      $caseName = $case.Name
      $caseArgs = [string[]]$case.Args
      $caseExpected = [int]$case.Expected
      if (-not (Test-Path -LiteralPath $runnerExe -PathType Leaf)) {
        Add-Result -Name $caseName -Expected ("exit " + $caseExpected) -Actual 'missing runner' -Outcome 'FAIL' -Detail 'UniWampTests.exe was not built by test.bat'
        Write-Host ("[FAIL] {0}: UniWampTests.exe not found" -f $caseName)
        continue
      }
      $outcome = Invoke-ChildProcess -FilePath $runnerExe -Arguments $caseArgs -WorkingDirectory (Join-Path $srcDir 'tests') -Name $caseName
      if ($outcome.ExitCode -eq $caseExpected) {
        Add-Result -Name $caseName -Expected ("exit " + $caseExpected) -Actual ("exit " + $outcome.ExitCode) -Outcome 'PASS' -Detail ''
        Write-Host ("[PASS] {0} (exit {1})" -f $caseName, $outcome.ExitCode)
      }
      else {
        Add-Result -Name $caseName -Expected ("exit " + $caseExpected) -Actual ("exit " + $outcome.ExitCode) -Outcome 'FAIL' -Detail ''
        Write-Host ("[FAIL] {0}: expected exit {1}, got {2}" -f $caseName, $caseExpected, $outcome.ExitCode)
      }
    }

    Invoke-Step -Name 'build-config-harness' -FilePath 'cmd.exe' -Arguments @('/c', 'build-config-harness.bat') -WorkingDirectory $testsDir
    Invoke-Step -Name 'config-harness-run' -FilePath (Join-Path $testsDir 'ConfigHarness.exe') -Arguments @() -WorkingDirectory $testsDir -DependsOn @('build-config-harness')

    Invoke-Step -Name 'build-process-harness' -FilePath 'cmd.exe' -Arguments @('/c', 'build-process-harness.bat') -WorkingDirectory $testsDir
    Invoke-Step -Name 'process-harness-run' -FilePath (Join-Path $testsDir 'ProcessHarness.exe') -Arguments @() -WorkingDirectory $testsDir -DependsOn @('build-process-harness')

    Invoke-Step -Name 'build-regtest' -FilePath 'cmd.exe' -Arguments @('/c', 'build-regtest.bat') -WorkingDirectory $testsDir
    Invoke-Step -Name 'regtest-run' -FilePath (Join-Path $testsDir 'RegTest.exe') -Arguments @() -WorkingDirectory $testsDir -DependsOn @('build-regtest')
  }
  finally {
    foreach ($name in $environmentNames) {
      $saved = $savedEnvironment[$name]
      if ($saved.Existed) {
        Set-Item -Path ("Env:" + $name) -Value $saved.Value
      }
      else {
        Remove-Item -Path ("Env:" + $name) -ErrorAction SilentlyContinue
      }
    }
  }

  $manifestHashAfter = Get-FileSha256 -Path $manifestPath
  if ($manifestHashBefore -ne $manifestHashAfter) {
    Add-Result -Name 'manifest-unchanged' -Expected $manifestHashBefore -Actual $manifestHashAfter -Outcome 'FAIL' -Detail 'installer/distribution-manifest.json changed during verification'
    Write-Host '[FAIL] installer/distribution-manifest.json changed during verification'
  }
  else {
    Add-Result -Name 'manifest-unchanged' -Expected 'sha256 unchanged' -Actual 'sha256 unchanged' -Outcome 'PASS' -Detail ''
  }

  $systemHostsHashAfter = Get-FileSha256 -Path $systemHostsPath
  if ($systemHostsHashBefore -ne $systemHostsHashAfter) {
    Add-Result -Name 'system-hosts-unchanged' -Expected $systemHostsHashBefore -Actual $systemHostsHashAfter -Outcome 'FAIL' -Detail 'System hosts file changed during verification'
    Write-Host '[FAIL] System hosts file changed during verification'
  }
  else {
    Add-Result -Name 'system-hosts-unchanged' -Expected 'sha256 unchanged' -Actual 'sha256 unchanged' -Outcome 'PASS' -Detail ''
  }

  Write-Host ''
  Write-Host 'BR01 native qualification summary:'
  foreach ($result in $script:Results) {
    Write-Host ("  {0,-28} {1,-10} expected={2} actual={3}" -f $result.Name, $result.Outcome, $result.Expected, $result.Actual)
  }
}
catch {
  $script:OverallFailed = $true
  $message = $_.Exception.Message
  if ($script:RunDirectory) {
    $message = ConvertTo-SanitizedText -Text $message -RunDirectory $script:RunDirectory
  }
  Write-Host ("[ERROR] " + $message)
}
finally {
  if ($script:RunDirectory) {
    $cleanupPath = $script:RunDirectory
    $cleanupBase = [System.IO.Path]::GetTempPath().TrimEnd('\')
    $expectedPrefix = $cleanupBase + '\UniWamp-br01-native-'
    if ($cleanupPath.StartsWith($expectedPrefix, [System.StringComparison]::OrdinalIgnoreCase) -and
        (Test-Path -LiteralPath $cleanupPath -PathType Container)) {
      try {
        Remove-Item -LiteralPath $cleanupPath -Recurse -Force -ErrorAction Stop
      }
      catch {
        Write-Host ("WARNING: could not remove disposable run directory: " + $_.Exception.Message)
      }
    }
    else {
      Write-Host 'WARNING: disposable run directory path failed the cleanup safety check; left in place.'
    }
  }
}

if ($script:OverallFailed) {
  exit 1
}
exit 0
