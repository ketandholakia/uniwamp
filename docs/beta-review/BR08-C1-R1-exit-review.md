# BR08-C1-R1 — Exit Review

Date: 2026-12-23. Repository: `U:\ketan\github\uniwamp`, branch `main`.
Base HEAD: `dcfce4431972e273a42a1b34d2efa11e94d5a3e2` (BR08-B checkpoint).
Status: uncommitted for operator review; local checkpoint commit created after verification.

Verdict: **BR08-C1 SOURCE COMPLETE — DEPENDENCY APPROVALS PENDING**
(unchanged; BR08/23 remains **OPEN**).

## Operator decisions applied

1. BR08-C1 source implementation accepted; R1 continues reconciliation and checkpointing only.
2. Memcached is excluded from the initial beta release: `memcached` is `RETIRED` in the inventory
   (history and approval fields retained, no active profiles), removed from the installer payload
   declaration in `installer/UniWamp.Common.issinc`, and excluded from observations, eligibility
   and accounting. `runtime/tools/memcached/.gitkeep` remains in the workspace but is no longer a
   release input.
3. VC++ redistributable requirement retained: `vcpp-redistributable-x64` stays active and required
   in every profile; its version is now identified from local PE resources.

## Schema and data changes

- `installer/integrity/dependencies.schema.json`: `$id` `dependencies-1.1.json`; `schemaVersion`
  enum `["1.0","1.1"]`; optional `lifecycleStatus` (`ACTIVE` default, `RETIRED`) and
  `retirementReason` (string or null). Schema 1.0 rejects lifecycle fields; a retired record must
  have no active profiles, must not be required and must not be approved.
- `installer/integrity/dependencies.json`: `schemaVersion` `1.1`, `inventoryVersion` `1.1`,
  24 records = 23 active (20 required, 3 Full-only optional) + 1 retired (`memcached`,
  `applicableProfiles: []`, `required: false`, `retirementReason` recorded, `componentVersion`
  retained as `UNKNOWN`). All 23 active components remain `PENDING` for technical and
  redistribution approval with `expectedSize`/`expectedSha256` null.
- Version identity updated from evidence (`BR08-C1-version-evidence.md`): `vcpp-redistributable-x64`
  `14.44.35211.0`, `dashboard`/`scripts`/`templates`/`uniwamp-application-icon` `0.2.0-beta`.
  Active components with `UNKNOWN` version: 0.
- `docs/beta-review/inventory/BR08-dependency-approvals.csv` (24 rows) and
  `BR08-component-reconciliation.csv` (33 rows) reconciled to the R1 inventory; both parse cleanly
  (0 malformed rows).
- `installer/UniWamp.Common.issinc`: Memcached payload declaration and directory entry removed
  (installer profile verifier and validation updated, including negative control NC13).

## Reconciliation of counts (unique vs profile-specific)

| Measure | Count |
| --- | --- |
| Inventory records | 24 |
| Active components | 23 |
| Retired components | 1 |
| Unique active components with pending technical approval | 23 |
| Unique active components with pending redistribution approval | 23 |
| Unique active components with missing approved `expectedSha256` | 23 |
| Unique active components with missing independent provenance evidence | 23 |
| Unique active components with missing verified redistribution evidence | 23 |
| Unique active components with `UNKNOWN` version | 0 |
| Unique retired component with `UNKNOWN` version | 1 (`memcached`) |

Per-profile pending counts repeat shared components: 16 common required components appear in all 5
profiles, each PHP runtime in 2 profiles, and the 3 Full-only optionals in 1 profile. `All` is an
aggregate over the five profiles and is not a sum of unique components. Eligibility counts 2 policy
checks per applicable component (`PHP82`–`PHP85`: 17 × 2 = 34; `Full`: 23 × 2 = 46;
`All`: 34 × 4 + 46 = 182). Compare adds the missing approved-hash check for present components
(23 × 3 = 69 in `All`/`Full`; 17 × 3 = 51 per PHP profile).

## Verification results (this tree, R1)

