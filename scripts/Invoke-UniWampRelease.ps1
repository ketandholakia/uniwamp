# Invoke-UniWampRelease.ps1
# BR08-D release automation orchestrator: coordinates the established
# BR08-C2/C3 staged manifest pipeline in strict release order.
#
# Steps (per profile):
#   1. Preflight gates (runtime, mode/parameter safety, inputs present).
#   2. Authoritative dependency approval + provenance verification (BR08-C1).
#   3. Workspace hygiene state (diagnostic metadata; Release gate after approvals).
#   4. Build artifact inventory capture.
#   5. Payload manifest generation.
#   6. Installer compilation boundary (BR08-E; explicitly NOT invoked here).
#   7. Final distribution manifest generation.
#   8. Independent VerifyChain execution.
#
# Modes: Development (observed diagnostics) | SyntheticTest (isolated fixture,
# requires -FixtureRoot) | Release (production-anchored; BLOCKED exit 2 while
# BR08/23 approvals are pending).
#
# ShouldProcess support (-WhatIf / -Confirm): every mutating step is guarded by
# $PSCmdlet.ShouldProcess; read-only preflight, dependency-verification and
# workspace checks always execute so -WhatIf callers see real blockers.
# ConfirmImpact is Medium so unattended/CI callers are never prompted; the
# High-impact release actions are gated by mode (Release is blocked while
# approvals are pending) instead of interactive confirms. -WhatIf always wins:
# there is no code path that bypasses ShouldProcess, including -Force.
#
# The orchestrator never commits, tags, pushes, signs, or publishes; there are
# no Git write operations and no external side effects. Exit codes:
#   0 = requested operation/validation passed
#   1 = integrity, clean-tree, or validation failure
#   2 = missing approval or prerequisite
#   3 = invalid invocation, unsupported runtime, or schema error
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
  [string]$Mode = 'Development',
  [string]$Profile = 'PHP82',
  [string]$RootPath = '',
  [string]$FixtureRoot = '',
  [string]$OutputDirectory = '',
  # accepted for callers that pass -Force habitually; deliberately inert:
  # -WhatIf always wins and no operation bypasses ShouldProcess.
  [switch]$Force,
  # BR08-E: when set, Development/SyntheticTest runs invoke the installer
  # compiler wrapper at the compilation boundary (exit 2 tolerated when ISCC
  # is unavailable). Release compilation stays disabled while BR08/23 is open.
  [switch]$CompileInstallers
)

$ErrorActionPreference = 'Stop'
$script:ToolDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:ToolDir 'UniWamp.Manifest.Common.ps1')

$script:ToolDependencyPath = Join-Path $script:ToolDir 'Test-UniWampDependencies.ps1'
$script:ToolBuildPath = Join-Path $script:ToolDir 'New-UniWampBuildInventory.ps1'
$script:ToolPayloadPath = Join-Path $script:ToolDir 'New-UniWampPayloadManifest.ps1'
$script:ToolDistributionPath = Join-Path $script:ToolDir 'New-UniWampDistributionManifest.ps1'

$script:OrchestratorExit = 0

function Write-OrchestratorStep {
  param([string]$Message)
  Write-Host ("[release] {0}" -f $Message)
}

function Invoke-OrchestratorChild {
  # Runs one pipeline tool as a child process; returns exit code + output.
  param([string]$ToolPath, [string[]]$Arguments, [string]$Label)
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $raw = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ToolPath @Arguments 2>&1
    $code = $LASTEXITCODE
  }
  finally {
    $ErrorActionPreference = $previous
  }
  $text = ($raw | Out-String)
  Write-OrchestratorStep ("{0}: exit {1}" -f $Label, $code)
  return [pscustomobject]@{ Code = [int]$code; Output = $text }
}

function Stop-Orchestrator {
  param([int]$Code, [string]$Reason)
  if (-not [string]::IsNullOrWhiteSpace($Reason)) {
    Write-Host ("[release] STOP ({0}): {1}" -f $Code, $Reason)
  }
  exit $Code
}

