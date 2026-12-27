[CmdletBinding()]
param(
  [string]$RepoRoot = '',
  [switch]$NegativeControls
)

$ErrorActionPreference = 'Stop'

$ProfileSpecs = @(
  [pscustomobject]@{ Name = 'PHP82'; Wrapper = 'UniWamp.Php82.iss'; Php = 'php82'; Flag = 'UniWampProfilePhp82' },
  [pscustomobject]@{ Name = 'PHP83'; Wrapper = 'UniWamp.Php83.iss'; Php = 'php83'; Flag = 'UniWampProfilePhp83' },
  [pscustomobject]@{ Name = 'PHP84'; Wrapper = 'UniWamp.Php84.iss'; Php = 'php84'; Flag = 'UniWampProfilePhp84' },
  [pscustomobject]@{ Name = 'PHP85'; Wrapper = 'UniWamp.Php85.iss'; Php = 'php85'; Flag = 'UniWampProfilePhp85' },
  [pscustomobject]@{ Name = 'Full'; Wrapper = 'UniWamp.Full.iss'; Php = $null; Flag = 'UniWampProfileAllPhp' }
)

$LegacyWrappers = @('UniWamp.iss', 'UniWamp.Standard.iss', 'UniWamp.Minimum.iss')
$RetiredMacros = @(
  'InstallerProfileGeneric', 'InstallerProfileStandard', 'InstallerProfileMinimum',
  'InstallerProfilePhp82', 'InstallerProfilePhp83', 'InstallerProfilePhp84',
  'InstallerProfilePhp85', 'InstallerProfileAllPhp', 'InstallerProfileFull'
)
$ExpectedAppId = '{{B1E4A0B5-4D8E-4D2A-8D1B-9D7D2A77F3C1}'
$ExpectedMutex = 'UniWamp_SingleInstance_Mutex'
$ExpectedSemantic = '0.3.0-alpha'
$ExpectedDisplay = 'v0.3.0-alpha'
$ExpectedNumeric = '0.3.0.0'
$ExpectedDefaultDir = '{userdocs}\UniWamp'

if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
  $RepoRoot = Split-Path -Parent $PSScriptRoot
}
$RepoRoot = [System.IO.Path]::GetFullPath($RepoRoot)
$script:SourceRoot = $RepoRoot
$script:InstallerDir = Join-Path $RepoRoot 'installer'

function Add-Error {
  param($List, [string]$Message)
  [void]$List.Add($Message)
}

function Get-Text {
  param([string]$Path)
  return [System.IO.File]::ReadAllText($Path)
}

function Get-RelativeRepoPath {
  param([string]$Path)
  return $Path
}

function Test-IsppCondition {
  param([string]$Expression, $Defines, $Errors)
  $expr = $Expression.Trim()
  if ($expr -match '^([A-Za-z_][A-Za-z0-9_]*)\s*(==|!=)\s*"([^"]*)"$') {
    $name = $Matches[1]
    $op = $Matches[2]
    $right = $Matches[3]
    $left = ''
    if ($Defines.ContainsKey($name)) { $left = [string]$Defines[$name] }
    if ($op -eq '==') { return ($left -eq $right) }
    return ($left -ne $right)
  }
  if ($expr -match '^([A-Za-z_][A-Za-z0-9_]*)\s*(==|!=)\s*([A-Za-z0-9_.]+)$') {
    $name = $Matches[1]
    $op = $Matches[2]
    $right = $Matches[3]
    $left = ''
    if ($Defines.ContainsKey($name)) { $left = [string]$Defines[$name] }
    if ($op -eq '==') { return ($left -eq $right) }
    return ($left -ne $right)
  }
  Add-Error $Errors ("unsupported #if expression: {0}" -f $expr)
  return $false
}

function Expand-IsppMacros {
  param([string]$Line, $Ctx)
  $missing = New-Object System.Collections.ArrayList
  $script:expandCtx = $Ctx
  $script:expandMissing = $missing
  $result = [regex]::Replace($Line, '\{#([A-Za-z_][A-Za-z0-9_]*)\}', {
    param($Match)
    $name = $Match.Groups[1].Value
    if ($script:expandCtx.Defines.ContainsKey($name)) {
      return [string]$script:expandCtx.Defines[$name]
    }
    [void]$script:expandMissing.Add($name)
    return $Match.Value
  })
  return @{ Text = $result; Missing = @($missing) }
}

function Expand-IsppLines {
  param($Ctx, [string[]]$Lines, [string]$SourceName, [int]$Depth = 0)
  $stack = New-Object System.Collections.ArrayList
  $active = $true

  foreach ($raw in $Lines) {
    $trim = $raw.Trim()
    if ($trim -eq '') { continue }
    if ($trim.StartsWith(';')) { continue }

    if ($trim -match '^#include\s+"([^"]+)"\s*$') {
      if ($active) {
        $incName = $Matches[1]
        $incPath = Join-Path $Ctx.InstallerDir $incName
        if ($Depth -ge 8) {
          Add-Error $Ctx.Errors ("{0}: include nesting too deep at {1}" -f $SourceName, $incName)
        } elseif (-not (Test-Path -LiteralPath $incPath -PathType Leaf)) {
          Add-Error $Ctx.Errors ("{0}: missing include file {1}" -f $SourceName, $incName)
        } else {
          $incLines = [System.IO.File]::ReadAllLines($incPath)
          Expand-IsppLines -Ctx $Ctx -Lines $incLines -SourceName $incName -Depth ($Depth + 1)
        }
      }
      continue
    }

    if ($trim -match '^#ifndef\s+([A-Za-z_][A-Za-z0-9_]*)\s*$') {
      $name = $Matches[1]
      $cond = -not $Ctx.Defines.ContainsKey($name)
      $frame = @{ ParentActive = $active; Condition = $cond; Taken = $cond; Active = ($active -and $cond) }
      [void]$stack.Add($frame)
      $active = $frame.Active
      continue
    }

    if ($trim -match '^#ifdef\s+([A-Za-z_][A-Za-z0-9_]*)\s*$') {
      $name = $Matches[1]
      $cond = $Ctx.Defines.ContainsKey($name)
      $frame = @{ ParentActive = $active; Condition = $cond; Taken = $cond; Active = ($active -and $cond) }
      [void]$stack.Add($frame)
      $active = $frame.Active
      continue
    }

    if ($trim -match '^#if\s+(.+)$') {
      $cond = Test-IsppCondition -Expression $Matches[1] -Defines $Ctx.Defines -Errors $Ctx.Errors
      $frame = @{ ParentActive = $active; Condition = $cond; Taken = $cond; Active = ($active -and $cond) }
      [void]$stack.Add($frame)
      $active = $frame.Active
      continue
    }

    if ($trim -match '^#else\b') {
      if ($stack.Count -eq 0) {
        Add-Error $Ctx.Errors ("{0}: unexpected #else" -f $SourceName)
        continue
      }
      $frame = $stack[$stack.Count - 1]
      $frame.Taken = $true
      $frame.Active = $frame.ParentActive -and (-not $frame.Condition)
      $active = $frame.Active
      continue
    }

    if ($trim -match '^#endif\b') {
      if ($stack.Count -eq 0) {
        Add-Error $Ctx.Errors ("{0}: unexpected #endif" -f $SourceName)
        continue
      }
      $frame = $stack[$stack.Count - 1]
      [void]$stack.RemoveAt($stack.Count - 1)
      $active = $frame.ParentActive
      continue
    }

    if ($trim -match '^#error\b\s*(.*)$') {
      if ($active) {
        Add-Error $Ctx.Errors ("{0}: #error {1}" -f $SourceName, $Matches[1].Trim())
      }
      continue
    }

    if ($trim -match '^#define\s+([A-Za-z_][A-Za-z0-9_]*)(?:\s+(.*))?$') {
      if (-not $active) { continue }
      $name = $Matches[1]
      $val = ''
      if ($Matches.Count -gt 2 -and $null -ne $Matches[2]) { $val = $Matches[2].Trim() }
      if ($val -match '^"([^"]*)"$') { $val = $Matches[1] }
      if ($Ctx.Defines.ContainsKey($name)) {
        $old = [string]$Ctx.Defines[$name]
        if ($old -ne $val) {
          Add-Error $Ctx.Errors ("{0}: conflicting #define {1}: '{2}' vs '{3}'" -f $SourceName, $name, $old, $val)
        }
        if ($name -eq 'InstallerProfileName') { [void]$Ctx.ProfileDefines.Add($val) }
      } else {
        $Ctx.Defines[$name] = $val
        if ($name -eq 'InstallerProfileName') { [void]$Ctx.ProfileDefines.Add($val) }
      }
      continue
    }

    if ($trim.StartsWith('#')) {
      if ($active) {
        Add-Error $Ctx.Errors ("{0}: unsupported preprocessor directive: {1}" -f $SourceName, $trim)
      }
      continue
    }

    if (-not $active) { continue }

    $expanded = Expand-IsppMacros -Line $trim -Ctx $Ctx
    foreach ($missing in $expanded.Missing) {
      Add-Error $Ctx.Errors ("{0}: undefined macro {{{{{1}}}}}" -f $SourceName, $missing)
    }
    [void]$Ctx.Lines.Add($expanded.Text)
  }

  if ($stack.Count -ne 0) {
    Add-Error $Ctx.Errors ("{0}: unterminated #if block" -f $SourceName)
  }
}

function New-SimulationContext {
  param([string]$InstallerDir)
  return @{
    InstallerDir = $InstallerDir
    Defines = @{}
    Errors = New-Object System.Collections.ArrayList
    Lines = New-Object System.Collections.ArrayList
    ProfileDefines = New-Object System.Collections.ArrayList
  }
}

function Split-InnoFields {
  param([string]$Line)
  $parts = New-Object System.Collections.ArrayList
  $sb = New-Object System.Text.StringBuilder
  $inQuotes = $false
  for ($i = 0; $i -lt $Line.Length; $i++) {
    $ch = $Line[$i]
    if ($ch -eq '"') {
      $inQuotes = -not $inQuotes
      [void]$sb.Append($ch)
      continue
    }
    if ($ch -eq ';' -and (-not $inQuotes)) {
      [void]$parts.Add($sb.ToString())
      [void]$sb.Clear()
      continue
    }
    [void]$sb.Append($ch)
  }
  [void]$parts.Add($sb.ToString())
  return @($parts)
}

function ConvertFrom-InnoEntry {
  param([string]$Line)
  $entry = @{}
  foreach ($part in (Split-InnoFields -Line $Line)) {
    $p = $part.Trim()
    if ($p -eq '') { continue }
    if ($p -match '^([A-Za-z0-9_]+)\s*:\s*(.*)$') {
      $key = $Matches[1]
      $value = $Matches[2].Trim()
      if ($value.Length -ge 2 -and $value.StartsWith('"') -and $value.EndsWith('"')) {
        $value = $value.Substring(1, $value.Length - 2)
        $value = $value.Replace('""', '"')
      }
      $entry[$key] = $value
    }
  }
  return $entry
}

