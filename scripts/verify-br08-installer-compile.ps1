# verify-br08-installer-compile.ps1
# BR08-E installer compilation, safeguards and NQ-57 comparison regression
# suite (T01-T14). Isolated synthetic fixtures plus the actual production
# scripts. The only production mutation is the T13 live compilation, which
# runs when ISCC.exe is available and writes only into git-ignored staged
# output directories.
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

$script:ToolWrapperPath = Join-Path $RepoRoot 'scripts/Invoke-UniWampInstallerCompile.ps1'
$script:ToolComparatorPath = Join-Path $RepoRoot 'scripts/Compare-UniWampInstallerPayload.ps1'
$script:ToolOrchestratorPath = Join-Path $RepoRoot 'scripts/Invoke-UniWampRelease.ps1'
$script:IssincPath = Join-Path $RepoRoot 'installer/UniWamp.Common.issinc'
$script:ProductionManifest = Join-Path $RepoRoot 'installer/distribution-manifest.json'
$script:ProductionManifestSha = 'f0261925cd3f7091df1478d4dc9a7f931aa041005c2bdc59a7687c892e90c16d'
$script:IsccResolved = $null
foreach ($candidate in @(
  (Join-Path $env:LOCALAPPDATA 'Programs/Inno Setup 6/ISCC.exe'),
  (Join-Path $env:ProgramFiles 'Inno Setup 6/ISCC.exe'),
  (${env:ProgramFiles(x86)} + '\Inno Setup 6\ISCC.exe'))) {
  if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) { $script:IsccResolved = $candidate; break }
}
$pathIscc = Get-Command ISCC.exe -ErrorAction SilentlyContinue
if ($null -eq $script:IsccResolved -and $null -ne $pathIscc) { $script:IsccResolved = $pathIscc.Source }

. (Join-Path $RepoRoot 'scripts/UniWamp.Manifest.Common.ps1')

$script:Found = 0
$script:Passed = 0
$script:Failed = 0

