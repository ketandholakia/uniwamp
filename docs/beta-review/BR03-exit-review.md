# BR03 — Exit Review

Scope: BR03 Configuration Lifecycle and Migration Qualification, implementation review on top of
checkpoint `3b9d0138cd47fe6dd53c299c16290460449e7687` (BR00–BR02, `main`). Working-tree changes
remain uncommitted for review.

## Findings addressed

| Finding | Status | Resolution |
| --- | --- | --- |
| BR03/06 | Implemented — deterministic tests pass locally; native qualification deferred | Credential migration now resolves existing protected state, writes the credential only when required, verifies readback, and preserves the legacy key/version on any failure so a later load retries. Sanitized configuration is written only after successful storage. |
| BR03/07 | Implemented — deterministic tests pass locally; native qualification deferred | Migration ordering is secret read -> secret write (if required) -> readback verification -> sanitized config write, with an explicit failure branch that sets `LastMigrationFailed`, read-only state and an error message instead of claiming success. |

## Lifecycle contract summary

- `LoadOrCreate` returns True only when a legacy migration was applied and persisted; otherwise
  False with state exposed in `LoadState`/`Writable`/`LastMigrationFailed`/`LoadError`.
- `Writable` is true only for `clsMissingCreated`, `clsCurrent` and `clsLegacyMigrated`.
- Callers (`MainForm`, `ScriptManagerForm`) branch on `Config.Writable`, not on the migration
  boolean.
- `SetDefaults` never makes an existing/rejected file writable.
- Future schema, malformed JSON, invalid version and non-object root are rejected read-only and
  preserved byte-for-byte (plus `.invalid` diagnostic copy for malformed/non-object); no `.bak`,
  persistence or secret-store mutation occurs.
- External schema change before Save is refused.
- Relative path migration root cause: sandbox denial of `ReplaceFile` (Win32 error 5) during
  atomic save; migration detection and path normalization are correct (deterministic-fake tests
  pass) and production atomic writes were not weakened.

## Tests

- 35 new BR03 tests added to registered unit `src/tests/Test.UniWamp.ConfigGenerator.pas`
  (`TBR03ConfigCompatibilityTests` 20, `TBR03CredentialMigrationTests` 9,
  `TBR03MigrationRecoveryTests` 6). Existing 62 tests unchanged.
- Matrix: `BR03-test-matrix.md` — BR03-T01..T40: 38 PASS, 2 PARTIAL (native gaps NQ-17/NQ-18).

## Final verification evidence (2026-12-20 UTC)

| Command | Result |
| --- | --- |
| App build (`dcc32 UniWamp.dpr -B`) | 0 errors (hints only) |
| DUnitX project rebuild | 0 errors |
| Complete DUnitX suite | 97 found / 97 passed / 0 failed / 0 errored / 0 skipped, exit 0 |
| Repeat deterministic migration suite 5x | all 5 runs exit 0 |
| Runner exit-code self-tests | failed assertion 1, test exception 1, runner exception 2, zero tests 3, allow-zero 0 (all expected) |
| ConfigHarness / ProcessHarness / RegTest builds | exit 0 each |
| ConfigHarness run | exit 1 — fails at `RelativePathMigration` when real `ReplaceFile` is denied by sandbox; `MalformedConfigRecovery`/`CurrentConfigDoesNotMigrate`/`UnknownThemeStylePersistsWithoutMigration` ran |
| ProcessHarness run | exit 1 — sandbox `Access is denied` (5) |
| RegTest run | exit 1 — sandbox denies `ReplaceFile`/HKCU writes; isolation cases pass |
| `tests/smoke.ps1` | passed |
| `git diff --check` | clean (LF/CRLF warning only) |
| `installer/distribution-manifest.json` | unchanged (`git diff --quiet` exit 0) |

Not rerun: native Windows qualification under a normal filesystem/DPAPI environment; the
PowerShell `ReplaceFile` probe hit the approval timeout and was not retried. Native items are
tracked in `docs/beta-review/NATIVE-QUALIFICATION.md`.

## Verdict

**BR03-R1 SOURCE ACCEPTED — NATIVE QUALIFICATION DEFERRED**, subject to the native items NQ-14..NQ-18
remaining open and tracked. BR03-T25 and BR03-T40 remain PARTIAL pending native execution.
