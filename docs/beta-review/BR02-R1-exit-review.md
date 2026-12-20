# BR02-R1 — Final Source Acceptance and Exit Review

Scope: review of the BR02-R1 increment on top of the BR02 working tree (baseline
`cfdcbda91324f49671c89560a38b372b9aa4a8cf` on `main`). This document was written retrospectively at
BR03 phase start; the evidence below is the recorded BR02-R1 verification run of 2026-12-20.

## BR02-R1 increment (what changed after the BR02 exit review)

- `src/Core/Core.UniWamp.FreeFileSyncBatchWriter.pas` — FTP host/port validation (reject empty
  host, invalid port, malformed hosts before any file is written) and a strict GUID suffix rule for
  generated job filenames.
- `src/Core/Core.UniWamp.FreeFileSyncService.pas` — safe, sanitised job and log file names
  (no path separators or control characters from profile/vhost names) and vHost sync no longer
  mutates the on-disk profile configuration during execution.
- `src/tests/Test.UniWamp.Security.pas` — 10 additional tests (37 BR02 tests total, 62 DUnitX
  tests total). The original 25 pre-BR02 tests and their assertions are unchanged.
- Documentation updated: `BR02-test-matrix.md` (33 PASS / 7 PARTIAL / 0 OPEN), `register.md`,
  `NATIVE-QUALIFICATION.md`, `docs/SYNC_PROFILES.md`, `docs/CONFIG_SCHEMA.md`.
- `.github/workflows/windows-build.yml` — automatic `pull_request` execution removed entirely (no
  PR event of any kind runs on the self-hosted runner). Triggers are only `push` to `main` and
  `workflow_dispatch`, with the job `if:` requiring `main` and an allow-listed event. No
  `pull_request_target`. Untrusted PR code cannot execute on the runner.

## Operator decisions recorded in BR02-R1

- FTPS and SFTP remain rejected outright (fail-closed) because a safe, verified FreeFileSync
  representation for certificate validation and SSH host-key/private-key settings was not
  established.
- Mid-run cancellation is not implemented: `ISyncService` exposes no cancel hook; the documented
  timeout path is the only abort mechanism.
- Legacy artifact detection is limited to non-GUID `*.ffs_gui` / `*.ffs_batch` files under `tmp\ffs`
  and never opens their contents.

## Verification performed on the BR02-R1 tree (2026-12-20)

| Command | Result |
|---|---|
| App build (`src/build.bat`) | 0 errors (24460 lines, hints only) |
| DUnitX (`src/test.bat`) | 62 found / 62 passed / 0 failed / 0 errored, exit 0, five consecutive repeats identical |
| Runner exit contract self-tests | pass 0; failed assertion 1; test exception 1; runner exception 2; zero tests 3; zero-tests-allowed 0 |
| `tests/smoke.ps1` | passed |
| Harness builds (config/process/regtest `.bat`) | all exit 0 |
| `tests/ConfigHarness.exe`, `tests/ProcessHarness.exe` | exit 1 — sandbox denies `ReplaceFile` (`Access is denied`), not a source defect |
| `tests/RegTest.exe` | 10 PASS, 1 SKIP (T04 hosts backup, `ReplaceFile` denied), registry isolation FAIL (sandbox refuses HKCU writes) |
| `git diff --check` | clean |
| `installer/distribution-manifest.json` | unchanged (not regenerated) |

## Open items

- Matrix items T08, T20, T26, T30, T31 and T32, T35 remain PARTIAL pending native/UI
  qualification.
- NQ-01..NQ-13 in `docs/beta-review/NATIVE-QUALIFICATION.md` remain open and release-blocking.
- `BR02-R1-exit-review.md` was itself missing after the BR02-R1 run and has been written now as
  phase closure.

## Verdict

BR02-R1 SOURCE ACCEPTED — NATIVE QUALIFICATION DEFERRED. All local checks that this sandbox allows
pass; the remaining gates are the recorded native-qualification items.