function Parse-InnoLines {
  param([string[]]$Lines)
  $sections = @{}
  $current = $null
  foreach ($line in $Lines) {
    $t = $line.Trim()
    if ($t -match '^\[([A-Za-z0-9_]+)\]$') {
      $current = $Matches[1]
      if (-not $sections.ContainsKey($current)) {
        $sections[$current] = New-Object System.Collections.ArrayList
      }
      continue
    }
    if ($null -eq $current) { continue }
    [void]$sections[$current].Add($t)
  }

  $parsed = @{
    Sections = $sections
    Setup = @{}
    Files = @()
    Dirs = @()
    Registry = @()
    Icons = @()
    Tasks = @()
    Run = @()
    CodeLines = @()
  }

  if ($sections.ContainsKey('Setup')) {
    foreach ($l in $sections['Setup']) {
      $idx = $l.IndexOf('=')
      if ($idx -gt 0) {
        $parsed.Setup[$l.Substring(0, $idx).Trim()] = $l.Substring($idx + 1).Trim()
      }
    }
  }
  foreach ($sec in @('Files', 'Dirs', 'Registry', 'Icons', 'Tasks', 'Run')) {
    if ($sections.ContainsKey($sec)) {
      $entries = New-Object System.Collections.ArrayList
      foreach ($l in $sections[$sec]) {
        [void]$entries.Add((ConvertFrom-InnoEntry -Line $l))
      }
      $parsed[$sec] = @($entries)
    }
  }
  if ($sections.ContainsKey('Code')) {
    $parsed.CodeLines = @($sections['Code'])
  }
  return $parsed
}

function Invoke-FileSimulation {
  param([string]$InstallerDir, [string]$EntryName)
  $ctx = New-SimulationContext -InstallerDir $InstallerDir
  $path = Join-Path $InstallerDir $EntryName
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
    Add-Error $ctx.Errors ("missing installer file: {0}" -f $EntryName)
    return @{ Context = $ctx; Parsed = (Parse-InnoLines -Lines @()) }
  }
  $lines = [System.IO.File]::ReadAllLines($path)
  Expand-IsppLines -Ctx $ctx -Lines $lines -SourceName $EntryName
  $parsed = Parse-InnoLines -Lines (@($ctx.Lines))
  return @{ Context = $ctx; Parsed = $parsed }
}

function Invoke-TextSimulation {
  param([string]$InstallerDir, [string[]]$Lines, [string]$Name = '<synthetic>')
  $ctx = New-SimulationContext -InstallerDir $InstallerDir
  Expand-IsppLines -Ctx $ctx -Lines $Lines -SourceName $Name
  $parsed = Parse-InnoLines -Lines (@($ctx.Lines))
  return @{ Context = $ctx; Parsed = $parsed }
}

function Get-ProfileSimulation {
  param([string]$Root, $Spec)
  $installerDir = Join-Path $Root 'installer'
  return Invoke-FileSimulation -InstallerDir $installerDir -EntryName $Spec.Wrapper
}

function Get-EntryField {
  param($Entry, [string]$Name)
  if ($Entry.ContainsKey($Name)) { return [string]$Entry[$Name] }
  return ''
}

function Get-EntryFieldCI {
  param($Entry, [string]$Name)
  foreach ($k in $Entry.Keys) {
    if ($k.ToLowerInvariant() -eq $Name.ToLowerInvariant()) { return [string]$Entry[$k] }
  }
  return ''
}

function Test-EntryFlag {
  param($Entry, [string]$FlagName)
  $flags = (Get-EntryFieldCI -Entry $Entry -Name 'Flags')
  if ($flags -eq '') { return $false }
  foreach ($f in ($flags -split '\s+')) {
    if ($f.ToLowerInvariant() -eq $FlagName.ToLowerInvariant()) { return $true }
  }
  return $false
}

function Test-ExcludeToken {
  param($Entry, [string]$Token)
  $excludes = (Get-EntryFieldCI -Entry $Entry -Name 'Excludes')
  if ($excludes -eq '') { return $false }
  foreach ($e in ($excludes -split ',')) {
    if ($e.Trim().ToLowerInvariant() -eq $Token.ToLowerInvariant()) { return $true }
  }
  return $false
}

function Get-FilesEntries {
  param($Parsed)
  return @($Parsed.Files)
}

function Get-SourceEntriesMatching {
  param($Parsed, [string]$Regex)
  $result = New-Object System.Collections.ArrayList
  foreach ($entry in @(Get-FilesEntries -Parsed $Parsed)) {
    $src = Get-EntryFieldCI -Entry $entry -Name 'Source'
    if ($src -match $Regex) { [void]$result.Add($entry) }
  }
  return @($result)
}

function Test-AllSimulationsClean {
  param([string]$Root, $Errors)
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    if ($sim.Context.Errors.Count -gt 0) {
      Add-Error $Errors ("{0}: profile simulation reported errors: {1}" -f $spec.Name, (@($sim.Context.Errors) -join ' | '))
    }
  }
}

function Get-CommonText {
  param([string]$Root)
  return [System.IO.File]::ReadAllText((Join-Path (Join-Path $Root 'installer') 'UniWamp.Common.issinc'))
}

function Get-SetupValue {
  param($Sim, [string]$Key)
  if ($Sim.Parsed.Setup.ContainsKey($Key)) { return [string]$Sim.Parsed.Setup[$Key] }
  return $null
}

function Test-ProtectedDir {
  param($Sim, [string]$DirPath, [string]$TestName, $Errors)
  $found = $false
  foreach ($entry in @($Sim.Parsed.Dirs)) {
    $name = Get-EntryFieldCI -Entry $entry -Name 'Name'
    if ($name -eq $DirPath) {
      $found = $true
      if (-not (Test-EntryFlag -Entry $entry -FlagName 'uninsneveruninstall')) {
        Add-Error $Errors ("{0}: directory {1} is missing uninsneveruninstall" -f $TestName, $DirPath)
      }
    }
  }
  if (-not $found) {
    Add-Error $Errors ("{0}: protected directory entry missing: {1}" -f $TestName, $DirPath)
  }
}

function Test-NoUninstallDelete {
  param($Sim, [string]$TestName, $Errors)
  if ($Sim.Parsed.Sections.ContainsKey('UninstallDelete')) {
    Add-Error $Errors ("{0}: [UninstallDelete] section is present" -f $TestName)
  }
  if ($Sim.Parsed.Sections.ContainsKey('InstallDelete')) {
    Add-Error $Errors ("{0}: [InstallDelete] section is present" -f $TestName)
  }
  foreach ($entry in @($Sim.Parsed.Sections.Keys)) {
    foreach ($line in @($Sim.Parsed.Sections[$entry])) {
      if ($line -match '(?i)\bType\s*:\s*(filesandordirs|files|dirifempty)\b') {
        Add-Error $Errors ("{0}: destructive section entry found in [{1}]: {2}" -f $TestName, $entry, $line)
      }
    }
  }
}

function Invoke-CmdScript {
  param([string]$BatPath, [string]$Argument)
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $cmdExe = $env:ComSpec
  if ([string]::IsNullOrWhiteSpace($cmdExe)) { $cmdExe = 'cmd.exe' }
  $psi.FileName = $cmdExe
  $argText = ''
  if (-not [string]::IsNullOrWhiteSpace($Argument)) { $argText = ' ' + $Argument }
  $psi.Arguments = '/d /c ""' + $BatPath + '"' + $argText + '"'
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.CreateNoWindow = $true
  $psi.WorkingDirectory = (Get-Location).Path
  $p = New-Object System.Diagnostics.Process
  $p.StartInfo = $psi
  [void]$p.Start()
  $stderrTask = $p.StandardError.ReadToEndAsync()
  $stdout = $p.StandardOutput.ReadToEnd()
  $p.WaitForExit()
  $stderr = ''
  if ($null -ne $stderrTask) { $stderr = $stderrTask.Result }
  return @{ ExitCode = $p.ExitCode; Output = ($stdout + $stderr) }
}

# ---------------------------------------------------------------------------
# BR08B-T01 .. T30
# ---------------------------------------------------------------------------

function Test-T01 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $installerDir = Join-Path $Root 'installer'
  foreach ($spec in $ProfileSpecs) {
    $wrapperPath = Join-Path $installerDir $spec.Wrapper
    if (-not (Test-Path -LiteralPath $wrapperPath -PathType Leaf)) {
      Add-Error $errors ("T01: active wrapper missing: {0}" -f $spec.Wrapper)
      continue
    }
    $text = Get-Text $wrapperPath
    $profileDefines = [regex]::Matches($text, '(?m)^\s*#define\s+InstallerProfileName\s+"([^"]+)"\s*$')
    if ($profileDefines.Count -ne 1) {
      Add-Error $errors ("T01: {0} must contain exactly one InstallerProfileName define (found {1})" -f $spec.Wrapper, $profileDefines.Count)
    } elseif ($profileDefines[0].Groups[1].Value -ne $spec.Name) {
      Add-Error $errors ("T01: {0} defines profile '{1}' instead of '{2}'" -f $spec.Wrapper, $profileDefines[0].Groups[1].Value, $spec.Name)
    }
    if ($text -notmatch '#include\s+"UniWamp\.Common\.issinc"') {
      Add-Error $errors ("T01: {0} does not include UniWamp.Common.issinc" -f $spec.Wrapper)
    }
    $sim = Invoke-FileSimulation -InstallerDir $installerDir -EntryName $spec.Wrapper
    if ($sim.Context.Errors.Count -gt 0) {
      Add-Error $errors ("T01: {0} failed ISPP simulation: {1}" -f $spec.Wrapper, (@($sim.Context.Errors) -join ' | '))
    } elseif ([string]$sim.Context.Defines['InstallerProfileName'] -ne $spec.Name) {
      Add-Error $errors ("T01: {0} simulation resolved profile '{1}'" -f $spec.Wrapper, $sim.Context.Defines['InstallerProfileName'])
    }
  }
  $expectedNames = @($ProfileSpecs | ForEach-Object { $_.Wrapper }) + $LegacyWrappers
  $actualFiles = @(Get-ChildItem -LiteralPath $installerDir -Filter 'UniWamp*.iss' -File | ForEach-Object { $_.Name })
  $unexpected = @($actualFiles | Where-Object { $expectedNames -notcontains $_ })
  if ($unexpected.Count -gt 0) {
    Add-Error $errors ("T01: unexpected installer wrapper files: {0}" -f ($unexpected -join ', '))
  }
  return @($errors)
}

