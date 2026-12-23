# New-UniWampDistributionManifest.ps1
# BR08-C2: final distribution artifact manifest binding one installer artifact
# to the exact upstream dependency inventory, build artifact inventory and
# payload manifest content (SHA-256 bindings).
#
# Commands:
#   Generate    - produce a staged distribution record for one profile.
#   VerifyChain - re-verify an existing record: upstream binding drift, every
#                 payload entry digest, approval state (Release) and the final
#                 artifact digest (post-signing modification invalidates).
#
# Modes: Development | SyntheticTest | Release.
#   Release requires authoritative approvals, complete applicable dependencies,
#   actual final artifact bytes and rejects development/synthetic evidence.
#   Production release generation stays blocked (exit 2) while BR08-C1
#   approvals are PENDING. This is intentional and must not be bypassed.
#
# Exit codes: 0 pass, 1 integrity/validation failure, 2 prerequisite missing,
# 3 unsupported invocation or schema.
[CmdletBinding()]
param(
  [string]$Command = 'Generate',
  [string]$Mode = 'Development',
  [string]$Profile = '',
  [string]$Architecture = 'x64',
  [string]$RootPath = '',
  [string]$DependencyInventoryPath = '',
  [string]$BuildInventoryPath = '',
  [string]$PayloadManifestPath = '',
  [string]$ReleaseIdentityPath = '',
  [string]$FinalArtifactPath = '',
  [string]$OutputPath = '',
  [string]$ManifestPath = ''
)

$ErrorActionPreference = 'Stop'
$script:ToolDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:ToolDir 'UniWamp.Manifest.Common.ps1')

function Write-Usage {
  Write-Host 'Usage: New-UniWampDistributionManifest.ps1 -Command Generate|VerifyChain -Mode Development|SyntheticTest|Release [-Profile PHP82|PHP83|PHP84|PHP85|Full] [-RootPath <dir>] [-DependencyInventoryPath <file>] [-BuildInventoryPath <file>] [-PayloadManifestPath <file>] [-FinalArtifactPath <file>] [-OutputPath <file>] [-ManifestPath <file>]'
}

