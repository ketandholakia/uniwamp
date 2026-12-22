# BR07 Exit Review

Verdict: **BR07-D SOURCE QUALIFIED — NATIVE QUALIFICATION DEFERRED**.

(BR07-R1 history below was superseded by BR07-B, BR07-C and BR07-D; the final BR07-D verification
record is recorded in this section and in `BR07-D-checkpoint.md`.)

## BR07-D final review (2026-12-22)

- Task 1: final source inventory recorded in `BR07-D-checkpoint.md`; unrelated untracked workspace
  files excluded from the local checkpoint.
- Task 2: Unicode PHP configuration limitation confirmed (Windows PHP CLI `PHPRC`/absolute `-c`
  passes through the ANSI code page); `Core.UniWamp.ScriptEngine.pas` now uses a verified relative
  `-c` from `AppRoot` / script working directory for non-ASCII roots and refuses to launch with an
  actionable error when no ASCII-safe relative path exists; fixtures `BR07D_T01`..`T07` added.
- Task 3: `scripts/verify-br07-portability.ps1 -SelfTest` adds 7 negative controls (wrong path,
  wrong consumer encoding, nonzero consumer exit, missing executable, zero-check exit policy);
  `Get-VerifierExitCode` centralizes the exit status policy.
- Task 4: `BR07-T01`..`T60` (plus `T15b`, `T36b`, `T39b`, `T41b`, `T43b`..`T43d`, `T45b`, `T45c`)
  pass in the matrix; DUnitX 361/361 with focused filters 57/57, 41/41, 72/72.
- Task 5: checks rerun on the final tree — build 0 errors / 36 warnings, DUnitX 361/361, runner
  self-tests 1/1/2/3/0 and zero-match 3, harness builds and smoke exit 0, dashboard 15/15 x 5
  runtimes, portability 140/140 and negative controls 7/7, catalog 41 items / 41 unique / 2
  disabled, `git diff --check` exit 0, distribution manifest unchanged.
- Task 6: documentation completed: `BR07.md`, `BR07-encoding-contract.md`,
  `BR07-dashboard-compatibility.md`, `BR07-hosts-preservation.md`, `BR07-vhost-recovery.md`,
  `BR07-test-matrix.md`, `BR07-exit-review.md`, `BR07-D-checkpoint.md`, plus `docs/installation.md`
  and `docs/testing/BETA_SUPPORT_MATRIX.md` portability/dashboard notes normalized.
- Task 7: `NATIVE-QUALIFICATION.md` adds `NQ-36`..`NQ-45` (all deferred, open, release-blocking).
- Task 8: this exit review.
- Task 9: local checkpoint commit created with message
  `fix: preserve hosts data and improve portable configuration and dashboard compatibility (BR07)`;
  SHA from `git log -1 --format=%H -- docs/beta-review/BR07-D-checkpoint.md`; not pushed, not tagged.

Open: `NQ-36`..`NQ-45` native qualification; Windows PHP CLI ANSI code page restriction for
`PHPRC`/absolute `-c`; `site/` docs output not rebuilt (`mkdocs` unavailable, directory ignored).

## BR06 checkpoint

- Reviewed, staged only BR06 sources/UI/tests/catalog/docs, `git diff --cached --check` clean, committed
  locally as `29de07044e32e18f4bd5178945712f7dbaa27020` with the requested message. Not pushed/tagged.
- Verification statement reconciled by rerunning on the committed tree (build 0 errors/34 warnings,
  300/300, focused 64/64, zero-match exit 3, self-tests 1/1/2/3/0, five repeats 300/300, harness builds
  and smoke exit 0, catalog 41 items / 2 disabled, manifest unchanged).

## BR07 implemented and checked

- Portability unit, BOM-free UTF-8 template rendering, quoted UTF-8 MariaDB config, escaped UTF-8
  `env.bat` with path validation.
