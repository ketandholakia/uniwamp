# Test-UniWampManifestSchema.ps1
# BR08-C3 repository-owned structural validation of manifest records against
# the declared JSON Schemas.
#
# Coverage: implements exactly the draft-07 keywords used by the three C2
# schema documents (installer/integrity/{build-artifacts,payload-manifest,
# distribution-manifest}.schema.json): type (incl. type arrays with null),
# const, enum, pattern, minLength, minimum, minItems, required, properties,
# additionalProperties:false, items, local $ref (#/definitions/...).
# It is NOT a general draft-07 engine: unsupported constructs (oneOf, anyOf,
# allOf, if/then/else, remote refs, format, ...) are detected and reported
# with exit 3 rather than silently ignored, so a schema cannot outgrow the
# validator unnoticed.
#
# Exit codes: 0 document conforms, 1 validation failure, 2 input missing,
# 3 unsupported schema construct (validator coverage gap).
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$SchemaPath,
  [Parameter(Mandatory = $true)][string]$DocumentPath
)

$ErrorActionPreference = 'Stop'

$script:ValidatorErrors = New-Object System.Collections.Generic.List[string]
$script:UnsupportedConstructs = New-Object System.Collections.Generic.List[string]
$script:SupportedKeywords = @(
  '$schema', '$id', '$comment', 'title', 'description', 'type', 'const', 'enum',
  'pattern', 'minLength', 'minimum', 'minItems', 'required', 'properties',
  'additionalProperties', 'items', 'definitions', '$ref'
)

function Add-ValidatorError {
  param([string]$Path, [string]$Message)
  $text = ("{0}: {1}" -f $Path, $Message)
  $script:ValidatorErrors.Add($text) | Out-Null
}

function Add-ValidatorUnsupported {
  param([string]$Message)
  $script:UnsupportedConstructs.Add($Message) | Out-Null
}

function Get-ValidatorProperty {
  # NOTE: contains-check uses ContainsKey (never Contains): PowerShell 5.1
  # cannot resolve Dictionary<string,object>.Contains(string).
  param($Object, [string]$Name)
  if ($null -eq $Object) { return $null }
  if ($Object -is [System.Collections.IDictionary]) {
    if ($Object.ContainsKey($Name)) { return $Object[$Name] }
    return $null
  }
  $p = $Object.PSObject.Properties[$Name]
  if ($null -eq $p) { return $null }
  return $p.Value
}

function Get-ValidatorResolvedRef {
  param($SchemaRoot, [string]$Ref)
  if ($Ref -notmatch '^#/definitions/([A-Za-z0-9_]+)$') {
    Add-ValidatorUnsupported ("unsupported ref target: {0}" -f $Ref)
    return $null
  }
  $defs = Get-ValidatorProperty -Object $SchemaRoot -Name 'definitions'
  $name = $Matches[1]
  if ($null -eq $defs) {
    Add-ValidatorUnsupported 'schema has no definitions section'
    return $null
  }
  # shape-aware lookup (Get-ValidatorProperty handles Dictionary keys and
  # PSCustomObject members); direct PSObject.Properties would fail on
  # JS-serializer Dictionary schemas
  $defEntry = Get-ValidatorProperty -Object $defs -Name $name
  if ($null -eq $defEntry) {
    Add-ValidatorUnsupported ("unknown definition: {0}" -f $name)
    return $null
  }
  return $defEntry
}

function Test-ValidatorTypeMatch {
  param($Value, [string]$Type)
  switch ($Type) {
    'object' { return ($Value -is [System.Collections.IDictionary] -or $Value -is [pscustomobject]) }
    'array' { return ($Value -is [System.Collections.IEnumerable] -and -not ($Value -is [string]) -and -not ($Value -is [System.Collections.IDictionary])) }
    'string' { return ($Value -is [string]) }
    'boolean' { return ($Value -is [bool]) }
    'integer' {
      if ($Value -is [int] -or $Value -is [long]) { return $true }
      if ($Value -is [double] -or $Value -is [decimal]) { return (($Value % 1) -eq 0) }
      return $false
    }
    'number' { return ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal]) }
    'null' { return ($null -eq $Value) }
    default {
      Add-ValidatorUnsupported ("unsupported type keyword value: {0}" -f $Type)
      return $false
    }
  }
}

