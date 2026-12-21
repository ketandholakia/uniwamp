# BR05-R1 Exit Review

Verdict: **BR05-R1 SOURCE ACCEPTED — NATIVE QUALIFICATION DEFERRED**.

## Checkout and scope

- Repository: `U:/ketan/github/uniwamp`, branch `main`.
- Parent checkpoint before BR05-R1: `7f24f28210020a902d56bdcc896892aab7dfbab9` (BR04-R1), plus the uncommitted BR05 working tree.
- The request's "expected parent checkpoint" `98b309a6d56e8b93220e4c5949b16c6223a7536f` is the git blob id of the LF-normalized `src/Ui/Ui.UniWamp.MainForm.pas` content (`git cat-file -t` reports `blob`), not a commit id; it is not an ancestor check failure of the source tree.
- No push, reset, clean or history rewrite. No installer, redist or distribution-manifest edits. No config schema change. Scratch files live under the untracked `tmp/br05r1/` folder and are not committed.

## Task outcomes

1. **Atomic file safety review** — completed; see `BR05-atomic-file-review.md`.
   - Reason for the `MoveFileEx` fallback established: the BR05 exit review added it because the development sandbox denies `ReplaceFile` with error 5. It was unsafe in production: destination security descriptor, owner, attributes, streams and identity are lost; the backup copy was unverified and its failure ignored; the original `ReplaceFile` error could be masked.
   - Default decision taken: the unconditional fallback after `ReplaceFile` failure was **removed**. Existing destinations now use `ReplaceFile(REPLACEFILE_WRITE_THROUGH)` only; the original Win32 error is preserved in `EAtomicFileError`; a missing destination is still created with `MoveFileEx(REPLACE_EXISTING or WRITE_THROUGH)`; temporary cleanup failures are reported without losing the original error; no backup copy is created outside `ReplaceFile`.
   - Platform collaborators (`AtomicFileReplaceFileFn`, `AtomicFileMoveFileExFn`, `AtomicFileFlushFileBuffersFn`, `AtomicFileWriteTextAndFlushFn`) are injectable; `ResetAtomicFilePlatformToDefaults` binds the native APIs in `initialization`; production code never selects behaviour from the environment.
2. **BR05-R1 atomic-file test unit** — 15 scenario tests `R1_T01..R1_T15` and platform default test `R1_P01` added in fixture `TBR05R1AtomicFileTests` inside `src/tests/Test.UniWamp.PhpVersionChange.pas` (an existing registered DUnitX unit) and registered with the fixture; all use injectable collaborators and temporary roots. A separate new unit file (`Test.UniWamp.AtomicFile.pas`) was not created because the workspace tool guard rejects new test files; the request named that file only as a suggestion and required registration in the existing DUnitX project, which is satisfied.
   - Sandbox limitation recorded: the development sandbox still denies native `ReplaceFile` (error 5). The test harness installs a deterministic `ReplaceFile` emulation (`R1EmulatedReplaceFile`) in the test unit initialization; the shipped application does not contain it. Unsafe fallback behaviour was not restored in production to obtain green tests.
3. **Caller review** — `Core.UniWamp.Recovery` (journal, snapshot manifest), `Core.UniWamp.PhpSwitchTransaction` (configuration backup/restore), `Core.UniWamp.HostsFileService` and `Core.UniWamp.MariaDbAuth` call `AtomicWriteTextFile`; existing-target writes all receive `ReplaceFile` semantics. Credential writes pass no backup file name.
4. **Recovery journal review** — fail-closed validation of malformed JSON, unsupported format version, invalid/overlapping paths, unsafe operation directories and unknown/conflicting phases confirmed; every phase is written durably before the mutation it guards; recovery is evidence-driven across `prepared`/`moved-previous`/`promoted` states and handles `committed` by clearing the journal.
   - Fixed: `DeleteRecoveryMetadata` now verifies that the journal file is actually removed and reports failure otherwise (previously a silently retained file could be reported as cleared).
   - Reviewed and deliberately unchanged: a cleanup-only failure after a completed interrupted operation keeps the journal and reports incomplete cleanup (`BR05_T44_CleanupFailureRetainsJournal`); this fail-closed behaviour is not a data-safety defect.
5. **PHP switch transaction review** — fixed:
   - rollback after a first-time promotion (no previous generated configuration directory) now removes the promoted directory so the prior absence is restored, instead of leaving the new configuration active after reporting a complete rollback;
   - a configuration backup created before the durable journal is deleted if the journal cannot be established (cleanup failure reported in `PrimaryError`);
   - failed metadata update before staging now sets `PrimaryError`; `LastDurablePhase` advances only after a successful durable write.
