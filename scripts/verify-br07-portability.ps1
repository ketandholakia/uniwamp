<#
.SYNOPSIS
BR07-C real-consumer portability verification.

.DESCRIPTION
Generates disposable production configuration sets with tests\ConfigHarness.exe --generate-portability
for representative installation root paths (ASCII, spaces, Gujarati, Hindi, accented Unicode,
parentheses, ampersands) and checks each bundled consumer against them:
  - PHP CLI loads the generated php.ini through PHPRC and round-trips paths and Unicode text.
  - Apache httpd -t parses the generated httpd.conf (the server is never started).
  - MariaDB parses the generated mariadb.ini (mariadbd --verbose --help and my_print_defaults;
    the server is never started and no data directory is initialized).
  - cmd.exe runs the generated env.bat in a disposable child interpreter and reports the environment.

Every row is reported as PASS, FAIL, DEFERRED (executable unavailable) or UNSUPPORTED.
The script exits nonzero when a mandatory check fails, when the harness is missing, or when no
consumer check could run. Parent environment variables are only changed in child processes and are
verified unchanged afterwards. Only the unique temporary fixture directory created here is removed.
#>
[CmdletBinding()]
param(
    [string]$RepoRoot = '',
    [int]$TimeoutSeconds = 90,
    [switch]$SelfTest
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    $RepoRoot = Split-Path -Parent $PSScriptRoot
}
$RepoRoot = [System.IO.Path]::GetFullPath($RepoRoot)

$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:StrictUtf8 = New-Object System.Text.UTF8Encoding($false, $true)
$script:Ascii = [System.Text.Encoding]::ASCII
$script:Results = New-Object System.Collections.ArrayList

function ConvertFrom-CodePoints {
    param([int[]]$CodePoints)
    return -join ($CodePoints | ForEach-Object { [char]$_ })
}

function Add-Result {
    param([string]$Consumer, [string]$PhpVersion, [string]$PathKind, [string]$Status, [string]$Detail)
    [void]$script:Results.Add([pscustomobject]@{
        Consumer = $Consumer
        PhpVersion = $PhpVersion
        PathKind = $PathKind
        Status = $Status
        Detail = $Detail
    })
    $suffix = ''
    if ($PhpVersion -ne '') { $suffix = ' php=' + $PhpVersion }
    Write-Host ('BR07-PORT [{0}] {1}{2} root={3} - {4}' -f $Status, $Consumer, $suffix, $PathKind, $Detail)
}

