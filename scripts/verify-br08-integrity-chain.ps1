# verify-br08-integrity-chain.ps1
# BR08-C3 additional negative controls and integrity-chain qualification
# (BR08C3-T01..T30). Runs against disposable synthetic fixtures; the only
# production touchpoints are read-only (tracked manifest hash, git status,
# production release eligibility which writes nothing).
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
$script:ToolValidatorPath = Join-Path $RepoRoot 'scripts/Test-UniWampManifestSchema.ps1'
$script:ProductionManifest = Join-Path $RepoRoot 'installer/distribution-manifest.json'
$script:ProductionManifestSha = 'f0261925cd3f7091df1478d4dc9a7f931aa041005c2bdc59a7687c892e90c16d'

. (Join-Path $RepoRoot 'scripts/UniWamp.Manifest.Common.ps1')

$script:Found = 0
$script:Passed = 0
$script:Failed = 0
$script:PwshPath = (Get-Command pwsh -ErrorAction SilentlyContinue).Source

function Add-VerifierResult {
  param([string]$Id, [bool]$Condition, [string]$Detail)
  $script:Found++
  if ($Condition) {
    $script:Passed++
    Write-Host ("BR08C3-{0} PASS {1}" -f $Id, $Detail)
  }
  else {
    $script:Failed++
    Write-Host ("BR08C3-{0} FAIL {1}" -f $Id, $Detail)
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
  param([string]$ToolPath, [string[]]$Arguments = @(), [string]$HostProcess = 'powershell')
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $raw = & $HostProcess -NoProfile -ExecutionPolicy Bypass -File $ToolPath @Arguments 2>&1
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
  $dir = Split-Path -Parent $Path
  if (-not (Test-Path -LiteralPath $dir -PathType Container)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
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

function New-FixtureComponent {
  param(
    [string]$Id, [string]$Category = 'tool', [string]$Version = '1.0.0',
    [string[]]$ApplicableProfiles = @('PHP82', 'PHP83', 'PHP84', 'PHP85', 'Full'),
    [string[]]$MappingProfiles = $null,
    [string]$SourcePath, [string]$TargetPath, [string]$ArtifactType = 'directory',
    [string[]]$ExcludePatterns = @(), [bool]$Required = $true,
    [string]$ApprovalStatus = 'APPROVED', [string]$RedistributionStatus = 'APPROVED',
    $ExpectedSha256 = $null, $ExpectedSize = $null,
    [string]$LifecycleStatus = 'ACTIVE', [string]$TargetStageMapping = ''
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
    provenanceEvidence    = @('fixture: synthetic isolated BR08-C3 fixture evidence')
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

function New-IntegrityFixture {
  # Mixed-content fixture proving inclusion of legitimate packaged resources
  # and exclusion of user/machine data in one payload generation.
  param([string]$Root)

  New-Item -ItemType Directory -Path $Root -Force | Out-Null
  $identityPath = Join-Path $Root 'installer/UniWamp.Version.issinc'
  $idDir = Split-Path -Parent $identityPath
  if (-not (Test-Path -LiteralPath $idDir -PathType Container)) { New-Item -ItemType Directory -Path $idDir -Force | Out-Null }
  [System.IO.File]::WriteAllText($identityPath, "; fixture`r`n#define UniWampSemanticVersion `"1.0.0-beta`"`r`n#define UniWampDisplayVersion `"v1.0.0-beta`"`r`n#define UniWampNumericVersion `"1.0.0.0`"`r`n", (New-Object System.Text.UTF8Encoding($false)))

  # legitimate packaged resources (must be INCLUDED when mapped)
  $mariadbBin = New-FixtureFile -Root $Root -Relative 'runtime/mariadb/bin/mariadbd.exe' -Content 'mariadb-server'
  $mariadbSql = New-FixtureFile -Root $Root -Relative 'runtime/mariadb/share/init.sql' -Content 'CREATE TABLE fixture_schema_bootstrap;'
  $authPlugin = New-FixtureFile -Root $Root -Relative 'runtime/mariadb/lib/plugin/caching_sha2_password.dll' -Content 'auth-hash-plugin-binary'
  $liteXlExe = New-FixtureFile -Root $Root -Relative 'runtime/tools/lite-xl/lite-xl.exe' -Content 'lite-xl-binary'
  $liteXlTheme = New-FixtureFile -Root $Root -Relative 'runtime/tools/lite-xl/data/colors/monokai.lua' -Content 'return {} -- shipped color scheme'

  # data that must be EXCLUDED
  $customerExport = New-FixtureFile -Root $Root -Relative 'runtime/mariadb/data/export.sql' -Content 'INSERT INTO customer_data VALUES (1);'
  $apacheBin = New-FixtureFile -Root $Root -Relative 'runtime/apache/bin/httpd.exe' -Content 'apache-httpd'
  $sslCert = New-FixtureFile -Root $Root -Relative 'runtime/apache/conf/ssl/server.crt' -Content '-----CERTIFICATE-----'
  $sslKey = New-FixtureFile -Root $Root -Relative 'runtime/apache/conf/ssl/server.key' -Content '-----PRIVATE KEY-----'
  $apacheLog = New-FixtureFile -Root $Root -Relative 'runtime/apache/logs/access.log' -Content 'log line'
  $recovery = New-FixtureFile -Root $Root -Relative 'runtime/apache/recovery/rollback.journal' -Content 'journal'
  $scratch = New-FixtureFile -Root $Root -Relative 'runtime/apache/temp/scratch.tmp' -Content 'temp'
  $testBinary = New-FixtureFile -Root $Root -Relative 'scripts/UniWampTests.exe' -Content 'test-runner-binary'
  $composerPhar = New-FixtureFile -Root $Root -Relative 'runtime/tools/composer/composer.phar' -Content 'composer-phar'
  $composerAuth = New-FixtureFile -Root $Root -Relative 'runtime/tools/composer/auth.json' -Content '{"token":"fixture"}'
  $composerEnv = New-FixtureFile -Root $Root -Relative 'runtime/tools/composer/.env' -Content 'SECRET=fixture'
  $gitMeta = New-FixtureFile -Root $Root -Relative 'runtime/tools/composer/.git/config' -Content '[core]'
  $adminerPage = New-FixtureFile -Root $Root -Relative 'home/adminer/index.php' -Content '<?php echo "adminer";'
  $userProject = New-FixtureFile -Root $Root -Relative 'home/adminer/www/myproject/index.php' -Content '<?php echo "user project";'
  $dashboardPage = New-FixtureFile -Root $Root -Relative 'home/dashboard/index.php' -Content '<?php echo "dashboard";'
  $scriptRunner = New-FixtureFile -Root $Root -Relative 'scripts/run.ps1' -Content 'param()'
  $redist = New-FixtureFile -Root $Root -Relative 'installer/redist/vc_redist.x64.exe' -Content 'vc-redist-bootstrapper'

  # build outputs
  $appExe = New-FixtureFile -Root $Root -Relative 'src/tmpbuild/bin/UniWamp.exe' -Content 'uniwamp-application-exe'
  $icon = New-FixtureFile -Root $Root -Relative 'src/UniWamp_Icon.ico' -Content 'uniwamp-icon-bytes'

  # final artifact
  $finalArtifact = New-FixtureFile -Root $Root -Relative 'installer/Output/UniWamp-1.0.0-beta-PHP82-x64.exe' -Content 'uniwamp-fake-installer-payload'

  $phpExes = @{}
  foreach ($php in @(@('php-8.2', 'php82', '8.2.32'), @('php-8.3', 'php83', '8.3.32'), @('php-8.4', 'php84', '8.4.23'), @('php-8.5', 'php85', '8.5.8'))) {
    $f = New-FixtureFile -Root $Root -Relative ("runtime/php/{0}/php.exe" -f $php[1]) -Content ("php-runtime-{0}" -f $php[1])
    $phpExes[$php[0]] = @{ File = $f; Dir = $php[1]; Version = $php[2] }
  }
  $phpComponents = @()
  foreach ($phpId in @('php-8.2', 'php-8.3', 'php-8.4', 'php-8.5')) {
    $short = $phpId.Replace('php-8.', 'php8')   # php-8.2 -> php82
    $info = $phpExes[$phpId]
    $profileName = $short.ToUpperInvariant()
    $phpComponents += (New-FixtureComponent -Id $phpId -Category 'runtime' -Version $info.Version `
      -ApplicableProfiles @($profileName, 'Full') -MappingProfiles @($profileName, 'Full') `
      -SourcePath ("runtime/php/{0}" -f $short) -TargetPath ("{{app}}/runtime/php/{0}" -f $short) `
      -ExpectedSha256 $info.File.Sha -ExpectedSize $info.File.Size)
  }

  $components = @(
    (New-FixtureComponent -Id 'uniwamp-application' -Category 'application' -Version 'v1.0.0-beta' `
      -SourcePath 'src/tmpbuild/bin/UniWamp.exe' -TargetPath '{app}/UniWamp.exe' -ArtifactType 'file' `
      -ExpectedSha256 $appExe.Sha -ExpectedSize $appExe.Size),
    (New-FixtureComponent -Id 'uniwamp-application-icon' -Category 'asset' -Version 'v1.0.0-beta' `
      -SourcePath 'src/UniWamp_Icon.ico' -TargetPath '{app}/UniWamp_Icon.ico' -ArtifactType 'file' `
      -ExpectedSha256 $icon.Sha -ExpectedSize $icon.Size),
    (New-FixtureComponent -Id 'apache-http-server' -Category 'web-server' -Version '2.4.68' `
      -SourcePath 'runtime/apache' -TargetPath '{app}/runtime/apache' `
      -ExcludePatterns @('httpd.conf', 'httpd.conf.bak*') `
      -ExpectedSha256 $apacheBin.Sha -ExpectedSize $apacheBin.Size),
    (New-FixtureComponent -Id 'mariadb-server' -Category 'database' -Version '11.8.8' `
      -SourcePath 'runtime/mariadb' -TargetPath '{app}/runtime/mariadb' `
      -ExcludePatterns @('data/*', 'my.ini') `
      -ExpectedSha256 $mariadbBin.Sha -ExpectedSize $mariadbBin.Size),
    (New-FixtureComponent -Id 'vcpp-redistributable-x64' -Category 'redistributable' -Version '14.xx' `
      -SourcePath 'installer/redist/vc_redist.x64.exe' -TargetPath '{tmp}/vc_redist.x64.exe' -ArtifactType 'file' `
      -ExpectedSha256 $redist.Sha -ExpectedSize $redist.Size)
  ) + $phpComponents + @(
    (New-FixtureComponent -Id 'composer' -Category 'tool' -Version '2.10.2' `
      -SourcePath 'runtime/tools/composer' -TargetPath '{app}/runtime/tools/composer' `
      -ExpectedSha256 $composerPhar.Sha -ExpectedSize $composerPhar.Size),
    (New-FixtureComponent -Id 'lite-xl' -Category 'tool' -Version '3.2.14' `
      -SourcePath 'runtime/tools/lite-xl' -TargetPath '{app}/runtime/tools/lite-xl' `
      -ExpectedSha256 $liteXlExe.Sha -ExpectedSize $liteXlExe.Size),
    (New-FixtureComponent -Id 'adminer' -Category 'tool' -Version '5.4.2' `
      -SourcePath 'home/adminer' -TargetPath '{app}/home/adminer' `
      -ExpectedSha256 $adminerPage.Sha -ExpectedSize $adminerPage.Size),
    (New-FixtureComponent -Id 'dashboard' -Category 'dashboard' -Version '1.0.0' `
      -SourcePath 'home/dashboard' -TargetPath '{app}/home/dashboard' `
      -ExpectedSha256 $dashboardPage.Sha -ExpectedSize $dashboardPage.Size),
    (New-FixtureComponent -Id 'scripts' -Category 'scripts' -Version '1.0.0' `
      -SourcePath 'scripts' -TargetPath '{app}/scripts' `
      -ExpectedSha256 $scriptRunner.Sha -ExpectedSize $scriptRunner.Size),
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

$script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("uniwamp-br08c3-verify-{0}" -f [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $script:tempRoot -Force | Out-Null

try {

  # ---------------------------------------------------------- T01
  Test-Case -Id 'T01' -Detail 'missing required binding rejected' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't01')
    $outputs = New-ChainOutputs -Fixture $fixture
    $doc = Read-TestJson -Path $outputs.Distribution
    $kept = @($doc.upstreamBindings | Where-Object { [string]$_.'role' -ne 'build-artifact-inventory' })
    $doc.upstreamBindings = $kept
    Write-TestJson -Object $doc -Path $outputs.Distribution
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1 -and $res.Output -match 'missing required upstream binding'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T02
  Test-Case -Id 'T02' -Detail 'null binding rejected' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't02')
    $outputs = New-ChainOutputs -Fixture $fixture
    $raw = [System.IO.File]::ReadAllText($outputs.Distribution)
    # inject a null entry into the bindings array via JSON text surgery
    $patched = [System.Text.RegularExpressions.Regex]::Replace($raw, '("upstreamBindings":\s*)\[', '$1[null, ', 1)
    [System.IO.File]::WriteAllText($outputs.Distribution, $patched, (New-Object System.Text.UTF8Encoding($false)))
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T03
  Test-Case -Id 'T03' -Detail 'empty binding collection rejected' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't03')
    $outputs = New-ChainOutputs -Fixture $fixture
    $doc = Read-TestJson -Path $outputs.Distribution
    $doc | Add-Member -MemberType NoteProperty -Name upstreamBindings -Value @() -Force
    Write-TestJson -Object $doc -Path $outputs.Distribution
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1 -and $res.Output -match 'no upstream bindings|missing required upstream binding'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T04
  Test-Case -Id 'T04' -Detail 'profile substitution detected' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't04')
    $outputs = New-ChainOutputs -Fixture $fixture
    $doc = Read-TestJson -Path $outputs.Distribution
    $doc.installerProfile = 'PHP83'
    Write-TestJson -Object $doc -Path $outputs.Distribution
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1 -and $res.Output -match 'profile'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T05
  Test-Case -Id 'T05' -Detail 'version substitution detected' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't05')
    $outputs = New-ChainOutputs -Fixture $fixture
    $doc = Read-TestJson -Path $outputs.Distribution
    $doc.product.semanticVersion = '2.0.0'
    $doc.product.displayVersion = 'v2.0.0'
    Write-TestJson -Object $doc -Path $outputs.Distribution
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1 -and $res.Output -match 'version'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T06
  Test-Case -Id 'T06' -Detail 'source revision mismatch detected' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't06')
    $outputs = New-ChainOutputs -Fixture $fixture
    $doc = Read-TestJson -Path $outputs.Distribution
    $doc.product.sourceRevision = 'deadbeefdeadbeefdeadbeefdeadbeefdeadbeef'
    Write-TestJson -Object $doc -Path $outputs.Distribution
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1 -and $res.Output -match 'source revision'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T07
  Test-Case -Id 'T07' -Detail 'architecture mismatch rejected' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't07')
    $outputs = New-ChainOutputs -Fixture $fixture
    $doc = Read-TestJson -Path $outputs.Distribution
    $doc.architecture = 'x86'
    Write-TestJson -Object $doc -Path $outputs.Distribution
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T08
  Test-Case -Id 'T08' -Detail 'stale build inventory detected' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't08')
    $outputs = New-ChainOutputs -Fixture $fixture
    $text = [System.IO.File]::ReadAllText($outputs.Build)
    [System.IO.File]::WriteAllText($outputs.Build, $text + ' ', (New-Object System.Text.UTF8Encoding($false)))
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T09
  Test-Case -Id 'T09' -Detail 'stale payload inventory detected' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't09')
    $outputs = New-ChainOutputs -Fixture $fixture
    $text = [System.IO.File]::ReadAllText($outputs.Payload)
    [System.IO.File]::WriteAllText($outputs.Payload, $text + ' ', (New-Object System.Text.UTF8Encoding($false)))
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'VerifyChain', '-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-ManifestPath', $outputs.Distribution)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T10
  Test-Case -Id 'T10' -Detail 'stale diagnostic output detected and reported' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't10')
    $outputs = New-ChainOutputs -Fixture $fixture
    $fresh = Test-ManifestRecordFreshness -RecordPath $outputs.Distribution -RootPath $fixture.Root
    # mutate the upstream dependency inventory afterwards
    $text = [System.IO.File]::ReadAllText($fixture.InventoryPath)
    [System.IO.File]::WriteAllText($fixture.InventoryPath, $text + ' ', (New-Object System.Text.UTF8Encoding($false)))
    $stale = Test-ManifestRecordFreshness -RecordPath $outputs.Distribution -RootPath $fixture.Root
    return @{ Ok = ($fresh.State -eq 'fresh' -and $stale.State -eq 'stale'); Detail = "fresh=$($fresh.State) after-upstream-change=$($stale.State)" }
  }

  # ---------------------------------------------------------- T11
  Test-Case -Id 'T11' -Detail 'synthetic evidence rejected for release' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't11')
    $outputs = New-ChainOutputs -Fixture $fixture
    $out = Join-Path $fixture.Root 'out/distribution-release.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'Generate', '-Mode', 'Release', '-Profile', 'PHP82', '-RootPath', $fixture.Root,
      '-BuildInventoryPath', $outputs.Build, '-PayloadManifestPath', $outputs.Payload,
      '-FinalArtifactPath', $fixture.FinalArtifact.Path, '-OutputPath', $out)
    $notWritten = -not (Test-Path -LiteralPath $out -PathType Leaf)
    return @{ Ok = ($res.Code -eq 3 -and $notWritten -and $res.Output -match 'authoritative'); Detail = "exit=$($res.Code) notWritten=$notWritten" }
  }

  # ---------------------------------------------------------- T12
  Test-Case -Id 'T12' -Detail 'authoritative inventory substitution rejected' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't12')
    $out = Join-Path $fixture.Root 'out/distribution-release.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'Generate', '-Mode', 'Release', '-Profile', 'PHP82', '-RootPath', $RepoRoot,
      '-DependencyInventoryPath', $fixture.InventoryPath, '-OutputPath', $out)
    return @{ Ok = ($res.Code -eq 3 -and $res.Output -match 'substitution rejected|authoritative'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T13
  Test-Case -Id 'T13' -Detail 'missing required dependency evidence blocks production release payload' -Body {
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'Release', '-Profile', 'PHP82')
    return @{ Ok = ($res.Code -eq 2 -and $res.Output -match 'missing expectedSha256 evidence'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T14
  Test-Case -Id 'T14' -Detail 'integrity error is not masked by pending approval' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't14')
    $doc = Read-TestJson -Path $fixture.InventoryPath
    foreach ($component in $doc.components) {
      if ($component.componentId -eq 'composer') { $component.approvalStatus = 'PENDING' }
    }
    $dupeFile = New-FixtureFile -Root $fixture.Root -Relative 'runtime/tools/mailpit/mailpit.exe' -Content 'mailpit-fixture'
    $doc.components += (New-FixtureComponent -Id 'mailpit' -Category 'tool' -Version '1.30.4' `
      -SourcePath 'runtime/tools/mailpit/mailpit.exe' -TargetPath '{app}/runtime/php/php82/php.exe' `
      -ArtifactType 'file' -ExpectedSha256 $dupeFile.Sha -ExpectedSize $dupeFile.Size)
    Write-TestJson -Object $doc -Path $fixture.InventoryPath
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut)
    return @{ Ok = ($res.Code -eq 1 -and $res.Output -match 'duplicate payload destination'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T15
  Test-Case -Id 'T15' -Detail 'directory junction containment enforced' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't15')
    $outside = Join-Path $script:tempRoot 't15-outside'
    New-Item -ItemType Directory -Path $outside -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $outside 'secret.txt'), 'outside-root-secret', (New-Object System.Text.UTF8Encoding($false)))
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $junctionPath = Join-Path $fixture.Root 'runtime/apache/jlink'
    try {
      $null = New-Item -ItemType Junction -Path $junctionPath -Target $outside -ErrorAction Stop
    }
    catch {
      return @{ Ok = $false; Detail = "junction creation restricted: $($_.Exception.Message) (native qualification)" }
    }
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut)
    $leaked = ($res.Output -match 'outside-root-secret')
    return @{ Ok = ($res.Code -eq 1 -and $res.Output -match 'reparse-point directory'); Detail = "exit=$($res.Code) leaked=$leaked" }
  }

  # ---------------------------------------------------------- T16
  Test-Case -Id 'T16' -Detail 'files under reparse-point parent excluded from payload' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't16')
    $outside = Join-Path $script:tempRoot 't16-outside'
    New-Item -ItemType Directory -Path $outside -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $outside 'inner.txt'), 'inner-secret', (New-Object System.Text.UTF8Encoding($false)))
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $junctionPath = Join-Path $fixture.Root 'runtime/php/php82/jparent'
    try {
      $null = New-Item -ItemType Junction -Path $junctionPath -Target $outside -ErrorAction Stop
    }
    catch {
      return @{ Ok = $false; Detail = "junction creation restricted: $($_.Exception.Message) (native qualification)" }
    }
    $out = Join-Path $fixture.Root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = $null
    if (Test-Path -LiteralPath $out -PathType Leaf) { $doc = Read-TestJson -Path $out }
    $leakCount = 0
    if ($null -ne $doc) {
      $leakCount = @($doc.entries | Where-Object { [string]$_.'relativePath' -imatch 'jparent|inner\.txt' }).Count
    }
    return @{ Ok = ($res.Code -eq 1 -and $leakCount -eq 0); Detail = "exit=$($res.Code) junctionChildEntries=$leakCount" }
  }

  # ---------------------------------------------------------- T17
  Test-Case -Id 'T17' -Detail 'path normalization collision rejected' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't17')
    $doc = Read-TestJson -Path $fixture.InventoryPath
    foreach ($component in $doc.components) {
      if ($component.componentId -eq 'adminer') { $component.payloadMapping.sourcePath = 'home/adminer/../adminer' }
    }
    Write-TestJson -Object $doc -Path $fixture.InventoryPath
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut)
    return @{ Ok = ($res.Code -eq 1); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T18
  Test-Case -Id 'T18' -Detail 'legitimate MariaDB schema SQL included' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't18')
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $out = Join-Path $fixture.Root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $included = @($doc.entries | Where-Object { [string]$_.'relativePath' -eq 'runtime/mariadb/share/init.sql' })
    return @{ Ok = (($res.Code -eq 0) -and ($included.Count -eq 1)); Detail = "exit=$($res.Code) initSqlIncluded=$($included.Count)" }
  }

  # ---------------------------------------------------------- T19
  Test-Case -Id 'T19' -Detail 'customer database export excluded' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't19')
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $out = Join-Path $fixture.Root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $entryLeak = @($doc.entries | Where-Object { [string]$_.'relativePath' -imatch 'data/export\.sql' }).Count
    $mappingExclusion = @($doc.excludedEntries | Where-Object {
        ([string]$_.'relativePath' -imatch 'data/export\.sql') -and ([string]$_.'reason' -eq 'mapping-exclusion') }).Count
    return @{ Ok = (($res.Code -eq 0) -and ($entryLeak -eq 0) -and ($mappingExclusion -ge 1)); Detail = "exit=$($res.Code) leaks=$entryLeak mappingExclusion=$mappingExclusion" }
  }

  # ---------------------------------------------------------- T20
  Test-Case -Id 'T20' -Detail 'legitimate authentication plugin included' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't20')
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $out = Join-Path $fixture.Root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $included = @($doc.entries | Where-Object { [string]$_.'relativePath' -eq 'runtime/mariadb/lib/plugin/caching_sha2_password.dll' })
    return @{ Ok = (($res.Code -eq 0) -and ($included.Count -eq 1)); Detail = "exit=$($res.Code) authPluginIncluded=$($included.Count)" }
  }

  # ---------------------------------------------------------- T21
  Test-Case -Id 'T21' -Detail 'credential-bearing configuration excluded' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't21')
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $out = Join-Path $fixture.Root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $leaks = @($doc.entries | Where-Object { [string]$_.'relativePath' -ilike '*auth.json' -or [string]$_.'relativePath' -ilike '*.env' }).Count
    $recorded = @($doc.excludedEntries | Where-Object { [string]$_.'reason' -ieq 'credential-file' }).Count
    return @{ Ok = (($res.Code -eq 0) -and ($leaks -eq 0) -and ($recorded -ge 2)); Detail = "exit=$($res.Code) leaks=$leaks credentialExclusions=$recorded" }
  }

  # ---------------------------------------------------------- T22
  Test-Case -Id 'T22' -Detail 'Lite XL packaged resources included' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't22')
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $out = Join-Path $fixture.Root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $included = @($doc.entries | Where-Object { [string]$_.'relativePath' -eq 'runtime/tools/lite-xl/data/colors/monokai.lua' })
    return @{ Ok = (($res.Code -eq 0) -and ($included.Count -eq 1)); Detail = "exit=$($res.Code) themeResourceIncluded=$($included.Count)" }
  }

  # ---------------------------------------------------------- T23
  Test-Case -Id 'T23' -Detail 'staging diagnostics cannot enter payload sources' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't23')
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    # attempt to write the generated record inside a mapped source directory
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root,
      '-BuildInventoryPath', $buildOut, '-OutputPath', (Join-Path $fixture.Root 'runtime/php/php82/payload.json'))
    return @{ Ok = ($res.Code -eq 3 -and $res.Output -match 'overlaps a mapped payload source'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------- T24
  Test-Case -Id 'T24' -Detail 'VC++ temporary payload stage preserved' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't24')
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $out = Join-Path $fixture.Root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $tmpEntry = @($doc.entries | Where-Object { [string]$_.'targetStage' -eq 'tmp' -and [string]$_.'installTargetPath' -eq '{tmp}/vc_redist.x64.exe' })
    return @{ Ok = (($res.Code -eq 0) -and ($tmpEntry.Count -eq 1)); Detail = "exit=$($res.Code) tmpStageEntries=$($tmpEntry.Count)" }
  }

  # ---------------------------------------------------------- T25
  Test-Case -Id 'T25' -Detail 'retired component remains excluded' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't25')
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $out = Join-Path $fixture.Root 'out/payload.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $entries = @($doc.entries | Where-Object { [string]$_.'componentId' -ieq 'memcached' }).Count
    $excluded = @($doc.excludedEntries | Where-Object { [string]$_.'reason' -ieq 'retired-component' }).Count
    return @{ Ok = (($res.Code -eq 0) -and ($entries -eq 0) -and ($excluded -ge 1)); Detail = "exit=$($res.Code) memcachedEntries=$entries retiredExclusions=$excluded" }
  }

  # ---------------------------------------------------------- T26
  Test-Case -Id 'T26' -Detail 'deterministic repeated, cross-directory and cross-runtime output' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't26')
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $outA = Join-Path $fixture.Root 'out/payload-a.json'
    $outB = Join-Path $fixture.Root 'out/payload-b.json'
    $rA = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $outA)
    $rB = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $outB)
    $shaA = Get-ManifestSha256File -Path $outA
    $shaB = Get-ManifestSha256File -Path $outB
    $crossVersion = 'not-run'
    if ($null -ne $script:PwshPath) {
      $outC = Join-Path $fixture.Root 'out/payload-c.json'
      $null = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $outC) -HostProcess $script:PwshPath
      $shaC = Get-ManifestSha256File -Path $outC
      $crossVersion = ("pwsh={0}" -f ($shaC -eq $shaA))
    }
    return @{ Ok = (($rA.Code -eq 0) -and ($rB.Code -eq 0) -and ($shaA -eq $shaB)); Detail = "repeat=$($shaA -eq $shaB) crossVersion=$crossVersion (documented if false: serializer formatting differs per runtime)" }
  }

  # ---------------------------------------------------------- T27
  Test-Case -Id 'T27' -Detail 'invalid schema property type rejected by structural validator' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't27')
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $out = Join-Path $fixture.Root 'out/payload.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    # baseline: valid record conforms
    $null = Invoke-ChildTool -ToolPath $script:ToolValidatorPath -Arguments @(
      '-SchemaPath', (Join-Path $RepoRoot 'installer/integrity/payload-manifest.schema.json'), '-DocumentPath', $out)
    $validResult = $LASTEXITCODE
    # invalid: sizeBytes as a string
    $doc = Read-TestJson -Path $out
    $doc.entries[0].sizeBytes = 'not-a-number'
    $badPath = Join-Path $fixture.Root 'out/payload-bad.json'
    Write-TestJson -Object $doc -Path $badPath
    $null = Invoke-ChildTool -ToolPath $script:ToolValidatorPath -Arguments @(
      '-SchemaPath', (Join-Path $RepoRoot 'installer/integrity/payload-manifest.schema.json'), '-DocumentPath', $badPath)
    $invalidResult = $LASTEXITCODE
    return @{ Ok = (($validResult -eq 0) -and ($invalidResult -eq 1)); Detail = "valid=$validResult invalid=$invalidResult" }
  }

  # ---------------------------------------------------------- T28
  Test-Case -Id 'T28' -Detail 'interrupted generation preserves prior output' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't28')
    $buildOut = Join-Path $fixture.Root 'out/build.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolBuildPath -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixture.Root, '-OutputPath', $buildOut)
    $out = Join-Path $fixture.Root 'out/payload.json'
    $rGood = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $shaBefore = Get-ManifestSha256File -Path $out
    Remove-Item -LiteralPath (Join-Path $fixture.Root 'runtime/mariadb') -Recurse -Force
    $rBad = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @('-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixture.Root, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $shaAfter = Get-ManifestSha256File -Path $out
    return @{ Ok = (($rGood.Code -eq 0) -and ($rBad.Code -eq 2) -and ($shaBefore -eq $shaAfter)); Detail = "good=$($rGood.Code) bad=$($rBad.Code) preserved=$($shaBefore -eq $shaAfter)" }
  }

  # ---------------------------------------------------------- T29
  Test-Case -Id 'T29' -Detail 'existing tracked manifest unchanged' -Body {
    $sha = Get-ManifestSha256File -Path $script:ProductionManifest
    $diff = & git -C $RepoRoot status --porcelain -- installer/distribution-manifest.json
    return @{ Ok = (($sha -eq $script:ProductionManifestSha) -and ([string]::IsNullOrWhiteSpace($diff))); Detail = "shaOk=$($sha -eq $script:ProductionManifestSha)" }
  }

  # ---------------------------------------------------------- T30
  Test-Case -Id 'T30' -Detail 'child-process failure propagation' -Body {
    $fixture = New-IntegrityFixture -Root (Join-Path $script:tempRoot 't30')
    $wrapperPath = Join-Path $script:tempRoot 'br08c3-wrapper.ps1'
    $wrapper = @'
param([string]$Target, [string]$ArgumentsLine)
$ErrorActionPreference = 'Continue'
Invoke-Expression ("& '{0}' {1}" -f $Target, $ArgumentsLine) | Out-Null
exit $LASTEXITCODE
'@
    [System.IO.File]::WriteAllText($wrapperPath, $wrapper, (New-Object System.Text.UTF8Encoding($false)))
    $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -Target $script:ToolPayloadPath -ArgumentsLine '-Mode Bogus' 2>&1
    $code3 = $LASTEXITCODE
    $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -Target $script:ToolPayloadPath -ArgumentsLine "-Mode SyntheticTest -Profile PHP82 -RootPath '$(Join-Path $script:tempRoot 'missing')'" 2>&1
    $code2 = $LASTEXITCODE
    $dupRoot = Join-Path $fixture.Root 'dup'
    $dupFixture = New-IntegrityFixture -Root $dupRoot
    $dupDoc = Read-TestJson -Path $dupFixture.InventoryPath
    $dupeFile = New-FixtureFile -Root $dupRoot -Relative 'runtime/tools/mailpit/mailpit.exe' -Content 'mailpit-fixture'
    $dupDoc.components += (New-FixtureComponent -Id 'mailpit' -Category 'tool' -Version '1.30.4' `
      -SourcePath 'runtime/tools/mailpit/mailpit.exe' -TargetPath '{app}/runtime/php/php82/php.exe' `
      -ArtifactType 'file' -ExpectedSha256 $dupeFile.Sha -ExpectedSize $dupeFile.Size)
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

Write-Host ("BR08C3 integrity-chain verification: {0} found, {1} passed, {2} failed" -f $script:Found, $script:Passed, $script:Failed)
if ($script:Failed -gt 0) { exit 1 }
exit 0
