# New-UniWampPayloadManifest.ps1
# BR08-C2: effective installer payload manifest for one installer profile.
#
# Derives the effective payload from the authoritative dependency inventory
# payload mappings (RETIRED components excluded) plus the build artifact
# inventory, computes per-file SHA-256 digests, applies mandatory payload
# safety exclusions (recorded with reasons) and validates profile-specific
# PHP runtime selection and path safety.
#
# Build artifacts (dependency components whose source lives under src/) are
# carried exclusively by the build artifact inventory and are never
# enumerated from the working tree here.
#
# Modes: Development (observed, non-release) | SyntheticTest (isolated
# fixtures, test-only) | Release (release-grade evidence required; blocked
# while approvals are pending).
#
# Exit codes: 0 pass, 1 integrity/validation failure, 2 prerequisite missing,
# 3 unsupported invocation or schema.
[CmdletBinding()]
param(
  [string]$Mode = 'Development',
  [string]$Profile = '',
  [string]$Architecture = 'x64',
  [string]$RootPath = '',
  [string]$DependencyInventoryPath = '',
  [string]$BuildInventoryPath = '',
  [string]$ReleaseIdentityPath = '',
  [string]$OutputPath = '',
  [string]$StagingRoot = ''
)

$ErrorActionPreference = 'Stop'
$script:ToolDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:ToolDir 'UniWamp.Manifest.Common.ps1')

function Write-Usage {
  Write-Host 'Usage: New-UniWampPayloadManifest.ps1 -Mode Development|SyntheticTest|Release -Profile PHP82|PHP83|PHP84|PHP85|Full [-RootPath <dir>] [-DependencyInventoryPath <file>] [-BuildInventoryPath <file>] [-ReleaseIdentityPath <file>] [-OutputPath <file>] [-StagingRoot <dir>]'
}

