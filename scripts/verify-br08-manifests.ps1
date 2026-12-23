# verify-br08-manifests.ps1
# BR08-C2 synthetic isolated regression suite for the staged distribution
# manifest pipeline (T01-T40). All cases run against disposable fixtures under
# a temporary root; production inventories, approval states, the tracked
# distribution manifest and real dependencies are never modified.
#
# Exit codes: 0 all cases passed, 1 at least one case failed.
[CmdletBinding()]
param(
  [string]$RepoRoot = ''
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
  $RepoRoot = Split-Path -Parent $PSScriptRoot
}
$RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).Path

$script:ToolBuildPath = Join-Path $RepoRoot 'scripts/New-UniWampBuildInventory.ps1'
$script:ToolPayloadPath = Join-Path $RepoRoot 'scripts/New-UniWampPayloadManifest.ps1'
$script:ToolDistributionPath = Join-Path $RepoRoot 'scripts/New-UniWampDistributionManifest.ps1'
$script:ProductionManifest = Join-Path $RepoRoot 'installer/distribution-manifest.json'
$script:ProductionManifestSha = 'f0261925cd3f7091df1478d4dc9a7f931aa041005c2bdc59a7687c892e90c16d'

. (Join-Path $RepoRoot 'scripts/UniWamp.Manifest.Common.ps1')

$script:Found = 0
$script:Passed = 0
$script:Failed = 0

