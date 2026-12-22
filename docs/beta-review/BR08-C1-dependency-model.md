# BR08-C1 — Dependency Data Model

## Schema

`installer/integrity/dependencies.schema.json` is a draft-07 JSON Schema with `$id`
`https://uniwamp.local/schemas/dependencies-1.1.json`. The schema and validator accept `schemaVersion`
`"1.0"` or `"1.1"`; the production inventory is `"1.1"`.
The validator in `scripts/Test-UniWampDependencies.ps1` enforces the same structure and semantics
(Windows PowerShell 5.1 compatible) so validation does not require a JSON Schema engine.

Top-level required properties (no others allowed):

- `schemaVersion` — `"1.1"` for the production inventory (validator also accepts `"1.0"` for older
  records; other values exit 3).
- `inventoryVersion` — inventory revision (`"1.1"`).
- `releaseCandidate` — release identity recorded for traceability (`"0.2.0-beta"`).
- `supportedProfiles` — `["PHP82","PHP83","PHP84","PHP85","Full"]`.
- `components` — non-empty array of component records.

## Component record

Each component has exactly these 21 required properties (unknown properties are rejected):

`componentId`, `displayName`, `componentVersion`, `architecture`, `category`,
`applicableProfiles`, `required`, `sourcePublisher`, `sourceUrl`, `sourceArtifact`,
`artifactType`, `primaryArtifact`, `expectedSize`, `expectedSha256`, `verificationMethod`,
`provenanceEvidence`, `approvalStatus`, `redistributionStatus`, `licenseIdentifier`,
`licenseEvidence`, `payloadMapping`.

Schema `1.1` adds two optional lifecycle properties (rejected under schema `1.0`):

- `lifecycleStatus` — `ACTIVE` (default when omitted) or `RETIRED`.
- `retirementReason` — string or `null`; required to explain a `RETIRED` record.

`payloadMapping` contains `profiles`, `sourcePath`, `targetPath` and `excludePatterns`.

Controlled vocabularies:

| Field | Allowed values |
| --- | --- |
| `architecture` | `x64`, `x86`, `any`, `unknown` |
| `category` | `application`, `prerequisite`, `runtime`, `database`, `web-server`, `tool`, `repository-content`, `asset` |
| `artifactType` | `file`, `directory`, `phar`, `placeholder` |
| `verificationMethod` | `single-file-sha256`, `directory-tree-sha256`, `archive-sha256` |
| `approvalStatus`, `redistributionStatus` | `PENDING`, `APPROVED`, `REJECTED`, `RETIRED` |
| `lifecycleStatus` | `ACTIVE`, `RETIRED` |
| `payloadMapping.profiles` | subset of `supportedProfiles`; must equal `applicableProfiles` |

## Model rules

- **Component identity** is `componentId`; duplicates are rejected.
- **Retired components**: a `RETIRED` record keeps its historical identity, evidence and approval
  fields but is excluded from active payload ownership, observation presence checks and release
  eligibility. An observation that reports a retired component still present in the release input
  root is an integrity error (exit 1). A retired component must not declare active profiles.
- **Path safety**: `sourceArtifact`, non-null `primaryArtifact` and `payloadMapping.sourcePath` must be
  repository-relative with `/` separators and no drive letter, leading slash, `.` or `..` segments.
  `payloadMapping.targetPath` must start with `{app}/` or `{tmp}/`, contain no `..` or backslash, and
  use non-empty segments. `excludePatterns` must not contain `..`.
- **Payload mapping**: `payloadMapping.sourcePath` must equal `sourceArtifact`, and profiles must match
  `applicableProfiles`. Two components may not map the same `targetPath` for the same profile.
- **Uniqueness of payload ownership**: PHP runtime `ext/*.dll` extensions are part of their PHP
  runtime directory payload rather than separate components, so each profile target is owned once.
- **Expected values are null while pending**: all 23 active production components have
  `expectedSize: null` and `expectedSha256: null`. Local observations are never copied into these
  fields. The retired `memcached` record also remains unapproved.
- **No invented facts**: unknown versions are recorded as `UNKNOWN`; unknown publisher/license data is
  `null` or explicitly marked as local evidence in the license/provenance text. No evidence string
  claims `independent:` unless independently verified (currently none do).
- **Exclusions mirror the installer payload**: configuration, credentials, data and cache files
  (for example `httpd.conf`, `my.ini`, MariaDB `data/*`, Composer `cache/*`, `auth.json`,
  `config.json`, Cmder `config/*`, WinSCP `WinSCP.ini`, `winscp.rnd`, `temp/*`) are excluded from
  component payloads.

## Inventory composition

24 records: 23 active (20 required, 3 optional) and 1 retired (`memcached`).

