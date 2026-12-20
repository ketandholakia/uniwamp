# BR02 — Exit Review

Verdict: **BR02 SOURCE COMPLETE — NATIVE QUALIFICATION DEFERRED** (local source checks pass;
native/UI qualification NQ-08..NQ-13 remains open and release-blocking).

## Scope and changes

Baseline `cfdcbda91324f49671c89560a38b372b9aa4a8cf` on `main`; prior BR00/BR01 work preserved.
Uncommitted implementation files:

- `src/Core/Core.UniWamp.FreeFileSyncBatchWriter.pas` — transport allow/deny matrix (local/FTP
  only; FTPS/SFTP/unknown/empty-host explicit rejection, no fallback), percent-encoded FTP URL,
  no `pass64`/password output, `CREATE_NEW` exclusive writes, unique GUID job names, legacy
  artifact counting without opening files, XML escaping and separator normalisation.
- `src/Core/Core.UniWamp.FreeFileSyncService.pas` — rejects dry-run execution before files/process,
  preview remains non-executable/no-batch, credentials are not populated/read for job generation,
  appends legacy artifact warning, cleanup in `finally`.
- `src/Core/Core.UniWamp.SyncTypes.pas` — dry-run-disabled and legacy artifact warning messages.
- `src/Ui/Ui.UniWamp.MainForm.pas` — dry-run menu actions disabled, popup dry-run disabled,
  confirmation required for real sync, preview restored.
- `src/Ui/Ui.UniWamp.SyncProfilesForm.pas` — dry-run checkbox disabled with hint, new profile
  defaults `DryRunByDefault = False`, existing True preserved.
- `src/tests/Test.UniWamp.Security.pas` — 27 BR02 tests appended to existing unit (no new test
  file created); existing 25 tests unchanged.

No build script, workflow, dependency or manifest file was changed for BR02. `installer/distribution-manifest.json`
was not regenerated.

## Findings handling

| Finding | Status | Evidence |
| --- | --- | --- |
| BR02/01 dry run/credential leakage | Implemented, local tests pass | Dry run rejected, preview no batch, no password/pass64 in generated files; see `BR02.md`, matrix T01–T24 |
| BR02/02 FTPS downgrade | Implemented, local tests pass | FTPS/SFTP rejected explicitly, no fallback, FTP retained password-free |
| BR02/03 credential-bearing artifacts left behind | Implemented, local tests pass | Unique GUID paths, exclusive create, finally cleanup, foreign-file preservation, legacy warning + manual remediation |

## Checks run on final code (2026-12-20)

- App build `dcc32 UniWamp.dpr -B -Q -UCore -UUi -Ebuild-check`: 0 errors (24396 lines).
- DUnitX build + run: **52 found / 52 passed / 0 failed / 0 errored**.
- BR01 harness status unchanged by sandbox: `tests/run-all.ps1` exits 1 at ConfigHarness
  `MalformedConfigRecovery` (`Access is denied`, `ReplaceFile` blocked); DUnitX and runner
  exit-contract self-tests pass before it; `RegTest` isolation cases T01/T02/T12 pass and
  hosts/registry probes are denied; `ProcessHarness` denied on the same sandbox path.
- External XML parse: PowerShell `[xml]` parsed generated GUI and batch files, root `FreeFileSync`,
  paths unescaped correctly; raw excludes show single escaping and Gujarati text.
- `git diff --check` clean; `installer/distribution-manifest.json` unchanged.

## Open items

- NQ-01..NQ-07 (BR01) remain open as recorded in `NATIVE-QUALIFICATION.md`.
- NQ-08..NQ-13 (BR02) added: real FreeFileSync launch, GUI preview open, live FTP password-free
  transfer behaviour, FTPS/SFTP rejection UX/UI confirmation, disabled dry-run/confirmation UI
  visual check, real timeout/cancellation/process cleanup, native XML/MSXML parse, and concurrent
  execution independence.
- Matrix partial/open items: T08 (cancelled confirmation), T20 (history), T26 (concurrency), T30
  (cancellation), T31 (real timeout), T32 (hard-kill recovery), T35 (double-quote parse).
- No source or check was reverted; no real credentials or network were used in tests.
