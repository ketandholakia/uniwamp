# BR05 Exit Review

Verdict: **BR05 SOURCE ACCEPTED — NATIVE QUALIFICATION DEFERRED**.

Checkout: `U:\ketan\github\uniwamp`, branch `main`, HEAD `7f24f28210020a902d56bdcc896892aab7dfbab9` plus uncommitted BR05 changes (no commit, push, reset or clean performed, per instructions). Distribution manifest unchanged; no installer/redist modification; no configuration schema change.

## Required verdict report

1. **BR04 checkpoint verification** — BR04-R1 source checkpoint remains intact; `Core.UniWamp.ServiceLifecycle.pas` user operation gate extended with maintenance ownership while preserving service ownership/credential protections; all preserved tests (154 baseline) pass.
2. **BR05/11 PHP switching status** — Implemented and verified deterministically: transactional staged switch with durable journal, config backup/restore, generated-file restoration, selection restore (memory + disk), cancellation before/after mutation, owned Apache stop/start/readiness rollback, cleanup-pending and primary/secondary error reporting. Live real PHP switch deferred (NQ-25).
3. **BR05/16 package restoration status** — Implemented and verified deterministically: SHA-256 snapshot creation/verification, metadata/corruption/containment rejection, staged restore with previous-destination preservation, journaled package promotion, rollback after destination rename, missing-backup safe failure, idempotent recovery. Real filesystem fault injection deferred (NQ-26).
4. **Interrupted-operation recovery** — Journal protocol with fail-closed validation (malformed, unsupported version, invalid path, unknown phase, conflict), startup recovery before automatic save/generation, UI blocking with operator guidance, cleanup-failure retention and retry, repeated recovery no-op. Process-kill simulation across every durable phase deferred (NQ-27); interactive startup UI deferred (NQ-28).
5. **Last known-good state preservation** — Previous configuration backup, previous generated directory, previous destination/backup directories and foreign sibling directories are preserved; failures restore prior state or retain artifacts with explicit recovery-required reporting. No known data-preservation defect remains in source.
6. **Rollback failure handling** — Rollback failure sets `RollbackComplete=False, RecoveryRequired=True`, retains recovery artifacts/journal, keeps primary error and reports secondary rollback error; cleanup failures are reported in `CleanupError` and keep the journal.
7. **Final DUnitX counts** — Existing regression tests 154; new BR05 tests 62; combined 216 found / 216 passed / 0 failed / 0 errored / 0 ignored / 0 leaked (exit 0). Five consecutive runs 216/216 (exit 0). Build `src/build.bat` 0 errors / 20 warnings (exit 0). Runner self-tests exit codes: 1, 1, 2, 3, 0 as designed. ConfigHarness/ProcessHarness/RegTest builds exit 0; `tests/smoke.ps1` passed exit 0; `git diff --check` exit 0; manifest diff exit 0.
8. **Complete 60-scenario matrix disposition** — See `BR05-test-matrix.md`: 43 PASS, 16 PARTIAL, 1 DEFERRED; every scenario maps to a registered test or explicit NQ item.
9. **Native qualification requirements** — New items NQ-25..NQ-29 added to `NATIVE-QUALIFICATION.md` (live runtime switch, filesystem fault injection, process-kill crash/restart recovery, interactive UI/worker checks, `ReplaceFile` success-path verification). Preserved NQ-01..NQ-24 remain open.
10. **BR06 eligibility** — BR05 source is ready for BR06 only after native qualification NQ-25..NQ-29 (and prior deferred NQs) are scheduled; no BR06 work was started.

## Changes and notable choices

- Recovery/switch logic lives in new `Core.UniWamp.Recovery.pas` and `Core.UniWamp.PhpSwitchTransaction.pas`; Runtime/UI/PackageManager/ConfigGenerator/ServiceLifecycle are wired to them.
- `Core.UniWamp.AtomicFile.pas` now falls back to `MoveFileEx(REPLACE_EXISTING)` (preserving backup copy) only when `ReplaceFile` fails; this was required because the development sandbox denies `ReplaceFile` with error 5, and it keeps same-volume atomic replacement while retaining the primary implementation on native hosts (verify path in NQ-29). **Superseded by BR05-R1**: the unconditional fallback was removed as unsafe (destination security descriptor/owner/attributes/streams lost, original error masked, backup copy unverified). See `BR05-atomic-file-review.md` and `BR05-R1-exit-review.md`; NQ-29 updated and NQ-30 added.
- Test method labels `BR05_T01..T48` are internal sequential names and do not equal scenario IDs; the authoritative mapping is `BR05-test-matrix.md`.

## Test evidence

- `cd src && ./build.bat` → 0 Error(s), 20 Warning(s), exit 0.
- `cd src && ./test.bat` → Tests Found 216, Tests Passed 216, Tests Failed 0, Tests Errored 0, exit 0.
- `tests/UniWampTests.exe` ×5 → 216/216 each, exit 0.
- Runner self-tests: `--self-test-failed-assertion` exit 1; `--self-test-test-exception` exit 1; `--self-test-runner-exception` exit 2; `--self-test-zero-tests` exit 3; `--self-test-zero-tests --allow-zero-tests` exit 0.
- Harness builds: `tests/build-config-harness.bat`, `tests/build-process-harness.bat`, `tests/build-regtest.bat` all exit 0.
- `powershell -NoProfile -ExecutionPolicy Bypass -File tests/smoke.ps1` → "UniWamp layout smoke test passed.", exit 0.
- `git diff --check` exit 0; `git diff --quiet HEAD -- installer/distribution-manifest.json` exit 0.
- Working tree changes: `src/Core/Core.UniWamp.AtomicFile.pas`, `Core.UniWamp.ConfigGenerator.pas`, `Core.UniWamp.PackageManager.pas`, `Core.UniWamp.Runtime.pas`, `Core.UniWamp.ServiceLifecycle.pas`, new `Core.UniWamp.PhpSwitchTransaction.pas`, new `Core.UniWamp.Recovery.pas`, `src/Ui/Ui.UniWamp.MainForm.pas`, `src/tests/Test.UniWamp.PhpVersionChange.pas`, and the BR05 documentation/register/NQ updates.

## Open items

- Native qualification NQ-25..NQ-29 (and preserved NQ-01..NQ-24) remain open and release-blocking; no real Apache/MariaDB/PHP runtime was started and no real user snapshot was restored.
- UI recovery blocking/messages were source-reviewed and compiled, not visually exercised in a desktop session (NQ-28).
- BR05 changes remain uncommitted for review as instructed.