| Check | Command | Result |
| --- | --- | --- |
| PowerShell syntax | `Parser::ParseFile` on `Get-UniWampDependencyInventory.ps1`, `Test-UniWampDependencies.ps1`, `verify-br08-dependencies.ps1`, `verify-br08-installer-profiles.ps1` | 4/4, 0 parse errors |
| Synthetic regression suite | `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify-br08-dependencies.ps1 -RepoRoot .` | 43 found, 43 passed, 0 failed; exit 0 |
| Inventory validation | `... Test-UniWampDependencies.ps1 -Mode Inventory` | exit 0; 24 records (23 active: 20 required, 3 optional; 1 retired); TECHNICAL APPROVED=0 PENDING=23; REDISTRIBUTION APPROVED=0 PENDING=23 |
| Local observation | `... Get-UniWampDependencyInventory.ps1 -InputRoot . -OutputPath <temp>/observe.csv` | exit 0; 23 components observed, 1 retired excluded, all 23 present |
| Compare, observation mode | `... Test-UniWampDependencies.ps1 -Mode Compare -Profile <profile> -ObservationPath <temp>/observe.csv` | exit 2; 0 errors; pending 69 (`All`/`Full`), 51 (PHP82–85); 0 warnings |
| Eligibility, no observation | `... Test-UniWampDependencies.ps1 -Mode Eligibility -Profile <profile>` | exit 2; 0 errors; pending 182 (`All`), 34 (PHP82–85), 46 (`Full`); 0 warnings |
| Eligibility, with observation | `... Test-UniWampDependencies.ps1 -Mode Eligibility -Profile <profile> -ObservationPath <temp>/observe.csv` | exit 2; 0 errors; pending 182 (`All`), 34 (PHP82–85), 46 (`Full`); 0 warnings |
| Invalid observation / defaults | Compare with CSV observation → exit 1; Compare with no observation → exit 3; Eligibility default `All` → exit 2 | as stated |
| BR08-B installer verifier | `... scripts/verify-br08-installer-profiles.ps1 -RepoRoot .` | 30 found, 30 passed, 0 failed; exit 0 |
| BR08-B negative controls | `... scripts/verify-br08-installer-profiles.ps1 -NegativeControls` | 43 found, 43 passed, 0 failed; exit 0 |
| Installer validation | `installer/build-installer.bat validate` | 30 found, 30 passed, 0 failed; exit 0 |
| CSV validation | `Import-Csv` on both CSVs | 33×11 and 24×20; 0 malformed |
| Delphi baseline | `src/tests/UniWampTests.exe` | 361 executed, 361 passed, 0 failed, 0 errored; exit 0 (Delphi sources unchanged) |
| Manifest unchanged | `sha256sum installer/distribution-manifest.json`; `git diff --quiet -- installer/distribution-manifest.json` | `f0261925cd3f7091df1478d4dc9a7f931aa041005c2bdc59a7687c892e90c16d`; exit 0 |
| Whitespace | `git diff --check` | exit 0 |

Correctly blocked eligibility (exit 2) on the production inventory is the expected state while
approvals are pending; validator correctness is shown by 0 errors in every mode and 43/43 synthetic
scenarios. No Delphi source files changed, so the 361-test baseline is preserved.

## TASK review notes

- T30 and the exit-code contract (T38, T42, T43): wrapper forwards omitted, explicit and empty
  optional arguments; integrity failure with pending approvals returns 1 (not masked), unsupported
  schema/invocation returns 3, pending returns 2, valid returns 0. Confirmed.
- T39: paths containing spaces and Unicode are handled by observer and comparer. Confirmed.
- T40–T42: missing approval evidence and prerequisites rejected; integrity mismatch not masked by
  pending approvals; unsupported observation schema and invalid Get input rejected. Confirmed.

## Documents updated

- `docs/beta-review/BR08-C1-dependency-model.md`
- `docs/beta-review/BR08-C1-provenance-policy.md`
- `docs/beta-review/BR08-C1-profile-coverage.md`
- `docs/beta-review/BR08-C1-test-matrix.md`
- `docs/beta-review/BR08-C1-version-evidence.md`
- `docs/beta-review/BR08-C1.md`
- `docs/beta-review/BR08-C1-R1-exit-review.md` (this file)
- `docs/beta-review/inventory/BR08-dependency-approvals.csv`
- `docs/beta-review/inventory/BR08-component-reconciliation.csv`
- `docs/beta-review/register.md` (BR08/23 remains OPEN)
- `README.md`, `docs/beta-review/BR08-B-profile-matrix.md` (Memcached retirement note)

## Open items

- BR08/23 stays **OPEN**: independent technical and redistribution approval evidence for all 23
  active components must be recorded by the operator before any profile is release-eligible.
- VC++ redistributable publisher evidence and Microsoft redistribution terms still require
  operator-approved evidence; Memcached remains retired with history retained.
- Inno Setup compilation was not run (`ISCC.exe` absent); native installer qualification deferred.
- BR08-C2 has not been started and must not start while approvals are pending.
