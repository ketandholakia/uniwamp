[CmdletBinding()]
param(
  [string]$RepoRoot = ''
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
  $RepoRoot = Split-Path -Parent $PSScriptRoot
}
$RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).Path

$script:ToolTestPath = Join-Path $RepoRoot 'scripts/Test-UniWampDependencies.ps1'
$script:ToolGetPath = Join-Path $RepoRoot 'scripts/Get-UniWampDependencyInventory.ps1'
$script:ProductionInventory = Join-Path $RepoRoot 'installer/integrity/dependencies.json'
$script:ProductionSchema = Join-Path $RepoRoot 'installer/integrity/dependencies.schema.json'
$script:ManifestPath = Join-Path $RepoRoot 'installer/distribution-manifest.json'

. $script:ToolGetPath
. $script:ToolTestPath

$script:Found = 0
$script:Passed = 0
$script:Failed = 0

function Add-VerifierResult {
  param([string]$Id, [bool]$Condition, [string]$Detail)
  $script:Found++
  if ($Condition) {
    $script:Passed++
    Write-Host ("BR08C1-{0} PASS {1}" -f $Id, $Detail)
  }
  else {
    $script:Failed++
    Write-Host ("BR08C1-{0} FAIL {1}" -f $Id, $Detail)
  }
}

function Test-Case {
  param([string]$Id, [string]$Detail, [scriptblock]$Body)
  try {
    $outcome = & $Body
    $ok = $false
    $extra = ''
    if ($null -ne $outcome) {
      $ok = [bool]$outcome.Ok
      $extra = [string]$outcome.Detail
    }
    Add-VerifierResult -Id $Id -Condition $ok -Detail ("{0} ({1})" -f $Detail, $extra)
  }
  catch {
    Add-VerifierResult -Id $Id -Condition $false -Detail ("{0} (exception: {1})" -f $Detail, $_.Exception.Message)
  }
}

function Invoke-ChildTool {
  param([string]$ToolPath, [string[]]$Arguments = @())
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
  return [pscustomobject]@{ Code = [int]$code; Output = $text }
}