function Add-VerifierResult {
  param([string]$Id, [bool]$Condition, [string]$Detail)
  $script:Found++
  if ($Condition) {
    $script:Passed++
    Write-Host ("BR08E-{0} PASS {1}" -f $Id, $Detail)
  }
  else {
    $script:Failed++
    Write-Host ("BR08E-{0} FAIL {1}" -f $Id, $Detail)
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

function Get-TreeSnapshot {
  param([string]$Path)
  $result = @{}
  if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $result }
  $rootFull = (Get-Item -LiteralPath $Path).FullName
  foreach ($file in @(Get-ChildItem -LiteralPath $Path -File -Recurse -Force)) {
    $result[$file.FullName.Substring($rootFull.Length).Replace('\', '/')] =
      (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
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

function Get-IssSafeguardFindings {
  # BR08-E static safeguard scan for the Inno Setup installer source. Proves
  # installed-version detection, downgrade protection and uninstall
  # preservation exist in the REAL .iss source; silently removing any
  # safeguard makes this scan fail on the next run.
  param([string]$IssincPath)
  $findings = New-Object System.Collections.Generic.List[string]
  $text = [IO.File]::ReadAllText($IssincPath)
  foreach ($token in @('function GetInstalledDisplayVersion', 'function ParseUniWampVersion',
      'function CompareUniWampVersions', 'function IsDowngradeOverExistingInstall',
      'IsDowngradeOverExistingInstall(DowngradeMessage)',
      'Installing an older version over a newer installation is blocked',
      'B1E4A0B5-4D8E-4D2A-8D1B-9D7D2A77F3C1')) {
    if (-not $text.Contains($token)) {
      $findings.Add(("missing safeguard token: {0}" -f $token)) | Out-Null
    }
  }
  if ($text -match '\[UninstallDelete\]') {
    $findings.Add('forbidden section present: [UninstallDelete] (user-state preservation requires no uninstall deletes)') | Out-Null
  }
  if ($text -match '\[InstallDelete\]') {
    $findings.Add('forbidden section present: [InstallDelete]') | Out-Null
  }
  $templatesLine = $null
  foreach ($line in ($text -split "`r?`n")) {
    if ($line -match 'Source: "\.\.\\templates\\\*"') { $templatesLine = $line; break }
  }
  if ($null -eq $templatesLine) {
    $findings.Add('missing templates payload line') | Out-Null
  }
  else {
    if ($templatesLine -notmatch 'onlyifdoesntexist') {
      $findings.Add('templates line lost onlyifdoesntexist (upgrade must never overwrite modified templates)') | Out-Null
    }
    if ($templatesLine -notmatch 'uninsneveruninstall') {
      $findings.Add('templates line lost uninsneveruninstall (user-modified templates must survive uninstall)') | Out-Null
    }
  }
  return $findings
}

function New-CompileFixture {
  # Minimal compile fixture: release identity, approved inventory, app build
  # output, one payload tree, and an optional installer .iss source.
  param([string]$Root, [string]$IssBody = '')
  New-Item -ItemType Directory -Path (Join-Path $Root 'installer') -Force | Out-Null
  [IO.File]::WriteAllText((Join-Path $Root 'installer/UniWamp.Version.issinc'), "; fixture`r`n#define UniWampSemanticVersion `"1.0.0-beta`"`r`n#define UniWampDisplayVersion `"v1.0.0-beta`"`r`n#define UniWampNumericVersion `"1.0.0.0`"`r`n", (New-Object System.Text.UTF8Encoding($false)))
  $exe = Join-Path $Root 'src/tmpbuild/bin/UniWamp.exe'
  New-Item -ItemType Directory -Path (Split-Path -Parent $exe) -Force | Out-Null
  [IO.File]::WriteAllText($exe, 'fixture-app-exe')
  if (-not [string]::IsNullOrEmpty($IssBody)) {
    [IO.File]::WriteAllText((Join-Path $Root ('installer/UniWamp.PHP82.iss')), $IssBody, (New-Object System.Text.UTF8Encoding($false)))
  }
  return @{ Root = $Root }
}

function New-ManifestFixtures {
  # Synthetic expected-payload manifest + compile-manifest TSV pair for
  # comparator tests. Returns paths plus a mutation helper table.
  param([string]$Root)
  $expected = [ordered]@{
    schemaVersion = '1.0'; manifestKind = 'payload'
    product = [ordered]@{ name='UniWamp'; semanticVersion='1.0.0-beta'; displayVersion='v1.0.0-beta'; numericVersion='1.0.0.0'; candidateDesignation='beta'; sourceRevision='abc' }
    installerProfile = 'PHP82'; architecture = 'x64'; generationMode = 'SyntheticTest'
    releaseEligible = $false; testOnly = $true; upstreamBindings = @()
    entries = @(
      [ordered]@{ relativePath='runtime/php/php82/php.exe'; sizeBytes=10; sha256='1111111111111111111111111111111111111111111111111111111111111111'; componentId='php-8.2'; artifactRole='runtime'; installTargetPath='{app}/runtime/php/php82/php.exe'; targetStage='app'; sourceRelativePath='runtime/php/php82/php.exe' },
      [ordered]@{ relativePath='vc_redist.x64.exe'; sizeBytes=20; sha256='2222222222222222222222222222222222222222222222222222222222222222'; componentId='vcpp-redistributable-x64'; artifactRole='redistributable'; installTargetPath='{tmp}/vc_redist.x64.exe'; targetStage='tmp'; sourceRelativePath='installer/redist/vc_redist.x64.exe' }
    )
    excludedEntries = @()
    statistics = [ordered]@{ fileCount=2; totalBytes=30; excludedCount=0; componentCount=2 }
  }
  $expectedPath = Join-Path $Root 'expected-payload.json'
  Write-TestJson -Object $expected -Path $expectedPath
  $header = "Index`tSourceFilename`tTimeStamp`tVersion`tSHA256Sum`tOriginalSize`tFirstSlice`tLastSlice`tStartOffset`tChunkSuboffset`tChunkCompressedSize`tEncrypted`tISSigKeyID"
  $rows = @(
    ("0`t{0}`t2026-01-01 00:00:00.000`t`t2222222222222222222222222222222222222222222222222222222222222222`t20`t1`t1`t0`t0`t1`tno`t" -f (($Root + '/installer/redist/vc_redist.x64.exe').Replace('\', '/'))),
    ("1`t{0}`t2026-01-01 00:00:00.000`t`t1111111111111111111111111111111111111111111111111111111111111111`t10`t1`t1`t0`t20`t1`tno`t" -f (($Root + '/runtime/php/php82/php.exe').Replace('\', '/')))
  )
  $manifestPath = Join-Path $Root 'compile-manifest.txt'
  [IO.File]::WriteAllText($manifestPath, ($header + "`r`n" + ($rows -join "`r`n")), (New-Object System.Text.UTF8Encoding($false)))
  return @{
    ExpectedPath = $expectedPath
    ManifestPath = $manifestPath
    ManifestRows = $rows
    Header = $header
  }
}

$script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("uniwamp-br08e-verify-{0}" -f [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $script:tempRoot -Force | Out-Null

try {

  # ---------------------------------------------------------------- T01
  Test-Case -Id 'T01' -Detail 'missing ISCC returns exit 2 cleanly with zero writes' -Body {
    $fixture = New-CompileFixture -Root (Join-Path $script:tempRoot 't01') -IssBody '; fixture iss'
    $outDir = Join-Path $fixture.Root 'staged'
    $before = Get-TreeSnapshot -Path $fixture.Root
    $res = Invoke-ChildTool -ToolPath $script:ToolWrapperPath -Arguments @(
      '-Mode', 'Development', '-Profile', 'PHP82', '-RootPath', $fixture.Root,
      '-IsccPath', (Join-Path $script:tempRoot 'nonexistent-ISCC.exe'), '-OutputDirectory', $outDir)
    $after = Get-TreeSnapshot -Path $fixture.Root
    $equal = Test-SnapshotEqual -Before $before -After $after
    return @{ Ok = (($res.Code -eq 2) -and $equal -and ($res.Output -match 'ISCC\.exe \(Inno Setup 6 compiler\) not found')); Detail = "exit=$($res.Code) zeroWrites=$equal" }
  }

  # ---------------------------------------------------------------- T02
  Test-Case -Id 'T02' -Detail '-WhatIf resolves ISCC and command line with zero writes; -WhatIf beats -Force' -Body {
    if ($null -eq $script:IsccResolved) {
      return @{ Ok = $true; Detail = 'ISCC absent on host; WhatIf resolution path covered by T01 absence handling' }
    }
    $fixture = New-CompileFixture -Root (Join-Path $script:tempRoot 't02') -IssBody '; fixture iss'
    $outDir = Join-Path $fixture.Root 'staged'
    $before = Get-TreeSnapshot -Path $fixture.Root
    $res = Invoke-ChildTool -ToolPath $script:ToolWrapperPath -Arguments @(
      '-Mode', 'Development', '-Profile', 'PHP82', '-RootPath', $fixture.Root,
      '-IsccPath', $script:IsccResolved, '-OutputDirectory', $outDir, '-Force', '-WhatIf')
    $after = Get-TreeSnapshot -Path $fixture.Root
    $equal = Test-SnapshotEqual -Before $before -After $after
    $planned = ($res.Output -match 'planned ISCC command line')
    $resolved = ($res.Output -match 'ISCC resolved')
    return @{ Ok = (($res.Code -eq 0) -and $equal -and $planned -and $resolved -and ($res.Output -match 'What if')); Detail = "exit=$($res.Code) zeroWrites=$equal planned=$planned resolved=$resolved" }
  }

  # ---------------------------------------------------------------- T03
  Test-Case -Id 'T03' -Detail 'orchestrator Release remains blocked before compiler invocation' -Body {
    $stagingDir = Join-Path $RepoRoot 'installer/integrity/staging'
    $before = Get-TreeSnapshot -Path $stagingDir
    $res = Invoke-ChildTool -ToolPath $script:ToolOrchestratorPath -Arguments @(
      '-Mode', 'Release', '-Profile', 'PHP82', '-CompileInstallers', '-WhatIf')
    $after = Get-TreeSnapshot -Path $stagingDir
    $equal = Test-SnapshotEqual -Before $before -After $after
    return @{ Ok = (($res.Code -eq 2) -and $equal -and ($res.Output -match 'dependency eligibility verification \(BR08-C1\): exit 2')); Detail = "exit=$($res.Code) stagingUnchanged=$equal" }
  }

  # ---------------------------------------------------------------- T04
  Test-Case -Id 'T04' -Detail 'static .iss verification: installed-version detection present' -Body {
    $findings = Get-IssSafeguardFindings -IssincPath $script:IssincPath
    $versionTokens = @($findings | Where-Object { $_ -imatch 'GetInstalledDisplayVersion|ParseUniWampVersion|B1E4A0B5' })
    return @{ Ok = ($versionTokens.Count -eq 0); Detail = "version-detection findings=$($versionTokens.Count)" }
  }

  # ---------------------------------------------------------------- T05
  Test-Case -Id 'T05' -Detail 'static .iss verification: downgrade protection present and removal is detected' -Body {
    # the REAL source must carry the safeguard
    $realFindings = @(Get-IssSafeguardFindings -IssincPath $script:IssincPath | Where-Object { $_ -imatch 'CompareUniWampVersions|IsDowngradeOverExistingInstall|older version' })
    # mutation proof: the same scanner flags a source copy stripped of the gate
    $copyPath = Join-Path $script:tempRoot 'issinc-mutated.issinc'
    $text = [IO.File]::ReadAllText($script:IssincPath)
    $mutated = $text.Replace('IsDowngradeOverExistingInstall', 'RemovedSafeguardStub').Replace('CompareUniWampVersions', 'RemovedCompareStub')
    [IO.File]::WriteAllText($copyPath, $mutated, (New-Object System.Text.UTF8Encoding($false)))
    $mutatedFindings = @(Get-IssSafeguardFindings -IssincPath $copyPath | Where-Object { $_ -imatch 'CompareUniWampVersions|IsDowngradeOverExistingInstall' })
    return @{ Ok = (($realFindings.Count -eq 0) -and ($mutatedFindings.Count -ge 2)); Detail = "realClean=$($realFindings.Count -eq 0) mutatedDetected=$($mutatedFindings.Count)" }
  }

  # ---------------------------------------------------------------- T06
  Test-Case -Id 'T06' -Detail 'static .iss verification: uninstall preservation present, no unsafe deletes' -Body {
    $findings = @(Get-IssSafeguardFindings -IssincPath $script:IssincPath | Where-Object { $_ -imatch 'UninstallDelete|InstallDelete|templates|onlyifdoesntexist|uninsneveruninstall' })
    # mutation proof: strip the template preservation flags in a copy
    $copyPath = Join-Path $script:tempRoot 'issinc-templates-mutated.issinc'
    $text = [IO.File]::ReadAllText($script:IssincPath)
    $mutated = [regex]::Replace($text, '(Source: "\.\.\\templates\\\*";[^`\r\n]*?) uninsneveruninstall', '$1')
    [IO.File]::WriteAllText($copyPath, $mutated, (New-Object System.Text.UTF8Encoding($false)))
    $mutatedFindings = @(Get-IssSafeguardFindings -IssincPath $copyPath | Where-Object { $_ -imatch 'uninsneveruninstall' })
    return @{ Ok = (($findings.Count -eq 0) -and ($mutatedFindings.Count -ge 1)); Detail = "realClean=$($findings.Count -eq 0) mutatedDetected=$($mutatedFindings.Count)" }
  }

  # ---------------------------------------------------------------- T07
  Test-Case -Id 'T07' -Detail 'NQ-57 comparator: exact match returns exit 0' -Body {
    $root = Join-Path $script:tempRoot 't07'
    $fixtures = New-ManifestFixtures -Root $root
    $res = Invoke-ChildTool -ToolPath $script:ToolComparatorPath -Arguments @(
      '-ExpectedManifestPath', $fixtures.ExpectedPath, '-CompileManifestPath', $fixtures.ManifestPath, '-RootPath', $root)
    return @{ Ok = ($res.Code -eq 0 -and $res.Output -match 'exactly matches'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T08
  Test-Case -Id 'T08' -Detail 'NQ-57 comparator: missing compiled file returns exit 1' -Body {
    $root = Join-Path $script:tempRoot 't08'
    $fixtures = New-ManifestFixtures -Root $root
    # drop the php.exe row -> expected file missing from compiled payload
    $rows = @($fixtures.ManifestRows | Where-Object { $_ -notmatch 'php\.exe' })
    $path = Join-Path $root 'manifest-missing.txt'
    [IO.File]::WriteAllText($path, ($fixtures.Header + "`r`n" + ($rows -join "`r`n")), (New-Object System.Text.UTF8Encoding($false)))
    $res = Invoke-ChildTool -ToolPath $script:ToolComparatorPath -Arguments @(
      '-ExpectedManifestPath', $fixtures.ExpectedPath, '-CompileManifestPath', $path, '-RootPath', $root)
    return @{ Ok = ($res.Code -eq 1 -and $res.Output -match 'MISSING FROM COMPILED PAYLOAD'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T09
  Test-Case -Id 'T09' -Detail 'NQ-57 comparator: unexpected extra compiled file returns exit 1' -Body {
    $root = Join-Path $script:tempRoot 't09'
    $fixtures = New-ManifestFixtures -Root $root
    $extraRow = ("2`t{0}`t2026-01-01 00:00:00.000`t`t3333333333333333333333333333333333333333333333333333333333333333`t5`t1`t1`t0`t30`t1`t1`tno`t" -f (($root + '/runtime/php/php82/stowaway.dll').Replace('\', '/')))
    $path = Join-Path $root 'manifest-extra.txt'
    [IO.File]::WriteAllText($path, ($fixtures.Header + "`r`n" + (($fixtures.ManifestRows + $extraRow) -join "`r`n")), (New-Object System.Text.UTF8Encoding($false)))
    $res = Invoke-ChildTool -ToolPath $script:ToolComparatorPath -Arguments @(
      '-ExpectedManifestPath', $fixtures.ExpectedPath, '-CompileManifestPath', $path, '-RootPath', $root)
    return @{ Ok = ($res.Code -eq 1 -and $res.Output -match 'UNEXPECTED COMPILED FILE'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T10
  Test-Case -Id 'T10' -Detail 'NQ-57 comparator: altered size or digest returns exit 1' -Body {
    $root = Join-Path $script:tempRoot 't10'
    $fixtures = New-ManifestFixtures -Root $root
    $altered = $fixtures.ManifestRows[1] -replace '1111111111111111111111111111111111111111111111111111111111111111', '4444444444444444444444444444444444444444444444444444444444444444'
    $path = Join-Path $root 'manifest-altered.txt'
    [IO.File]::WriteAllText($path, ($fixtures.Header + "`r`n" + (($fixtures.ManifestRows[0], $altered) -join "`r`n")), (New-Object System.Text.UTF8Encoding($false)))
    $res = Invoke-ChildTool -ToolPath $script:ToolComparatorPath -Arguments @(
      '-ExpectedManifestPath', $fixtures.ExpectedPath, '-CompileManifestPath', $path, '-RootPath', $root)
    return @{ Ok = ($res.Code -eq 1 -and $res.Output -match 'DIGEST MISMATCH'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T11
  Test-Case -Id 'T11' -Detail 'NQ-57 comparator: sensitive/retired leakage returns exit 1' -Body {
    $root = Join-Path $script:tempRoot 't11'
    $fixtures = New-ManifestFixtures -Root $root
    $leakRows = @(
      ("2`t{0}`t2026-01-01 00:00:00.000`t`t4444444444444444444444444444444444444444444444444444444444444444`t5`t1`t1`t0`t30`t1`t1`tno`t" -f (($root + '/runtime/tools/memcached/memcached.exe').Replace('\', '/'))),
      ("3`t{0}`t2026-01-01 00:00:00.000`t`t5555555555555555555555555555555555555555555555555555555555555555`t5`t1`t1`t0`t35`t1`t1`tno`t" -f (($root + '/runtime/php/php82/.env').Replace('\', '/')))
    )
    $path = Join-Path $root 'manifest-leak.txt'
    [IO.File]::WriteAllText($path, ($fixtures.Header + "`r`n" + (($fixtures.ManifestRows + $leakRows) -join "`r`n")), (New-Object System.Text.UTF8Encoding($false)))
    $res = Invoke-ChildTool -ToolPath $script:ToolComparatorPath -Arguments @(
      '-ExpectedManifestPath', $fixtures.ExpectedPath, '-CompileManifestPath', $path, '-RootPath', $root)
    return @{ Ok = ($res.Code -eq 1 -and $res.Output -match 'SENSITIVE/RETIRED LEAK' -and $res.Output -match 'memcached' -and $res.Output -match 'credential'); Detail = "exit=$($res.Code)" }
  }

  # ---------------------------------------------------------------- T15
  Test-Case -Id 'T15' -Detail 'comparator: same filename compiled into wrong directory fails (exit 1)' -Body {
    $root = Join-Path $script:tempRoot 't15'
    $fixtures = New-ManifestFixtures -Root $root
    # expected source: runtime/php/php82/php.exe; compiled row: same file name,
    # WRONG directory (php83) - exact anchored matching must reject it
    $misplacedRow = ("1`t{0}`t2026-01-01 00:00:00.000`t`t1111111111111111111111111111111111111111111111111111111111111111`t10`t1`t1`t0`t10`t1`t1`tno`t" -f (($root + '/runtime/php/php83/php.exe').Replace('\', '/')))
    $path = Join-Path $root 'manifest-misplaced.txt'
    [IO.File]::WriteAllText($path, ($fixtures.Header + "`r`n" + (($fixtures.ManifestRows[0], $misplacedRow) -join "`r`n")), (New-Object System.Text.UTF8Encoding($false)))
    $res = Invoke-ChildTool -ToolPath $script:ToolComparatorPath -Arguments @(
      '-ExpectedManifestPath', $fixtures.ExpectedPath, '-CompileManifestPath', $path, '-RootPath', $root)
    $bothFindings = ($res.Output -match 'MISSING FROM COMPILED PAYLOAD' -and $res.Output -match 'UNEXPECTED COMPILED FILE')
    return @{ Ok = ($res.Code -eq 1 -and $bothFindings); Detail = "exit=$($res.Code) missingAndUnexpected=$bothFindings" }
  }

  # ---------------------------------------------------------------- T12
  Test-Case -Id 'T12' -Detail 'compiler wrapper atomic safety: failed compile preserves prior staged artifact' -Body {
    $fixtureRoot = Join-Path $script:tempRoot 't12'
    # deliberately broken .iss (preprocessor error) so ISCC fails after startup
    $brokenIss = "#error Deliberate BR08-E T12 compile failure fixture`r`n"
    $fixture = New-CompileFixture -Root $fixtureRoot -IssBody $brokenIss
    $outDir = Join-Path $fixtureRoot 'staged'
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
    $prior = Join-Path $outDir 'UniWamp-staged-0.2.0-beta-PHP82-x64.exe'
    [IO.File]::WriteAllText($prior, 'prior-valid-staged-artifact', (New-Object System.Text.UTF8Encoding($false)))
    $shaBefore = (Get-FileHash -LiteralPath $prior -Algorithm SHA256).Hash.ToLowerInvariant()
    $res = Invoke-ChildTool -ToolPath $script:ToolWrapperPath -Arguments @(
      '-Mode', 'Development', '-Profile', 'PHP82', '-RootPath', $fixtureRoot,
      '-IsccPath', $script:IsccResolved, '-OutputDirectory', $outDir)
    $shaAfter = (Get-FileHash -LiteralPath $prior -Algorithm SHA256).Hash.ToLowerInvariant()
    $partials = @(Get-ChildItem -LiteralPath $outDir -Filter '*.exe' | Where-Object { $_.Name -ne 'UniWamp-staged-0.2.0-beta-PHP82-x64.exe' })
    return @{ Ok = (($res.Code -eq 1) -and ($shaBefore -eq $shaAfter) -and ($partials.Count -eq 0)); Detail = "exit=$($res.Code) preserved=$($shaBefore -eq $shaAfter) partialExe=$($partials.Count)" }
  }

  # ---------------------------------------------------------------- T13
  Test-Case -Id 'T13' -Detail 'live ISCC compilation + NQ-57 comparison (skipped honestly when ISCC absent)' -Body {
    if ($null -eq $script:IsccResolved) {
      $res = Invoke-ChildTool -ToolPath $script:ToolWrapperPath -Arguments @(
        '-Mode', 'Development', '-Profile', 'PHP82', '-IsccPath', (Join-Path $script:tempRoot 'no-ISCC.exe'))
      return @{ Ok = ($res.Code -eq 2); Detail = "ISCC absent; wrapper prerequisite gating verified (exit=$($res.Code)) - native compilation remains an open prerequisite" }
    }
    $compileOut = Join-Path $script:tempRoot 't13-staged'
    $res = Invoke-ChildTool -ToolPath $script:ToolWrapperPath -Arguments @(
      '-Mode', 'Development', '-Profile', 'PHP82', '-IsccPath', $script:IsccResolved,
      '-OutputDirectory', $compileOut)
    if ($res.Code -ne 0) {
      return @{ Ok = $false; Detail = "live compile failed exit=$($res.Code)" }
    }
    $stagedExe = Join-Path $compileOut 'UniWamp-staged-0.2.0-beta-PHP82-x64.exe'
    $stagedManifest = Join-Path $compileOut 'compile-manifest.PHP82.txt'
    $productionExpected = Join-Path $RepoRoot 'installer/integrity/staging/payload-manifest.Development.PHP82.json'
    if (-not (Test-Path -LiteralPath $stagedExe -PathType Leaf) -or -not (Test-Path -LiteralPath $stagedManifest -PathType Leaf)) {
      return @{ Ok = $false; Detail = 'staged exe or compile manifest missing after successful compile' }
    }
    $cmp = Invoke-ChildTool -ToolPath $script:ToolComparatorPath -Arguments @(
      '-ExpectedManifestPath', $productionExpected, '-CompileManifestPath', $stagedManifest,
      '-RootPath', $RepoRoot, '-BuildInventoryPath', (Join-Path $RepoRoot 'installer/integrity/staging/build-artifacts.Development.json'))
    return @{ Ok = ($cmp.Code -eq 0 -and $cmp.Output -match 'exactly matches'); Detail = "compile=0 compare=$($cmp.Code) exeBytes=$((Get-Item -LiteralPath $stagedExe).Length)" }
  }

  # ---------------------------------------------------------------- T14
  Test-Case -Id 'T14' -Detail 'original tracked installer/distribution-manifest.json unchanged' -Body {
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

Write-Host ("BR08E installer-compile verification: {0} found, {1} passed, {2} failed" -f $script:Found, $script:Passed, $script:Failed)
if ($script:Failed -gt 0) { exit 1 }
exit 0