function Add-VerifierResult {
  param([string]$Id, [bool]$Condition, [string]$Detail)
  $script:Found++
  if ($Condition) {
    $script:Passed++
    Write-Host ("BR08C2-{0} PASS {1}" -f $Id, $Detail)
  }
  else {
    $script:Failed++
    Write-Host ("BR08C2-{0} FAIL {1}" -f $Id, $Detail)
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

# Invoke a child tool with an explicit working directory (T06).
function Invoke-ChildToolAt {
  param([string]$ToolPath, [string[]]$Arguments = @(), [string]$WorkingDirectory = '')
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    # parameter names must stay unquoted (a quoted '-Mode' binds as a value);
    # only values are single-quoted
    $argText = ($Arguments | ForEach-Object {
      if ($null -eq $_) { "''" }
      elseif ([string]$_ -like '-*') { [string]$_ }
      else { "'{0}'" -f (($_ -replace "'", "''")) }
    }) -join ' '
    $command = "Set-Location -LiteralPath '$WorkingDirectory'; & '$ToolPath' $argText"
    $raw = & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $command 2>&1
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
  param([string]$Root, [string]$Relative, [string]$Content = 'fixture-bytes')
  $full = Join-Path $Root ($Relative.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
  $dir = Split-Path -Parent $full
  if (-not (Test-Path -LiteralPath $dir -PathType Container)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
  }
  [System.IO.File]::WriteAllText($full, $Content, (New-Object System.Text.UTF8Encoding($false)))
  return [pscustomobject]@{
    Sha  = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
    Size = [long](Get-Item -LiteralPath $full).Length
    Path = $full
  }
}

function New-FixtureIdentity {
  param([string]$Root)
  $text = @(
    '; BR08-C2 synthetic fixture release identity (isolated; not the production identity).',
    '#define UniWampSemanticVersion "1.0.0-beta"',
    '#define UniWampDisplayVersion "v1.0.0-beta"',
    '#define UniWampNumericVersion "1.0.0.0"',
    ''
  ) -join "`r`n"
  $path = Join-Path $Root 'installer/UniWamp.Version.issinc'
  $dir = Split-Path -Parent $path
  if (-not (Test-Path -LiteralPath $dir -PathType Container)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
}

function New-FixtureComponent {
  param(
    [string]$Id, [string]$Category = 'tool', [string]$Version = '1.0.0',
    [string[]]$ApplicableProfiles = @('PHP82', 'PHP83', 'PHP84', 'PHP85', 'Full'),
    [string[]]$MappingProfiles = $null,
    [string]$SourcePath, [string]$TargetPath, [string]$ArtifactType = 'directory',
    [string[]]$ExcludePatterns = @(), [bool]$Required = $true,
    [string]$ApprovalStatus = 'APPROVED', [string]$RedistributionStatus = 'APPROVED',
    $ExpectedSha256 = $null, $ExpectedSize = $null,
    [string]$LifecycleStatus = 'ACTIVE'
  )
  $mappingProfilesValue = $MappingProfiles
  if ($null -eq $mappingProfilesValue) { $mappingProfilesValue = $ApplicableProfiles }
  return [ordered]@{
    componentId           = $Id
    displayName           = $Id
    componentVersion      = $Version
    architecture          = 'x64'
    category              = $Category
    lifecycleStatus       = $LifecycleStatus
    retirementReason      = $(if ($LifecycleStatus -eq 'RETIRED') { 'excluded from initial beta' } else { $null })
    applicableProfiles    = @($ApplicableProfiles)
    required              = $Required
    sourcePublisher       = 'fixture-publisher'
    sourceUrl             = 'https://fixture.invalid/'
    sourceArtifact        = $SourcePath
    artifactType          = $ArtifactType
    primaryArtifact       = $SourcePath
    expectedSize          = $ExpectedSize
    expectedSha256        = $ExpectedSha256
    verificationMethod    = 'single-file-sha256'
    provenanceEvidence    = @('fixture: synthetic isolated BR08-C2 fixture evidence')
    approvalStatus        = $ApprovalStatus
    redistributionStatus  = $RedistributionStatus
    licenseIdentifier     = 'MIT'
    licenseEvidence       = 'fixture: LICENSE shipped in synthetic fixture'
    payloadMapping        = [ordered]@{
      profiles        = @($mappingProfilesValue)
      sourcePath      = $SourcePath
      targetPath      = $TargetPath
      excludePatterns = @($ExcludePatterns)
    }
  }
}

function New-FixtureRoot {
  # Builds a complete synthetic fixture root: release identity, approved
  # dependency inventory, build output, dependency payload trees and a final
  # artifact. Returns a hashtable of key artifact digests.
  param([string]$Root, [switch]$WithoutApplicationArtifact, [switch]$WithoutFinalArtifact, [switch]$AllComponentsPending)

  New-Item -ItemType Directory -Path $Root -Force | Out-Null
  New-FixtureIdentity -Root $Root

  # dependency payload trees (creation order intentionally unsorted for T05)
  $php85 = New-FixtureFile -Root $Root -Relative 'runtime/php/php85/php.exe' -Content 'php85-runtime'
  $php82 = New-FixtureFile -Root $Root -Relative 'runtime/php/php82/php.exe' -Content 'php82-runtime'
  $apacheBin = New-FixtureFile -Root $Root -Relative 'runtime/apache/bin/httpd.exe' -Content 'apache-httpd'
  $adminerPage = New-FixtureFile -Root $Root -Relative 'home/adminer/index.php' -Content '<?php echo "adminer";'
  $php84 = New-FixtureFile -Root $Root -Relative 'runtime/php/php84/php.exe' -Content 'php84-runtime'
  $composerPhar = New-FixtureFile -Root $Root -Relative 'runtime/tools/composer/composer.phar' -Content 'composer-phar'
  $php83 = New-FixtureFile -Root $Root -Relative 'runtime/php/php83/php.exe' -Content 'php83-runtime'
  $mariadbd = New-FixtureFile -Root $Root -Relative 'runtime/mariadb/bin/mariadbd.exe' -Content 'mariadb-server'
  $dashboardPage = New-FixtureFile -Root $Root -Relative 'home/dashboard/index.php' -Content '<?php echo "dashboard";'
  $scriptRunner = New-FixtureFile -Root $Root -Relative 'scripts/run.ps1' -Content 'param() # fixture script engine'

  # safety-policy provocation files (must be excluded from every payload)
  $privateKey = New-FixtureFile -Root $Root -Relative 'runtime/apache/conf/ssl/server.key' -Content 'PRIVATE KEY MATERIAL'
  $credential = New-FixtureFile -Root $Root -Relative 'runtime/tools/composer/auth.json' -Content '{"github-oauth": {"token": "fixture"}}'
  $userProject = New-FixtureFile -Root $Root -Relative 'home/adminer/www/myproject/index.php' -Content '<?php echo "user project";'
  $recovery = New-FixtureFile -Root $Root -Relative 'runtime/apache/recovery/rollback.journal' -Content 'recovery-journal-data'
  $logFile = New-FixtureFile -Root $Root -Relative 'runtime/apache/logs/access.log' -Content 'log line'

  # build output
  $appExe = $null
  if (-not $WithoutApplicationArtifact) {
    $appExe = New-FixtureFile -Root $Root -Relative 'src/tmpbuild/bin/UniWamp.exe' -Content 'uniwamp-application-exe'
  }
  $icon = New-FixtureFile -Root $Root -Relative 'src/UniWamp_Icon.ico' -Content 'uniwamp-icon-bytes'

  # final artifact fixture
  $finalArtifact = $null
  if (-not $WithoutFinalArtifact) {
    $finalArtifact = New-FixtureFile -Root $Root -Relative 'installer/Output/UniWamp-1.0.0-beta-PHP82-x64.exe' -Content 'uniwamp-fake-installer-payload'
  }

  $approval = 'APPROVED'
  if ($AllComponentsPending) { $approval = 'PENDING' }

  $components = @(
    (New-FixtureComponent -Id 'uniwamp-application' -Category 'application' -Version 'v1.0.0-beta' `
      -SourcePath 'src/tmpbuild/bin/UniWamp.exe' -TargetPath '{app}/UniWamp.exe' -ArtifactType 'file' `
      -ExpectedSha256 $appExe.Sha -ExpectedSize $appExe.Size -ApprovalStatus $approval -RedistributionStatus $approval),
    (New-FixtureComponent -Id 'uniwamp-application-icon' -Category 'asset' -Version 'v1.0.0-beta' `
      -SourcePath 'src/UniWamp_Icon.ico' -TargetPath '{app}/UniWamp_Icon.ico' -ArtifactType 'file' `
      -ExpectedSha256 $icon.Sha -ExpectedSize $icon.Size -ApprovalStatus $approval -RedistributionStatus $approval),
    (New-FixtureComponent -Id 'apache-http-server' -Category 'web-server' -Version '2.4.68' `
      -SourcePath 'runtime/apache' -TargetPath '{app}/runtime/apache' `
      -ExcludePatterns @('httpd.conf', 'httpd.conf.bak*') `
      -ExpectedSha256 $apacheBin.Sha -ExpectedSize $apacheBin.Size -ApprovalStatus $approval -RedistributionStatus $approval),
    (New-FixtureComponent -Id 'mariadb-server' -Category 'database' -Version '11.8.8' `
      -SourcePath 'runtime/mariadb' -TargetPath '{app}/runtime/mariadb' `
      -ExcludePatterns @('data/*', 'my.ini') `
      -ExpectedSha256 $mariadbd.Sha -ExpectedSize $mariadbd.Size -ApprovalStatus $approval -RedistributionStatus $approval),
    (New-FixtureComponent -Id 'php-8.2' -Category 'runtime' -Version '8.2.32' `
      -ApplicableProfiles @('PHP82', 'Full') -MappingProfiles @('PHP82', 'Full') `
      -SourcePath 'runtime/php/php82' -TargetPath '{app}/runtime/php/php82' `
      -ExpectedSha256 $php82.Sha -ExpectedSize $php82.Size -ApprovalStatus $approval -RedistributionStatus $approval),
    (New-FixtureComponent -Id 'php-8.3' -Category 'runtime' -Version '8.3.32' `
      -ApplicableProfiles @('PHP83', 'Full') -MappingProfiles @('PHP83', 'Full') `
      -SourcePath 'runtime/php/php83' -TargetPath '{app}/runtime/php/php83' `
      -ExpectedSha256 $php83.Sha -ExpectedSize $php83.Size -ApprovalStatus $approval -RedistributionStatus $approval),
    (New-FixtureComponent -Id 'php-8.4' -Category 'runtime' -Version '8.4.23' `
      -ApplicableProfiles @('PHP84', 'Full') -MappingProfiles @('PHP84', 'Full') `
      -SourcePath 'runtime/php/php84' -TargetPath '{app}/runtime/php/php84' `
      -ExpectedSha256 $php84.Sha -ExpectedSize $php84.Size -ApprovalStatus $approval -RedistributionStatus $approval),
    (New-FixtureComponent -Id 'php-8.5' -Category 'runtime' -Version '8.5.8' `
      -ApplicableProfiles @('PHP85', 'Full') -MappingProfiles @('PHP85', 'Full') `
      -SourcePath 'runtime/php/php85' -TargetPath '{app}/runtime/php/php85' `
      -ExpectedSha256 $php85.Sha -ExpectedSize $php85.Size -ApprovalStatus $approval -RedistributionStatus $approval),
    (New-FixtureComponent -Id 'composer' -Category 'tool' -Version '2.10.2' `
      -SourcePath 'runtime/tools/composer' -TargetPath '{app}/runtime/tools/composer' `
      -ExcludePatterns @() `
      -ExpectedSha256 $composerPhar.Sha -ExpectedSize $composerPhar.Size -ApprovalStatus $approval -RedistributionStatus $approval),
    (New-FixtureComponent -Id 'adminer' -Category 'tool' -Version '5.4.2' `
      -SourcePath 'home/adminer' -TargetPath '{app}/home/adminer' `
      -ExpectedSha256 $adminerPage.Sha -ExpectedSize $adminerPage.Size -ApprovalStatus $approval -RedistributionStatus $approval),
    (New-FixtureComponent -Id 'dashboard' -Category 'dashboard' -Version '1.0.0' `
      -SourcePath 'home/dashboard' -TargetPath '{app}/home/dashboard' `
      -ExpectedSha256 $dashboardPage.Sha -ExpectedSize $dashboardPage.Size -ApprovalStatus $approval -RedistributionStatus $approval),
    (New-FixtureComponent -Id 'scripts' -Category 'scripts' -Version '1.0.0' `
      -SourcePath 'scripts' -TargetPath '{app}/scripts' `
      -ExpectedSha256 $scriptRunner.Sha -ExpectedSize $scriptRunner.Size -ApprovalStatus $approval -RedistributionStatus $approval),
    (New-FixtureComponent -Id 'memcached' -Category 'cache' -Version '1.6.x' `
      -SourcePath 'runtime/tools/memcached' -TargetPath '{app}/runtime/tools/memcached' `
      -MappingProfiles @('PHP82') -LifecycleStatus 'RETIRED' `
      -ApprovalStatus 'RETIRED' -RedistributionStatus 'RETIRED')
  )

  $inventory = [ordered]@{
    schemaVersion     = '1.1'
    inventoryVersion  = '1.1'
    releaseCandidate  = '1.0.0-beta'
    supportedProfiles = @('PHP82', 'PHP83', 'PHP84', 'PHP85', 'Full')
    components        = $components
  }
  $inventoryPath = Join-Path $Root 'installer/integrity/dependencies.json'
  $invDir = Split-Path -Parent $inventoryPath
  if (-not (Test-Path -LiteralPath $invDir -PathType Container)) { New-Item -ItemType Directory -Path $invDir -Force | Out-Null }
  Write-TestJson -Object $inventory -Path $inventoryPath

  return @{
    Root          = $Root
    InventoryPath = $inventoryPath
    AppExe        = $appExe
    ApacheBin     = $apacheBin
    FinalArtifact = $finalArtifact
  }
}

function New-ChainOutputs {
  # Generates the full synthetic chain (build -> payload -> distribution) for a
  # fixture root and returns the three output paths.
  param([hashtable]$Fixture, [string]$Profile = 'PHP82')
  $buildOut = Join-Path $Fixture.Root 'staging-out/build-artifacts.SyntheticTest.json'
  $payloadOut = Join-Path $Fixture.Root ("staging-out/payload-manifest.SyntheticTest.{0}.json" -f $Profile)
  $distributionOut = Join-Path $Fixture.Root ("staging-out/distribution-manifest.SyntheticTest.{0}.json" -f $Profile)
  $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @(
    '-Mode', 'SyntheticTest', '-RootPath', $Fixture.Root, '-OutputPath', $buildOut)
  $null = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
    '-Mode', 'SyntheticTest', '-Profile', $Profile, '-RootPath', $Fixture.Root,
    '-BuildInventoryPath', $buildOut, '-OutputPath', $payloadOut)
  $null = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
    '-Command', 'Generate', '-Mode', 'SyntheticTest', '-Profile', $Profile, '-RootPath', $Fixture.Root,
    '-BuildInventoryPath', $buildOut, '-PayloadManifestPath', $payloadOut,
    '-FinalArtifactPath', $Fixture.FinalArtifact.Path, '-OutputPath', $distributionOut)
  return @{
    Build        = $buildOut
    Payload      = $payloadOut
    Distribution = $distributionOut
  }
}

$script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("uniwamp-br08c2-verify-{0}" -f [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $script:tempRoot -Force | Out-Null

try {

  # ---------------------------------------------------------------- T01
  Test-Case -Id 'T01' -Detail 'valid synthetic build inventory' -Body {
    $root = Join-Path $script:tempRoot 't01'
    $fixture = New-FixtureRoot -Root $root
    $out = Join-Path $root 'out/build-artifacts.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @(
      '-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $out)
    $ok = ($res.Code -eq 0) -and (Test-Path -LiteralPath $out -PathType Leaf)
    $doc = $null
    if ($ok) {
      $doc = Read-TestJson -Path $out
      $ok = ([string]$doc.manifestKind -eq 'build-artifacts') -and ([bool]$doc.testOnly) -and (-not [bool]$doc.releaseEligible)
    }
    return @{ Ok = $ok; Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T02
  Test-Case -Id 'T02' -Detail 'valid synthetic PHP82 payload' -Body {
    $root = Join-Path $script:tempRoot 't02'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root,
      '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $ok = ($res.Code -eq 0) -and (Test-Path -LiteralPath $out -PathType Leaf)
    if ($ok) {
      $doc = Read-TestJson -Path $out
      $ok = ([string]$doc.manifestKind -eq 'payload') -and ([int]$doc.statistics.fileCount -gt 0)
    }
    return @{ Ok = $ok; Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T03
  Test-Case -Id 'T03' -Detail 'successful synthetic distribution (test-only, never release-eligible)' -Body {
    $root = Join-Path $script:tempRoot 't03'
    $fixture = New-FixtureRoot -Root $root
    $outputs = New-ChainOutputs -Fixture $fixture
    $ok = (Test-Path -LiteralPath $outputs.Distribution -PathType Leaf)
    $doc = $null
    if ($ok) {
      $doc = Read-TestJson -Path $outputs.Distribution
      $ok = ([bool]$doc.testOnly) -and (-not [bool]$doc.releaseEligible) -and ([bool]$doc.finalArtifact.present)
    }
    return @{ Ok = $ok; Detail = "distribution written; testOnly=true releaseEligible=false" }
  }

  # ---------------------------------------------------------------- T04
  Test-Case -Id 'T04' -Detail 'deterministic repeated generation' -Body {
    $root = Join-Path $script:tempRoot 't04'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $outA = Join-Path $root 'out/payload-a.json'
    $outB = Join-Path $root 'out/payload-b.json'
    $rA = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $outA)
    $rB = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $outB)
    $shaA = Get-ManifestSha256File -Path $outA
    $shaB = Get-ManifestSha256File -Path $outB
    return @{ Ok = (($rA.Code -eq 0) -and ($rB.Code -eq 0) -and ($shaA -eq $shaB)); Detail = "a=$shaA b=$shaB" }
  }

  # ---------------------------------------------------------------- T05
  Test-Case -Id 'T05' -Detail 'stable ordinal entry ordering' -Body {
    $root = Join-Path $script:tempRoot 't05'
    $fixture = New-FixtureRoot -Root $root   # fixture creation order intentionally unsorted
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $paths = @($doc.entries | ForEach-Object { [string]$_.'relativePath' })
    $sorted = New-Object string[] ($paths.Count)
    $paths.CopyTo($sorted, 0)
    [Array]::Sort($sorted, [System.StringComparer]::Ordinal)   # ordinal, matching the generator contract
    $same = $true
    for ($i = 0; $i -lt $paths.Count; $i++) {
      if ($paths[$i] -cne $sorted[$i]) { $same = $false; break }
    }
    return @{ Ok = (($res.Code -eq 0) -and $same -and $paths.Count -gt 3); Detail = "entries=$($paths.Count) ordinalOrdered=$same" }
  }

  # ---------------------------------------------------------------- T06
  Test-Case -Id 'T06' -Detail 'working-directory independence' -Body {
    $root = Join-Path $script:tempRoot 't06'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $outRef = Join-Path $root 'out/payload-ref.json'
    $outCwd = Join-Path $root 'out/payload-cwd.json'
    $rRef = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $outRef)
    $rCwd = Invoke-ChildToolAt -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $outCwd) -WorkingDirectory $script:tempRoot
    $shaRef = Get-ManifestSha256File -Path $outRef
    $shaCwd = Get-ManifestSha256File -Path $outCwd
    return @{ Ok = (($rRef.Code -eq 0) -and ($rCwd.Code -eq 0) -and ($shaRef -eq $shaCwd)); Detail = "ref=$($rRef.Code) cwd=$($rCwd.Code) identical=$($shaRef -eq $shaCwd)" }
  }

  # ---------------------------------------------------------------- T07
  Test-Case -Id 'T07' -Detail 'missing application artifact rejected' -Body {
    $root = Join-Path $script:tempRoot 't07'
    $fixture = New-FixtureRoot -Root $root -WithoutApplicationArtifact
    $out = Join-Path $root 'out/build-artifacts.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 2 -and -not (Test-Path -LiteralPath $out -PathType Leaf)); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T08
  Test-Case -Id 'T08' -Detail 'unexpected application artifact rejected' -Body {
    $root = Join-Path $script:tempRoot 't08'
    $fixture = New-FixtureRoot -Root $root
    $null = New-FixtureFile -Root $root -Relative 'src/tmpbuild/bin/ExtraTool.exe' -Content 'undeclared-build-output'
    $out = Join-Path $root 'out/build-artifacts.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T09
  Test-Case -Id 'T09' -Detail 'altered executable drift detection' -Body {
    $root = Join-Path $script:tempRoot 't09'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    # alter the application executable after the build inventory was generated
    [System.IO.File]::WriteAllText($fixture.AppExe.Path, 'tampered-application-exe', (New-Object System.Text.UTF8Encoding($false)))
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T10
  Test-Case -Id 'T10' -Detail 'incorrect application version rejected' -Body {
    $root = Join-Path $script:tempRoot 't10'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    # change the release identity after the build inventory was generated
    $identityPath = Join-Path $root 'installer/UniWamp.Version.issinc'
    $text = @(
      '; BR08-C2 synthetic fixture release identity (isolated; not the production identity).',
      '#define UniWampSemanticVersion "1.0.1-beta"',
      '#define UniWampDisplayVersion "v1.0.1-beta"',
      '#define UniWampNumericVersion "1.0.1.0"',
      ''
    ) -join "`r`n"
    [System.IO.File]::WriteAllText($identityPath, $text, (New-Object System.Text.UTF8Encoding($false)))
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T11
  Test-Case -Id 'T11' -Detail 'unsupported architecture rejected' -Body {
    $root = Join-Path $script:tempRoot 't11'
    $fixture = New-FixtureRoot -Root $root
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @('-Command', 'Generate', '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-Architecture', 'x86')
    return @{ Ok = ($res.Code -eq 3); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T12
  Test-Case -Id 'T12' -Detail 'missing required dependency rejected' -Body {
    $root = Join-Path $script:tempRoot 't12'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    Remove-Item -LiteralPath (Join-Path $root 'runtime/apache') -Recurse -Force
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 2); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T13
  Test-Case -Id 'T13' -Detail 'pending dependency approval blocks generation' -Body {
    $root = Join-Path $script:tempRoot 't13'
    $fixture = New-FixtureRoot -Root $root
    # one component flipped to PENDING technical approval
    $doc = Read-TestJson -Path $fixture.InventoryPath
    foreach ($component in $doc.components) {
      if ($component.componentId -eq 'composer') { $component.approvalStatus = 'PENDING' }
    }
    Write-TestJson -Object $doc -Path $fixture.InventoryPath
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 2 -and $res.Output -match 'composer'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T14
  Test-Case -Id 'T14' -Detail 'pending redistribution approval blocks generation' -Body {
    $root = Join-Path $script:tempRoot 't14'
    $fixture = New-FixtureRoot -Root $root
    $doc = Read-TestJson -Path $fixture.InventoryPath
    foreach ($component in $doc.components) {
      if ($component.componentId -eq 'adminer') { $component.redistributionStatus = 'PENDING' }
    }
    Write-TestJson -Object $doc -Path $fixture.InventoryPath
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root,
      '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 2 -and -not (Test-Path -LiteralPath $out -PathType Leaf)); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T15
  Test-Case -Id 'T15' -Detail 'altered dependency content invalidates chain' -Body {
    $root = Join-Path $script:tempRoot 't15'
    $fixture = New-FixtureRoot -Root $root
    $outputs = New-ChainOutputs -Fixture $fixture
    # alter a dependency file after the payload manifest recorded its digest
    [System.IO.File]::WriteAllText($fixture.ApacheBin.Path, 'tampered-httpd', (New-Object System.Text.UTF8Encoding($false)))
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $root,
      '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T16
  Test-Case -Id 'T16' -Detail 'retired Memcached excluded from payload' -Body {
    $root = Join-Path $script:tempRoot 't16'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $memcachedEntries = @($doc.entries | Where-Object { [string]$_.'componentId' -ieq 'memcached' })
    $retiredExclusions = @($doc.excludedEntries | Where-Object { [string]$_.'reason' -ieq 'retired-component' })
    return @{ Ok = (($res.Code -eq 0) -and ($memcachedEntries.Count -eq 0) -and ($retiredExclusions.Count -ge 1)); Detail = "memcachedEntries=$($memcachedEntries.Count) retiredExclusions=$($retiredExclusions.Count)" }
  }

  # ---------------------------------------------------------------- T17
  Test-Case -Id 'T17' -Detail 'single PHP profile isolation (PHP82)' -Body {
    $root = Join-Path $script:tempRoot 't17'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $php82 = @($doc.entries | Where-Object { [string]$_.'componentId' -ieq 'php-8.2' })
    $other = @($doc.entries | Where-Object { [string]$_.'componentId' -imatch '^php-8\.(3|4|5)$' })
    return @{ Ok = (($res.Code -eq 0) -and ($php82.Count -ge 1) -and ($other.Count -eq 0)); Detail = "php82=$($php82.Count) others=$($other.Count)" }
  }

  # ---------------------------------------------------------------- T18
  Test-Case -Id 'T18' -Detail 'Full profile contains all four runtimes' -Body {
    $root = Join-Path $script:tempRoot 't18'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'Full', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $ids = @{}
    foreach ($entry in $doc.entries) { $ids[[string]$entry.'componentId'] = $true }
    $allPresent = ($ids.ContainsKey('php-8.2')) -and ($ids.ContainsKey('php-8.3')) -and ($ids.ContainsKey('php-8.4')) -and ($ids.ContainsKey('php-8.5'))
    return @{ Ok = (($res.Code -eq 0) -and $allPresent); Detail = "all four runtimes present=$allPresent" }
  }

  # ---------------------------------------------------------------- T19
  Test-Case -Id 'T19' -Detail 'duplicate destination rejection' -Body {
    $root = Join-Path $script:tempRoot 't19'
    $fixture = New-FixtureRoot -Root $root
    $doc = Read-TestJson -Path $fixture.InventoryPath
    # file component mapping to a destination php.exe already claims
    $dupeFile = New-FixtureFile -Root $root -Relative 'runtime/tools/mailpit/mailpit.exe' -Content 'mailpit-fixture'
    $dupe = New-FixtureComponent -Id 'mailpit' -Category 'tool' -Version '1.30.4' `
      -SourcePath 'runtime/tools/mailpit/mailpit.exe' -TargetPath '{app}/runtime/php/php82/php.exe' `
      -ArtifactType 'file' `
      -ExpectedSha256 $dupeFile.Sha -ExpectedSize $dupeFile.Size
    $doc.components += $dupe
    Write-TestJson -Object $doc -Path $fixture.InventoryPath
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T20
  Test-Case -Id 'T20' -Detail 'case-insensitive collision rejection' -Body {
    $root = Join-Path $script:tempRoot 't20'
    $fixture = New-FixtureRoot -Root $root
    $doc = Read-TestJson -Path $fixture.InventoryPath
    # two file components whose install targets differ only by case
    $aFile = New-FixtureFile -Root $root -Relative 'runtime/tools/alpha/tool.txt' -Content 'alpha-fixture'
    $bFile = New-FixtureFile -Root $root -Relative 'runtime/tools/beta/tool.txt' -Content 'beta-fixture'
    $a = New-FixtureComponent -Id 'alpha' -Category 'tool' -SourcePath 'runtime/tools/alpha/tool.txt' -TargetPath '{app}/runtime/Tool.txt' -ArtifactType 'file' -ExpectedSha256 $aFile.Sha -ExpectedSize $aFile.Size
    $b = New-FixtureComponent -Id 'beta' -Category 'tool' -SourcePath 'runtime/tools/beta/tool.txt' -TargetPath '{app}/runtime/tool.TXT' -ArtifactType 'file' -ExpectedSha256 $bFile.Sha -ExpectedSize $bFile.Size
    $doc.components += $a
    $doc.components += $b
    Write-TestJson -Object $doc -Path $fixture.InventoryPath
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T21
  Test-Case -Id 'T21' -Detail 'traversal path rejection' -Body {
    $root = Join-Path $script:tempRoot 't21'
    $fixture = New-FixtureRoot -Root $root
    $doc = Read-TestJson -Path $fixture.InventoryPath
    foreach ($component in $doc.components) {
      if ($component.componentId -eq 'adminer') { $component.payloadMapping.sourcePath = 'home/../runtime' }
    }
    Write-TestJson -Object $doc -Path $fixture.InventoryPath
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T22
  Test-Case -Id 'T22' -Detail 'absolute payload source path rejection' -Body {
    $root = Join-Path $script:tempRoot 't22'
    $fixture = New-FixtureRoot -Root $root
    $doc = Read-TestJson -Path $fixture.InventoryPath
    foreach ($component in $doc.components) {
      if ($component.componentId -eq 'adminer') { $component.payloadMapping.sourcePath = 'C:/Windows/System32' }
    }
    Write-TestJson -Object $doc -Path $fixture.InventoryPath
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T23
  Test-Case -Id 'T23' -Detail 'unexpected staging file rejected' -Body {
    $root = Join-Path $script:tempRoot 't23'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    # stage a partial expected payload plus one undeclared file
    $staging = Join-Path $root 'staging'
    $null = New-FixtureFile -Root $staging -Relative 'runtime/php/php82/php.exe' -Content 'php82-runtime'
    $null = New-FixtureFile -Root $staging -Relative 'runtime/apache/bin/httpd.exe' -Content 'apache-httpd'
    $null = New-FixtureFile -Root $staging -Relative 'stowaway.txt' -Content 'not-in-payload'
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out, '-StagingRoot', $staging)
    return @{ Ok = ($res.Code -eq 1 -and $res.Output -match 'stowaway'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T24
  Test-Case -Id 'T24' -Detail 'private key exclusion' -Body {
    $root = Join-Path $script:tempRoot 't24'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $leak = @($doc.entries | Where-Object { [string]$_.'relativePath' -ilike '*.key' })
    $recorded = @($doc.excludedEntries | Where-Object { [string]$_.'reason' -ieq 'private-key' })
    return @{ Ok = (($res.Code -eq 0) -and ($leak.Count -eq 0) -and ($recorded.Count -ge 1)); Detail = "keyEntries=$($leak.Count) excluded=$($recorded.Count)" }
  }

  # ---------------------------------------------------------------- T25
  Test-Case -Id 'T25' -Detail 'credential file exclusion' -Body {
    $root = Join-Path $script:tempRoot 't25'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $leak = @($doc.entries | Where-Object { [string]$_.'relativePath' -ilike '*auth.json' })
    $recorded = @($doc.excludedEntries | Where-Object { [string]$_.'reason' -ieq 'credential-file' })
    return @{ Ok = (($res.Code -eq 0) -and ($leak.Count -eq 0) -and ($recorded.Count -ge 1)); Detail = "credEntries=$($leak.Count) excluded=$($recorded.Count)" }
  }

  # ---------------------------------------------------------------- T26
  Test-Case -Id 'T26' -Detail 'user project data exclusion' -Body {
    $root = Join-Path $script:tempRoot 't26'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $leak = @($doc.entries | Where-Object { [string]$_.'relativePath' -imatch '/www/' })
    $recorded = @($doc.excludedEntries | Where-Object { [string]$_.'reason' -ieq 'user-data' })
    return @{ Ok = (($res.Code -eq 0) -and ($leak.Count -eq 0) -and ($recorded.Count -ge 1)); Detail = "userDataEntries=$($leak.Count) excluded=$($recorded.Count)" }
  }

  # ---------------------------------------------------------------- T27
  Test-Case -Id 'T27' -Detail 'recovery artifact exclusion' -Body {
    $root = Join-Path $script:tempRoot 't27'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $leak = @($doc.entries | Where-Object { [string]$_.'relativePath' -imatch 'recovery/|\.journal$' })
    $recorded = @($doc.excludedEntries | Where-Object { [string]$_.'reason' -ieq 'recovery-artifact' })
    return @{ Ok = (($res.Code -eq 0) -and ($leak.Count -eq 0) -and ($recorded.Count -ge 1)); Detail = "recoveryEntries=$($leak.Count) excluded=$($recorded.Count)" }
  }

  # ---------------------------------------------------------------- T28
  Test-Case -Id 'T28' -Detail 'invalid schema version rejected' -Body {
    $root = Join-Path $script:tempRoot 't28'
    $fixture = New-FixtureRoot -Root $root
    $doc = Read-TestJson -Path $fixture.InventoryPath
    $doc.schemaVersion = '9.9'
    Write-TestJson -Object $doc -Path $fixture.InventoryPath
    $out = Join-Path $root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 3); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T29
  Test-Case -Id 'T29' -Detail 'release mode refuses non-authoritative fixture root' -Body {
    $root = Join-Path $script:tempRoot 't29'
    $fixture = New-FixtureRoot -Root $root -WithoutFinalArtifact
    $out = Join-Path $root 'out/distribution.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'Generate', '-Mode', 'Release', '-Profile', 'PHP82', '-RootPath', $root, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 3 -and $res.Output -match 'authoritative'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T30
  Test-Case -Id 'T30' -Detail 'incorrect installer filename rejected' -Body {
    $root = Join-Path $script:tempRoot 't30'
    $fixture = New-FixtureRoot -Root $root
    $outputs = New-ChainOutputs -Fixture $fixture
    $wrongName = Join-Path $root 'installer/Output/UniWamp-1.0.0-beta-PHP82-WRONG.exe'
    Copy-Item -LiteralPath $fixture.FinalArtifact.Path -Destination $wrongName -Force
    $out = Join-Path $root 'out/distribution-wrongname.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'Generate', '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root,
      '-BuildInventoryPath', $outputs.Build, '-PayloadManifestPath', $outputs.Payload,
      '-FinalArtifactPath', $wrongName, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T31
  Test-Case -Id 'T31' -Detail 'altered final artifact invalidates record' -Body {
    $root = Join-Path $script:tempRoot 't31'
    $fixture = New-FixtureRoot -Root $root
    $outputs = New-ChainOutputs -Fixture $fixture
    [System.IO.File]::WriteAllText($fixture.FinalArtifact.Path, 'tampered-installer-bytes', (New-Object System.Text.UTF8Encoding($false)))
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $root,
      '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T32
  Test-Case -Id 'T32' -Detail 'modified payload inventory invalidates downstream record' -Body {
    $root = Join-Path $script:tempRoot 't32'
    $fixture = New-FixtureRoot -Root $root
    $outputs = New-ChainOutputs -Fixture $fixture
    $text = [System.IO.File]::ReadAllText($outputs.Payload)
    [System.IO.File]::WriteAllText($outputs.Payload, $text + ' ', (New-Object System.Text.UTF8Encoding($false)))
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $root,
      '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T33
  Test-Case -Id 'T33' -Detail 'modified dependency inventory invalidates downstream record' -Body {
    $root = Join-Path $script:tempRoot 't33'
    $fixture = New-FixtureRoot -Root $root
    $outputs = New-ChainOutputs -Fixture $fixture
    $text = [System.IO.File]::ReadAllText($fixture.InventoryPath)
    [System.IO.File]::WriteAllText($fixture.InventoryPath, $text + ' ', (New-Object System.Text.UTF8Encoding($false)))
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $root,
      '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T34
  Test-Case -Id 'T34' -Detail 'modified build inventory invalidates downstream record' -Body {
    $root = Join-Path $script:tempRoot 't34'
    $fixture = New-FixtureRoot -Root $root
    $outputs = New-ChainOutputs -Fixture $fixture
    $text = [System.IO.File]::ReadAllText($outputs.Build)
    [System.IO.File]::WriteAllText($outputs.Build, $text + ' ', (New-Object System.Text.UTF8Encoding($false)))
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $root,
      '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T35
  Test-Case -Id 'T35' -Detail 'post-signing digest invalidation' -Body {
    $root = Join-Path $script:tempRoot 't35'
    $fixture = New-FixtureRoot -Root $root
    $outputs = New-ChainOutputs -Fixture $fixture
    $doc = Read-TestJson -Path $outputs.Distribution
    $okPrepared = ([string]$doc.finalArtifact.signingStatus -eq 'unsigned' -and [bool]$doc.finalArtifact.present)
    # simulate signing appending bytes to the artifact after record generation
    $existing = [System.IO.File]::ReadAllBytes($fixture.FinalArtifact.Path)
    $signature = [System.Text.Encoding]::ASCII.GetBytes('SIGNATURE')
    $signed = New-Object byte[] ($existing.Length + $signature.Length)
    $existing.CopyTo($signed, 0)
    $signature.CopyTo($signed, $existing.Length)
    [System.IO.File]::WriteAllBytes($fixture.FinalArtifact.Path, $signed)
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $root,
      '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($okPrepared -and $res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T36
  Test-Case -Id 'T36' -Detail 'release mode refuses development-evidence fixture chain' -Body {
    $root = Join-Path $script:tempRoot 't36'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.Development.json'
    $payloadOut = Join-Path $root 'out/payload.Development.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'Development', '-RootPath', $root, '-OutputPath', $buildOut)
    $null = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'Development', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $payloadOut)
    $out = Join-Path $root 'out/distribution.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'Generate', '-Mode', 'Release', '-Profile', 'PHP82', '-RootPath', $root,
      '-BuildInventoryPath', $buildOut, '-PayloadManifestPath', $payloadOut,
      '-FinalArtifactPath', $fixture.FinalArtifact.Path, '-OutputPath', $out)
    $notWritten = -not (Test-Path -LiteralPath $out -PathType Leaf)
    return @{ Ok = ($res.Code -eq 3 -and $notWritten -and $res.Output -match 'authoritative'); Detail = "exit=$($res.Code) notWritten=$notWritten" }
  }

  # ---------------------------------------------------------------- T37
  Test-Case -Id 'T37' -Detail 'release mode refuses synthetic-evidence fixture chain' -Body {
    $root = Join-Path $script:tempRoot 't37'
    $fixture = New-FixtureRoot -Root $root
    $outputs = New-ChainOutputs -Fixture $fixture   # full synthetic chain (test-only evidence)
    $out = Join-Path $root 'out/distribution-release.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'Generate', '-Mode', 'Release', '-Profile', 'PHP82', '-RootPath', $root,
      '-BuildInventoryPath', $outputs.Build, '-PayloadManifestPath', $outputs.Payload,
      '-FinalArtifactPath', $fixture.FinalArtifact.Path, '-OutputPath', $out)
    $notWritten = -not (Test-Path -LiteralPath $out -PathType Leaf)
    return @{ Ok = ($res.Code -eq 3 -and $notWritten -and $res.Output -match 'authoritative'); Detail = "exit=$($res.Code) notWritten=$notWritten" }
  }

  # ---------------------------------------------------------------- T38
  Test-Case -Id 'T38' -Detail 'interrupted generation preserves prior output' -Body {
    $root = Join-Path $script:tempRoot 't38'
    $fixture = New-FixtureRoot -Root $root
    $buildOut = Join-Path $root 'out/build-artifacts.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $buildOut)
    $out = Join-Path $root 'out/payload.json'
    $rGood = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $shaBefore = Get-ManifestSha256File -Path $out
    # break a required dependency source, then regenerate over the same output path
    Remove-Item -LiteralPath (Join-Path $root 'runtime/mariadb') -Recurse -Force
    $rBad = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $shaAfter = Get-ManifestSha256File -Path $out
    return @{ Ok = (($rGood.Code -eq 0) -and ($rBad.Code -eq 2) -and ($shaBefore -eq $shaAfter)); Detail = "good=$($rGood.Code) bad=$($rBad.Code) preserved=$($shaBefore -eq $shaAfter)" }
  }

  # ---------------------------------------------------------------- T39
  Test-Case -Id 'T39' -Detail 'existing tracked manifest preservation' -Body {
    $ok = $true
    $detail = ''
    if (Test-Path -LiteralPath $script:ProductionManifest -PathType Leaf) {
      $sha = Get-ManifestSha256File -Path $script:ProductionManifest
      $ok = ($sha -eq $script:ProductionManifestSha)
      $detail = "sha=$sha"
    }
    else {
      $ok = $false
      $detail = 'tracked manifest missing'
    }
    # generators must refuse to write protected production documents
    $root = Join-Path $script:tempRoot 't39'
    $fixture = New-FixtureRoot -Root $root
    $res = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @(
      '-Mode', 'SyntheticTest', '-RootPath', $root, '-OutputPath', $script:ProductionManifest)
    $refused = ($res.Code -eq 3)
    return @{ Ok = ($ok -and $refused); Detail = "$detail refusedWrite=$refused" }
  }

  # ---------------------------------------------------------------- T40
  Test-Case -Id 'T40' -Detail 'exit-code propagation' -Body {
    $root = Join-Path $script:tempRoot 't40'
    $fixture = New-FixtureRoot -Root $root
    $wrapperPath = Join-Path $script:tempRoot 'br08c2-wrapper.ps1'
    $wrapper = @'
param([string]$Target, [string]$ArgumentsLine)
$ErrorActionPreference = 'Continue'
Invoke-Expression ("& '{0}' {1}" -f $Target, $ArgumentsLine) | Out-Null
exit $LASTEXITCODE
'@
    [System.IO.File]::WriteAllText($wrapperPath, $wrapper, (New-Object System.Text.UTF8Encoding($false)))
    # exit 3: unsupported invocation
    $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -Target $script:ToolPayloadPath -ArgumentsLine '-Mode Bogus' 2>&1
    $code3 = $LASTEXITCODE
    # exit 2: missing input prerequisite
    $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -Target $script:ToolPayloadPath -ArgumentsLine "-Mode SyntheticTest -Profile PHP82 -RootPath '$(Join-Path $script:tempRoot 'does-not-exist')'" 2>&1
    $code2 = $LASTEXITCODE
    # exit 1: integrity failure (duplicate destination fixture, as in T19)
    $dupRoot = Join-Path $root 'dup'
    $dupFixture = New-FixtureRoot -Root $dupRoot
    $dupDoc = Read-TestJson -Path $dupFixture.InventoryPath
    $dupeFile = New-FixtureFile -Root $dupRoot -Relative 'runtime/tools/mailpit/mailpit.exe' -Content 'mailpit-fixture'
    $dupe = New-FixtureComponent -Id 'mailpit' -Category 'tool' -Version '1.30.4' `
      -SourcePath 'runtime/tools/mailpit/mailpit.exe' -TargetPath '{app}/runtime/php/php82/php.exe' `
      -ArtifactType 'file' `
      -ExpectedSha256 $dupeFile.Sha -ExpectedSize $dupeFile.Size
    $dupDoc.components += $dupe
    Write-TestJson -Object $dupDoc -Path $dupFixture.InventoryPath
    $dupBuild = Join-Path $dupRoot 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $dupRoot, '-OutputPath', $dupBuild)
    $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -Target $script:ToolPayloadPath -ArgumentsLine "-Mode SyntheticTest -Profile PHP82 -RootPath '$dupRoot' -BuildInventoryPath '$dupBuild'" 2>&1
    $code1 = $LASTEXITCODE
    return @{ Ok = (($code3 -eq 3) -and ($code2 -eq 2) -and ($code1 -eq 1)); Detail = "exit3=$code3 exit2=$code2 exit1=$code1" }
  }

}
finally {
  if (Test-Path -LiteralPath $script:tempRoot) {
    Remove-Item -LiteralPath $script:tempRoot -Recurse -Force -ErrorAction SilentlyContinue
  }
}

Write-Host ("BR08C2 manifest verification: {0} found, {1} passed, {2} failed" -f $script:Found, $script:Passed, $script:Failed)
if ($script:Failed -gt 0) { exit 1 }
exit 0