# --- unsupported invocation gate (exit 3) ------------------------------------
if ($Command -ieq 'Generate') { $commandName = 'Generate' }
elseif ($Command -ieq 'VerifyChain') { $commandName = 'VerifyChain' }
else {
  Write-Usage
  Write-Host ("ERROR: unsupported command '{0}'" -f $Command)
  exit 3
}
$modeName = Resolve-ManifestModeName -Mode $Mode
if ($null -eq $modeName) {
  Write-Usage
  Write-Host ("ERROR: unsupported generation mode '{0}'" -f $Mode)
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

# Release generation is production-anchored: root, dependency inventory and
# every upstream path must resolve inside the authoritative repository. This
# closes the substitution hole: no fixture path can feed a release record.
function Assert-ManifestReleaseAnchoring {
  param([string[]]$Paths)
  if (-not (Test-ManifestIsAuthoritativeRoot -RootPath $RootPath)) {
    Write-Host ("ERROR: release mode requires the authoritative repository root ({0}); supplied root '{1}' is not authoritative" -f (Get-ManifestAuthoritativeRoot), $RootPath)
    exit 3
  }
  $authoritativeInventory = Join-Path (Get-ManifestAuthoritativeRoot) 'installer/integrity/dependencies.json'
  $invFull = Get-ManifestFullPath -Path $DependencyInventoryPath
  $authFull = Get-ManifestFullPath -Path $authoritativeInventory
  if (-not $invFull.Equals($authFull, [System.StringComparison]::OrdinalIgnoreCase)) {
    Write-Host 'ERROR: release mode requires the authoritative production dependency inventory; substitution rejected'
    exit 3
  }
  $DependencyInventoryPath = $authoritativeInventory
  foreach ($p in $Paths) {
    if ([string]::IsNullOrWhiteSpace($p)) { continue }
    if (-not (Test-ManifestPathUnderRoot -Path $p -RootPath (Get-ManifestAuthoritativeRoot))) {
      Write-Host ("ERROR: release mode path is outside the authoritative repository: {0}" -f $p)
      exit 3
    }
  }
}

if ([string]::IsNullOrWhiteSpace($DependencyInventoryPath)) {
  $DependencyInventoryPath = Join-Path $RootPath 'installer/integrity/dependencies.json'
}
if ([string]::IsNullOrWhiteSpace($ReleaseIdentityPath)) {
  $ReleaseIdentityPath = Join-Path $RootPath 'installer/UniWamp.Version.issinc'
}

$result = New-ManifestResult

# ============================================================================
# VerifyChain: re-verify an existing distribution record against current bytes
# ============================================================================
if ($commandName -eq 'VerifyChain') {
  if ([string]::IsNullOrWhiteSpace($ManifestPath)) {
    Write-Host 'ERROR: VerifyChain requires -ManifestPath'
    exit 3
  }
  if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
    Write-Host ("ERROR: distribution manifest not found: {0}" -f $ManifestPath)
    exit 2
  }
  $loaded = Read-ManifestJsonDocument -Path $ManifestPath
  if ($null -eq $loaded.Document) {
    Write-Host ("ERROR: distribution manifest is not valid JSON: {0}" -f $loaded.ParseError)
    exit 1
  }
  $classification = Test-ManifestDocumentBasics -Document $loaded.Document -ExpectedKind 'distribution' `
    -AllowedSchemaVersions @('1.0') -Label 'distribution:verify'
  if ($classification -eq 'unsupported-schema') {
    Write-Host ("ERROR: unsupported distribution manifest schemaVersion '{0}'" -f [string](Get-ManifestProperty $loaded.Document 'schemaVersion'))
    exit 3
  }
  if ($classification -ne 'ok') {
    Write-Host 'ERROR: distribution manifest structure is invalid'
    exit 1
  }
  $record = $loaded.Document
  $recordProfile = [string](Get-ManifestProperty $record 'installerProfile')
  $recordMode = [string](Get-ManifestProperty $record 'generationMode')

  # Release records are production evidence: re-verification must run against
  # the authoritative repository and an authoritative-resident record.
  if ($recordMode -eq 'Release') {
    Assert-ManifestReleaseAnchoring -Paths @($ManifestPath)
  }

  # 0) structural conformance of the record itself (repository-owned schema
  #    validation against the authoritative schema documents)
  $validatorPath = Join-Path $script:ToolDir 'Test-UniWampManifestSchema.ps1'
  $schemaGap = $false
  $authoritativeIntegrityDir = Join-Path (Get-ManifestAuthoritativeRoot) 'installer/integrity'
  $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $validatorPath `
    -SchemaPath (Join-Path $authoritativeIntegrityDir 'distribution-manifest.schema.json') `
    -DocumentPath $ManifestPath 2>&1
  $recordValidation = $LASTEXITCODE
  if ($recordValidation -eq 1) {
    Add-ManifestError -Result $result -Message 'distribution record fails structural schema validation'
  }
  elseif ($recordValidation -eq 3) {
    $schemaGap = $true
  }

  # 0b) mandatory binding presence and shape: an empty, partial or null-ridden
  #     binding collection must never produce a successful integrity result
  $bindings = Get-ManifestProperty $record 'upstreamBindings'
  if ($null -eq $bindings -or @($bindings).Count -eq 0) {
    Add-ManifestError -Result $result -Message 'distribution record has no upstream bindings (mandatory chain evidence missing)'
  }
  else {
    $roles = @{}
    $bindingIndex = 0
    foreach ($binding in @($bindings)) {
      if ($null -eq $binding) {
        Add-ManifestError -Result $result -Message ("null binding entry at index {0}" -f $bindingIndex)
      }
      else {
        $role = [string](Get-ManifestProperty $binding 'role')
        if (-not [string]::IsNullOrWhiteSpace($role)) { $roles[$role] = $true }
      }
      $bindingIndex++
    }
    foreach ($requiredRole in @('dependency-inventory', 'build-artifact-inventory', 'payload-manifest')) {
      if (-not $roles.ContainsKey($requiredRole)) {
        Add-ManifestError -Result $result -Message ("missing required upstream binding: {0}" -f $requiredRole)
      }
    }
  }

  # 1) upstream binding drift (dependency inventory, build inventory, payload manifest)
  Test-ManifestUpstreamBindings -Document $record -RootPath $RootPath -Result $result -Label 'distribution-verify'

  # 2) payload entry digest re-verification (detects altered dependency content)
  $payloadBinding = $null
  foreach ($binding in @(Get-ManifestProperty $record 'upstreamBindings')) {
    if ([string](Get-ManifestProperty $binding 'role') -eq 'payload-manifest') { $payloadBinding = $binding; break }
  }
  if ($null -ne $payloadBinding) {
    $payloadRelative = [string](Get-ManifestProperty $payloadBinding 'relativePath')
    $payloadFull = Join-Path $RootPath ($payloadRelative.Replace('/', $ds))
    if (Test-Path -LiteralPath $payloadFull -PathType Leaf) {
      $payloadLoaded = Read-ManifestJsonDocument -Path $payloadFull
      if ($null -eq $payloadLoaded.Document) {
        Add-ManifestError -Result $result -Message ("payload manifest unreadable: {0}" -f $payloadLoaded.ParseError)
      }
      else {
        # 2a) structural conformance of the bound payload document
        $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $validatorPath `
          -SchemaPath (Join-Path $authoritativeIntegrityDir 'payload-manifest.schema.json') `
          -DocumentPath $payloadFull 2>&1
        $payloadValidation = $LASTEXITCODE
        if ($payloadValidation -eq 1) {
          Add-ManifestError -Result $result -Message 'bound payload manifest fails structural schema validation'
        }
        elseif ($payloadValidation -eq 3) {
          $schemaGap = $true
        }

        # 2b) record <-> payload identity cross-checks (profile, version,
        #     source revision, architecture must agree across the chain)
        $payloadProfile = [string](Get-ManifestProperty $payloadLoaded.Document 'installerProfile')
        if ($payloadProfile -ne $recordProfile) {
          Add-ManifestError -Result $result -Message ("bound payload manifest is for profile '{0}' but the distribution record claims '{1}'" -f $payloadProfile, $recordProfile)
        }
        $recordProduct = Get-ManifestProperty $record 'product'
        $payloadProduct = Get-ManifestProperty $payloadLoaded.Document 'product'
        $recordSemantic = [string](Get-ManifestProperty $recordProduct 'semanticVersion')
        $payloadSemantic = [string](Get-ManifestProperty $payloadProduct 'semanticVersion')
        if ($payloadSemantic -ne $recordSemantic) {
          Add-ManifestError -Result $result -Message ("product version mismatch across the chain: payload '{0}' vs distribution '{1}'" -f $payloadSemantic, $recordSemantic)
        }
        $recordRevision = [string](Get-ManifestProperty $recordProduct 'sourceRevision')
        $payloadRevision = [string](Get-ManifestProperty $payloadProduct 'sourceRevision')
        if ($payloadRevision -ne $recordRevision) {
          Add-ManifestError -Result $result -Message ("source revision mismatch across the chain: payload '{0}' vs distribution '{1}'" -f $payloadRevision, $recordRevision)
        }
        $recordArchitecture = [string](Get-ManifestProperty $record 'architecture')
        $payloadArchitecture = [string](Get-ManifestProperty $payloadLoaded.Document 'architecture')
        if ($payloadArchitecture -ne $recordArchitecture) {
          Add-ManifestError -Result $result -Message ("architecture mismatch across the chain: payload '{0}' vs distribution '{1}'" -f $payloadArchitecture, $recordArchitecture)
        }

        # build-inventory artifact source paths (entries without a recorded
        # repository source resolve through the bound build artifact inventory)
        $buildBindingPath = $null
        $buildInventoryDoc = $null
        foreach ($binding in @(Get-ManifestProperty $record 'upstreamBindings')) {
          if ([string](Get-ManifestProperty $binding 'role') -eq 'build-artifact-inventory') {
            $buildBindingPath = [string](Get-ManifestProperty $binding 'relativePath')
            break
          }
        }
        if (-not [string]::IsNullOrWhiteSpace($buildBindingPath)) {
          $buildFull = Join-Path $RootPath ($buildBindingPath.Replace('/', $ds))
          if (Test-Path -LiteralPath $buildFull -PathType Leaf) {
            $buildLoaded = Read-ManifestJsonDocument -Path $buildFull
            if ($null -ne $buildLoaded.Document) { $buildInventoryDoc = $buildLoaded.Document }
          }
        }
        foreach ($entry in @(Get-ManifestProperty $payloadLoaded.Document 'entries')) {
          $relative = [string](Get-ManifestProperty $entry 'relativePath')
          $recorded = [string](Get-ManifestProperty $entry 'sha256')
          # digests are verified against the recorded repository source when
          # present; build-inventory entries resolve through the bound build
          # inventory; '{tmp}'-stage entries have no staged install path
          $sourceRelative = [string](Get-ManifestProperty $entry 'sourceRelativePath')
          $verifyRelative = $relative
          if (-not [string]::IsNullOrWhiteSpace($sourceRelative)) {
            $verifyRelative = $sourceRelative
          }
          elseif ($null -ne $buildInventoryDoc) {
            $componentId = [string](Get-ManifestProperty $entry 'componentId')
            foreach ($artifact in @(Get-ManifestProperty $buildInventoryDoc 'artifacts')) {
              if ([string](Get-ManifestProperty $artifact 'dependencyComponentId') -eq $componentId) {
                $verifyRelative = [string](Get-ManifestProperty $artifact 'relativePath')
                break
              }
            }
          }
          $safe = Test-ManifestSafeRelativePath -Path $verifyRelative
          if ($null -eq $safe) {
            Add-ManifestError -Result $result -Message ("payload entry has unsafe verification path: {0}" -f $verifyRelative)
            continue
          }
          $full = Join-Path $RootPath ($safe.Replace('/', $ds))
          if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
            Add-ManifestError -Result $result -Message ("payload entry file missing at verification time: {0}" -f $safe)
            continue
          }
          $actual = Get-ManifestSha256File -Path $full
          if ($actual -ne $recorded) {
            Add-ManifestError -Result $result -Message ("payload entry content drift: {0} (recorded {1}, actual {2})" -f $safe, $recorded, $actual)
          }
        }
      }
    }
  }

  # 3) final artifact digest (post-signing modification invalidates the record)
  $final = Get-ManifestProperty $record 'finalArtifact'
  $recordSha = Get-ManifestProperty $final 'sha256'
  $recordPresent = [bool](Get-ManifestProperty $final 'present')
  $recordRelative = Get-ManifestProperty $final 'relativePath'
  if ($recordPresent -and $null -ne $recordSha -and $null -ne $recordRelative -and [string]::IsNullOrWhiteSpace([string]$recordRelative) -eq $false) {
    $safeFinal = Test-ManifestSafeRelativePath -Path ([string]$recordRelative)
    if ($null -eq $safeFinal) {
      Add-ManifestError -Result $result -Message ("final artifact recorded path is unsafe: {0}" -f $recordRelative)
    }
    else {
      $full = Join-Path $RootPath ($safeFinal.Replace('/', $ds))
      if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
        Add-ManifestError -Result $result -Message ("final artifact recorded as present but not found: {0}" -f $safeFinal)
      }
      else {
        $actual = Get-ManifestSha256File -Path $full
        if ($actual -ne [string]$recordSha) {
          Add-ManifestError -Result $result -Message ("final artifact digest drift (any post-record modification, including signing, invalidates the record): {0} (recorded {1}, actual {2})" -f $safeFinal, $recordSha, $actual)
        }
      }
    }
  }

  # 4) Release records re-verify approval state against the bound inventory
  if ($recordMode -eq 'Release') {
    $invBinding = $null
    foreach ($binding in @(Get-ManifestProperty $record 'upstreamBindings')) {
      if ([string](Get-ManifestProperty $binding 'role') -eq 'dependency-inventory') { $invBinding = $binding; break }
    }
    if ($null -ne $invBinding) {
      $invFull = Join-Path $RootPath (([string](Get-ManifestProperty $invBinding 'relativePath')).Replace('/', $ds))
      if (Test-Path -LiteralPath $invFull -PathType Leaf) {
        $invLoaded = Read-ManifestJsonDocument -Path $invFull
        if ($null -ne $invLoaded.Document) {
          Test-ManifestApprovalState -Inventory $invLoaded.Document -ProfileName $recordProfile -Result $result -RequireApprovals $true
        }
      }
    }
  }

  Write-ManifestResult -Result $result -Label ("distribution VerifyChain (profile {0})" -f $recordProfile)
  if ($schemaGap) { exit 3 }
  exit (Get-ManifestExitCode -Result $result)
}

# ============================================================================
# Generate: produce a staged distribution record
# ============================================================================
$profileName = Resolve-ManifestProfileName -ProfileName $Profile
if ($null -eq $profileName) {
  Write-Usage
  Write-Host ("ERROR: unsupported installer profile '{0}'" -f $Profile)
  exit 3
}
if ([string]::IsNullOrWhiteSpace($BuildInventoryPath)) {
  $BuildInventoryPath = Join-Path $RootPath ("installer/integrity/staging/build-artifacts.{0}.json" -f $modeName)
}
if ([string]::IsNullOrWhiteSpace($PayloadManifestPath)) {
  $PayloadManifestPath = Join-Path $RootPath ("installer/integrity/staging/payload-manifest.{0}.{1}.json" -f $modeName, $profileName)
}
if ([string]::IsNullOrWhiteSpace($OutputPath)) {
  $OutputPath = Join-Path $RootPath ("installer/integrity/staging/distribution-manifest.{0}.{1}.json" -f $modeName, $profileName)
}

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
  $inventory = $loaded.Document
}

try {
  $releaseIdentity = Get-ManifestReleaseIdentity -IdentityPath $ReleaseIdentityPath
}
catch {
  Write-Host ("ERROR: {0}" -f $_.Exception.Message)
  exit 1
}
$expectedArtifactName = Get-ManifestExpectedArtifactFileName -SemanticVersion $releaseIdentity.SemanticVersion `
  -ProfileName $profileName -Architecture $Architecture

# --- build artifact inventory -----------------------------------------------------
$buildRelativeForBinding = $null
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
    -AllowedSchemaVersions @('1.0') -Label 'distribution:build-inventory'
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
  }
}