function Normalize-WinPath {
    param([string]$Value)
    if ($null -eq $Value) { return '' }
    $trimmed = ([string]$Value).Trim()
    if ($trimmed.Length -ge 2 -and $trimmed.StartsWith('"') -and $trimmed.EndsWith('"')) {
        $trimmed = $trimmed.Substring(1, $trimmed.Length - 2)
    }
    if ($trimmed -eq '') { return '' }
    $trimmed = $trimmed -replace '/', '\'
    try {
        $full = [System.IO.Path]::GetFullPath($trimmed)
        return $full.TrimEnd('\')
    } catch {
        return $trimmed.TrimEnd('\')
    }
}

function Test-SamePath {
    param([string]$Actual, [string]$Expected)
    $a = Normalize-WinPath $Actual
    $e = Normalize-WinPath $Expected
    if ($a -eq '' -or $e -eq '') { return $false }
    return [string]::Equals($a, $e, [System.StringComparison]::OrdinalIgnoreCase)
}

function Quote-Argument {
    param([string]$Value)
    if ($null -eq $Value) { $Value = '' }
    if ($Value.Length -gt 0 -and $Value -notmatch '[\s"]') { return $Value }
    $escaped = [regex]::Replace($Value, '(\\*)"', '$1$1\"')
    $escaped = [regex]::Replace($escaped, '(\\+)$', '$1$1')
    return '"' + $escaped + '"'
}

function Invoke-Native {
    param(
        [string]$FilePath,
        [string]$ArgumentLine,
        [hashtable]$Environment = @{},
        [string]$WorkingDirectory = '',
        [int]$TimeoutSeconds = 90
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = $ArgumentLine
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $script:Utf8NoBom
    $psi.StandardErrorEncoding = $script:Utf8NoBom
    if ($WorkingDirectory -ne '') { $psi.WorkingDirectory = $WorkingDirectory }
    if ($null -ne $Environment) {
        foreach ($key in $Environment.Keys) {
            $psi.EnvironmentVariables[[string]$key] = [string]$Environment[$key]
        }
    }
    $process = $null
    $timedOut = $false
    $exitCode = -1
    $stdOut = ''
    $stdErr = ''
    try {
        $process = [System.Diagnostics.Process]::Start($psi)
        $outTask = $process.StandardOutput.ReadToEndAsync()
        $errTask = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            $timedOut = $true
            try { $process.Kill() } catch { }
            try { [void]$process.WaitForExit(5000) } catch { }
        } else {
            $process.WaitForExit()
            $exitCode = $process.ExitCode
        }
        try { if ($outTask.Wait(5000)) { $stdOut = $outTask.Result } } catch { }
        try { if ($errTask.Wait(5000)) { $stdErr = $errTask.Result } } catch { }
    } catch {
        $stdErr = 'start failed: ' + $_.Exception.Message
    } finally {
        if ($null -ne $process) {
            try { $process.Dispose() } catch { }
        }
    }
    return [pscustomobject]@{
        TimedOut = $timedOut
        ExitCode = $exitCode
        StdOut = $stdOut
        StdErr = $stdErr
    }
}

function Get-FirstLine {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    foreach ($line in ($Text -split "`r?`n")) {
        if ($line.Trim().Length -gt 0) { return $line.Trim() }
    }
    return ''
}

function Short-Text {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    $single = ($Text -replace "`r?`n", ' ').Trim()
    if ($single.Length -gt 180) { return $single.Substring(0, 180) + '...' }
    return $single
}

function Test-Utf8File {
    param([string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $text = ''
    $valid = $true
    try { $text = $script:StrictUtf8.GetString($bytes) } catch { $valid = $false }
    return [pscustomobject]@{ HasBom = $hasBom; ValidUtf8 = $valid; Text = $text }
}

function Read-IniValues {
    param([string]$Path)
    $values = @{}
    foreach ($line in [System.IO.File]::ReadAllLines($Path, $script:Utf8NoBom)) {
        if ($line -match '^\s*([A-Za-z0-9_-]+)\s*=\s*(.*?)\s*$') {
            $key = $Matches[1].ToLowerInvariant()
            $val = $Matches[2].Trim()
            if ($val.Length -ge 2 -and $val.StartsWith('"') -and $val.EndsWith('"')) {
                $val = $val.Substring(1, $val.Length - 2)
            }
            $values[$key] = $val
        }
    }
    return $values
}

function Convert-DisplayFlag {
    param([string]$Value)
    if ($null -eq $Value) { return '' }
    $v = $Value.Trim().ToLowerInvariant()
    if ($v -eq 'on' -or $v -eq '1' -or $v -eq 'true' -or $v -eq 'yes') { return '1' }
    if ($v -eq 'off' -or $v -eq '0' -or $v -eq '' -or $v -eq 'false' -or $v -eq 'no') { return '' }
    return $v
}

function Get-EnvironmentSnapshot {
    $snap = @{}
    foreach ($entry in [System.Environment]::GetEnvironmentVariables().GetEnumerator()) {
        $snap[[string]$entry.Key] = [string]$entry.Value
    }
    return $snap
}

function Compare-EnvironmentSnapshot {
    param($Before, $After)
    if ($Before.Count -ne $After.Count) { return $false }
    foreach ($key in $Before.Keys) {
        if (-not $After.ContainsKey($key)) { return $false }
        if ([string]$Before[$key] -cne [string]$After[$key]) { return $false }
    }
    return $true
}

function Test-PhpConsumer {
    param(
        [string]$Root,
        [string]$PhpVersion,
        [string]$PhpExe,
        [string]$ProbePath,
        [string]$UnicodeText,
        [string]$UnicodeFile,
        [int]$TimeoutSeconds
    )
    $genDir = Join-Path $Root 'config\generated'
    $iniPath = Join-Path $genDir 'php.ini'
    $fileInfo = Test-Utf8File $iniPath
    if ($fileInfo.HasBom -or -not $fileInfo.ValidUtf8) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'php.ini must be BOM-free valid UTF-8' }
    }
    $ini = Read-IniValues $iniPath
    $expectedExtDir = Join-Path $Root ('runtime\php\' + $PhpVersion + '\ext')
    $expectedTmp = Join-Path $Root 'tmp'
    $expectedErrorLog = Join-Path $Root 'logs\php-error.log'
    if (-not (Test-SamePath ([string]$ini['extension_dir']) $expectedExtDir)) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'php.ini extension_dir mismatch: ' + [string]$ini['extension_dir'] }
    }
    if (-not (Test-SamePath ([string]$ini['sys_temp_dir']) $expectedTmp)) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'php.ini sys_temp_dir mismatch: ' + [string]$ini['sys_temp_dir'] }
    }
    if (-not (Test-SamePath ([string]$ini['upload_tmp_dir']) $expectedTmp)) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'php.ini upload_tmp_dir mismatch: ' + [string]$ini['upload_tmp_dir'] }
    }
    if (-not (Test-SamePath ([string]$ini['error_log']) $expectedErrorLog)) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'php.ini error_log mismatch: ' + [string]$ini['error_log'] }
    }
    $envs = @{ BR07_UNI_FILE = $UnicodeFile }
    $run = Invoke-Native -FilePath $PhpExe -ArgumentLine ('-c "config/generated/php.ini" ' + (Quote-Argument $ProbePath)) -Environment $envs -WorkingDirectory $Root -TimeoutSeconds $TimeoutSeconds
    if ($run.TimedOut) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'PHP probe timed out' }
    }
    if ($run.ExitCode -ne 0) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('PHP probe exit ' + $run.ExitCode + ' err=' + (Short-Text $run.StdErr) + ' out=' + (Short-Text $run.StdOut)) }
    }
    $data = $null
    try { $data = $run.StdOut | ConvertFrom-Json } catch { $data = $null }
    if ($null -eq $data) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'PHP probe output was not JSON: ' + (Short-Text $run.StdOut) }
    }
    if (-not (Test-SamePath ([string]$data.ini_loaded) $iniPath)) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('PHP loaded ini ' + [string]$data.ini_loaded + ' expected ' + $iniPath) }
    }
    if (-not (Test-SamePath ([string]$data.extension_dir) ([string]$ini['extension_dir']))) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('PHP extension_dir ' + [string]$data.extension_dir + ' does not match php.ini') }
    }
    if (-not (Test-SamePath ([string]$data.sys_temp_dir) ([string]$ini['sys_temp_dir']))) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('PHP sys_temp_dir ' + [string]$data.sys_temp_dir + ' does not match php.ini') }
    }
    if (-not (Test-SamePath ([string]$data.upload_tmp_dir) ([string]$ini['upload_tmp_dir']))) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('PHP upload_tmp_dir ' + [string]$data.upload_tmp_dir + ' does not match php.ini') }
    }
    if (-not (Test-SamePath ([string]$data.error_log) ([string]$ini['error_log']))) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('PHP error_log ' + [string]$data.error_log + ' does not match php.ini') }
    }
    if ([string]$data.memory_limit -ne [string]$ini['memory_limit']) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('PHP memory_limit ' + [string]$data.memory_limit + ' does not match php.ini') }
    }
    if ((Convert-DisplayFlag ([string]$data.display_errors)) -ne (Convert-DisplayFlag ([string]$ini['display_errors']))) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('PHP display_errors ' + [string]$data.display_errors + ' does not match php.ini') }
    }
    $expectedBytes = $script:Utf8NoBom.GetByteCount($UnicodeText)
    if ([string]$data.unicode_text -cne $UnicodeText) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'PHP Unicode file round-trip mismatch' }
    }
    if ([int]$data.unicode_bytes -ne $expectedBytes) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('PHP Unicode byte length ' + [int]$data.unicode_bytes + ' expected ' + $expectedBytes) }
    }
    return [pscustomobject]@{ Status = 'PASS'; Detail = 'php.ini loaded via -c from the installation root; paths, values and Unicode text round-trip' }
}