function Test-SingleProfile {
  param([string]$Root, $Spec)
  $errors = New-Object System.Collections.ArrayList
  $sim = Get-ProfileSimulation -Root $Root -Spec $Spec
  if ($sim.Context.Errors.Count -gt 0) {
    Add-Error $errors ("{0}: simulation errors: {1}" -f $Spec.Name, (@($sim.Context.Errors) -join ' | '))
    return @($errors)
  }
  $defines = $sim.Context.Defines
  if (-not $defines.ContainsKey($Spec.Flag)) {
    Add-Error $errors ("{0}: selection flag {1} is not defined" -f $Spec.Name, $Spec.Flag)
  }
  foreach ($other in $ProfileSpecs) {
    if ($other.Name -ne $Spec.Name -and $other.Flag -ne $Spec.Flag -and $defines.ContainsKey($other.Flag)) {
      Add-Error $errors ("{0}: conflicting profile flag {1} is also defined" -f $Spec.Name, $other.Flag)
    }
  }
  if ($Spec.Name -ne 'Full') {
    if (-not $defines.ContainsKey('UniWampProfileBundledWebTools')) {
      Add-Error $errors ("{0}: required bundled web tool selection flag is missing" -f $Spec.Name)
    }
    if ($defines.ContainsKey('UniWampProfileFullTools')) {
      Add-Error $errors ("{0}: Full-only tool selection flag is defined for a single-PHP profile" -f $Spec.Name)
    }
  }
  $allFiles = @(Get-FilesEntries -Parsed $sim.Parsed)
  $sources = @{}
  foreach ($entry in $allFiles) {
    $src = Get-EntryFieldCI -Entry $entry -Name 'Source'
    if ($sources.ContainsKey($src)) {
      Add-Error $errors ("{0}: duplicate Source entry: {1}" -f $Spec.Name, $src)
    } else {
      $sources[$src] = $entry
    }
  }
  $phpEntries = @(Get-SourceEntriesMatching -Parsed $sim.Parsed -Regex '(?i)runtime\\php\\php[0-9]+\\.*')
  if ($Spec.Name -eq 'Full') {
    $expectedPhp = @('php82', 'php83', 'php84', 'php85')
    if ($phpEntries.Count -ne 4) {
      Add-Error $errors ("T06: Full must select exactly four PHP runtimes (found {0})" -f $phpEntries.Count)
    }
    foreach ($php in $expectedPhp) {
      $matches = @($phpEntries | Where-Object { (Get-EntryFieldCI -Entry $_ -Name 'Source') -match ("(?i)runtime\\php\\" + $php + "\\") })
      if ($matches.Count -ne 1) {
        Add-Error $errors ("T06: Full must select {0} exactly once (found {1})" -f $php, $matches.Count)
      } else {
        $entry = $matches[0]
        $src = Get-EntryFieldCI -Entry $entry -Name 'Source'
        $dest = Get-EntryFieldCI -Entry $entry -Name 'DestDir'
        if ($src -ne ('..\runtime\php\' + $php + '\*')) {
          Add-Error $errors ("T06: Full PHP source for {0} is '{1}'" -f $php, $src)
        }
        if ($dest -ne ('{app}\runtime\php\' + $php)) {
          Add-Error $errors ("T06: Full PHP destination for {0} is '{1}'" -f $php, $dest)
        }
      }
    }
    foreach ($tool in @('git', 'mailpit', 'redis')) {
      $toolEntries = @(Get-SourceEntriesMatching -Parsed $sim.Parsed -Regex ("(?i)runtime\\tools\\" + $tool + "\\"))
      if ($toolEntries.Count -ne 1) {
        Add-Error $errors ("T06: Full must select tool {0} exactly once (found {1})" -f $tool, $toolEntries.Count)
      }
    }
    foreach ($tool in @('composer', 'wp-cli')) {
      $toolEntries = @(Get-SourceEntriesMatching -Parsed $sim.Parsed -Regex ("(?i)runtime\\tools\\" + $tool + "\\"))
      if ($toolEntries.Count -ne 1) {
        Add-Error $errors ("T06: Full must select tool {0} exactly once (found {1})" -f $tool, $toolEntries.Count)
      }
    }
    if (@(Get-SourceEntriesMatching -Parsed $sim.Parsed -Regex '(?i)runtime\\nodejs\\').Count -ne 1) {
      Add-Error $errors 'T06: Full must select the bundled Node.js runtime exactly once'
    }
    return @($errors)
  }

  $prefix = 'T0' + (2 + [array]::IndexOf(@('PHP82', 'PHP83', 'PHP84', 'PHP85'), $Spec.Name))
  if ($phpEntries.Count -ne 1) {
    Add-Error $errors ("{0}: {1} must select exactly one PHP runtime (found {2})" -f $prefix, $Spec.Name, $phpEntries.Count)
  } else {
    $entry = $phpEntries[0]
    $src = Get-EntryFieldCI -Entry $entry -Name 'Source'
    $dest = Get-EntryFieldCI -Entry $entry -Name 'DestDir'
    if ($src -ne ('..\runtime\php\' + $Spec.Php + '\*')) {
      Add-Error $errors ("{0}: {1} selects unexpected PHP source '{2}'" -f $prefix, $Spec.Name, $src)
    }
    if ($dest -ne ('{app}\runtime\php\' + $Spec.Php)) {
      Add-Error $errors ("{0}: {1} selects unexpected PHP destination '{2}'" -f $prefix, $Spec.Name, $dest)
    }
  }
  foreach ($otherPhp in @('php82', 'php83', 'php84', 'php85')) {
    if ($otherPhp -ne $Spec.Php) {
      $otherSources = @($allFiles | Where-Object { (Get-EntryFieldCI -Entry $_ -Name 'Source') -match ("(?i)runtime\\php\\" + $otherPhp + "\\") })
      if ($otherSources.Count -gt 0) {
        Add-Error $errors ("{0}: {1} must not include PHP runtime {2}" -f $prefix, $Spec.Name, $otherPhp)
      }
    }
  }
  foreach ($tool in @('composer', 'wp-cli')) {
    if (@(Get-SourceEntriesMatching -Parsed $sim.Parsed -Regex ("(?i)runtime\\tools\\" + $tool + "\\")).Count -ne 1) {
      Add-Error $errors ("{0}: {1} must include tool {2} exactly once" -f $prefix, $Spec.Name, $tool)
    }
  }
  if (@(Get-SourceEntriesMatching -Parsed $sim.Parsed -Regex '(?i)runtime\\nodejs\\').Count -ne 1) {
    Add-Error $errors ("{0}: {1} must include the bundled Node.js runtime exactly once" -f $prefix, $Spec.Name)
  }
  foreach ($tool in @('git', 'mailpit', 'redis')) {
    if (@(Get-SourceEntriesMatching -Parsed $sim.Parsed -Regex ("(?i)runtime\\tools\\" + $tool + "\\")).Count -gt 0) {
      Add-Error $errors ("{0}: {1} must not include Full-only tool {2}" -f $prefix, $Spec.Name, $tool)
    }
  }
  return @($errors)
}

function Test-T02 { param([string]$Root) return Test-SingleProfile -Root $Root -Spec $ProfileSpecs[0] }
function Test-T03 { param([string]$Root) return Test-SingleProfile -Root $Root -Spec $ProfileSpecs[1] }
function Test-T04 { param([string]$Root) return Test-SingleProfile -Root $Root -Spec $ProfileSpecs[2] }
function Test-T05 { param([string]$Root) return Test-SingleProfile -Root $Root -Spec $ProfileSpecs[3] }
function Test-T06 { param([string]$Root) return Test-SingleProfile -Root $Root -Spec $ProfileSpecs[4] }

function Test-T07 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $installerDir = Join-Path $Root 'installer'
  $commonPath = Join-Path $installerDir 'UniWamp.Common.issinc'
  if (-not (Test-Path -LiteralPath $commonPath -PathType Leaf)) {
    Add-Error $errors 'T07: UniWamp.Common.issinc is missing'
    return @($errors)
  }
  $commonText = Get-Text $commonPath
  if ($commonText -notmatch '#ifndef\s+InstallerProfileName') {
    Add-Error $errors 'T07: Common does not guard missing InstallerProfileName with #ifndef'
  }
  $sim = Invoke-FileSimulation -InstallerDir $installerDir -EntryName 'UniWamp.Common.issinc'
  $joined = (@($sim.Context.Errors) -join ' | ')
  if ($joined -notmatch 'Missing installer profile selection') {
    Add-Error $errors ("T07: missing profile selection was not rejected with the explicit diagnostic; errors: {0}" -f $joined)
  }
  return @($errors)
}

function Test-T08 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $installerDir = Join-Path $Root 'installer'
  $simDup = Invoke-TextSimulation -InstallerDir $installerDir -Lines @(
    '#define InstallerProfileName "PHP82"',
    '#define InstallerProfileName "PHP83"',
    '#include "UniWamp.Common.issinc"'
  )
  $dupJoined = (@($simDup.Context.Errors) -join ' | ')
  if ($dupJoined -notmatch 'conflicting #define InstallerProfileName') {
    Add-Error $errors ("T08: duplicate InstallerProfileName definitions were not rejected; errors: {0}" -f $dupJoined)
  }
  $simLegacy = Invoke-TextSimulation -InstallerDir $installerDir -Lines @(
    '#define InstallerProfileName "PHP82"',
    '#define InstallerProfileStandard',
    '#include "UniWamp.Common.issinc"'
  )
  $legacyJoined = (@($simLegacy.Context.Errors) -join ' | ')
  if ($legacyJoined -notmatch 'Conflicting or retired installer profile selection') {
    Add-Error $errors ("T08: combining InstallerProfileName with a retired selector was not rejected; errors: {0}" -f $legacyJoined)
  }
  $commonText = Get-Text (Join-Path $installerDir 'UniWamp.Common.issinc')
  foreach ($macro in $RetiredMacros) {
    if ($commonText -notmatch ('#ifdef\s+' + [regex]::Escape($macro))) {
      Add-Error $errors ("T08: Common is missing the retired-selector guard for {0}" -f $macro)
    }
  }
  return @($errors)
}

function Test-T09 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $installerDir = Join-Path $Root 'installer'
  $simUnknown = Invoke-TextSimulation -InstallerDir $installerDir -Lines @(
    '#define InstallerProfileName "PHP81"',
    '#include "UniWamp.Common.issinc"'
  )
  $joined = (@($simUnknown.Context.Errors) -join ' | ')
  if ($joined -notmatch 'Unsupported installer profile') {
    Add-Error $errors ("T09: unknown profile PHP81 was not rejected; errors: {0}" -f $joined)
  }
  $simEmpty = Invoke-TextSimulation -InstallerDir $installerDir -Lines @(
    '#define InstallerProfileName ""',
    '#include "UniWamp.Common.issinc"'
  )
  $emptyJoined = (@($simEmpty.Context.Errors) -join ' | ')
  if ($emptyJoined -notmatch 'Unsupported installer profile') {
    Add-Error $errors ("T09: empty profile value was not rejected; errors: {0}" -f $emptyJoined)
  }
  $batPath = Join-Path $installerDir 'build-installer.bat'
  if (-not (Test-Path -LiteralPath $batPath -PathType Leaf)) {
    Add-Error $errors 'T09: installer/build-installer.bat is missing'
  } else {
    $invalid = Invoke-CmdScript -BatPath $batPath -Argument 'PHP81'
    if ($invalid.ExitCode -ne 2) {
      Add-Error $errors ("T09: build-installer.bat PHP81 exit code was {0}, expected 2" -f $invalid.ExitCode)
    }
    if ($invalid.Output -notmatch 'Unsupported installer profile') {
      Add-Error $errors 'T09: build-installer.bat PHP81 did not print the unsupported-profile diagnostic'
    }
    $missing = Invoke-CmdScript -BatPath $batPath -Argument ''
    if ($missing.ExitCode -ne 2) {
      Add-Error $errors ("T09: build-installer.bat with no arguments exit code was {0}, expected 2" -f $missing.ExitCode)
    }
    if ($missing.Output -notmatch 'Usage: build-installer\.bat') {
      Add-Error $errors 'T09: build-installer.bat with no arguments did not print usage'
    }
  }
  return @($errors)
}

function Test-T10 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $installerDir = Join-Path $Root 'installer'
  foreach ($legacy in $LegacyWrappers) {
    $path = Join-Path $installerDir $legacy
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
      Add-Error $errors ("T10: retired wrapper file is missing: {0}" -f $legacy)
      continue
    }
    $text = Get-Text $path
    if ($text -notmatch '(?i)#error\s+.*retired') {
      Add-Error $errors ("T10: {0} does not declare an explicit retirement #error" -f $legacy)
    }
    if ($text -match '#include\s+"UniWamp\.Common\.issinc"') {
      Add-Error $errors ("T10: {0} still includes the active installer core" -f $legacy)
    }
    if ($text -match '(?m)^\s*(Source|\[Setup\]|\[Files\])') {
      Add-Error $errors ("T10: {0} still contains payload or setup sections" -f $legacy)
    }
    $sim = Invoke-FileSimulation -InstallerDir $installerDir -EntryName $legacy
    $joined = (@($sim.Context.Errors) -join ' | ')
    if ($joined -notmatch '(?i)retired') {
      Add-Error $errors ("T10: simulating {0} did not fail with a retirement diagnostic; errors: {1}" -f $legacy, $joined)
    }
  }
  $batPath = Join-Path $installerDir 'build-installer.bat'
  if (Test-Path -LiteralPath $batPath -PathType Leaf) {
    $batText = Get-Text $batPath
    foreach ($legacy in $LegacyWrappers) {
      if ($batText -match [regex]::Escape($legacy)) {
        Add-Error $errors ("T10: build-installer.bat still references retired wrapper {0}" -f $legacy)
      }
    }
  }
  return @($errors)
}

