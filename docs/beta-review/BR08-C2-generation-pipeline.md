# BR08-C2 — Generation pipeline and modes

Shared library: `scripts/UniWamp.Manifest.Common.ps1` (dot-sourced by all tools).

## Exit-code semantics (preserved from BR08-B/BR08-C1)

| Code | Meaning | Examples |
|---|---|---|
| 0 | requested validation passed | clean generation; VerifyChain with no drift |
| 1 | integrity or validation failure | altered artifact (T09/T31), unsafe paths (T21/T22), duplicate destinations (T19/T20), schema-structure invalid |
| 2 | approval or prerequisite missing | pending approvals (T13/T14), missing dependency source (T12), missing build artifact (T07), missing final installer in Release (T29), development/synthetic evidence presented to Release (T36/T37) |
| 3 | unsupported invocation or schema | unknown mode/profile/architecture (T11), invalid schemaVersion (T28), refusal to overwrite a protected production document (T39) |

Errors always dominate pendings; integrity failures are never masked by
pending approval status (suite case T41-class behavior carried over from C1).

## Generation modes

- **Development** — observed inventory over the working tree; pending
  dependency evidence allowed; records marked `releaseEligible: false`;
  staged diagnostics written under `installer/integrity/staging/`
  (untracked). This is the only mode that writes a diagnostic record when
  pendings exist.
- **SyntheticTest** — isolated fixture root via `-RootPath`; all outputs
  marked `testOnly: true`, `releaseEligible: false`; never grants production
  eligibility; never written when pendings exist.
- **Release** — requires production-authoritative inputs, complete
  applicable dependencies, approval + redistribution evidence per component
  (technical APPROVED, redistribution APPROVED, expectedSha256, version,
  license identifier/evidence, provenance), actual final artifact bytes with
  the exact established file name, and mode-consistent upstream records.
  Development/SyntheticTest upstream evidence is rejected (pendings → exit
  2). Blocked today: every profile returns exit 2.

Mode names, profile names (`PHP82|PHP83|PHP84|PHP85|Full`) and architecture
(`x64` only) are validated manually; unknown values exit 3.

**BR08-C3 amendment — Release production anchoring:** Release mode additionally
requires the observation root to be the authoritative repository that hosts the
tooling, the dependency inventory to be the authoritative
`installer/integrity/dependencies.json` (parameter substitutions rejected), and
every upstream path (build inventory, payload manifest, final artifact, output)
to resolve inside the authoritative repository. Any violation exits 3 before any
record is written, so no fixture can feed a release record. SyntheticTest and
Development remain fixture-capable by design.

**Staging diagnostics** under `installer/integrity/staging/` are excluded by a
narrow `.gitignore` rule (schemas and the dependency inventory stay tracked).
`Test-ManifestRecordFreshness` classifies staged records fresh/stale/broken by
recomputing their upstream bindings; stale diagnostics are reported, never
silently presented as current.

## Exact commands (current execution evidence)

```powershell
# development observation chain (real repository)
powershell -File scripts/New-UniWampBuildInventory.ps1 -Mode Development
powershell -File scripts/New-UniWampPayloadManifest.ps1 -Mode Development -Profile PHP82
powershell -File scripts/New-UniWampDistributionManifest.ps1 -Command Generate -Mode Development -Profile PHP82

# synthetic end-to-end (isolated fixture root)
powershell -File scripts/New-UniWampBuildInventory.ps1 -Mode SyntheticTest -RootPath <fixture>
powershell -File scripts/New-UniWampPayloadManifest.ps1 -Mode SyntheticTest -Profile PHP82 -RootPath <fixture> -BuildInventoryPath <build.json>
powershell -File scripts/New-UniWampDistributionManifest.ps1 -Command Generate -Mode SyntheticTest -Profile PHP82 -RootPath <fixture> -BuildInventoryPath <build.json> -PayloadManifestPath <payload.json> -FinalArtifactPath <installer.exe>

# chain re-verification (detects upstream drift, entry drift, artifact drift)
powershell -File scripts/New-UniWampDistributionManifest.ps1 -Command VerifyChain -Mode <mode> -RootPath <root> -ManifestPath <distribution.json>

# release eligibility (currently blocked by design)
powershell -File scripts/New-UniWampPayloadManifest.ps1 -Mode Release -Profile PHP82   # exit 2
powershell -File scripts/New-UniWampDistributionManifest.ps1 -Command Generate -Mode Release -Profile PHP82   # exit 2
```

Output paths default to `installer/integrity/staging/` with
`build-artifacts.<mode>.json`, `payload-manifest.<mode>.<profile>.json`,
`distribution-manifest.<mode>.<profile>.json`; every `-OutputPath` is
honored. Staging outputs are untracked working-tree files left for operator
review.

## Emit policy (T38 preservation contract)

All validation happens before any write. Errors never write. Pendings write
only in Development mode, and never overwrite an existing record at the
output path (a prior valid output is preserved and the run exits 2).
SyntheticTest and Release never write with pendings.

## Protected production documents

`Write-ManifestJsonFile` refuses (exit 3) to write, from any mode or fixture
root, any of: `installer/distribution-manifest.json`,
`installer/integrity/dependencies.json`, `installer/integrity/*.schema.json`.
Protection is anchored to the repository that physically hosts the library —
a caller-supplied fixture root cannot redirect the guard (this was a real
defect found and fixed during development; see exit review).

## Payload safety policy

Derived payload = dependency `payloadMapping` enumerations, then:

1. `excludePatterns` from the mapping (same precedence as the ISS sources).
2. Mandatory safety policy (`Get-ManifestSafetyExclusionReason`) — private
   keys (`*.pem|.key|.p12|.pfx|.jks|id_rsa*|...`), credential files
   (`auth.json`, `credentials*`, `*.htpasswd`, `.env*`, `secrets/`),
   user data (`www/`, `databases/`, `backups/`, `*.dump`, `*.rdb`,
   `ibdata*`), recovery artifacts (`recovery/`, `*.journal`, `*.recovery`,
   `*.rollback`), logs (`*.log`, `logs/`), temporaries (`tmp/`, `temp/`,
   `*.tmp`, `*.bak*`), git metadata (`.git*`), test executables
   (`*tests.exe`, `*test.exe`).
3. Case-insensitive destination collision detection per target stage —
   duplicates are errors, never silent overrides.

Reparse-point files are rejected (exit 1). Calibrations against the real
runtime tree are documented in `BR08-C2-exit-review.md` (schema `*.sql`
scripts and `*password*` hashing plugins are payload, not data/credentials).

Optional `-StagingRoot` compares observed staged contents against the
expected payload: unexpected staging files, missing files and staged content
drift are errors (T23).

Actual compiled installer payload comparison remains BR08-E work; record 3
is the expected/derived payload, not a compiled-archive inventory.
