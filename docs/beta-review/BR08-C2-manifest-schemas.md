# BR08-C2 — Manifest record schemas

All new records are versioned JSON documents with `schemaVersion "1.0"`,
UTF-8 without BOM, stable property ordering (insertion-ordered construction),
stable ordinal file ordering, no timestamps, no absolute machine-specific paths
in any record, and no credentials or private configuration.

## The four integrity records

| # | Record | Kind marker | Producer | Schema |
|---|---|---|---|---|
| 1 | Approved dependency inventory | (BR08-C1, no kind marker) | authoritative repository document | `dependencies.schema.json` 1.0/1.1 (existing) |
| 2 | Build artifact inventory | `build-artifacts` | `scripts/New-UniWampBuildInventory.ps1` | `build-artifacts.schema.json` |
| 3 | Effective installer payload manifest | `payload` | `scripts/New-UniWampPayloadManifest.ps1` | `payload-manifest.schema.json` |
| 4 | Final distribution artifact manifest | `distribution` | `scripts/New-UniWampDistributionManifest.ps1` | `distribution-manifest.schema.json` |

## Product identity block (records 2–4)

`product`: `name` (const UniWamp), `semanticVersion`, `displayVersion`,
`numericVersion`, `candidateDesignation` (pre-release segment, `beta` for
`0.2.0-beta`), `sourceRevision` (git commit of the root, or the all-zero
constant when git is unavailable — synthetic fixtures). Identity is parsed
from the authoritative `installer/UniWamp.Version.issinc` `#define` macros
with the same contract as the BR08-B identity audit.

## Build artifact inventory (record 2)

- Policy artifacts = dependency components whose `payloadMapping.sourcePath`
  is under `src/` (today: `uniwamp-application`, `uniwamp-application-icon`).
- Each artifact: `artifactId`, `relativePath` (normalized repo-relative),
  `sizeBytes`, `sha256` (lowercase), `artifactRole` (component category),
  `dependencyComponentId`, `version` (release display version).
- Missing required artifact → pending (exit 2). Undeclared `*.exe` in the
  build output directory → error (exit 1).
- `upstreamBindings` embeds the SHA-256 of the dependency inventory document.

## Effective installer payload manifest (record 3)

Per profile. Entries are per-file:

- `relativePath` — payload-relative install path (`{app}/` prefix removed).
- `sizeBytes`, `sha256`, `componentId`, `artifactRole`.
- `installTargetPath` — `{app}/...` or `{tmp}/...` as mapped.
- `targetStage` — `app` (installed payload) or `tmp` (installer-embedded,
  extracted only to the Inno Setup temp stage, e.g. `vc_redist.x64.exe`).
- `sourceRelativePath` — repository-relative source file the digest was
  computed from (present for dependency-mapped entries; build-inventory
  entries carry the artifact digest already).

Exclusions are recorded explicitly in `excludedEntries` with `relativePath`,
`reason`, `componentId`. Reason enum: `mapping-exclusion`, `private-key`,
`credential-file`, `user-data`, `recovery-artifact`, `log-file`,
`temporary-file`, `git-metadata`, `test-executable`, `retired-component`.

`statistics`: `fileCount`, `totalBytes`, `excludedCount`, `componentCount`.

`upstreamBindings`: dependency inventory + build artifact inventory SHAs.

Profile runtime contract: single-PHP profiles must include exactly their
`php-8.x` component; `Full` must include all four; violations are errors
(exit 1). RETIRED components (Memcached) are never included even with a stale
mapping; the exclusion is recorded with reason `retired-component`.

## Final distribution artifact manifest (record 4)

Per profile:

- `upstreamBindings`: dependency inventory, build artifact inventory and
  payload manifest — each bound by exact-document SHA-256.
- `finalArtifact`: `expectedFileName` (derived `UniWamp-<semantic>-<Profile>-x64.exe`),
  `fileName`, `relativePath`, `present`, `sizeBytes`, `sha256`,
  `signingStatus` (enum `unsigned`; no signing is authorized).
- `statistics`: `payloadFileCount`, `payloadTotalBytes` from the bound payload.
- `releaseEligible` is true only for a clean Release-mode generation;
  `testOnly` is true for every SyntheticTest record.

## Schema-version compatibility

Dependency inventory `schemaVersion` `1.0`/`1.1` accepted (BR08-C1 model).
New records accept only their own `schemaVersion` `1.0`; any other value is
the unsupported-schema class (exit 3).

## Legacy tracked manifest compatibility

`installer/distribution-manifest.json` (legacy `schemaVersion 1`, still
`v0.2.0-alpha` identity) is untouched and remains the BR08-E installer-build
reference for this phase. The new pipeline is additive: no existing consumer
(`installer/GenerateDistributionManifest.ps1`, `tests/run-all.ps1`,
`tests/verify-br01-native.ps1`, BR08 verifiers) reads the new records.
Migration strategy: the legacy manifest is regenerated/replaced only when the
operator moves release identity forward and the compiled-installer comparison
(BR08-E) can validate a new manifest against actual installer bytes.