function Test-T11 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $names = @()
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    $outName = Get-SetupValue -Sim $sim -Key 'OutputBaseFilename'
    $expected = 'UniWamp-' + $ExpectedSemantic + '-' + $spec.Name + '-x64'
    if ($outName -ne $expected) {
      Add-Error $errors ("T11: {0} OutputBaseFilename is '{1}', expected '{2}'" -f $spec.Name, $outName, $expected)
    }
    if ($null -ne $outName) { $names += $outName }
  }
  $unique = @($names | Select-Object -Unique)
  if ($unique.Count -ne $ProfileSpecs.Count) {
    Add-Error $errors ("T11: output filenames are not unique across the five profiles: {0}" -f ($names -join ', '))
  }
  $commonText = Get-Text (Join-Path (Join-Path $Root 'installer') 'UniWamp.Common.issinc')
  if ($commonText -notmatch 'OutputBaseFilename=UniWamp-\{#UniWampSemanticVersion\}-\{#InstallerProfileName\}-x64') {
    Add-Error $errors 'T11: OutputBaseFilename does not include semantic version and profile tokens'
  }
  return @($errors)
}

function Test-T12 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $installerDir = Join-Path $Root 'installer'
  $versionPath = Join-Path $installerDir 'UniWamp.Version.issinc'
  if (-not (Test-Path -LiteralPath $versionPath -PathType Leaf)) {
    Add-Error $errors 'T12: installer/UniWamp.Version.issinc is missing'
    return @($errors)
  }
  $versionText = Get-Text $versionPath
  $macros = @{}
  foreach ($m in [regex]::Matches($versionText, '(?m)^\s*#define\s+([A-Za-z_][A-Za-z0-9_]*)\s+"([^"]*)"\s*$')) {
    $macros[$m.Groups[1].Value] = $m.Groups[2].Value
  }
  foreach ($name in @('UniWampSemanticVersion', 'UniWampDisplayVersion', 'UniWampNumericVersion')) {
    if (-not $macros.ContainsKey($name)) {
      Add-Error $errors ("T12: {0} is missing from UniWamp.Version.issinc" -f $name)
    }
  }
  if ($macros['UniWampSemanticVersion'] -ne $ExpectedSemantic) {
    Add-Error $errors ("T12: semantic version is '{0}', expected '{1}'" -f $macros['UniWampSemanticVersion'], $ExpectedSemantic)
  }
  if ($macros['UniWampDisplayVersion'] -ne $ExpectedDisplay) {
    Add-Error $errors ("T12: display version is '{0}', expected '{1}'" -f $macros['UniWampDisplayVersion'], $ExpectedDisplay)
  }
  if ($macros['UniWampNumericVersion'] -ne $ExpectedNumeric) {
    Add-Error $errors ("T12: numeric version is '{0}', expected '{1}'" -f $macros['UniWampNumericVersion'], $ExpectedNumeric)
  }
  if ($macros['UniWampDisplayVersion'] -ne ('v' + $macros['UniWampSemanticVersion'])) {
    Add-Error $errors 'T12: display version is not v + semantic version'
  }
  if ($macros['UniWampNumericVersion'] -notmatch '^\d+\.\d+\.\d+\.\d+$') {
    Add-Error $errors 'T12: numeric version must be four-part'
  }
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    $checks = @(
      @{ Key = 'AppVersion'; Expected = $ExpectedSemantic },
      @{ Key = 'VersionInfoVersion'; Expected = $ExpectedNumeric },
      @{ Key = 'VersionInfoProductVersion'; Expected = $ExpectedNumeric },
      @{ Key = 'VersionInfoTextVersion'; Expected = $ExpectedDisplay },
      @{ Key = 'VersionInfoProductTextVersion'; Expected = $ExpectedDisplay }
    )
    foreach ($c in $checks) {
      $actual = Get-SetupValue -Sim $sim -Key $c.Key
      if ($actual -ne $c.Expected) {
        Add-Error $errors ("T12: {0} {1} is '{2}', expected '{3}'" -f $spec.Name, $c.Key, $actual, $c.Expected)
      }
    }
    foreach ($key in @('AppVerName', 'UninstallDisplayName')) {
      $actual = Get-SetupValue -Sim $sim -Key $key
      if ($actual -notmatch [regex]::Escape($ExpectedDisplay)) {
        Add-Error $errors ("T12: {0} {1} '{2}' does not contain {3}" -f $spec.Name, $key, $actual, $ExpectedDisplay)
      }
    }
    $outName = Get-SetupValue -Sim $sim -Key 'OutputBaseFilename'
    if ($outName -notmatch [regex]::Escape($ExpectedSemantic)) {
      Add-Error $errors ("T12: {0} OutputBaseFilename does not contain {1}" -f $spec.Name, $ExpectedSemantic)
    }
  }
  $manifestGenerator = Join-Path $installerDir 'GenerateDistributionManifest.ps1'
  if (-not (Test-Path -LiteralPath $manifestGenerator -PathType Leaf)) {
    Add-Error $errors 'T12: GenerateDistributionManifest.ps1 is missing'
  } else {
    $genText = Get-Text $manifestGenerator
    if ($genText -notmatch 'UniWamp\.Version\.issinc') {
      Add-Error $errors 'T12: manifest generator does not read UniWamp.Version.issinc'
    }
    if ($genText -notmatch 'Get-UniWampReleaseIdentity') {
      Add-Error $errors 'T12: manifest generator does not use Get-UniWampReleaseIdentity'
    }
    if ($genText -match 'v0\.2\.0-alpha') {
      Add-Error $errors 'T12: manifest generator still hard-codes v0.2.0-alpha'
    }
    if ($genText -match "-Version\s+'0\.2\.0\.0'" -or $genText -match "version\s*=\s*'0\.2\.0\.0'") {
      Add-Error $errors 'T12: manifest generator still hard-codes numeric version 0.2.0.0'
    }
  }
  $dprojPath = Join-Path (Join-Path $Root 'src') 'UniWamp.dproj'
  if (-not (Test-Path -LiteralPath $dprojPath -PathType Leaf)) {
    Add-Error $errors 'T12: src/UniWamp.dproj is missing'
  } else {
    $dprojText = Get-Text $dprojPath
    $fileVersions = @([regex]::Matches($dprojText, 'FileVersion=([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
    $productVersions = @([regex]::Matches($dprojText, 'ProductVersion=([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
    if ($fileVersions.Count -ne 1 -or $fileVersions[0] -ne $ExpectedNumeric) {
      Add-Error $errors ("T12: dproj FileVersion values {0} do not match numeric version {1}" -f ($fileVersions -join ', '), $ExpectedNumeric)
    }
    if ($productVersions.Count -ne 1 -or $productVersions[0] -ne $ExpectedNumeric) {
      Add-Error $errors ("T12: dproj ProductVersion values {0} do not match numeric version {1}" -f ($productVersions -join ', '), $ExpectedNumeric)
    }
  }
  return @($errors)
}

function Test-T13 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $dprPath = Join-Path (Join-Path $Root 'src') 'UniWamp.dpr'
  if (Test-Path -LiteralPath $dprPath -PathType Leaf) {
    $dprText = Get-Text $dprPath
    if ($dprText -notmatch [regex]::Escape($ExpectedMutex)) {
      Add-Error $errors ("T13: src/UniWamp.dpr does not declare the mutex {0}" -f $ExpectedMutex)
    }
  } else {
    Add-Error $errors 'T13: src/UniWamp.dpr is missing'
  }
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    if ((Get-SetupValue -Sim $sim -Key 'AppId') -ne $ExpectedAppId) {
      Add-Error $errors ("T13: {0} AppId is '{1}', expected '{2}'" -f $spec.Name, (Get-SetupValue -Sim $sim -Key 'AppId'), $ExpectedAppId)
    }
    if ((Get-SetupValue -Sim $sim -Key 'DefaultDirName') -ne $ExpectedDefaultDir) {
      Add-Error $errors ("T13: {0} DefaultDirName is '{1}', expected '{2}'" -f $spec.Name, (Get-SetupValue -Sim $sim -Key 'DefaultDirName'), $ExpectedDefaultDir)
    }
    if ((Get-SetupValue -Sim $sim -Key 'UsePreviousAppDir') -ne 'yes') {
      Add-Error $errors ("T13: {0} UsePreviousAppDir must be yes" -f $spec.Name)
    }
    if ((Get-SetupValue -Sim $sim -Key 'UsePreviousGroup') -ne 'yes') {
      Add-Error $errors ("T13: {0} UsePreviousGroup must be yes" -f $spec.Name)
    }
    if ((Get-SetupValue -Sim $sim -Key 'AppMutex') -ne $ExpectedMutex) {
      Add-Error $errors ("T13: {0} AppMutex is '{1}', expected '{2}'" -f $spec.Name, (Get-SetupValue -Sim $sim -Key 'AppMutex'), $ExpectedMutex)
    }
    if ((Get-SetupValue -Sim $sim -Key 'PrivilegesRequired') -ne 'admin') {
      Add-Error $errors ("T13: {0} PrivilegesRequired must remain admin" -f $spec.Name)
    }
  }
  return @($errors)
}

function Test-T14 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    $allowed = Get-SetupValue -Sim $sim -Key 'ArchitecturesAllowed'
    $mode = Get-SetupValue -Sim $sim -Key 'ArchitecturesInstallIn64BitMode'
    if ($allowed -ne 'x64compatible') {
      Add-Error $errors ("T14: {0} ArchitecturesAllowed is '{1}', expected x64compatible" -f $spec.Name, $allowed)
    }
    if ($mode -ne 'x64compatible') {
      Add-Error $errors ("T14: {0} ArchitecturesInstallIn64BitMode is '{1}', expected x64compatible" -f $spec.Name, $mode)
    }
    if ($allowed -match 'x86compatible') {
      Add-Error $errors ("T14: {0} must not still declare x86compatible in ArchitecturesAllowed" -f $spec.Name)
    }
  }
  $dprojPath = Join-Path (Join-Path $Root 'src') 'UniWamp.dproj'
  if (-not (Test-Path -LiteralPath $dprojPath -PathType Leaf)) {
    Add-Error $errors 'T14: src/UniWamp.dproj is missing'
  } else {
    $dprojText = Get-Text $dprojPath
    if ($dprojText -notmatch '<Platform[^>]*>Win32</Platform>') {
      Add-Error $errors 'T14: application project no longer declares the Win32 (x86-compatible) platform'
    }
  }
  $commonText = Get-Text (Join-Path (Join-Path $Root 'installer') 'UniWamp.Common.issinc')
  if ($commonText -notmatch 'x64compatible') {
    Add-Error $errors 'T14: Common does not declare x64compatible architecture policy'
  }
  if ($commonText -match 'ArchitecturesAllowed\s*=\s*x86compatible') {
    Add-Error $errors 'T14: Common incorrectly uses x86compatible ArchitecturesAllowed'
  }
  return @($errors)
}