function Write-TestJson {
  param($Object, [string]$Path)
  $json = ConvertTo-Json -InputObject $Object -Depth 15
  [System.IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Read-TestJson {
  param([string]$Path)
  return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function New-FixtureFile {
  param([string]$Root, [string]$Relative, [string]$Content)
  $full = Join-Path $Root ($Relative.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
  $dir = Split-Path -Parent $full
  if (-not (Test-Path -LiteralPath $dir -PathType Container)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
  }
  [System.IO.File]::WriteAllBytes($full, [System.Text.Encoding]::ASCII.GetBytes($Content))
  return [pscustomobject]@{
    Sha  = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
    Size = [long](Get-Item -LiteralPath $full).Length
  }
}

function New-TestComponent {
  param(
    [string]$Id = 'component',
    [string]$Version = '1.0.0',
    [string]$Architecture = 'x64',
    [string]$Category = 'tool',
    [string[]]$ApplicableProfiles = @('PHP82'),
    [bool]$Required = $true,
    [string]$ArtifactType = 'file',
    [string]$VerificationMethod = 'single-file-sha256',
    [string]$SourceArtifact = '',
    [string]$PrimaryArtifact = '__same__',
    $ExpectedSize = $null,
    $ExpectedSha256 = $null,
    [string]$ApprovalStatus = 'PENDING',
    [string]$RedistributionStatus = 'PENDING',
    [string]$LicenseIdentifier = '',
    [string]$LicenseEvidence = '',
    [string[]]$ProvenanceEvidence = @(),
    [string]$TargetPath = '',
    [string[]]$ExcludePatterns = @(),
    [string]$SourcePublisher = '',
    [string]$SourceUrl = '',
    [string]$LifecycleStatus = 'ACTIVE',
    $RetirementReason = $null
  )
  $source = if ([string]::IsNullOrWhiteSpace($SourceArtifact)) { "dep/$Id/$Id.exe" } else { $SourceArtifact }
  $primary = if ($PrimaryArtifact -eq '__same__') { $source } elseif ($PrimaryArtifact -eq '__null__') { $null } else { $PrimaryArtifact }
  $target = if ([string]::IsNullOrWhiteSpace($TargetPath)) { "{app}/runtime/tools/$Id" } else { $TargetPath }
  return [ordered]@{
    componentId = $Id
    displayName = $Id
    componentVersion = $Version
    architecture = $Architecture
    category = $Category
    lifecycleStatus = $LifecycleStatus
    retirementReason = $RetirementReason
    applicableProfiles = @($ApplicableProfiles)
    required = $Required
    sourcePublisher = $SourcePublisher
    sourceUrl = $SourceUrl
    sourceArtifact = $source
    artifactType = $ArtifactType
    primaryArtifact = $primary
    expectedSize = $ExpectedSize
    expectedSha256 = $ExpectedSha256
    verificationMethod = $VerificationMethod
    provenanceEvidence = @($ProvenanceEvidence)
    approvalStatus = $ApprovalStatus
    redistributionStatus = $RedistributionStatus
    licenseIdentifier = $LicenseIdentifier
    licenseEvidence = $LicenseEvidence
    payloadMapping = [ordered]@{
      profiles = @($ApplicableProfiles)
      sourcePath = $source
      targetPath = $target
      excludePatterns = @($ExcludePatterns)
    }
  }
}

function New-ApprovedComponent {
  param(
    [string]$Id,
    [string[]]$ApplicableProfiles = @('PHP82'),
    [bool]$Required = $true,
    [string]$Version = '1.0.0',
    [string]$Architecture = 'x64',
    $ExpectedSha256 = $null,
    $ExpectedSize = $null,
    [string]$VerificationMethod = 'single-file-sha256'
  )
  return New-TestComponent -Id $Id -Version $Version -Architecture $Architecture -ApplicableProfiles $ApplicableProfiles -Required $Required `
    -ExpectedSize $ExpectedSize -ExpectedSha256 $ExpectedSha256 -VerificationMethod $VerificationMethod `
    -ApprovalStatus 'APPROVED' -RedistributionStatus 'APPROVED' -LicenseIdentifier 'MIT' -LicenseEvidence 'LICENSE' `
    -ProvenanceEvidence @('independent:verifier-fixture')
}

function New-TestInventory {
  param(
    $Components,
    [string]$SchemaVersion = '1.1',
    [string[]]$SupportedProfiles = @('PHP82', 'PHP83', 'PHP84', 'PHP85', 'Full')
  )
  return [ordered]@{
    schemaVersion = $SchemaVersion
    inventoryVersion = '1.1'
    releaseCandidate = 'br08c1-verifier'
    supportedProfiles = @($SupportedProfiles)
    components = @($Components)
  }
}

function New-TestObservationEntry {
  param(
    [string]$Id,
    [bool]$Present = $true,
    $Sha = $null,
    $Size = $null,
    [string]$Method = 'single-file-sha256',
    $Version = $null,
    [string]$Architecture = 'x64',
    [bool]$MissingPrimaryArtifact = $false
  )
  return [ordered]@{
    componentId = $Id
    present = $Present
    sourceArtifact = "dep/$Id/$Id.exe"
    observedSize = $Size
    observedSha256 = $Sha
    verificationMethod = $Method
    observedVersion = $Version
    observedArchitecture = $Architecture
    signatureStatus = $null
    signerSubject = $null
    missingPrimaryArtifact = $MissingPrimaryArtifact
  }
}

function New-TestObservation {
  param($Components, [string]$SchemaVersion = '1.0')
  $list = @($Components)
  return [ordered]@{
    schemaVersion = $SchemaVersion
    kind = 'uniwamp-dependency-observation'
    inventorySchemaVersion = '1.0'
    releaseCandidate = 'br08c1-verifier'
    componentCount = $list.Count
    components = $list
  }
}

function New-ModifiedObservationFile {
  param([string]$SourcePath, [string]$TargetPath, [string]$ComponentId, [string]$PropertyName, $Value)
  $doc = Read-TestJson -Path $SourcePath
  $entry = $null
  foreach ($c in @($doc.components)) {
    if ([string]$c.componentId -eq $ComponentId) { $entry = $c; break }
  }
  if ($null -eq $entry) { throw "component $ComponentId not found in observation" }
  $entry.$PropertyName = $Value
  Write-TestJson -Object $doc -Path $TargetPath
}

$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("uniwamp-br08c1-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null

$manifestHashBefore = (Get-FileHash -LiteralPath $script:ManifestPath -Algorithm SHA256).Hash

try {
  $fixtureRoot = Join-Path $tempRoot 'fixture-root'
  $alphaFile = New-FixtureFile -Root $fixtureRoot -Relative 'dep/alpha/alpha.exe' -Content 'uniwamp-br08c1-alpha-fixture'
  $betaFile = New-FixtureFile -Root $fixtureRoot -Relative 'dep/beta/beta.exe' -Content 'uniwamp-br08c1-beta-fixture'
  $gammaFile = New-FixtureFile -Root $fixtureRoot -Relative 'dep/gamma/gamma.exe' -Content 'uniwamp-br08c1-gamma-fixture'

  $compAlpha = New-ApprovedComponent -Id 'alpha' -ApplicableProfiles @('PHP82', 'PHP83', 'Full') -Required $true -Version '1.2.3' `
    -ExpectedSha256 $alphaFile.Sha -ExpectedSize $alphaFile.Size
  $compBeta = New-ApprovedComponent -Id 'beta' -ApplicableProfiles @('PHP82') -Required $true -Version '2.0.0' `
    -ExpectedSha256 $betaFile.Sha -ExpectedSize $betaFile.Size
  $compGamma = New-ApprovedComponent -Id 'gamma' -ApplicableProfiles @('Full') -Required $false -Version '3.0.0' `
    -ExpectedSha256 $gammaFile.Sha -ExpectedSize $gammaFile.Size

  $fixtureA = Join-Path $tempRoot 'fixture-a-approved.json'
  Write-TestJson -Object (New-TestInventory -Components @($compAlpha, $compBeta, $compGamma)) -Path $fixtureA

  $obsA = Join-Path $tempRoot 'obs-a.json'
  $getA = Invoke-ChildTool -ToolPath $script:ToolGetPath -Arguments @('-InputRoot', $fixtureRoot, '-InventoryPath', $fixtureA, '-OutputPath', $obsA)

  $fixtureB = Join-Path $tempRoot 'fixture-b-pending-required.json'
  $compPendingAlpha = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82') -Required $true -Version '1.2.3'
  $compPendingDelta = New-TestComponent -Id 'delta' -ApplicableProfiles @('Full') -Required $false -Version '4.0.0'
  Write-TestJson -Object (New-TestInventory -Components @($compPendingAlpha, $compPendingDelta)) -Path $fixtureB

  $fixtureC = Join-Path $tempRoot 'fixture-c-pending-optional.json'
  Write-TestJson -Object (New-TestInventory -Components @($compBeta, $compPendingDelta)) -Path $fixtureC

  $fixtureD = Join-Path $tempRoot 'fixture-d-redistribution-pending.json'
  $compRedistPending = New-ApprovedComponent -Id 'alpha' -ApplicableProfiles @('PHP82') -Required $true -Version '1.2.3' `
    -ExpectedSha256 $alphaFile.Sha -ExpectedSize $alphaFile.Size
  $compRedistPending.redistributionStatus = 'PENDING'
  Write-TestJson -Object (New-TestInventory -Components @($compRedistPending)) -Path $fixtureD

  Test-Case -Id 'T01' -Detail 'valid production and synthetic inventories accepted' -Body {
    $prod = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory')
    $syn = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $fixtureA)
    return @{ Ok = (($prod.Code -eq 0) -and ($syn.Code -eq 0)); Detail = "production=$($prod.Code), synthetic=$($syn.Code)" }
  }

  Test-Case -Id 'T02' -Detail 'malformed JSON inventory rejected' -Body {
    $path = Join-Path $tempRoot 'malformed.json'
    [System.IO.File]::WriteAllText($path, '{ "schemaVersion": "1.0", "components": [')
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $path)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T03' -Detail 'unsupported schema version rejected with exit 3' -Body {
    $path = Join-Path $tempRoot 'schema-unsupported.json'
    Write-TestJson -Object (New-TestInventory -Components @($compPendingAlpha) -SchemaVersion '9.9') -Path $path
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $path)
    return @{ Ok = ($res.Code -eq 3); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T04' -Detail 'duplicate componentId rejected' -Body {
    $path = Join-Path $tempRoot 'duplicate-id.json'
    $dup = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82') -TargetPath '{app}/runtime/tools/alpha2'
    Write-TestJson -Object (New-TestInventory -Components @($compPendingAlpha, $dup)) -Path $path
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $path)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T05' -Detail 'missing required property rejected' -Body {
    $path = Join-Path $tempRoot 'missing-property.json'
    $broken = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82')
    $broken.Remove('licenseIdentifier')
    Write-TestJson -Object (New-TestInventory -Components @($broken)) -Path $path
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $path)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T06' -Detail 'invalid SHA-256 format rejected' -Body {
    $path = Join-Path $tempRoot 'invalid-sha.json'
    $bad = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82') -ExpectedSha256 'abc123'
    Write-TestJson -Object (New-TestInventory -Components @($bad)) -Path $path
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $path)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T07' -Detail 'placeholder checksum rejected even while pending' -Body {
    $path = Join-Path $tempRoot 'placeholder-sha.json'
    $zeros = '0' * 64
    $bad = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82') -ExpectedSha256 $zeros
    Write-TestJson -Object (New-TestInventory -Components @($bad)) -Path $path
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $path)
    $direct = Test-DependencyPlaceholderChecksum -Value $zeros
    return @{ Ok = (($res.Code -eq 1) -and ($direct -eq $true)); Detail = "exit=$($res.Code), placeholder-detected=$direct" }
  }

  Test-Case -Id 'T08' -Detail 'matching checksum compares and is eligible' -Body {
    $cmp = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'All', '-InventoryPath', $fixtureA, '-ObservationPath', $obsA)
    $elig = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Eligibility', '-Profile', 'All', '-InventoryPath', $fixtureA, '-ObservationPath', $obsA)
    return @{ Ok = (($getA.Code -eq 0) -and ($cmp.Code -eq 0) -and ($elig.Code -eq 0)); Detail = "get=$($getA.Code), compare=$($cmp.Code), eligibility=$($elig.Code)" }
  }

  Test-Case -Id 'T09' -Detail 'modified dependency hash mismatch rejected' -Body {
    $obs = Join-Path $tempRoot 'obs-t09.json'
    New-ModifiedObservationFile -SourcePath $obsA -TargetPath $obs -ComponentId 'alpha' -PropertyName 'observedSha256' `
      -Value ('0123456789abcdef' * 4)
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'All', '-InventoryPath', $fixtureA, '-ObservationPath', $obs)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T10' -Detail 'missing required dependency is pending' -Body {
    $obs = Join-Path $tempRoot 'obs-t10.json'
    $doc = Read-TestJson -Path $obsA
    foreach ($c in @($doc.components)) {
      if ([string]$c.componentId -eq 'beta') {
        $c.present = $false
        $c.observedSha256 = $null
        $c.observedSize = $null
      }
    }
    Write-TestJson -Object $doc -Path $obs
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'All', '-InventoryPath', $fixtureA, '-ObservationPath', $obs)
    return @{ Ok = ($res.Code -eq 2); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T11' -Detail 'missing optional dependency warns without failing' -Body {
    $obs = Join-Path $tempRoot 'obs-t11.json'
    $doc = Read-TestJson -Path $obsA
    foreach ($c in @($doc.components)) {
      if ([string]$c.componentId -eq 'gamma') {
        $c.present = $false
        $c.observedSha256 = $null
        $c.observedSize = $null
      }
    }
    Write-TestJson -Object $doc -Path $obs
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'All', '-InventoryPath', $fixtureA, '-ObservationPath', $obs)
    $hasWarning = ($res.Output -match 'WARNING:')
    return @{ Ok = (($res.Code -eq 0) -and $hasWarning); Detail = "exit=$($res.Code), warning=$hasWarning" }
  }

  Test-Case -Id 'T12' -Detail 'pending required approval blocks eligibility' -Body {
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Eligibility', '-Profile', 'PHP82', '-InventoryPath', $fixtureB)
    return @{ Ok = ($res.Code -eq 2); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T13' -Detail 'pending optional included in Full blocks eligibility' -Body {
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Eligibility', '-Profile', 'Full', '-InventoryPath', $fixtureC)
    return @{ Ok = ($res.Code -eq 2); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T14' -Detail 'pending Full-only optional does not block PHP82' -Body {
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Eligibility', '-Profile', 'PHP82', '-InventoryPath', $fixtureC)
    return @{ Ok = ($res.Code -eq 0); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T15' -Detail 'rejected dependency rejected' -Body {
    $path = Join-Path $tempRoot 'rejected.json'
    $bad = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82') -ApprovalStatus 'REJECTED'
    Write-TestJson -Object (New-TestInventory -Components @($bad)) -Path $path
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Eligibility', '-Profile', 'PHP82', '-InventoryPath', $path)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T16' -Detail 'version mismatch rejected' -Body {
    $obs = Join-Path $tempRoot 'obs-t16.json'
    New-ModifiedObservationFile -SourcePath $obsA -TargetPath $obs -ComponentId 'alpha' -PropertyName 'observedVersion' -Value '1.2.4'
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'All', '-InventoryPath', $fixtureA, '-ObservationPath', $obs)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T17' -Detail 'architecture mismatch rejected' -Body {
    $obs = Join-Path $tempRoot 'obs-t17.json'
    New-ModifiedObservationFile -SourcePath $obsA -TargetPath $obs -ComponentId 'alpha' -PropertyName 'observedArchitecture' -Value 'x86'
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'All', '-InventoryPath', $fixtureA, '-ObservationPath', $obs)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T18' -Detail 'size mismatch rejected' -Body {
    $obs = Join-Path $tempRoot 'obs-t18.json'
    New-ModifiedObservationFile -SourcePath $obsA -TargetPath $obs -ComponentId 'alpha' -PropertyName 'observedSize' -Value ([long]($alphaFile.Size + 1))
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'All', '-InventoryPath', $fixtureA, '-ObservationPath', $obs)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T19' -Detail 'unknown profile and mode rejected with exit 3' -Body {
    $p = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Eligibility', '-Profile', 'PHP99', '-InventoryPath', $fixtureA)
    $m = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Bogus', '-InventoryPath', $fixtureA)
    return @{ Ok = (($p.Code -eq 3) -and ($m.Code -eq 3)); Detail = "profile=$($p.Code), mode=$($m.Code)" }
  }

  Test-Case -Id 'T20' -Detail 'unsupported verification method rejected' -Body {
    $path = Join-Path $tempRoot 'bad-method.json'
    $bad = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82') -VerificationMethod 'md5-checksum'
    Write-TestJson -Object (New-TestInventory -Components @($bad)) -Path $path
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $path)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T21' -Detail 'redistribution approval pending blocks eligibility' -Body {
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Eligibility', '-Profile', 'PHP82', '-InventoryPath', $fixtureD)
    return @{ Ok = ($res.Code -eq 2); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T22' -Detail 'observation cannot grant approval' -Body {
    $obsB = Join-Path $tempRoot 'obs-b.json'
    $before = (Get-FileHash -LiteralPath $fixtureB -Algorithm SHA256).Hash
    $get = Invoke-ChildTool -ToolPath $script:ToolGetPath -Arguments @('-InputRoot', $fixtureRoot, '-InventoryPath', $fixtureB, '-OutputPath', $obsB)
    $after = (Get-FileHash -LiteralPath $fixtureB -Algorithm SHA256).Hash
    $obsDoc = Read-TestJson -Path $obsB
    $hasApprovalField = $false
    $alphaPresent = $false
    $deltaPresent = $true
    foreach ($c in @($obsDoc.components)) {
      if ($null -ne $c.PSObject.Properties['approvalStatus'] -or $null -ne $c.PSObject.Properties['redistributionStatus']) { $hasApprovalField = $true }
      if ([string]$c.componentId -eq 'alpha') { $alphaPresent = [bool]$c.present }
      if ([string]$c.componentId -eq 'delta') { $deltaPresent = [bool]$c.present }
    }
    $elig = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Eligibility', '-Profile', 'PHP82', '-InventoryPath', $fixtureB, '-ObservationPath', $obsB)
    $ok = ($get.Code -eq 0) -and ($before -eq $after) -and (-not $hasApprovalField) -and $alphaPresent -and (-not $deltaPresent) -and ($elig.Code -eq 2)
    return @{ Ok = $ok; Detail = "get=$($get.Code), inventory-unchanged=$($before -eq $after), approval-field=$hasApprovalField, eligibility=$($elig.Code)" }
  }

  Test-Case -Id 'T23' -Detail 'archive hash versus extracted-file hash method mismatch rejected' -Body {
    $path = Join-Path $tempRoot 'archive-fixture.json'
    $sha = 'abcdef0123456789' * 4
    $comp = New-ApprovedComponent -Id 'archive-dep' -ApplicableProfiles @('PHP82') -Required $true -Version '1.0.0' `
      -Architecture 'any' -ExpectedSha256 $sha -ExpectedSize 100 -VerificationMethod 'archive-sha256'
    Write-TestJson -Object (New-TestInventory -Components @($comp)) -Path $path
    $obs = Join-Path $tempRoot 'obs-t23.json'
    $obsEntry = New-TestObservationEntry -Id 'archive-dep' -Present $true -Sha $sha -Size 100 -Method 'directory-tree-sha256' -Version '1.0.0' -Architecture 'unknown'
    Write-TestJson -Object (New-TestObservation -Components @($obsEntry)) -Path $obs
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'PHP82', '-InventoryPath', $path, '-ObservationPath', $obs)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T24' -Detail 'path traversal in targetPath rejected' -Body {
    $path = Join-Path $tempRoot 'traversal.json'
    $bad = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82') -TargetPath '{app}/../evil'
    Write-TestJson -Object (New-TestInventory -Components @($bad)) -Path $path
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $path)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T25' -Detail 'absolute sourceArtifact path rejected' -Body {
    $path = Join-Path $tempRoot 'absolute.json'
    $bad = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82') -SourceArtifact 'C:/Windows/System32/cmd.exe'
    Write-TestJson -Object (New-TestInventory -Components @($bad)) -Path $path
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $path)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T26' -Detail 'duplicate payload mapping rejected' -Body {
    $path = Join-Path $tempRoot 'dup-mapping.json'
    $one = New-TestComponent -Id 'dup-one' -ApplicableProfiles @('PHP82') -TargetPath '{app}/runtime/tools/shared'
    $two = New-TestComponent -Id 'dup-two' -ApplicableProfiles @('PHP82') -TargetPath '{app}/runtime/tools/shared'
    Write-TestJson -Object (New-TestInventory -Components @($one, $two)) -Path $path
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $path)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T27' -Detail 'observation output is deterministic and sorted' -Body {
    $obs2 = Join-Path $tempRoot 'obs-a-2.json'
    $get2 = Invoke-ChildTool -ToolPath $script:ToolGetPath -Arguments @('-InputRoot', $fixtureRoot, '-InventoryPath', $fixtureA, '-OutputPath', $obs2)
    $text1 = [System.IO.File]::ReadAllText($obsA, [System.Text.Encoding]::UTF8)
    $text2 = [System.IO.File]::ReadAllText($obs2, [System.Text.Encoding]::UTF8)
    $doc = Read-TestJson -Path $obsA
    $ids = @($doc.components | ForEach-Object { [string]$_.componentId })
    $sorted = @($ids | Sort-Object)
    $isSorted = (($ids -join ',') -eq ($sorted -join ','))
    return @{ Ok = (($getA.Code -eq 0) -and ($get2.Code -eq 0) -and ($text1 -eq $text2) -and $isSorted); Detail = "identical=$($text1 -eq $text2), sorted=$isSorted" }
  }

  Test-Case -Id 'T28' -Detail 'profile filtering applies to components and CLI comparison' -Body {
    $invA = Read-TestJson -Path $fixtureA
    $p82 = @(Get-DependencyComponentsForProfile -Inventory $invA -ProfileName 'PHP82' | ForEach-Object { [string](Get-DependencyProperty $_ 'componentId') } | Sort-Object)
    $p83 = @(Get-DependencyComponentsForProfile -Inventory $invA -ProfileName 'PHP83' | ForEach-Object { [string](Get-DependencyProperty $_ 'componentId') } | Sort-Object)
    $full = @(Get-DependencyComponentsForProfile -Inventory $invA -ProfileName 'Full' | ForEach-Object { [string](Get-DependencyProperty $_ 'componentId') } | Sort-Object)
    $obs = Join-Path $tempRoot 'obs-t28.json'
    $doc = Read-TestJson -Path $obsA
    foreach ($c in @($doc.components)) {
      if ([string]$c.componentId -eq 'beta') {
        $c.present = $false
        $c.observedSha256 = $null
        $c.observedSize = $null
      }
    }
    Write-TestJson -Object $doc -Path $obs
    $cmp83 = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'PHP83', '-InventoryPath', $fixtureA, '-ObservationPath', $obs)
    $cmp82 = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'PHP82', '-InventoryPath', $fixtureA, '-ObservationPath', $obs)
    $ok = (($p82 -join ',') -eq 'alpha,beta') -and (($p83 -join ',') -eq 'alpha') -and (($full -join ',') -eq 'alpha,gamma') `
      -and ($cmp83.Code -eq 0) -and ($cmp82.Code -eq 2)
    return @{ Ok = $ok; Detail = "PHP82=[$($p82 -join ',')] PHP83=[$($p83 -join ',')] Full=[$($full -join ',')], compare83=$($cmp83.Code), compare82=$($cmp82.Code)" }
  }

  Test-Case -Id 'T29' -Detail 'distribution manifest hash unchanged after tool runs' -Body {
    $manifestHashAfter = (Get-FileHash -LiteralPath $script:ManifestPath -Algorithm SHA256).Hash
    return @{ Ok = ($manifestHashBefore -eq $manifestHashAfter); Detail = "before=$manifestHashBefore after=$manifestHashAfter" }
  }

  Test-Case -Id 'T30' -Detail 'exit codes propagate through wrapper script' -Body {
    $wrapperPath = Join-Path $tempRoot 'br08c1-wrapper.ps1'
    $wrapper = @'
param(
  [string]$Target,
  [string]$CallMode,
  [string]$CallProfile = '',
  [string]$CallInventory,
  [string]$CallObservation = ''
)
$toolArgs = @('-Mode', $CallMode, '-InventoryPath', $CallInventory)
if (-not [string]::IsNullOrEmpty($CallProfile)) { $toolArgs += @('-Profile', $CallProfile) }
if (-not [string]::IsNullOrEmpty($CallObservation)) { $toolArgs += @('-ObservationPath', $CallObservation) }
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Target @toolArgs | Out-Null
exit $LASTEXITCODE
'@
    [System.IO.File]::WriteAllText($wrapperPath, $wrapper, (New-Object System.Text.UTF8Encoding($false)))
    $malformed = Join-Path $tempRoot 'malformed.json'
    $cases = @(
      @{ Expected = 0; CallMode = 'Inventory'; CallProfile = ''; CallInventory = $fixtureA; CallObservation = '' },
      @{ Expected = 1; CallMode = 'Inventory'; CallProfile = ''; CallInventory = $malformed; CallObservation = '' },
      @{ Expected = 2; CallMode = 'Eligibility'; CallProfile = 'PHP82'; CallInventory = $fixtureB; CallObservation = '' },
      @{ Expected = 3; CallMode = 'Eligibility'; CallProfile = 'PHP99'; CallInventory = $fixtureA; CallObservation = '' }
    )
    $details = @()
    $allOk = $true
    foreach ($case in $cases) {
      $wrapperArgs = @('-Target', $script:ToolTestPath, '-CallMode', $case.CallMode, '-CallInventory', $case.CallInventory)
      if (-not [string]::IsNullOrEmpty($case.CallProfile)) { $wrapperArgs += @('-CallProfile', $case.CallProfile) }
      if (-not [string]::IsNullOrEmpty($case.CallObservation)) { $wrapperArgs += @('-CallObservation', $case.CallObservation) }
      $res = Invoke-ChildTool -ToolPath $wrapperPath -Arguments $wrapperArgs
      $details += "expected=$($case.Expected) actual=$($res.Code)"
      if ($res.Code -ne $case.Expected) { $allOk = $false }
    }
    return @{ Ok = $allOk; Detail = ($details -join '; ') }
  }

  Test-Case -Id 'T31' -Detail 'schema 1.1 and legacy 1.0 accepted, unsupported rejected' -Body {
    $schema11 = Join-Path $tempRoot 'schema-11.json'
    Write-TestJson -Object (New-TestInventory -Components @($compPendingAlpha)) -Path $schema11
    $legacy = New-TestComponent -Id 'legacy' -ApplicableProfiles @('PHP82')
    $legacy.Remove('lifecycleStatus')
    $legacy.Remove('retirementReason')
    $path10 = Join-Path $tempRoot 'schema-10.json'
    $inv10 = New-TestInventory -Components @($legacy) -SchemaVersion '1.0'
    Write-TestJson -Object $inv10 -Path $path10
    $path99 = Join-Path $tempRoot 'schema-unsupported.json'
    Write-TestJson -Object (New-TestInventory -Components @((New-TestComponent -Id 'future' -ApplicableProfiles @('PHP82'))) -SchemaVersion '9.9') -Path $path99
    $r11 = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $schema11)
    $r10 = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $path10)
    $r99 = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $path99)
    return @{ Ok = (($r11.Code -eq 0) -and ($r10.Code -eq 0) -and ($r99.Code -eq 3)); Detail = "1.1=$($r11.Code), 1.0=$($r10.Code), 9.9=$($r99.Code)" }
  }

  Test-Case -Id 'T32' -Detail 'retired component cannot stay active, required or approved' -Body {
    $retiredActive = New-TestComponent -Id 'retired-a' -ApplicableProfiles @('Full') -Required $false -LifecycleStatus 'RETIRED' -RetirementReason 'test retirement'
    $pathA = Join-Path $tempRoot 'retired-active.json'
    Write-TestJson -Object (New-TestInventory -Components @($retiredActive)) -Path $pathA
    $rA = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $pathA)
    $retiredRequired = New-TestComponent -Id 'retired-b' -ApplicableProfiles @() -Required $true -LifecycleStatus 'RETIRED' -RetirementReason 'test retirement'
    $pathB = Join-Path $tempRoot 'retired-required.json'
    Write-TestJson -Object (New-TestInventory -Components @($retiredRequired)) -Path $pathB
    $rB = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $pathB)
    $retiredNoReason = New-TestComponent -Id 'retired-c' -ApplicableProfiles @() -Required $false -LifecycleStatus 'RETIRED' -RetirementReason $null
    $pathC = Join-Path $tempRoot 'retired-noreason.json'
    Write-TestJson -Object (New-TestInventory -Components @($retiredNoReason)) -Path $pathC
    $rC = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $pathC)
    $retiredApproved = New-TestComponent -Id 'retired-d' -ApplicableProfiles @() -Required $false -LifecycleStatus 'RETIRED' -RetirementReason 'test retirement' -ApprovalStatus 'APPROVED' -RedistributionStatus 'PENDING'
    $pathD = Join-Path $tempRoot 'retired-approved.json'
    Write-TestJson -Object (New-TestInventory -Components @($retiredApproved)) -Path $pathD
    $rD = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $pathD)
    return @{ Ok = (($rA.Code -eq 1) -and ($rB.Code -eq 1) -and ($rC.Code -eq 1) -and ($rD.Code -eq 1)); Detail = "active=$($rA.Code), required=$($rB.Code), no-reason=$($rC.Code), approved=$($rD.Code)" }
  }

  Test-Case -Id 'T33' -Detail 'retired component excluded from profiles, eligibility and observations' -Body {
    $retiredInactive = New-TestComponent -Id 'retired-tool' -ApplicableProfiles @() -Required $false -LifecycleStatus 'RETIRED' -RetirementReason 'excluded from beta' -TargetPath '{app}/runtime/tools/retired-tool'
    $path = Join-Path $tempRoot 'retired-valid.json'
    $alphaApproved = New-ApprovedComponent -Id 'alpha' -ApplicableProfiles @('PHP82', 'Full') -Required $true -Version '1.2.3' -ExpectedSha256 $alphaFile.Sha -ExpectedSize $alphaFile.Size
    Write-TestJson -Object (New-TestInventory -Components @($alphaApproved, $retiredInactive)) -Path $path
    $obs = Join-Path $tempRoot 'obs-t33.json'
    $get = Invoke-ChildTool -ToolPath $script:ToolGetPath -Arguments @('-InputRoot', $fixtureRoot, '-InventoryPath', $path, '-OutputPath', $obs)
    $obsDoc = Read-TestJson -Path $obs
    $obsHasRetired = $false
    foreach ($c in @($obsDoc.components)) { if ([string]$c.componentId -eq 'retired-tool') { $obsHasRetired = $true } }
    $elig = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Eligibility', '-Profile', 'All', '-InventoryPath', $path, '-ObservationPath', $obs)
    $accounted = $elig.Output -match 'activeComponents=1; retiredComponents=1'
    $mentionsRetired = $elig.Output -match 'retired-tool'
    $ok = $accounted -and (-not $mentionsRetired) -and ($get.Code -eq 0) -and (-not $obsHasRetired) -and ($elig.Code -eq 0)
    return @{ Ok = $ok; Detail = "accounted=$accounted mentionsRetired=$mentionsRetired get=$($get.Code) obsHasRetired=$obsHasRetired eligibility=$($elig.Code)" }
  }

  Test-Case -Id 'T34' -Detail 'retired component present in observation is rejected' -Body {
    $obs = Join-Path $tempRoot 'obs-t34.json'
    $doc = Read-TestJson -Path (Join-Path $tempRoot 'obs-t33.json')
    $doc.components = @($doc.components) + @((New-TestObservationEntry -Id 'retired-tool' -Present $true -Sha ('a' * 64) -Size 10 -Version '1.0.0' -Architecture 'unknown'))
    Write-TestJson -Object $doc -Path $obs
    $path = Join-Path $tempRoot 'retired-valid.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'All', '-InventoryPath', $path, '-ObservationPath', $obs)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T35' -Detail 'schema 1.0 rejects lifecycle fields' -Body {
    $path = Join-Path $tempRoot 'legacy-lifecycle.json'
    $comp = New-TestComponent -Id 'legacy' -ApplicableProfiles @('PHP82')
    Write-TestJson -Object (New-TestInventory -Components @($comp) -SchemaVersion '1.0') -Path $path
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $path)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T36' -Detail 'accounting separates unique components, policy violations and per-profile repeats' -Body {
    $multi = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82', 'PHP83', 'Full') -Required $true -Version 'UNKNOWN'
    $path = Join-Path $tempRoot 'accounting-multi.json'
    Write-TestJson -Object (New-TestInventory -Components @($multi)) -Path $path
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Eligibility', '-Profile', 'All', '-InventoryPath', $path)
    $ok = ($res.Code -eq 2) -and
      ($res.Output -match 'uniqueAffectedComponents=1; uniquePolicyViolations=4; perProfileFindings=12; repeatedProfileFindings=8') -and
      ($res.Output -match 'missingExpectedHashes=1; missingVersions=1; missingTechnicalApprovals=1; missingRedistributionApprovals=1; missingObservations=0')
    return @{ Ok = $ok; Detail = "exit=$($res.Code), accounting=$($ok)" }
  }

  Test-Case -Id 'T37' -Detail 'All aggregation counts shared components once' -Body {
    $multi = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82', 'PHP83', 'Full') -Required $true
    $path = Join-Path $tempRoot 'aggregation-shared.json'
    Write-TestJson -Object (New-TestInventory -Components @($multi)) -Path $path
    $obs = Join-Path $tempRoot 'obs-t37.json'
    $get = Invoke-ChildTool -ToolPath $script:ToolGetPath -Arguments @('-InputRoot', $fixtureRoot, '-InventoryPath', $path, '-OutputPath', $obs)
    $obsDoc = Read-TestJson -Path $obs
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Eligibility', '-Profile', 'All', '-InventoryPath', $path)
    $ok = ($get.Code -eq 0) -and ([int]$obsDoc.componentCount -eq 1) -and ($res.Code -eq 2) -and
      ($res.Output -match 'activeComponents=1; retiredComponents=0') -and
      ($res.Output -match 'uniqueAffectedComponents=1; uniquePolicyViolations=3; perProfileFindings=9; repeatedProfileFindings=6')
    return @{ Ok = $ok; Detail = "obsCount=$($obsDoc.componentCount), eligibility=$($res.Code)" }
  }

  Test-Case -Id 'T38' -Detail 'wrapper forwards omitted, explicit and empty optional arguments' -Body {
    $wrapperPath = Join-Path $tempRoot 'br08c1-wrapper.ps1'
    $wrapper = @'
param(
  [string]$Target,
  [string]$CallMode,
  [string]$CallProfile = '',
  [string]$CallInventory,
  [string]$CallObservation = ''
)
$toolArgs = @('-Mode', $CallMode, '-InventoryPath', $CallInventory)
if (-not [string]::IsNullOrEmpty($CallProfile)) { $toolArgs += @('-Profile', $CallProfile) }
if (-not [string]::IsNullOrEmpty($CallObservation)) { $toolArgs += @('-ObservationPath', $CallObservation) }
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Target @toolArgs | Out-Null
exit $LASTEXITCODE
'@
    $wrapper2 = Join-Path $tempRoot 'br08c1-wrapper2.ps1'
    [System.IO.File]::WriteAllText($wrapper2, $wrapper, (New-Object System.Text.UTF8Encoding($false)))
    $omitted = Invoke-ChildTool -ToolPath $wrapper2 -Arguments @('-Target', $script:ToolTestPath, '-CallMode', 'Inventory', '-CallInventory', $fixtureA)
    $explicitCompare = Invoke-ChildTool -ToolPath $wrapper2 -Arguments @('-Target', $script:ToolTestPath, '-CallMode', 'Compare', '-CallProfile', 'All', '-CallInventory', $fixtureA, '-CallObservation', $obsA)
    $explicitElig = Invoke-ChildTool -ToolPath $wrapper2 -Arguments @('-Target', $script:ToolTestPath, '-CallMode', 'Eligibility', '-CallProfile', 'PHP82', '-CallInventory', $fixtureB)
    $caller = Join-Path $tempRoot 'br08c1-wrapper-caller.ps1'
    $callerText = "& '$wrapperPath' -Target '$($script:ToolTestPath)' -CallMode 'Eligibility' -CallInventory '$fixtureA' -CallProfile '' -CallObservation ''`r`nexit `$LASTEXITCODE`r`n"
    [System.IO.File]::WriteAllText($caller, $callerText, (New-Object System.Text.UTF8Encoding($false)))
    $emptyOpt = Invoke-ChildTool -ToolPath $caller -Arguments @()
    return @{ Ok = (($omitted.Code -eq 0) -and ($explicitCompare.Code -eq 0) -and ($explicitElig.Code -eq 2) -and ($emptyOpt.Code -eq 0)); Detail = "omitted=$($omitted.Code), explicitCompare=$($explicitCompare.Code), explicitElig=$($explicitElig.Code), emptyOptional=$($emptyOpt.Code)" }
  }

  Test-Case -Id 'T39' -Detail 'paths containing spaces and Unicode characters are handled' -Body {
    $singleA = Join-Path $tempRoot 'single-alpha-approved.json'
    $alphaOnly = New-ApprovedComponent -Id 'alpha' -ApplicableProfiles @('PHP82', 'Full') -Required $true -Version '1.2.3' -ExpectedSha256 $alphaFile.Sha -ExpectedSize $alphaFile.Size
    Write-TestJson -Object (New-TestInventory -Components @($alphaOnly)) -Path $singleA
    $spaceRoot = Join-Path $tempRoot 'fixture root with spaces'
    [void](New-FixtureFile -Root $spaceRoot -Relative 'dep/alpha/alpha.exe' -Content 'uniwamp-br08c1-alpha-fixture')
    $spaceInv = Join-Path $tempRoot 'inventory folder with spaces'
    New-Item -ItemType Directory -Path $spaceInv -Force | Out-Null
    $spaceInvPath = Join-Path $spaceInv 'fixture a approved.json'
    [System.IO.File]::Copy($singleA, $spaceInvPath)
    $spaceObs = Join-Path $spaceInv 'observation a.json'
    $gSpace = Invoke-ChildTool -ToolPath $script:ToolGetPath -Arguments @('-InputRoot', $spaceRoot, '-InventoryPath', $spaceInvPath, '-OutputPath', $spaceObs)
    $cSpace = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'All', '-InventoryPath', $spaceInvPath, '-ObservationPath', $spaceObs)
    $unicodeRoot = Join-Path $tempRoot 'fixture-ü-测试'
    [void](New-FixtureFile -Root $unicodeRoot -Relative 'dep/alpha/alpha.exe' -Content 'uniwamp-br08c1-alpha-fixture')
    $unicodeInv = Join-Path $tempRoot 'inventory-ü-测试.json'
    [System.IO.File]::Copy($singleA, $unicodeInv)
    $unicodeObs = Join-Path $tempRoot 'observation-ü-测试.json'
    $gUni = Invoke-ChildTool -ToolPath $script:ToolGetPath -Arguments @('-InputRoot', $unicodeRoot, '-InventoryPath', $unicodeInv, '-OutputPath', $unicodeObs)
    $cUni = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'All', '-InventoryPath', $unicodeInv, '-ObservationPath', $unicodeObs)
    $ok = (($gSpace.Code -eq 0) -and ($cSpace.Code -eq 0) -and ($gUni.Code -eq 0) -and ($cUni.Code -eq 0))
    return @{ Ok = $ok; Detail = "space get=$($gSpace.Code) compare=$($cSpace.Code); unicode get=$($gUni.Code) compare=$($cUni.Code)" }
  }

  Test-Case -Id 'T40' -Detail 'missing approval evidence and prerequisites rejected' -Body {
    $pathA = Join-Path $tempRoot 'approved-missing-hash.json'
    $noHash = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82') -ApprovalStatus 'APPROVED' -RedistributionStatus 'APPROVED' -LicenseIdentifier 'MIT' -LicenseEvidence 'LICENSE'
    Write-TestJson -Object (New-TestInventory -Components @($noHash)) -Path $pathA
    $rA = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $pathA)
    $pathB = Join-Path $tempRoot 'approved-missing-license.json'
    $noLicense = New-ApprovedComponent -Id 'alpha' -ApplicableProfiles @('PHP82') -ExpectedSha256 $alphaFile.Sha -ExpectedSize $alphaFile.Size
    $noLicense.licenseIdentifier = $null
    $noLicense.licenseEvidence = $null
    Write-TestJson -Object (New-TestInventory -Components @($noLicense)) -Path $pathB
    $rB = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', $pathB)
    $rC = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Inventory', '-InventoryPath', (Join-Path $tempRoot 'does-not-exist.json'))
    return @{ Ok = (($rA.Code -eq 1) -and ($rB.Code -eq 1) -and ($rC.Code -eq 2)); Detail = "missing-hash=$($rA.Code), missing-license=$($rB.Code), missing-file=$($rC.Code)" }
  }

  Test-Case -Id 'T41' -Detail 'integrity mismatch is not masked by pending approvals' -Body {
    $pendingHash = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82') -Required $true -Version '1.2.3' -ExpectedSha256 $alphaFile.Sha -ExpectedSize $alphaFile.Size
    $path = Join-Path $tempRoot 'pending-with-hash.json'
    Write-TestJson -Object (New-TestInventory -Components @($pendingHash)) -Path $path
    $obs = Join-Path $tempRoot 'obs-t41.json'
    New-ModifiedObservationFile -SourcePath $obsA -TargetPath $obs -ComponentId 'alpha' -PropertyName 'observedSha256' -Value ('0123456789abcdef' * 4)
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'PHP82', '-InventoryPath', $path, '-ObservationPath', $obs)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  Test-Case -Id 'T42' -Detail 'unsupported observation schema and invalid get input rejected' -Body {
    $obs = Join-Path $tempRoot 'obs-t42.json'
    $doc = Read-TestJson -Path $obsA
    $doc.schemaVersion = '9.9'
    Write-TestJson -Object $doc -Path $obs
    $res = Invoke-ChildTool -ToolPath $script:ToolTestPath -Arguments @('-Mode', 'Compare', '-Profile', 'All', '-InventoryPath', $fixtureA, '-ObservationPath', $obs)
    $get = Invoke-ChildTool -ToolPath $script:ToolGetPath -Arguments @('-OutputPath', (Join-Path $tempRoot 'unused.json'))
    return @{ Ok = (($res.Code -eq 3) -and ($get.Code -eq 3)); Detail = "obs-schema=$($res.Code), get-missing-input=$($get.Code)" }
  }

  Test-Case -Id 'T43' -Detail 'exit propagation covers integrity failure with pending approvals and unsupported schema' -Body {
    $wrapperPath = Join-Path $tempRoot 'br08c1-wrapper.ps1'
    $pendingHash = New-TestComponent -Id 'alpha' -ApplicableProfiles @('PHP82') -Required $true -Version '1.2.3' -ExpectedSha256 $alphaFile.Sha -ExpectedSize $alphaFile.Size
    $fixturePH = Join-Path $tempRoot 'pending-with-hash.json'
    $obsTampered = Join-Path $tempRoot 'obs-t41.json'
    $resIntegrity = Invoke-ChildTool -ToolPath $wrapperPath -Arguments @('-Target', $script:ToolTestPath, '-CallMode', 'Compare', '-CallProfile', 'PHP82', '-CallInventory', $fixturePH, '-CallObservation', $obsTampered)
    $resSchema = Invoke-ChildTool -ToolPath $wrapperPath -Arguments @('-Target', $script:ToolTestPath, '-CallMode', 'Inventory', '-CallInventory', (Join-Path $tempRoot 'schema-unsupported.json'))
    return @{ Ok = (($resIntegrity.Code -eq 1) -and ($resSchema.Code -eq 3)); Detail = "integrity-with-pending=$($resIntegrity.Code), unsupported-schema=$($resSchema.Code)" }
  }

}
finally {
  if (Test-Path -LiteralPath $tempRoot) {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
  }
}

Write-Host ("BR08C1 verification: {0} found, {1} passed, {2} failed" -f $script:Found, $script:Passed, $script:Failed)
if ($script:Failed -gt 0) { exit 1 }
exit 0