- Byte-preserving hosts managed-region editor with malformed-marker rejection, no-op skip, conflict
  detection and preserved existing status/message contract.
- Dashboard PHP 7.4 compatibility, verified service-state classification, bounded whitelisted log tail
  reading with multibyte handling, credential/root redaction.
- PHP verification script: 19/19 checks passed on PHP runtimes 7.4.33, 8.2.32, 8.3.32, 8.4.23, 8.5.8.
- Build 0 errors (38 warnings/hints); DUnitX 335/335 (300 existing + 35 BR07-R1 fixtures).

## Final verification on current tree (BR07-R1)

- Application build: `src/build.bat` exit 0, 0 errors, 38 warnings/hints.
- DUnitX: `src/test.bat` exit 0, 335 found / 335 passed / 0 failed / 0 errored.
- Focused filters: `--run:Test.UniWamp.ConfigGenerator` 56/56 and
  `--run:Test.UniWamp.VHostManager` 23/23; five repeated runs each, all exit 0. The new BR07 fixtures are
  `TBR07PortableFilesTests` (T01..T15) and `THostsFileBR07Tests` (T16..T35) inside those existing units.
- Runner exit contract: 1/1/2/3/0; zero-match filter exit 3.
- Harness builds (ConfigHarness, ProcessHarness, RegTest) exit 0; `tests/smoke.ps1` passed.
- `runtime/php/php85/php.exe scripts/verify-br07-dashboard.php` exit 0, 19/19 checks; `php -l` on
  11 dashboard files across php74=7.4.33, php82=8.2.32, php83=8.3.32, php84=8.4.23, php85=8.5.8.
- `git diff --check` exit 0 (CRLF warnings only); catalog 41 items / 41 unique / 2 disabled with
  reasons; `installer/distribution-manifest.json` unchanged.

## Open (must be completed before BR07 acceptance)

1. Add Delphi fixtures for scenarios BR07-T36..BR07-T45 (vhost create/edit/delete rollback matrix).
2. Rework `VHostManager` create/edit/delete transactions so certificate generation failure, Apache
   generation failure, Apache restart failure and secondary rollback errors restore state and report
   compensating failures. Existing behavior only covers validation and hosts-sync failure rollback.
3. Exercise generated `env.bat`, Apache, PHP and MariaDB configs with real consumers for the
   representative paths (spaces, Gujarati, Hindi, accented, `&`, `%`, `!`, parentheses, trailing backslash).
4. Create the Task 12 BR07-R1 documents (`BR07-R1-exit-review.md`, `BR07-encoding-contract.md`,
   `BR07-hosts-preservation.md`, `BR07-vhost-recovery.md`) and reconcile the new fixture placement
   (`TBR07PortableFilesTests`/`THostsFileBR07Tests` in existing units) and T10..T15 scenario naming.
5. Re-run affected verification after items 1..4 are completed.

BR07 remains uncommitted for review; only BR06 was authorized for commit.


## BR07-B Virtual Host Transactional Recovery

Verdict: **BR07-B SOURCE ACCEPTED — NATIVE QUALIFICATION DEFERRED**.

Date: 2026-12-21, re-verified 2026-12-22. Working tree left uncommitted and unpushed as required.

Implemented:

- `src/Core/Core.UniWamp.VHostTransaction.pas` (new): transactional Add/Update/Delete pipeline
  with prior-state capture (in-memory configuration, configuration file and backup, generated
  Apache vhost config, managed hosts region, managed certificate/key ownership, created document
  root/starter page, Apache running state); staged execution through document-root preparation,
  certificate generation, configuration mutation, Apache config generation, hosts sync,
  configuration persistence, Apache restart/readiness; conflict-checked rollback across
  independent subsystems; primary and secondary error preservation; recovery-required outcomes
  with retained recovery artifacts (`config\recovery\vh-<timestamp>`), created exclusively via
  `CreateVHostArtifactDirectory` with a `-<n>` suffix retry on collision so timestamp reuse cannot
  overwrite another operation's artifacts.