function Test-ApacheConsumer {
    param(
        [string]$Root,
        [string]$RepoRoot,
        [string]$PhpVersion,
        [string]$HttpdExe,
        [int]$TimeoutSeconds
    )
    $genDir = Join-Path $Root 'config\generated'
    $confPath = Join-Path $genDir 'httpd.conf'
    $fileInfo = Test-Utf8File $confPath
    if ($fileInfo.HasBom -or -not $fileInfo.ValidUtf8) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'httpd.conf must be BOM-free valid UTF-8' }
    }
    $vhostsPath = Join-Path $genDir 'httpd-vhosts.conf'
    $vhostsInfo = Test-Utf8File $vhostsPath
    if ($vhostsInfo.HasBom -or -not $vhostsInfo.ValidUtf8) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'httpd-vhosts.conf must be BOM-free valid UTF-8' }
    }
    $text = $fileInfo.Text
    $expectedLines = @(
        ('ServerRoot "' + (Join-Path $Root 'runtime\apache') + '"'),
        ('PidFile "' + (Join-Path $Root 'logs\httpd.pid') + '"'),
        ('DocumentRoot "' + (Join-Path $Root 'www') + '"'),
        ('ErrorLog "' + (Join-Path $Root 'logs\apache-error.log') + '"'),
        ('CustomLog "' + (Join-Path $Root 'logs\apache-access.log') + '" common'),
        ('PHPIniDir "' + $genDir + '"'),
        ('IncludeOptional "' + $vhostsPath + '"')
    )
    foreach ($expectedLine in $expectedLines) {
        if (-not $text.Contains($expectedLine)) {
            return [pscustomobject]@{ Status = 'FAIL'; Detail = 'httpd.conf missing or misquoted directive: ' + $expectedLine }
        }
    }
    $expectedModuleName = 'php_module'
    $dllName = 'php8apache2_4.dll'
    if ($PhpVersion -like 'php7*') {
        $expectedModuleName = 'php7_module'
        $dllName = 'php7apache2_4.dll'
    }
    $moduleDll = Join-Path $RepoRoot ('runtime\php\' + $PhpVersion + '\' + $dllName)
    if (-not (Test-Path -LiteralPath $moduleDll -PathType Leaf)) {
        return [pscustomobject]@{ Status = 'DEFERRED'; Detail = ('Apache PHP module DLL unavailable: ' + $moduleDll) }
    }
    $expectedModuleLine = 'LoadModule ' + $expectedModuleName + ' "' + $moduleDll + '"'
    if (-not $text.Contains($expectedModuleLine)) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'httpd.conf PHP module directive mismatch: ' + $expectedModuleLine }
    }
    $run = Invoke-Native -FilePath $HttpdExe -ArgumentLine ('-t -f ' + (Quote-Argument $confPath)) -TimeoutSeconds $TimeoutSeconds
    $combined = ($run.StdOut + "`n" + $run.StdErr)
    if ($run.TimedOut) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'httpd -t timed out' }
    }
    if ($run.ExitCode -ne 0 -or $combined -notmatch 'Syntax OK') {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('httpd -t rejected configuration: exit=' + $run.ExitCode + ' ' + (Short-Text $combined)) }
    }
    return [pscustomobject]@{ Status = 'PASS'; Detail = 'httpd -t accepted generated httpd.conf (server not started)' }
}

function Test-MariaDbConsumer {
    param(
        [string]$Root,
        [string]$MariaDbExe,
        [string]$DefaultsExe,
        [int]$TimeoutSeconds
    )
    $genDir = Join-Path $Root 'config\generated'
    $iniPath = Join-Path $genDir 'mariadb.ini'
    $fileInfo = Test-Utf8File $iniPath
    if ($fileInfo.HasBom -or -not $fileInfo.ValidUtf8) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'mariadb.ini must be BOM-free valid UTF-8' }
    }
    $rootFwd = $Root.Replace('\', '/')
    $expected = @{
        'basedir' = $rootFwd + '/runtime/mariadb'
        'datadir' = $rootFwd + '/runtime/mariadb/data'
        'tmpdir' = $rootFwd + '/tmp'
        'socket' = $rootFwd + '/tmp/mariadb.sock'
        'pid-file' = $rootFwd + '/logs/mariadb.pid'
        'log-error' = $rootFwd + '/logs/mariadb-error.log'
    }
    $ini = Read-IniValues $iniPath
    foreach ($key in @('basedir', 'datadir', 'tmpdir', 'socket', 'pid-file', 'log-error')) {
        $actual = ''
        if ($ini.ContainsKey($key)) { $actual = [string]$ini[$key] }
        if (-not [string]::Equals($actual.Replace('\', '/'), $expected[$key], [System.StringComparison]::OrdinalIgnoreCase)) {
            return [pscustomobject]@{ Status = 'FAIL'; Detail = ('mariadb.ini ' + $key + ' mismatch: ' + $actual) }
        }
    }
    $dataDir = Join-Path $Root 'runtime\mariadb\data'
    $entriesBefore = @()
    if (Test-Path -LiteralPath $dataDir -PathType Container) {
        $entriesBefore = @(Get-ChildItem -LiteralPath $dataDir -Force)
    }
    if ($entriesBefore.Count -ne 0) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'fixture data directory was not empty before MariaDB parse' }
    }
    $helpRun = Invoke-Native -FilePath $MariaDbExe -ArgumentLine ('--defaults-file=' + (Quote-Argument $iniPath) + ' --verbose --help') -TimeoutSeconds $TimeoutSeconds
    if ($helpRun.TimedOut) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'mariadbd --help timed out' }
    }
    if ($helpRun.ExitCode -ne 0) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('mariadbd rejected mariadb.ini: exit=' + $helpRun.ExitCode + ' ' + (Short-Text ($helpRun.StdOut + ' ' + $helpRun.StdErr))) }
    }
    $defaultsRun = Invoke-Native -FilePath $DefaultsExe -ArgumentLine ('--defaults-file=' + (Quote-Argument $iniPath) + ' mysqld') -TimeoutSeconds $TimeoutSeconds
    if ($defaultsRun.TimedOut -or $defaultsRun.ExitCode -ne 0) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('my_print_defaults failed: exit=' + $defaultsRun.ExitCode + ' ' + (Short-Text ($defaultsRun.StdOut + ' ' + $defaultsRun.StdErr))) }
    }
    $parsed = @{}
    foreach ($line in ($defaultsRun.StdOut -split "`r?`n")) {
        $trimmed = $line.Trim()
        if ($trimmed -match '^--([A-Za-z0-9_-]+)=(.*)$') {
            $key = $Matches[1].ToLowerInvariant()
            $value = $Matches[2]
            if ($value.Length -ge 2 -and $value.StartsWith('"') -and $value.EndsWith('"')) {
                $value = $value.Substring(1, $value.Length - 2)
            }
            $parsed[$key] = $value
        }
    }
    foreach ($key in @('basedir', 'datadir', 'tmpdir', 'socket', 'pid-file', 'log-error')) {
        if (-not $parsed.ContainsKey($key)) {
            return [pscustomobject]@{ Status = 'FAIL'; Detail = ('my_print_defaults did not report ' + $key) }
        }
        $actual = ([string]$parsed[$key]).Replace('\', '/')
        if (-not [string]::Equals($actual, $expected[$key], [System.StringComparison]::OrdinalIgnoreCase)) {
            return [pscustomobject]@{ Status = 'FAIL'; Detail = ('MariaDB consumer value for ' + $key + ' mismatch: ' + [string]$parsed[$key]) }
        }
    }
    if (-not $parsed.ContainsKey('port')) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'my_print_defaults did not report port' }
    }
    if ([string]$parsed['port'] -ne [string]$ini['port']) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('MariaDB consumer port mismatch: ' + [string]$parsed['port'] + ' vs ' + [string]$ini['port']) }
    }
    $entriesAfter = @()
    if (Test-Path -LiteralPath $dataDir -PathType Container) {
        $entriesAfter = @(Get-ChildItem -LiteralPath $dataDir -Force)
    }
    if ($entriesAfter.Count -ne 0) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'MariaDB parse created files in the fixture data directory' }
    }
    return [pscustomobject]@{ Status = 'PASS'; Detail = 'mariadb.ini parsed by mariadbd and my_print_defaults; socket, pid-file and log-error match (server not started)' }
}

