# New-UniWampBuildInventory.ps1
# BR08-C2: staged, deterministic local build artifact inventory.
#
# Modes:
#   Development   - observed inventory of real build outputs; pending dependency
#                   evidence allowed; output marked non-release (diagnostic).
#   SyntheticTest - isolated synthetic fixture run; outputs marked test-only.
#   Release       - requires release-grade evidence (approvals are enforced at
#                   the distribution stage; this stage enforces mode, identity,
#                   presence and unexpected-artifact policy on release inputs).
#
# Exit codes: 0 pass, 1 integrity/validation failure, 2 prerequisite missing,
# 3 unsupported invocation or schema.
[CmdletBinding()]
param(
  [string]$Mode = 'Development',
  [string]$RootPath = '',
  [string]$DependencyInventoryPath = '',
  [string]$BuildOutputDir = '',
  [string]$ReleaseIdentityPath = '',
  [string]$OutputPath = ''
)

$ErrorActionPreference = 'Stop'
$script:ToolDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:ToolDir 'UniWamp.Manifest.Common.ps1')

function Write-Usage {
  Write-Host 'Usage: New-UniWampBuildInventory.ps1 -Mode Development|SyntheticTest|Release [-RootPath <dir>] [-DependencyInventoryPath <file>] [-BuildOutputDir <dir>] [-ReleaseIdentityPath <file>] [-OutputPath <file>]'
}

# --- unsupported invocation gate (exit 3) ------------------------------------
$modeName = Resolve-ManifestModeName -Mode $Mode
if ($null -eq $modeName) {
  Write-Usage
  Write-Host ("ERROR: unsupported generation mode '{0}'" -f $Mode)
  exit 3
}
if ($modeName -eq 'SyntheticTest' -and [string]::IsNullOrWhiteSpace($RootPath)) {
  Write-Host 'ERROR: SyntheticTest mode requires -RootPath pointing at an isolated fixture root'
  exit 3
}

if ([string]::IsNullOrWhiteSpace($RootPath)) {
  $RootPath = Split-Path -Parent $script:ToolDir   # scripts/ -> repository root
}
if (-not (Test-Path -LiteralPath $RootPath -PathType Container)) {
  Write-Host ("ERROR: root path not found: {0}" -f $RootPath)
  exit 2
}
$RootPath = (Get-Item -LiteralPath $RootPath).FullName

# Release generation is production-anchored (see payload generator).
if ($modeName -eq 'Release') {
  if (-not (Test-ManifestIsAuthoritativeRoot -RootPath $RootPath)) {
    Write-Host ("ERROR: release mode requires the authoritative repository root ({0}); supplied root '{1}' is not authoritative" -f (Get-ManifestAuthoritativeRoot), $RootPath)
    exit 3
  }
  $authoritativeInventory = Join-Path (Get-ManifestAuthoritativeRoot) 'installer/integrity/dependencies.json'
  if (-not [string]::IsNullOrWhiteSpace($DependencyInventoryPath)) {
    $invFull = Get-ManifestFullPath -Path $DependencyInventoryPath
    $authFull = Get-ManifestFullPath -Path $authoritativeInventory
    if (-not $invFull.Equals($authFull, [System.StringComparison]::OrdinalIgnoreCase)) {
      Write-Host 'ERROR: release mode requires the authoritative production dependency inventory; substitution rejected'
      exit 3
    }
  }
  $DependencyInventoryPath = $authoritativeInventory
}

if ([string]::IsNullOrWhiteSpace($DependencyInventoryPath)) {
  $DependencyInventoryPath = Join-Path $RootPath 'installer/integrity/dependencies.json'
}
if ([string]::IsNullOrWhiteSpace($ReleaseIdentityPath)) {
  $ReleaseIdentityPath = Join-Path $RootPath 'installer/UniWamp.Version.issinc'
}
if ([string]::IsNullOrWhiteSpace($BuildOutputDir)) {
  $BuildOutputDir = Join-Path $RootPath 'src/tmpbuild/bin'
}
if ([string]::IsNullOrWhiteSpace($OutputPath)) {
  $OutputPath = Join-Path $RootPath ("installer/integrity/staging/build-artifacts.{0}.json" -f $modeName)
}