function Invoke-ValidatorNode {
  # Validates one document node against one schema node (with local $ref
  # resolution), appending any errors to the shared error list.
  param($SchemaRoot, $SchemaNode, $Value, [string]$Path)
  if ($null -eq $SchemaNode) { return }

  $ref = Get-ValidatorProperty $SchemaNode '$ref'
  if ($null -ne $ref) {
    $resolved = Get-ValidatorResolvedRef -SchemaRoot $SchemaRoot -Ref ([string]$ref)
    if ($null -eq $resolved) { return }
    Invoke-ValidatorNode -SchemaRoot $SchemaRoot -SchemaNode $resolved -Value $Value -Path $Path
    return
  }

  # unsupported-construct detection (fail loud, never silent). The schema may
  # be a Dictionary (null-preserving loader) or a PSCustomObject; iterate the
  # actual keyword names for each shape.
  $keywordNames = @()
  if ($SchemaNode -is [System.Collections.IDictionary]) {
    foreach ($key in $SchemaNode.Keys) { $keywordNames += [string]$key }
  }
  else {
    foreach ($p in $SchemaNode.PSObject.Properties) { $keywordNames += $p.Name }
  }
  foreach ($keywordName in $keywordNames) {
    if ($script:SupportedKeywords -notcontains $keywordName) {
      Add-ValidatorUnsupported ("unsupported schema keyword '{0}' at {1}" -f $keywordName, $Path)
    }
  }

  $typeSpec = Get-ValidatorProperty $SchemaNode 'type'
  if ($null -ne $typeSpec) {
    $types = @()
    if ($typeSpec -is [string]) { $types = @([string]$typeSpec) }
    else { foreach ($t in @($typeSpec)) { $types += [string]$t } }
    $matchesAny = $false
    foreach ($t in $types) {
      if ($null -eq $Value) {
        if ($t -eq 'null') { $matchesAny = $true; break }
        continue
      }
      if (Test-ValidatorTypeMatch -Value $Value -Type $t) { $matchesAny = $true; break }
    }
    if (-not $matchesAny) {
      Add-ValidatorError -Path $Path -Message ("expected type {0}" -f ($types -join '|'))
      return
    }
  }

  $constValue = Get-ValidatorProperty $SchemaNode 'const'
  if ($null -ne $constValue) {
    if (-not ([string]$Value -eq [string]$constValue)) {
      Add-ValidatorError -Path $Path -Message ("expected const '{0}', found '{1}'" -f $constValue, $Value)
    }
  }

  $enumValues = Get-ValidatorProperty $SchemaNode 'enum'
  if ($null -ne $enumValues) {
    $found = $false
    foreach ($allowed in @($enumValues)) {
      if ([string]$Value -eq [string]$allowed) { $found = $true; break }
    }
    if (-not $found) {
      Add-ValidatorError -Path $Path -Message ("value '{0}' not in enum" -f $Value)
    }
  }

  $pattern = Get-ValidatorProperty $SchemaNode 'pattern'
  if ($null -ne $pattern -and $Value -is [string]) {
    if ($Value -cnotmatch $pattern) {
      Add-ValidatorError -Path $Path -Message ("value does not match pattern '{0}'" -f $pattern)
    }
  }

  $minLength = Get-ValidatorProperty $SchemaNode 'minLength'
  if ($null -ne $minLength -and $Value -is [string] -and $Value.Length -lt [int]$minLength) {
    Add-ValidatorError -Path $Path -Message ("shorter than minLength {0}" -f $minLength)
  }

  $minimum = Get-ValidatorProperty $SchemaNode 'minimum'
  if ($null -ne $minimum -and ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal])) {
    if ($Value -lt [double]$minimum) {
      Add-ValidatorError -Path $Path -Message ("below minimum {0}" -f $minimum)
    }
  }

  if ($Value -is [System.Collections.IDictionary] -or $Value -is [pscustomobject]) {
    $requiredProps = Get-ValidatorProperty $SchemaNode 'required'
    if ($null -ne $requiredProps) {
      foreach ($req in @($requiredProps)) {
        # presence check (not value check): a present null is legal when the
        # property type allows null; ConvertFrom-Json on Windows PowerShell 5.1
        # drops null-valued properties entirely, which surfaces here as absent
        $present = $false
        if ($Value -is [System.Collections.IDictionary]) {
          if ($Value.ContainsKey([string]$req)) { $present = $true }
        }
        elseif ($null -ne $Value.PSObject.Properties[[string]$req]) {
          $present = $true
        }
        if (-not $present) {
          Add-ValidatorError -Path $Path -Message ("missing required property '{0}'" -f $req)
        }
      }
    }
    $props = Get-ValidatorProperty $SchemaNode 'properties'
    $additional = Get-ValidatorProperty $SchemaNode 'additionalProperties'
    if ($null -ne $props) {
      # schema may be a Dictionary (null-preserving loader) or a PSCustomObject;
      # enumerate (name, schema) pairs for the actual shape
      $schemaProps = New-Object System.Collections.Generic.List[object]
      if ($props -is [System.Collections.IDictionary]) {
        foreach ($key in $props.Keys) {
          $schemaProps.Add([pscustomobject]@{ Name = [string]$key; Schema = $props[$key] }) | Out-Null
        }
      }
      else {
        foreach ($p in $props.PSObject.Properties) {
          $schemaProps.Add([pscustomobject]@{ Name = $p.Name; Schema = $p.Value }) | Out-Null
        }
      }
      foreach ($sp in $schemaProps) {
        # distinguish absent optional properties (skip) from present null
        # values (validate, e.g. type ["string","null"])
        $present = $false
        $child = $null
        if ($Value -is [System.Collections.IDictionary]) {
          if ($Value.ContainsKey($sp.Name)) { $present = $true; $child = $Value[$sp.Name] }
        }
        else {
          $m = $Value.PSObject.Properties[$sp.Name]
          if ($null -ne $m) { $present = $true; $child = $m.Value }
        }
        if ($present) {
          Invoke-ValidatorNode -SchemaRoot $SchemaRoot -SchemaNode $sp.Schema -Value $child -Path ("{0}.{1}" -f $Path, $sp.Name)
        }
      }
      if ($additional -eq $false) {
        $knownNames = @()
        foreach ($sp in $schemaProps) { $knownNames += $sp.Name }
        if ($Value -is [System.Collections.IDictionary]) {
          foreach ($key in $Value.Keys) {
            if ($knownNames -notcontains [string]$key) {
              Add-ValidatorError -Path $Path -Message ("unexpected property '{0}'" -f $key)
            }
          }
        }
        else {
          foreach ($p in $Value.PSObject.Properties) {
            if ($knownNames -notcontains $p.Name) {
              Add-ValidatorError -Path $Path -Message ("unexpected property '{0}'" -f $p.Name)
            }
          }
        }
      }
    }
  }

  if ($Value -is [System.Collections.IEnumerable] -and -not ($Value -is [string]) -and -not ($Value -is [System.Collections.IDictionary])) {
    $minItems = Get-ValidatorProperty $SchemaNode 'minItems'
    $count = 0
    foreach ($item in $Value) { $count++ }
    if ($null -ne $minItems -and $count -lt [int]$minItems) {
      Add-ValidatorError -Path $Path -Message ("fewer than minItems {0}" -f $minItems)
    }
    $items = Get-ValidatorProperty $SchemaNode 'items'
    if ($null -ne $items) {
      $index = 0
      foreach ($item in $Value) {
        Invoke-ValidatorNode -SchemaRoot $SchemaRoot -SchemaNode $items -Value $item -Path ("{0}[{1}]" -f $Path, $index)
        $index++
      }
    }
  }
}