function Test-T15 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $installerDir = Join-Path $Root 'installer'
  $requiredSources = @(
    'redist\vc_redist.x64.exe',
    '..\src\tmpbuild\bin\UniWamp.exe',
    '..\src\UniWamp_Icon.ico',
    '..\runtime\apache\*',
    '..\runtime\mariadb\*',
    '..\templates\*',
    '..\home\*',
    '..\bin\cmder\*',
    '..\runtime\tools\lite-xl\*',
    '..\runtime\tools\putty\*',
    '..\runtime\tools\winscp\*',
    '..\scripts\*'
  )
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    $allFiles = @(Get-FilesEntries -Parsed $sim.Parsed)
    $sources = @{}
    foreach ($entry in $allFiles) {
      $src = Get-EntryFieldCI -Entry $entry -Name 'Source'
      if ($sources.ContainsKey($src)) {
        Add-Error $errors ("T15: {0} has duplicate Source entry {1}" -f $spec.Name, $src)
      }
      $sources[$src] = $entry
      if ($src -notmatch '(?i)^(\.\.\\|redist\\)') {
        Add-Error $errors ("T15: {0} has an unexpected Source path outside the payload roots: {1}" -f $spec.Name, $src)
      }
      if ($src -match '(?i)\\config\\' -or $src -match '(?i)\\config\*$') {
        Add-Error $errors ("T15: {0} Source must not stage the mutable config directory: {1}" -f $spec.Name, $src)
      }
    }
    foreach ($required in $requiredSources) {
      if (-not $sources.ContainsKey($required)) {
        Add-Error $errors ("T15: {0} is missing required common Source '{1}'" -f $spec.Name, $required)
      }
    }
    foreach ($src in $sources.Keys) {
      $onDisk = $src
      if ($onDisk.EndsWith('\*')) { $onDisk = $onDisk.Substring(0, $onDisk.Length - 2) }
      $fullPath = [System.IO.Path]::GetFullPath((Join-Path $installerDir $onDisk))
      if (-not (Test-Path -LiteralPath $fullPath)) {
        Add-Error $errors ("T15: {0} Source path does not exist: {1}" -f $spec.Name, $src)
      }
    }
    if (-not $sim.Parsed.Sections.ContainsKey('Languages')) {
      Add-Error $errors ("T15: {0} is missing the [Languages] section" -f $spec.Name)
    }
  }
  return @($errors)
}

function Test-T16 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $installerDir = Join-Path $Root 'installer'
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    $phpNames = @()
    if ($spec.Name -eq 'Full') { $phpNames = @('php82', 'php83', 'php84', 'php85') }
    else { $phpNames = @($spec.Php) }
    $selected = @($sim.Parsed.Files | Where-Object {
      (Get-EntryFieldCI -Entry $_ -Name 'Source') -match '(?i)runtime\\php\\php[0-9]+\\'
    })
    if ($selected.Count -ne $phpNames.Count) {
      Add-Error $errors ("T16: {0} selected {1} PHP runtime source(s), expected {2}" -f $spec.Name, $selected.Count, $phpNames.Count)
    }
    foreach ($php in $phpNames) {
      $fullPath = Join-Path $installerDir ('..\runtime\php\' + $php + '\php.exe')
      $fullPath = [System.IO.Path]::GetFullPath($fullPath)
      if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        Add-Error $errors ("T16: required PHP payload binary missing on disk: runtime/php/{0}/php.exe" -f $php)
      }
      $entry = @($selected | Where-Object {
        (Get-EntryFieldCI -Entry $_ -Name 'DestDir') -eq ('{app}\runtime\php\' + $php)
      })
      if ($entry.Count -ne 1) {
        Add-Error $errors ("T16: {0} does not stage runtime/php/{1} into the expected target exactly once" -f $spec.Name, $php)
      }
    }
  }
  return @($errors)
}

function Test-T17 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $installerDir = Join-Path $Root 'installer'
  $expectedSingle = @('composer', 'wp-cli')
  $expectedFullOnly = @('git', 'mailpit', 'redis')
  $retiredTools = @('memcached')
  $commonText = [System.IO.File]::ReadAllText((Join-Path $installerDir 'UniWamp.Common.issinc'))
  foreach ($retired in $retiredTools) {
    if ($commonText -match ('(?i)runtime\\tools\\' + [regex]::Escape($retired))) {
      Add-Error $errors ("T17: retired tool {0} must not appear in installer payload inputs" -f $retired)
    }
  }
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    foreach ($tool in $expectedSingle) {
      $entries = @(Get-SourceEntriesMatching -Parsed $sim.Parsed -Regex ("(?i)runtime\\tools\\" + $tool + "\\"))
      if ($entries.Count -ne 1) {
        Add-Error $errors ("T17: {0} must include tool {1} exactly once" -f $spec.Name, $tool)
      }
      $disk = [System.IO.Path]::GetFullPath((Join-Path $installerDir ('..\runtime\tools\' + $tool)))
      if (-not (Test-Path -LiteralPath $disk -PathType Container)) {
        Add-Error $errors ("T17: optional tool payload directory missing on disk: runtime/tools/{0}" -f $tool)
      }
    }
    $nodeEntries = @(Get-SourceEntriesMatching -Parsed $sim.Parsed -Regex '(?i)runtime\\nodejs\\')
    if ($nodeEntries.Count -ne 1) {
      Add-Error $errors ("T17: {0} must include Node.js exactly once" -f $spec.Name)
    } else {
      $nodeSrc = Get-EntryFieldCI -Entry $nodeEntries[0] -Name 'Source'
      $nodeDisk = $nodeSrc.Substring(0, $nodeSrc.Length - 2)
      $nodeFull = [System.IO.Path]::GetFullPath((Join-Path $installerDir $nodeDisk))
      if (-not (Test-Path -LiteralPath $nodeFull -PathType Container)) {
        Add-Error $errors ("T17: Node.js payload directory missing on disk: {0}" -f $nodeSrc)
      }
    }
    foreach ($tool in $expectedFullOnly) {
      $entries = @(Get-SourceEntriesMatching -Parsed $sim.Parsed -Regex ("(?i)runtime\\tools\\" + $tool + "\\"))
      if ($spec.Name -eq 'Full') {
        if ($entries.Count -ne 1) {
          Add-Error $errors ("T17: Full must include optional tool {0} exactly once" -f $tool)
        }
        $disk = [System.IO.Path]::GetFullPath((Join-Path $installerDir ('..\runtime\tools\' + $tool)))
        if (-not (Test-Path -LiteralPath $disk -PathType Container)) {
          Add-Error $errors ("T17: Full tool payload directory missing on disk: runtime/tools/{0}" -f $tool)
        }
      } elseif ($entries.Count -gt 0) {
        Add-Error $errors ("T17: single-PHP profile {0} must not include Full-only tool {1}" -f $spec.Name, $tool)
      }
    }
  }
  return @($errors)
}

function Test-T18 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $protected = @(
    '{app}\config',
    '{app}\config\generated',
    '{app}\config\recovery',
    '{app}\logs',
    '{app}\backups',
    '{app}\backups\projects',
    '{app}\backups\databases',
    '{app}\ssl',
    '{app}\tmp',
    '{app}\vhosts',
    '{app}\www',
    '{app}\runtime\mariadb\data',
    '{app}\bin\cmder\config',
    '{app}\bin\cmder\config\profile.d'
  )
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    foreach ($dir in $protected) {
      Test-ProtectedDir -Sim $sim -DirPath $dir -TestName 'T18' -Errors $errors
    }
    $templates = @($sim.Parsed.Files | Where-Object { (Get-EntryFieldCI -Entry $_ -Name 'Source') -eq '..\templates\*' })
    if ($templates.Count -ne 1) {
      Add-Error $errors ("T18: {0} must stage templates exactly once" -f $spec.Name)
    } else {
      if (-not (Test-EntryFlag -Entry $templates[0] -FlagName 'onlyifdoesntexist')) {
        Add-Error $errors ("T18: {0} templates must use onlyifdoesntexist so existing configuration is preserved" -f $spec.Name)
      }
    }
    $cmder = @($sim.Parsed.Files | Where-Object { (Get-EntryFieldCI -Entry $_ -Name 'Source') -eq '..\bin\cmder\*' })
    if ($cmder.Count -ne 1 -or (-not (Test-ExcludeToken -Entry $cmder[0] -Token 'config\*'))) {
      Add-Error $errors ("T18: {0} cmder payload must exclude config\*" -f $spec.Name)
    }
    foreach ($entry in @($sim.Parsed.Files)) {
      $dest = Get-EntryFieldCI -Entry $entry -Name 'DestDir'
      if ($dest -eq '{app}\config' -or $dest -like '{app}\config\*') {
        Add-Error $errors ("T18: {0} must not install files into {1}" -f $spec.Name, $dest)
      }
    }
  }
  return @($errors)
}

function Test-T19 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    Test-ProtectedDir -Sim $sim -DirPath '{app}\www' -TestName 'T19' -Errors $errors
    Test-ProtectedDir -Sim $sim -DirPath '{app}\vhosts' -TestName 'T19' -Errors $errors
    foreach ($entry in @($sim.Parsed.Files)) {
      $dest = Get-EntryFieldCI -Entry $entry -Name 'DestDir'
      if ($dest -eq '{app}\www' -or $dest -like '{app}\www\*' -or $dest -eq '{app}\vhosts' -or $dest -like '{app}\vhosts\*' -or $dest -like '{app}\projects*') {
        Add-Error $errors ("T19: {0} must not install payload into project directory {1}" -f $spec.Name, $dest)
      }
    }
    Test-NoUninstallDelete -Sim $sim -TestName 'T19' -Errors $errors
  }
  return @($errors)
}

function Test-T20 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    Test-ProtectedDir -Sim $sim -DirPath '{app}\runtime\mariadb\data' -TestName 'T20' -Errors $errors
    $mariadb = @($sim.Parsed.Files | Where-Object { (Get-EntryFieldCI -Entry $_ -Name 'Source') -eq '..\runtime\mariadb\*' })
    if ($mariadb.Count -ne 1) {
      Add-Error $errors ("T20: {0} must stage mariadb exactly once" -f $spec.Name)
    } else {
      foreach ($token in @('data\*', 'data.bak-*', 'data_backup\*', 'my.ini', 'my.ini.bak*')) {
        if (-not (Test-ExcludeToken -Entry $mariadb[0] -Token $token)) {
          Add-Error $errors ("T20: {0} mariadb payload must exclude {1}" -f $spec.Name, $token)
        }
      }
    }
    foreach ($entry in @($sim.Parsed.Files)) {
      $src = Get-EntryFieldCI -Entry $entry -Name 'Source'
      if ($src -like '*runtime\mariadb\data*') {
        Add-Error $errors ("T20: {0} stages local MariaDB data: {1}" -f $spec.Name, $src)
      }
      $dest = Get-EntryFieldCI -Entry $entry -Name 'DestDir'
      if ($dest -like '{app}\runtime\mariadb\data*') {
        Add-Error $errors ("T20: {0} installs files into MariaDB data directory {1}" -f $spec.Name, $dest)
      }
    }
    Test-NoUninstallDelete -Sim $sim -TestName 'T20' -Errors $errors
  }
  return @($errors)
}

