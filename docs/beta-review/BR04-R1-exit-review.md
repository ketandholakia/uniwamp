# BR04-R1 Exit Review — Final Lifecycle Review, Regression Closure and Local Checkpoint

Baseline: `HEAD b057840` (`main`, `fix: protect configuration compatibility and credential
migration recovery (BR03)`). BR04-R1 changes are uncommitted on top of that checkpoint until the
local checkpoint commit recorded below.
Verdict: **BR04-R1 SOURCE ACCEPTED — NATIVE QUALIFICATION DEFERRED**.

## Verification on final source (2026-12-21)

| Check | Command | Result |
| --- | --- | --- |
| App build | `cd src && MSYS_NO_PATHCONV=1 cmd.exe /c build.bat` | succeeded, 0 errors, 11 pre-existing hints |
| DUnitX suite | `cd src && MSYS_NO_PATHCONV=1 cmd.exe /c test.bat` | 154 found, 154 passed, 0 failed, 0 errored, 0 ignored, 0 leaked |
| DUnitX repeat | `src/tests/UniWampTests.exe` x5 | 154/154 each run, exit 0 each run |
| Runner exit contract | `UniWampTests.exe` self-test switches | failed assertion 1, test exception 1, runner exception 2, zero tests 3, zero tests allowed 0 — all matched |
| Harness builds | `tests/build-config-harness.bat`, `build-process-harness.bat`, `build-regtest.bat` | all compiled, exits 0,0,0 |
| Safe smoke | `tests/smoke.ps1 -Root <repo>` | `UniWamp layout smoke test passed.` |
| Diff whitespace | `git diff --check` | exit 0 |
| Distribution manifest | `git diff --quiet -- installer/distribution-manifest.json` and JSON parse | exit 0 (unchanged); schemaVersion 1, components 18 |

Baseline before edits (same tree before BR04-R1 changes): `build.bat` 0 errors, `test.bat`
138/138. BR04-R1 adds 16 new deterministic tests (154 total; 54 BR04 tests including the 2
original MariaDbAuth tests and 1 new MariaDbAuth credential-sweep test).

## Scenario classification (56 scenarios in BR04-test-matrix.md)

All 20 previously incomplete scenarios (14 PARTIAL, 6 DEFERRED) were classified:

| Category | Meaning | IDs | Disposition |
| --- | --- | --- | --- |
| A — deterministic completable | Core behavior can be asserted deterministically here | BR04-T21 (argument part), BR04-T35, BR04-T54 | Completed: new tests for root-user shutdown arguments, option-file lifetime/retention/late cleanup/stale sweep, and primary+cleanup error preservation. Status is now PASS. |
| B — deterministic + native | Deterministic core covered; live process/service qualification required | BR04-T15, T20, T25, T26, T32, T34, T37, T50, T55, T16, T19 | Deterministic coverage extended or confirmed; each mapped to NQ-19/20/21/22 below. Remain PARTIAL (T15, T20, T25, T26, T32, T34, T37, T50, T55) or DEFERRED (T16, T19). |
| C — UI / interactive VCL | Requires desktop message-loop verification | BR04-T47, T48, T51, T52, T53, T56 | Code reviewed; mapped to NQ-23. Remain PARTIAL (T47, T48) or DEFERRED (T51, T52, T53, T56). |
| D — external live environment | Requires a real external service/instance | none separately (folded into B) | — |
| E — real defect | Review found a concrete defect; fixed and regression-tested where deterministic | T21, T50, T15/T20/T35, T12/T48, T44/T45, T18/T55 | Six defects fixed (below). |

Updated totals: **39 PASS, 11 PARTIAL, 6 DEFERRED** (56 scenarios mapped). Every PARTIAL or
DEFERRED row carries its NQ ID; NQ-01..NQ-23 are preserved and NQ-19..NQ-23 were revised with
the R1 native checks; NQ-24 was added.

## Defects found and fixed

1. **MariaDB authenticated shutdown omitted `--user=root`** (`Core.UniWamp.ServiceLifecycle.pas`
   `BuildMariaDbAuthenticatedShutdownArgs`; the option file only carries the password). A
   protected root account would reject the helper as the Windows user name; live MariaDB stop
   would fail authentication. Added `--user=root`; `TestArgumentsKeepDefaultsFileFirstAndNoSecretsInDetail`
   asserts it and the existing test assertion was extended.