# --- 1. preflight gates (read-only; always executed, including -WhatIf) ------
if ($PSVersionTable.PSVersion.Major -lt 5) {
  Write-Host ("ERROR: unsupported PowerShell runtime '{0}' (5.1+ desktop or 7+ required)" -f $PSVersionTable.PSVersion)
  exit 3
}

$modeName = Resolve-ManifestModeName -Mode $Mode
if ($null -eq $modeName) {
  Write-Host ("ERROR: unsupported mode '{0}' (Development | SyntheticTest | Release)" -f $Mode)
  exit 3
}

$profiles = @()
$requestedProfile = Resolve-ManifestProfileName -ProfileName $Profile
if ($null -ne $requestedProfile) {
  $profiles = @($requestedProfile)
}
elseif ($Profile -ieq 'All') {
  $profiles = @('PHP82', 'PHP83', 'PHP84', 'PHP85', 'Full')
}
else {
  Write-Host ("ERROR: unsupported profile '{0}' (PHP82 | PHP83 | PHP84 | PHP85 | Full | All)" -f $Profile)
  exit 3
}

if ($modeName -eq 'SyntheticTest') {
  # the fixture root may be supplied as -FixtureRoot or -RootPath
  if ([string]::IsNullOrWhiteSpace($FixtureRoot)) { $FixtureRoot = $RootPath }
  if ([string]::IsNullOrWhiteSpace($FixtureRoot)) {
    Write-Host 'ERROR: SyntheticTest mode requires -FixtureRoot or -RootPath (isolated fixture root)'
    exit 3
  }
  if (-not (Test-Path -LiteralPath $FixtureRoot -PathType Container)) {
    Write-Host ("ERROR: fixture root not found: {0}" -f $FixtureRoot)
    exit 2
  }
  $RootPath = (Get-Item -LiteralPath $FixtureRoot).FullName
}
else {
  if ([string]::IsNullOrWhiteSpace($RootPath)) {
    $RootPath = Split-Path -Parent $script:ToolDir
  }
  if (-not (Test-Path -LiteralPath $RootPath -PathType Container)) {
    Write-Host ("ERROR: root path not found: {0}" -f $RootPath)
    exit 2
  }
  $RootPath = (Get-Item -LiteralPath $RootPath).FullName
}

if ($modeName -eq 'Release' -and -not (Test-ManifestIsAuthoritativeRoot -RootPath $RootPath)) {
  Write-Host ("ERROR: release mode requires the authoritative repository root ({0}); supplied root '{1}' is not authoritative" -f (Get-ManifestAuthoritativeRoot), $RootPath)
  exit 3
}

if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
  $OutputDirectory = Join-Path $RootPath 'installer/integrity/staging'
}

$inventoryPath = Join-Path $RootPath 'installer/integrity/dependencies.json'
$identityPath = Join-Path $RootPath 'installer/UniWamp.Version.issinc'
if (-not (Test-Path -LiteralPath $inventoryPath -PathType Leaf)) {
  Write-Host ("ERROR: authoritative dependency inventory not found: {0}" -f $inventoryPath)
  exit 2
}
if (-not (Test-Path -LiteralPath $identityPath -PathType Leaf)) {
  Write-Host ("ERROR: release identity not found: {0}" -f $identityPath)
  exit 2
}

Write-OrchestratorStep ("mode={0} profiles={1} root={2}" -f $modeName, ($profiles -join ','), $RootPath)

# --- 2. dependency approval + provenance verification (read-only; BR08-C1) ---
# Release gates on this step (exit 2 while approvals are pending). Development
# and SyntheticTest run it for diagnostics only.
$dependencyResult = Invoke-OrchestratorChild -ToolPath $script:ToolDependencyPath `
  -Arguments @('-Mode', 'Eligibility', '-Profile', ($(if ($profiles.Count -eq 5) { 'All' } else { $profiles[0] })), '-InventoryPath', $inventoryPath) `
  -Label 'dependency eligibility verification (BR08-C1)'

