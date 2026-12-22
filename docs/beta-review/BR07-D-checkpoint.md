# BR07-D Final Checkpoint

Date: 2026-12-22. Branch: `main`. Base checkpoint (BR06):
`29de07044e32e18f4bd5178945712f7dbaa27020`.

## Scope reviewed

BR07-A/B/C source, tests, docs, dashboard changes and verifier scripts; no unrelated changes
were staged. Unrelated untracked workspace files (`.agents/`, `.commandcode/`, `.openclaw*`,
existing `tmp/` scratch) were excluded.

## Final verification on the checkpoint source

| Check | Command | Result |
|---|---|---|
| Application build | `cd src && cmd /c build.bat` | exit 0; 0 errors, 36 warnings |
| DUnitX suite | `cd src && cmd /c test.bat` | exit 0; 361 found, 361 passed, 0 failed, 0 errored |
| ConfigGenerator filter | `UniWampTests.exe --run:Test.UniWamp.ConfigGenerator` | 57/57 |
| VHostManager filter | `UniWampTests.exe --run:Test.UniWamp.VHostManager` | 41/41 |
| ScriptEngine filter | `UniWampTests.exe --run:Test.UniWamp.ScriptEngine` | 72/72 |
| Five focused repetitions | ConfigGenerator + VHostManager x5 | exit 0 on all 10 runs |
| Runner self-tests | `--self-test-*`: failed 1, test exception 1, runner exception 2, zero-tests 3, zero-allowed 0; zero-match via `--run:NoSuchFixtureZZZ` = 3 | contract holds |
| Harness compilation | `tests/build-config-harness.bat`, `build-process-harness.bat`, `build-regtest.bat` | exit 0 each |
| Layout smoke | `powershell -File tests/smoke.ps1 -Root U:/ketan/github/uniwamp` | exit 0, layout passed |
| Dashboard matrix | `runtime/php/php74/php.exe scripts/verify-br07-dashboard.php` (script runs all five bundled runtimes) | exit 0; 15/15 passed, 0 failed, 0 deferred: php74=7.4.33, php82=8.2.32, php83=8.3.32, php84=8.4.23, php85=8.5.8 |
| Portability matrix | `scripts/verify-br07-portability.ps1 -RepoRoot U:/ketan/github/uniwamp` | exit 0; 140/140, 0 deferred, 0 unsupported |
| Verifier negative controls | `scripts/verify-br07-portability.ps1 -SelfTest` | exit 0; 7/7 controls passed |
| Missing harness control | verifier with `-RepoRoot` set to an empty directory | exit 1, `tests\ConfigHarness.exe not found` reported |
| Catalog integrity | `node` catalog check | 41 items, 41 unique, 2 disabled with reasons |
| Whitespace | `git diff --check` | exit 0 |
| Distribution manifest | `git diff -- installer/distribution-manifest.json` | unchanged |

## Unicode PHP configuration correction

Empirical matrix on this ACP 1252 machine (PHP 7.4/8.2/8.3/8.4/8.5; ASCII, special-character,
Gujarati, Hindi, CJK and accented roots) showed absolute `-c` and `PHPRC` load the generated
INI only for ACP-representable paths; Gujarati/Hindi/CJK roots silently fall back to PHP defaults
or an unrelated runtime `php.ini`. Relative `-c` with an explicit working directory loaded the
generated INI for all five runtimes and all tested roots.

`Core.UniWamp.ScriptEngine.pas` now uses a verified relative `-c` path when the absolute config
path is not pure printable ASCII, and refuses to launch PHP with an actionable error when no
ASCII-safe relative path exists. `SelectedPhpVersion` uses `AppRoot`; script `run` steps use
their declared working directory. Regression coverage: `TBR07DPhpConfigArgumentTests`
(`BR07D_T01`..`T07`).

## Verdict

**BR07-D SOURCE QUALIFIED — NATIVE QUALIFICATION DEFERRED** (`NQ-36`..`NQ-45` remain open).
This document is part of the local BR07 checkpoint commit; use
`git log -1 --format=%H -- docs/beta-review/BR07-D-checkpoint.md` for its exact SHA.
The commit is local only (not pushed, not tagged). Documentation site output under `site/` is
generated and git-ignored; `mkdocs` is not installed in this workspace, so only the `docs/`
sources were updated.
