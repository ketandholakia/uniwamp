# Beta Review Finding Register

Review baseline: `U:/ketan/github/uniwamp` at `cfdcbda91324f49671c89560a38b372b9aa4a8cf` (branch `main`).
Mode: read-only source review (BR00). No source file was changed, no build or test was run.

Every finding was traced to the current symbol in the reviewed tree. All 25 findings are
**Confirmed** by source review. A finding is closed in its owner phase only when the code change
is in, the named regression test exists and passes, and the check is recorded in the phase report.

## Status summary

| Owner phase | Findings | Confirmed |
| --- | --- | --- |
| BR01 — Test isolation and CI safety | BR01/04, BR01/05, BR01/08, BR01/12 | 4 |
| BR02 — Sync credential handling | BR02/01, BR02/02, BR02/03 | 3 |
| BR03 — Config migration and secrets | BR03/06, BR03/07 | 2 |
| BR04 — Service stop and ownership | BR04/09, BR04/10 | 2 |
| BR05 — Rollback safety | BR05/11, BR05/16 | 2 |
| BR06 — Script engine, backups, redaction | BR06/14, BR06/15, BR06/17, BR06/20, BR06/21 | 5 |
| BR07 — Generated files and dashboard runtime | BR07/13, BR07/18, BR07/19 | 3 |
| BR08 — Packaging, manifest, release docs | BR08/22, BR08/23, BR08/24, BR08/25 | 4 |
| **Total** | **25** | **25** |

## BR02-R1 verification (2026-12-20)

BR02/01, BR02/02 and BR02/03 were re-reviewed and re-tested under BR02-R1 (see
`docs/beta-review/BR02-R1-exit-review.md`). Local source checks and all 62 DUnitX tests pass;
BR02 test-matrix items are PASS or documented PARTIAL pending native qualification
(NQ-08..NQ-13). No status changed for any other finding.

## Register