$result = New-ManifestResult

# --- inputs -------------------------------------------------------------------
$inventoryRelativeForBinding = $null
$inventory = $null
if (-not (Test-Path -LiteralPath $DependencyInventoryPath -PathType Leaf)) {
  Add-ManifestPending -Result $result -Message ("dependency inventory not found: {0}" -f $DependencyInventoryPath)
}
else {
  $safeBinding = Get-ManifestRelativeUnderRoot -FullPath $DependencyInventoryPath -RootPath $RootPath
  if ($null -ne $safeBinding) { $inventoryRelativeForBinding = $safeBinding }
  $loaded = Read-ManifestJsonDocument -Path $DependencyInventoryPath
  if ($null -eq $loaded.Document) {
    Write-Host ("ERROR: dependency inventory is not valid JSON: {0}" -f $loaded.ParseError)
    exit 1
  }
  $schemaVersion = [string](Get-ManifestProperty $loaded.Document 'schemaVersion')
  if ($schemaVersion -ne '1.0' -and $schemaVersion -ne '1.1') {
    Write-Host ("ERROR: unsupported dependency inventory schemaVersion '{0}'" -f $schemaVersion)
    exit 3
  }
  $inventory = $loaded.Document
}

try {
  $releaseIdentity = Get-ManifestReleaseIdentity -IdentityPath $ReleaseIdentityPath
}
catch {
  Write-Host ("ERROR: {0}" -f $_.Exception.Message)
  exit 1
}

# --- policy artifacts from the dependency inventory ---------------------------
# Build artifacts are the inventory components whose payload source lives under
# src/ (the application executable and the application icon).
$policyArtifacts = New-Object System.Collections.Generic.List[object]
if ($null -ne $inventory) {
  foreach ($component in @(Get-ManifestProperty $inventory 'components')) {
    $lifecycle = [string](Get-ManifestProperty $component 'lifecycleStatus')
    if ($lifecycle -eq 'RETIRED') { continue }
    $sourcePath = [string](Get-ManifestProperty $component 'payloadMapping.sourcePath')
    if ($sourcePath -ilike 'src/*') {
      $policyArtifacts.Add($component)
    }
  }
}
if ($policyArtifacts.Count -eq 0) {
  Add-ManifestError -Result $result -Message 'dependency inventory declares no build artifacts under src/ (application artifact policy empty)'
}

# --- collect observed artifacts ------------------------------------------------
$artifacts = New-Object System.Collections.Generic.List[object]
$policyFileNames = New-Object System.Collections.Generic.List[string]
foreach ($component in $policyArtifacts) {
  $id = [string](Get-ManifestProperty $component 'componentId')
  $sourcePath = [string](Get-ManifestProperty $component 'payloadMapping.sourcePath')
  $safe = Test-ManifestSafeRelativePath -Path $sourcePath
  if ($null -eq $safe) {
    Add-ManifestError -Result $result -Message ("component {0}: unsafe source path '{1}'" -f $id, $sourcePath)
    continue
  }
  $full = Join-Path $RootPath ($safe.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
  if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
    Add-ManifestPending -Result $result -Message ("required build artifact missing: {0} (component {1})" -f $safe, $id)
    continue
  }
  $policyFileNames.Add([System.IO.Path]::GetFileName($full)) | Out-Null
  $artifacts.Add([ordered]@{
    artifactId            = $id
    relativePath          = $safe
    sizeBytes             = [long](Get-Item -LiteralPath $full).Length
    sha256                = (Get-ManifestSha256File -Path $full)
    artifactRole          = [string](Get-ManifestProperty $component 'category')
    dependencyComponentId = $id
    version               = $releaseIdentity.DisplayVersion
  })
}

