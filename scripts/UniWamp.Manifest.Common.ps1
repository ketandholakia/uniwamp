# UniWamp.Manifest.Common.ps1
# BR08-C2 shared library for the staged distribution manifest pipeline.
# Dot-sourced by New-UniWampBuildInventory.ps1, New-UniWampPayloadManifest.ps1,
# New-UniWampDistributionManifest.ps1 and scripts/verify-br08-manifests.ps1.
#
# Exit-code semantics (preserved from BR08-B/BR08-C1):
#   0 = requested validation passed
#   1 = integrity or validation failure
#   2 = approval or prerequisite missing
#   3 = unsupported invocation or schema
#
# Determinism contract: every emitted record is a UTF-8 (no BOM) JSON document
# with stable property ordering, stable ordinal file ordering and no timestamps.

$ErrorActionPreference = 'Stop'

# Names of generation modes.
$script:UniWampManifestModes = @('Development', 'SyntheticTest', 'Release')
# Supported installer profiles (BR08-B established product decision).
$script:UniWampManifestProfiles = @('PHP82', 'PHP83', 'PHP84', 'PHP85', 'Full')
# Profile -> required PHP runtime component id.
$script:UniWampProfilePhpComponent = @{
  'PHP82' = 'php-8.2'
  'PHP83' = 'php-8.3'
  'PHP84' = 'php-8.4'
  'PHP85' = 'php-8.5'
}
# All-zero constant used when git metadata is unavailable (never an absolute path).
$script:UniWampNullSourceRevision = '0000000000000000000000000000000000000000'

# Production documents that generation tooling must never overwrite.
$script:UniWampProtectedRepoPaths = @(
  'installer/distribution-manifest.json',
  'installer/integrity/dependencies.json',
  'installer/integrity/dependencies.schema.json',
  'installer/integrity/build-artifacts.schema.json',
  'installer/integrity/payload-manifest.schema.json',
  'installer/integrity/distribution-manifest.schema.json'
)

function New-ManifestResult {
  return [pscustomobject]@{
    Errors   = New-Object System.Collections.Generic.List[string]
    Pendings = New-Object System.Collections.Generic.List[string]
    Warnings = New-Object System.Collections.Generic.List[string]
  }
}

function Add-ManifestError {
  param($Result, [string]$Message)
  $Result.Errors.Add($Message) | Out-Null
}

function Add-ManifestPending {
  param($Result, [string]$Message)
  $Result.Pendings.Add($Message) | Out-Null
}

function Add-ManifestWarning {
  param($Result, [string]$Message)
  $Result.Warnings.Add($Message) | Out-Null
}

function Get-ManifestExitCode {
  param($Result)
  if ($null -eq $Result) { return 1 }
  if ($Result.Errors.Count -gt 0) { return 1 }
  if ($Result.Pendings.Count -gt 0) { return 2 }
  return 0
}

function Write-ManifestResult {
  param($Result, [string]$Label)
  foreach ($e in $Result.Errors) { Write-Host "ERROR: $e" }
  foreach ($p in $Result.Pendings) { Write-Host "PENDING: $p" }
  foreach ($w in $Result.Warnings) { Write-Host "WARNING: $w" }
  Write-Host ("{0}: {1} error(s), {2} pending, {3} warning(s)" -f $Label, $Result.Errors.Count, $Result.Pendings.Count, $Result.Warnings.Count)
}

function Resolve-ManifestProfileName {
  param([string]$ProfileName)
  if ([string]::IsNullOrWhiteSpace($ProfileName)) { return $null }
  foreach ($known in $script:UniWampManifestProfiles) {
    if ($known -ieq $ProfileName) { return $known }
  }
  return $null
}

function Test-ManifestModeName {
  param([string]$Mode)
  foreach ($known in $script:UniWampManifestModes) {
    if ($known -ieq $Mode) { return $true }
  }
  return $false
}

function Resolve-ManifestModeName {
  param([string]$Mode)
  foreach ($known in $script:UniWampManifestModes) {
    if ($known -ieq $Mode) { return $known }
  }
  return $null
}

function Get-ManifestFullPath {
  # Root-independent, anchored full path resolution without requiring existence.
  param([string]$Path)
  $full = [System.IO.Path]::GetFullPath($Path)
  return $full
}

function Get-ManifestAuthoritativeRoot {
  # The repository that physically hosts this library — the only root from
  # which Release-mode generation may run. Derived from $PSCommandPath so a
  # caller-supplied -RootPath can never redirect the production anchor.
  $libDir = Split-Path -Parent $PSCommandPath
  return (Get-ManifestFullPath -Path (Split-Path -Parent $libDir))
}

function Test-ManifestIsAuthoritativeRoot {
  param([string]$RootPath)
  $candidate = Get-ManifestFullPath -Path $RootPath
  $authoritative = Get-ManifestAuthoritativeRoot
  return $candidate.Equals($authoritative, [System.StringComparison]::OrdinalIgnoreCase)
}

function Test-ManifestPathUnderRoot {
  # True only when the path resolves strictly inside RootPath by real path
  # containment (separator-terminated comparison), not lexical prefix alone.
  param([string]$Path, [string]$RootPath)
  return ($null -ne (Get-ManifestRelativeUnderRoot -FullPath $Path -RootPath $RootPath))
}

function Test-ManifestOutputOverlap {
  # Returns the violating component source path when an output target would
  # land inside (or on) a mapped payload source directory or file — generated
  # records must never become payload inputs on a later run.
  # NOTE: $Components is iterated directly (never via @()): this PowerShell
  # environment throws 'Argument types do not match' when the array
  # subexpression operator pipelines a List[object].
  param([string]$OutputPath, [string]$RootPath, $Components)
  $outputFull = Get-ManifestFullPath -Path $OutputPath
  $ds = [System.IO.Path]::DirectorySeparatorChar
  if ($null -eq $Components) { return $null }
  foreach ($component in $Components) {
    if ($null -eq $component) { continue }
    $sourcePath = [string](Get-ManifestProperty $component 'payloadMapping.sourcePath')
    $safeSource = Test-ManifestSafeRelativePath -Path $sourcePath
    if ($null -eq $safeSource) { continue }
    $sourceFull = Get-ManifestFullPath -Path (Join-Path $RootPath ($safeSource.Replace('/', $ds)))
    if (-not $sourceFull.EndsWith($ds)) { $sourceFull += $ds }
    if ($outputFull.StartsWith($sourceFull, [System.StringComparison]::OrdinalIgnoreCase)) {
      return $safeSource
    }
  }
  return $null
}