| ID | Owner phase | Finding | Evidence in reviewed tree | Missing test | Status |
| --- | --- | --- | --- | --- | --- |
| BR01/04 | BR01 | Vhost harness test targets the real system hosts file | `tests/ProcessHarness.dpr:944-992` `TestAddVHostNormalizesAliasesAndGeneratesConfig` calls `Runtime.AddVHost` without setting `UNIWAMP_HOSTS_FILE`; only the tests at lines 570 and 615 set and clear it (`ProcessHarness.dpr:590,608`). `src/Core/Core.UniWamp.HostsFileService.pas:39-46` honours the override and defaults to `%SystemRoot%\System32\drivers\etc\hosts` at lines 99-104. | `ProcessHarness`: run the vhost test against a temp hosts file via `UNIWAMP_HOSTS_FILE`, assert the managed block is in the temp file and the system hosts file hash is unchanged. | Mitigated (BR01-R2); native gate NQ-01 open |
| BR01/05 | BR01 | Fixtures isolate data under `%TEMP%` while product state resolves under `%LOCALAPPDATA%` | `src/tests/Test.UniWamp.Secrets.pas:32,50-59` uses a temp `AppRoot`, but `src/Core/Core.UniWamp.Secrets.pas:58-84` resolves the secrets folder under LocalAppData and `:294-298` writes `install.hash` there; the hash key is derived from `AppRoot`, so each run leaves a new orphan in the real user profile. `Test.UniWamp.ConfigGenerator.pas:36,67` uses the fixed `%TEMP%\UniWampTest`; `Test.UniWamp.MariaDbAuth.pas:37-40` uses the fixed `%TEMP%\UniWampMariaDbAuthTests`. | Fixture test: run the suites, assert no file is created or left under the real `%LOCALAPPDATA%\UniWamp`; per-test unique temp roots and a state-root override. | Mitigated (BR01-R2); native gates NQ-04/NQ-05 open |
| BR01/12 | BR01 | DUnitX runner exits 0 when the run aborts with an exception | `src/tests/UniWampTests.dpr:35-41`: `ExitCode := EXIT_ERRORS` is set only when results complete and `not results.AllPassed`; the `except on E: Exception do` handler only prints, so a runner initialisation or execution exception leaves exit code 0. | Process-level test: run `UniWampTests.exe` with a forced runner exception and assert a non-zero exit code (and a failure line on stderr/stdout). | Mitigated (BR01-R2); verified locally (exit contract); NQ-06 open |
| BR01/08 | BR01 | Workflow runs every branch push and unfiltered pull requests on a self-hosted Windows runner | `.github/workflows/windows-build.yml:3-22`: `push.branches: '**'`, bare `pull_request`, `runs-on: [self-hosted, windows]`, step runs `.\tests\run-all.ps1` with `ExecutionPolicy Bypass`. | CI contract check: parse the workflow and assert the trigger filters (branch allowlist / same-repo PR guard) and that untrusted forks cannot execute on the self-hosted runner. | Mitigated (BR01-R2); NQ-07 open |
| BR02/01 | BR02 | Sync dry run and real run both receive the stored password in a generated job file | `src/Ui/Ui.UniWamp.MainForm.pas:4025-4053` `ExecuteSyncProfile`: dry run calls `BuildCommandPreviewForVHost` (writes `.ffs_gui`), real run calls `ExecuteProfileForVHost` (writes `.ffs_batch`). `src/Core/Core.UniWamp.FreeFileSyncService.pas:229-235` loads the password from the secret store; `:299-319` and `:364-403` build the job; `src/Core/Core.UniWamp.FreeFileSyncBatchWriter.pas:75-98` `BuildRemoteUrl` appends `\|pass64=<base64 password>`. | Service test with a stub `FreeFileSync.exe`: after preview and after execute, assert the job carries no `pass64=` and no Base64 password (password supplied by environment or credential handle), and dry run creates no credential-bearing file. | Implemented and locally verified (BR02-R1); native gates NQ-08, NQ-09, NQ-11, NQ-12 open |
| BR02/02 | BR02 | FTPS profiles are downgraded to plain FTP while the password is still emitted | `FreeFileSyncBatchWriter.pas:75-98` `BuildRemoteUrl`: `ftps` is rewritten to `ftp` at lines 79-80 (unknown protocols also default to `ftp`), and the URL carries `\|pass64=<base64 password>`. `FreeFileSyncService.pas:138-144` copies the protocol without validating it. | Unit test: `BuildRemoteUrl` with protocol `ftps` keeps `ftps://` (or returns an explicit unsupported-protocol error) and never emits `ftp://` with a password. | Implemented and locally verified (BR02-R1); native gate NQ-09 open |
| BR02/03 | BR02 | Generated `.ffs_gui` / `.ffs_batch` files with credentials are never removed | `FreeFileSyncBatchWriter.pas:94-98` (password in URL), `:141,227` (GUI XML write), `:243,335` (batch XML write). `FreeFileSyncService.pas:299-319` writes `tmp\ffs\<profile>.ffs_gui`, `:364-403` writes `tmp\ffs\<profile>.ffs_batch`, starts the run and returns. Neither unit calls `DeleteFile` (grep over both units: none). | Service test: `ExecuteProfileForVHost` and the preview path leave no `*.ffs_batch` or `*.ffs_gui` under `FPaths.TmpDir\ffs` after success, failure and timeout. | Implemented and locally verified (BR02-R1); native gates NQ-10, NQ-12 open |
| BR03/06 | BR03 | Config migration writes version 3 and drops the legacy password before protected storage succeeds | `src/Core/Core.UniWamp.Config.pas:157` `CurrentConfigVersion = 3`; `:720-724` reads legacy `mariaDbRootPassword`; `:915-921` `Save(Paths)` runs first; `:925-931` `SaveMariaDbRootPassword` has a success branch only and clears and re-saves the field; `Save` never writes `mariaDbRootPassword` again (key appears only at read, lines 558-559); `:967` writes `configVersion`. On storage failure the plaintext key is gone from disk, the password stays in memory only, and the next load sees version 3 with no legacy key and never retries. | `ConfigHarness`: load a v2 config whose legacy password cannot be stored (secret store failure injected) -> load must report the failure, keep the legacy key and version so a later load retries, and must not report the password as migrated. | Confirmed |
| BR03/07 | BR03 | Migration saves before attempting protected storage and has no failure branch | `Config.pas:725-729` sets `Migrated`; `:915-935`: `Save(Paths)` at line 921 precedes `SaveMariaDbRootPassword` at line 925, whose `False` result falls through with `LastMigrationMessage` left as the generic success text; `:1090-1091` atomic write with `.bak`. | `ConfigHarness`: with `SaveMariaDbRootPassword` failing, assert `LastMigrationMessage` names the password failure, the active config was not advanced, and the next load retries the secret migration. | Confirmed |
| BR04/09 | BR04 | Apache stop can `taskkill /F` a stale PID after the graceful stop | `src/Core/Core.UniWamp.ApacheManager.pas:575-578` runs `httpd -k stop` and waits 4 s; `:596-617` calls `TServiceProcessSupervisor.StopOwnedProcess(State)` and then, when the HTTP (or HTTPS) port is still busy, calls `taskkill.exe /PID <State.ProcessId> /T /F` without re-checking that the PID still belongs to Apache. `src/Core/Core.UniWamp.ServiceSupervisor.pas:75-80` `StopOwnedProcess` calls `TProcessManager.StopProcess(State.ProcessId, ForceAfterMs)`. Port occupancy does not prove the original PID is still owned. | `ProcessHarness`: start an unrelated listener on the HTTP port after Apache has exited and reuse the recorded PID (or inject a stale state) -> stop must not kill a process that fails the exe-path ownership check. | Implemented — source verified; native deferred (NQ-19, NQ-20) |
| BR04/10 | BR04 | MariaDB stop runs `mysqladmin shutdown` without credentials and ignores the result | `src/Core/Core.UniWamp.MariaDbManager.pas:378-391`: `mysqladmin --port=<port> shutdown`, no `--defaults-extra-file` or user, result discarded, then `StopOwnedProcess` -> `StopProcess(State.ProcessId, 4000)`. `src/Core/Core.UniWamp.MariaDbAuth.pas:75-81` `PrependDefaultsExtraFileArg` exists but is not used by Stop. A protected root account makes graceful shutdown fail and the server falls through to forced termination. | `ProcessHarness` / `ConfigHarness`: stop a root-password-protected test instance and assert authenticated shutdown is attempted, its exit code is checked, and failure is reported before any forced kill. | Implemented — source verified; native deferred (NQ-21) |
| BR05/11 | BR05 | PHP switch saves and regenerates before restart; rollback only covers an unsuccessful restart result | `src/Core/Core.UniWamp.PhpVersionChange.pas:34-65` `CommitPhpVersionChange`: sets `SelectedPhpVersion`, calls `SaveConfig` and `GenerateAllConfigs`, then restarts Apache; rollback runs only when the restart returns unsuccessful; the `except` handler at lines 63-67 only sets `ErrorMessage`. A save or generation failure leaves the new version in config and partially generated files with no rollback. | `Test.UniWamp.PhpVersionChange` + `ConfigHarness`: inject a failure in `SaveConfig` and in `GenerateAllConfigs` -> assert the previous version, config and generated files are restored. | Confirmed |
| BR05/16 | BR05 | Standalone snapshot restore deletes the destination before copying and can leave it partial | `src/Core/Core.UniWamp.PackageManager.pas:285-312` swallows restore exceptions into a message; `:448-465` `RollbackUpdateStagingArea` recursively deletes `RestoreDir` and then copies the snapshot; the snapshot is not hash-verified before the delete. A copy failure leaves a missing or partial target. | `Test.UniWamp.PackageManager`: inject a copy failure mid-restore -> destination is either untouched or fully restored from a preserved copy; snapshot hash is verified before the destination delete. | Confirmed |
| BR06/14 | BR06 | Generated DB and admin passwords are passed in child arguments | `scripts/catalog.json:38-42` Akaunting recipe: `artisan ... --db-password ${dbPassword} --admin-password ${adminPassword}`; `src/Core/Core.UniWamp.ScriptEngine.pas:521-526` `ExpandTokens` expands the argument string; `:656-661` passes the expanded string to `StartInteractive(ExecutablePath, Arguments, ...)`; `src/Core/Core.UniWamp.ProcessManager.pas:161-171` hands the argument string to `CreateProcess` as the command line. | `Test.UniWamp.ScriptEngine` with a stub executable that logs its command line: run the Akaunting recipe and assert neither password appears in the command line (passed by environment or temporary file instead). | Confirmed |
| BR06/15 | BR06 | Generated admin password is promised in the install log but redacted by the engine | `scripts/catalog.json:12` says the generated admin password is shown in the install log above; `ScriptEngine.pas:95-99` prints `[redacted] (save it now)` and offers no later retrieval path. The user cannot complete first sign-in with the promised credentials. | `Test.UniWamp.ScriptEngine`: recipe run with a generated admin password -> log contains no secret value, and a documented one-time retrieval path (for example a paused output) returns it to the user. | Confirmed |
| BR06/17 | BR06 | Project and SSL backups include `.env` and unencrypted private keys | `src/Core/Core.UniWamp.ProjectBackupService.pas:182-196` zips the document root with `*` and `IncludeAllDirectories` (no exclusion list, so `.env` is included); `:240-250` adds SSL key/cert files; `:455-459` only checks the root is under the app folder; `:478-480` result handling. Backups are written as plaintext archives. | New backup fixture (no backup test unit exists today) or `ProcessHarness` case: project containing `.env` -> archive contains neither `.env` values nor the DB password; SSL backup archive does not contain a plaintext private key. | Confirmed |
| BR06/20 | BR06 | Shared unquoted argument strings carry project-name and path tokens | `scripts/catalog.json:18,33,59`: destinations `${www}/${projectName}` and arguments `${tools}/composer/composer.phar install --no-interaction` are built by concatenation; `ScriptEngine.pas:656-661` forwards one argument string to `CreateProcess`. A project name or destination with spaces, `&` or quotes splits or injects arguments. | `Test.UniWamp.ScriptEngine`: `ExpandTokens` with project name / destination containing spaces, `&` and `"` -> stub child receives the intended single argv entries (assert quoting or argv array). | Confirmed |
| BR06/21 | BR06 | Install output log bypasses redaction, and redaction misses common secret shapes | `src/Core/Core.UniWamp.Diagnostics.pas:41-65`: `RedactValueAfterKey` replaces only the first occurrence of each key and stops at space, tab, CR, LF, `;` or `&`; `RedactSensitiveText` applies four keys once. `src/Ui/Ui.UniWamp.ScriptManagerForm.pas:749-767` `AppendOutput` / `WriteInstallLogLine` append the raw line with no redaction. `Ui.UniWamp.MainForm.pas:4081` does call `RedactSensitiveText` for `sync-history.log`. | `Test.UniWamp.Diagnostics` and `ProcessHarness`: `WriteInstallLogLine` with `--db-password secret` and two identical secrets -> neither appears in the log; tests for repeated keys, `--flag value` form and delimiters beyond the current set. | Confirmed |
| BR07/13 | BR07 | Dashboard uses PHP 8 functions while PHP 7.4 is a supported runtime | `src/Core/Core.UniWamp.ConfigGenerator.pas:180-185` enables `php7_module` for the PHP 7 selection; `home/dashboard/apache-modules.php:14` calls the module-label helper, which uses `str_starts_with` at `home/dashboard/shared.php:332`; also `shared.php:109` `str_contains`, `shared.php:378` `str_starts_with`, `home/dashboard/projects.php:12-16` `str_contains`. On PHP 7.4 these pages fail with `Call to undefined function`. | PHP lint and page smoke under the PHP 7.4 runtime, plus a static check that no dashboard source calls `str_contains`, `str_starts_with` or `str_ends_with`. | Confirmed |
| BR07/18 | BR07 | Generated config files use ASCII (data loss) and UTF-8 with BOM | `ConfigGenerator.pas:245` writes `mariadb.ini` as `TEncoding.ASCII` (non-ASCII paths become `?`); `:294-344` writes `env.bat` (quoted `cd /d "..."`, `set ...`) as ASCII at line 344. `src/Core/Core.UniWamp.TemplateRenderer.pas:46` renders templates through `AtomicWriteTextFile` with UTF-8, and `src/Core/Core.UniWamp.AtomicFile.pas:20-31` uses `TStreamWriter` with that encoding, which emits a BOM; `home/dashboard/shared.php:16` already has to strip a BOM when reading config. | `ConfigHarness`: generate with a non-ASCII install path -> `mariadb.ini` and `env.bat` round-trip without `?`; `httpd.conf`, `php.ini`, `mariadb.ini`, `env.bat` contain no `EF BB BF` preamble. | Confirmed |
| BR07/19 | BR07 | Hosts sync decodes as ASCII and mishandles a partial managed block | `Core.UniWamp.HostsFileService.pas:81-103`: `TFile.ReadAllText(HostsPath, TEncoding.ASCII)` (line 82) turns non-ASCII host comments into `?` on the next write; the old block is removed only when both `BEGIN` and `END` markers are present, otherwise a second managed block is appended. | New hosts-file fixture (no `HostsFileService` unit test exists today; `ProcessHarness:570-704` covers sync only): hosts file with a non-ASCII comment survives round-trip; a file with `BEGIN` and no `END` is rejected with an error or repaired without duplicating the block. | Confirmed |
| BR08/22 | BR08 | Installer wrapper scripts select no PHP payload and duplicate the Standard name | `installer/UniWamp.iss:1-2` and `installer/UniWamp.Standard.iss:1-2` both define only `InstallerProfileName "Standard"`; `installer/UniWamp.Minimum.iss:1-2` defines only `"Minimum"`. Payload inclusion is driven by separate flags (`InstallerProfileAllPhp`, `InstallerProfilePhp82`, ...) tested in `installer/UniWamp.Common.issinc:75-88,120-153`; only `UniWamp.Php82..Php85.iss` and `UniWamp.Full.iss` define them. Building the generic, Minimum or Standard wrapper yields no PHP selection, and the generic and Standard wrappers produce the same display name. | Installer preprocessor test: for every wrapper, assert the defined payload flags, expected included files and a unique display name and output file name. | Confirmed |
| BR08/23 | BR08 | Bundled VC++ redistributable and PuTTY ship without licence text, and the manifest check proves little | `UniWamp.Common.issinc:62` `vc_redist.x64.exe` `dontcopy`; `:71-73` PuTTY `putty.exe`, `psftp.exe`, `pscp.exe`; no `LicenseFile` entry in the include (grep: none). `installer/GenerateDistributionManifest.ps1:8-12` `Get-Sha256Hash` returns nothing for a directory, `:79-107` records a hash of the single primary artifact file only (`installer/distribution-manifest.json:121-122`). `tests/run-all.ps1:44-53` regenerates the manifest and checks only `schemaVersion -eq 1` and `components.Count -ge 1`. | `run-all.ps1` (or a Pester check): regenerate the manifest to a temp path and compare with the committed file; assert every bundled component has licence/source metadata and a directory hash. | Confirmed |
| BR08/24 | BR08 | Beta bootstrap scripts can mutate the repository or run despite `-DryRun` | `scripts/bootstrap-beta-release.ps1:2` declares `SupportsShouldProcess`; `Get-OrCreateLabel` (`:61-66`) and `Get-OrCreateMilestone` (`:94-99`) call mutating `gh api --method POST` with no `$DryRun` or `ShouldProcess` guard, and `:488-495` always calls them; the default repository is hard-coded as `ketandholakia/uniwamp` (line 5). `scripts/create-beta-issues.ps1:399-435` follows the same write/`& gh @args` pattern. | Pester test: run both scripts with `-DryRun` against a recording `gh` shim and assert zero mutating calls and no leftover temp directories. | Confirmed |
| BR08/25 | BR08 | README and release notes advertise beta artifacts while the build is alpha | `README.md:225-250` lists `UniWamp-*-Setup-v0.2.0-beta.exe`; `UniWamp.Common.issinc:3-4` defines `MyAppVersion "0.2.0.0"` and `MyAppDisplayVersion "v0.2.0-alpha"`; `GenerateDistributionManifest.ps1:113-120` writes `releaseVersion "v0.2.0-alpha"`; `docs/releases/v0.2.0-beta.md:5,30` states `v0.2.0-beta`; local tags are only `v0.1.0-alpha` and `v0.2.0-alpha`. A tester can verify or distribute the wrong candidate. | Documentation/version contract check: one expected version source compared against the installer include, generated manifest, README example names and release notes status; fails on any mismatch. | Confirmed |