# --- unexpected application artifacts in the build output directory ------------
if (Test-Path -LiteralPath $BuildOutputDir -PathType Container) {
  $outputRoot = (Get-Item -LiteralPath $BuildOutputDir).FullName
  foreach ($file in @(Get-ChildItem -LiteralPath $BuildOutputDir -File -Recurse | Sort-Object FullName)) {
    $covered = $false
    foreach ($policyName in $policyFileNames) {
      if ($file.Name -ieq $policyName) { $covered = $true; break }
    }
    if (-not $covered) {
      $relative = $file.FullName.Substring($outputRoot.Length).Replace('\', '/')
      Add-ManifestError -Result $result -Message ("unexpected application artifact in build output (not declared by the dependency inventory): {0}" -f $relative)
    }
  }
}
else {
  Add-ManifestPending -Result $result -Message ("build output directory not found: {0}" -f $BuildOutputDir)
}

# --- deterministic document -----------------------------------------------------
$sortedArtifacts = Sort-ManifestRecords -Items $artifacts -KeyNames @('relativePath')
$ordered = New-Object System.Collections.Generic.List[object]
foreach ($a in $sortedArtifacts) { $ordered.Add($a) }

$totalBytes = 0L
foreach ($a in $ordered) { $totalBytes = $totalBytes + [long](Get-ManifestProperty $a 'sizeBytes') }

$upstreamBindings = @()
if ($null -ne $inventoryRelativeForBinding) {
  $upstreamBindings += (New-ManifestUpstreamBinding -Role 'dependency-inventory' `
    -RelativePath $inventoryRelativeForBinding `
    -Sha256 (Get-ManifestSha256File -Path $DependencyInventoryPath))
}

$workspaceViolations = Get-ManifestWorkspaceViolations -RootPath $RootPath -Components $(if ($null -ne $inventory) { Get-ManifestProperty $inventory 'components' } else { $null })
$releaseEligible = ($modeName -eq 'Release' -and $result.Errors.Count -eq 0 -and $result.Pendings.Count -eq 0)
$document = [ordered]@{
  schemaVersion   = '1.0'
  manifestKind    = 'build-artifacts'
  product         = (New-ManifestProductIdentity -ReleaseIdentity $releaseIdentity -SourceRevision (Get-ManifestSourceRevision -RootPath $RootPath))
  generationMode  = $modeName
  releaseEligible = $releaseEligible
  testOnly        = ($modeName -eq 'SyntheticTest')
  workspaceState  = $workspaceViolations.State
  upstreamBindings = $upstreamBindings
  artifacts       = $ordered
  statistics      = [ordered]@{
    artifactCount = $ordered.Count
    totalBytes    = $totalBytes
  }
}

# --- emit (only after all validation; failure paths never write) ---------------
# T38 contract: a failed or approval-pending run never overwrites a prior
# valid record. Errors never write. Pendings: Development mode writes staged
# diagnostic records (marked non-release); SyntheticTest and Release never
# write when prerequisites or approvals are missing.
Write-ManifestResult -Result $result -Label 'build inventory'
if ($result.Errors.Count -gt 0) { exit 1 }
if ($result.Pendings.Count -gt 0 -and $modeName -ne 'Development') {
  if (Test-Path -LiteralPath $OutputPath -PathType Leaf) {
    Write-Host ("prior build inventory output preserved at {0}; approval-pending record not written" -f $OutputPath)
  }
  exit 2
}
if ($result.Pendings.Count -gt 0 -and (Test-Path -LiteralPath $OutputPath -PathType Leaf)) {
  Write-Host ("prior build inventory output preserved at {0}; degraded diagnostic not written" -f $OutputPath)
  exit 2
}

try {
  Write-ManifestJsonFile -Object $document -Path $OutputPath -RepoRoot $RootPath
}
catch {
  Write-Host ("ERROR: {0}" -f $_.Exception.Message)
  exit 3
}
Write-Host ("build inventory written: {0} ({1} artifact(s))" -f $OutputPath, $ordered.Count)
if ($result.Pendings.Count -gt 0) { exit 2 }
exit 0