function Test-ManifestRecordFreshness {
  # Classifies a staged record against its bound upstream documents:
  #   fresh   - every upstream binding recomputes to the recorded SHA
  #   stale   - at least one upstream document changed after generation
  #   broken  - record unreadable/unsupported or a bound file is missing
  # Stale diagnostic outputs are reported, never silently presented as current.
  param([Parameter(Mandatory = $true)][string]$RecordPath, [Parameter(Mandatory = $true)][string]$RootPath)
  if (-not (Test-Path -LiteralPath $RecordPath -PathType Leaf)) {
    return @{ State = 'broken'; Details = @('record not found') }
  }
  $loaded = Read-ManifestJsonDocument -Path $RecordPath
  if ($null -eq $loaded.Document) {
    return @{ State = 'broken'; Details = @('record is not valid JSON') }
  }
  $classification = Test-ManifestDocumentBasics -Document $loaded.Document -ExpectedKind '' `
    -AllowedSchemaVersions @('1.0') -Label 'freshness'
  $kind = [string](Get-ManifestProperty $loaded.Document 'manifestKind')
  if ($null -eq (Get-ManifestProperty $loaded.Document 'schemaVersion') -or `
      ([string](Get-ManifestProperty $loaded.Document 'schemaVersion')) -notin @('1.0')) {
    return @{ State = 'broken'; Details = @('unsupported schemaVersion') }
  }
  if ($kind -notin @('build-artifacts', 'payload', 'distribution')) {
    return @{ State = 'broken'; Details = @("unknown manifestKind '$kind'") }
  }
  $details = New-Object System.Collections.Generic.List[string]
  $bindings = Get-ManifestProperty $loaded.Document 'upstreamBindings'
  if ($null -eq $bindings -or @($bindings).Count -eq 0) {
    # a build artifact inventory legitimately binds only the dependency
    # inventory; an empty collection on a payload/distribution record is stale
    if ($kind -ne 'build-artifacts') {
      return @{ State = 'broken'; Details = @('no upstream bindings recorded') }
    }
  }
  foreach ($binding in @($bindings)) {
    $role = [string](Get-ManifestProperty $binding 'role')
    $relative = [string](Get-ManifestProperty $binding 'relativePath')
    $recorded = [string](Get-ManifestProperty $binding 'sha256')
    $safe = Test-ManifestSafeRelativePath -Path $relative
    if ($null -eq $safe) {
      $details.Add("unsafe binding path '$relative'") | Out-Null
      continue
    }
    $full = Join-Path $RootPath ($safe.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
      $details.Add("$role upstream missing: $safe") | Out-Null
      continue
    }
    $actual = Get-ManifestSha256File -Path $full
    if ($actual -ne $recorded) {
      $details.Add("$role upstream changed since generation: $safe") | Out-Null
    }
  }
  if ($details.Count -gt 0) {
    return @{ State = 'stale'; Details = $details }
  }
  return @{ State = 'fresh'; Details = $details }
}

function Get-ManifestRelativeUnderRoot {
  # Normalized repo/fixture-relative path of a file under RootPath, or $null
  # when the file is outside RootPath or the relative path is unsafe. The root
  # is separator-terminated before comparison so sibling directories with the
  # same prefix cannot match and the result never carries a leading separator.
  param([Parameter(Mandatory = $true)][string]$FullPath, [Parameter(Mandatory = $true)][string]$RootPath)
  $full = [System.IO.Path]::GetFullPath($FullPath)
  $root = [System.IO.Path]::GetFullPath($RootPath)
  if (-not $root.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
    $root += [System.IO.Path]::DirectorySeparatorChar
  }
  if (-not $full.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) { return $null }
  $relative = $full.Substring($root.Length).Replace('\', '/')
  return (Test-ManifestSafeRelativePath -Path $relative)
}

function Read-ManifestJsonDocument {
  # Returns @{ Document = <object or $null>; ParseError = <string or $null> }.
  param([Parameter(Mandatory = $true)][string]$Path)
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
    return @{ Document = $null; ParseError = 'file not found' }
  }
  try {
    $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    $doc = ConvertFrom-Json -InputObject $raw
    return @{ Document = $doc; ParseError = $null }
  }
  catch {
    return @{ Document = $null; ParseError = $_.Exception.Message }
  }
}

function ConvertTo-ManifestJson {
  # BR08-D canonical JSON serialization. Replaces ConvertTo-Json, whose
  # formatting differs between Windows PowerShell 5.1 and pwsh 7 (documented
  # in BR08-C3): this writer produces byte-identical canonical JSON on both
  # runtimes. Format: 2-space indent, LF line endings, '"key": value',
  # deterministic property order (insertion order for ordered dictionaries
  # and PSCustomObject members; ordinal key sort for unordered hashtables),
  # integers via invariant culture, lowercase booleans, explicit nulls
  # (always emitted), control characters escaped as \u00xx.
  param($Object)
  $builder = New-Object System.Text.StringBuilder
  $null = Add-ManifestJsonNode -Builder $builder -Node $Object -Indent ''
  $null = $builder.Append("`n")
  return $builder.ToString()
}