## Notes on trace

- Line numbers refer to `cfdcbda91324f49671c89560a38b372b9aa4a8cf` and are the lines read during BR00.
- BR02/02 and BR02/03 share `BuildRemoteUrl` with BR02/01; BR03/06 and BR03/07 share the migration block
  and should be fixed and verified together in BR03.
- BR08/22 needs an owner decision on the intended profile set (generic, Minimum, Standard, Php82..85, Full)
  before wrappers are rewritten; BR08/25 needs the same decision on the release label (alpha vs beta).

## BR01 update (2026-12-20)

BR01/04, BR01/05, BR01/08 and BR01/12 are implemented and detailed in `docs/beta-review/BR01.md`.
BR01-R2 final source acceptance: `docs/beta-review/BR01-R2-exit-review.md`. Deferred native Windows qualification is tracked in `docs/beta-review/NATIVE-QUALIFICATION.md` as NQ-01..NQ-07 (T04 hosts backup, T16 wrapper propagation, T19 registry isolation, ConfigHarness complete, ProcessHarness complete, run-all.ps1 end-to-end, external CI runner trust). All seven remain OPEN release gates; none is marked passed.
Status: Verified locally where the sandbox permits (app build 0 errors, DUnitX 25/25, runner exit contract 0/1/1/2/3, RegTest T01–T12/T18). T04/T19, complete ConfigHarness/ProcessHarness and run-all end-to-end require a native Windows host that permits `ReplaceFile` and HKCU writes. `tests/verify-br01-native.ps1` is present and syntax-validated (identity guards exit 1 on wrong root/origin); its native run remains deferred.

## BR02 — FreeFileSync Safety and Credential Protection

Status: source complete, native qualification deferred. Details: `BR02.md`, `BR02-test-matrix.md`, `BR02-exit-review.md`.

| Finding | Status | Resolution |
| --- | --- | --- |
| BR02/01 | Implemented — 27 new DUnitX tests pass locally; UI manual check open | Dry run disabled fail-closed in service (no launch/no batch/no config mutation) and UI (menus/checkbox disabled, confirmation required); preview command line only, never creates executable batch; generated job files contain no password/pass64. |
| BR02/02 | Implemented — tests pass locally; native UX open | FTPS and SFTP rejected explicitly with no downgrade/fallback; explicit password-free FTP retained with percent-encoded URL; unknown/empty host rejected. |
| BR02/03 | Implemented — tests pass locally; hard-kill/cancel native open | Unique GUID batch paths, `CREATE_NEW` exclusive writes, cleanup in `finally`, foreign-file preservation, non-destructive legacy artifact warning and manual remediation procedure. |

## BR03 — Configuration Lifecycle and Migration Qualification (BR03-R1, 2026-12-20 UTC)

Status: source complete, native qualification deferred. Details: `BR03.md`,
`BR03-test-matrix.md`, `BR03-migration-recovery.md`, `BR03-exit-review.md`,
`BR03-R1-exit-review.md`. Verdict: **BR03-R1 SOURCE ACCEPTED — NATIVE QUALIFICATION DEFERRED**.