# --- unsupported invocation gate (exit 3) ------------------------------------
$modeName = Resolve-ManifestModeName -Mode $Mode
if ($null -eq $modeName) {
  Write-Usage
  Write-Host ("ERROR: unsupported generation mode '{0}'" -f $Mode)
  exit 3
}
$profileName = Resolve-ManifestProfileName -ProfileName $Profile
if ($null -eq $profileName) {
  Write-Usage
  Write-Host ("ERROR: unsupported installer profile '{0}'" -f $Profile)
  exit 3
}
if ($Architecture -ne 'x64') {
  Write-Host ("ERROR: unsupported target architecture '{0}' (UniWamp targets Windows x64 only)" -f $Architecture)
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
$ds = [System.IO.Path]::DirectorySeparatorChar

# Release generation is production-anchored: the observation root must be the
# authoritative repository that hosts this tool. No fixture root, no override.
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
if ([string]::IsNullOrWhiteSpace($BuildInventoryPath)) {
  $BuildInventoryPath = Join-Path $RootPath ("installer/integrity/staging/build-artifacts.{0}.json" -f $modeName)
}
if ([string]::IsNullOrWhiteSpace($OutputPath)) {
  $OutputPath = Join-Path $RootPath ("installer/integrity/staging/payload-manifest.{0}.{1}.json" -f $modeName, $profileName)
}

$result = New-ManifestResult

# --- dependency inventory -------------------------------------------------------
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
  $components = Get-ManifestProperty $loaded.Document 'components'
  if ($null -eq $components -or @($components).Count -eq 0) {
    Add-ManifestError -Result $result -Message 'dependency inventory declares no components'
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

# --- build artifact inventory (upstream binding + mode consistency) -------------
$buildRelativeForBinding = $null
$buildInventory = $null
if (-not (Test-Path -LiteralPath $BuildInventoryPath -PathType Leaf)) {
  Add-ManifestPending -Result $result -Message ("build artifact inventory not found: {0}" -f $BuildInventoryPath)
}
else {
  $safeBinding = Get-ManifestRelativeUnderRoot -FullPath $BuildInventoryPath -RootPath $RootPath
  if ($null -ne $safeBinding) { $buildRelativeForBinding = $safeBinding }
  $loaded = Read-ManifestJsonDocument -Path $BuildInventoryPath
  if ($null -eq $loaded.Document) {
    Write-Host ("ERROR: build artifact inventory is not valid JSON: {0}" -f $loaded.ParseError)
    exit 1
  }
  $classification = Test-ManifestDocumentBasics -Document $loaded.Document -ExpectedKind 'build-artifacts' `
    -AllowedSchemaVersions @('1.0') -Label 'payload:build-inventory'
  if ($classification -eq 'unsupported-schema') {
    Write-Host ("ERROR: unsupported build artifact inventory schemaVersion '{0}'" -f [string](Get-ManifestProperty $loaded.Document 'schemaVersion'))
    exit 3
  }
  if ($classification -ne 'ok') {
    Add-ManifestError -Result $result -Message 'build artifact inventory structure is invalid'
  }
  else {
    $null = Test-ManifestModeCompatibility -RequiredMode $modeName `
      -ObservedMode ([string](Get-ManifestProperty $loaded.Document 'generationMode')) `
      -Result $result -RoleLabel 'build artifact inventory'
    $buildProduct = Get-ManifestProperty $loaded.Document 'product'
    $buildSemantic = [string](Get-ManifestProperty $buildProduct 'semanticVersion')
    if ($buildSemantic -ne $releaseIdentity.SemanticVersion) {
      Add-ManifestError -Result $result -Message ("build artifact inventory product version '{0}' does not match release identity '{1}'" -f $buildSemantic, $releaseIdentity.SemanticVersion)
    }
    $buildInventory = $loaded.Document
  }
}

# --- component iteration ----------------------------------------------------------
$entries = New-Object System.Collections.Generic.List[object]
$excluded = New-Object System.Collections.Generic.List[object]
$componentIds = New-Object System.Collections.Generic.List[string]
$phpComponentIds = @{}
$destinationOwners = @{}   # payload-relative path (lowercase) -> componentId

$profileComponents = @{ Active = (New-Object System.Collections.Generic.List[object]); RetiredMapped = (New-Object System.Collections.Generic.List[object]) }
if ($null -ne $inventory) {
  $profileComponents = Get-ManifestProfileComponents -Inventory $inventory -ProfileName $profileName
}

# retired components whose stale mapping still names this profile: recorded, never included
foreach ($retired in $profileComponents.RetiredMapped) {
  $id = [string](Get-ManifestProperty $retired 'componentId')
  Add-ManifestWarning -Result $result -Message ("retired component '{0}' mapping still names profile {1}; excluded from payload" -f $id, $profileName)
  $excluded.Add([ordered]@{ relativePath = ("[component:{0}]" -f $id); reason = 'retired-component'; componentId = $id }) | Out-Null
}

function Add-ComponentEntry {
  # Shared admission path: exclusions, collisions, digest and entry creation.
  param(
    [string]$ComponentId, [string]$Category, [string]$RelativeInComponent,
    [string]$PayloadRelative, [string]$TargetStage, [string]$InstallTargetPath,
    [string]$SourceRelativePath, $File, $Patterns, $Result,
    $Entries, $Excluded, $Owners
  )
  # 1) mapping-level exclusion (component payloadMapping.excludePatterns)
  if (Test-ManifestPathExcludedByPattern -RelativePath $RelativeInComponent -Patterns $Patterns) {
    $Excluded.Add([ordered]@{ relativePath = $PayloadRelative; reason = 'mapping-exclusion'; componentId = $ComponentId }) | Out-Null
    return $false
  }
  # 2) mandatory payload safety policy
  $safetyReason = Get-ManifestSafetyExclusionReason -PayloadRelativePath $PayloadRelative -FilePath $File.FullName
  if ($null -ne $safetyReason) {
    $Excluded.Add([ordered]@{ relativePath = $PayloadRelative; reason = $safetyReason; componentId = $ComponentId }) | Out-Null
    return $false
  }
  # 3) case-insensitive destination collision detection (per target stage)
  $lowerPayload = ($TargetStage + '|' + $PayloadRelative).ToLowerInvariant()
  if ($Owners.ContainsKey($lowerPayload)) {
    Add-ManifestError -Result $Result -Message ("duplicate payload destination (case-insensitive collision): '{0}' claimed by '{1}' and '{2}'" -f $PayloadRelative, $Owners[$lowerPayload], $ComponentId)
    return $false
  }
  $Owners[$lowerPayload] = $ComponentId
  $entry = [ordered]@{
    relativePath      = $PayloadRelative
    sizeBytes         = [long]$File.Length
    sha256            = (Get-ManifestSha256File -Path $File.FullName)
    componentId       = $ComponentId
    artifactRole      = $Category
    installTargetPath = $InstallTargetPath
    targetStage       = $TargetStage
  }
  if (-not [string]::IsNullOrWhiteSpace($SourceRelativePath)) {
    $entry.sourceRelativePath = $SourceRelativePath
  }
  $Entries.Add($entry) | Out-Null
  return $true
}

foreach ($component in $profileComponents.Active) {
  $id = [string](Get-ManifestProperty $component 'componentId')
  $category = [string](Get-ManifestProperty $component 'category')
  $mapping = Get-ManifestProperty $component 'payloadMapping'
  if ($null -eq $mapping) {
    Add-ManifestError -Result $result -Message ("component {0}: missing payloadMapping" -f $id)
    continue
  }
  $mappingProfiles = Get-ManifestProperty $mapping 'profiles'
  $mapsToProfile = $false
  if ($null -ne $mappingProfiles) {
    foreach ($p in @($mappingProfiles)) { if ([string]$p -eq $profileName) { $mapsToProfile = $true } }
  }
  if (-not $mapsToProfile) { continue }

  $sourcePath = [string](Get-ManifestProperty $mapping 'sourcePath')
  $targetPath = [string](Get-ManifestProperty $mapping 'targetPath')
  $patterns = Get-ManifestProperty $mapping 'excludePatterns'
  if ($null -eq $patterns) { $patterns = @() }

  # build-artifact components ride exclusively on the build artifact inventory
  if ($sourcePath -ilike 'src/*') { continue }

  $safeSource = Test-ManifestSafeRelativePath -Path $sourcePath
  if ($null -eq $safeSource) {
    Add-ManifestError -Result $result -Message ("component {0}: unsafe payload source path '{1}' (absolute or traversal)" -f $id, $sourcePath)
    continue
  }
  # target path must name a stage: '{app}/...' (installed payload) or
  # '{tmp}/...' (installer-embedded, extracted only to the Inno temp stage)
  $targetStage = $null
  if ($targetPath -ilike '{app}/*') { $targetStage = 'app' }
  elseif ($targetPath -ilike '{tmp}/*') { $targetStage = 'tmp' }
  else {
    Add-ManifestError -Result $result -Message ("component {0}: ambiguous install target path '{1}' (expected '{{app}}/...' or '{{tmp}}/...' mapping)" -f $id, $targetPath)
    continue
  }
  $safeTarget = Test-ManifestSafeRelativePath -Path $targetPath.Substring(6)
  if ($null -eq $safeTarget) {
    Add-ManifestError -Result $result -Message ("component {0}: unsafe install target path '{1}'" -f $id, $targetPath)
    continue
  }

  $sourceFull = Join-Path $RootPath ($safeSource.Replace('/', $ds))
  $sourceIsFile = Test-Path -LiteralPath $sourceFull -PathType Leaf
  $sourceIsDir = Test-Path -LiteralPath $sourceFull -PathType Container
  if (-not $sourceIsFile -and -not $sourceIsDir) {
    $required = [bool](Get-ManifestProperty $component 'required')
    if ($required) {
      Add-ManifestPending -Result $result -Message ("required dependency source not found: {0} (component {1})" -f $safeSource, $id)
    }
    else {
      Add-ManifestWarning -Result $result -Message ("optional dependency source not found: {0} (component {1}); skipped" -f $safeSource, $id)
    }
    continue
  }

  $componentAdded = $false
  $candidates = New-Object System.Collections.Generic.List[object]
  if ($sourceIsFile) {
    # file artifact: the install target names the file itself
    $file = Get-Item -LiteralPath $sourceFull
    if (($file.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
      Add-ManifestError -Result $result -Message ("component {0}: reparse-point file rejected: {1}" -f $id, $safeSource)
      continue
    }
    $candidates.Add([pscustomobject]@{
      File = $file
      RelativeInComponent = [System.IO.Path]::GetFileName($safeSource)
      PayloadOverride = $safeTarget
    }) | Out-Null
  }
  else {
    $sourceRootPrefix = (Get-Item -LiteralPath $sourceFull).FullName
    if (-not $sourceRootPrefix.EndsWith($ds)) { $sourceRootPrefix += $ds }
    # enumerate directories and files so reparse-point directories (junctions,
    # symlinks) are detected and their subtrees never enter the payload
    $rejectedDirPrefixes = New-Object System.Collections.Generic.List[string]
    foreach ($item in @(Get-ChildItem -LiteralPath $sourceFull -Recurse -Force)) {
      if ($item.PSIsContainer) {
        if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
          Add-ManifestError -Result $result -Message ("component {0}: reparse-point directory rejected (containment policy): {1}" -f $id, $item.FullName)
          $rejectedDirPrefixes.Add($item.FullName + $ds) | Out-Null
        }
        continue
      }
      $skipItem = $false
      foreach ($prefix in $rejectedDirPrefixes) {
        if ($item.FullName.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { $skipItem = $true; break }
      }
      if ($skipItem) { continue }
      if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        Add-ManifestError -Result $result -Message ("component {0}: reparse-point file rejected: {1}" -f $id, $item.FullName)
        continue
      }
      $relativeInComponent = $item.FullName.Substring($sourceRootPrefix.Length).Replace('\', '/')
      $candidates.Add([pscustomobject]@{
        File = $item
        RelativeInComponent = $relativeInComponent
        PayloadOverride = $null
      }) | Out-Null
    }
  }

  $stageToken = '{' + $targetStage + '}'
  foreach ($candidate in $candidates) {
    $payloadRelative = $candidate.PayloadOverride
    $installTarget = $targetPath
    if ($null -eq $payloadRelative) {
      $payloadRelative = ('{0}/{1}' -f $safeTarget, $candidate.RelativeInComponent)
      $installTarget = ('{0}/{1}' -f $stageToken, $payloadRelative)
    }
    $sourceRelative = ('{0}/{1}' -f $safeSource, $candidate.RelativeInComponent)
    if ($sourceIsFile) { $sourceRelative = $safeSource }
    $admitted = Add-ComponentEntry -ComponentId $id -Category $category `
      -RelativeInComponent $candidate.RelativeInComponent `
      -PayloadRelative $payloadRelative -TargetStage $targetStage `
      -InstallTargetPath $installTarget `
      -SourceRelativePath $sourceRelative `
      -File $candidate.File -Patterns $patterns `
      -Result $result -Entries $entries -Excluded $excluded -Owners $destinationOwners
    if ($admitted) { $componentAdded = $true }
  }

  if ($componentAdded) {
    $componentIds.Add($id) | Out-Null
    if ($id -ilike 'php-8.*') {
      $phpComponentIds[$id] = $true
    }
  }
}

# --- build artifact inventory pass (application + icon) ---------------------------
if ($null -ne $buildInventory -and $null -ne $inventory) {
  foreach ($artifact in @(Get-ManifestProperty $buildInventory 'artifacts')) {
    $artifactId = [string](Get-ManifestProperty $artifact 'dependencyComponentId')
    $artifactRelative = [string](Get-ManifestProperty $artifact 'relativePath')
    $artifactSha = [string](Get-ManifestProperty $artifact 'sha256')
    $artifactFull = Join-Path $RootPath ($artifactRelative.Replace('/', $ds))
    if (-not (Test-Path -LiteralPath $artifactFull -PathType Leaf)) {
      Add-ManifestPending -Result $result -Message ("build inventory artifact not found on disk: {0}" -f $artifactRelative)
      continue
    }
    $actualSha = Get-ManifestSha256File -Path $artifactFull
    if ($actualSha -ne $artifactSha) {
      Add-ManifestError -Result $result -Message ("build artifact content drift since build inventory: {0} (recorded {1}, actual {2})" -f $artifactRelative, $artifactSha, $actualSha)
      continue
    }
    # install target from the authoritative dependency inventory mapping
    $component = $null
    foreach ($candidate in @(Get-ManifestProperty $inventory 'components')) {
      if ([string](Get-ManifestProperty $candidate 'componentId') -eq $artifactId) { $component = $candidate; break }
    }
    if ($null -eq $component) {
      Add-ManifestError -Result $result -Message ("build artifact component not declared by the dependency inventory: {0}" -f $artifactId)
      continue
    }
    $targetPath = [string](Get-ManifestProperty $component 'payloadMapping.targetPath')
    if ($targetPath -inotlike '{app}/*') {
      Add-ManifestError -Result $result -Message ("component {0}: ambiguous install target path '{1}' (expected '{{app}}/...' mapping)" -f $artifactId, $targetPath)
      continue
    }
    $safeTarget = Test-ManifestSafeRelativePath -Path $targetPath.Substring(6)
    if ($null -eq $safeTarget) {
      Add-ManifestError -Result $result -Message ("component {0}: unsafe install target path '{1}'" -f $artifactId, $targetPath)
      continue
    }
    $safetyReason = Get-ManifestSafetyExclusionReason -PayloadRelativePath $safeTarget -FilePath $artifactFull
    if ($null -ne $safetyReason) {
      $excluded.Add([ordered]@{ relativePath = $safeTarget; reason = $safetyReason; componentId = $artifactId }) | Out-Null
      continue
    }
    $lowerPayload = ('app|' + $safeTarget).ToLowerInvariant()
    if ($destinationOwners.ContainsKey($lowerPayload)) {
      Add-ManifestError -Result $result -Message ("duplicate payload destination: '{0}' claimed by '{1}' and '{2}'" -f $safeTarget, $destinationOwners[$lowerPayload], $artifactId)
      continue
    }
    $destinationOwners[$lowerPayload] = $artifactId
    $entries.Add([ordered]@{
      relativePath      = $safeTarget
      sizeBytes         = [long](Get-Item -LiteralPath $artifactFull).Length
      sha256            = $actualSha
      componentId       = $artifactId
      artifactRole      = [string](Get-ManifestProperty $artifact 'artifactRole')
      installTargetPath = $targetPath
      targetStage       = 'app'
    }) | Out-Null
    $componentIds.Add($artifactId) | Out-Null
  }
}

# --- profile runtime selection ----------------------------------------------------
Test-ManifestPayloadRuntimeSelection -ProfileName $profileName -ComponentIdsByPhp $phpComponentIds -Result $result

# --- observed staging comparison (expected payload vs staged contents) -------------
if (-not [string]::IsNullOrWhiteSpace($StagingRoot)) {
  if (-not (Test-Path -LiteralPath $StagingRoot -PathType Container)) {
    Add-ManifestPending -Result $result -Message ("staging root not found: {0}" -f $StagingRoot)
  }
  else {
    $expectedSet = @{}
    foreach ($entry in $entries) {
      # '{tmp}'-stage entries are installer-embedded, never staged payload files
      if ([string](Get-ManifestProperty $entry 'targetStage') -eq 'tmp') { continue }
      $expectedSet[[string](Get-ManifestProperty $entry 'relativePath').ToLowerInvariant()] = $true
    }
    $stagingRootFull = (Get-Item -LiteralPath $StagingRoot).FullName
    if (-not $stagingRootFull.EndsWith($ds)) { $stagingRootFull += $ds }
    foreach ($file in @(Get-ChildItem -LiteralPath $StagingRoot -File -Recurse -Force)) {
      if (($file.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        Add-ManifestError -Result $result -Message ("reparse-point file rejected in staging: {0}" -f $file.FullName)
        continue
      }
      $relative = $file.FullName.Substring($stagingRootFull.Length).Replace('\', '/')
      if (-not $expectedSet.ContainsKey($relative.ToLowerInvariant())) {
        Add-ManifestError -Result $result -Message ("unexpected staging file not covered by the expected payload: {0}" -f $relative)
      }
    }
    foreach ($entry in $entries) {
      if ([string](Get-ManifestProperty $entry 'targetStage') -eq 'tmp') { continue }
      $relative = [string](Get-ManifestProperty $entry 'relativePath')
      $stagedFull = Join-Path $StagingRoot ($relative.Replace('/', $ds))
      if (-not (Test-Path -LiteralPath $stagedFull -PathType Leaf)) {
        Add-ManifestError -Result $result -Message ("expected payload file missing from staging: {0}" -f $relative)
        continue
      }
      $stagedSha = Get-ManifestSha256File -Path $stagedFull
      $recordedSha = [string](Get-ManifestProperty $entry 'sha256')
      if ($stagedSha -ne $recordedSha) {
        Add-ManifestError -Result $result -Message ("staged content drift for {0} (expected {1}, staged {2})" -f $relative, $recordedSha, $stagedSha)
      }
    }
  }
}

# --- deterministic document ---------------------------------------------------------
$sortedEntries = Sort-ManifestRecords -Items $entries -KeyNames @('relativePath')
$orderedEntries = New-Object System.Collections.Generic.List[object]
foreach ($e in $sortedEntries) { $orderedEntries.Add($e) }
$sortedExcluded = Sort-ManifestRecords -Items $excluded -KeyNames @('relativePath', 'reason')
$orderedExcluded = New-Object System.Collections.Generic.List[object]
foreach ($e in $sortedExcluded) { $orderedExcluded.Add($e) }

$totalBytes = 0L
foreach ($e in $orderedEntries) { $totalBytes = $totalBytes + [long](Get-ManifestProperty $e 'sizeBytes') }

$upstreamBindings = @()
if ($null -ne $inventoryRelativeForBinding) {
  $upstreamBindings += (New-ManifestUpstreamBinding -Role 'dependency-inventory' `
    -RelativePath $inventoryRelativeForBinding `
    -Sha256 (Get-ManifestSha256File -Path $DependencyInventoryPath))
}
if ($null -ne $buildRelativeForBinding) {
  $upstreamBindings += (New-ManifestUpstreamBinding -Role 'build-artifact-inventory' `
    -RelativePath $buildRelativeForBinding `
    -Sha256 (Get-ManifestSha256File -Path $BuildInventoryPath))
}

$workspaceViolations = Get-ManifestWorkspaceViolations -RootPath $RootPath -Components $(if ($null -ne $inventory) { Get-ManifestProperty $inventory 'components' } else { $null })
$releaseEligible = ($modeName -eq 'Release' -and $result.Errors.Count -eq 0 -and $result.Pendings.Count -eq 0)
$document = [ordered]@{
  schemaVersion    = '1.0'
  manifestKind     = 'payload'
  product          = (New-ManifestProductIdentity -ReleaseIdentity $releaseIdentity -SourceRevision (Get-ManifestSourceRevision -RootPath $RootPath))
  installerProfile = $profileName
  architecture     = 'x64'
  generationMode   = $modeName
  releaseEligible  = $releaseEligible
  testOnly         = ($modeName -eq 'SyntheticTest')
  workspaceState   = $workspaceViolations.State
  upstreamBindings = $upstreamBindings
  entries          = $orderedEntries
  excludedEntries  = $orderedExcluded
  statistics       = [ordered]@{
    fileCount      = $orderedEntries.Count
    totalBytes     = $totalBytes
    excludedCount  = $orderedExcluded.Count
    componentCount = $componentIds.Count
  }
}

# --- approval gate (all modes; preserves the BR08-C1 approval model) ---------------
# Pending approvals are recorded in every mode (exit 2); Release additionally
# enforces the full evidence set (hashes, versions, license, provenance).
if ($null -ne $inventory) {
  Test-ManifestApprovalState -Inventory $inventory -ProfileName $profileName -Result $result -RequireApprovals ($modeName -eq 'Release')
}

# --- emit ---------------------------------------------------------------------------
# T38 contract: a failed or approval-pending run never overwrites a prior
# valid record. Errors never write. Pendings: Development mode writes staged
# diagnostic records (marked non-release); SyntheticTest and Release never
# write when prerequisites or approvals are missing.
Write-ManifestResult -Result $result -Label ("payload manifest (profile {0})" -f $profileName)
if ($result.Errors.Count -gt 0) { exit 1 }
if ($result.Pendings.Count -gt 0 -and $modeName -ne 'Development') {
  if (Test-Path -LiteralPath $OutputPath -PathType Leaf) {
    Write-Host ("prior payload manifest output preserved at {0}; approval-pending record not written" -f $OutputPath)
  }
  exit 2
}
if ($result.Pendings.Count -gt 0 -and (Test-Path -LiteralPath $OutputPath -PathType Leaf)) {
  Write-Host ("prior payload manifest output preserved at {0}; degraded diagnostic not written" -f $OutputPath)
  exit 2
}

try {
  # input-output containment: a generated record must never land inside a
  # mapped payload source directory, or a later run would ingest it as payload
  $overlap = Test-ManifestOutputOverlap -OutputPath $OutputPath -RootPath $RootPath -Components $profileComponents.Active
  if ($null -ne $overlap) {
    Write-Host ("ERROR: output path overlaps a mapped payload source directory ({0}): {1}" -f $overlap, $OutputPath)
    exit 3
  }
  Write-ManifestJsonFile -Object $document -Path $OutputPath -RepoRoot $RootPath
}
catch {
  Write-Host ("ERROR: {0}" -f $_.Exception.Message)
  exit 3
}
Write-Host ("payload manifest written: {0} ({1} file(s), {2} exclusion(s))" -f $OutputPath, $orderedEntries.Count, $orderedExcluded.Count)
if ($result.Pendings.Count -gt 0) { exit 2 }
exit 0