function Add-ManifestJsonNode {
  param([System.Text.StringBuilder]$Builder, $Node, [string]$Indent)
  $childIndent = ($Indent + '  ')
  if ($null -eq $Node) {
    $null = $Builder.Append('null')
    return $Builder
  }
  if ($Node -is [bool]) {
    $null = $Builder.Append($(if ($Node) { 'true' } else { 'false' }))
    return $Builder
  }
  if ($Node -is [int] -or $Node -is [long] -or $Node -is [Int64] -or $Node -is [Int32]) {
    $null = $Builder.Append([Convert]::ToString([long]$Node, [System.Globalization.CultureInfo]::InvariantCulture))
    return $Builder
  }
  if ($Node -is [double] -or $Node -is [single] -or $Node -is [decimal]) {
    throw ("canonical JSON serializer: non-integer numeric value is not canonical-serializable: {0}" -f $Node)
  }
  if ($Node -is [string]) {
    $null = $Builder.Append((ConvertTo-ManifestJsonString -Value $Node))
    return $Builder
  }
  if ($Node -is [System.Collections.IDictionary]) {
    # ordered dictionaries keep insertion order; unordered hashtables are
    # ordinal-sorted so both shapes serialize deterministically
    $keys = New-Object System.Collections.Generic.List[string]
    foreach ($key in $Node.Keys) { $keys.Add([string]$key) }
    $isOrdered = ($Node -is [System.Collections.Specialized.OrderedDictionary])
    if (-not $isOrdered) { $keys.Sort([System.StringComparer]::Ordinal) }
    if ($keys.Count -eq 0) { $null = $Builder.Append('{}'); return $Builder }
    $null = $Builder.Append("{`n")
    $first = $true
    foreach ($key in $keys) {
      if (-not $first) { $null = $Builder.Append(",`n") }
      $first = $false
      $null = $Builder.Append($childIndent)
      $null = $Builder.Append((ConvertTo-ManifestJsonString -Value $key))
      $null = $Builder.Append(': ')
      $null = Add-ManifestJsonNode -Builder $Builder -Node $Node[$key] -Indent $childIndent
    }
    $null = $Builder.Append("`n").Append($Indent).Append('}')
    return $Builder
  }
  # enumerable collections BEFORE the PSCustomObject branch: on this PowerShell
  # build every object matches `-is [pscustomobject]` (PSObject adaptation),
  # so a List[object] would otherwise be serialized through its adapted
  # properties (Count/Capacity/SyncRoot) instead of its elements.
  if ($Node -is [System.Collections.IEnumerable] -and -not ($Node -is [string])) {
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($item in $Node) { $items.Add($item) }
    if ($items.Count -eq 0) { $null = $Builder.Append('[]'); return $Builder }
    $null = $Builder.Append("[`n")
    $first = $true
    foreach ($item in $items) {
      if (-not $first) { $null = $Builder.Append(",`n") }
      $first = $false
      $null = $Builder.Append($childIndent)
      $null = Add-ManifestJsonNode -Builder $Builder -Node $item -Indent $childIndent
    }
    $null = $Builder.Append("`n").Append($Indent).Append(']')
    return $Builder
  }
  if ($Node -is [System.Management.Automation.PSCustomObject]) {
    if ($null -eq $Node.PSObject.Properties -or @($Node.PSObject.Properties).Count -eq 0) {
      $null = $Builder.Append('{}'); return $Builder
    }
    $null = $Builder.Append("{`n")
    $first = $true
    foreach ($p in $Node.PSObject.Properties) {
      if (-not $first) { $null = $Builder.Append(",`n") }
      $first = $false
      $null = $Builder.Append($childIndent)
      $null = $Builder.Append((ConvertTo-ManifestJsonString -Value $p.Name))
      $null = $Builder.Append(': ')
      $null = Add-ManifestJsonNode -Builder $Builder -Node $p.Value -Indent $childIndent
    }
    $null = $Builder.Append("`n").Append($Indent).Append('}')
    return $Builder
  }
  throw ("canonical JSON serializer: unsupported value type '{0}'" -f $Node.GetType().FullName)
}

function ConvertTo-ManifestJsonString {
  # JSON string literal with deterministic escaping: '"', '\' and control
  # characters escaped; all other characters emitted literally (UTF-8).
  param([string]$Value)
  $sb = New-Object System.Text.StringBuilder
  $null = $sb.Append('"')
  foreach ($ch in $Value.ToCharArray()) {
    switch ($ch) {
      '"' { $null = $sb.Append('\"') }
      '\' { $null = $sb.Append('\\') }
      "`b" { $null = $sb.Append('\b') }
      "`f" { $null = $sb.Append('\f') }
      "`n" { $null = $sb.Append('\n') }
      "`r" { $null = $sb.Append('\r') }
      "`t" { $null = $sb.Append('\t') }
      default {
        if ([int]$ch -lt 0x20) {
          $null = $sb.Append(('\u{0:x4}' -f [int]$ch))
        }
        else {
          $null = $sb.Append($ch)
        }
      }
    }
  }
  $null = $sb.Append('"')
  return $sb.ToString()
}

function Write-ManifestJsonFile {
  # Writes UTF-8 without BOM atomically: serialize fully in memory, write to a
  # disposable temp file in the target directory, then Replace (existing
  # target preserved on failure) or Move (new target). A failed or interrupted
  # write never corrupts or removes a previously valid record.
  param($Object, [Parameter(Mandatory = $true)][string]$Path, [string]$RepoRoot)
  $protected = Test-ManifestProtectedOutputPath -OutputPath $Path -RepoRoot $RepoRoot
  if ($null -ne $protected) {
    throw "Refusing to overwrite protected production document: $protected"
  }
  $json = ConvertTo-ManifestJson -Object $Object
  $dir = Split-Path -Parent $Path
  if (-not [string]::IsNullOrEmpty($dir) -and -not (Test-Path -LiteralPath $dir -PathType Container)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
  }
  $tempPath = Join-Path $dir ('.' + (Split-Path -Leaf $Path) + '.tmp-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
  try {
    [System.IO.File]::WriteAllText($tempPath, $json, (New-Object System.Text.UTF8Encoding($false)))
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
      [System.IO.File]::Replace($tempPath, $Path, $null)
    }
    else {
      [System.IO.File]::Move($tempPath, $Path)
    }
  }
  catch {
    if (Test-Path -LiteralPath $tempPath -PathType Leaf) {
      Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
    }
    throw
  }
}