| Finding | Status | Resolution |
| --- | --- | --- |
| BR03/06 | Implemented — deterministic tests pass; native DPAPI/replacement deferred (NQ-14..NQ-17) | Legacy credential is resolved against existing protected state, written only when required, verified by readback, and the sanitized configuration (no plaintext key/value) is persisted last. Any store failure/mismatch/read failure preserves the original file and reports `LastMigrationFailed`/`clsLegacyMigrationRequired` read-only so a later load retries. |
| BR03/07 | Implemented — tests pass; native deferred | Explicit operation order `secret.read;secret.write;secret.read;config.write` (or `secret.read;config.write` when a matching credential exists); failure branch no longer reports success. Conflicting existing protected credential is preserved without overwrite and the conflict is reported. |

Coverage: 40 new BR03 DUnitX tests in registered `src/tests/Test.UniWamp.ConfigGenerator.pas`
(62 existing unchanged; combined 102/102 passed on final closure tree, five repeats exit 0).
BR03-T01..T40: 40 PASS deterministic source coverage (BR03-T25 and BR03-T40 closed on
2026-12-21 by no-plaintext-backup, moved-credential portability, Unicode/space root and external
`www` tests); native cross-machine DPAPI qualification remains NQ-18 (NQ-14..NQ-18 open).
## BR04 — Service Stop and Process Ownership

Status: BR04-R1 source accepted, native qualification deferred. Details: `BR04.md`,
`BR04-process-ownership.md`, `BR04-service-lifecycle.md`, `BR04-test-matrix.md`,
`BR04-exit-review.md`, `BR04-R1-exit-review.md`.

| Finding | Status | Resolution |
| --- | --- | --- |
| BR04/09 | Implemented — BR04-R1 source accepted; 54 BR04 tests pass locally (154/154 combined); native deferred (NQ-19, NQ-20) | Apache stop no longer runs `taskkill` on a stored PID or port owner. Ownership uses full process identity bound to installation root and role; identity is re-verified before waiting and before forced termination; foreign listeners/processes are left untouched; forced termination is reachable only for Apache after graceful helper failure. R1: marker-write failure after readiness cleans up the started process (or retains the PID); stale-marker stop refusal; accurate busy-port messages; PID-only backend termination removed. |
| BR04/10 | Implemented — BR04-R1 source accepted; 54 BR04 tests pass locally (154/154 combined); native deferred (NQ-21) | MariaDB stop uses a protected temporary `--defaults-extra-file` with the stored credential and `--user=root`, runs authenticated `mysqladmin shutdown` first, checks helper/server results, classifies auth failure, removes the option file only after helper exit (centralized finalizer; retained path reported; 24h stale sweep), keeps secrets out of arguments/diagnostics, and never permits forced termination. R1 fixed the missing `--user=root` argument. |

Coverage: 54 BR04 DUnitX tests (38 BR04 + 16 BR04-R1 additions; combined 154/154 passed on the
final closure tree, 5 repeated runs) in registered units: `Test.UniWamp.ServiceOwnership.pas`
(14), `Test.UniWamp.ServiceLifecycle.pas` (25), `Test.UniWamp.ServiceReadiness.pas` (12),
shared `Test.UniWamp.BR04Support.pas`, and `Test.UniWamp.MariaDbAuth.pas` (3 preserved
`TMariaDbAuthTests`). BR04-T01..T56: 39 PASS, 11 PARTIAL, 6 DEFERRED; open native
qualification items are NQ-19..NQ-24 (NQ-01..NQ-18 preserved). Schema version unchanged (3);
distribution manifest unchanged.

## BR05 verification (2026-12-21)

BR05/11 and BR05/16 are implemented and source accepted under BR05 (see
`docs/beta-review/BR05.md`, `BR05-php-switch-transaction.md`, `BR05-package-restoration.md`,
`BR05-recovery-protocol.md`, `BR05-test-matrix.md`, `BR05-exit-review.md`). Deterministic
DUnitX coverage is implemented in `src/tests/Test.UniWamp.PhpVersionChange.pas` (62 new tests:
48 numbered + 14 extra). On the final working tree: build 0 errors, 216/216 tests passed, five
repeated runs 216/216, harness builds and smoke passed, `git diff --check` clean, manifest
unchanged. Native qualification is deferred to NQ-25..NQ-29. Changes remain uncommitted for
review.

| Finding | Status | Resolution |
| --- | --- | --- |
| BR05/11 | Implemented — BR05 source accepted; 62 BR05 tests pass locally (216/216 combined); native deferred (NQ-25, NQ-27, NQ-28) | PHP switch now runs as a journaled transaction: candidate validation, config backup, staged generation/validation, owned Apache stop, staged promotion, config save, selection reload verification, Apache restart/readiness, then journal delete; any failure or cancellation after mutation rolls back configuration, generated files, selection and Apache running state; primary/secondary/cleanup errors and recovery-required state are reported. |
| BR05/16 | Implemented — BR05 source accepted; 62 BR05 tests pass locally (216/216 combined); native deferred (NQ-26, NQ-27) | Snapshots are created with a SHA-256 manifest and verified before restore; restore stages a verified copy, preserves the existing destination and reports errors without delete-before-copy; promotion is journaled with backup restoration on failure; `TPackageManager` delegates promotion and rollback restore to the recovery core. |

Coverage: 62 BR05 DUnitX tests (48 numbered + 14 extra scenario tests) in
`Test.UniWamp.PhpVersionChange.pas`; combined suite 216/216 passed, 5 repeated runs.
BR05-T01..T60: 43 PASS, 16 PARTIAL, 1 DEFERRED; open native qualification items are
NQ-25..NQ-29 (NQ-01..NQ-24 preserved). Note: internal test method labels `BR05_Txx` are not
the scenario IDs; mapping is in `BR05-test-matrix.md`. Schema version unchanged; distribution
manifest unchanged.

## BR05-R1 — Recovery integrity review, atomic file safety and local checkpoint

Verdict: **BR05-R1 SOURCE ACCEPTED — NATIVE QUALIFICATION DEFERRED** (details in
`BR05-R1-exit-review.md`; atomic file policy in `BR05-atomic-file-review.md`).

| Finding | Status | Resolution |
| --- | --- | --- |
| BR05-R1/01 | FIXED | `Core.UniWamp.AtomicFile`: removed the unconditional `MoveFileEx` fallback after `ReplaceFile` failure (it lost destination DACL/owner/attributes/streams and could mask the original error). Existing destinations now use `ReplaceFile` only; original Win32 error preserved in `EAtomicFileError`; temp cleanup failures reported without losing the original error; missing destinations still created through `MoveFileEx`. Platform collaborators are injectable with native defaults. |
| BR05-R1/02 | FIXED | `Core.UniWamp.PhpSwitchTransaction`: rollback after a first-time promotion (no previous generated directory) now removes the promoted directory so the prior absence is restored; backup cleanup when recovery metadata cannot be established; metadata phase failure reports `PrimaryError`; `LastDurablePhase` updates only after a durable write. |
| BR05-R1/03 | FIXED | `Core.UniWamp.Recovery`: journaled promotion rollback returns displaced new package content to its staging path and reports a complete rollback; `DeleteRecoveryMetadata` verifies the journal file is actually removed. |
| BR05-R1/04 | FIXED | `Core.UniWamp.PackageManager`: update staging and rollback snapshot names are sanitized and containment-checked (`..`, `.`, leading/trailing dot, invalid characters rejected) so package names cannot escape the updates directory. |
| BR05-R1/05 | VERIFIED | 15 atomic-file scenario tests (T01–T15) plus native-default platform test and 4 regression tests added; suite 236/236 passed (5 repeated runs); build 0 errors, 0 compiler warnings (17 hints); harnesses, runner self-tests, smoke, `git diff --check` and manifest check pass. |
| BR05-R1/06 | OPEN (native) | NQ-25..NQ-29 preserved and open; NQ-29 wording updated (no fallback); NQ-30 added for native `ReplaceFile` security descriptor/owner/attributes/streams preservation. |

