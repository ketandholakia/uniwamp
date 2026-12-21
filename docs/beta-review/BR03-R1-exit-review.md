# BR03-R1 — Final Source Acceptance and Exit Review

Scope: BR03-R1 final closure reviewed on top of checkpoint
`3b9d0138cd47fe6dd53c299c16290460449e7687` (`main`). Details:
`BR03.md`, `BR03-test-matrix.md`, `BR03-migration-recovery.md`, `BR03-exit-review.md`.

## What BR03-R1 closed during qualification

- Completed the 7 unfinished BR03 test bodies in `src/tests/Test.UniWamp.ConfigGenerator.pas`.
- Made the deterministic doubles `TFakeConfigPersistence` and `TMemoryMariaDbSecretStore` plain
  `TObject`s with manual interface methods (non-refcounted), eliminating an invalid-pointer
  double-free that had errored all BR03 tests.
- Fixed the relative-path test fixture's JSON escaping and the credential-operation-order test's
  second scenario setup.
- Verified `tests/ConfigHarness.dpr` `MalformedConfigRecovery` assertions match the
  reject-and-preserve contract; no other harness regression assertions were weakened.
- Completed documentation: `BR03.md`, `BR03-test-matrix.md`, `BR03-migration-recovery.md`,
  `BR03-exit-review.md`, `BR03-R1-exit-review.md`, `register.md`, `NATIVE-QUALIFICATION.md`.

## Final closure verification (2026-12-21, final source/test tree)

Repository identity: `HEAD = 3b9d0138cd47fe6dd53c299c16290460449e7687` (`main`); BR03-R1 changes
are uncommitted on top of that checkpoint. No BR03 source/test file changed after the previous
97/97 run except the closure edits listed below.

| Check | Command | Result |
| --- | --- | --- |
| App build | `dcc32 UniWamp.dpr -B -Q -UCore -UUi -Ebuild-check` | exit 0, 0 errors, 24,963 lines |
| DUnitX rebuild | `dcc32.exe -Q -E...\src\tests -NU...\src\tests -I/-U/-R <DUnitX> .\tests\UniWampTests.dpr` | exit 0, 0 errors, 49,679 lines |
| DUnitX runs | `./tests/UniWampTests.exe` (5 runs) | 102 found / 102 passed / 0 failed / 0 errored / 0 skipped each run, exit 0 |
| Runner self-tests | `--self-test-failed-assertion`, `--self-test-test-exception`, `--self-test-runner-exception`, `--self-test-zero-tests`, `--self-test-zero-tests --allow-zero-tests` | exit codes 1, 1, 2, 3, 0 |
| Harness builds | `dcc32.exe` for `ConfigHarness.dpr`, `RegTest.dpr`, `ProcessHarness.dpr` | all exit 0 (8,571 / 5,166 / 28,671 lines) |
| Smoke | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests/smoke.ps1` | exit 0, layout smoke test passed |
| Diff / manifest | `git diff --check`; `git diff --quiet -- installer/distribution-manifest.json` | exit 0; exit 0 (manifest unchanged) |
| Harness runtime | not rerun on final tree | previous sandbox restriction evidence remains: `ReplaceFile`/registry `Access is denied` (environmental, NQ-14..NQ-18) |

## T25 / T40 final closure

Reviewed the remaining partial scenarios and closed deterministic source coverage:

- **No new plaintext backup (T25 aspect / T38)** — `SaveInternal` passes an empty backup name
  whenever the on-disk configuration still contains a legacy credential and removes a stale
  plaintext `.bak` after successful persistence. New
  `TestCredentialMigrationCreatesNoPlaintextBackup` proves migration requests no backup, deletes a
  pre-existing plaintext `.bak`, and a later normal save rotates a sanitized backup without the
  legacy password or key. `TFakeConfigPersistence` now emulates backup rotation on successful
  writes.
- **Protected credential unavailable after move (T40 aspect)** — fixed two source gaps:
  `Core.UniWamp.Secrets.pas` adds `HasUnavailableMariaDbRootPassword` to detect an existing but
  undecryptable protected credential even when `install.hash` matches the current path, and
  `Core.UniWamp.Config.pas` now preserves/appends the portability hint even when a migration
  message was already set. New
  `TestUnavailableProtectedCredentialAfterMoveShowsPortabilityHint` (corrupt protected credential
  file with matching marker) and
  `TestMigratedConfigWithUnavailableCredentialKeepsPortabilityHint` (moved legacy config with
  mismatch marker) prove the hint appears, config is untouched and the credential file is
  preserved.
- **Portability path coverage (T40)** — new `TestUnicodeAndSpaceInstallRootPathsMigrate` proves
  Unicode/space roots migrate and round-trip; new `TestExternalWwwPathsPreserved` proves genuine
  legacy vhosts move while external `D:\ExternalProject\www` and nested `\www\site` paths are
  preserved.
- **Remaining gap** — only native cross-machine DPAPI blob transfer and native environment
  qualification remain (`NQ-18`, alongside `NQ-14..NQ-17`). No source-level data-preservation
  defect remains deferred as an environmental limitation.

## Scratch cleanup

- Removed confirmed agent-generated disposable logs from `tmp/b03run/` (8 files:
  `ch-build.log`, `ch-run.log`, `out.txt`, `ph-build.log`, `ph-run.log`, `probe.txt`,
  `rg-build.log`, `rg-run.log`) and removed the directory.
- Removed this run's 15 temporary logs under `tmp/final-*.log` and `tmp/b03run-final-*.log`.
- No required qualification evidence was removed; all evidence is recorded in this document.

## Final verdict

**BR03-R1 SOURCE ACCEPTED — NATIVE QUALIFICATION DEFERRED**

1. BR00–BR02 checkpoint SHA: `3b9d0138cd47fe6dd53c299c16290460449e7687`.
2. Final lifecycle contract: `LoadOrCreate` True only when migration applied/persisted; `Writable`
   only for missing-created/current/migrated; callers use `Writable`.
3. SetDefaults safety: cannot authorize saving over an existing or rejected file; only authorizes
   a free destination.
4. RelativePathMigration root cause: D — sandbox denies atomic `ReplaceFile` (Win32 5); migration
   detection/path resolution verified with deterministic persistence.
5. Credential migration ordering: read -> write if needed -> readback verify -> config write;
   order pinned by `TestCredentialMigrationOperationOrder`.
6. Recovery/conflict: interrupted migrations retry deterministically without rewriting a matching
   stored credential; conflicting protected value is never overwritten and the conflict is
   reported; rejected files are preserved without `.bak` or destructive retry.
7. BR03-T01..T40: 40 PASS deterministic source coverage; BR03-T25 and BR03-T40 closed by the five
   new deterministic tests above; native NQ-14..NQ-18 remain open.
8. DUnitX discovery/execution: 102 found, 102 passed, 0 failed, 0 errored, 0 skipped (existing 62,
   new BR03 40, combined 102); five consecutive repeats exit 0 on the final tree.
9. Native qualification requirements: NQ-14..NQ-18 in `NATIVE-QUALIFICATION.md`.
10. BR04 eligibility: BR03-R1 source work is complete and eligible for review; BR04 has not been
    started.

Documentation-only edits after the final source checks (this review, matrix, register,
NATIVE-QUALIFICATION and `.mlai/CONVENTIONS.md`) do not change build or test inputs; verification
above was executed on the final source and test revision.
