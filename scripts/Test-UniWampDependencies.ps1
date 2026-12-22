[CmdletBinding()]
param(
  [string]$Mode = 'Inventory',
  [string]$InventoryPath = '',
  [string]$SchemaPath = '',
  [string]$ObservationPath = '',
  [string]$Profile = 'All'
)

$ErrorActionPreference = 'Stop'

$script:DependencyProfileNames = @('PHP82', 'PHP83', 'PHP84', 'PHP85', 'Full')
$script:DependencySchemaVersion = '1.0'
$script:DependencySchemaVersions = @('1.0', '1.1')
$script:DependencyLifecycleStates = @('ACTIVE', 'RETIRED')
$script:DependencyVerificationMethods = @('single-file-sha256', 'directory-tree-sha256', 'archive-sha256')
$script:DependencyArchitectures = @('x64', 'x86', 'any', 'unknown')
$script:DependencyCategories = @(
  'application', 'prerequisite', 'runtime', 'database',
  'web-server', 'tool', 'repository-content', 'asset'
)
$script:DependencyApprovalStates = @('PENDING', 'APPROVED', 'REJECTED', 'RETIRED')
$script:DependencyArtifactTypes = @('file', 'directory', 'phar', 'placeholder')

function Get-DependencyProperty {
  param($Object, [string]$Name)
  if ($null -eq $Object) { return $null }
  $prop = $Object.PSObject.Properties[$Name]
  if ($null -eq $prop) { return $null }
  return $prop.Value
}

function Test-DependencyHasProperty {
  param($Object, [string]$Name)
  if ($null -eq $Object) { return $false }
  return ($null -ne $Object.PSObject.Properties[$Name])
}

function New-DependencyValidationResult {
  return [pscustomobject]@{
    Errors   = New-Object 'System.Collections.Generic.List[string]'
    Pendings = New-Object 'System.Collections.Generic.List[string]'
    Warnings = New-Object 'System.Collections.Generic.List[string]'
  }
}

function Test-DependencySha256Format {
  param([string]$Value)
  if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
  return ($Value -match '^[0-9a-fA-F]{64}$')
}

function Test-DependencyPlaceholderChecksum {
  param([string]$Value)
  if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
  if (-not (Test-DependencySha256Format -Value $Value)) { return $false }
  $lower = $Value.ToLowerInvariant()
  $chars = $lower.ToCharArray()
  $first = $chars[0]
  $allSame = $true
  foreach ($c in $chars) { if ($c -ne $first) { $allSame = $false; break } }
  if ($allSame) { return $true }
  $knownPlaceholders = @('deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef')
  foreach ($p in $knownPlaceholders) { if ($lower -eq $p) { return $true } }
  return $false
}