if ($modeName -eq 'Release' -and $dependencyResult.Code -ne 0) {
  Stop-Orchestrator -Code $dependencyResult.Code -Reason 'release prerequisite: dependency approvals/evidence incomplete (BR08/23)'
}
if ($modeName -ne 'Release' -and $dependencyResult.Code -notin @(0, 2)) {
  Stop-Orchestrator -Code $dependencyResult.Code -Reason 'dependency verification failed (integrity or invocation error)'
}
if ($dependencyResult.Code -gt $script:OrchestratorExit) { $script:OrchestratorExit = $dependencyResult.Code }

# --- 3. workspace hygiene -----------------------------------------------------
# Diagnostic metadata for every mode; a hard Release gate reached only after
# approvals pass (approvals are the release prerequisite; hygiene blocks
# execution of the generation steps once prerequisites exist).
$inventoryDocForWorkspace = $null
$workspaceLoaded = Read-ManifestJsonDocument -Path $inventoryPath
if ($null -ne $workspaceLoaded.Document) { $inventoryDocForWorkspace = $workspaceLoaded.Document }
$workspace = Get-ManifestWorkspaceViolations -RootPath $RootPath -Components $(Get-ManifestProperty $inventoryDocForWorkspace 'components')
Write-OrchestratorStep ("workspace state: {0}" -f $workspace.State)
foreach ($d in $workspace.TrackedDirty) { Write-OrchestratorStep ("  tracked-dirty: {0}" -f $d) }
foreach ($u in $workspace.UntrackedPayload) { Write-OrchestratorStep ("  untracked-in-payload-root: {0}" -f $u) }

if ($modeName -eq 'Release' -and $workspace.State -ne 'clean') {
  Stop-Orchestrator -Code 1 -Reason ("release clean-tree gate failed: workspace state '{0}'" -f $workspace.State)
}