Coverage: 236 DUnitX tests (154 existing + 62 BR05 + 20 BR05-R1); 5 repeated runs 236/236.
BR05-T01..T60 status counts unchanged (43 PASS, 16 PARTIAL, 1 DEFERRED); BR05-R1 mappings are
in `BR05-test-matrix.md`. Schema version unchanged; distribution manifest unchanged.

## BR06 status (source accepted — native qualification deferred)

BR05-R1 was committed locally as `11666940da02eda6796db511920ceaef3e514335`. BR06 was reviewed
and committed locally as `29de07044e32e18f4bd5178945712f7dbaa27020`. Source and local verification
complete; native qualification NQ-31..NQ-35 deferred (see `BR06-exit-review.md`).

| Finding | Status | Resolution |
| --- | --- | --- |
| BR06/14 | FIXED (source) | Generated passwords removed from all recipe arguments; `ValidateStepCredentialPolicy` refuses credential placeholders in `run` steps; WordPress/WooCommerce use `credentialPrompt: dbpass` over stdin; Akaunting and OpenCart disabled with reasons. Native WP-CLI prompt run unverified (NQ-31). |
| BR06/15 | FIXED (source) | Generated admin password is registered for redaction and transferred to `TAdminCredentialHandoff`; the script manager form shows a masked read-only field with explicit Reveal/Hide and Copy buttons, save-before-closing guidance, no automatic clipboard population and clears on destroy. WP/Woo admin password produced by WP-CLI is redacted with reset guidance. Native UI exercise deferred (NQ-33). |
| BR06/17 | FIXED (source) | `Core.UniWamp.BackupPolicy` excludes private keys, `.env`/framework config, DB exports, auth tokens and SSH credentials by default; `TBackupOptions` provides explicit off-by-default opt-in for private keys and configuration secrets with disclosure warning; manifest v2 records the choices, warnings and omitted categories; SSL key files copied only with opt-in; legacy manifests default to version 1; unsupported versions rejected; restore reports intentionally omitted sensitive content and restore requirements. Native archive/restore exercise deferred (NQ-34). |
| BR06/20 | FIXED (source) | Split-token, individually quoted structured arguments with trailing-backslash handling, unresolved-placeholder, control-character and credential-placeholder rejection. |
| BR06/21 | FIXED (source) | Central redaction for listed secret shapes with streaming line-buffered redactor and bounded buffering; fixed `pass=`, Authorization/Bearer ordering, URL userinfo and leading `.ssh\` path handling; 34 compiler warnings/hints. Residual note: every diagnostics call site was not exhaustively re-audited. |
| BR06 tests | VERIFIED | BR06-T01..T64 in `src/tests/Test.UniWamp.ScriptEngine.pas`; `src/test.bat` 300/300 passed, focused `--run:Test.UniWamp.ScriptEngine.TBR06` 64/64 passed, zero-match filter exit 3, five repeated runs 300/300, build 0 errors, runner self-tests 1/1/2/3/0, harness builds exit 0, smoke passed, catalog validated (41 items, 2 disabled), `git diff --check` clean, manifest unchanged. Rerun at the BR06 checkpoint on `29de07044e32e18f4bd5178945712f7dbaa27020`. |

Coverage: 300 DUnitX tests (236 baseline + 64 BR06); `src/build.bat` 0 errors, 34 warnings/hints.
Native qualification NQ-31..NQ-35 remains open; BR06 committed as `29de07044e32e18f4bd5178945712f7dbaa27020`.

## BR07 status (BR07-D source qualified — native qualification deferred; local checkpoint)

BR07 changes are committed locally on top of `29de07044e32e18f4bd5178945712f7dbaa27020`
(commit message `fix: preserve hosts data and improve portable configuration and dashboard compatibility (BR07)`;
exact SHA: `git log -1 --format=%H -- docs/beta-review/BR07-D-checkpoint.md`). Not pushed, not tagged.
Implemented: portability helpers and BOM-free UTF-8 generated configuration, escaped UTF-8 `env.bat`
with path validation and quoted echo lines, byte-preserving hosts managed-region editing with
conflict detection, transactional vhost recovery, dashboard PHP 7.4 compatibility, verified service
states, bounded whitelisted log reading, error redaction, Unicode-safe PHP CLI `-c` selection, real
consumer portability verifier with negative controls, and `scripts/verify-br07-dashboard.php`.

| Area | Status | Evidence |
|---|---|---|
| BR07 encoding/portability | SOURCE QUALIFIED — NATIVE CONSUMER QUALIFICATION DEFERRED | `PortableFiles.pas`, `TemplateRenderer.pas`, `ConfigGenerator.pas`, `ScriptEngine.pas`; fixtures T01–T15b in `Test.UniWamp.ConfigGenerator.pas` and `BR07D_T01`..`T07` in `Test.UniWamp.ScriptEngine.pas` pass; `scripts/verify-br07-portability.ps1` 140/140 across 7 roots x 5 PHP runtimes x 4 consumers, `-SelfTest` 7/7 negative controls |
| BR07 hosts preservation/conflict | SOURCE QUALIFIED — NATIVE QUALIFICATION DEFERRED | `HostsFileService.pas` byte-level editor; fixtures T16–T35 in `Test.UniWamp.VHostManager.pas` (`THostsFileBR07Tests`) pass; real hosts file and standard-user token unverified (`NQ-37`) |
| BR07 vhost recovery | SOURCE QUALIFIED — NATIVE QUALIFICATION DEFERRED | `Core.UniWamp.VHostTransaction.pas` transactional Add/Update/Delete with prior-state capture, rollback, recovery artifacts and primary/secondary error reporting; `HostsFileService.pas` managed-region restore/conflict; `VHostManager.pas` routing and prior-certificate preservation; `Runtime.pas` restart wiring; fixtures T36–T45 plus T36b/T39b/T41b/T43b–T43d/T45b/T45c in `Test.UniWamp.VHostManager.pas` (`TVHostTransactionBR07Tests`) pass; live certificate/restart unverified (`NQ-38`, `NQ-39`) |
| BR07/13 dashboard compatibility | VERIFIED (local) | `scripts/verify-br07-dashboard.php` exit 0, 15/15 aggregate checks x 5 runtimes (php74/82/83/84/85); PHP 7.4 loopback behavioural checks; Apache-served execution unverified (`NQ-44`) |
| Tests on current tree | VERIFIED | `src/build.bat` 0 errors/36 warnings; `src/test.bat` 361 found/361 passed (300 existing + 35 BR07-R1 + 18 BR07-B + 1 BR07-C + 7 BR07-D); focused ConfigGenerator 57/57, VHostManager 41/41, ScriptEngine 72/72 (five repeats exit 0); runner self-tests 1/1/2/3/0 and zero-match exit 3; harness builds and smoke exit 0; portability 140/140 and negative controls 7/7; catalog 41/41 unique/2 disabled; manifest unchanged; `git diff --check` exit 0 |
| BR07 native qualification | OPEN — DEFERRED | `NQ-36`..`NQ-45` in `NATIVE-QUALIFICATION.md` |

See `BR07.md`, `BR07-portability-encoding.md`, `BR07-encoding-contract.md`,
`BR07-dashboard-compatibility.md`, `BR07-hosts-preservation.md`, `BR07-vhost-recovery.md`,
`BR07-test-matrix.md`, `BR07-exit-review.md`, `BR07-D-checkpoint.md`.

## BR08 — Installer standardization and payload correctness (BR08-B)

Status date: 2026-12-22. BR08-A parent checkpoint: `5965732d4fc5e74c3c69b689c9235986870b9dae`
(`docs(br08-a): checkpoint approved installer audit and decisions`, not pushed).
Operator decisions are recorded in `BR08-operator-decisions.md` (D01..D18); BR08-B implements the
approved installer scope in source. Inno Setup (`ISCC.exe`) is not installed on this host, so no
installer was compiled and no native installation, upgrade, or uninstall was executed. Actual
installer compilation is not reported as passed.

| Area | Status | Evidence |
|---|---|---|
| BR08-B profiles, payload, version identity, build script | SOURCE COMPLETE — INSTALLER COMPILATION DEFERRED | Five active wrappers (`UniWamp.Php82.iss`, `UniWamp.Php83.iss`, `UniWamp.Php84.iss`, `UniWamp.Php85.iss`, `UniWamp.Full.iss`) include `UniWamp.Common.issinc`; retired `UniWamp.iss`, `UniWamp.Minimum.iss`, `UniWamp.Standard.iss` fail with explicit `#error`; single version source `UniWamp.Version.issinc` (`0.2.0-beta` / `v0.2.0-beta` / `0.2.0.0`); output names `UniWamp-0.2.0-beta-<Profile>-x64.exe`; shared `AppId`/`AppMutex`; `x64compatible`; per-profile PHP payload; preserved user-data paths; path/transition/recovery/identity/lock gates; `build-installer.bat` profiles/`all`/`validate`; `BR08-B-profile-matrix.md` |
| BR08-B upgrade and preservation policy | SOURCE COMPLETE — NATIVE QUALIFICATION DEFERRED | Ownership matrix (11 items), 8 pre-installation gates, transition matrix, 12 upgrade scenarios with expected behavior, protection, source location, remaining risks and native requirement; acknowledged gap: no installed-version comparison, so same-profile downgrade is structurally allowed; `BR08-B-upgrade-policy.md` |
| BR08-B tests on current tree | VERIFIED (static/simulation/unit only) | `scripts/verify-br08-installer-profiles.ps1` 30 found/30 passed/0 failed exit 0; `-NegativeControls` 42 found/42 passed/0 failed exit 0 (30 checks + 12 synthetic controls, not 60 tests); `installer/build-installer.bat validate` 30 found/30 passed exit 0; `./src/tests/UniWampTests.exe` 361 found/361 passed/0 failed/0 errored exit 0; `git diff --check` exit 0; `installer/distribution-manifest.json` unchanged from BR08-A (`releaseVersion='v0.2.0-alpha'`); `BR08-B-test-matrix.md` |
| BR08-B native qualification | OPEN — DEFERRED | `NQ-46`..`NQ-55` in `NATIVE-QUALIFICATION.md` (compilation, payload inventory, install, reinstall/upgrade, cross-profile upgrade, blocked transitions, guards/prerequisite exit codes, uninstall, wizard path/Unicode, compiled version metadata) |
| BR08-B documentation and checkpoint | LOCAL COMMIT `5496f8dfa989ee52e927320c7f19e186742130b2` (NOT PUSHED) | `BR08-B.md`, `BR08-B-profile-matrix.md`, `BR08-B-upgrade-policy.md`, `BR08-B-test-matrix.md`, `BR08-B-exit-review.md`; updated `README.md`, `docs/installation.md`, `docs/RELEASE_PROCESS.md`, `register.md`, `NATIVE-QUALIFICATION.md`; BR08-B checkpoint commit on `main`, parent `5965732d4fc5e74c3c69b689c9235986870b9dae`, not pushed/tagged/signed; no BR08-C work, manifest regeneration, dependency download, or Inno Setup installation; verdict **BR08-B CHECKPOINT COMPLETE — INSTALLER COMPILATION DEFERRED** |