function Test-EnvBatConsumer {
    param(
        [string]$Root,
        [string]$PhpVersion,
        [string]$NodeExe,
        [string]$EnvProbePath,
        [string]$DumpJsPath,
        [string]$ProbeDir,
        [int]$TimeoutSeconds
    )
    $genDir = Join-Path $Root 'config\generated'
    $envBatPath = Join-Path $genDir 'env.bat'
    $fileInfo = Test-Utf8File $envBatPath
    if ($fileInfo.HasBom -or -not $fileInfo.ValidUtf8) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'env.bat must be BOM-free valid UTF-8' }
    }
    $text = $fileInfo.Text
    if ([regex]::IsMatch($text, "(?<!`r)`n") -or [regex]::IsMatch($text, "`r(?!`n)")) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'env.bat must use CRLF line endings only' }
    }
    $lines = @($text -split "`r`n")
    foreach ($line in $lines) {
        $checkLine = $line.TrimStart()
        if ($checkLine -eq '') { continue }
        $ok = $false
        if ($checkLine -ceq '@echo off') { $ok = $true }
        elseif ($checkLine -ceq 'chcp 65001 >nul') { $ok = $true }
        elseif ($checkLine -ceq 'color 0A') { $ok = $true }
        elseif ($checkLine -clike 'title *') { $ok = $true }
        elseif ($checkLine -clike 'set "*' -and $checkLine.EndsWith('"')) { $ok = $true }
        elseif ($checkLine -ceq 'if "%UNIWAMP_NODE_VERSION%"=="" (') { $ok = $true }
        elseif ($checkLine -ceq ') else (') { $ok = $true }
        elseif ($checkLine -ceq ')') { $ok = $true }
        elseif ($checkLine -clike 'echo *' -or $checkLine -ceq 'echo.') { $ok = $true }
        elseif ($checkLine -clike 'cd /d "*' -and $checkLine.EndsWith('"')) { $ok = $true }
        if (-not $ok) {
            return [pscustomobject]@{ Status = 'FAIL'; Detail = ('env.bat contains unexpected directive: ' + (Short-Text $checkLine)) }
        }
        if ($checkLine -clike 'echo *') {
            foreach ($match in [regex]::Matches($checkLine, '%([A-Z0-9_]+)%')) {
                $name = $match.Groups[1].Value
                if ($name -eq 'UNIWAMP_PHP_VERSION' -or $name -eq 'UNIWAMP_NODE_VERSION') { continue }
                if ($checkLine.IndexOf('"' + $match.Value + '"') -lt 0) {
                    return [pscustomobject]@{ Status = 'FAIL'; Detail = ('env.bat echo line does not quote path variable ' + $match.Value + ': ' + (Short-Text $checkLine)) }
                }
            }
        }
    }
    $envLogPath = Join-Path $ProbeDir 'env_call.log'
    if (Test-Path -LiteralPath $envLogPath) {
        Remove-Item -LiteralPath $envLogPath -Force
    }
    $childEnv = @{
        BR07_ENVBAT = $envBatPath
        BR07_ENVLOG = $envLogPath
        BR07_NODE = $NodeExe
        BR07_DUMPJS = $DumpJsPath
        BR07_PARENT_MARKER = 'br07-parent-marker'
    }
    $cmdExe = Join-Path $env:SystemRoot 'System32\cmd.exe'
    if (-not (Test-Path -LiteralPath $cmdExe -PathType Leaf)) { $cmdExe = 'cmd.exe' }
    $run = Invoke-Native -FilePath $cmdExe -ArgumentLine ('/d /c ' + (Quote-Argument $EnvProbePath)) -Environment $childEnv -TimeoutSeconds $TimeoutSeconds
    if ($run.TimedOut) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'env.bat probe timed out' }
    }
    if ($run.ExitCode -ne 0) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('env.bat probe exit ' + $run.ExitCode + ' err=' + (Short-Text $run.StdErr)) }
    }
    if (-not (Test-Path -LiteralPath $envLogPath -PathType Leaf)) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'env.bat probe log was not written' }
    }
    $logText = $script:Utf8NoBom.GetString([System.IO.File]::ReadAllBytes($envLogPath))
    foreach ($marker in @('not recognized', 'unexpected at this time', 'cannot find the path', 'The system cannot', 'Access is denied')) {
        if ($logText.IndexOf($marker, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
            return [pscustomobject]@{ Status = 'FAIL'; Detail = ('env.bat execution error: ' + (Short-Text $logText)) }
        }
    }
    if ($logText -notmatch 'ENV_CALL_ERRORLEVEL=0') {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('env.bat call did not end with errorlevel 0: ' + (Short-Text $logText)) }
    }
    $dump = $null
    try { $dump = $run.StdOut | ConvertFrom-Json } catch { $dump = $null }
    if ($null -eq $dump) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('env dump output was not JSON: ' + (Short-Text $run.StdOut)) }
    }
    $expectedEnv = @(
        @{ Name = 'UNIWAMP_ROOT'; Path = $Root },
        @{ Name = 'UNIWAMP_DOCROOT'; Path = (Join-Path $Root 'www') },
        @{ Name = 'UNIWAMP_MARIADB_BIN'; Path = (Join-Path $Root 'runtime\mariadb\bin') },
        @{ Name = 'PHPRC'; Path = $genDir },
        @{ Name = 'PHP_HOME'; Path = (Join-Path $Root ('runtime\php\' + $PhpVersion)) },
        @{ Name = 'PHP_BIN'; Path = (Join-Path $Root ('runtime\php\' + $PhpVersion)) },
        @{ Name = 'NODE_HOME'; Path = (Join-Path $Root 'runtime\nodejs\node18') },
        @{ Name = 'NODE_BIN'; Path = (Join-Path $Root 'runtime\nodejs\node18') },
        @{ Name = 'COMPOSER_HOME'; Path = (Join-Path $Root 'runtime\tools\composer') },
        @{ Name = 'GIT_HOME'; Path = (Join-Path $Root 'runtime\tools\git') }
    )
    foreach ($item in $expectedEnv) {
        $actual = $dump.($item.Name)
        if ($null -eq $actual) {
            return [pscustomobject]@{ Status = 'FAIL'; Detail = ('env.bat did not set ' + $item.Name) }
        }
        if (-not (Test-SamePath ([string]$actual) $item.Path)) {
            return [pscustomobject]@{ Status = 'FAIL'; Detail = ('env.bat value ' + $item.Name + '=' + [string]$actual + ' expected ' + $item.Path) }
        }
    }
    if ([string]$dump.UNIWAMP_PHP_VERSION -ne $PhpVersion) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('env.bat UNIWAMP_PHP_VERSION=' + [string]$dump.UNIWAMP_PHP_VERSION) }
    }
    if ([string]$dump.UNIWAMP_NODE_VERSION -ne 'node18') {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = ('env.bat UNIWAMP_NODE_VERSION=' + [string]$dump.UNIWAMP_NODE_VERSION) }
    }
    if ([string]$dump.BR07_PARENT_MARKER -ne 'br07-parent-marker') {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'env.bat child process lost the parent marker variable' }
    }
    $pathValue = [string]$dump.PATH
    foreach ($segment in @(
        (Join-Path $Root ('runtime\php\' + $PhpVersion)),
        (Join-Path $Root 'runtime\nodejs\node18'),
        (Join-Path $Root 'runtime\tools\composer'),
        (Join-Path $Root 'runtime\tools\git\cmd'),
        (Join-Path $Root 'runtime\mariadb\bin')
    )) {
        if ($pathValue.IndexOf($segment, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) {
            return [pscustomobject]@{ Status = 'FAIL'; Detail = ('env.bat PATH missing ' + $segment) }
        }
    }
    $parentPath = [string]$env:PATH
    if (-not $pathValue.EndsWith($parentPath, [System.StringComparison]::OrdinalIgnoreCase)) {
        return [pscustomobject]@{ Status = 'FAIL'; Detail = 'env.bat PATH did not preserve the inherited PATH' }
    }
    return [pscustomobject]@{ Status = 'PASS'; Detail = 'env.bat executed in a child cmd.exe; values and PATH round-tripped' }
}

function Get-VerifierExitCode {
    param([int]$Pass, [int]$Fail)
    if ($Fail -gt 0) { return 1 }
    if ($Pass -eq 0) { return 2 }
    return 0
}

function Invoke-VerifierSelfTest {
    $controls = New-Object System.Collections.ArrayList
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('UniWamp-BR07D-SelfTest-' + [guid]::NewGuid().ToString('N'))
    try {
        [void][System.IO.Directory]::CreateDirectory($tempRoot)

        $samePathResult = Test-SamePath 'C:\root\tmp' 'C:\root\tmp-wrong'
        [void]$controls.Add(@{ Name = 'wrong-expected-path'; Passed = (-not $samePathResult); Detail = 'Test-SamePath rejects a wrong expected directory' })

        $bomFile = Join-Path $tempRoot 'bom-php.ini'
        [System.IO.File]::WriteAllText($bomFile, 'memory_limit=128M', (New-Object System.Text.UTF8Encoding($true)))
        $bomInfo = Test-Utf8File $bomFile
        [void]$controls.Add(@{ Name = 'wrong-consumer-encoding'; Passed = $bomInfo.HasBom; Detail = 'Test-Utf8File rejects a BOM-prefixed php.ini' })

        $fixtureRoot = Join-Path $tempRoot 'fixture root'
        $genDir = Join-Path $fixtureRoot 'config\generated'
        [void][System.IO.Directory]::CreateDirectory($genDir)
        [void][System.IO.Directory]::CreateDirectory((Join-Path $fixtureRoot 'logs'))
        $iniText = @(
            ('extension_dir="' + (Join-Path $fixtureRoot 'runtime\php\php82\ext') + '"')
            ('sys_temp_dir="' + (Join-Path $fixtureRoot 'tmp') + '"')
            ('upload_tmp_dir="' + (Join-Path $fixtureRoot 'tmp') + '"')
            ('error_log="' + (Join-Path $fixtureRoot 'logs\php-error.log') + '"')
        ) -join "`r`n"
        $iniPath = Join-Path $genDir 'php.ini'
        [System.IO.File]::WriteAllText($iniPath, $iniText, $script:Utf8NoBom)
        $unicodeFile = Join-Path $fixtureRoot 'logs\unicode.txt'
        [System.IO.File]::WriteAllText($unicodeFile, 'probe', $script:Utf8NoBom)
        $fakeExe = Join-Path $env:SystemRoot 'System32\where.exe'
        $nonzeroResult = Test-PhpConsumer -Root $fixtureRoot -PhpVersion 'php82' -PhpExe $fakeExe -ProbePath 'probe.php' -UnicodeText 'probe' -UnicodeFile $unicodeFile -TimeoutSeconds 15
        [void]$controls.Add(@{ Name = 'nonzero-consumer-exit'; Passed = ($nonzeroResult.Status -eq 'FAIL' -and $nonzeroResult.Detail -like 'PHP probe exit*'); Detail = 'nonzero consumer exit is reported as FAIL: ' + (Short-Text $nonzeroResult.Detail) })

        $missingExe = Join-Path $fixtureRoot 'missing-php.exe'
        $missingResult = Test-PhpConsumer -Root $fixtureRoot -PhpVersion 'php82' -PhpExe $missingExe -ProbePath 'probe.php' -UnicodeText 'probe' -UnicodeFile $unicodeFile -TimeoutSeconds 15
        [void]$controls.Add(@{ Name = 'missing-consumer-executable'; Passed = ($missingResult.Status -eq 'FAIL'); Detail = 'missing consumer executable is reported as FAIL: ' + (Short-Text $missingResult.Detail) })

        [void]$controls.Add(@{ Name = 'zero-executed-checks'; Passed = ((Get-VerifierExitCode -Pass 0 -Fail 0) -eq 2); Detail = 'zero executed checks exits 2' })
        [void]$controls.Add(@{ Name = 'nonzero-exit-propagates'; Passed = ((Get-VerifierExitCode -Pass 0 -Fail 1) -eq 1); Detail = 'consumer failure exits 1' })
        [void]$controls.Add(@{ Name = 'clean-run-exits-zero'; Passed = ((Get-VerifierExitCode -Pass 1 -Fail 0) -eq 0); Detail = 'at least one passing row exits 0' })
    } finally {
        if (Test-Path -LiteralPath $tempRoot) {
            try { Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction Stop } catch { }
        }
    }
    $failed = @($controls | Where-Object { -not $_.Passed }).Count
    foreach ($control in $controls) {
        $label = 'PASS'
        if (-not $control.Passed) { $label = 'FAIL' }
        Write-Host ('BR07-PORT NEGATIVE-CONTROL [{0}] {1} - {2}' -f $label, $control.Name, $control.Detail)
    }
    Write-Host ('BR07-PORT SELFTEST controls={0} failed={1}' -f $controls.Count, $failed)
    if ($failed -gt 0) { return 1 }
    return 0
}

if ($SelfTest) {
    exit (Invoke-VerifierSelfTest)
}

$parentEnvironmentBefore = Get-EnvironmentSnapshot
$fixtureBase = Join-Path ([System.IO.Path]::GetTempPath()) ('UniWamp-BR07C-' + [guid]::NewGuid().ToString('N').Substring(0, 10))
$harnessPath = Join-Path $RepoRoot 'tests\ConfigHarness.exe'

try {
    if (-not (Test-Path -LiteralPath $harnessPath -PathType Leaf)) {
        Add-Result 'harness' '' '-' 'FAIL' 'tests\ConfigHarness.exe not found; build it with tests\build-config-harness.bat'
    } else {
        $phpRoot = Join-Path $RepoRoot 'runtime\php'
        $discoveredPhp = @()
        if (Test-Path -LiteralPath $phpRoot -PathType Container) {
            $discoveredPhp = @(Get-ChildItem -LiteralPath $phpRoot -Directory | Where-Object { $_.Name -like 'php*' } | Sort-Object Name | ForEach-Object { $_.Name })
        }
        $candidatePhp = New-Object System.Collections.ArrayList
        foreach ($name in $discoveredPhp) { [void]$candidatePhp.Add($name) }
        if (-not $candidatePhp.Contains('php74')) { [void]$candidatePhp.Add('php74') }
        $sortedPhp = @($candidatePhp | Sort-Object)

        $phpRuntime = @{}
        foreach ($ver in $sortedPhp) {
            $exe = Join-Path $phpRoot ($ver + '\php.exe')
            if (Test-Path -LiteralPath $exe -PathType Leaf) {
                $res = Invoke-Native -FilePath $exe -ArgumentLine '-v' -TimeoutSeconds 30
                $line = Get-FirstLine $res.StdOut
                $phpRuntime[$ver] = @{ Exe = $exe; Available = $true; VersionLine = $line }
                Write-Host ('BR07-PORT RUNTIME {0}={1}' -f $ver, $line)
            } else {
                $phpRuntime[$ver] = @{ Exe = $exe; Available = $false; VersionLine = '' }
                Write-Host ('BR07-PORT RUNTIME {0}=unavailable' -f $ver)
            }
        }

        $apacheExe = Join-Path $RepoRoot 'runtime\apache\bin\httpd.exe'
        $apacheAvailable = Test-Path -LiteralPath $apacheExe -PathType Leaf
        if ($apacheAvailable) {
            $res = Invoke-Native -FilePath $apacheExe -ArgumentLine '-v' -TimeoutSeconds 30
            Write-Host ('BR07-PORT RUNTIME apache=' + (Get-FirstLine $res.StdOut))
        } else {
            Write-Host 'BR07-PORT RUNTIME apache=unavailable'
        }

        $mariadbdExe = Join-Path $RepoRoot 'runtime\mariadb\bin\mariadbd.exe'
        $mariadbDefaultsExe = Join-Path $RepoRoot 'runtime\mariadb\bin\my_print_defaults.exe'
        $mariadbAvailable = (Test-Path -LiteralPath $mariadbdExe -PathType Leaf) -and (Test-Path -LiteralPath $mariadbDefaultsExe -PathType Leaf)
        if ($mariadbAvailable) {
            $res = Invoke-Native -FilePath $mariadbdExe -ArgumentLine '--version' -TimeoutSeconds 30
            Write-Host ('BR07-PORT RUNTIME mariadb=' + (Get-FirstLine ($res.StdOut + ' ' + $res.StdErr)))
        } else {
            Write-Host 'BR07-PORT RUNTIME mariadb=unavailable'
        }

        $nodeExe = ''
        $nodeRoot = Join-Path $RepoRoot 'runtime\nodejs'
        if (Test-Path -LiteralPath $nodeRoot -PathType Container) {
            $candidateNode = Get-ChildItem -LiteralPath $nodeRoot -Directory | Sort-Object Name | ForEach-Object { Join-Path $_.FullName 'node.exe' } | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
            if ($null -ne $candidateNode) { $nodeExe = [string]$candidateNode }
        }
        if ($nodeExe -ne '') {
            $res = Invoke-Native -FilePath $nodeExe -ArgumentLine '--version' -TimeoutSeconds 30
            Write-Host ('BR07-PORT RUNTIME node=' + (Get-FirstLine $res.StdOut))
        } else {
            Write-Host 'BR07-PORT RUNTIME node=unavailable'
        }

        $gujarati = ConvertFrom-CodePoints @(0x0A97, 0x0AC1, 0x0A9C, 0x0AB0, 0x0ABE, 0x0AA4, 0x0AC0)
        $hindi = ConvertFrom-CodePoints @(0x0939, 0x093F, 0x0928, 0x094D, 0x0926, 0x0940)
        $eAcute = ConvertFrom-CodePoints @(0x00E9)
        $uUmlaut = ConvertFrom-CodePoints @(0x00DC)
        $iDiaeresis = ConvertFrom-CodePoints @(0x00EF)
        $oDiaeresis = ConvertFrom-CodePoints @(0x00F6)
        $accented = 'UniWamp R' + $eAcute + 'sum' + $eAcute + ' ' + $uUmlaut + 'n' + $iDiaeresis + 'c' + $oDiaeresis + 'd' + $eAcute
        $unicodeSample = $gujarati + ' ' + $hindi + ' Caf' + $eAcute + ' (A&B) <tag> "quote"'

        $pathKinds = @(
            @{ Kind = 'ascii'; Leaf = 'UniWamp-ASCII' },
            @{ Kind = 'spaces'; Leaf = 'UniWamp Portable Root' },
            @{ Kind = 'gujarati'; Leaf = ('UniWamp ' + $gujarati) },
            @{ Kind = 'hindi'; Leaf = ('UniWamp ' + $hindi) },
            @{ Kind = 'accented'; Leaf = $accented },
            @{ Kind = 'parentheses'; Leaf = 'UniWamp (Portable)' },
            @{ Kind = 'ampersands'; Leaf = 'UniWamp R&D' }
        )

        [void][System.IO.Directory]::CreateDirectory($fixtureBase)
        $probeDir = Join-Path $fixtureBase 'probe'
        [void][System.IO.Directory]::CreateDirectory($probeDir)

        $phpProbePath = Join-Path $probeDir 'php_probe.php'
        $phpProbeSource = @'
<?php
$flags = JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES;
$unicodeFile = getenv('BR07_UNI_FILE');
$unicodeText = @file_get_contents($unicodeFile);
$data = array(
    'ini_loaded' => php_ini_loaded_file(),
    'extension_dir' => ini_get('extension_dir'),
    'sys_temp_dir' => ini_get('sys_temp_dir'),
    'upload_tmp_dir' => ini_get('upload_tmp_dir'),
    'error_log' => ini_get('error_log'),
    'memory_limit' => ini_get('memory_limit'),
    'display_errors' => ini_get('display_errors'),
    'max_execution_time' => ini_get('max_execution_time'),
    'unicode_text' => $unicodeText === false ? null : $unicodeText,
    'unicode_bytes' => $unicodeText === false ? -1 : strlen($unicodeText),
);
echo json_encode($data, $flags);
'@
        [System.IO.File]::WriteAllText($phpProbePath, $phpProbeSource, $script:Utf8NoBom)

        $dumpJsPath = Join-Path $probeDir 'env_dump.js'
        $dumpJsSource = @'
var names = ['UNIWAMP_ROOT','UNIWAMP_DOCROOT','UNIWAMP_MARIADB_BIN','UNIWAMP_PHP_VERSION','PHPRC','UNIWAMP_NODE_VERSION','PHP_HOME','PHP_BIN','NODE_HOME','NODE_BIN','COMPOSER_HOME','GIT_HOME','PATH','BR07_PARENT_MARKER'];
var out = {};
for (var i = 0; i < names.length; i++) {
    out[names[i]] = (typeof process.env[names[i]] === 'undefined') ? null : process.env[names[i]];
}
process.stdout.write(JSON.stringify(out));
'@
        [System.IO.File]::WriteAllText($dumpJsPath, $dumpJsSource, $script:Ascii)

        $envProbePath = Join-Path $probeDir 'env_probe.bat'
        $envProbeSource = "@echo off`r`ncall `"%BR07_ENVBAT%`" > `"%BR07_ENVLOG%`" 2>&1`r`nset `"BR07_CALL_RC=%errorlevel%`"`r`necho ENV_CALL_ERRORLEVEL=%BR07_CALL_RC% >>`"%BR07_ENVLOG%`"`r`n`"%BR07_NODE%`" `"%BR07_DUMPJS%`"`r`nexit /b %errorlevel%`r`n"
        [System.IO.File]::WriteAllText($envProbePath, $envProbeSource, $script:Ascii)

        foreach ($phpVersion in $sortedPhp) {
            $phpInfo = $phpRuntime[$phpVersion]
            if (-not $phpInfo.Available) {
                foreach ($kind in $pathKinds) {
                    Add-Result 'PHP' $phpVersion $kind.Kind 'DEFERRED' 'php.exe unavailable'
                    Add-Result 'Apache' $phpVersion $kind.Kind 'DEFERRED' 'PHP runtime unavailable'
                    Add-Result 'MariaDB' $phpVersion $kind.Kind 'DEFERRED' 'PHP runtime unavailable'
                    Add-Result 'EnvBat' $phpVersion $kind.Kind 'DEFERRED' 'PHP runtime unavailable'
                }
                continue
            }
            foreach ($kind in $pathKinds) {
                $root = Join-Path $fixtureBase ($phpVersion + '-' + $kind.Leaf)
                [void][System.IO.Directory]::CreateDirectory($root)
                $genDir = Join-Path $root 'config\generated'
                $genArgs = '--generate-portability ' + (Quote-Argument $root) + ' ' + (Quote-Argument $RepoRoot) + ' ' + (Quote-Argument $phpVersion) + ' full'
                $genRun = Invoke-Native -FilePath $harnessPath -ArgumentLine $genArgs -TimeoutSeconds $TimeoutSeconds
                $missingFiles = @()
                foreach ($name in @('httpd.conf', 'httpd-vhosts.conf', 'mariadb.ini', 'env.bat', 'php.ini')) {
                    if (-not (Test-Path -LiteralPath (Join-Path $genDir $name) -PathType Leaf)) { $missingFiles += $name }
                }
                if ($genRun.TimedOut -or $genRun.ExitCode -ne 0 -or $missingFiles.Count -gt 0) {
                    $detail = 'fixture generation failed: timedOut=' + $genRun.TimedOut + ' exit=' + $genRun.ExitCode + ' missing=' + ($missingFiles -join ',') + ' out=' + (Short-Text $genRun.StdOut) + ' err=' + (Short-Text $genRun.StdErr)
                    foreach ($consumer in @('PHP', 'Apache', 'MariaDB', 'EnvBat')) {
                        Add-Result $consumer $phpVersion $kind.Kind 'FAIL' $detail
                    }
                    continue
                }

                $unicodeFile = Join-Path $root 'logs\unicode-probe.txt'
                $logsDir = Join-Path $root 'logs'
                if (-not (Test-Path -LiteralPath $logsDir -PathType Container)) {
                    [void][System.IO.Directory]::CreateDirectory($logsDir)
                }
                [System.IO.File]::WriteAllText($unicodeFile, $unicodeSample, $script:Utf8NoBom)

                $phpResult = Test-PhpConsumer -Root $root -PhpVersion $phpVersion -PhpExe $phpInfo.Exe -ProbePath $phpProbePath -UnicodeText $unicodeSample -UnicodeFile $unicodeFile -TimeoutSeconds $TimeoutSeconds
                Add-Result 'PHP' $phpVersion $kind.Kind $phpResult.Status $phpResult.Detail

                if ($apacheAvailable) {
                    $apacheResult = Test-ApacheConsumer -Root $root -RepoRoot $RepoRoot -PhpVersion $phpVersion -HttpdExe $apacheExe -TimeoutSeconds $TimeoutSeconds
                    Add-Result 'Apache' $phpVersion $kind.Kind $apacheResult.Status $apacheResult.Detail
                } else {
                    Add-Result 'Apache' $phpVersion $kind.Kind 'DEFERRED' 'runtime\apache\bin\httpd.exe unavailable'
                }

                if ($mariadbAvailable) {
                    $mariaResult = Test-MariaDbConsumer -Root $root -MariaDbExe $mariadbdExe -DefaultsExe $mariadbDefaultsExe -TimeoutSeconds $TimeoutSeconds
                    Add-Result 'MariaDB' $phpVersion $kind.Kind $mariaResult.Status $mariaResult.Detail
                } else {
                    Add-Result 'MariaDB' $phpVersion $kind.Kind 'DEFERRED' 'MariaDB executables unavailable'
                }

                if ($nodeExe -ne '') {
                    $envResult = Test-EnvBatConsumer -Root $root -PhpVersion $phpVersion -NodeExe $nodeExe -EnvProbePath $envProbePath -DumpJsPath $dumpJsPath -ProbeDir $probeDir -TimeoutSeconds $TimeoutSeconds
                    Add-Result 'EnvBat' $phpVersion $kind.Kind $envResult.Status $envResult.Detail
                } else {
                    Add-Result 'EnvBat' $phpVersion $kind.Kind 'DEFERRED' 'bundled node.exe unavailable for environment dump'
                }
            }
        }
    }
} finally {
    if (Test-Path -LiteralPath $fixtureBase) {
        try {
            Remove-Item -LiteralPath $fixtureBase -Recurse -Force -ErrorAction Stop
        } catch {
            Add-Result 'cleanup' '' '-' 'FAIL' ('unable to remove fixture directory: ' + $_.Exception.Message)
        }
    }
    $parentEnvironmentAfter = Get-EnvironmentSnapshot
    if (Compare-EnvironmentSnapshot $parentEnvironmentBefore $parentEnvironmentAfter) {
        Write-Host 'BR07-PORT INFO environment preserved - parent environment variables unchanged'
    } else {
        Add-Result 'environment' '' '-' 'FAIL' 'parent environment variables changed'
    }
}

$pass = @($script:Results | Where-Object { $_.Status -eq 'PASS' }).Count
$fail = @($script:Results | Where-Object { $_.Status -eq 'FAIL' }).Count
$deferred = @($script:Results | Where-Object { $_.Status -eq 'DEFERRED' }).Count
$unsupported = @($script:Results | Where-Object { $_.Status -eq 'UNSUPPORTED' }).Count
Write-Host ('BR07-PORT SUMMARY pass={0} fail={1} deferred={2} unsupported={3}' -f $pass, $fail, $deferred, $unsupported)
foreach ($consumerName in @('PHP', 'Apache', 'MariaDB', 'EnvBat', 'harness')) {
    $rows = @($script:Results | Where-Object { $_.Consumer -eq $consumerName })
    if ($rows.Count -gt 0) {
        $cPass = @($rows | Where-Object { $_.Status -eq 'PASS' }).Count
        $cFail = @($rows | Where-Object { $_.Status -eq 'FAIL' }).Count
        $cDef = @($rows | Where-Object { $_.Status -eq 'DEFERRED' }).Count
        Write-Host ('BR07-PORT CONSUMER {0} pass={1} fail={2} deferred={3}' -f $consumerName, $cPass, $cFail, $cDef)
    }
}
$exitCode = Get-VerifierExitCode -Pass $pass -Fail $fail
if ($exitCode -eq 1) { exit 1 }
if ($exitCode -eq 2) {
    Write-Host 'BR07-PORT RESULT no consumer check executed'
    exit 2
}
Write-Host 'BR07-PORT RESULT verified'
exit 0
