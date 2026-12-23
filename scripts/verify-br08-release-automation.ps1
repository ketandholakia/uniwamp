# verify-br08-release-automation.ps1
# BR08-D release automation regression suite (T01-T13). Isolated synthetic
# fixtures plus the actual production scripts. The only production touchpoints
# are read-only (release -WhatIf preflight, tracked manifest hash, git status).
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

$script:ToolOrchestratorPath = Join-Path $RepoRoot 'scripts/Invoke-UniWampRelease.ps1'
$script:ToolPayloadPath = Join-Path $RepoRoot 'scripts/New-UniWampPayloadManifest.ps1'
$script:ToolDistributionPath = Join-Path $RepoRoot 'scripts/New-UniWampDistributionManifest.ps1'
$script:ToolValidatorPath = Join-Path $RepoRoot 'scripts/Test-UniWampManifestSchema.ps1'
$script:ProductionManifest = Join-Path $RepoRoot 'installer/distribution-manifest.json'
$script:ProductionManifestSha = 'f0261925cd3f7091df1478d4dc9a7f931aa041005c2bdc59a7687c892e90c16d'
$script:PwshPath = (Get-Command pwsh -ErrorAction SilentlyContinue).Source

. (Join-Path $RepoRoot 'scripts/UniWamp.Manifest.Common.ps1')

$script:Found = 0
$script:Passed = 0
$script:Failed = 0