function Test-T21 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    Test-ProtectedDir -Sim $sim -DirPath '{app}\ssl' -TestName 'T21' -Errors $errors
    foreach ($entry in @($sim.Parsed.Files)) {
      $dest = Get-EntryFieldCI -Entry $entry -Name 'DestDir'
      if ($dest -eq '{app}\ssl' -or $dest -like '{app}\ssl\*') {
        Add-Error $errors ("T21: {0} must not install files into certificate directory {1}" -f $spec.Name, $dest)
      }
    }
    Test-NoUninstallDelete -Sim $sim -TestName 'T21' -Errors $errors
  }
  return @($errors)
}

function Test-T22 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $commonText = Get-CommonText -Root $Root
  $recoveryPath = Join-Path (Join-Path (Join-Path $Root 'src') 'Core') 'Core.UniWamp.Recovery.pas'
  $journalName = 'active-operation.json'
  if (Test-Path -LiteralPath $recoveryPath -PathType Leaf) {
    $recoveryText = Get-Text $recoveryPath
    $m = [regex]::Match($recoveryText, "RecoveryJournalFileName\s*=\s*'([^']+)'")
    if ($m.Success) { $journalName = $m.Groups[1].Value }
  } else {
    Add-Error $errors 'T22: src/Core/Core.UniWamp.Recovery.pas is missing'
  }
  $apacheManager = Join-Path (Join-Path (Join-Path $Root 'src') 'Core') 'Core.UniWamp.ApacheManager.pas'
  $mariaManager = Join-Path (Join-Path (Join-Path $Root 'src') 'Core') 'Core.UniWamp.MariaDbManager.pas'
  if (Test-Path -LiteralPath $apacheManager -PathType Leaf) {
    if ((Get-Text $apacheManager) -notmatch "apache\.identity") {
      Add-Error $errors 'T22: ApacheManager no longer references apache.identity'
    }
  } else {
    Add-Error $errors 'T22: src/Core/Core.UniWamp.ApacheManager.pas is missing'
  }
  if (Test-Path -LiteralPath $mariaManager -PathType Leaf) {
    if ((Get-Text $mariaManager) -notmatch "mariadb\.identity") {
      Add-Error $errors 'T22: MariaDbManager no longer references mariadb.identity'
    }
  } else {
    Add-Error $errors 'T22: src/Core/Core.UniWamp.MariaDbManager.pas is missing'
  }
  $journalRel = 'config\recovery\' + $journalName
  if ($commonText -notmatch [regex]::Escape($journalRel)) {
    Add-Error $errors ("T22: Common does not check the recovery journal path {0}" -f $journalRel)
  }
  if ($commonText -notmatch 'logs\\apache\.identity' -or $commonText -notmatch 'logs\\mariadb\.identity') {
    Add-Error $errors 'T22: Common does not check the owned-service identity markers before installing'
  }
  if ($commonText -match '(?i)\b(DeleteFile|DelTree|RemoveDir)\s*\(') {
    Add-Error $errors 'T22: Common [Code] contains a file or directory deletion call'
  }
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    Test-ProtectedDir -Sim $sim -DirPath '{app}\config\recovery' -TestName 'T22' -Errors $errors
    Test-NoUninstallDelete -Sim $sim -TestName 'T22' -Errors $errors
  }
  return @($errors)
}

function Test-T23 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $installerDir = Join-Path $Root 'installer'
  $batPath = Join-Path $installerDir 'build-installer.bat'
  if (-not (Test-Path -LiteralPath $batPath -PathType Leaf)) {
    Add-Error $errors 'T23: installer/build-installer.bat is missing'
    return @($errors)
  }
  $tempDir = Join-Path $env:TEMP ('br08b-iscc-missing-' + [Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
  $oldUniwampIscc = $env:UNIWAMP_ISCC
  $oldIscc = $env:ISCC
  $oldSkipBuild = $env:UNIWAMP_SKIP_APP_BUILD
  try {
    $missingPath = Join-Path $tempDir 'not-installed\ISCC.exe'
    $env:UNIWAMP_ISCC = $missingPath
    $env:ISCC = $null
    $env:UNIWAMP_SKIP_APP_BUILD = '1'
    $run = Invoke-CmdScript -BatPath $batPath -Argument 'PHP82'
    if ($run.ExitCode -ne 1) {
      Add-Error $errors ("T23: missing-compiler exit code was {0}, expected 1" -f $run.ExitCode)
    }
    if ($run.Output -notmatch 'Inno Setup compiler \(ISCC\.exe\) not found') {
      Add-Error $errors 'T23: missing compiler diagnostic was not printed'
    }
    if ($run.Output -notmatch 'UNIWAMP_ISCC') {
      Add-Error $errors 'T23: missing compiler diagnostic does not mention UNIWAMP_ISCC'
    }
    if ($run.Output -notmatch [regex]::Escape($missingPath)) {
      Add-Error $errors 'T23: missing compiler diagnostic does not print the configured compiler path'
    }
    if ($run.Output -match 'Compiling PHP82') {
      Add-Error $errors 'T23: build script attempted to compile without a compiler'
    }
  } finally {
    if ($null -eq $oldUniwampIscc) { Remove-Item Env:UNIWAMP_ISCC -ErrorAction SilentlyContinue } else { $env:UNIWAMP_ISCC = $oldUniwampIscc }
    if ($null -eq $oldIscc) { Remove-Item Env:ISCC -ErrorAction SilentlyContinue } else { $env:ISCC = $oldIscc }
    if ($null -eq $oldSkipBuild) { Remove-Item Env:UNIWAMP_SKIP_APP_BUILD -ErrorAction SilentlyContinue } else { $env:UNIWAMP_SKIP_APP_BUILD = $oldSkipBuild }
    if (Test-Path -LiteralPath $tempDir) { Remove-Item -LiteralPath $tempDir -Recurse -Force }
  }
  return @($errors)
}

function Test-T24 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $installerDir = Join-Path $Root 'installer'
  $batPath = Join-Path $installerDir 'build-installer.bat'
  if (-not (Test-Path -LiteralPath $batPath -PathType Leaf)) {
    Add-Error $errors 'T24: installer/build-installer.bat is missing'
    return @($errors)
  }
  $tempDir = Join-Path $env:TEMP ('br08b-iscc-fail-' + [Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
  $oldUniwampIscc = $env:UNIWAMP_ISCC
  $oldIscc = $env:ISCC
  $oldSkipBuild = $env:UNIWAMP_SKIP_APP_BUILD
  try {
    $fakeIscc = Join-Path $tempDir 'fake-iscc.cmd'
    $fakeContent = "@echo off`r`necho FAKE-ISCC-COMPILE %*`r`nexit /b 42`r`n"
    [System.IO.File]::WriteAllText($fakeIscc, $fakeContent)
    $env:UNIWAMP_ISCC = $fakeIscc
    $env:ISCC = $null
    $env:UNIWAMP_SKIP_APP_BUILD = '1'
    $run = Invoke-CmdScript -BatPath $batPath -Argument 'PHP82'
    if ($run.ExitCode -ne 42) {
      Add-Error $errors ("T24: compiler failure exit code was {0}, expected 42" -f $run.ExitCode)
    }
    $compileLines = @([regex]::Matches($run.Output, 'FAKE-ISCC-COMPILE[^\r\n]*'))
    if ($compileLines.Count -ne 1) {
      Add-Error $errors ("T24: expected exactly one compiler invocation, saw {0}" -f $compileLines.Count)
    } elseif ($compileLines[0].Value -notmatch 'UniWamp\.Php82\.iss') {
      Add-Error $errors ("T24: compiler was not invoked with the PHP82 wrapper: {0}" -f $compileLines[0].Value)
    }
    if ($run.Output -notmatch 'compilation failed for profile PHP82 with exit code 42') {
      Add-Error $errors 'T24: build script did not report the profile and native compiler exit code'
    }
    if ($run.Output -match 'GenerateDistributionManifest') {
      Add-Error $errors 'T24: build script regenerated the distribution manifest during compiler failure'
    }
  } finally {
    if ($null -eq $oldUniwampIscc) { Remove-Item Env:UNIWAMP_ISCC -ErrorAction SilentlyContinue } else { $env:UNIWAMP_ISCC = $oldUniwampIscc }
    if ($null -eq $oldIscc) { Remove-Item Env:ISCC -ErrorAction SilentlyContinue } else { $env:ISCC = $oldIscc }
    if ($null -eq $oldSkipBuild) { Remove-Item Env:UNIWAMP_SKIP_APP_BUILD -ErrorAction SilentlyContinue } else { $env:UNIWAMP_SKIP_APP_BUILD = $oldSkipBuild }
    if (Test-Path -LiteralPath $tempDir) { Remove-Item -LiteralPath $tempDir -Recurse -Force }
  }
  return @($errors)
}

function Test-T25 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $text = Get-CommonText -Root $Root
  $tokens = @(
    @{ Label = 'UNC backslash rejection'; Pattern = "Copy\(Path, 1, 2\) = '\\\\'" },
    @{ Label = 'UNC forward-slash rejection'; Pattern = "Copy\(Path, 1, 2\) = '//'" },
    @{ Label = 'long path rejection (>240)'; Pattern = 'Length\(Path\)\s*>\s*240\b' },
    @{ Label = 'relative/non-drive path rejection'; Pattern = "Copy\(Path, 2, 1\) <>\s*':'" },
    @{ Label = 'drive-letter validation'; Pattern = 'Copy\(Path, 1, 1\)' },
    @{ Label = 'invalid character rejection'; Pattern = "Ch = '`"'" },
    @{ Label = 'control character rejection'; Pattern = 'Ord\(Ch\)\s*<\s*32' },
    @{ Label = 'colon outside drive letter rejection'; Pattern = '\(Ch = '':''\) and \(I <> 2\)' },
    @{ Label = 'drive root rejection'; Pattern = 'Length\(Trimmed\) <= 3' },
    @{ Label = 'trailing space rejection'; Pattern = "Tail = ' '" },
    @{ Label = 'trailing period rejection'; Pattern = "Tail = '\.'" },
    @{ Label = 'local fixed drive enforcement'; Pattern = "DriveType -eq ''Fixed''" },
    @{ Label = 'writable ancestor probe'; Pattern = '\[System\.IO\.File\]::WriteAllText\(\$probe' },
    @{ Label = 'directory page validation hook'; Pattern = 'CurPageID = wpSelectDir' },
    @{ Label = 'pre-install validation hook'; Pattern = 'function PrepareToInstall' }
  )
  foreach ($t in $tokens) {
    if ($text -notmatch $t.Pattern) {
      Add-Error $errors ("T25: path validation is missing: {0}" -f $t.Label)
    }
  }
  if ($text -notmatch 'IsValidInstallPath\(ExpandConstant\(''\{app\}''\), ErrorMessage\)' -or
      $text -notmatch 'IsLocalFixedDrive\(ExpandConstant\(''\{app\}''\), ErrorMessage\)' -or
      $text -notmatch 'CanWriteExistingDirectory\(Ancestor, ErrorMessage\)') {
    Add-Error $errors 'T25: PrepareToInstall does not enforce path, local-drive, and writability checks'
  }
  return @($errors)
}

function Test-T26 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $text = Get-CommonText -Root $Root
  if ($text -notmatch 'function IsAllowedProfileTransition') {
    Add-Error $errors 'T26: IsAllowedProfileTransition is missing'
  }
  if ($text -notmatch "if PreviousProfile = 'Full' then\s*\r?\n\s*exit;") {
    Add-Error $errors 'T26: Full to single-PHP transition is not rejected'
  }
  if ($text -notmatch 'if not IsSupportedProfileName\(PreviousProfile\) then\s*\r?\n\s*exit;') {
    Add-Error $errors 'T26: unknown previous profile does not fail closed'
  }
  if ($text -notmatch "RegQueryStringValue\(HKLM64, 'Software\\UniWamp', 'InstallProfile', PreviousProfile\)") {
    Add-Error $errors 'T26: installer does not read the previously installed profile from HKLM64 Software\UniWamp'
  }
  if ($text -notmatch 'Recovery recommendation:') {
    Add-Error $errors 'T26: unsupported transition diagnostic lacks a recovery recommendation'
  }
  return @($errors)
}

function Test-T27 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $commonText = Get-CommonText -Root $Root
  $batPath = Join-Path (Join-Path $Root 'installer') 'build-installer.bat'
  $batText = ''
  if (Test-Path -LiteralPath $batPath -PathType Leaf) { $batText = Get-Text $batPath }
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    Test-NoUninstallDelete -Sim $sim -TestName 'T27' -Errors $errors
    if ($sim.Parsed.Sections.ContainsKey('Dirs')) {
      foreach ($line in @($sim.Parsed.Sections['Dirs'])) {
        if ($line -match '(?i)uninsalwaysuninstall') {
          Add-Error $errors ("T27: [Dirs] contains uninsalwaysuninstall: {0}" -f $line)
        }
      }
    }
  }
  if ($commonText -match '(?i)\b(DeleteFile|DelTree|RemoveDir)\s*\(') {
    Add-Error $errors 'T27: Common [Code] contains a deletion primitive'
  }
  if ($commonText -match '(?i)Remove-Item[^\r\n]*-Recurse' -or $commonText -match '(?i)\b(rm\s+-rf|rd\s+/s|rmdir\s+/s|del\s+/s)\b') {
    Add-Error $errors 'T27: Common contains recursive deletion'
  }
  if ($batText -match '(?i)\b(rmdir|rd\s+/s|del\s+/s|Remove-Item[^\r\n]*-Recurse)\b') {
    Add-Error $errors 'T27: build script contains recursive deletion'
  }
  return @($errors)
}

