# Invoke-UniWampInstallerCompile.ps1
# BR08-E repository-owned Inno Setup compiler wrapper.
#
# Compiles one installer profile via the discovered ISCC.exe into an isolated
# temp compile directory and moves the resulting executable to the staged
# output directory only on compiler exit 0 (atomic: never leaves a truncated
# .exe at the target path). The compiler-issued compile-manifest (NQ-57 input)
# is moved alongside the executable.
#
# Mode separation:
#   Development / SyntheticTest : allowed (staged, non-release output naming)
#   Release                     : blocked (exit 2) while BR08/23 approvals are
#                                 pending — the orchestrator keeps Release
#                 behind the BR08-C1 gate, and this wrapper independently
#                 refuses -Mode Release.
#
# ShouldProcess (-WhatIf): resolves ISCC.exe, validates profile/inputs/output
# path, emits the exact planned ISCC command line, and performs ZERO writes
# and ZERO compiler invocations. -WhatIf always wins (there is no code path
# that bypasses ShouldProcess; -Force is inert).
#
# Exit codes:
#   0 = compiled (and staged)
#   1 = compilation or staging failure
#   2 = missing prerequisite (ISCC.exe not found)
#   3 = invalid invocation or unsupported profile
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
  [string]$Mode = 'Development',
  [string]$Profile = 'PHP82',
  [string]$RootPath = '',
  [string]$IsccPath = '',
  [string]$OutputDirectory = '',
  # accepted for callers that pass -Force habitually; deliberately inert:
  # -WhatIf always wins and compilation never bypasses ShouldProcess.
  [switch]$Force
)

$ErrorActionPreference = 'Stop'
$script:ToolDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:ToolDir 'UniWamp.Manifest.Common.ps1')

# --- invocation gate (exit 3) ---------------------------------------------------
$modeName = Resolve-ManifestModeName -Mode $Mode
if ($null -eq $modeName) {
  Write-Host ("ERROR: unsupported mode '{0}' (Development | SyntheticTest | Release)" -f $Mode)
  exit 3
}
if ($modeName -eq 'Release') {
  # independent refusal: production release compilation stays disabled while
  # BR08/23 approvals are pending, regardless of caller
  Write-Host 'ERROR: Release compilation is disabled while BR08/23 dependency approvals are pending; use the orchestrator after approvals are recorded'
  exit 2
}
$profileName = Resolve-ManifestProfileName -ProfileName $Profile
if ($null -eq $profileName) {
  Write-Host ("ERROR: unsupported profile '{0}' (PHP82 | PHP83 | PHP84 | PHP85 | Full)" -f $Profile)
  exit 3
}
if ($modeName -eq 'SyntheticTest' -and [string]::IsNullOrWhiteSpace($RootPath)) {
  Write-Host 'ERROR: SyntheticTest mode requires -RootPath pointing at an isolated fixture root'
  exit 3
}

if ([string]::IsNullOrWhiteSpace($RootPath)) {
  $RootPath = Split-Path -Parent $script:ToolDir
}
if (-not (Test-Path -LiteralPath $RootPath -PathType Container)) {
  Write-Host ("ERROR: root path not found: {0}" -f $RootPath)
  exit 2
}
$RootPath = (Get-Item -LiteralPath $RootPath).FullName
$issPath = Join-Path $RootPath ('installer/UniWamp.' + $profileName + '.iss')
if (-not (Test-Path -LiteralPath $issPath -PathType Leaf)) {
  Write-Host ("ERROR: installer source not found: {0}" -f $issPath)
  exit 2
}
$appExe = Join-Path $RootPath 'src/tmpbuild/bin/UniWamp.exe'
if (-not (Test-Path -LiteralPath $appExe -PathType Leaf)) {
  Write-Host ("ERROR: application build output not found: {0} (build the Delphi application first)" -f $appExe)
  exit 2
}
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
  $OutputDirectory = Join-Path $RootPath 'installer/Output/staged'
}