function Test-DependencySafeRepoPath {
  param([string]$Path)
  if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
  if ($Path -match '^[A-Za-z]:' -or $Path.StartsWith('/') -or $Path.StartsWith('\')) { return $false }
  if ($Path.Contains('\')) { return $false }
  foreach ($segment in $Path.Split('/')) {
    if ($segment -eq '' -or $segment -eq '.' -or $segment -eq '..') { return $false }
  }
  return $true
}

function Test-DependencySafeTargetPath {
  param([string]$Path)
  if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
  if ($Path.Contains('\')) { return $false }
  if ($Path -match '^[A-Za-z]:' -or $Path.StartsWith('/')) { return $false }
  if ($Path.Contains('..')) { return $false }
  if (-not ($Path.StartsWith('{app}/') -or $Path.StartsWith('{tmp}/'))) { return $false }
  $rest = $Path.Substring($Path.IndexOf('/') + 1)
  foreach ($segment in $rest.Split('/')) {
    if ($segment -eq '' -or $segment -eq '.') { return $false }
  }
  return $true
}

function Get-DependencyVersionCore {
  param([string]$Value)
  if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
  $trimmed = $Value.Trim()
  $m = [regex]::Match($trimmed, '^[0-9]+(\.[0-9]+)*')
  if (-not $m.Success) { return $null }
  $rawParts = $m.Value.Split('.')
  $parts = New-Object 'System.Collections.Generic.List[int]'
  foreach ($p in $rawParts) { [void]$parts.Add([int]$p) }
  while ($parts.Count -gt 1 -and $parts[$parts.Count - 1] -eq 0) { $parts.RemoveAt($parts.Count - 1) }
  return $parts.ToArray()
}

function Test-DependencyVersionMatch {
  param([string]$ExpectedVersion, [string]$ObservedVersion)
  $expectedCore = Get-DependencyVersionCore -Value $ExpectedVersion
  $observedCore = Get-DependencyVersionCore -Value $ObservedVersion
  if ($null -eq $expectedCore -or $null -eq $observedCore) { return 'unknown' }
  $minLen = [Math]::Min($expectedCore.Count, $observedCore.Count)
  for ($i = 0; $i -lt $minLen; $i++) {
    if ($expectedCore[$i] -ne $observedCore[$i]) { return 'mismatch' }
  }
  return 'match'
}

function Read-DependencyJsonDocument {
  param([string]$Path)
  try {
    $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    return ,($raw | ConvertFrom-Json)
  }
  catch { return $null }
}

function Add-DependencyError {
  param($Result, [string]$Message)
  [void]$Result.Errors.Add($Message)
}

function Add-DependencyPending {
  param($Result, [string]$Message)
  [void]$Result.Pendings.Add($Message)
}

function Add-DependencyWarning {
  param($Result, [string]$Message)
  [void]$Result.Warnings.Add($Message)
}

function Test-DependencyInventoryDocument {
  param($Inventory, $Result)

  $script:DependencySeenPayloadMappings = @{}
  $inventorySchemaVersion = [string](Get-DependencyProperty $Inventory 'schemaVersion')
  if ($script:DependencySchemaVersions -notcontains $inventorySchemaVersion) {
    Add-DependencyError -Result $Result -Message "inventory: unsupported schemaVersion '$inventorySchemaVersion'"
  }
  $componentAllowed = @(
    'componentId', 'displayName', 'componentVersion', 'architecture', 'category',
    'applicableProfiles', 'required', 'sourcePublisher', 'sourceUrl', 'sourceArtifact',
    'artifactType', 'primaryArtifact', 'expectedSize', 'expectedSha256', 'verificationMethod',
    'provenanceEvidence', 'approvalStatus', 'redistributionStatus',
    'licenseIdentifier', 'licenseEvidence', 'payloadMapping'
  )
  if ($inventorySchemaVersion -eq '1.1') { $componentAllowed += @('lifecycleStatus', 'retirementReason') }
  $topLevelRequired = @('schemaVersion', 'inventoryVersion', 'releaseCandidate', 'supportedProfiles', 'components')
  foreach ($name in $topLevelRequired) {
    if (-not (Test-DependencyHasProperty -Object $Inventory -Name $name)) {
      Add-DependencyError -Result $Result -Message "inventory: missing required property '$name'"
    }
  }
  foreach ($prop in @($Inventory.PSObject.Properties)) {
    if ($topLevelRequired -notcontains $prop.Name) {
      Add-DependencyError -Result $Result -Message "inventory: unknown top-level property '$($prop.Name)'"
    }
  }
  $supportedProfiles = @(Get-DependencyProperty $Inventory 'supportedProfiles')
  foreach ($p in $supportedProfiles) {
    if ($script:DependencyProfileNames -notcontains [string]$p) {
      Add-DependencyError -Result $Result -Message "inventory: unsupported profile '$p' in supportedProfiles"
    }
  }
  $components = @(Get-DependencyProperty $Inventory 'components')
  if ($components.Count -eq 0) {
    Add-DependencyError -Result $Result -Message 'inventory: components array is empty'
  }

  $seenIds = @{}
  $componentRequired = @(
    'componentId', 'displayName', 'componentVersion', 'architecture', 'category',
    'applicableProfiles', 'required', 'sourcePublisher', 'sourceUrl', 'sourceArtifact',
    'artifactType', 'primaryArtifact', 'expectedSize', 'expectedSha256', 'verificationMethod',
    'provenanceEvidence', 'approvalStatus', 'redistributionStatus',
    'licenseIdentifier', 'licenseEvidence', 'payloadMapping'
  )

  foreach ($component in $components) {
    $componentId = [string](Get-DependencyProperty $component 'componentId')
    $label = if ($componentId) { $componentId } else { '<unnamed component>' }

    if ($seenIds.ContainsKey($componentId)) {
      Add-DependencyError -Result $Result -Message "inventory: duplicate componentId '$componentId'"
    }
    else { $seenIds[$componentId] = $true }

    foreach ($name in $componentRequired) {
      if (-not (Test-DependencyHasProperty -Object $component -Name $name)) {
        Add-DependencyError -Result $Result -Message "component ${label}: missing required property '$name'"
      }
    }
    foreach ($prop in @($component.PSObject.Properties)) {
      if ($componentAllowed -notcontains $prop.Name) {
        Add-DependencyError -Result $Result -Message "component ${label}: unknown property '$($prop.Name)'"
      }
    }

    $architecture = [string](Get-DependencyProperty $component 'architecture')
    if ($script:DependencyArchitectures -notcontains $architecture) {
      Add-DependencyError -Result $Result -Message "component ${label}: unsupported architecture '$architecture'"
    }
    $category = [string](Get-DependencyProperty $component 'category')
    if ($script:DependencyCategories -notcontains $category) {
      Add-DependencyError -Result $Result -Message "component ${label}: unsupported category '$category'"
    }
    $artifactType = [string](Get-DependencyProperty $component 'artifactType')
    if ($script:DependencyArtifactTypes -notcontains $artifactType) {
      Add-DependencyError -Result $Result -Message "component ${label}: unsupported artifactType '$artifactType'"
    }
    $verificationMethod = [string](Get-DependencyProperty $component 'verificationMethod')
    if ($script:DependencyVerificationMethods -notcontains $verificationMethod) {
      Add-DependencyError -Result $Result -Message "component ${label}: unsupported verificationMethod '$verificationMethod'"
    }
    $approvalStatus = [string](Get-DependencyProperty $component 'approvalStatus')
    if ($script:DependencyApprovalStates -notcontains $approvalStatus) {
      Add-DependencyError -Result $Result -Message "component ${label}: unsupported approvalStatus '$approvalStatus'"
    }
    $redistributionStatus = [string](Get-DependencyProperty $component 'redistributionStatus')
    if ($script:DependencyApprovalStates -notcontains $redistributionStatus) {
      Add-DependencyError -Result $Result -Message "component ${label}: unsupported redistributionStatus '$redistributionStatus'"
    }
    if ($approvalStatus -eq 'REJECTED' -or $approvalStatus -eq 'RETIRED') {
      Add-DependencyError -Result $Result -Message "component ${label}: technical approvalStatus '$approvalStatus' is not releasable"
    }
    if ($redistributionStatus -eq 'REJECTED' -or $redistributionStatus -eq 'RETIRED') {
      Add-DependencyError -Result $Result -Message "component ${label}: redistributionStatus '$redistributionStatus' is not releasable"
    }

    $hasLifecycleStatus = Test-DependencyHasProperty -Object $component -Name 'lifecycleStatus'
    $hasRetirementReason = Test-DependencyHasProperty -Object $component -Name 'retirementReason'
    $lifecycleStatus = 'ACTIVE'
    if ($hasLifecycleStatus) {
      $lifecycleStatus = [string](Get-DependencyProperty $component 'lifecycleStatus')
      if ($script:DependencyLifecycleStates -notcontains $lifecycleStatus) {
        Add-DependencyError -Result $Result -Message "component ${label}: unsupported lifecycleStatus '$lifecycleStatus'"
      }
    }
    if ($inventorySchemaVersion -eq '1.0' -and ($hasLifecycleStatus -or $hasRetirementReason)) {
      Add-DependencyError -Result $Result -Message "component ${label}: lifecycleStatus/retirementReason require schemaVersion 1.1"
    }
    $retirementReason = Get-DependencyProperty $component 'retirementReason'
    $applicableProfiles = @(Get-DependencyProperty $component 'applicableProfiles')
    $mappingForLifecycle = Get-DependencyProperty $component 'payloadMapping'
    $mappingProfilesForLifecycle = @(Get-DependencyProperty $mappingForLifecycle 'profiles')
    if ($lifecycleStatus -eq 'RETIRED') {
      if ([string]::IsNullOrWhiteSpace([string]$retirementReason)) {
        Add-DependencyError -Result $Result -Message "component ${label}: RETIRED component requires retirementReason"
      }
      if ([bool](Get-DependencyProperty $component 'required')) {
        Add-DependencyError -Result $Result -Message "component ${label}: RETIRED component must not be required"
      }
      if ($applicableProfiles.Count -gt 0) {
        Add-DependencyError -Result $Result -Message "component ${label}: RETIRED component must not belong to an active profile"
      }
      if ($mappingProfilesForLifecycle.Count -gt 0) {
        Add-DependencyError -Result $Result -Message "component ${label}: RETIRED component must not map to an active payload profile"
      }
      if ($approvalStatus -eq 'APPROVED' -or $redistributionStatus -eq 'APPROVED') {
        Add-DependencyError -Result $Result -Message "component ${label}: RETIRED component must not be APPROVED for release"
      }
    }
    elseif ($applicableProfiles.Count -eq 0) {
      Add-DependencyError -Result $Result -Message "component ${label}: applicableProfiles is empty"
    }
    foreach ($p in $applicableProfiles) {
      if ($script:DependencyProfileNames -notcontains [string]$p) {
        Add-DependencyError -Result $Result -Message "component ${label}: unsupported profile '$p' in applicableProfiles"
      }
      elseif ($supportedProfiles -notcontains $p) {
        Add-DependencyError -Result $Result -Message "component ${label}: profile '$p' not declared in inventory supportedProfiles"
      }
    }

    $sourceArtifact = [string](Get-DependencyProperty $component 'sourceArtifact')
    if (-not (Test-DependencySafeRepoPath -Path $sourceArtifact)) {
      Add-DependencyError -Result $Result -Message "component ${label}: unsafe sourceArtifact path '$sourceArtifact'"
    }
    $primaryArtifact = Get-DependencyProperty $component 'primaryArtifact'
    if ($null -ne $primaryArtifact -and -not (Test-DependencySafeRepoPath -Path ([string]$primaryArtifact))) {
      Add-DependencyError -Result $Result -Message "component ${label}: unsafe primaryArtifact path '$primaryArtifact'"
    }

    $expectedSha256 = Get-DependencyProperty $component 'expectedSha256'
    if ($null -ne $expectedSha256) {
      $shaText = [string]$expectedSha256
      if (-not (Test-DependencySha256Format -Value $shaText)) {
        Add-DependencyError -Result $Result -Message "component ${label}: invalid expectedSha256 format"
      }
      elseif (Test-DependencyPlaceholderChecksum -Value $shaText) {
        Add-DependencyError -Result $Result -Message "component ${label}: placeholder expectedSha256 checksum is not allowed"
      }
    }

    $provenanceEvidence = @(Get-DependencyProperty $component 'provenanceEvidence')
    if ($approvalStatus -eq 'APPROVED') {
      if ($null -eq $expectedSha256) {
        Add-DependencyError -Result $Result -Message "component ${label}: APPROVED technical status requires expectedSha256"
      }
      $expectedSize = Get-DependencyProperty $component 'expectedSize'
      if ($null -eq $expectedSize) {
        Add-DependencyError -Result $Result -Message "component ${label}: APPROVED technical status requires expectedSize"
      }
      $hasIndependent = $false
      foreach ($entry in $provenanceEvidence) {
        if (([string]$entry).StartsWith('independent:')) { $hasIndependent = $true; break }
      }
      if (-not $hasIndependent) {
        Add-DependencyError -Result $Result -Message "component ${label}: APPROVED technical status requires at least one 'independent:' provenanceEvidence entry"
      }
    }

    $licenseIdentifier = Get-DependencyProperty $component 'licenseIdentifier'
    $licenseEvidence = Get-DependencyProperty $component 'licenseEvidence'
    if ($redistributionStatus -eq 'APPROVED') {
      if ([string]::IsNullOrWhiteSpace([string]$licenseIdentifier)) {
        Add-DependencyError -Result $Result -Message "component ${label}: APPROVED redistribution status requires licenseIdentifier"
      }
      if ([string]::IsNullOrWhiteSpace([string]$licenseEvidence)) {
        Add-DependencyError -Result $Result -Message "component ${label}: APPROVED redistribution status requires licenseEvidence"
      }
    }

    $mapping = Get-DependencyProperty $component 'payloadMapping'
    if ($null -eq $mapping) {
      Add-DependencyError -Result $Result -Message "component ${label}: missing payloadMapping"
      continue
    }
    $mappingRequired = @('profiles', 'sourcePath', 'targetPath', 'excludePatterns')
    foreach ($name in $mappingRequired) {
      if (-not (Test-DependencyHasProperty -Object $mapping -Name $name)) {
        Add-DependencyError -Result $Result -Message "component ${label}: payloadMapping missing required property '$name'"
      }
    }
    foreach ($prop in @($mapping.PSObject.Properties)) {
      if ($mappingRequired -notcontains $prop.Name) {
        Add-DependencyError -Result $Result -Message "component ${label}: payloadMapping unknown property '$($prop.Name)'"
      }
    }
    $mappingProfiles = @(Get-DependencyProperty $mapping 'profiles')
    if ($mappingProfiles.Count -ne $applicableProfiles.Count) {
      Add-DependencyError -Result $Result -Message "component ${label}: payloadMapping.profiles does not match applicableProfiles"
    }
    else {
      foreach ($p in $mappingProfiles) {
        if ($applicableProfiles -notcontains $p) {
          Add-DependencyError -Result $Result -Message "component ${label}: payloadMapping.profiles does not match applicableProfiles"
          break
        }
      }
    }
    $mappingSourcePath = [string](Get-DependencyProperty $mapping 'sourcePath')
    if ($mappingSourcePath -ne $sourceArtifact) {
      Add-DependencyError -Result $Result -Message "component ${label}: payloadMapping.sourcePath differs from sourceArtifact"
    }
    if (-not (Test-DependencySafeRepoPath -Path $mappingSourcePath)) {
      Add-DependencyError -Result $Result -Message "component ${label}: unsafe payloadMapping.sourcePath '$mappingSourcePath'"
    }
    $targetPath = [string](Get-DependencyProperty $mapping 'targetPath')
    if (-not (Test-DependencySafeTargetPath -Path $targetPath)) {
      Add-DependencyError -Result $Result -Message "component ${label}: unsafe payloadMapping.targetPath '$targetPath'"
    }
    $excludePatterns = @(Get-DependencyProperty $mapping 'excludePatterns')
    foreach ($pattern in $excludePatterns) {
      $patternText = [string]$pattern
      if ($patternText.Contains('..')) {
        Add-DependencyError -Result $Result -Message "component ${label}: excludePattern '$patternText' must not contain '..'"
      }
    }

    $mappingKey = "$mappingSourcePath=>$targetPath"
    foreach ($p in $mappingProfiles) {
      $seenKey = "$p|$targetPath"
      if ($script:DependencySeenPayloadMappings.ContainsKey($seenKey)) {
        Add-DependencyError -Result $Result -Message "component ${label}: duplicate payload mapping for profile '$p' ($mappingKey)"
      }
      else { $script:DependencySeenPayloadMappings[$seenKey] = $componentId }
    }
  }
}

function Resolve-DependencyProfileName {
  param([string]$ProfileName)
  if ([string]::IsNullOrWhiteSpace($ProfileName)) { return @() }
  if ($ProfileName -eq 'All') { return @($script:DependencyProfileNames) }
  if ($script:DependencyProfileNames -contains $ProfileName) { return @($ProfileName) }
  return @()
}

function Get-DependencyComponentsForProfile {
  param($Inventory, [string]$ProfileName)
  $components = @(Get-DependencyProperty $Inventory 'components')
  $selected = New-Object 'System.Collections.Generic.List[object]'
  foreach ($component in $components) {
    if ([string](Get-DependencyProperty $component 'lifecycleStatus') -eq 'RETIRED') { continue }
    $mapping = Get-DependencyProperty $component 'payloadMapping'
    $mappingProfiles = @(Get-DependencyProperty $mapping 'profiles')
    if ($ProfileName -eq 'All' -or ($mappingProfiles -contains $ProfileName)) {
      [void]$selected.Add($component)
    }
  }
  return $selected.ToArray()
}

function Compare-DependencyObservation {
  param($Inventory, $Observation, [string]$ProfileName, $Result)

  $components = Get-DependencyComponentsForProfile -Inventory $Inventory -ProfileName $ProfileName
  $componentMap = @{}
  foreach ($component in $components) {
    $componentMap[[string](Get-DependencyProperty $component 'componentId')] = $component
  }
  $allIds = @{}
  foreach ($component in @(Get-DependencyProperty $Inventory 'components')) {
    $allIds[[string](Get-DependencyProperty $component 'componentId')] = $true
  }

  $observedComponents = @(Get-DependencyProperty $Observation 'components')
  $lifecycleMap = @{}
  foreach ($declared in @(Get-DependencyProperty $Inventory 'components')) {
    $lifecycleMap[[string](Get-DependencyProperty $declared 'componentId')] = [string](Get-DependencyProperty $declared 'lifecycleStatus')
  }
  foreach ($observed in $observedComponents) {
    $observedId = [string](Get-DependencyProperty $observed 'componentId')
    if (-not $allIds.ContainsKey($observedId)) {
      Add-DependencyError -Result $Result -Message "observation: component '$observedId' is not declared in the inventory"
    }
    elseif ($lifecycleMap[$observedId] -eq 'RETIRED' -and [bool](Get-DependencyProperty $observed 'present')) {
      Add-DependencyError -Result $Result -Message "observation: retired component '$observedId' is present in the release input root"
    }
  }

  foreach ($component in $components) {
    $componentId = [string](Get-DependencyProperty $component 'componentId')
    $required = [bool](Get-DependencyProperty $component 'required')
    $approvalStatus = [string](Get-DependencyProperty $component 'approvalStatus')
    $redistributionStatus = [string](Get-DependencyProperty $component 'redistributionStatus')
    $expectedSha256 = Get-DependencyProperty $component 'expectedSha256'
    $expectedSize = Get-DependencyProperty $component 'expectedSize'
    $expectedVersion = [string](Get-DependencyProperty $component 'componentVersion')
    $expectedArchitecture = [string](Get-DependencyProperty $component 'architecture')
    $inventoryMethod = [string](Get-DependencyProperty $component 'verificationMethod')

    $observed = $null
    foreach ($candidate in $observedComponents) {
      if ([string](Get-DependencyProperty $candidate 'componentId') -eq $componentId) { $observed = $candidate; break }
    }

    if ($null -eq $observed) {
      if ($required) { Add-DependencyPending -Result $Result -Message "component ${componentId}: required component missing from observation" }
      else { Add-DependencyWarning -Result $Result -Message "component ${componentId}: optional component missing from observation" }
      continue
    }
    $present = [bool](Get-DependencyProperty $observed 'present')
    if (-not $present) {
      if ($required) { Add-DependencyPending -Result $Result -Message "component ${componentId}: required component not present in input root" }
      else { Add-DependencyWarning -Result $Result -Message "component ${componentId}: optional component not present in input root" }
      continue
    }

    if ($approvalStatus -eq 'PENDING') {
      Add-DependencyPending -Result $Result -Message "component ${componentId}: technical approval is PENDING"
    }
    if ($redistributionStatus -eq 'PENDING') {
      Add-DependencyPending -Result $Result -Message "component ${componentId}: redistribution approval is PENDING"
    }

    $observedMethod = [string](Get-DependencyProperty $observed 'verificationMethod')
    if (-not [string]::IsNullOrWhiteSpace($inventoryMethod) -and -not [string]::IsNullOrWhiteSpace($observedMethod) `
        -and $inventoryMethod -ne $observedMethod) {
      Add-DependencyError -Result $Result -Message "component ${componentId}: verificationMethod mismatch (inventory '$inventoryMethod' vs observation '$observedMethod')"
    }

    if ($null -eq $expectedSha256) {
      Add-DependencyPending -Result $Result -Message "component ${componentId}: no approved expectedSha256 to compare"
    }
    else {
      $observedSha256 = [string](Get-DependencyProperty $observed 'observedSha256')
      if ([string]::IsNullOrWhiteSpace($observedSha256)) {
        Add-DependencyPending -Result $Result -Message "component ${componentId}: observation has no hash to compare"
      }
      elseif (-not $observedSha256.Equals([string]$expectedSha256, [System.StringComparison]::OrdinalIgnoreCase)) {
        Add-DependencyError -Result $Result -Message "component ${componentId}: SHA-256 mismatch"
      }
      $observedSize = Get-DependencyProperty $observed 'observedSize'
      if ($null -eq $observedSize) {
        Add-DependencyPending -Result $Result -Message "component ${componentId}: observation has no size to compare"
      }
      elseif ($null -ne $expectedSize -and [long]$observedSize -ne [long]$expectedSize) {
        Add-DependencyError -Result $Result -Message "component ${componentId}: size mismatch (expected $expectedSize vs observed $observedSize)"
      }
    }

    $observedArchitecture = [string](Get-DependencyProperty $observed 'observedArchitecture')
    if (($expectedArchitecture -eq 'x64' -or $expectedArchitecture -eq 'x86') `
        -and ($observedArchitecture -eq 'x64' -or $observedArchitecture -eq 'x86' -or $observedArchitecture -eq 'arm64') `
        -and $observedArchitecture -ne $expectedArchitecture) {
      Add-DependencyError -Result $Result -Message "component ${componentId}: architecture mismatch (expected $expectedArchitecture vs observed $observedArchitecture)"
    }
    elseif (($expectedArchitecture -eq 'x64' -or $expectedArchitecture -eq 'x86') `
        -and ($observedArchitecture -eq 'unknown' -or [string]::IsNullOrWhiteSpace($observedArchitecture))) {
      Add-DependencyWarning -Result $Result -Message "component ${componentId}: architecture could not be observed"
    }

    $observedVersion = [string](Get-DependencyProperty $observed 'observedVersion')
    if (-not [string]::IsNullOrWhiteSpace($observedVersion) -and $expectedVersion -ne 'UNKNOWN') {
      $versionOutcome = Test-DependencyVersionMatch -ExpectedVersion $expectedVersion -ObservedVersion $observedVersion
      if ($versionOutcome -eq 'mismatch') {
        Add-DependencyError -Result $Result -Message "component ${componentId}: version mismatch (expected '$expectedVersion' vs observed '$observedVersion')"
      }
    }
  }
}

function Test-DependencyReleaseEligibility {
  param($Inventory, [string]$ProfileName, $Observation, $Result)

  $profileNames = @(Resolve-DependencyProfileName -ProfileName $ProfileName)
  foreach ($profile in $profileNames) {
    $components = Get-DependencyComponentsForProfile -Inventory $Inventory -ProfileName $profile
    foreach ($component in $components) {
      $componentId = [string](Get-DependencyProperty $component 'componentId')
      $required = [bool](Get-DependencyProperty $component 'required')
      $approvalStatus = [string](Get-DependencyProperty $component 'approvalStatus')
      $redistributionStatus = [string](Get-DependencyProperty $component 'redistributionStatus')

      if ($approvalStatus -eq 'PENDING') {
        Add-DependencyPending -Result $Result -Message "profile ${profile}: component ${componentId} technical approval is PENDING"
      }
      elseif ($approvalStatus -eq 'APPROVED') {
        $expectedSha256 = Get-DependencyProperty $component 'expectedSha256'
        $expectedSize = Get-DependencyProperty $component 'expectedSize'
        $provenanceEvidence = @(Get-DependencyProperty $component 'provenanceEvidence')
        $hasIndependent = $false
        foreach ($entry in $provenanceEvidence) {
          if (([string]$entry).StartsWith('independent:')) { $hasIndependent = $true; break }
        }
        if ($null -eq $expectedSha256 -or $null -eq $expectedSize -or -not $hasIndependent) {
          Add-DependencyError -Result $Result -Message "profile ${profile}: component ${componentId} is APPROVED without complete technical evidence"
        }
      }
      elseif ($approvalStatus -eq 'REJECTED' -or $approvalStatus -eq 'RETIRED') {
        Add-DependencyError -Result $Result -Message "profile ${profile}: component ${componentId} technical approvalStatus '$approvalStatus'"
      }

      if ($redistributionStatus -eq 'PENDING') {
        Add-DependencyPending -Result $Result -Message "profile ${profile}: component ${componentId} redistribution approval is PENDING"
      }
      elseif ($redistributionStatus -eq 'APPROVED') {
        $licenseIdentifier = [string](Get-DependencyProperty $component 'licenseIdentifier')
        $licenseEvidence = [string](Get-DependencyProperty $component 'licenseEvidence')
        if ([string]::IsNullOrWhiteSpace($licenseIdentifier) -or [string]::IsNullOrWhiteSpace($licenseEvidence)) {
          Add-DependencyError -Result $Result -Message "profile ${profile}: component ${componentId} is APPROVED for redistribution without complete license evidence"
        }
      }
      elseif ($redistributionStatus -eq 'REJECTED' -or $redistributionStatus -eq 'RETIRED') {
        Add-DependencyError -Result $Result -Message "profile ${profile}: component ${componentId} redistributionStatus '$redistributionStatus'"
      }

      if ($null -ne $Observation) {
        $observed = $null
        foreach ($candidate in @(Get-DependencyProperty $Observation 'components')) {
          if ([string](Get-DependencyProperty $candidate 'componentId') -eq $componentId) { $observed = $candidate; break }
        }
        if ($null -eq $observed -or -not [bool](Get-DependencyProperty $observed 'present')) {
          if ($required) {
            Add-DependencyPending -Result $Result -Message "profile ${profile}: required component ${componentId} missing from observation"
          }
          else {
            Add-DependencyWarning -Result $Result -Message "profile ${profile}: optional component ${componentId} missing from observation"
          }
        }
      }
    }
  }
}

function Write-DependencyValidationResult {
  param($Result, [string]$Label)
  foreach ($e in $Result.Errors) { Write-Host "ERROR: $e" }
  foreach ($p in $Result.Pendings) { Write-Host "PENDING: $p" }
  foreach ($w in $Result.Warnings) { Write-Host "WARNING: $w" }
  Write-Host ("{0}: {1} error(s), {2} pending, {3} warning(s)" -f $Label, $Result.Errors.Count, $Result.Pendings.Count, $Result.Warnings.Count)
}

function Get-DependencyExitCode {
  param($Result)
  if ($Result.Errors.Count -gt 0) { return 1 }
  if ($Result.Pendings.Count -gt 0) { return 2 }
  return 0
}

function Write-DependencyAccounting {
  param($Inventory, [string]$ProfileName, $Observation)

  $allComponents = @(Get-DependencyProperty $Inventory 'components')
  $retiredCount = 0
  foreach ($component in $allComponents) {
    if ([string](Get-DependencyProperty $component 'lifecycleStatus') -eq 'RETIRED') { $retiredCount++ }
  }
  $profileNames = @(Resolve-DependencyProfileName -ProfileName $ProfileName)
  $observedComponents = @()
  if ($null -ne $Observation) { $observedComponents = @(Get-DependencyProperty $Observation 'components') }

  $uniqueAffected = @{}
  $uniqueViolations = @{}
  $perProfileFindings = 0
  $categories = @{
    'missing-expected-hash' = @{}
    'missing-version' = @{}
    'missing-technical-approval' = @{}
    'missing-redistribution-approval' = @{}
    'missing-observation' = @{}
  }
  foreach ($profile in $profileNames) {
    $components = @(Get-DependencyComponentsForProfile -Inventory $Inventory -ProfileName $profile)
    foreach ($component in $components) {
      $componentId = [string](Get-DependencyProperty $component 'componentId')
      $violations = New-Object 'System.Collections.Generic.List[string]'
      if ([string](Get-DependencyProperty $component 'approvalStatus') -eq 'PENDING') {
        $violations.Add('missing-technical-approval')
      }
      if ([string](Get-DependencyProperty $component 'redistributionStatus') -eq 'PENDING') {
        $violations.Add('missing-redistribution-approval')
      }
      if ($null -eq (Get-DependencyProperty $component 'expectedSha256')) {
        $violations.Add('missing-expected-hash')
      }
      if ([string](Get-DependencyProperty $component 'componentVersion') -eq 'UNKNOWN') {
        $violations.Add('missing-version')
      }
      if ($null -ne $Observation) {
        $observed = $null
        foreach ($candidate in $observedComponents) {
          if ([string](Get-DependencyProperty $candidate 'componentId') -eq $componentId) { $observed = $candidate; break }
        }
        $missingObservation = ($null -eq $observed) -or (-not [bool](Get-DependencyProperty $observed 'present'))
        if ($missingObservation -and [bool](Get-DependencyProperty $component 'required')) {
          $violations.Add('missing-observation')
        }
      }
      foreach ($violation in $violations) {
        $uniqueAffected[$componentId] = $true
        $uniqueViolations[$componentId + '|' + $violation] = $true
        $categories[$violation][$componentId] = $true
        $perProfileFindings++
      }
    }
  }
  $uniqueViolationCount = $uniqueViolations.Count
  Write-Host ("Accounting: inventoryRecords={0}; activeComponents={1}; retiredComponents={2}; profiles={3}" -f `
      $allComponents.Count, ($allComponents.Count - $retiredCount), $retiredCount, ($profileNames -join ','))
  Write-Host ("Accounting (profile {0}): uniqueAffectedComponents={1}; uniquePolicyViolations={2}; perProfileFindings={3}; repeatedProfileFindings={4}" -f `
      $ProfileName, $uniqueAffected.Count, $uniqueViolationCount, $perProfileFindings, ($perProfileFindings - $uniqueViolationCount))
  Write-Host ("Accounting (profile {0}): missingExpectedHashes={1}; missingVersions={2}; missingTechnicalApprovals={3}; missingRedistributionApprovals={4}; missingObservations={5}" -f `
      $ProfileName, $categories['missing-expected-hash'].Count, $categories['missing-version'].Count,
      $categories['missing-technical-approval'].Count, $categories['missing-redistribution-approval'].Count,
      $categories['missing-observation'].Count)
}

function Invoke-UniWampDependencyTool {
  param(
    [string]$Mode,
    [string]$InventoryPath,
    [string]$SchemaPath,
    [string]$ObservationPath,
    [string]$Profile
  )

  $repoRoot = Split-Path -Parent $PSScriptRoot
  if ([string]::IsNullOrWhiteSpace($InventoryPath)) {
    $InventoryPath = Join-Path $repoRoot 'installer/integrity/dependencies.json'
  }
  if ([string]::IsNullOrWhiteSpace($SchemaPath)) {
    $SchemaPath = Join-Path $repoRoot 'installer/integrity/dependencies.schema.json'
  }

  if ($Mode -ne 'Inventory' -and $Mode -ne 'Compare' -and $Mode -ne 'Eligibility') {
    [Console]::Error.WriteLine("Unsupported mode: $Mode (expected Inventory, Compare or Eligibility)")
    return 3
  }

  $profileNames = @(Resolve-DependencyProfileName -ProfileName $Profile)
  if ($profileNames.Count -eq 0) {
    [Console]::Error.WriteLine("Unsupported profile: $Profile")
    return 3
  }

  $invFull = [System.IO.Path]::GetFullPath($InventoryPath)
  if (-not (Test-Path -LiteralPath $invFull -PathType Leaf)) {
    [Console]::Error.WriteLine("Inventory file not found: $invFull")
    return 2
  }
  $schemaFull = [System.IO.Path]::GetFullPath($SchemaPath)
  if (-not (Test-Path -LiteralPath $schemaFull -PathType Leaf)) {
    [Console]::Error.WriteLine("Schema file not found: $schemaFull")
    return 2
  }

  $inventory = Read-DependencyJsonDocument -Path $invFull
  if ($null -eq $inventory) {
    [Console]::Error.WriteLine("Invalid inventory JSON: $invFull")
    return 1
  }
  if (-not (Test-DependencyHasProperty -Object $inventory -Name 'schemaVersion')) {
    [Console]::Error.WriteLine('Inventory is missing schemaVersion.')
    return 1
  }
  $schemaVersion = [string](Get-DependencyProperty $inventory 'schemaVersion')
  if ($script:DependencySchemaVersions -notcontains $schemaVersion) {
    [Console]::Error.WriteLine("Unsupported inventory schemaVersion: $schemaVersion")
    return 3
  }

  $script:DependencySeenPayloadMappings = @{}
  $validation = New-DependencyValidationResult
  Test-DependencyInventoryDocument -Inventory $inventory -Result $validation
  if ($validation.Errors.Count -gt 0) {
    Write-DependencyValidationResult -Result $validation -Label 'Inventory validation'
    return 1
  }

  $components = @(Get-DependencyProperty $inventory 'components')
  $requiredCount = 0
  $optionalCount = 0
  $retiredCount = 0
  $approvedTechnical = 0
  $approvedRedistribution = 0
  $pendingTechnical = 0
  $pendingRedistribution = 0
  foreach ($component in $components) {
    if ([string](Get-DependencyProperty $component 'lifecycleStatus') -eq 'RETIRED') { $retiredCount++; continue }
    if ([bool](Get-DependencyProperty $component 'required')) { $requiredCount++ } else { $optionalCount++ }
    $approvalStatus = [string](Get-DependencyProperty $component 'approvalStatus')
    $redistributionStatus = [string](Get-DependencyProperty $component 'redistributionStatus')
    if ($approvalStatus -eq 'APPROVED') { $approvedTechnical++ }
    if ($approvalStatus -eq 'PENDING') { $pendingTechnical++ }
    if ($redistributionStatus -eq 'APPROVED') { $approvedRedistribution++ }
    if ($redistributionStatus -eq 'PENDING') { $pendingRedistribution++ }
  }
  Write-Host ("Inventory: {0} records ({1} active: {2} required, {3} optional; {4} retired); technical APPROVED={5} PENDING={6}; redistribution APPROVED={7} PENDING={8}" -f `
      $components.Count, ($components.Count - $retiredCount), $requiredCount, $optionalCount, $retiredCount,
      $approvedTechnical, $pendingTechnical, $approvedRedistribution, $pendingRedistribution)

  if ($Mode -eq 'Inventory') {
    Write-Host 'Inventory validation passed.'
    return 0
  }

  $observation = $null
  if ($Mode -eq 'Compare' -or -not [string]::IsNullOrWhiteSpace($ObservationPath)) {
    if ([string]::IsNullOrWhiteSpace($ObservationPath)) {
      [Console]::Error.WriteLine('ObservationPath is required for Compare mode.')
      return 3
    }
    $obsFull = [System.IO.Path]::GetFullPath($ObservationPath)
    if (-not (Test-Path -LiteralPath $obsFull -PathType Leaf)) {
      [Console]::Error.WriteLine("Observation file not found: $obsFull")
      return 2
    }
    $observation = Read-DependencyJsonDocument -Path $obsFull
    if ($null -eq $observation) {
      [Console]::Error.WriteLine("Invalid observation JSON: $obsFull")
      return 1
    }
    if (-not (Test-DependencyHasProperty -Object $observation -Name 'schemaVersion')) {
      [Console]::Error.WriteLine('Observation is missing schemaVersion.')
      return 3
    }
    $obsSchemaVersion = [string](Get-DependencyProperty $observation 'schemaVersion')
    if ($script:DependencySchemaVersions -notcontains $obsSchemaVersion) {
      [Console]::Error.WriteLine("Unsupported observation schemaVersion: $obsSchemaVersion")
      return 3
    }
  }

  $result = New-DependencyValidationResult
  if ($Mode -eq 'Compare') {
    $primaryProfile = if ($Profile -eq 'All') { 'All' } else { $profileNames[0] }
    Compare-DependencyObservation -Inventory $inventory -Observation $observation -ProfileName $primaryProfile -Result $result
    Write-DependencyAccounting -Inventory $inventory -ProfileName $primaryProfile -Observation $observation
    Write-DependencyValidationResult -Result $result -Label ("Comparison (profile {0})" -f $primaryProfile)
    return (Get-DependencyExitCode -Result $result)
  }

  if ($Mode -eq 'Eligibility') {
    Test-DependencyReleaseEligibility -Inventory $inventory -ProfileName $Profile -Observation $observation -Result $result
    Write-DependencyAccounting -Inventory $inventory -ProfileName $Profile -Observation $observation
    Write-DependencyValidationResult -Result $result -Label ("Release eligibility (profile {0})" -f $Profile)
    return (Get-DependencyExitCode -Result $result)
  }

  return 3
}

if ($MyInvocation.InvocationName -ne '.') {
  exit (Invoke-UniWampDependencyTool -Mode $Mode -InventoryPath $InventoryPath -SchemaPath $SchemaPath -ObservationPath $ObservationPath -Profile $Profile)
}