function Test-ManifestProtectedOutputPath {
  # Refuse writing production integrity documents or the tracked legacy
  # manifest. Protection is anchored to the REAL repository that hosts this
  # library (never to a caller-supplied or fixture root): synthetic fixtures
  # must not be able to reach production documents by path manipulation.
  param([string]$OutputPath, [string]$RepoRoot)
  $candidate = Get-ManifestFullPath -Path $OutputPath
  # Anchor 1: the repository that physically contains this library.
  $anchors = New-Object System.Collections.Generic.List[string]
  try {
    $scriptDir = Split-Path -Parent $PSCommandPath
    if (-not [string]::IsNullOrWhiteSpace($scriptDir)) {
      $anchors.Add((Get-ManifestFullPath -Path (Split-Path -Parent $scriptDir)))
    }
  }
  catch {
    # library location unknown; caller anchor still applies below
  }
  # Anchor 2: the caller-supplied repository root (belt and braces).
  if (-not [string]::IsNullOrWhiteSpace($RepoRoot)) {
    $anchors.Add((Get-ManifestFullPath -Path $RepoRoot))
  }
  foreach ($anchor in $anchors) {
    foreach ($relative in $script:UniWampProtectedRepoPaths) {
      $protected = Join-Path $anchor ($relative.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
      if ([string]::Equals($candidate, (Get-ManifestFullPath -Path $protected), [System.StringComparison]::OrdinalIgnoreCase)) {
        return $relative
      }
    }
  }
  return $null
}

function Write-ManifestJsonFile {
  # Writes UTF-8 without BOM after all validation; failures before this point
  # never touch prior output (BR08-C2 T38 preservation contract).
  param($Object, [Parameter(Mandatory = $true)][string]$Path, [string]$RepoRoot)
  $protected = Test-ManifestProtectedOutputPath -OutputPath $Path -RepoRoot $RepoRoot
  if ($null -ne $protected) {
    throw "Refusing to overwrite protected production document: $protected"
  }
  $json = ConvertTo-ManifestJson -Object $Object
  $dir = Split-Path -Parent $Path
  if (-not [string]::IsNullOrEmpty($dir) -and -not (Test-Path -LiteralPath $dir -PathType Container)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
  }
  [System.IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Get-ManifestSha256File {
  param([Parameter(Mandatory = $true)][string]$Path)
  $hash = Get-FileHash -LiteralPath $Path -Algorithm SHA256
  return $hash.Hash.ToLowerInvariant()
}

function Get-ManifestSha256DirectoryTree {
  # Directory-tree digest, method 'directory-tree-sha256' (same construction as
  # installer/GenerateDistributionManifest.ps1): sorted "relative<TAB>sha256"
  # lines joined with LF, UTF-8 encoded, SHA-256 over the text.
  param([Parameter(Mandatory = $true)][string]$Path)
  if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
    throw "Directory not found: $Path"
  }
  $root = (Get-Item -LiteralPath $Path).FullName
  if (-not $root.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
    $root += [System.IO.Path]::DirectorySeparatorChar
  }
  $lines = New-Object System.Collections.Generic.List[string]
  $files = Get-ChildItem -LiteralPath $Path -File -Recurse | Sort-Object FullName
  foreach ($file in $files) {
    $relative = $file.FullName.Substring($root.Length).Replace([System.IO.Path]::DirectorySeparatorChar, '/')
    $fileHash = Get-ManifestSha256File -Path $file.FullName
    $lines.Add("$relative`t$fileHash")
  }
  $text = $lines -join "`n"
  return (Get-ManifestSha256BytesUtf8 -Text $text)
}

function Get-ManifestSha256BytesUtf8 {
  param([Parameter(Mandatory = $true)][string]$Text)
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    $digest = $sha.ComputeHash($bytes)
    return ([System.BitConverter]::ToString($digest) -replace '-', '').ToLowerInvariant()
  }
  finally {
    $sha.Dispose()
  }
}

function Test-ManifestSafeRelativePath {
  # Returns the normalized forward-slash relative path, or $null when unsafe.
  # Rejects: empty, absolute (drive/UNC/leading slash), drive-relative,
  # '..' segments, trailing separators, NTFS alternate data stream syntax
  # (':' anywhere, via the invalid-character check), Windows-invalid
  # filename characters, reserved device filenames (with or without an
  # extension) and trailing dots/spaces (Windows strips them, enabling
  # collision and extension-spoofing attacks).
  param([string]$Path)
  if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
  $normalized = $Path.Replace('\', '/').Trim()
  if ($normalized -match '^[A-Za-z]:' ) { return $null }
  if ($normalized.StartsWith('//') -or $normalized.StartsWith('\\')) { return $null }
  if ($normalized.StartsWith('/')) { return $null }
  if ($normalized.EndsWith('/')) { return $null }
  $reserved = @('con', 'prn', 'aux', 'nul',
    'com1', 'com2', 'com3', 'com4', 'com5', 'com6', 'com7', 'com8', 'com9',
    'lpt1', 'lpt2', 'lpt3', 'lpt4', 'lpt5', 'lpt6', 'lpt7', 'lpt8', 'lpt9')
  $segments = $normalized.Split('/')
  foreach ($segment in $segments) {
    if ([string]::IsNullOrWhiteSpace($segment)) { return $null }
    if ($segment -eq '.' -or $segment -eq '..') { return $null }
    if ($segment -match '[<>:"|?*]') { return $null }
    if ($segment -cmatch '[.\s]$') { return $null }
    $baseName = $segment
    $dot = $baseName.IndexOf('.')
    if ($dot -ge 0) { $baseName = $baseName.Substring(0, $dot) }
    foreach ($device in $reserved) {
      if ($baseName -ieq $device) { return $null }
    }
  }
  return $normalized
}

function Test-ManifestPathExcludedByPattern {
  # Wildcard exclusion test relative to a component source root (Windows
  # case-insensitive), mirroring Inno Setup's pattern semantics closely enough
  # for payload derivation: pattern 'data/*' also excludes 'data/x/y'.
  param([string]$RelativePath, [string[]]$Patterns)
  if ($null -eq $Patterns -or $Patterns.Count -eq 0) { return $false }
  foreach ($pattern in $Patterns) {
    if ([string]::IsNullOrWhiteSpace($pattern)) { continue }
    $p = $pattern.Replace('\', '/')
    if ($RelativePath -ilike $p) { return $true }
    if ($p.EndsWith('/*') -and ($RelativePath -ilike ($p.Substring(0, $p.Length - 1) + '*'))) { return $true }
  }
  return $false
}

function Get-ManifestPemContentClass {
  # Content classification for PEM/CRT/CER/CSR payload candidates (BR08-D
  # CA-bundle finding). Reads the first 4096 bytes and searches for PEM
  # section headers:
  #   'PRIVATE KEY'         -> 'private-key'
  #   'CERTIFICATE REQUEST' -> 'certificate-request'
  #   otherwise (BEGIN CERTIFICATE bundles, DER certificates, unknown) ->
  #   'certificate' (public material; vendor-shipped CA bundles must ship)
  # An unreadable or empty file fails safe to 'private-key'.
  param([string]$FilePath)
  try {
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) { return 'private-key' }
    $bytes = [System.IO.File]::ReadAllBytes($FilePath)
    if ($null -eq $bytes -or $bytes.Length -eq 0) { return 'private-key' }
    $take = [Math]::Min(4096, $bytes.Length)
    $head = New-Object byte[] $take
    [Array]::Copy($bytes, $head, $take)
    $text = [System.Text.Encoding]::ASCII.GetString($head)
    if ($text.Contains('PRIVATE KEY')) { return 'private-key' }
    if ($text.Contains('CERTIFICATE REQUEST')) { return 'certificate-request' }
    return 'certificate'
  }
  catch {
    return 'private-key'
  }
}

function Get-ManifestWorkspaceViolations {
  # BR08-D workspace hygiene: classifies the Git working tree for release
  # gating. Tracked modifications and untracked files INSIDE declared payload
  # source roots are violations; untracked files outside payload roots (e.g.
  # .agents/, AGENTS.md, portability reports) and git-ignored diagnostics are
  # explicitly NOT violations. Returns lists plus a summary state.
  param([Parameter(Mandatory = $true)][string]$RootPath, $Components)
  $trackedDirty = New-Object System.Collections.Generic.List[string]
  $untrackedPayload = New-Object System.Collections.Generic.List[string]
  $ds = [System.IO.Path]::DirectorySeparatorChar

  # payload containment roots: directory sources as directory prefixes,
  # file sources as exact paths
  $payloadDirPrefixes = New-Object System.Collections.Generic.List[string]
  $payloadFilePaths = New-Object System.Collections.Generic.List[string]
  if ($null -ne $Components) {
    foreach ($component in $Components) {
      if ($null -eq $component) { continue }
      $sourcePath = [string](Get-ManifestProperty $component 'payloadMapping.sourcePath')
      $safeSource = Test-ManifestSafeRelativePath -Path $sourcePath
      if ($null -eq $safeSource) { continue }
      $full = Get-ManifestFullPath -Path (Join-Path $RootPath ($safeSource.Replace('/', $ds)))
      if (Test-Path -LiteralPath $full -PathType Container) {
        if (-not $full.EndsWith($ds)) { $full += $ds }
        $payloadDirPrefixes.Add($full) | Out-Null
      }
      else {
        $payloadFilePaths.Add($full) | Out-Null
      }
    }
  }

  $statusLines = @()
  $gitOk = $false
  try {
    $statusRaw = & git -C $RootPath status --porcelain 2>$null
    if ($LASTEXITCODE -eq 0 -and $null -ne $statusRaw) {
      $statusLines = @($statusRaw)
      $gitOk = $true
    }
  }
  catch {
    $gitOk = $false
  }
  if (-not $gitOk) {
    # git unavailable or failed: conservative dirty classification, identical
    # on Windows PowerShell 5.1 (throws on stderr redirect) and pwsh 7
    $trackedDirty.Add('git status unavailable; workspace cleanliness could not be verified') | Out-Null
  }

  foreach ($line in $statusLines) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    $xy = $line.Substring(0, 2)
    $pathPart = $line.Substring(2).Trim()
    if ($pathPart -match ' -> ') { $pathPart = ($pathPart -split ' -> ')[-1] }
    if ($pathPart.StartsWith('"') -and $pathPart.EndsWith('"')) {
      $pathPart = $pathPart.Trim('"').Replace('\"', '"')
    }
    $pathPart = $pathPart.Replace('/', $ds).TrimEnd($ds)
    $full = Get-ManifestFullPath -Path (Join-Path $RootPath $pathPart)
    if ($xy -eq '??') {
      $inPayload = $false
      foreach ($prefix in $payloadDirPrefixes) {
        if ($full.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { $inPayload = $true; break }
      }
      if (-not $inPayload) {
        foreach ($filePath in $payloadFilePaths) {
          if ($full.Equals($filePath, [System.StringComparison]::OrdinalIgnoreCase)) { $inPayload = $true; break }
        }
      }
      if ($inPayload) { $untrackedPayload.Add($pathPart) | Out-Null }
    }
    else {
      # any non-untracked porcelain entry is a tracked-state modification
      $trackedDirty.Add(("tracked state {0}: {1}" -f $xy, $pathPart)) | Out-Null
    }
  }

  $state = 'clean'
  if ($untrackedPayload.Count -gt 0) { $state = 'untracked-payload-files' }
  elseif ($trackedDirty.Count -gt 0) { $state = 'dirty' }
  return @{
    State            = $state
    TrackedDirty     = $trackedDirty
    UntrackedPayload = $untrackedPayload
  }
}

function Get-ManifestSafetyExclusionReason {
  # Mandatory payload safety policy (BR08-C2 section 12, calibrated in
  # BR08-C3/D). Returns the exclusion reason for a payload-relative path, or
  # $null when the entry is safe. $FilePath supplies the on-disk file for
  # content-based classification of PEM-family files.
  param([string]$PayloadRelativePath, [string]$FilePath)
  $name = [System.IO.Path]::GetFileName($PayloadRelativePath)

  # private-key: binary keystores and identity files are excluded by
  # extension without content inspection.
  if ($name -imatch '\.(key|p12|pfx|jks|keystore)$') { return 'private-key' }
  if ($name -imatch '^id_(rsa|dsa|ecdsa|ed25519)(\..*)?$') { return 'private-key' }
  # PEM/CRT/CER/CSR files are content-classified (BR08-D CA-bundle finding):
  # Git for Windows, PHP and cURL ship public CA trust bundles (cacert.pem,
  # ca-bundle.trust.crt, tls-ca-bundle.pem, ...) inside mapped payload roots,
  # and their TLS fails without them. Blanket *.pem/*.crt exclusion stripped
  # them from the payload. Content sniffing distinguishes:
  #   PRIVATE KEY material            -> excluded (private-key)
  #   CERTIFICATE REQUEST (CSR)       -> excluded (machine-configuration)
  #   certificates / CA bundles       -> included (public, vendor-shipped)
  # BR08-D operator spot-check: certificates located in CONFIGURATION-family
  # directories of a mapped component are user-installed local state (e.g.
  # Apache vhost certs under conf/ssl), never vendor CA bundles (which live
  # under etc/pki, extras/ssl, ssl/certs) — excluded as machine-configuration.
  if ($name -imatch '\.(pem|crt|cer|csr)$' -and $PayloadRelativePath -imatch '(^|/)(conf|config)(/|$)') {
    return 'machine-configuration'
  }
  if ($name -imatch '\.(pem|crt|cer|csr)$') {
    $classification = Get-ManifestPemContentClass -FilePath $FilePath
    if ($classification -eq 'private-key') { return 'private-key' }
    if ($classification -eq 'certificate-request') { return 'machine-configuration' }
    return $null
  }
  # credential-file. Deliberately NOT matching '*password*': MariaDB password
  # hashing plugins and headers (e.g. caching_sha2_password.dll) are runtime
  # components, not credential material.
  if ($name -ieq 'auth.json') { return 'credential-file' }
  if ($name -ieq 'credentials.json') { return 'credential-file' }
  if ($name -ilike 'credentials*') { return 'credential-file' }
  if ($name -ilike '*.htpasswd') { return 'credential-file' }
  if ($name -ieq '.env' -or $name -ilike '.env.*') { return 'credential-file' }
  if ($PayloadRelativePath -imatch '(^|/)secrets(/|$)') { return 'credential-file' }
  # user-data (customer project data, production database data). Directory
  # families match at any depth; file formats listed are data files that are
  # never runtime code. Deliberate calibrations against real runtime content:
  # *.sql is NOT excluded (shipped MariaDB share/*.sql are schema bootstrap
  # scripts) and a bare 'data' directory segment is NOT excluded (application
  # resources such as lite-xl/data/colors are shipped payload); production
  # database data is excluded authoritatively by the MariaDB mapping's
  # 'data/*' pattern plus the databases/backups/www families below.
  if ($PayloadRelativePath -imatch '(^|/)(www|databases|backups|backup)(/|$)') { return 'user-data' }
  if ($name -imatch '\.(dump|rdb)$') { return 'user-data' }
  if ($name -ilike 'ibdata*') { return 'user-data' }
  # recovery-artifact
  if ($PayloadRelativePath -imatch '(^|/)recovery(/|$)') { return 'recovery-artifact' }
  if ($name -imatch '\.(journal|recovery|rollback)$') { return 'recovery-artifact' }
  if ($name -ilike 'recovery-journal*') { return 'recovery-artifact' }
  # log-file
  if ($name -ilike '*.log') { return 'log-file' }
  if ($PayloadRelativePath -imatch '(^|/)logs?(/|$)') { return 'log-file' }
  # temporary-file
  if ($name -imatch '\.(tmp|bak)$') { return 'temporary-file' }
  if ($name -ilike '*.bak-*') { return 'temporary-file' }
  if ($PayloadRelativePath -imatch '(^|/)(tmp|temp)(/|$)') { return 'temporary-file' }
  # git-metadata
  if ($PayloadRelativePath -imatch '(^|/)(\.git|\.github)(/|$)') { return 'git-metadata' }
  if ($name -ilike '.gitignore' -or $name -ilike '.gitattributes' -or $name -ilike '.gitmodules') { return 'git-metadata' }
  # test-executable
  if ($name -ilike '*tests.exe' -or $name -ilike '*test.exe') { return 'test-executable' }
  if ($name -ieq 'uniwamptests.exe') { return 'test-executable' }
  return $null
}

function Get-ManifestReleaseIdentity {
  # Parses the authoritative #define release identity (BR08-B D01) from an
  # Inno Setup include file; identical contract to the legacy generator.
  param([Parameter(Mandatory = $true)][string]$IdentityPath)
  if (-not (Test-Path -LiteralPath $IdentityPath -PathType Leaf)) {
    throw "Release identity file not found: $IdentityPath"
  }
  $macros = @{}
  foreach ($line in Get-Content -LiteralPath $IdentityPath) {
    if ($line -match '^\s*#define\s+([A-Za-z0-9_]+)\s+"([^"]+)"\s*$') {
      $macros[$Matches[1]] = $Matches[2]
    }
  }
  foreach ($name in @('UniWampSemanticVersion', 'UniWampDisplayVersion', 'UniWampNumericVersion')) {
    if (-not $macros.ContainsKey($name)) {
      throw "Release identity macro missing: $name ($IdentityPath)"
    }
  }
  $semantic = $macros['UniWampSemanticVersion']
  $display = $macros['UniWampDisplayVersion']
  $numeric = $macros['UniWampNumericVersion']
  if ($numeric -notmatch '^\d+\.\d+\.\d+\.\d+$') {
    throw "Release numeric version must be four-part for Windows compatibility: $numeric"
  }
  if ($display -ne ('v' + $semantic)) {
    throw "Release display version '$display' does not match semantic version '$semantic'."
  }
  if ($semantic -notmatch '^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$') {
    throw "Release semantic version is not valid semver: $semantic"
  }
  return [pscustomobject]@{
    SemanticVersion = $semantic
    DisplayVersion  = $display
    NumericVersion  = $numeric
  }
}

function Get-ManifestCandidateDesignation {
  # Pre-release designation from the semantic version ('beta' for 0.2.0-beta).
  param([string]$SemanticVersion)
  if ($SemanticVersion -match '^\d+\.\d+\.\d+-([0-9A-Za-z.-]+)$') { return $Matches[1] }
  return 'stable'
}

function Get-ManifestSourceRevision {
  # Git revision of RootPath, or the all-zero constant when git is
  # unavailable or RootPath is not a repository (synthetic fixtures).
  param([string]$RootPath)
  try {
    $output = & git -C $RootPath rev-parse HEAD 2>$null
    if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($output)) {
      return ([string]$output).Trim()
    }
  }
  catch {
    # fall through to the constant
  }
  return $script:UniWampNullSourceRevision
}

function New-ManifestProductIdentity {
  param($ReleaseIdentity, [string]$SourceRevision)
  return [ordered]@{
    name                  = 'UniWamp'
    semanticVersion       = $ReleaseIdentity.SemanticVersion
    displayVersion        = $ReleaseIdentity.DisplayVersion
    numericVersion        = $ReleaseIdentity.NumericVersion
    candidateDesignation  = (Get-ManifestCandidateDesignation -SemanticVersion $ReleaseIdentity.SemanticVersion)
    sourceRevision        = $SourceRevision
  }
}

function Get-ManifestExpectedArtifactFileName {
  # Established artifact naming: UniWamp-<semantic>-<profile>-x64.exe.
  param([string]$SemanticVersion, [string]$ProfileName, [string]$Architecture)
  return ("UniWamp-{0}-{1}-{2}.exe" -f $SemanticVersion, $ProfileName, $Architecture)
}

function Sort-ManifestRecords {
  # Deterministic ordinal sort of record dictionaries by the given key
  # properties. Pipeline transport of OrderedDictionary records throws
  # 'Argument types do not match' on Windows PowerShell 5.1, so records are
  # enumerated with a manual IEnumerator and sorted with Array.Sort over a
  # sequence-suffixed composite string key (ordinal comparison, total order).
  param($Items, [string[]]$KeyNames)
  $keyList = New-Object 'System.Collections.Generic.List[string]'
  $itemList = New-Object 'System.Collections.Generic.List[object]'
  if ($null -ne $Items) {
    $enumerator = $Items.GetEnumerator()
    while ($null -ne $enumerator -and $enumerator.MoveNext()) {
      $item = $enumerator.Current
      if ($null -eq $item) { continue }
      $parts = New-Object 'System.Collections.Generic.List[string]'
      foreach ($name in $KeyNames) {
        $value = [string](Get-ManifestProperty $item $name)
        if ($null -eq $value) { $value = '' }
        $parts.Add($value)
      }
      $separator = [string][char]1
      $composite = [string]::Join($separator, $parts.ToArray()) + $separator + $keyList.Count.ToString('d10')
      $keyList.Add($composite)
      $itemList.Add($item)
    }
  }
  $keys = $keyList.ToArray()
  $sortedItems = $itemList.ToArray()
  [Array]::Sort([Array]$keys, [Array]$sortedItems, [System.StringComparer]::Ordinal)
  return ,$sortedItems
}

function New-ManifestUpstreamBinding {
  param([string]$Role, [string]$RelativePath, [string]$Sha256)
  return [ordered]@{
    role         = $Role
    relativePath = $RelativePath
    sha256       = $Sha256
  }
}

function Test-ManifestModeCompatibility {
  # Downstream records must be generated from upstream records of the same
  # generation mode; Release additionally rejects Development and SyntheticTest
  # evidence (BR08-C2 T36/T37).
  param([string]$RequiredMode, [string]$ObservedMode, $Result, [string]$RoleLabel)
  if ([string]::IsNullOrWhiteSpace($ObservedMode)) {
    Add-ManifestError -Result $Result -Message "$RoleLabel is missing generationMode"
    return $false
  }
  if ($RequiredMode -ne $ObservedMode) {
    Add-ManifestPending -Result $Result -Message ("{0} generationMode '{1}' does not match requested mode '{2}' (mode-consistent release-grade evidence required)" -f $RoleLabel, $ObservedMode, $RequiredMode)
    return $false
  }
  return $true
}

function Get-ManifestProperty {
  # Property getter that tolerates missing members (returns $null).
  # Handles parsed JSON (PSCustomObject), ordered dictionaries and dotted
  # paths such as 'payloadMapping.sourcePath'.
  param($Object, [string]$Name)
  if ($null -eq $Object) { return $null }
  $current = $Object
  foreach ($segment in $Name.Split('.')) {
    if ($null -eq $current) { return $null }
    if ($current -is [System.Collections.IDictionary]) {
      if (-not $current.Contains($segment)) { return $null }
      $current = $current[$segment]
      continue
    }
    $p = $current.PSObject.Properties[$segment]
    if ($null -eq $p) { return $null }
    $current = $p.Value
  }
  return $current
}

function Test-ManifestDocumentBasics {
  # Shared schema-version and manifest-kind gate. Returns a classification:
  #   'ok' | 'unsupported-schema' (exit 3) | 'invalid' (exit 1)
  param($Document, [string]$ExpectedKind, [string[]]$AllowedSchemaVersions, [string]$Label)
  if ($null -eq $Document) { return 'invalid' }
  $schemaVersion = [string](Get-ManifestProperty $Document 'schemaVersion')
  $kind = [string](Get-ManifestProperty $Document 'manifestKind')
  $supported = $false
  foreach ($v in $AllowedSchemaVersions) { if ($v -eq $schemaVersion) { $supported = $true } }
  if (-not $supported) { return 'unsupported-schema' }
  if ($kind -ne $ExpectedKind) { return 'invalid' }
  return 'ok'
}

function Test-ManifestUpstreamBindings {
  # Recomputes SHA-256 of each bound upstream file and compares with the
  # recorded binding. Any drift invalidates the downstream record (exit 1);
  # a missing upstream file is a missing prerequisite (exit 2).
  param($Document, [Parameter(Mandatory = $true)][string]$RootPath, $Result, [string]$Label)
  $bindings = Get-ManifestProperty $Document 'upstreamBindings'
  if ($null -eq $bindings) { return }
  foreach ($binding in @($bindings)) {
    $role = [string](Get-ManifestProperty $binding 'role')
    $relative = [string](Get-ManifestProperty $binding 'relativePath')
    $recorded = [string](Get-ManifestProperty $binding 'sha256')
    $safe = Test-ManifestSafeRelativePath -Path $relative
    if ($null -eq $safe) {
      Add-ManifestError -Result $Result -Message ("{0}: unsafe upstream binding path '{1}'" -f $Label, $relative)
      continue
    }
    $full = Join-Path $RootPath ($safe.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
      Add-ManifestPending -Result $Result -Message ("{0}: upstream {1} not found: {2}" -f $Label, $role, $safe)
      continue
    }
    $actual = Get-ManifestSha256File -Path $full
    if ($actual -ne $recorded) {
      Add-ManifestError -Result $Result -Message ("{0}: upstream binding drift for {1} ({2}): recorded {3}, actual {4}" -f $Label, $role, $safe, $recorded, $actual)
    }
  }
}

function Test-ManifestApprovalState {
  # Approval-state checks over a dependency inventory for one profile.
  # Mirrors the BR08-C1 model without modifying any approval state.
  # Pending technical/redistribution approvals are recorded in every mode
  # (exit 2 = approval missing); the full release evidence set (expected
  # hashes, versions, license and provenance evidence) is enforced only when
  # $RequireApprovals is set (Release mode).
  param($Inventory, [string]$ProfileName, $Result, [bool]$RequireApprovals)
  $components = @(Get-ManifestProperty $Inventory 'components')
  foreach ($component in $components) {
    $id = [string](Get-ManifestProperty $component 'componentId')
    $lifecycle = [string](Get-ManifestProperty $component 'lifecycleStatus')
    if ($lifecycle -eq 'RETIRED') { continue }
    $profiles = Get-ManifestProperty $component 'applicableProfiles'
    if ($null -eq $profiles) { continue }
    $applies = $false
    foreach ($p in @($profiles)) { if ([string]$p -eq $ProfileName) { $applies = $true } }
    if (-not $applies) { continue }

    $approval = [string](Get-ManifestProperty $component 'approvalStatus')
    $redistribution = [string](Get-ManifestProperty $component 'redistributionStatus')

    if ($approval -ne 'APPROVED') {
      Add-ManifestPending -Result $Result -Message ("{0}: technical approval {1} (required APPROVED)" -f $id, $approval)
    }
    if ($redistribution -ne 'APPROVED') {
      Add-ManifestPending -Result $Result -Message ("{0}: redistribution approval {1} (required APPROVED)" -f $id, $redistribution)
    }

    if (-not $RequireApprovals) { continue }

    $expectedSha = Get-ManifestProperty $component 'expectedSha256'
    $version = [string](Get-ManifestProperty $component 'componentVersion')
    $license = Get-ManifestProperty $component 'licenseIdentifier'
    $licenseEvidence = Get-ManifestProperty $component 'licenseEvidence'
    $provenance = Get-ManifestProperty $component 'provenanceEvidence'

    if ($null -eq $expectedSha -or [string]::IsNullOrWhiteSpace([string]$expectedSha)) {
      Add-ManifestPending -Result $Result -Message ("{0}: missing expectedSha256 evidence" -f $id)
    }
    if ($version -eq 'UNKNOWN') {
      Add-ManifestPending -Result $Result -Message ("{0}: missing component version evidence" -f $id)
    }
    if ($null -eq $license -or [string]::IsNullOrWhiteSpace([string]$license) -or $null -eq $licenseEvidence -or [string]::IsNullOrWhiteSpace([string]$licenseEvidence)) {
      Add-ManifestPending -Result $Result -Message ("{0}: missing redistribution license evidence" -f $id)
    }
    if ($null -eq $provenance -or @($provenance).Count -eq 0) {
      Add-ManifestPending -Result $Result -Message ("{0}: missing provenance evidence" -f $id)
    }
  }
}

function Get-ManifestProfileComponents {
  # Components applicable to a profile excluding RETIRED lifecycle records,
  # plus the list of retired components whose stale mapping still names the
  # profile (recorded as explicit exclusions, never included).
  param($Inventory, [string]$ProfileName)
  $active = New-Object System.Collections.Generic.List[object]
  $retired = New-Object System.Collections.Generic.List[object]
  foreach ($component in @(Get-ManifestProperty $Inventory 'components')) {
    $lifecycle = [string](Get-ManifestProperty $component 'lifecycleStatus')
    $profiles = Get-ManifestProperty $component 'payloadMapping.profiles'
    if ($null -eq $profiles) { $profiles = Get-ManifestProperty $component 'applicableProfiles' }
    $mapsToProfile = $false
    if ($null -ne $profiles) {
      foreach ($p in @($profiles)) { if ([string]$p -eq $ProfileName) { $mapsToProfile = $true } }
    }
    if ($lifecycle -eq 'RETIRED') {
      if ($mapsToProfile) { $retired.Add($component) }
      continue
    }
    $applicable = Get-ManifestProperty $component 'applicableProfiles'
    $inProfile = $false
    if ($null -ne $applicable) {
      foreach ($p in @($applicable)) { if ([string]$p -eq $ProfileName) { $inProfile = $true } }
    }
    if ($inProfile) { $active.Add($component) }
  }
  return @{ Active = $active; RetiredMapped = $retired }
}

function Test-ManifestPayloadRuntimeSelection {
  # Single-PHP profiles must contain exactly their intended runtime; Full must
  # contain all four. Violations are inventory-level validation failures.
  param([string]$ProfileName, [hashtable]$ComponentIdsByPhp, $Result)
  $expected = @()
  if ($ProfileName -eq 'Full') {
    foreach ($known in $script:UniWampManifestProfiles) {
      if ($known -ne 'Full' -and $script:UniWampProfilePhpComponent.ContainsKey($known)) {
        $expected += $script:UniWampProfilePhpComponent[$known]
      }
    }
  }
  elseif ($script:UniWampProfilePhpComponent.ContainsKey($ProfileName)) {
    $expected = @($script:UniWampProfilePhpComponent[$ProfileName])
  }
  foreach ($requiredId in $expected) {
    if (-not $ComponentIdsByPhp.ContainsKey($requiredId)) {
      Add-ManifestError -Result $Result -Message ("profile {0}: required PHP runtime component '{1}' missing from payload" -f $ProfileName, $requiredId)
    }
  }
  if ($ProfileName -ne 'Full' -and $script:UniWampProfilePhpComponent.ContainsKey($ProfileName)) {
    $intended = $script:UniWampProfilePhpComponent[$ProfileName]
    foreach ($phpId in $script:UniWampProfilePhpComponent.Values) {
      if ($phpId -ne $intended -and $ComponentIdsByPhp.ContainsKey($phpId)) {
        Add-ManifestError -Result $Result -Message ("profile {0}: unintended PHP runtime component '{1}' present" -f $ProfileName, $phpId)
      }
    }
  }
}