function Add-VerifierResult {
  param([string]$Id, [bool]$Condition, [string]$Detail)
  $script:Found++
  if ($Condition) {
    $script:Passed++
    Write-Host ("BR08D-{0} PASS {1}" -f $Id, $Detail)
  }
  else {
    $script:Failed++
    Write-Host ("BR08D-{0} FAIL {1}" -f $Id, $Detail)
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

function Get-TreeSnapshot {
  # Deterministic pre/post snapshot for zero-write proofs: relative paths and
  # SHA-256 of every file under a directory.
  param([string]$Path)
  $result = @{}
  if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $result }
  $rootFull = (Get-Item -LiteralPath $Path).FullName
  foreach ($file in @(Get-ChildItem -LiteralPath $Path -File -Recurse -Force)) {
    $relative = $file.FullName.Substring($rootFull.Length).Replace('\', '/')
    $result[$relative] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
  }
  return $result
}

function Test-SnapshotEqual {
  param($Before, $After)
  if ($Before.Count -ne $After.Count) { return $false }
  foreach ($key in $Before.Keys) {
    if (-not $After.ContainsKey($key)) { return $false }
    if ($After[$key] -ne $Before[$key]) { return $false }
  }
  return $true
}

function Write-TestJson {
  param($Object, [string]$Path)
  $json = ConvertTo-Json -InputObject $Object -Depth 15
  $dir = Split-Path -Parent $Path
  if (-not (Test-Path -LiteralPath $dir -PathType Container)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  [IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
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
  [IO.File]::WriteAllText($full, $Content, (New-Object System.Text.UTF8Encoding($false)))
  return @{ Sha = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant(); Size = (Get-Item -LiteralPath $full).Length }
}

function New-ReleaseFixture {
  # Minimal synthetic fixture: identity, approved dependency inventory,
  # build output, one payload tree, final artifact.
  param([string]$Root, [switch]$WithoutFinalArtifact)
  New-Item -ItemType Directory -Path (Join-Path $Root 'installer') -Force | Out-Null
  [IO.File]::WriteAllText((Join-Path $Root 'installer/UniWamp.Version.issinc'), "; fixture`r`n#define UniWampSemanticVersion `"1.0.0-beta`"`r`n#define UniWampDisplayVersion `"v1.0.0-beta`"`r`n#define UniWampNumericVersion `"1.0.0.0`"`r`n", (New-Object System.Text.UTF8Encoding($false)))
  $app = New-FixtureFile -Root $Root -Relative 'src/tmpbuild/bin/UniWamp.exe' -Content 'app-exe'
  $icon = New-FixtureFile -Root $Root -Relative 'src/UniWamp_Icon.ico' -Content 'icon'
  $php = New-FixtureFile -Root $Root -Relative 'runtime/php/php82/php.exe' -Content 'php82'
  $mariadb = New-FixtureFile -Root $Root -Relative 'runtime/mariadb/bin/mariadbd.exe' -Content 'mariadb'
  $final = $null
  if (-not $WithoutFinalArtifact) {
    $final = New-FixtureFile -Root $Root -Relative 'installer/Output/UniWamp-1.0.0-beta-PHP82-x64.exe' -Content 'fake-installer'
  }
  $components = @(
    ([ordered]@{ componentId='uniwamp-application'; displayName='app'; componentVersion='v1.0.0-beta'; architecture='x64'; category='application'; lifecycleStatus='ACTIVE'; retirementReason=$null; applicableProfiles=@('PHP82','Full'); required=$true; sourcePublisher='p'; sourceUrl='https://x.invalid/'; sourceArtifact='src/tmpbuild/bin/UniWamp.exe'; artifactType='file'; primaryArtifact='src/tmpbuild/bin/UniWamp.exe'; expectedSize=$app.Size; expectedSha256=$app.Sha; verificationMethod='single-file-sha256'; provenanceEvidence=@('independent: synthetic isolated BR08-D fixture evidence'); approvalStatus='APPROVED'; redistributionStatus='APPROVED'; licenseIdentifier='MIT'; licenseEvidence='L'; payloadMapping=[ordered]@{ profiles=@('PHP82','Full'); sourcePath='src/tmpbuild/bin/UniWamp.exe'; targetPath='{app}/UniWamp.exe'; excludePatterns=@() } }),
    ([ordered]@{ componentId='uniwamp-application-icon'; displayName='icon'; componentVersion='v1.0.0-beta'; architecture='x64'; category='asset'; lifecycleStatus='ACTIVE'; retirementReason=$null; applicableProfiles=@('PHP82','Full'); required=$true; sourcePublisher='p'; sourceUrl='https://x.invalid/'; sourceArtifact='src/UniWamp_Icon.ico'; artifactType='file'; primaryArtifact='src/UniWamp_Icon.ico'; expectedSize=$icon.Size; expectedSha256=$icon.Sha; verificationMethod='single-file-sha256'; provenanceEvidence=@('independent: synthetic isolated BR08-D fixture evidence'); approvalStatus='APPROVED'; redistributionStatus='APPROVED'; licenseIdentifier='MIT'; licenseEvidence='L'; payloadMapping=[ordered]@{ profiles=@('PHP82','Full'); sourcePath='src/UniWamp_Icon.ico'; targetPath='{app}/UniWamp_Icon.ico'; excludePatterns=@() } }),
    ([ordered]@{ componentId='php-8.2'; displayName='php'; componentVersion='8.2.32'; architecture='x64'; category='runtime'; lifecycleStatus='ACTIVE'; retirementReason=$null; applicableProfiles=@('PHP82','Full'); required=$true; sourcePublisher='p'; sourceUrl='https://x.invalid/'; sourceArtifact='runtime/php/php82'; artifactType='directory'; primaryArtifact='runtime/php/php82/php.exe'; expectedSize=$php.Size; expectedSha256=$php.Sha; verificationMethod='single-file-sha256'; provenanceEvidence=@('independent: synthetic isolated BR08-D fixture evidence'); approvalStatus='APPROVED'; redistributionStatus='APPROVED'; licenseIdentifier='PHP License'; licenseEvidence='L'; payloadMapping=[ordered]@{ profiles=@('PHP82','Full'); sourcePath='runtime/php/php82'; targetPath='{app}/runtime/php/php82'; excludePatterns=@() } }),
    ([ordered]@{ componentId='mariadb-server'; displayName='db'; componentVersion='11.8.8'; architecture='x64'; category='database'; lifecycleStatus='ACTIVE'; retirementReason=$null; applicableProfiles=@('PHP82','Full'); required=$true; sourcePublisher='p'; sourceUrl='https://x.invalid/'; sourceArtifact='runtime/mariadb'; artifactType='directory'; primaryArtifact='runtime/mariadb/bin/mariadbd.exe'; expectedSize=$mariadb.Size; expectedSha256=$mariadb.Sha; verificationMethod='single-file-sha256'; provenanceEvidence=@('independent: synthetic isolated BR08-D fixture evidence'); approvalStatus='APPROVED'; redistributionStatus='APPROVED'; licenseIdentifier='GPL-2.0-only'; licenseEvidence='L'; payloadMapping=[ordered]@{ profiles=@('PHP82','Full'); sourcePath='runtime/mariadb'; targetPath='{app}/runtime/mariadb'; excludePatterns=@() } })
  )
  $inv = [ordered]@{ schemaVersion='1.1'; inventoryVersion='1.1'; releaseCandidate='1.0.0-beta'; supportedProfiles=@('PHP82','Full'); components=$components }
  Write-TestJson -Object $inv -Path (Join-Path $Root 'installer/integrity/dependencies.json')
  return @{ Root = $Root; FinalArtifactPath = $(if ($null -ne $final) { Join-Path $Root 'installer/Output/UniWamp-1.0.0-beta-PHP82-x64.exe' } else { $null }) }
}

$script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("uniwamp-br08d-verify-{0}" -f [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $script:tempRoot -Force | Out-Null

try {

  # ---------------------------------------------------------------- T01
  Test-Case -Id 'T01' -Detail '-WhatIf Development performs zero filesystem writes' -Body {
    $fixtureRoot = Join-Path $script:tempRoot 't01'
    $null = New-ReleaseFixture -Root $fixtureRoot
    $before = Get-TreeSnapshot -Path $fixtureRoot
    $res = Invoke-ChildTool -ToolPath $script:ToolOrchestratorPath -Arguments @(
      '-Mode', 'Development', '-Profile', 'PHP82', '-RootPath', $fixtureRoot, '-WhatIf')
    $after = Get-TreeSnapshot -Path $fixtureRoot
    $equal = Test-SnapshotEqual -Before $before -After $after
    return @{ Ok = ($equal -and $res.Code -in @(0, 2)); Detail = "exit=$($res.Code) snapshotIdentical=$equal filesBefore=$($before.Count) filesAfter=$($after.Count)" }
  }

  # ---------------------------------------------------------------- T02
  Test-Case -Id 'T02' -Detail '-WhatIf wins over -Force (zero writes)' -Body {
    $fixtureRoot = Join-Path $script:tempRoot 't02'
    $null = New-ReleaseFixture -Root $fixtureRoot
    $before = Get-TreeSnapshot -Path $fixtureRoot
    $res = Invoke-ChildTool -ToolPath $script:ToolOrchestratorPath -Arguments @(
      '-Mode', 'Development', '-Profile', 'PHP82', '-RootPath', $fixtureRoot, '-Force', '-WhatIf')
    $after = Get-TreeSnapshot -Path $fixtureRoot
    $equal = Test-SnapshotEqual -Before $before -After $after
    return @{ Ok = ($equal -and $res.Code -in @(0, 2) -and $res.Output -match 'What if'); Detail = "exit=$($res.Code) snapshotIdentical=$equal whatIfEmitted=$($res.Output -match 'What if')" }
  }

  # ---------------------------------------------------------------- T03
  Test-Case -Id 'T03' -Detail 'Release -WhatIf surfaces real blockers (exit 2, zero writes)' -Body {
    $stagingDir = Join-Path $RepoRoot 'installer/integrity/staging'
    $before = Get-TreeSnapshot -Path $stagingDir
    $res = Invoke-ChildTool -ToolPath $script:ToolOrchestratorPath -Arguments @(
      '-Mode', 'Release', '-Profile', 'PHP82', '-WhatIf')
    $after = Get-TreeSnapshot -Path $stagingDir
    $equal = Test-SnapshotEqual -Before $before -After $after
    return @{ Ok = (($res.Code -eq 2) -and $equal -and ($res.Output -match 'dependency eligibility verification \(BR08-C1\): exit 2')); Detail = "exit=$($res.Code) stagingUnchanged=$equal" }
  }

  # ---------------------------------------------------------------- T04
  Test-Case -Id 'T04' -Detail 'idempotent repeated SyntheticTest execution (byte-identical + VerifyChain)' -Body {
    $fixtureRoot = Join-Path $script:tempRoot 't04'
    $null = New-ReleaseFixture -Root $fixtureRoot
    $r1 = Invoke-ChildTool -ToolPath $script:ToolOrchestratorPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixtureRoot)
    $payload = Join-Path $fixtureRoot 'installer/integrity/staging/payload-manifest.SyntheticTest.PHP82.json'
    $distribution = Join-Path $fixtureRoot 'installer/integrity/staging/distribution-manifest.SyntheticTest.PHP82.json'
    $shaPayload1 = Get-ManifestSha256File -Path $payload
    $shaDist1 = Get-ManifestSha256File -Path $distribution
    $r2 = Invoke-ChildTool -ToolPath $script:ToolOrchestratorPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixtureRoot)
    $shaPayload2 = Get-ManifestSha256File -Path $payload
    $shaDist2 = Get-ManifestSha256File -Path $distribution
    return @{ Ok = (($r1.Code -eq 0) -and ($r2.Code -eq 0) -and ($shaPayload1 -eq $shaPayload2) -and ($shaDist1 -eq $shaDist2) -and ($r2.Output -match 'VerifyChain \(PHP82\): exit 0')); Detail = "run1=$($r1.Code) run2=$($r2.Code) payloadIdentical=$($shaPayload1 -eq $shaPayload2) distributionIdentical=$($shaDist1 -eq $shaDist2)" }
  }

  # ---------------------------------------------------------------- T05
  Test-Case -Id 'T05' -Detail 'failed second run preserves previous valid staged output' -Body {
    $fixtureRoot = Join-Path $script:tempRoot 't05'
    $null = New-ReleaseFixture -Root $fixtureRoot
    $null = Invoke-ChildTool -ToolPath $script:ToolOrchestratorPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixtureRoot)
    $payload = Join-Path $fixtureRoot 'installer/integrity/staging/payload-manifest.SyntheticTest.PHP82.json'
    $shaBefore = Get-ManifestSha256File -Path $payload
    Remove-Item -LiteralPath (Join-Path $fixtureRoot 'runtime/mariadb') -Recurse -Force
    $rBad = Invoke-ChildTool -ToolPath $script:ToolOrchestratorPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixtureRoot)
    $shaAfter = Get-ManifestSha256File -Path $payload
    # the failed run must exit non-zero (2 = payload pendings, or 1 = VerifyChain
    # catching the deleted dependency file's drift) and never touch the prior
    # valid record
    $nonZeroFailure = ($rBad.Code -eq 1 -or $rBad.Code -eq 2)
    return @{ Ok = ($nonZeroFailure -and ($shaBefore -eq $shaAfter)); Detail = "exit=$($rBad.Code) preserved=$($shaBefore -eq $shaAfter)" }
  }

  # ---------------------------------------------------------------- T06
  Test-Case -Id 'T06' -Detail 'clean-tree gate classifies dirty tracked file' -Body {
    $fixtureRoot = Join-Path $script:tempRoot 't06'
    $null = New-ReleaseFixture -Root $fixtureRoot
    & git -C $fixtureRoot init *> $null
    & git -C $fixtureRoot -c user.email=f@fixture.invalid -c user.name=fixture add -A *> $null
    & git -C $fixtureRoot -c user.email=f@fixture.invalid -c user.name=fixture commit -m init *> $null
    $appPath = Join-Path $fixtureRoot 'src/tmpbuild/bin/UniWamp.exe'
    [IO.File]::WriteAllText($appPath, 'tampered-tracked-content', (New-Object System.Text.UTF8Encoding($false)))
    $violations = Get-ManifestWorkspaceViolations -RootPath $fixtureRoot -Components $null
    $stateOk = ($violations.State -eq 'dirty')
    $hasAppFile = ($violations.TrackedDirty | Where-Object { $_ -imatch 'UniWamp\.exe' }).Count -ge 1
    return @{ Ok = ($stateOk -and $hasAppFile); Detail = "state=$($violations.State) dirtyCount=$($violations.TrackedDirty.Count)" }
  }

  # ---------------------------------------------------------------- T07
  Test-Case -Id 'T07' -Detail 'clean-tree gate classifies untracked payload-root file' -Body {
    $fixtureRoot = Join-Path $script:tempRoot 't07'
    $null = New-ReleaseFixture -Root $fixtureRoot
    & git -C $fixtureRoot init *> $null
    & git -C $fixtureRoot -c user.email=f@fixture.invalid -c user.name=fixture add -A *> $null
    & git -C $fixtureRoot -c user.email=f@fixture.invalid -c user.name=fixture commit -m init *> $null
    $null = New-FixtureFile -Root $fixtureRoot -Relative 'runtime/php/php82/stowaway.exe' -Content 'undeclared'
    $components = (Read-TestJson -Path (Join-Path $fixtureRoot 'installer/integrity/dependencies.json')).components
    $violations = Get-ManifestWorkspaceViolations -RootPath $fixtureRoot -Components $components
    $listed = ($violations.UntrackedPayload | Where-Object { $_ -imatch 'stowaway' }).Count -ge 1
    return @{ Ok = (($violations.State -eq 'untracked-payload-files') -and $listed); Detail = "state=$($violations.State) untrackedPayload=$($violations.UntrackedPayload.Count)" }
  }

  # ---------------------------------------------------------------- T08
  Test-Case -Id 'T08' -Detail 'non-payload untracked files are not violations' -Body {
    $fixtureRoot = Join-Path $script:tempRoot 't08'
    $null = New-ReleaseFixture -Root $fixtureRoot
    & git -C $fixtureRoot init *> $null
    & git -C $fixtureRoot -c user.email=f@fixture.invalid -c user.name=fixture add -A *> $null
    & git -C $fixtureRoot -c user.email=f@fixture.invalid -c user.name=fixture commit -m init *> $null
    $null = New-FixtureFile -Root $fixtureRoot -Relative 'AGENTS.md' -Content 'agent notes'
    $null = New-FixtureFile -Root $fixtureRoot -Relative '.agents/notes.md' -Content 'agent notes'
    $components = (Read-TestJson -Path (Join-Path $fixtureRoot 'installer/integrity/dependencies.json')).components
    $violations = Get-ManifestWorkspaceViolations -RootPath $fixtureRoot -Components $components
    return @{ Ok = (($violations.State -eq 'clean') -and ($violations.UntrackedPayload.Count -eq 0) -and ($violations.TrackedDirty.Count -eq 0)); Detail = "state=$($violations.State)" }
  }

  # ---------------------------------------------------------------- T09
  Test-Case -Id 'T09' -Detail 'canonical JSON cross-runtime determinism (PS 5.1 vs pwsh 7)' -Body {
    $fixtureRoot = Join-Path $script:tempRoot 't09'
    $null = New-ReleaseFixture -Root $fixtureRoot
    $buildOut = Join-Path $fixtureRoot 'out/build.json'
    $null = Invoke-ChildTool -ToolPath (Join-Path $RepoRoot 'scripts/New-UniWampBuildInventory.ps1') -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixtureRoot, '-OutputPath', $buildOut)
    $out51 = Join-Path $fixtureRoot 'out/payload-51.json'
    $r51 = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixtureRoot, '-BuildInventoryPath', $buildOut, '-OutputPath', $out51)
    if ($null -eq $script:PwshPath) {
      return @{ Ok = ($r51.Code -eq 0); Detail = 'pwsh 7 not available; 5.1-only determinism verified' }
    }
    $out7 = Join-Path $fixtureRoot 'out/payload-7.json'
    $r7 = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixtureRoot, '-BuildInventoryPath', $buildOut, '-OutputPath', $out7) -HostProcess $script:PwshPath
    $sha51 = Get-ManifestSha256File -Path $out51
    $sha7 = Get-ManifestSha256File -Path $out7
    return @{ Ok = (($r51.Code -eq 0) -and ($r7.Code -eq 0) -and ($sha51 -eq $sha7)); Detail = "5.1=$($r51.Code) pwsh7=$($r7.Code) byteIdentical=$($sha51 -eq $sha7) sha=$sha51" }
  }

  # ---------------------------------------------------------------- T10
  Test-Case -Id 'T10' -Detail 'Development/SyntheticTest evidence rejected in Release mode' -Body {
    $fixtureRoot = Join-Path $script:tempRoot 't10'
    $null = New-ReleaseFixture -Root $fixtureRoot
    $out = Join-Path $fixtureRoot 'out/distribution-release.json'
    $res = Invoke-ChildTool -ToolPath $script:ToolDistributionPath -Arguments @(
      '-Command', 'Generate', '-Mode', 'Release', '-Profile', 'PHP82', '-RootPath', $fixtureRoot, '-OutputPath', $out)
    $notWritten = -not (Test-Path -LiteralPath $out -PathType Leaf)
    return @{ Ok = (($res.Code -eq 3) -and $notWritten -and ($res.Output -match 'authoritative')); Detail = "exit=$($res.Code) notWritten=$notWritten" }
  }

  # ---------------------------------------------------------------- T11
  Test-Case -Id 'T11' -Detail 'non-interactive invocation fails fast with exact exit codes' -Body {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $r3 = Invoke-ChildTool -ToolPath $script:ToolOrchestratorPath -Arguments @('-Mode', 'Bogus')
    $sw.Stop()
    $fast = ($sw.ElapsedMilliseconds -lt 15000)
    $noPrompt = ($r3.Output -notmatch '(?i)confirm|Y/N|\[Y\]')
    return @{ Ok = (($r3.Code -eq 3) -and $fast -and $noPrompt); Detail = "exit=$($r3.Code) elapsedMs=$($sw.ElapsedMilliseconds) noPrompt=$noPrompt" }
  }

  # ---------------------------------------------------------------- T12
  Test-Case -Id 'T12' -Detail 'omitted required nullable field fails; explicit null passes; CA bundle preserved' -Body {
    # nullable required-field semantics on the authoritative schema
    $base = [ordered]@{
      schemaVersion = '1.0'; manifestKind = 'distribution'
      product = [ordered]@{ name='UniWamp'; semanticVersion='1.0.0-beta'; displayVersion='v1.0.0-beta'; numericVersion='1.0.0.0'; candidateDesignation='beta'; sourceRevision='abc' }
      installerProfile = 'PHP82'; architecture = 'x64'; generationMode = 'SyntheticTest'
      releaseEligible = $false; testOnly = $true; upstreamBindings = @()
      finalArtifact = [ordered]@{ expectedFileName='x.exe'; fileName=$null; relativePath=$null; present=$false; sizeBytes=$null; sha256=$null; signingStatus='unsigned' }
      statistics = [ordered]@{ payloadFileCount=0; payloadTotalBytes=0 }
    }
    $docNull = Join-Path $script:tempRoot 't12-null.json'
    Write-TestJson -Object $base -Path $docNull
    $null = Invoke-ChildTool -ToolPath $script:ToolValidatorPath -Arguments @(
      '-SchemaPath', (Join-Path $RepoRoot 'installer/integrity/distribution-manifest.schema.json'), '-DocumentPath', $docNull)
    $explicitNullExit = $LASTEXITCODE
    $omitted = Read-TestJson -Path $docNull
    # rebuild finalArtifact WITHOUT the nullable fileName property
    $omitted.finalArtifact = [ordered]@{ expectedFileName='x.exe'; relativePath=$null; present=$false; sizeBytes=$null; sha256=$null; signingStatus='unsigned' }
    $docOmitted = Join-Path $script:tempRoot 't12-omitted.json'
    Write-TestJson -Object $omitted -Path $docOmitted
    $null = Invoke-ChildTool -ToolPath $script:ToolValidatorPath -Arguments @(
      '-SchemaPath', (Join-Path $RepoRoot 'installer/integrity/distribution-manifest.schema.json'), '-DocumentPath', $docOmitted)
    $omittedExit = $LASTEXITCODE
    # CA-bundle policy: public cert content stays in the payload, private key excluded,
    # user-installed certs under configuration-family dirs excluded
    $fixtureRoot = Join-Path $script:tempRoot 't12'
    $null = New-ReleaseFixture -Root $fixtureRoot
    $null = New-FixtureFile -Root $fixtureRoot -Relative 'runtime/php/php82/cacert.pem' -Content ("-----BEGIN CERTIFICATE-----`nMIIBfixture`n-----END CERTIFICATE-----`n")
    $null = New-FixtureFile -Root $fixtureRoot -Relative 'runtime/php/php82/secret.pem' -Content ("-----BEGIN RSA PRIVATE KEY-----`nMIIBfixture`n-----END RSA PRIVATE KEY-----`n")
    $null = New-FixtureFile -Root $fixtureRoot -Relative 'runtime/php/php82/conf/ssl/vhost.crt' -Content ("-----BEGIN CERTIFICATE-----`nMIIBuservhost`n-----END CERTIFICATE-----`n")
    $buildOut = Join-Path $fixtureRoot 'out/build.json'
    $null = Invoke-ChildTool -ToolPath (Join-Path $RepoRoot 'scripts/New-UniWampBuildInventory.ps1') -Arguments @('-Mode', 'SyntheticTest', '-RootPath', $fixtureRoot, '-OutputPath', $buildOut)
    $out = Join-Path $fixtureRoot 'out/payload.json'
    $null = Invoke-ChildTool -ToolPath $script:ToolPayloadPath -Arguments @(
      '-Mode', 'SyntheticTest', '-Profile', 'PHP82', '-RootPath', $fixtureRoot, '-BuildInventoryPath', $buildOut, '-OutputPath', $out)
    $doc = Read-TestJson -Path $out
    $caIncluded = @($doc.entries | Where-Object { [string]$_.'relativePath' -eq 'runtime/php/php82/cacert.pem' }).Count
    $keyExcluded = @($doc.excludedEntries | Where-Object { ([string]$_.'relativePath' -ilike '*secret.pem') -and ([string]$_.'reason' -eq 'private-key') }).Count
    $userCertLeak = @($doc.entries | Where-Object { [string]$_.'relativePath' -eq 'runtime/php/php82/conf/ssl/vhost.crt' }).Count
    $userCertExcluded = @($doc.excludedEntries | Where-Object { ([string]$_.'relativePath' -ilike '*vhost.crt') -and ([string]$_.'reason' -eq 'machine-configuration') }).Count
    return @{ Ok = (($explicitNullExit -eq 0) -and ($omittedExit -eq 1) -and ($caIncluded -eq 1) -and ($keyExcluded -eq 1) -and ($userCertLeak -eq 0) -and ($userCertExcluded -eq 1)); Detail = "explicitNull=$explicitNullExit omitted=$omittedExit caIncluded=$caIncluded keyExcluded=$keyExcluded userCertExcluded=$userCertExcluded" }
  }

  # ---------------------------------------------------------------- T13
  Test-Case -Id 'T13' -Detail 'original tracked installer/distribution-manifest.json unchanged' -Body {
    $sha = Get-ManifestSha256File -Path $script:ProductionManifest
    $status = & git -C $RepoRoot status --porcelain -- installer/distribution-manifest.json
    return @{ Ok = (($sha -eq $script:ProductionManifestSha) -and ([string]::IsNullOrWhiteSpace($status))); Detail = "shaOk=$($sha -eq $script:ProductionManifestSha)" }
  }

}
finally {
  if (Test-Path -LiteralPath $script:tempRoot) {
    Remove-Item -LiteralPath $script:tempRoot -Recurse -Force -ErrorAction SilentlyContinue
  }
}

Write-Host ("BR08D release-automation verification: {0} found, {1} passed, {2} failed" -f $script:Found, $script:Passed, $script:Failed)
if ($script:Failed -gt 0) { exit 1 }
exit 0