- `src/Core/Core.UniWamp.HostsFileService.pas`: managed-region capture and restore using
  ownership of the UniWamp managed block, not full-file snapshot replacement; detects external
  edits inside the block as an explicit rollback conflict and preserves external lines outside
  the block.
- `src/Core/Core.UniWamp.VHostManager.pas`: public `IVHostManager` interface unchanged;
  AddVHost/UpdateVHost/DeleteVHost delegate to the transaction; deterministic collaborator hooks
  added for tests; built-in `GenerateSslCertificateFor` restores prior certificate/key bytes
  when a failed attempt modified them and deletes only files created by the failed attempt;
  only managed SSL files are cleaned on commit, external certificates and document roots are
  never deleted.
- `src/Core/Core.UniWamp.Runtime.pas`: AddVHost/DeleteVHost wire Apache restart/start through the
  existing lifecycle gate when Apache is running.
- `src/tests/Test.UniWamp.VHostManager.pas`: BR07-B fixtures `BR07-T36`..`BR07-T45` plus
  supplementary validation/conflict/cleanup cases (`T36b`, `T39b`, `T41b`, `T43b`, `T43c`, `T43d`,
  `T45b`, `T45c`), using isolated BR01 fixture directories, synthetic certificates and deterministic
  collaborators; no real services. `T36` covers successful isolated vhost creation, `T43` covers
  user document roots and files surviving failed creation and deletion, `T45` asserts both the
  primary failure and the secondary rollback failure are preserved in the outcome message and the
  recovery summary, and `T45c` asserts repeated recovery directory names do not collide.
- `src/Core/Core.UniWamp.HostsFileService.pas`: removed the unused `BeginLineEnd` assignments
  flagged by the two new H2077 hints.

Open / deferred:

- Native qualification against real Apache restart/readiness/service behaviour (deferred, as for
  earlier BRs on this machine).
- Task 12 consumer configuration matrix and remaining BR07 portability qualification items were
  not part of this BR07-B change.

Checks run on the final tree (2026-12-22):

- `cd src && ./build.bat` — exit 0; `Build succeeded. 36 Warning(s) 0 Error(s)`.
- `cd src && ./test.bat` — exit 0; 353 found, 353 passed, 0 failed, 0 errored.
- `UniWampTests.exe --run:Test.UniWamp.VHostManager` x5 — 41/41 passed each, exit 0.
- `UniWampTests.exe --run:Test.UniWamp.ConfigGenerator` — 56/56 passed, exit 0.
- Runner self-tests — failed-assertion 1, test-exception 1, runner-exception 2, zero-tests 3,
  zero-tests with `--allow-zero-tests` 0, zero-match 3.
- Harness builds (`build-regtest.bat`, `build-config-harness.bat`, `build-process-harness.bat`) and
  `tests/smoke.ps1` — exit 0.
- `git diff --check` — exit 0 (pre-existing CRLF warnings only); `installer/distribution-manifest.json` unchanged.


## BR07-C — Dashboard log/status checks and real-consumer portability matrix (2026-12-22)

Verdict: **BR07-C SOURCE COMPLETE — NATIVE CONSUMER QUALIFICATION DEFERRED**.

Changed files (uncommitted, on top of the BR07-B tree):

- `src/Core/Core.UniWamp.ConfigGenerator.pas` — `env.bat` echo lines now quote path variable
  expansions (`"%PHP_HOME%"`, `"%NODE_HOME%"`, `"%COMPOSER_HOME%"`, `"%GIT_HOME%"`,
  `"%UNIWAMP_DOCROOT%"`, `"%UNIWAMP_MARIADB_BIN%"`), so roots containing `(`, `)` or `&` no longer
  break the child `if (...) else (...)` block.
- `tests/ConfigHarness.dpr` — `PortabilityBuildPaths` sets `ToolsDir`, `ComposerDir` and `GitDir` so
  `--generate-portability` generates `env.bat` with the required environment path.
