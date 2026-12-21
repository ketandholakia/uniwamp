# BR04 Exit Review

Baseline: `HEAD b057840` (`main`). BR04 source and test changes are uncommitted on top of that
checkpoint. Verdict: **BR04 SOURCE ACCEPTED — NATIVE QUALIFICATION DEFERRED**.

Superseded by BR04-R1 closure: see `BR04-R1-exit-review.md` and
`BR04-process-ownership.md` / `BR04-service-lifecycle.md`. Final R1 verification: build 0 errors,
DUnitX 154/154 (54 BR04 tests), matrix 39 PASS / 11 PARTIAL / 6 DEFERRED. The table below records
the BR04 (pre-R1) verification on the same tree before R1 edits.

## Verification on final source (2026-12-21)

| Check | Command | Result |
| --- | --- | --- |
| App build | `cd src && MSYS_NO_PATHCONV=1 cmd.exe /c build.bat` | succeeded, 0 errors, 11 pre-existing hints |
| DUnitX suite | `cd src && MSYS_NO_PATHCONV=1 cmd.exe /c test.bat` | 138 found, 138 passed, 0 failed, 0 errored, 0 ignored, 0 leaked |
| Diff whitespace | `git diff --check` | exit 0 |
| Distribution manifest | `git diff --quiet -- installer/distribution-manifest.json` | exit 0 (unchanged) |

Previously run on the same source/test tree before documentation-only edits: five repeated
DUnitX runs (138/138 each), runner exit-contract self-tests, all three harness builds, and
`tests/smoke.ps1` passed. Harness runtime remains deferred for sandbox reasons documented in
`NATIVE-QUALIFICATION.md` (NQ-14..NQ-18). Documentation edits do not change build/test inputs.

## Coverage

- 36 new deterministic BR04 tests in `src/tests/Test.UniWamp.MariaDbAuth.pas`; combined suite
  138/138.
- BR04-T01..T56 mapped in `BR04-test-matrix.md`: 36 PASS, 14 PARTIAL, 6 DEFERRED.
- BR04/09 and BR04/10 closed at source level; live native validation items NQ-19..NQ-23 remain
  open and release-blocking.

## Open items (native qualification)

- NQ-19 Apache live ownership/descendant/cleanup-failure behavior.
- NQ-20 Apache live startup HTTP/HTTPS readiness and timeout/cancellation.
- NQ-21 MariaDB live authenticated shutdown, option-file lifetime, undecryptable credential,
  server-alive/foreign-instance behavior.
- NQ-22 Resource-handle leak stress and partial-startup/cleanup failure behavior.
- NQ-23 UI lifecycle behavior (duplicate actions, Start All / Stop All order, close during
  operation, callback lifetime after form destruction).