function Test-T28 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $commonText = Get-CommonText -Root $Root
  $batPath = Join-Path (Join-Path $Root 'installer') 'build-installer.bat'
  $batText = ''
  if (Test-Path -LiteralPath $batPath -PathType Leaf) { $batText = Get-Text $batPath }
  $killPatterns = @(
    'taskkill', 'Stop-Process', 'TerminateProcess', 'pkill', '\.Kill\(', 'Process\.Kill',
    'wmic\s+process', 'sc\s+stop\s', 'net\s+stop\s', 'CloseApplications\s*=\s*yes'
  )
  foreach ($pattern in $killPatterns) {
    if ($commonText -match ('(?i)' + $pattern)) {
      Add-Error $errors ("T28: Common contains forced process termination pattern: {0}" -f $pattern)
    }
    if ($batText -match ('(?i)' + $pattern)) {
      Add-Error $errors ("T28: build script contains forced process termination pattern: {0}" -f $pattern)
    }
  }
  foreach ($spec in $ProfileSpecs) {
    $sim = Get-ProfileSimulation -Root $Root -Spec $spec
    if ((Get-SetupValue -Sim $sim -Key 'CloseApplications') -ne 'no') {
      Add-Error $errors ("T28: {0} CloseApplications must be no so setup never closes running applications" -f $spec.Name)
    }
  }
  if ($commonText -notmatch "\[System\.IO\.File\]::Open\(" -or $commonText -notmatch "''Open'',''ReadWrite'',''None''") {
    Add-Error $errors 'T28: runtime lock detection must use a read/write share-none probe rather than terminating processes'
  }
  return @($errors)
}

function Test-T29 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $batPath = Join-Path (Join-Path $Root 'installer') 'build-installer.bat'
  if (-not (Test-Path -LiteralPath $batPath -PathType Leaf)) {
    Add-Error $errors 'T29: installer/build-installer.bat is missing'
    return @($errors)
  }
  $batText = Get-Text $batPath
  $commonText = Get-CommonText -Root $Root
  $publishPatterns = @(
    'git\s+tag', 'git\s+push', 'gh\s+release', 'signtool', 'Invoke-WebRequest', 'Start-BitsTransfer',
    'curl\s', 'wget\s', 'nuget\s+push', 'aws\s+s3', 'rclone', 'UploadFile', 'GenerateDistributionManifest'
  )
  foreach ($pattern in $publishPatterns) {
    if ($batText -match ('(?i)' + $pattern)) {
      Add-Error $errors ("T29: build script contains publication or network side effect pattern: {0}" -f $pattern)
    }
  }
  if ($commonText -match '(?i)https?://') {
    Add-Error $errors 'T29: installer core contains an external URL'
  }
  if ($commonText -match '(?i)GenerateDistributionManifest') {
    Add-Error $errors 'T29: installer core references the distribution manifest generator'
  }
  return @($errors)
}

function Test-T30 {
  param([string]$Root)
  $errors = New-Object System.Collections.ArrayList
  $manifestRel = 'installer/distribution-manifest.json'
  $manifestPath = Join-Path $Root $manifestRel
  if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    Add-Error $errors 'T30: installer/distribution-manifest.json is missing'
    return @($errors)
  }
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = 'git'
  $psi.Arguments = '-C "' + $Root + '" status --porcelain -- ' + $manifestRel
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.CreateNoWindow = $true
  $p = New-Object System.Diagnostics.Process
  $p.StartInfo = $psi
  [void]$p.Start()
  $statusOut = $p.StandardOutput.ReadToEnd().Trim()
  $statusErr = $p.StandardError.ReadToEnd().Trim()
  $p.WaitForExit()
  if ($p.ExitCode -ne 0) {
    Add-Error $errors ("T30: git status check for manifest failed: {0}" -f $statusErr)
  } elseif ($statusOut -ne '') {
    Add-Error $errors ("T30: distribution manifest is modified or untracked: {0}" -f $statusOut)
  }
  $psi2 = New-Object System.Diagnostics.ProcessStartInfo
  $psi2.FileName = 'git'
  $psi2.Arguments = '-C "' + $Root + '" diff --quiet HEAD -- ' + $manifestRel
  $psi2.UseShellExecute = $false
  $psi2.RedirectStandardOutput = $true
  $psi2.RedirectStandardError = $true
  $psi2.CreateNoWindow = $true
  $p2 = New-Object System.Diagnostics.Process
  $p2.StartInfo = $psi2
  [void]$p2.Start()
  [void]$p2.StandardOutput.ReadToEnd()
  $diffErr = $p2.StandardError.ReadToEnd().Trim()
  $p2.WaitForExit()
  if ($p2.ExitCode -ne 0) {
    Add-Error $errors ("T30: distribution manifest differs from HEAD: {0}" -f $diffErr)
  }
  try {
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    $script:ManifestReleaseVersion = [string]$manifest.releaseVersion
  } catch {
    Add-Error $errors ("T30: distribution manifest is not valid JSON: {0}" -f $_.Exception.Message)
  }
  return @($errors)
}

# ---------------------------------------------------------------------------
# Runner
# ---------------------------------------------------------------------------

$Checks = @(
  @{ Id = 'BR08B-T01'; Name = 'Five active profiles discovered'; Fn = { param($r) Test-T01 -Root $r } },
  @{ Id = 'BR08B-T02'; Name = 'PHP82 selects only PHP 8.2 payload'; Fn = { param($r) Test-T02 -Root $r } },
  @{ Id = 'BR08B-T03'; Name = 'PHP83 selects only PHP 8.3 payload'; Fn = { param($r) Test-T03 -Root $r } },
  @{ Id = 'BR08B-T04'; Name = 'PHP84 selects only PHP 8.4 payload'; Fn = { param($r) Test-T04 -Root $r } },
  @{ Id = 'BR08B-T05'; Name = 'PHP85 selects only PHP 8.5 payload'; Fn = { param($r) Test-T05 -Root $r } },
  @{ Id = 'BR08B-T06'; Name = 'Full selects all PHP runtimes and optional tools'; Fn = { param($r) Test-T06 -Root $r } },
  @{ Id = 'BR08B-T07'; Name = 'Missing profile selection rejected'; Fn = { param($r) Test-T07 -Root $r } },
  @{ Id = 'BR08B-T08'; Name = 'Conflicting profile selections rejected'; Fn = { param($r) Test-T08 -Root $r } },
  @{ Id = 'BR08B-T09'; Name = 'Unknown profile rejected'; Fn = { param($r) Test-T09 -Root $r } },
  @{ Id = 'BR08B-T10'; Name = 'Legacy wrappers retired'; Fn = { param($r) Test-T10 -Root $r } },
  @{ Id = 'BR08B-T11'; Name = 'Unique output filenames'; Fn = { param($r) Test-T11 -Root $r } },
  @{ Id = 'BR08B-T12'; Name = 'Consistent version identity'; Fn = { param($r) Test-T12 -Root $r } },
  @{ Id = 'BR08B-T13'; Name = 'Shared AppId and upgrade identity preserved'; Fn = { param($r) Test-T13 -Root $r } },
  @{ Id = 'BR08B-T14'; Name = 'Supported architecture declaration'; Fn = { param($r) Test-T14 -Root $r } },
  @{ Id = 'BR08B-T15'; Name = 'Common component selection'; Fn = { param($r) Test-T15 -Root $r } },
  @{ Id = 'BR08B-T16'; Name = 'Required PHP payload presence'; Fn = { param($r) Test-T16 -Root $r } },
  @{ Id = 'BR08B-T17'; Name = 'Optional component classification'; Fn = { param($r) Test-T17 -Root $r } },
  @{ Id = 'BR08B-T18'; Name = 'User configuration preservation'; Fn = { param($r) Test-T18 -Root $r } },
  @{ Id = 'BR08B-T19'; Name = 'Project directory preservation'; Fn = { param($r) Test-T19 -Root $r } },
  @{ Id = 'BR08B-T20'; Name = 'Database directory preservation'; Fn = { param($r) Test-T20 -Root $r } },
  @{ Id = 'BR08B-T21'; Name = 'Certificate preservation'; Fn = { param($r) Test-T21 -Root $r } },
  @{ Id = 'BR08B-T22'; Name = 'Recovery artifact preservation'; Fn = { param($r) Test-T22 -Root $r } },
  @{ Id = 'BR08B-T23'; Name = 'Missing compiler diagnostic'; Fn = { param($r) Test-T23 -Root $r } },
  @{ Id = 'BR08B-T24'; Name = 'Compiler failure propagation'; Fn = { param($r) Test-T24 -Root $r } },
  @{ Id = 'BR08B-T25'; Name = 'Installation path policy'; Fn = { param($r) Test-T25 -Root $r } },
  @{ Id = 'BR08B-T26'; Name = 'Unsupported transition handling'; Fn = { param($r) Test-T26 -Root $r } },
  @{ Id = 'BR08B-T27'; Name = 'No unsafe recursive removal'; Fn = { param($r) Test-T27 -Root $r } },
  @{ Id = 'BR08B-T28'; Name = 'No broad forced process termination'; Fn = { param($r) Test-T28 -Root $r } },
  @{ Id = 'BR08B-T29'; Name = 'No accidental release publication'; Fn = { param($r) Test-T29 -Root $r } },
  @{ Id = 'BR08B-T30'; Name = 'Distribution manifest unchanged'; Fn = { param($r) Test-T30 -Root $r } }
)