# --- 4-8. pipeline steps -------------------------------------------------------
foreach ($profileName in $profiles) {
  Write-OrchestratorStep ("=== profile {0} ===" -f $profileName)

  $buildOut = Join-Path $OutputDirectory ("build-artifacts.{0}.json" -f $modeName)
  if ($PSCmdlet.ShouldProcess($buildOut, "generate build artifact inventory (mode $modeName)")) {
    $r = Invoke-OrchestratorChild -ToolPath $script:ToolBuildPath -Arguments @(
      '-Mode', $modeName, '-RootPath', $RootPath, '-OutputPath', $buildOut) `
      -Label 'build artifact inventory'
    if ($r.Code -in @(1, 3)) { Stop-Orchestrator -Code $r.Code -Reason 'build inventory step failed' }
    if ($modeName -eq 'Release' -and $r.Code -ne 0) { Stop-Orchestrator -Code $r.Code -Reason 'build inventory step not clean' }
    if ($r.Code -gt $script:OrchestratorExit) { $script:OrchestratorExit = $r.Code }
  }

  $payloadOut = Join-Path $OutputDirectory ("payload-manifest.{0}.{1}.json" -f $modeName, $profileName)
  if ($PSCmdlet.ShouldProcess($payloadOut, "generate effective payload manifest for profile $profileName (mode $modeName)")) {
    $r = Invoke-OrchestratorChild -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', $modeName, '-Profile', $profileName, '-RootPath', $RootPath,
      '-BuildInventoryPath', $buildOut, '-OutputPath', $payloadOut) `
      -Label ("payload manifest ({0})" -f $profileName)
    if ($r.Code -in @(1, 3)) { Stop-Orchestrator -Code $r.Code -Reason 'payload manifest step failed' }
    if ($modeName -eq 'Release' -and $r.Code -ne 0) { Stop-Orchestrator -Code $r.Code -Reason 'payload manifest step not clean' }
    if ($r.Code -gt $script:OrchestratorExit) { $script:OrchestratorExit = $r.Code }
  }

  # installer compilation boundary (BR08-E): Release mode never compiles here.
  # Development/SyntheticTest may invoke the compiler wrapper when
  # -CompileInstallers is set; an unavailable compiler (exit 2) is tolerated
  # and recorded. The distribution generator stages the record with
  # finalArtifact.present reflecting reality (absent for staged diagnostics).
  if ($modeName -eq 'Release') {
    Write-OrchestratorStep 'installer compilation boundary: BR08-E gated; release compilation disabled while BR08/23 approvals are pending'
  }
  elseif (-not $CompileInstallers) {
    Write-OrchestratorStep 'installer compilation boundary: BR08-E gated (pass -CompileInstallers to compile staged non-release installers when ISCC.exe is available)'
    if ($PSCmdlet.ShouldProcess('installer compilation (BR08-E)', 'record compilation boundary (no compiler invoked)')) {
      Write-OrchestratorStep 'boundary recorded: final installer artifact remains absent'
    }
  }
  else {
    if ($PSCmdlet.ShouldProcess(('staged installer for profile {0}' -f $profileName), 'compile non-release installer via Invoke-UniWampInstallerCompile')) {
      $r = Invoke-OrchestratorChild -ToolPath (Join-Path $script:ToolDir 'Invoke-UniWampInstallerCompile.ps1') -Arguments @(
        '-Mode', $modeName, '-Profile', $profileName, '-RootPath', $RootPath,
        '-OutputDirectory', (Join-Path $RootPath 'installer/Output/staged')) `
        -Label ("installer compilation ({0})" -f $profileName)
      if ($r.Code -in @(1, 3)) { Stop-Orchestrator -Code $r.Code -Reason 'installer compilation step failed' }
      if ($r.Code -eq 2) {
        Write-OrchestratorStep 'installer compilation unavailable (ISCC.exe missing or prerequisites missing); boundary recorded, pipeline continues'
      }
      if ($r.Code -gt $script:OrchestratorExit) { $script:OrchestratorExit = $r.Code }
    }
  }

  $distributionOut = Join-Path $OutputDirectory ("distribution-manifest.{0}.{1}.json" -f $modeName, $profileName)
  if ($PSCmdlet.ShouldProcess($distributionOut, "generate final distribution manifest for profile $profileName (mode $modeName)")) {
    $r = Invoke-OrchestratorChild -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'Generate', '-Mode', $modeName, '-Profile', $profileName, '-RootPath', $RootPath,
      '-BuildInventoryPath', $buildOut, '-PayloadManifestPath', $payloadOut, '-OutputPath', $distributionOut) `
      -Label ("distribution manifest ({0})" -f $profileName)
    if ($r.Code -in @(1, 3)) { Stop-Orchestrator -Code $r.Code -Reason 'distribution manifest step failed' }
    if ($modeName -eq 'Release' -and $r.Code -ne 0) { Stop-Orchestrator -Code $r.Code -Reason 'distribution manifest step not clean' }
    if ($r.Code -gt $script:OrchestratorExit) { $script:OrchestratorExit = $r.Code }
  }

  # VerifyChain is read-only: it runs even under -WhatIf on existing records
  if (Test-Path -LiteralPath $distributionOut -PathType Leaf) {
    $r = Invoke-OrchestratorChild -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', $modeName, '-RootPath', $RootPath, '-ManifestPath', $distributionOut) `
      -Label ("VerifyChain ({0})" -f $profileName)
    if ($r.Code -ne 0) { Stop-Orchestrator -Code $r.Code -Reason ("VerifyChain failed for profile {0}" -f $profileName) }
  }
  else {
    Write-OrchestratorStep ("VerifyChain skipped for profile {0}: no distribution record present (nothing was generated)" -f $profileName)
  }
}

Write-OrchestratorStep ("orchestrator complete: exit {0}" -f $script:OrchestratorExit)
exit $script:OrchestratorExit