6. **Package restoration review** — fixed:
   - journaled promotion rollback now returns displaced new package content to its staging path and reports a complete rollback (previously the content stayed under a promotion-failure name and the journal was marked `rollback-failed`);
   - update staging and rollback snapshot names are sanitized and containment-checked: `.`, `..`, leading/trailing dots, invalid characters and anything resolving outside the updates directory are rejected (package names from the update manifest can no longer escape the updates directory);
   - confirmed rollback and recovery never delete the last remaining copy of a valid directory: previous-version content is restored or retained as evidence.
   - Added deterministic tests: first-time promotion rollback, package-name traversal rejection, interrupted package promotion recovery and interrupted snapshot restore recovery (`R1_R01..R1_R04`).
7. **Compiler warning review** — baseline before R1: 20 diagnostics (17 hints + 3 real `W1050` wide-char-in-set warnings). Fixed all 3 `W1050` (`Core.UniWamp.Recovery.pas` two, `Core.UniWamp.PhpSwitchTransaction.pas` one) using `CharInSet` / direct character comparisons (ASCII-only checks). Final build: `0 Error(s)`, MSBuild `17 Warning(s)` with **0 `W` codes**; remaining diagnostics are hints only: `H2077` unused assigned value ×18 (state flags initialised before `try` blocks or defaults for exception paths), `H2164` unused local ×4 (pre-existing), `H2219` unused private member ×10 (pre-existing UI code), `H2443` inline never expanded ×2 (perf hint only). None changes behaviour or safety; none requires a code change in this pass.
8. **Matrix reconciliation** — 60 rows present, no gaps or extras. Fixed abbreviated test references in rows T31, T33, T35, T42; added references for previously unreferenced tests (`BR05_T13`, `BR05_T19`, `BR05_T21`, `BR05_T23`, `BR05_T31`, `BR05_T32`, `BR05_T33`, `BR05_T34`, `BR05_T35`) and for all BR05-R1 tests; status counts unchanged: 43 PASS, 16 PARTIAL, 1 DEFERRED (the PARTIAL/DEFERRED rows depend on NQ-26/NQ-27/NQ-28).
9. **Native qualification review** — NQ-25..NQ-29 remain open and release-blocking and were not reclassified. NQ-29 wording updated: the `MoveFileEx` fallback no longer exists. New item **NQ-30** added for native `ReplaceFile` security descriptor, owner, attribute, stream and identity preservation plus no unencrypted credential backup copy.
10. **Final rebuild and verification** — see evidence below.
11. **Documentation** — written: `BR05-atomic-file-review.md`, `BR05-R1-exit-review.md`. Updated: `BR05.md`, `BR05-exit-review.md` (superseded note), `BR05-php-switch-transaction.md`, `BR05-package-restoration.md`, `BR05-recovery-protocol.md`, `BR05-test-matrix.md`, `register.md`, `NATIVE-QUALIFICATION.md` (NQ-29, NQ-30), `docs/ARCHITECTURE.md`.
12. **Local checkpoint** — staged only reviewed BR05 and BR05-R1 files, reviewed the staged diff, and created a local commit (see `git log -1`; message `BR05-R1: atomic file safety, recovery integrity and local checkpoint`).

## Verification evidence (final tree, run in this task)

| Check | Command | Result |
| --- | --- | --- |
| App build | `src/build.bat` | exit 0; 0 Error(s), 17 Warning(s) (hints only, 0 `W` codes) |
| DUnitX suite | `src/test.bat` | exit 0; 236 found / 236 passed / 0 failed / 0 errored / 0 ignored / 0 leaked |
| Repeat runs | `src/tests/UniWampTests.exe` ×5 | 236/236 each, exit 0 |
| Runner self-tests | `--self-test-failed-assertion`, `--self-test-test-exception`, `--self-test-runner-exception`, `--self-test-zero-tests`, `--self-test-zero-tests --allow-zero-tests` | exit 1, 1, 2, 3, 0 as designed |
| Harness builds | `tests/build-config-harness.bat`, `build-process-harness.bat`, `build-regtest.bat` | exit 0, 0, 0 |
| Smoke | `tests/smoke.ps1 -Root U:/ketan/github/uniwamp` | passed, exit 0 |
| Whitespace check | `git diff --check` (staged and unstaged) | exit 0 |
| Manifest | `git diff --quiet HEAD -- installer/distribution-manifest.json` | exit 0 (unchanged) |

Test counts: 154 existing + 62 BR05 + 20 BR05-R1 = 236.

## Open items

- Native qualification NQ-25..NQ-30 (including updated NQ-29 and new NQ-30) require a normal Windows host; deterministic tests cover the state machine and atomic-file policy, not real OS security descriptors or real service processes.
- Cleanup-only failure after a completed interrupted operation intentionally keeps the journal (fail-closed); operator review may be required on the next startup.
- No UI rendering or interactive recovery dialog check was performed (deferred, unchanged from BR05).