function New-FixtureRoot {
  $fixture = Join-Path $env:TEMP ('br08b-fixture-' + [Guid]::NewGuid().ToString('N'))
  $inst = Join-Path $fixture 'installer'
  New-Item -ItemType Directory -Path $inst -Force | Out-Null
  foreach ($file in @(Get-ChildItem -LiteralPath $script:InstallerDir -File | Where-Object { @('.iss', '.issinc', '.ps1', '.bat') -contains $_.Extension })) {
    Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $inst $file.Name)
  }
  $redistDir = Join-Path $inst 'redist'
  New-Item -ItemType Directory -Path $redistDir -Force | Out-Null
  New-Item -ItemType File -Path (Join-Path $redistDir 'vc_redist.x64.exe') -Force | Out-Null
  $srcDir = Join-Path $fixture 'src'
  New-Item -ItemType Directory -Path $srcDir -Force | Out-Null
  foreach ($name in @('UniWamp.dproj', 'UniWamp.dpr')) {
    $original = Join-Path (Join-Path $script:SourceRoot 'src') $name
    if (Test-Path -LiteralPath $original -PathType Leaf) {
      Copy-Item -LiteralPath $original -Destination (Join-Path $srcDir $name)
    }
  }
  return $fixture
}

function Replace-FileText {
  param([string]$Path, [string]$Old, [string]$New)
  $text = [System.IO.File]::ReadAllText($Path)
  if ($text.IndexOf($Old) -lt 0) {
    throw ("fixture mutation target not found in {0}: {1}" -f $Path, $Old.Substring(0, [Math]::Min(60, $Old.Length)))
  }
  $updated = $text.Replace($Old, $New)
  [System.IO.File]::WriteAllText($Path, $updated)
}

function Replace-FileRegex {
  param([string]$Path, [string]$Pattern, [string]$Replacement)
  $text = [System.IO.File]::ReadAllText($Path)
  if (-not [regex]::IsMatch($text, $Pattern)) {
    throw ("fixture mutation regex not found in {0}: {1}" -f $Path, $Pattern)
  }
  $updated = [regex]::Replace($text, $Pattern, $Replacement)
  [System.IO.File]::WriteAllText($Path, $updated)
}

function Invoke-NegativeControl {
  param([string]$Id, [string]$Description, [scriptblock]$Mutate, [scriptblock]$RunCheck)
  $fixture = $null
  try {
    $fixture = New-FixtureRoot
    & $Mutate $fixture
    $errors = @(& $RunCheck $fixture)
    if ($errors.Count -eq 0) {
      Write-Host ("{0} FAIL {1} - seeded violation was accepted" -f $Id, $Description)
      $script:ncFailed++
      return
    }
    $first = ($errors[0] -replace '\s+', ' ')
    Write-Host ("{0} PASS {1} - rejected: {2}" -f $Id, $Description, $first)
    $script:ncPassed++
  } catch {
    Write-Host ("{0} FAIL {1} - harness error: {2}" -f $Id, $Description, $_.Exception.Message)
    $script:ncFailed++
  } finally {
    if ($null -ne $fixture -and (Test-Path -LiteralPath $fixture)) {
      Remove-Item -LiteralPath $fixture -Recurse -Force
    }
  }
}

$total = 0
$passed = 0
$failed = 0

Write-Output ("RepoRoot: {0}" -f $RepoRoot)

foreach ($check in $Checks) {
  $total++
  try {
    $errors = @(& $check.Fn $RepoRoot)
  } catch {
    $errors = @("unhandled verifier exception: " + $_.Exception.Message)
  }
  if ($errors.Count -eq 0) {
    $passed++
    Write-Output ("{0} PASS {1}" -f $check.Id, $check.Name)
    if ($check.Id -eq 'BR08B-T30' -and $script:ManifestReleaseVersion) {
      Write-Output ("  INFO manifest releaseVersion='{0}' (left unchanged; BR08-C scope)" -f $script:ManifestReleaseVersion)
    }
  } else {
    $failed++
    Write-Output ("{0} FAIL {1}" -f $check.Id, $check.Name)
    foreach ($e in $errors) {
      Write-Output ("  - {0}" -f $e)
    }
  }
}

$script:ncFailed = 0
$script:ncPassed = 0

if ($NegativeControls) {
  Write-Output '--- Negative controls (synthetic fixture mutations) ---'
  $controls = @(
    @{
      Id = 'BR08B-NC01'; Description = 'T07 missing-profile guard removed';
      Mutate = {
        param($r)
        Replace-FileRegex -Path (Join-Path $r 'installer\UniWamp.Common.issinc') -Pattern '(?m)^\s*#error Missing installer profile selection[^\r\n]*' -Replacement '; missing-profile guard removed by negative control'
      };
      Check = { param($r) Test-T07 -Root $r }
    },
    @{
      Id = 'BR08B-NC02'; Description = 'T02 duplicate PHP82 source entry';
      Mutate = {
        param($r)
        Replace-FileText -Path (Join-Path $r 'installer\UniWamp.Common.issinc') -Old '#ifdef UniWampProfilePhp82' -New "#ifdef UniWampProfilePhp82`r`nSource: `"..\runtime\php\php82\*`"; DestDir: `"{app}\runtime\php\php82`"; Flags: recursesubdirs createallsubdirs ignoreversion"
      };
      Check = { param($r) Test-T02 -Root $r }
    },
    @{
      Id = 'BR08B-NC03'; Description = 'T02 PHP82 profile omits its PHP payload';
      Mutate = {
        param($r)
        Replace-FileText -Path (Join-Path $r 'installer\UniWamp.Common.issinc') -Old 'Source: "..\runtime\php\php82\*"; DestDir: "{app}\runtime\php\php82"; Flags: recursesubdirs createallsubdirs ignoreversion' -New '; PHP82 source removed by negative control'
      };
      Check = { param($r) Test-T02 -Root $r }
    },
    @{
      Id = 'BR08B-NC04'; Description = 'T11 output filename omits profile token';
      Mutate = {
        param($r)
        Replace-FileText -Path (Join-Path $r 'installer\UniWamp.Common.issinc') -Old 'OutputBaseFilename=UniWamp-{#UniWampSemanticVersion}-{#InstallerProfileName}-x64' -New 'OutputBaseFilename=UniWamp-{#UniWampSemanticVersion}-x64'
      };
      Check = { param($r) Test-T11 -Root $r }
    },
    @{
      Id = 'BR08B-NC05'; Description = 'T12 version identity mismatch';
      Mutate = {
        param($r)
        Replace-FileText -Path (Join-Path $r 'installer\UniWamp.Version.issinc') -Old '#define UniWampSemanticVersion "0.3.0-alpha"' -New '#define UniWampSemanticVersion "0.2.0-alpha"'
      };
      Check = { param($r) Test-T12 -Root $r }
    },
    @{
      Id = 'BR08B-NC06'; Description = 'T13 shared AppId changed';
      Mutate = {
        param($r)
        Replace-FileText -Path (Join-Path $r 'installer\UniWamp.Common.issinc') -Old 'AppId={{B1E4A0B5-4D8E-4D2A-8D1B-9D7D2A77F3C1}' -New 'AppId={{00000000-0000-0000-0000-000000000000}'
      };
      Check = { param($r) Test-T13 -Root $r }
    },
    @{
      Id = 'BR08B-NC07'; Description = 'T18 uninsneveruninstall removed from www';
      Mutate = {
        param($r)
        Replace-FileText -Path (Join-Path $r 'installer\UniWamp.Common.issinc') -Old 'Name: "{app}\www"; Flags: uninsneveruninstall' -New 'Name: "{app}\www"'
      };
      Check = { param($r) Test-T18 -Root $r }
    },
    @{
      Id = 'BR08B-NC08'; Description = 'T18 templates onlyifdoesntexist removed';
      Mutate = {
        param($r)
        Replace-FileText -Path (Join-Path $r 'installer\UniWamp.Common.issinc') -Old 'Source: "..\templates\*"; DestDir: "{app}\templates"; Flags: recursesubdirs createallsubdirs ignoreversion onlyifdoesntexist' -New 'Source: "..\templates\*"; DestDir: "{app}\templates"; Flags: recursesubdirs createallsubdirs ignoreversion'
      };
      Check = { param($r) Test-T18 -Root $r }
    },
    @{
      Id = 'BR08B-NC09'; Description = 'T20 MariaDB data excludes weakened';
      Mutate = {
        param($r)
        Replace-FileText -Path (Join-Path $r 'installer\UniWamp.Common.issinc') -Old 'Excludes: "data\*,data.bak-*,data_backup\*,my.ini,my.ini.bak*"' -New 'Excludes: "data.bak-*,data_backup\*,my.ini,my.ini.bak*"'
      };
      Check = { param($r) Test-T20 -Root $r }
    },
    @{
      Id = 'BR08B-NC10'; Description = 'T25 long-path rule weakened';
      Mutate = {
        param($r)
        Replace-FileText -Path (Join-Path $r 'installer\UniWamp.Common.issinc') -Old 'if Length(Path) > 240 then' -New 'if Length(Path) > 2400 then'
      };
      Check = { param($r) Test-T25 -Root $r }
    },
    @{
      Id = 'BR08B-NC11'; Description = 'T27 recursive UninstallDelete wildcard introduced';
      Mutate = {
        param($r)
        $path = Join-Path $r 'installer\UniWamp.Common.issinc'
        $text = [System.IO.File]::ReadAllText($path)
        $text += "`r`n[UninstallDelete]`r`nType: filesandordirs; Name: `"{app}\*`"`r`n"
        [System.IO.File]::WriteAllText($path, $text)
      };
      Check = { param($r) Test-T27 -Root $r }
    },
    @{
      Id = 'BR08B-NC12'; Description = 'T28 forced process termination introduced';
      Mutate = {
        param($r)
        $path = Join-Path $r 'installer\UniWamp.Common.issinc'
        $text = [System.IO.File]::ReadAllText($path)
        $text += "`r`nprocedure ForceStopAll(); begin Exec('taskkill.exe', '/F /IM httpd.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode); end;`r`n"
        [System.IO.File]::WriteAllText($path, $text)
      };
      Check = { param($r) Test-T28 -Root $r }
    },
    @{
      Id = 'BR08B-NC13'; Description = 'T17 retired Memcached payload reintroduced into Full';
      Mutate = {
        param($r)
        $path = Join-Path $r 'installer\UniWamp.Common.issinc'
        $text = [System.IO.File]::ReadAllText($path)
        $anchor = 'Source: "..\runtime\tools\redis\*"; DestDir: "{app}\runtime\tools\redis"; Flags: recursesubdirs createallsubdirs ignoreversion'
        $injected = "Source: `"..\runtime\tools\memcached\*`"; DestDir: `"{app}\runtime\tools\memcached`"; Flags: recursesubdirs createallsubdirs ignoreversion"
        $text = $text.Replace($anchor, $anchor + "`r`n" + $injected)
        [System.IO.File]::WriteAllText($path, $text)
      };
      Check = { param($r) Test-T17 -Root $r }
    }
  )

  foreach ($control in $controls) {
    Invoke-NegativeControl -Id $control.Id -Description $control.Description -Mutate $control.Mutate -RunCheck $control.Check
  }
  $total += ($script:ncPassed + $script:ncFailed)
  $passed += $script:ncPassed
  $failed += $script:ncFailed
}

Write-Output ("Summary: {0} found, {1} passed, {2} failed" -f $total, $passed, $failed)
if ($failed -gt 0) { exit 1 }
exit 0