| Component ID | Version | Arch | Category | Profiles | Required | Lifecycle | Source artifact |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `adminer` | 5.4.2 | any | tool | all | required | ACTIVE | `home/adminer` |
| `apache-http-server` | 2.4.68 | x64 | web-server | all | required | ACTIVE | `runtime/apache` |
| `cmder` | 1.3.25.328 | x86 | tool | all | required | ACTIVE | `bin/cmder` |
| `composer` | 2.10.2 | any | tool | all | required | ACTIVE | `runtime/tools/composer` |
| `dashboard` | 0.2.0-beta | any | repository-content | all | required | ACTIVE | `home/dashboard` |
| `git-for-windows` | 2.55.0.windows.2 | x64 | tool | Full | optional | ACTIVE | `runtime/tools/git` |
| `lite-xl` | release-3.2.14-0-g8d604353a | x64 | tool | all | required | ACTIVE | `runtime/tools/lite-xl` |
| `mailpit` | 1.30.4 | x64 | tool | Full | optional | ACTIVE | `runtime/tools/mailpit` |
| `mariadb-server` | 11.8.8.0 | x64 | database | all | required | ACTIVE | `runtime/mariadb` |
| `memcached` | UNKNOWN | unknown | tool | — | optional | RETIRED | `runtime/tools/memcached` |
| `nodejs-22.23.1` | 22.23.1 | x64 | runtime | all | required | ACTIVE | `runtime/nodejs/node-v22.23.1-win-x64` |
| `php-8.2` | 8.2.32 | x64 | runtime | PHP82, Full | required | ACTIVE | `runtime/php/php82` |
| `php-8.3` | 8.3.32 | x64 | runtime | PHP83, Full | required | ACTIVE | `runtime/php/php83` |
| `php-8.4` | 8.4.23 | x64 | runtime | PHP84, Full | required | ACTIVE | `runtime/php/php84` |
| `php-8.5` | 8.5.8 | x64 | runtime | PHP85, Full | required | ACTIVE | `runtime/php/php85` |
| `putty` | 0.84 | x64 | tool | all | required | ACTIVE | `runtime/tools/putty` |
| `redis` | 8.8.0 | x64 | tool | Full | optional | ACTIVE | `runtime/tools/redis` |
| `scripts` | 0.2.0-beta | any | repository-content | all | required | ACTIVE | `scripts` |
| `templates` | 0.2.0-beta | any | repository-content | all | required | ACTIVE | `templates` |
| `uniwamp-application` | 0.2.0-beta | x86 | application | all | required | ACTIVE | `src/tmpbuild/bin/UniWamp.exe` |
| `uniwamp-application-icon` | 0.2.0-beta | any | asset | all | required | ACTIVE | `src/UniWamp_Icon.ico` |
| `vcpp-redistributable-x64` | 14.44.35211.0 | x86 | prerequisite | all | required | ACTIVE | `installer/redist/vc_redist.x64.exe` |
| `winscp` | 6.5.6 | x86 | tool | all | required | ACTIVE | `runtime/tools/winscp` |
| `wp-cli` | 2.12.0 | any | tool | all | required | ACTIVE | `runtime/tools/wp-cli` |

`all` = `PHP82;PHP83;PHP84;PHP85;Full`. `vcpp-redistributable-x64` is an x86 PE bootstrapper stub
carrying the x64 runtime and maps to `{tmp}/vc_redist.x64.exe`; its official redistribution
documentation is referenced in `BR08-C1-version-evidence.md` but approvals remain pending. The three
active Full-only optional components are Git for Windows, Mailpit and Redis.

`memcached` is `RETIRED`: the operator decision excludes it from the initial beta release payload.
The record is retained for history and audit; the installer payload declaration and directory entry
were removed in `installer/UniWamp.Common.issinc` (the workspace still contains only
`runtime/tools/memcached/.gitkeep`, which is no longer a release input).

## Local observation output

`scripts/Get-UniWampDependencyInventory.ps1` takes an explicit `-InputRoot`, `-InventoryPath` and
disposable `-OutputPath`, and refuses to overwrite the inventory, schema, distribution manifest or
anything inside `installer/integrity`. It is read-only: no dependency binary is executed, and it
skips excluded directory patterns, reparse points and credential/data files. Output is
deterministically sorted by `componentId` and contains no absolute paths or timestamps:

- `schemaVersion`, `kind` (`uniwamp-dependency-observation`), `inventorySchemaVersion`,
  `releaseCandidate`, `componentCount`, `retiredComponentCount`, `components[]`.
- Per component: `componentId`, `present`, `sourceArtifact`, `observedSize`, `observedSha256`,
  `verificationMethod`, `observedVersion`, `observedArchitecture`, `signatureStatus`,
  `signerSubject`, `missingPrimaryArtifact`.

Retired components are not emitted in `components[]`; `retiredComponentCount` records how many were
excluded. Directory payloads use `directory-tree-sha256`: SHA-256 over UTF-8 lines
`<relative-path>|<size>|<file-sha256>\n`, sorted case-insensitively, with excluded paths omitted.
File size/hash are collected for single-file payloads. Version identification uses passive
`FileVersionInfo` metadata; architecture uses PE machine headers (`0x8664` x64, `0x14c` x86,
`0xAA64` arm64, otherwise `unknown`); signature status uses `Get-AuthenticodeSignature` when
available. Observation records contain no approval fields.