# --- payload manifest ---------------------------------------------------------------
$payloadRelativeForBinding = $null
$payloadStats = @{ fileCount = 0; totalBytes = 0 }
$payloadProfile = $null
if (-not (Test-Path -LiteralPath $PayloadManifestPath -PathType Leaf)) {
  Add-ManifestPending -Result $result -Message ("payload manifest not found: {0}" -f $PayloadManifestPath)
}
else {
  $safeBinding = Get-ManifestRelativeUnderRoot -FullPath $PayloadManifestPath -RootPath $RootPath
  if ($null -ne $safeBinding) { $payloadRelativeForBinding = $safeBinding }
  $loaded = Read-ManifestJsonDocument -Path $PayloadManifestPath
  if ($null -eq $loaded.Document) {
    Write-Host ("ERROR: payload manifest is not valid JSON: {0}" -f $loaded.ParseError)
    exit 1
  }
  $classification = Test-ManifestDocumentBasics -Document $loaded.Document -ExpectedKind 'payload' `
    -AllowedSchemaVersions @('1.0') -Label 'distribution:payload-manifest'
  if ($classification -eq 'unsupported-schema') {
    Write-Host ("ERROR: unsupported payload manifest schemaVersion '{0}'" -f [string](Get-ManifestProperty $loaded.Document 'schemaVersion'))
    exit 3
  }
  if ($classification -ne 'ok') {
    Add-ManifestError -Result $result -Message 'payload manifest structure is invalid'
  }
  else {
    $null = Test-ManifestModeCompatibility -RequiredMode $modeName `
      -ObservedMode ([string](Get-ManifestProperty $loaded.Document 'generationMode')) `
      -Result $result -RoleLabel 'payload manifest'
    $payloadProfile = [string](Get-ManifestProperty $loaded.Document 'installerProfile')
    if ($payloadProfile -ne $profileName) {
      Add-ManifestError -Result $result -Message ("payload manifest is for profile '{0}', requested profile is '{1}'" -f $payloadProfile, $profileName)
    }
    $payloadProduct = Get-ManifestProperty $loaded.Document 'product'
    $payloadSemantic = [string](Get-ManifestProperty $payloadProduct 'semanticVersion')
    if ($payloadSemantic -ne $releaseIdentity.SemanticVersion) {
      Add-ManifestError -Result $result -Message ("payload manifest product version '{0}' does not match release identity '{1}'" -f $payloadSemantic, $releaseIdentity.SemanticVersion)
    }
    $stats = Get-ManifestProperty $loaded.Document 'statistics'
    $payloadStats.fileCount = [int](Get-ManifestProperty $stats 'fileCount')
    $payloadStats.totalBytes = [long](Get-ManifestProperty $stats 'totalBytes')
  }
}

# --- final artifact ------------------------------------------------------------------
$finalArtifactRelative = $null
$finalArtifact = $null
if ([string]::IsNullOrWhiteSpace($FinalArtifactPath)) {
  $FinalArtifactPath = Join-Path $RootPath ('installer/Output/' + $expectedArtifactName)
}
if ($modeName -eq 'Release') {
  Assert-ManifestReleaseAnchoring -Paths @($BuildInventoryPath, $PayloadManifestPath, $FinalArtifactPath, $OutputPath)
}
$artifactPresent = Test-Path -LiteralPath $FinalArtifactPath -PathType Leaf
if (-not $artifactPresent) {
  if ($modeName -eq 'Release') {
    Add-ManifestPending -Result $result -Message ("final installer artifact missing for release generation: {0}" -f $expectedArtifactName)
  }
  else {
    Add-ManifestWarning -Result $result -Message ("final installer artifact not present (staged diagnostic record without artifact bytes): {0}" -f $expectedArtifactName)
  }
  $finalArtifact = [ordered]@{
    expectedFileName = $expectedArtifactName
    fileName         = $null
    relativePath     = $null
    present          = $false
    sizeBytes        = $null
    sha256           = $null
    signingStatus    = 'unsigned'
  }
}
else {
  $safeFinal = Get-ManifestRelativeUnderRoot -FullPath $FinalArtifactPath -RootPath $RootPath
  if ($null -ne $safeFinal) { $finalArtifactRelative = $safeFinal }
  $actualFileName = [System.IO.Path]::GetFileName($FinalArtifactPath)
  if ($actualFileName -ine $expectedArtifactName) {
    Add-ManifestError -Result $result -Message ("final artifact file name '{0}' does not match the established release name '{1}'" -f $actualFileName, $expectedArtifactName)
  }
  $finalArtifact = [ordered]@{
    expectedFileName = $expectedArtifactName
    fileName         = $actualFileName
    relativePath     = $finalArtifactRelative
    present          = $true
    sizeBytes        = [long](Get-Item -LiteralPath $FinalArtifactPath).Length
    sha256           = (Get-ManifestSha256File -Path $FinalArtifactPath)
    signingStatus    = 'unsigned'
  }
}

# --- release-mode gates ---------------------------------------------------------------
# Development/SyntheticTest upstream evidence is rejected via
# Test-ManifestModeCompatibility (recorded as pending prerequisites, exit 2).
# Synthetic records can never become release-eligible because mode-consistent
# Release evidence is mandatory and SyntheticTest outputs carry testOnly=true.
if ($modeName -eq 'Release') {
  if ($null -ne $inventory) {
    Test-ManifestApprovalState -Inventory $inventory -ProfileName $profileName -Result $result -RequireApprovals $true
  }
}

# --- deterministic document -------------------------------------------------------------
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
if ($null -ne $payloadRelativeForBinding) {
  $upstreamBindings += (New-ManifestUpstreamBinding -Role 'payload-manifest' `
    -RelativePath $payloadRelativeForBinding `
    -Sha256 (Get-ManifestSha256File -Path $PayloadManifestPath))
}

$workspaceViolations = Get-ManifestWorkspaceViolations -RootPath $RootPath -Components $(if ($null -ne $inventory) { Get-ManifestProperty $inventory 'components' } else { $null })
$releaseEligible = ($modeName -eq 'Release' -and $result.Errors.Count -eq 0 -and $result.Pendings.Count -eq 0)
$document = [ordered]@{
  schemaVersion    = '1.0'
  manifestKind     = 'distribution'
  product          = (New-ManifestProductIdentity -ReleaseIdentity $releaseIdentity -SourceRevision (Get-ManifestSourceRevision -RootPath $RootPath))
  installerProfile = $profileName
  architecture     = 'x64'
  generationMode   = $modeName
  releaseEligible  = $releaseEligible
  testOnly         = ($modeName -eq 'SyntheticTest')
  workspaceState   = $workspaceViolations.State
  upstreamBindings = $upstreamBindings
  finalArtifact    = $finalArtifact
  statistics       = [ordered]@{
    payloadFileCount  = $payloadStats.fileCount
    payloadTotalBytes = $payloadStats.totalBytes
  }
}

# --- emit ---------------------------------------------------------------------------------
# T38 contract: a failed or approval-pending run never overwrites a prior
# valid record. Errors never write. Pendings: Development mode writes staged
# diagnostic records (marked non-release); SyntheticTest and Release never
# write when prerequisites or approvals are missing.
Write-ManifestResult -Result $result -Label ("distribution manifest (profile {0}, command {1})" -f $profileName, $commandName)
if ($result.Errors.Count -gt 0) { exit 1 }
if ($result.Pendings.Count -gt 0 -and $modeName -ne 'Development') {
  if (Test-Path -LiteralPath $OutputPath -PathType Leaf) {
    Write-Host ("prior distribution manifest output preserved at {0}; approval-pending record not written" -f $OutputPath)
  }
  exit 2
}
if ($result.Pendings.Count -gt 0 -and (Test-Path -LiteralPath $OutputPath -PathType Leaf)) {
  Write-Host ("prior distribution manifest output preserved at {0}; degraded diagnostic not written" -f $OutputPath)
  exit 2
}

try {
  Write-ManifestJsonFile -Object $document -Path $OutputPath -RepoRoot $RootPath
}
catch {
  Write-Host ("ERROR: {0}" -f $_.Exception.Message)
  exit 3
}
Write-Host ("distribution manifest written: {0}" -f $OutputPath)
if ($result.Pendings.Count -gt 0) { exit 2 }
exit 0
