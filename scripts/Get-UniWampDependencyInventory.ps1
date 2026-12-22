[CmdletBinding()]
param(
  [string]$InputRoot = '',
  [string]$InventoryPath = '',
  [string]$OutputPath = ''
)

$ErrorActionPreference = 'Stop'

function Get-DependencyProperty {
  param($Object, [string]$Name)
  if ($null -eq $Object) { return $null }
  $prop = $Object.PSObject.Properties[$Name]
  if ($null -eq $prop) { return $null }
  return $prop.Value
}

function Test-SafeRepoRelativePath {
  param([string]$Path)
  if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
  if ($Path -match '^[A-Za-z]:' -or $Path.StartsWith('/') -or $Path.StartsWith('\')) { return $false }
  if ($Path.Contains('\')) { return $false }
  foreach ($segment in $Path.Split('/')) {
    if ($segment -eq '' -or $segment -eq '.' -or $segment -eq '..') { return $false }
  }
  return $true
}

function Test-DependencyPathExcluded {
  param([string]$RelativePath, $Patterns)
  $rel = $RelativePath.Replace('\', '/')
  $first = $rel.Split('/')[0]
  if ($null -eq $Patterns) { return $false }
  foreach ($raw in @($Patterns)) {
    if ([string]::IsNullOrWhiteSpace([string]$raw)) { continue }
    $pattern = ([string]$raw).Replace('\', '/')
    if ($pattern.Contains('/')) {
      if ($pattern.EndsWith('/*')) {
        $prefix = $pattern.Substring(0, $pattern.Length - 2)
        if ($rel.Equals($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
        if ($rel.StartsWith($prefix + '/', [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
      }
      elseif ($rel -like $pattern) {
        return $true
      }
    }
    else {
      if ($rel -like $pattern) { return $true }
      if ($first -like $pattern) { return $true }
    }
  }
  return $false
}

function Get-DependencyFileSha256Hex {
  param([string]$Path)
  $sha = [System.Security.Cryptography.SHA256]::Create()
  $stream = $null
  try {
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    $hash = $sha.ComputeHash($stream)
    return ([BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
  }
  finally {
    if ($null -ne $stream) { $stream.Dispose() }
    $sha.Dispose()
  }
}

function Get-DependencyBytesSha256Hex {
  param([byte[]]$Bytes)
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try {
    $hash = $sha.ComputeHash($Bytes)
    return ([BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
  }
  finally {
    $sha.Dispose()
  }
}

function Get-DependencyDirectoryObservation {
  param([string]$RootDir, $ExcludePatterns)
  $files = New-Object 'System.Collections.Generic.List[object]'
  $stack = New-Object 'System.Collections.Stack'
  $stack.Push('')
  while ($stack.Count -gt 0) {
    $relDir = [string]$stack.Pop()
    if ($relDir -eq '') { $absDir = $RootDir }
    else { $absDir = Join-Path $RootDir ($relDir.Replace('/', [System.IO.Path]::DirectorySeparatorChar)) }
    $children = @(Get-ChildItem -LiteralPath $absDir -Force -ErrorAction Stop)
    foreach ($child in $children) {
      if ($relDir -eq '') { $rel = $child.Name } else { $rel = $relDir + '/' + $child.Name }
      if ($child.PSIsContainer) {
        if (($child.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        if (Test-DependencyPathExcluded -RelativePath $rel -Patterns $ExcludePatterns) { continue }
        $stack.Push($rel)
      }
      else {
        if (Test-DependencyPathExcluded -RelativePath $rel -Patterns $ExcludePatterns) { continue }
        [void]$files.Add([pscustomobject]@{ Rel = $rel; Size = [long]$child.Length; FullName = $child.FullName })
      }
    }
  }
  $sorted = @($files | Sort-Object @{ Expression = { $_.Rel.ToLowerInvariant() } }, @{ Expression = { $_.Rel } })
  $builder = New-Object System.Text.StringBuilder
  $totalSize = [long]0
  foreach ($entry in $sorted) {
    $fileHash = Get-DependencyFileSha256Hex -Path $entry.FullName
    [void]$builder.Append($entry.Rel)
    [void]$builder.Append('|')
    [void]$builder.Append($entry.Size)
    [void]$builder.Append('|')
    [void]$builder.Append($fileHash)
    [void]$builder.Append("`n")
    $totalSize += $entry.Size
  }
  $hashBytes = [System.Text.Encoding]::UTF8.GetBytes($builder.ToString())
  return [pscustomobject]@{
    ObservedSize = $totalSize
    ObservedSha256 = (Get-DependencyBytesSha256Hex -Bytes $hashBytes)
    FileCount = $sorted.Count
  }
}

function Get-DependencyPeArchitecture {
  param([string]$Path)
  $stream = $null
  try {
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    if ($stream.Length -lt 0x40) { return 'unknown' }
    $reader = New-Object System.IO.BinaryReader($stream)
    if ($reader.ReadUInt16() -ne 0x5A4D) { return 'unknown' }
    $stream.Position = 0x3C
    $peOffset = $reader.ReadInt32()
    if ($peOffset -le 0 -or ($peOffset + 6) -gt $stream.Length) { return 'unknown' }
    $stream.Position = $peOffset
    if ($reader.ReadUInt32() -ne 0x00004550) { return 'unknown' }
    $machine = $reader.ReadUInt16()
    if ($machine -eq 0x8664) { return 'x64' }
    if ($machine -eq 0x014C) { return 'x86' }
    if ($machine -eq 0xAA64) { return 'arm64' }
    return 'unknown'
  }
  catch { return 'unknown' }
  finally { if ($null -ne $stream) { $stream.Dispose() } }
}

function Get-DependencyPassiveVersion {
  param([string]$Path)
  try {
    $info = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
    foreach ($candidate in @($info.FileVersion, $info.ProductVersion)) {
      if ($null -ne $candidate -and ([string]$candidate).Trim().Length -gt 0) {
        return ([string]$candidate).Trim()
      }
    }
    return $null
  }
  catch { return $null }
}

function Get-DependencySignatureInfo {
  param([string]$Path)
  try {
    $sig = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($null -eq $sig) { return [pscustomobject]@{ Status = 'Unknown'; Subject = $null } }
    $subject = $null
    if ($null -ne $sig.SignerCertificate) { $subject = $sig.SignerCertificate.Subject }
    return [pscustomobject]@{ Status = $sig.Status.ToString(); Subject = $subject }
  }
  catch { return [pscustomobject]@{ Status = 'Unknown'; Subject = $null } }
}

function New-DependencyObservation {
  param([string]$InputRootResolved, $Inventory)
  $entries = New-Object 'System.Collections.Generic.List[object]'
  $components = @(Get-DependencyProperty $Inventory 'components')
  $retiredCount = 0
  foreach ($component in $components) {
    if ([string](Get-DependencyProperty $component 'lifecycleStatus') -eq 'RETIRED') { $retiredCount++ }
  }
  $sortedComponents = @($components | Sort-Object @{ Expression = { [string](Get-DependencyProperty $_ 'componentId') } })
  foreach ($component in $sortedComponents) {
    $lifecycleStatus = [string](Get-DependencyProperty $component 'lifecycleStatus')
    if ($lifecycleStatus -eq 'RETIRED') { continue }
    $componentId = [string](Get-DependencyProperty $component 'componentId')
    $sourceArtifact = [string](Get-DependencyProperty $component 'sourceArtifact')
    $primaryArtifact = Get-DependencyProperty $component 'primaryArtifact'
    $artifactType = [string](Get-DependencyProperty $component 'artifactType')
    $mapping = Get-DependencyProperty $component 'payloadMapping'
    $excludes = @(Get-DependencyProperty $mapping 'excludePatterns')
    if (-not (Test-SafeRepoRelativePath -Path $sourceArtifact)) { throw "unsafe sourceArtifact for ${componentId}: $sourceArtifact" }
    if ($null -ne $primaryArtifact -and -not (Test-SafeRepoRelativePath -Path ([string]$primaryArtifact))) { throw "unsafe primaryArtifact for ${componentId}" }
    $sourcePath = Join-Path $InputRootResolved ($sourceArtifact.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
    $primaryPath = $null
    if ($null -ne $primaryArtifact) {
      $primaryPath = Join-Path $InputRootResolved (([string]$primaryArtifact).Replace('/', [System.IO.Path]::DirectorySeparatorChar))
    }
    $present = $false
    $observedSize = $null
    $observedSha256 = $null
    $observedMethod = $null
    $observedVersion = $null
    $observedArchitecture = $null
    $signatureStatus = $null
    $signerSubject = $null
    $missingPrimaryArtifact = $false
    if ($artifactType -eq 'directory') {
      $observedMethod = 'directory-tree-sha256'
      $dirExists = Test-Path -LiteralPath $sourcePath -PathType Container
      $primaryExists = $true
      if ($null -ne $primaryPath) { $primaryExists = Test-Path -LiteralPath $primaryPath -PathType Leaf }
      if (-not $primaryExists) { $missingPrimaryArtifact = $true }
      $present = ($dirExists -and $primaryExists)
      if ($present) {
        $dirObs = Get-DependencyDirectoryObservation -RootDir $sourcePath -ExcludePatterns $excludes
        $observedSize = $dirObs.ObservedSize
        $observedSha256 = $dirObs.ObservedSha256
      }
    }
    else {
      $observedMethod = 'single-file-sha256'
      if ((Test-Path -LiteralPath $sourcePath -PathType Leaf) -and ($artifactType -eq 'file' -or $artifactType -eq 'phar' -or $artifactType -eq 'placeholder')) {
        $item = Get-Item -LiteralPath $sourcePath -Force
        $observedSize = [long]$item.Length
        $observedSha256 = Get-DependencyFileSha256Hex -Path $sourcePath
        $present = $true
        if ($null -eq $primaryPath) { $primaryPath = $sourcePath }
      }
    }
    $inspectPath = $null
    if ($present) {
      if ($null -ne $primaryPath -and (Test-Path -LiteralPath $primaryPath -PathType Leaf)) { $inspectPath = $primaryPath }
      elseif ($artifactType -ne 'directory' -and (Test-Path -LiteralPath $sourcePath -PathType Leaf)) { $inspectPath = $sourcePath }
    }
    if ($null -ne $inspectPath) {
      $ext = [System.IO.Path]::GetExtension($inspectPath).ToLowerInvariant()
      if ($ext -eq '.exe' -or $ext -eq '.dll') {
        $observedArchitecture = Get-DependencyPeArchitecture -Path $inspectPath
        $observedVersion = Get-DependencyPassiveVersion -Path $inspectPath
        $sig = Get-DependencySignatureInfo -Path $inspectPath
        $signatureStatus = $sig.Status
        $signerSubject = $sig.Subject
      }
      else {
        $observedArchitecture = 'unknown'
      }
    }
    elseif ($present) {
      $observedArchitecture = 'unknown'
    }
    $entry = [ordered]@{
      componentId = $componentId
      present = [bool]$present
      sourceArtifact = $sourceArtifact
      observedSize = $observedSize
      observedSha256 = $observedSha256
      verificationMethod = $observedMethod
      observedVersion = $observedVersion
      observedArchitecture = $observedArchitecture
      signatureStatus = $signatureStatus
      signerSubject = $signerSubject
      missingPrimaryArtifact = [bool]$missingPrimaryArtifact
    }
    [void]$entries.Add([pscustomobject]$entry)
  }
  return [ordered]@{
    schemaVersion = '1.0'
    kind = 'uniwamp-dependency-observation'
    inventorySchemaVersion = [string](Get-DependencyProperty $Inventory 'schemaVersion')
    releaseCandidate = [string](Get-DependencyProperty $Inventory 'releaseCandidate')
    componentCount = $entries.Count
    retiredComponentCount = $retiredCount
    components = @($entries.ToArray())
  }
}

function Write-DependencyJsonFile {
  param([string]$Path, $Object)
  $json = ($Object | ConvertTo-Json -Depth 10) + [Environment]::NewLine
  $encoding = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($Path, $json, $encoding)
}

function Invoke-DependencyObservationTool {
  param([string]$InputRoot, [string]$InventoryPath, [string]$OutputPath)
  $repoRoot = Split-Path -Parent $PSScriptRoot
  if ([string]::IsNullOrWhiteSpace($InventoryPath)) { $InventoryPath = Join-Path $repoRoot 'installer/integrity/dependencies.json' }
  $schemaPath = Join-Path $repoRoot 'installer/integrity/dependencies.schema.json'
  $manifestPath = Join-Path $repoRoot 'installer/distribution-manifest.json'
  if ([string]::IsNullOrWhiteSpace($InputRoot)) { [Console]::Error.WriteLine('InputRoot is required.'); return 3 }
  if ([string]::IsNullOrWhiteSpace($OutputPath)) { [Console]::Error.WriteLine('OutputPath is required.'); return 3 }
  $rootFull = [System.IO.Path]::GetFullPath($InputRoot)
  if (-not (Test-Path -LiteralPath $rootFull -PathType Container)) { [Console]::Error.WriteLine("InputRoot is not a directory: $rootFull"); return 3 }
  $invFull = [System.IO.Path]::GetFullPath($InventoryPath)
  if (-not (Test-Path -LiteralPath $invFull -PathType Leaf)) { [Console]::Error.WriteLine("Inventory file not found: $invFull"); return 2 }
  $outFull = [System.IO.Path]::GetFullPath($OutputPath)
  if ($outFull -ieq $invFull -or $outFull -ieq [System.IO.Path]::GetFullPath($schemaPath) -or $outFull -ieq [System.IO.Path]::GetFullPath($manifestPath)) {
    [Console]::Error.WriteLine('OutputPath must not overwrite the authoritative inventory, schema, or distribution manifest.'); return 3
  }
  $integrityDir = [System.IO.Path]::GetFullPath((Join-Path $repoRoot 'installer/integrity'))
  if ($outFull.StartsWith($integrityDir.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) {
    [Console]::Error.WriteLine('OutputPath must be a disposable location outside installer/integrity.'); return 3
  }
  if (Test-Path -LiteralPath $outFull -PathType Container) { [Console]::Error.WriteLine("OutputPath is a directory: $outFull"); return 3 }
  $inventory = $null
  try {
    $raw = [System.IO.File]::ReadAllText($invFull, [System.Text.Encoding]::UTF8)
    $inventory = $raw | ConvertFrom-Json
  }
  catch { [Console]::Error.WriteLine("Invalid inventory JSON: $($_.Exception.Message)"); return 1 }
  $schemaVersion = [string](Get-DependencyProperty $inventory 'schemaVersion')
  if ($schemaVersion -ne '1.0' -and $schemaVersion -ne '1.1') { [Console]::Error.WriteLine("Unsupported inventory schemaVersion: $schemaVersion"); return 3 }
  try {
    $observation = New-DependencyObservation -InputRootResolved $rootFull -Inventory $inventory
  }
  catch { [Console]::Error.WriteLine("Observation failed: $($_.Exception.Message)"); return 1 }
  $outParent = Split-Path -Parent $outFull
  if (-not [string]::IsNullOrWhiteSpace($outParent) -and -not (Test-Path -LiteralPath $outParent -PathType Container)) {
    [void][System.IO.Directory]::CreateDirectory($outParent)
  }
  Write-DependencyJsonFile -Path $outFull -Object $observation
  Write-Host ("Observed {0} components under {1}" -f @($observation.components).Count, $rootFull)
  Write-Host ("Observation written: {0}" -f $outFull)
  return 0
}

if ($MyInvocation.InvocationName -ne '.') {
  exit (Invoke-DependencyObservationTool -InputRoot $InputRoot -InventoryPath $InventoryPath -OutputPath $OutputPath)
}