Finding disposition for the BR08 section:

- BR08/22 (profiles/payload): addressed in source by active profile wrappers and payload selection; native compilation and inventory deferred (`NQ-46`, `NQ-47`).
- BR08/23 (licence text and manifest depth): untouched in BR08-B by operator scope; manifest regeneration and independent approved input inventory belong to BR08-C. BR08-C1 update (2026-12-22): dependency inventory, schema, observation and approval-gate tooling are in place; all 24 components remain PENDING, so BR08/23 remains **OPEN** until the complete integrity pipeline is qualified.
- BR08/24 (beta bootstrap scripts): not in BR08-B scope; no script was run.
- BR08/25 (version identity/docs consistency): installer version source, output names, README, `docs/installation.md`, `docs/RELEASE_PROCESS.md` aligned to `0.2.0-beta`; tracked manifest (`v0.2.0-alpha`), historical release notes and tags remain unchanged for BR08-C/operator decision (`NQ-55`).

See `BR08-B.md`, `BR08-B-profile-matrix.md`, `BR08-B-upgrade-policy.md`,
`BR08-B-test-matrix.md`, `BR08-B-exit-review.md`.

## BR08-C1 — Dependency inventory and provenance (BR08/23 status update)

Status date: 2026-12-23 (R1 reconciliation). Base HEAD: `dcfce4431972e273a42a1b34d2efa11e94d5a3e2`.
BR08-C1-R1 changes are uncommitted for operator review until the checkpoint commit.

Verdict: **BR08-C1 SOURCE COMPLETE — DEPENDENCY APPROVALS PENDING**

| Area | Status | Evidence |
|---|---|---|
| Dependency schema and inventory | SOURCE COMPLETE — APPROVALS PENDING | `installer/integrity/dependencies.schema.json` (draft-07, `schemaVersion` `1.1`, accepts legacy `1.0`; lifecycle `ACTIVE`/`RETIRED`); `installer/integrity/dependencies.json` with 24 records (23 active: 20 required, 3 Full-only optional, `UNKNOWN` versions 0; 1 retired Memcached); all 23 active technical and redistribution `PENDING`; `expectedSize` and `expectedSha256` null |
| Local observation and comparison tooling | VERIFIED (synthetic + production observation) | `scripts/Get-UniWampDependencyInventory.ps1`: read-only, deterministic, exit 0 on the workspace (23 active components present, 1 retired excluded); `scripts/Test-UniWampDependencies.ps1`: Inventory exit 0, Compare `All`/Full 69 pending and PHP82–85 51 pending, Eligibility 182/46/34 pending, 0 errors and 0 warnings for every profile; `scripts/verify-br08-dependencies.ps1` 43 found/43 passed/0 failed exit 0 |
| Approval tracker | OPEN — PENDING | `docs/beta-review/inventory/BR08-dependency-approvals.csv` (24 rows): independently approved 0, local-observation-only 23, retired 1, missing independent provenance 23, missing verified redistribution evidence 23 |
| BR08/23 disposition | **OPEN** | Dependencies are not independently approved; no profile is release-eligible; VC++ redistribution-terms evidence and operator approval for all 23 active components remain operator actions; Memcached is RETIRED with history retained; keep BR08/23 open until the complete integrity pipeline is qualified |
| BR08-C2 eligibility | NOT ELIGIBLE / NOT STARTED | BR08-C2 is outside BR08-C1 boundaries and blocked while approvals are pending and BR08/23 is open |
| Existing manifest and installer preservation | VERIFIED UNCHANGED (manifest) / UPDATED (Memcached retirement) | `installer/distribution-manifest.json` unchanged (`f0261925cd3f7091df1478d4dc9a7f931aa041005c2bdc59a7687c892e90c16d`); BR08-B verifier 30/30 and negative controls 43/43 exit 0; `installer/build-installer.bat validate` 30/30 exit 0; `src/tests/UniWampTests.exe` 361/361 exit 0; `git diff --check` exit 0 |

See `BR08-C1.md`, `BR08-C1-dependency-model.md`, `BR08-C1-provenance-policy.md`,
`BR08-C1-profile-coverage.md`, `BR08-C1-test-matrix.md`, `BR08-C1-version-evidence.md`,
`BR08-C1-R1-exit-review.md`, `BR08-C1-exit-review.md`, `inventory/BR08-dependency-approvals.csv`.

## BR08-C2 — Distribution manifest generation and payload integrity (BR08/23 status unchanged)