- `src/tests/Test.UniWamp.ConfigGenerator.pas` — `TBR07PortableFilesTests.TestT15bEnvBatEchoLinesQuotePathVariables`
  pins quoted echo expansions and literal `set` values for a root with parentheses, `&` and spaces.
- `home/dashboard/compat.php`, `shared.php`, `services.php`, `logs.php`, `projects.php` — dashboard
  service lifecycle labels, bounded tail helper usage, PHP 7.4 string helpers, redaction and log
  source enforcement.
- `scripts/verify-br07-dashboard.php` — worker matrix across php74/php82/php83/php84/php85; `T56`
  covers empty `activity.log` and missing runtime tree; `T58` adds a Hindi line; 15 aggregate checks.
- `scripts/verify-br07-portability.ps1` (new) — real-consumer verifier: PHP CLI `-c` config load,
  Apache `httpd -t`, MariaDB `mariadbd --verbose --help` + `my_print_defaults`, `env.bat` in a
  disposable child `cmd.exe`; 7 roots x 5 PHP versions x 4 consumers; PASS/FAIL/DEFERRED/UNSUPPORTED;
  bounded timeouts, nonzero exit on failure, owned fixture cleanup only; production configs untouched.
- `docs/beta-review/BR07-dashboard-compatibility.md`, `BR07-encoding-contract.md`,
  `BR07-test-matrix.md`, `BR07-exit-review.md` — BR07-C results and contracts.

Verification on the current tree:

- Application build: `cd src && dcc32 UniWamp.dpr -B -Q -UCore -UUi -Ebuild-check` — exit 0,
  33299 lines, 0 errors (hints only).
- DUnitX: `dcc32 -E./tests -I"<DUnitX>" -U"<DUnitX>;./Core;./Ui" -R"<DUnitX>" ./tests/UniWampTests.dpr`
  — exit 0; `./tests/UniWampTests.exe` — Tests Found 354, Passed 354, Failed 0, Errored 0, exit 0.
- Dashboard matrix: `runtime/php/php85/php.exe scripts/verify-br07-dashboard.php` — exit 0,
  15/15 passed, 0 failed, 0 deferred; runtimes php74=7.4.33, php82=8.2.32, php83=8.3.32,
  php84=8.4.23, php85=8.5.8; `php -l` on 11 files per runtime passed; functional checks per runtime
  passed.
- Portability matrix: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify-br07-portability.ps1`
  — exit 0, `BR07-PORT SUMMARY pass=140 fail=0 deferred=0 unsupported=0`; per consumer PHP 35/0,
  Apache 35/0, MariaDB 35/0, EnvBat 35/0. No consumer was DEFERRED or UNSUPPORTED (php74 present).
- `git diff --check` — exit 0 (CRLF warnings only); `installer/distribution-manifest.json` unchanged
  (`git diff --exit-code -- installer/distribution-manifest.json` exit 0).

Classification boundary: PASS here means the consumer parsed the generated configuration and
preserved the generated values (byte-level generation is covered by DUnitX; parsing by this script;
live service integration remains native qualification). No production configuration or real data
directory was touched; no Apache/MariaDB service was started; no runtime was downloaded or installed.

Open:

- Native qualification: live Apache service start/stop with `PHPIniDir`, real MariaDB server
  start/stop and live service integration remain deferred (`NATIVE-QUALIFICATION.md`).
- PHP CLI on Windows converts `PHPRC`/absolute `-c` argv through the ANSI code page; roots with
  Devanagari/Gujarati characters cannot reach PHP that way (relative `-c` from the installation root
  works). Documented in `BR07-encoding-contract.md`; production `env.bat` was not modified.
- Consolidated documentation, qualification register reconciliation and commit are left for BR07-D
  (BR07-C changes remain uncommitted). `tmp/br07-run` left untouched; run scratch files removed.