2. **Marker-write failure after readiness left an unowned running service**
   (`Core.UniWamp.ApacheManager.pas` `WaitForApacheStartup`,
   `Core.UniWamp.MariaDbManager.pas` `WaitForMariaDbStartup`). On marker write failure the
   managers returned failure with `ProcessRetained = False` so `Fail*Start` cleared ownership
   while the service was running. Both now run verified cleanup for the just-started process;
   if cleanup fails the PID is retained (`ProcessRetained = True`) instead of silently dropped.
3. **Apache stop could orphan a running service when the marker existed but the configured PID
   was 0** (`Core.UniWamp.ApacheManager.pas` `Stop`). It now refuses unless both the PID is 0
   and no marker exists (symmetric with MariaDB).
4. **Retained MariaDB credential files had no recovery path** (`Core.UniWamp.MariaDbManager.pas`
   `ShutdownOwnedMariaDb`). Option-file finalization is now
   `FinalizeOwnedShutdownCredentialFile` (in `ServiceLifecycle`), which reports the retained
   file path and late-exit cleanup; `CleanupStaleMariaDbCredentialFiles` sweeps orphaned
   `mariadb-auth-*.cnf` files older than 24 hours on the next shutdown attempt.
5. **Busy-port stop messages were inaccurate** (`ApacheManager.Stop`, `MariaDbManager.Stop`):
   Apache always named the HTTPS port even when SSL was disabled, and MariaDB did not name the
   foreign owner. Both now describe only actually busy ports with `DescribeTcpPortOwner`.
6. **Unsafe PID-only termination API remained exposed** (`IProcessBackend.TerminateProcess`
   removed; `Core.UniWamp.ServiceSupervisor.pas` dead no-op removed). Legacy
   `WaitForReadiness` now exits early on process death/changed identity/unverifiable listener
   ownership instead of waiting for the timeout.

## Non-blocking observations

- `TMainForm.MariaDbStopClick` and `MariaDbRestartClick` contain unreachable statements after
  `Exit` inside a `try/finally`; behavior is correct (refresh suspension flag keeps status
  refresh disabled until the queued completion callback restores it) and the code compiles
  without new warnings. Cleanup is deferred to the next UI touch (NQ-23 interactive check).
- `TShutdownProgressForm`/`TStartProgressForm` read `FShuttingDown` across threads as a plain
  `Boolean`; x86 aligned read/write is atomic and queued callbacks are removed after the worker
  wait, so no callback-after-destruction path was found. Interactive verification remains NQ-23.

## Open items

- **Task 6 (dedicated test units) completed**: the BR04 tests are split into registered units
  with assertions preserved — `src/tests/Test.UniWamp.ServiceOwnership.pas` (14,
  `TBR04IdentityTests`), `src/tests/Test.UniWamp.ServiceLifecycle.pas` (25:
  `TBR04ShutdownTests` 21, `TBR04GateTests` 4),
  `src/tests/Test.UniWamp.ServiceReadiness.pas` (12, `TBR04ReadinessTests`), shared helpers in
  `src/tests/Test.UniWamp.BR04Support.pas`, and `src/tests/Test.UniWamp.MariaDbAuth.pas` keeps
  `TMariaDbAuthTests` (3, including the 2 preserved originals) — 54 BR04 tests, 154 combined.
- Native qualification remains open and release-blocking: NQ-19..NQ-24 (including NQ-01..NQ-18
  from earlier reviews, unchanged).
- Distribution manifest is unchanged; no installer/redist files were modified.

## Local checkpoint

Local commit created on `main` after verification and documentation updates (not pushed):
message `BR04-R1: finalize lifecycle ownership, credentials and checkpoint` (`d90f602`),
followed by a second local commit for the Task 6 test-unit extraction. File manifests are in
the commits; untracked workspace files unrelated to BR04 were not staged.

## Task 6 verification (after the test-unit split)

On the split test units: `build.bat` 0 errors; `test.bat` 154 found, 154 passed, 0 failed,
0 errored; `UniWampTests.exe` repeated 5 times at 154/154; harness builds and smoke unchanged;
`git diff --check` exit 0.