# --- deterministic ISCC discovery (exit 2 when absent) ---------------------------
# An explicit -IsccPath override is AUTHORITATIVE: if it does not exist the
# wrapper fails with exit 2 instead of silently falling back to another
# compiler (the caller asked for that exact binary). Without an override the
# search order is UNIWAMP_ISCC_PATH, per-user Program Files, machine Program
# Files (x64 then x86), then PATH.
$isccResolved = $null
if (-not [string]::IsNullOrWhiteSpace($IsccPath)) {
  if (Test-Path -LiteralPath $IsccPath -PathType Leaf) {
    $isccResolved = (Get-Item -LiteralPath $IsccPath).FullName
  }
  else {
    Write-Host ("ERROR: ISCC.exe (Inno Setup 6 compiler) not found at the explicit -IsccPath: {0}" -f $IsccPath)
    exit 2
  }
}
else {
  $candidates = New-Object System.Collections.Generic.List[string]
  $envOverride = $env:UNIWAMP_ISCC_PATH
  if (-not [string]::IsNullOrWhiteSpace($envOverride)) {
    $candidates.Add($envOverride) | Out-Null
  }
  $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs/Inno Setup 6/ISCC.exe')) | Out-Null
  $candidates.Add((Join-Path $env:ProgramFiles 'Inno Setup 6/ISCC.exe')) | Out-Null
  if (${env:ProgramFiles(x86)}) {
    $candidates.Add((Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6/ISCC.exe')) | Out-Null
  }
  $pathCommand = Get-Command ISCC.exe -ErrorAction SilentlyContinue
  if ($null -ne $pathCommand) {
    $candidates.Add($pathCommand.Source) | Out-Null
  }
  foreach ($candidate in $candidates) {
    if (-not [string]::IsNullOrWhiteSpace($candidate) -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
      $isccResolved = (Get-Item -LiteralPath $candidate).FullName
      break
    }
  }
  if ($null -eq $isccResolved) {
    Write-Host 'ERROR: ISCC.exe (Inno Setup 6 compiler) not found.'
    Write-Host 'Searched: UNIWAMP_ISCC_PATH, per-user and machine Program Files, PATH.'
    Write-Host 'Inno Setup is not installed by this repository; install Inno Setup 6 and re-run, or pass -IsccPath.'
    exit 2
  }
}
Write-Host ("[compile] ISCC resolved: {0}" -f $isccResolved)

# --- plan (zero writes under -WhatIf) --------------------------------------------
$compileTempDir = Join-Path $OutputDirectory ('.compile-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
$stagedExe = Join-Path $OutputDirectory ("UniWamp-staged-{0}-{1}-x64.exe" -f '0.2.0-beta', $profileName)
$plannedCommand = ('"{0}" /O"{1}" "{2}"' -f $isccResolved, $compileTempDir, $issPath)
Write-Host ("[compile] planned ISCC command line: {0}" -f $plannedCommand)
Write-Host ("[compile] staged output (on exit 0): {0}" -f $stagedExe)

if (-not $PSCmdlet.ShouldProcess($stagedExe, "compile installer profile $profileName (mode $modeName) via ISCC")) {
  Write-Host '[compile] -WhatIf: no compilation invoked, no files written'
  exit 0
}

# --- compile (atomic: temp dir, move only on exit 0) ------------------------------
if (Test-Path -LiteralPath $compileTempDir -PathType Container) {
  Remove-Item -LiteralPath $compileTempDir -Recurse -Force -ErrorAction SilentlyContinue
}
New-Item -ItemType Directory -Path $compileTempDir -Force | Out-Null
$previous = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
  $raw = & $isccResolved "/O$compileTempDir" $issPath 2>&1
  $isccExit = $LASTEXITCODE
}
finally {
  $ErrorActionPreference = $previous
}
$text = ($raw | Out-String)
Write-Host $text
if ($isccExit -ne 0) {
  Write-Host ("ERROR: ISCC exited with {0}; staged output not created or replaced" -f $isccExit)
  Remove-Item -LiteralPath $compileTempDir -Recurse -Force -ErrorAction SilentlyContinue
  exit 1
}
$compiledExe = Join-Path $compileTempDir ("UniWamp-0.2.0-beta-{0}-x64.exe" -f $profileName)
if (-not (Test-Path -LiteralPath $compiledExe -PathType Leaf)) {
  Write-Host ("ERROR: ISCC reported success but the expected executable is missing: {0}" -f $compiledExe)
  Remove-Item -LiteralPath $compileTempDir -Recurse -Force -ErrorAction SilentlyContinue
  exit 1
}
if (-not (Test-Path -LiteralPath $OutputDirectory -PathType Container)) {
  New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
}
# atomic move: temp compile dir -> staged output (existing staged file replaced)
if (Test-Path -LiteralPath $stagedExe -PathType Leaf) {
  Remove-Item -LiteralPath $stagedExe -Force -ErrorAction SilentlyContinue
}
Move-Item -LiteralPath $compiledExe -Destination $stagedExe -Force
$stagedManifest = Join-Path $compileTempDir 'compile-manifest.txt'
if (Test-Path -LiteralPath $stagedManifest -PathType Leaf) {
  Move-Item -LiteralPath $stagedManifest -Destination (Join-Path $OutputDirectory ("compile-manifest.{0}.txt" -f $profileName)) -Force
}
Remove-Item -LiteralPath $compileTempDir -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ("[compile] staged installer: {0} ({1} bytes)" -f $stagedExe, (Get-Item -LiteralPath $stagedExe).Length)
Write-Host "[compile] compilation and staging succeeded; run Compare-UniWampInstallerPayload.ps1 for NQ-57 expected-vs-compiled comparison"
exit 0