Status date: 2026-12-23. Base HEAD: `f0a5e93c6480fddc369bedde86d4b067847e3c01`.
BR08-C2 changes are uncommitted for operator review.

Verdict: **BR08-C2 SOURCE COMPLETE — PRODUCTION RELEASE GENERATION BLOCKED AS EXPECTED**

| Area | Status | Evidence |
|---|---|---|
| Manifest schemas and pipeline | SOURCE COMPLETE | `installer/integrity/build-artifacts.schema.json`, `payload-manifest.schema.json`, `distribution-manifest.schema.json` (draft-07, `schemaVersion` 1.0); `scripts/UniWamp.Manifest.Common.ps1`; `scripts/New-UniWampBuildInventory.ps1`, `New-UniWampPayloadManifest.ps1`, `New-UniWampDistributionManifest.ps1` (Generate + VerifyChain); Development/SyntheticTest/Release modes; deterministic ordinal ordering, UTF-8 no BOM, no timestamps |
| BR08-C2 regression suite | VERIFIED (synthetic isolated) | `scripts/verify-br08-manifests.ps1`: 40 found/40 passed/0 failed exit 0 (T01–T40 incl. chain drift, mode rejection, payload safety classes, exit-code propagation) |
| Existing suites on C2 tree | VERIFIED (C2 files do not affect their inputs) | BR08-C1 dependency verifier 43/43 exit 0; BR08-B installer profile verifier 30/30 exit 0; BR08-B negative controls 43/43 exit 0; DUnitX 361/361 retained (no Delphi input touched) |
| Development observation (real repo) | STAGED DIAGNOSTIC — NON-RELEASE | build 2 artifacts; payload PHP82 3113 files / 1575 exclusions / 34 pendings exit 2; distribution staged with all three upstream bindings, `finalArtifact.present=false`; outputs untracked under `installer/integrity/staging/` |
| Production release eligibility | BLOCKED AS EXPECTED (exit 2) | Release payload PHP82 52 pendings / Full 70 pendings / distribution PHP82 54 pendings, no record written; C1 register (34/46 per-profile) remains the authoritative approval model; BR08-C2 modified no approval state |
| Tracked manifest preservation | VERIFIED UNCHANGED | `installer/distribution-manifest.json` SHA-256 `f0261925cd3f7091df1478d4dc9a7f931aa041005c2bdc59a7687c892e90c16d` before and after; `git status` clean on tracked manifest and dependency inventory; `git diff --check` exit 0; generators refuse protected production paths (suite T39) |
| BR08/23 disposition | **OPEN** (unchanged) | BR08-C2 does not touch approvals; independent approval and redistribution evidence remain operator actions; release generation stays structurally blocked |

Defects found and fixed during C2 (details in `BR08-C2-exit-review.md`):
protected-path guard root-anchoring (one tracked-manifest overwrite during
development, restored via `git restore`, SHA re-verified), Windows PowerShell
5.1 OrderedDictionary pipeline trap, leading-separator relative paths, dotted
property resolution, over-broad payload safety exclusions, `{tmp}` target
stage support, default root resolution.

See `BR08-C2.md`, `BR08-C2-manifest-schemas.md`, `BR08-C2-generation-pipeline.md`,
`BR08-C2-integrity-bindings.md`, `BR08-C2-test-matrix.md`, `BR08-C2-exit-review.md`.

## BR08-C3 — Manifest integrity qualification, integration and local checkpoint

Status date: 2026-12-23. Base HEAD: `f0a5e93c6480fddc369bedde86d4b067847e3c01`. Combined BR08-C2/C3 checkpoint commit created locally: 2b8cf2ccc1a5563437f52ae7da1a749acb76cc3f (parent f0a5e93c6480fddc369bedde86d4b067847e3c01, 25 files); record-SHA follow-up commit documented below; not pushed or tagged.

Verdict: **BR08-C2/C3 CHECKPOINT COMPLETE — PRODUCTION ELIGIBILITY BLOCKED AS EXPECTED**

| Area | Status | Evidence |
|---|---|---|
| C2 implementation review and corrections | COMPLETE | genuine defects fixed: `@()`-on-List runtime trap (overlap guard), un-captured `Test-ManifestModeCompatibility` returns, VerifyChain build-artifact source resolution, validator required-property presence semantics, schema path patterns aligned to real payload (`!init.lua`), shipped `extras/ssl` false-positive removed, Release production anchoring (root + authoritative inventory + upstream paths; substitution exits 3) |
| Payload exclusion policy | CALIBRATED AND PROVEN | mixed-content fixtures: MariaDB `share/*.sql` and auth plugins INCLUDED (T18/T20), Lite XL `data/colors` INCLUDED (T22), `{tmp}` redist stage preserved (T24); customer exports, credentials, `.env`, private keys, user certificates (`machine-configuration`), machine config, customer projects, recovery journals, temp files, test binaries, git metadata, staging diagnostics, retired Memcached all EXCLUDED with recorded reasons (T19/T21/T23/T25, C2 T16/T24–T27) |
| Filesystem containment | VERIFIED (junctions native; symlinks deferred) | reserved device names, trailing dots/spaces, ADS, drive-relative/UNC/absolute/traversal rejected; root containment separator-terminated (no bare prefix); real unprivileged junctions rejected with subtree skip (T15/T16); input-output overlap guard (T23); symlink creation deferred (NQ-56) |
| Integrity chain | VERIFIED | mandatory bindings (missing/null/empty → exit 1: T01–T03), profile/version/revision/architecture substitution detected (T04–T07), stale upstreams detected (T08–T10), structural validation + record↔payload cross-checks inside VerifyChain; independent VerifyChain on the fresh staged record: exit 0 |
| BR08-C3 suite | VERIFIED | `scripts/verify-br08-integrity-chain.ps1`: 30 found/30 passed/0 failed exit 0 |
| Final consolidated battery | VERIFIED | C2 40/40 exit 0; C1 43/43 exit 0; BR08-B verifier 30/30 exit 0; BR08-B controls 43/43 exit 0; `build-installer.bat validate` 30/30 exit 0; schema validation of all staged records exit 0; DUnitX 361/361 retained (no Delphi input touched); `git diff --check` exit 0; tracked manifest `f0261925cd3f7091df1478d4dc9a7f931aa041005c2bdc59a7687c892e90c16d` unchanged |
| Production eligibility (all profiles) | BLOCKED AS EXPECTED (exit 2) | Release payload PHP82–85: 52 pendings each; Full: 70; distribution PHP82: 54; reason-level reconciliation in `BR08-C3-eligibility-accounting.md` (C1 34/46 = tech+redist; delta = expected-hash evidence + upstream mode consistency); no release record written; BR08/23 unchanged OPEN |
| Staging safety | COMPLETE | narrow `installer/integrity/staging/` ignore rule (schemas/inventory remain tracked, verified via `git check-ignore`); freshness classifier proven (T10) |
| Evidence classification | CORRECTED | C2 suite = 40 unique checks (5 positive, 3 determinism, 16 negative, 5 policy, 8 integrity preservation, 2 release refusal, 1 exit-code); combined C2/C3 evidence = 70 unique checks |
| Local checkpoint | LOCAL COMMIT (NOT PUSHED) | staged content reviewed (schemas, library, 3 generators, 3 verifiers/suites, validator, `.gitignore` rule, 6 C3 docs, corrected C2 docs, register, NQ); staging diagnostics and unrelated files excluded; `git diff --cached --check` exit 0 |

See `BR08-C3.md`, `BR08-C3-integrity-review.md`, `BR08-C3-payload-policy.md`,
`BR08-C3-eligibility-accounting.md`, `BR08-C3-test-matrix.md`, `BR08-C3-exit-review.md`.

## BR08-D — Release automation, PowerShell WhatIf, idempotency and CI safety