# --- input gate ---------------------------------------------------------------
# BR08-D: JSON is loaded null-preserving. Windows PowerShell 5.1's
# ConvertFrom-Json silently drops properties whose JSON value is null, which
# would make a present-but-null required property indistinguishable from an
# omitted one (wrong for schemas with type ["string","null"]).
#   pwsh 7  : ConvertFrom-Json -AsHashtable (preserves nulls, unordered)
#   PS 5.1  : System.Web.Script.Serialization.JavaScriptSerializer
#             (Dictionary<string,object>, nulls preserved)
# The validator already handles IDictionary documents on both runtimes.
function Read-ValidatorJsonDocument {
  param([Parameter(Mandatory = $true)][string]$Path, [string]$Label)
  $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
  if ($PSVersionTable.PSVersion.Major -ge 6) {
    try {
      return ,(ConvertFrom-Json -InputObject $raw -AsHashtable)
    }
    catch {
      Write-Host ("ERROR: {0} is not valid JSON: {1}" -f $Label, $_.Exception.Message)
      return $null
    }
  }
  try {
    Add-Type -AssemblyName System.Web.Extensions -ErrorAction Stop
    $serializer = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $serializer.MaxJsonLength = [int]::MaxValue
    return ,$serializer.DeserializeObject($raw)
  }
  catch {
    Write-Host ("ERROR: {0} is not valid JSON: {1}" -f $Label, $_.Exception.Message)
    return $null
  }
}

if (-not (Test-Path -LiteralPath $SchemaPath -PathType Leaf)) {
  Write-Host ("ERROR: schema not found: {0}" -f $SchemaPath)
  exit 2
}
if (-not (Test-Path -LiteralPath $DocumentPath -PathType Leaf)) {
  Write-Host ("ERROR: document not found: {0}" -f $DocumentPath)
  exit 2
}

$schemaDoc = Read-ValidatorJsonDocument -Path $SchemaPath -Label 'schema'
if ($null -eq $schemaDoc) { exit 3 }
$doc = Read-ValidatorJsonDocument -Path $DocumentPath -Label 'document'
if ($null -eq $doc) { exit 1 }

Invoke-ValidatorNode -SchemaRoot $schemaDoc -SchemaNode $schemaDoc -Value $doc -Path '$'

if ($script:UnsupportedConstructs.Count -gt 0) {
  foreach ($u in $script:UnsupportedConstructs) { Write-Host ("UNSUPPORTED: {0}" -f $u) }
  Write-Host ("schema validation coverage gap: {0} unsupported construct(s)" -f $script:UnsupportedConstructs.Count)
  exit 3
}
foreach ($e in $script:ValidatorErrors) { Write-Host ("ERROR: {0}" -f $e) }
if ($script:ValidatorErrors.Count -gt 0) {
  Write-Host ("schema validation: {0} error(s)" -f $script:ValidatorErrors.Count)
  exit 1
}
Write-Host ("schema validation passed: {0} against {1}" -f (Split-Path -Leaf $DocumentPath), (Split-Path -Leaf $SchemaPath))
exit 0
