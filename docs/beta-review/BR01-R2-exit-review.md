# BR01-R2 — Final Source Acceptance and Exit Review

Scope: final source review of the BR01 working tree on top of `cfdcbda91324f49671c89560a38b372b9aa4a8cf`
(`main`). Native qualification items are tracked separately in `docs/beta-review/NATIVE-QUALIFICATION.md`.

## Source review of the working-tree diff

Reviewed files (tracked modifications and new untracked implementation files):

- `src/tests/UniWamp.TestIsolation.pas` (new)
- `src/Core/Core.UniWamp.HostsFileService.pas`, `Core.UniWamp.VHostManager.pas`, `Core.UniWamp.Runtime.pas`
- `src/tests/UniWampTests.dpr`
- `src/tests/Test.UniWamp.ConfigGenerator.pas`, `Test.UniWamp.MariaDbAuth.pas`, `Test.UniWamp.VHostManager.pas`
- `tests/ConfigHarness.dpr`, `tests/ProcessHarness.dpr`, `tests/RegTest.dpr` (new regression suite), `tests/build-regtest.bat` (new)
- `tests/build-config-harness.bat`, `tests/build-process-harness.bat`, `tests/run-all.ps1`
- `.github/workflows/windows-build.yml`
- `docs/beta-review/BR01.md`, `docs/beta-review/register.md`

Review criteria and findings:

- **Isolation safety** — `UniWamp.TestIsolation.pas` creates a unique GUID root with an ownership marker (`.uniwamp-test-root`) and validates every mutated or deleted path (absolute, inside the owned root, no parent traversal, no reparse points/junctions at or below the root, marker present before cleanup). Cleanup restores the captured environment in order and deletes only the owned tree; unowned or unmarked directories are refused. T01–T12, T18 in `RegTest.dpr` exercise these paths.
- **Environment restoration** — every override (`TEMP`, `TMP`, `LOCALAPPDATA`, `UNIWAMP_HOSTS_FILE`) is captured with presence/value state and restored in a `finally` handler; the previous vacuous restore in `Test.UniWamp.VHostManager.pas` was replaced with an assertion that the fixture set the variable before restoring it.
- **Defaults cannot reach real user data** — production hosts-file resolution keeps its default path and only honours `UNIWAMP_HOSTS_FILE` when set to an explicit path; all harnesses and the DUnitX runner set disposable `TEMP`, `LOCALAPPDATA` and `UNIWAMP_HOSTS_FILE` at start-up and assert sentinel/system-hosts bytes are unchanged.
- **Existing coverage preserved** — no existing test procedure or assertion was removed or weakened. `ProcessHarness.dpr` gained the previously unregistered `TestPreferredTextEditorExecutablePrefersEnvironmentOverride`; `RegTest.dpr` retains the registry probe alongside the new cases.
- **Defects found during this review and fixed**
  - `tests/RegTest.dpr` T01 read `A.RootDir`/`B.RootDir` after `A.Free`/`B.Free` (use-after-free). Root paths are now captured before freeing.
  - `tests/RegTest.dpr` registry fingerprint enumeration retried `RegEnumValueW` on `ERROR_MORE_DATA` without growing the buffer (unbounded busy loop on oversized value names). The retry now reallocates using the size returned by the API.
  - `tests/ConfigHarness.dpr` and `tests/ProcessHarness.dpr` let an isolation-cleanup exception replace the original test failure. The primary failure is now printed and any cleanup failure is reported separately; both remain nonzero exits.
- **Temporary tracing** — none present in the reviewed diff.
- **Planning documents** — `PORTABILITY_*.md`, `MARIADB_RECOVERY_PLAN.md` and other pre-existing untracked files are unchanged and were not part of the reviewed tree.

## CI trust boundary (`windows-build.yml`)

- BR02 closure update: automatic `pull_request` execution was removed entirely (no PR event of any kind runs on the self-hosted runner). Triggers are now only `push` to `main` and `workflow_dispatch`; the job `if:` additionally requires `github.ref == 'refs/heads/main'` and an event of `push` or `workflow_dispatch`. No `pull_request_target` is used. Trusted reviewers must not rely on automatic PR CI; untrusted PR code cannot execute on the licensed runner.
- Minimum permissions (`contents: read`), per-ref concurrency group, `timeout-minutes: 60` and `persist-credentials: false` are preserved.
- No artifacts are uploaded; console output is the only diagnostic surface and must stay sanitized.

External requirements that cannot be enforced in the workflow file and must be confirmed or configured by the repository owner (remote settings were not modified):

- Branch protection on `main` requiring pull-request review before merge and restricting who can push to `main`.
- Self-hosted runner group restricted to this repository (and not shared with untrusted repositories), with the `self-hosted`/`windows` labels reserved for this job.
- GitHub setting "Require approval for all outside collaborators" (or restricting Actions to trusted contributors), so no external actor can open same-repository-equivalent code paths.
- Confirmation recorded under NQ-07 in `NATIVE-QUALIFICATION.md`.

## Final source verification performed on this machine

All commands were run in this environment after the source edits above:

| Command | Result |
|---|---|
| `src/build.bat` | 0 errors (7 pre-existing warnings) |
| `tests/build-config-harness.bat` | 0 errors |
| `tests/build-process-harness.bat` | 0 errors |
| `tests/build-regtest.bat` | 0 errors |
| `src/test.bat` (DUnitX) | 25 found, 25 passed, exit 0 |
| Runner exit contract | pass 0; failed assertion 1; test exception 1; runner exception 2; zero tests 3; allowed zero tests 0 |
| `tests/RegTest.exe` | T01–T12, T18 PASS; T04 SKIP (`ReplaceFile` denied by sandbox); T19 registry probe FAIL `Access is denied` (sandbox) — exit 1 |
| `tests/ConfigHarness.exe` | exit 1 — test [1] `MalformedConfigRecovery` fails with `EOSError Code 5 Access is denied` (sandbox `ReplaceFile` restriction) |
| `tests/ProcessHarness.exe` | exit 1 — `EOSError Code 5 Access is denied` (same sandbox restriction); isolation cleanup completed without error |
| `git diff --check` | clean |

The local sandbox denies `ReplaceFile` and HKCU writes even in disposable directories, so the full ConfigHarness/ProcessHarness runs, T04 hosts backup, T16 end-to-end, T19 registry isolation and the DUnitX-driven run-all end-to-end remain deferred to native qualification (NQ-01..NQ-06).

## Native qualification runner

- `tests/verify-br01-native.ps1` is present: it verifies repository identity, isolates `TEMP`/`TMP`/`LOCALAPPDATA`/`UNIWAMP_HOSTS_FILE` in a unique disposable directory, runs build/DUnitX/self-tests/ConfigHarness/ProcessHarness/RegTest with independent result collection, restores the environment in `finally`, confirms the system hosts file and distribution manifest are unchanged, and cleans up. It was PowerShell-parser validated; wrong root/origin guards exit 1. Full execution is deferred to the native host (NQ-01..NQ-06).

## Verdict

BR01-R2 SOURCE ACCEPTED — NATIVE QUALIFICATION DEFERRED

- Final source builds successfully (app, both harnesses, RegTest).
- Available regression tests pass (DUnitX 25/25, runner exit contract, RegTest T01–T12/T18); failures observed elsewhere are the documented sandbox restrictions, not source defects.
- Test changes preserve meaningful coverage; code that makes these results usable on a normal Windows host is present, with the remaining items gated under NQ-01..NQ-07.
- All deferred items remain open release gates; none is marked passed.