Status date: 2026-12-23. Base HEAD: `0afd83cc9f115260bc072331e95404a42621631a` (BR08-C2/C3 checkpoint + SHA-record commit). BR08-D checkpoint commit: 465f7d5783bba34c598e784fcfe4c8f1dfdc6c17 (parent 0afd83cc9f115260bc072331e95404a42621631a, 18 files); SHA-record follow-up commit documented below. Not pushed or tagged.

Verdict: **BR08-D SOURCE COMPLETE — PRODUCTION RELEASE GENERATION BLOCKED AS EXPECTED**

| Area | Status | Evidence |
|---|---|---|
| Release orchestrator | SOURCE COMPLETE | `scripts/Invoke-UniWampRelease.ps1`: preflight → BR08-C1 eligibility verification → workspace state → build inventory → payload manifests → BR08-E compiler boundary (recorded, never invoked) → distribution manifests → VerifyChain; modes Development/SyntheticTest/Release; profiles PHP82–85/Full/All; Release production-anchored (exit 3 on non-authoritative roots), blocked exit 2 while BR08/23 is open |
| ShouldProcess (-WhatIf) | VERIFIED | native `SupportsShouldProcess`; all mutations guarded; read-only checks always run; `-WhatIf` wins over the inert `-Force`; zero-write proofs T01/T02; production dry-run exit 2 with staging byte-identical (T03); ConfirmImpact Medium keeps CI prompt-free |
| Idempotency & atomic writes | VERIFIED | repeat runs byte-identical + VerifyChain green (T04); temp-file + `File.Replace`/`Move` atomic write; failed run never corrupts prior records (T05) |
| Runtime determinism | OPTION A IMPLEMENTED | repository-owned canonical JSON writer (2-space, LF, insertion order, invariant integers, explicit nulls) in `UniWamp.Manifest.Common.ps1`; PS 5.1 vs pwsh 7 byte-identical records and digests proven (T09); CI pins `shell: powershell` |
| Clean-tree enforcement | VERIFIED | tracked-dirty + untracked-in-payload-root classification with payload-root containment (T06–T08); Release gate fires after approvals; `workspaceState` metadata recorded in all record schemas; non-payload untracked files and ignored diagnostics never block |
| CI safety | COMPLETE | new validation-only `manifest-integrity` job in `windows-build.yml` (5.1 pinned, contents:read, no persist-credentials, explicit exit propagation, no compile/sign/tag/publish/approval bypass); `docs-site.yml` untouched; no secrets referenced |
| C3 sanity checks | COMPLETE | validator required-presence semantics proven (omitted nullable → exit 1; explicit null → exit 0) via null-preserving JSON loader (pwsh7 `-AsHashtable` / PS 5.1 `JavaScriptSerializer`); shipped CA-bundle over-exclusion found and fixed (Git `etc/pki/ca-trust` + PHP `extras/ssl` bundles now content-classified: PRIVATE KEY → excluded, certificates/bundles → included); real payload 3115 → 3117 files |
| Final consolidated battery | VERIFIED | BR08-D 13/13 exit 0; C3 30/30 exit 0; C2 40/40 exit 0; C1 43/43 exit 0; BR08-B verifier 30/30 + controls 43/43 exit 0; `build-installer.bat validate` 30/30 exit 0; staged records structurally valid (exit 0 ×3); Release -WhatIf exit 2 zero writes; Release eligibility exit 2 no artifacts; `git diff --check` exit 0; tracked manifest `f0261925…90c16d` unchanged; DUnitX 361/361 retained |
| BR08/23 disposition | **OPEN** (unchanged) | no approval state modified; release generation remains structurally blocked (orchestrator exit 2 with `BR08/23` stop message) |

Defects found and fixed during BR08-D (details in `BR08-D-exit-review.md`):
missing workspace-classifier function, pwsh7-vs-5.1 divergent git-failure
handling, canonical serializer List/PSCustomObject branch-order crash
(`SyncRoot`), validator `.Contains` overload failure on JS-serializer
dictionaries (three shape-aware lookup sites), schema definitions lookup on
Dictionary schemas, D-fixture provenance prefix.

See `BR08-D.md`, `BR08-D-release-automation.md`, `BR08-D-ci-safety.md`,
`BR08-D-test-matrix.md`, `BR08-D-exit-review.md`.

## BR08-E — Installer compilation, payload comparison (NQ-57) and upgrade/downgrade safeguards

Status date: 2026-12-23. Base HEAD: `a75e8f51ddd2ca923cb3bc1d85097cdcd9044e87` (BR08-D checkpoint parent). BR08-E checkpoint commit: 35e24470b6b475933ca98fca525f9586f76f272c (parent a75e8f51ddd2ca923cb3bc1d85097cdcd9044e87, 12 files); SHA-record follow-up commit documented below. Not pushed or tagged.

Verdict: **BR08-E SOURCE COMPLETE — COMPILED PAYLOAD QUALIFIED (PRODUCTION RELEASE BLOCKED ON BR08/23)**

| Area | Status | Evidence |
|---|---|---|
| Toolchain discovery | COMPLETE (read-only) | ISCC.exe **6.7.3 present** (`%LOCALAPPDATA%\Programs\Inno Setup 6`, registry-confirmed; previously unavailable); innounp/innoextract absent (not installed, per boundaries) |
| .iss upgrade safeguards | SOURCE COMPLETE + COMPILES | installed-version detection via shared-AppId uninstall key (HKLM64/HKCU64, read-only), semver parser with pre-release rule, `IsDowngradeOverExistingInstall` gate in `PrepareToInstall` (downgrade aborts with actionable message; silent modes exit non-zero; repair/upgrade allowed; unparsable never blocks); templates `uninsneveruninstall` added; no `[InstallDelete]`/`[UninstallDelete]`; Inno-Pascal `PosEx`/`TryStrToInt`/`Val` gaps solved; **real ISCC compile succeeds** |
| Compiler wrapper | SOURCE COMPLETE + EXECUTED | `scripts/Invoke-UniWampInstallerCompile.ps1`: authoritative `-IsccPath`, deterministic discovery, Development/SyntheticTest staged compilation with atomic temp→staged move (failed compile preserves prior artifact, no partial .exe), ShouldProcess `-WhatIf` zero-write with exact planned command line, Release refused exit 2 |
| Orchestrator integration | COMPLETE | `-CompileInstallers` invokes the wrapper at the BR08-E boundary in Development/SyntheticTest (exit 2 tolerated/recorded; 1/3 stop); Release never compiles, blocked exit 2 on BR08/23 |
| NQ-57 payload comparison | **QUALIFIED (exit 0 on a real compilation)** | `[Setup] OutputManifestFile` (ISCC 6.7.3) + `scripts/Compare-UniWampInstallerPayload.ps1`: first run found real drift (cmder vendored `.git*` compiled in → `Excludes` fixed; stale expected manifest regenerated); recompiled → **matched=3118/3118, findings=0, exit 0** (per-file SHA-256 + size, compiler-issued); synthetic fixtures prove missing/extra/digest/leak detection (T07–T11); raw-exe extraction comparison remains optional (unpackers absent, NQ-57 note) |
| BR08-E suite | VERIFIED | `scripts/verify-br08-installer-compile.ps1`: 15/15 exit 0, including live compile + comparison (T13) and the operator spot-check misplaced-file negative test (T15, exact anchored matching) |
| Final consolidated battery | VERIFIED | BR08-D 13/13; C3 30/30; C2 40/40; C1 43/43; BR08-B 30/30 + controls 43/43; `validate` 30/30 (modified `.issinc`); Release `-WhatIf`/eligibility exit 2; `git diff --check` exit 0; tracked manifest `f0261925…90c16d` unchanged; DUnitX 361/361 retained |
| BR08/23 disposition | **OPEN** (unchanged) | no approval state modified; production release generation stays blocked (exit 2); staged Development compilation is clearly non-release-named and git-ignored |

See `BR08-E.md`, `BR08-E-compilation-pipeline.md`, `BR08-E-upgrade-safeguards.md`,
`BR08-E-test-matrix.md`, `BR08-E-exit-review.md`.
