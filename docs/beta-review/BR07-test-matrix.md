# BR07 Test Matrix

Implementation status on the current tree: **BR07-D source qualified — native qualification deferred**.
PHP dashboard scenarios are executed by `scripts/verify-br07-dashboard.php` across five bundled PHP
runtimes. Delphi portability/encoding fixtures `BR07-T01`..`BR07-T15` plus `T15b`, hosts-preservation
fixtures `BR07-T16`..`BR07-T35` and vhost transactional-recovery fixtures `BR07-T36`..`BR07-T45`
(plus `T45c` recovery-directory collision) are implemented in the existing DUnitX units
(`src/tests/Test.UniWamp.ConfigGenerator.pas`, `src/tests/Test.UniWamp.VHostManager.pas`).
The real-consumer portability matrix (`scripts/verify-br07-portability.ps1`) passes 140/140
(5 PHP runtimes x 7 installation roots x 4 consumers; 0 failed, 0 deferred, 0 unsupported).
The DUnitX suite passes 361/361 (300 existing + 35 BR07-R1 + 18 BR07-B + 1 BR07-C + 7 BR07-D);
focused filters: ConfigGenerator 57/57, VHostManager 41/41, ScriptEngine 72/72.

BR07-D PHP configuration-argument fixtures (`Test.UniWamp.ScriptEngine.pas`, fixture
`TBR07DPhpConfigArgumentTests`):

| Scenario | Test method | Result |
|---|---|---|
| ASCII absolute ini path unchanged | `BR07D_T01_AbsoluteAsciiIniPathUnchanged` | PASS |
| Unicode root uses relative `-c` from app root | `BR07D_T02_UnicodeRootUsesRelativeIniFromAppRoot` | PASS |
| Unicode root uses relative `-c` from project directory | `BR07D_T03_UnicodeRootUsesRelativeIniFromProjectDirectory` | PASS |
| Unicode root uses relative extension directory | `BR07D_T04_UnicodeRootUsesRelativeExtensionDirectory` | PASS |
| Non-ASCII relative ini path rejected safely | `BR07D_T05_NonAsciiRelativeIniPathRejected` | PASS |
| Different-drive relative path rejected safely | `BR07D_T06_DifferentDriveRelativePathRejected` | PASS |
| Case-insensitive common prefix resolution | `BR07D_T07_RelativePathComparesCommonPrefixCaseInsensitively` | PASS |

## Executed (PHP verification script, exit 0, 15/15 aggregate checks x 5 runtimes)

| Scenario | Evidence |
|---|---|
| BR07-T46 PHP 7.4 syntax compatibility | `php -l` on 11 dashboard files under php74=7.4.33, php82=8.2.32, php83=8.3.32, php84=8.4.23, php85=8.5.8 |
| BR07-T47 PHP 7.4 modules page | `GET /apache-modules.php` on the PHP 7.4 loopback server: HTTP 200, fixture modules listed, no diagnostics |
| BR07-T48 Filtered projects page | `GET /projects.php?q=plain` returned only `plainapp` (HTTP 200, no diagnostics) |
| BR07-T49 Same functional suite on PHP 8.2–8.5 | Same 13 functional checks and lint passed on php82=8.2.32, php83=8.3.32, php84=8.4.23, php85=8.5.8 |
| BR07-T50 String helper edge cases | 21 case-sensitive/empty-needle helper cases matched on all five runtimes |
| BR07-T51 Status JSON | `GET /status.php` HTTP 200, valid JSON with fixture PID `64087` and 3 fixture projects |
| BR07-T52 Write-method rejection | POST rejected with HTTP 405 on all 9 dashboard pages (`apache-modules.php`, `index.php`, `logs.php`, `overview.php`, `php-extensions.php`, `projects.php`, `services.php`, `status.php`, `vhosts.php`) |
| BR07-T53 Output and query escaping | logs, projects query and outputs escaped; raw script/probe absent |
| BR07-T54 Foreign listener | loopback `php.exe` listener with unrelated PID marker classified `foreign-listener`, not `running-verified` |
| BR07-T55 Stale and invalid markers | stale marker never verified; classifier cases and fresh/stale/invalid markers handled |
| BR07-T56 Missing/empty log and missing runtime handling | missing and empty `activity.log` returned `[]`, logs page HTTP 200; missing runtime tree reported safely |
| BR07-T57 Large log bounded reading | 8,100,191-byte synthetic log: tail=200 lines, peak memory delta=0 bytes, first line omitted, last rendered |
| BR07-T58 Multibyte log handling | Gujarati/Hindi/Japanese multibyte retained, invalid bytes removed, long lines capped at 4000, boundary tail valid UTF-8 |
| BR07-T59 Unauthorized log source rejected | traversal/absolute/non-whitelisted sources rejected directly (`[]`/false) and over HTTP (400) |
| BR07-T60 Credential-free dashboard diagnostics | 7 credential canaries absent from state and 8 HTTP responses; errors redacted with `<root>` placeholder |

## Executed (Delphi DUnitX, 35 new fixtures)

Portability and encoding fixtures (`Test.UniWamp.ConfigGenerator.pas`, fixture `TBR07PortableFilesTests`):

| Scenario | Test method | Result |
|---|---|---|
| BR07-T01 ASCII installation root | `TestT01AsciiInstallRoot` | PASS |
| BR07-T02 Space-containing installation root | `TestT02SpacesInInstallRoot` | PASS |
| BR07-T03 Gujarati installation root | `TestT03GujaratiUnicodeInstallRoot` | PASS |
| BR07-T04 Hindi installation root | `TestT04HindiUnicodeInstallRoot` | PASS |
| BR07-T05 Accented Unicode characters | `TestT05AccentedUnicodeInstallRoot` | PASS |
| BR07-T06 MariaDB configuration path preservation | `TestT06MariaDbConfigPreservesUnicodeInstallRootPaths` | PASS |
| BR07-T07 Apache configuration path preservation | `TestT07ApacheConfigPreservesUnicodeInstallRootPaths` | PASS |
| BR07-T08 PHP configuration path preservation | `TestT08PhpConfigPreservesUtf8InstallRootAndSpaces` | PASS |
| BR07-T09 Template BOM contract | `TestT09GeneratedTemplatesAreBomFreeUtf8` | PASS |
| BR07-T10 Runtime JSON round trip / env.bat encoding | `TestT10EnvBatEncoding` | PASS |
| BR07-T11 Batch path quoting / env.bat no BOM | `TestT11EnvBatNoBom` | PASS |
| BR07-T12 Shell-special path handling / env.bat CRLF | `TestT12EnvBatCrlfLineEndings` | PASS |
| BR07-T13 Unsupported path rejection / env.bat `%` | `TestT13EnvBatPercentCharacters` | PASS |
| BR07-T14 Relocated installation root / env.bat `!` | `TestT14EnvBatExclamationMarks` | PASS |
| BR07-T15 External project path preservation / env.bat trailing backslash | `TestT15EnvBatTrailingBackslashes` | PASS |
| BR07-T15b env.bat echo line quoting for roots with `(`, `)`, `&` and spaces | `TestT15bEnvBatEchoLinesQuotePathVariables` | PASS |

Hosts preservation fixtures (`Test.UniWamp.VHostManager.pas`, fixture `THostsFileBR07Tests`):

| Scenario | Test method | Result |
|---|---|---|
| BR07-T16 Existing entries preserved exactly | `TestT16ExistingEntriesPreservedExactly` | PASS |
| BR07-T17 Duplicate external hostnames left untouched | `TestT17DuplicateExternalHostnamesLeftUntouched` | PASS |
| BR07-T18 Windows CRLF managed block | `TestT18WindowsCrlfManagedBlock` | PASS |
| BR07-T19 LF managed block | `TestT19LfManagedBlock` | PASS |
| BR07-T20 Missing final newline preserved | `TestT20MissingFinalNewlinePreserved` | PASS |
| BR07-T21 UTF-8 BOM preserved | `TestT21Utf8BomPreserved` | PASS |
| BR07-T22 UTF-16 LE BOM rejected | `TestT22Utf16LeBomRejected` | PASS |
| BR07-T23 UTF-16 BE BOM rejected | `TestT23Utf16BeBomRejected` | PASS |
| BR07-T24 Mixed line-ending preservation | `TestT24MixedLineEndingPreservation` | PASS |
| BR07-T25 Marker-like text in comment preserved | `TestT25MarkerLikeTextInCommentPreserved` | PASS |
| BR07-T26 Missing closing marker rejected | `TestT26MissingClosingMarkerRejected` | PASS |
| BR07-T27 Missing opening marker rejected | `TestT27MissingOpeningMarkerRejected` | PASS |
| BR07-T28 Duplicate block rejected | `TestT28DuplicateBlockRejected` | PASS |
| BR07-T29 Nested block rejected | `TestT29NestedBlockRejected` | PASS |
| BR07-T30 Reversed markers rejected | `TestT30ReversedMarkersRejected` | PASS |
| BR07-T31 No-op update avoids rewrite | `TestT31NoOpUpdateAvoidsRewrite` | PASS |
| BR07-T32 Access denied preserves original | `TestT32AccessDeniedPreservesOriginal` | PASS |
| BR07-T33 Backup failure preserves original | `TestT33BackupFailurePreservesOriginal` | PASS |
| BR07-T34 Unmanaged regions byte-exact | `TestT34UnmanagedRegionsByteExact` | PASS |
| BR07-T35 Concurrent modification conflict | `TestT35ConcurrentModificationConflict` | PASS |

Note: the dedicated files named in the BR07-R1 request (`src/tests/Test.UniWamp.PortableFiles.pas`,
`src/tests/Test.UniWamp.HostsFile.pas`, `src/tests/Test.UniWamp.VHostRecovery.pas`) were not created;
the fixtures were placed in the existing DUnitX units, and the T10..T15 methods assert `env.bat`
encoding/quoting behavior rather than the originally listed scenarios.

## BR07-C real-consumer portability matrix (2026-12-22)

`powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify-br07-portability.ps1` — exit 0,
`BR07-PORT SUMMARY pass=140 fail=0 deferred=0 unsupported=0`.

Runtimes present: php74=7.4.33, php82=8.2.32, php83=8.3.32, php84=8.4.23, php85=8.5.8 (bundled).
Root kinds: ascii, spaces, gujarati, hindi, accented, parentheses, ampersands (7).

| Consumer | Executed | PASS | FAIL | DEFERRED | UNSUPPORTED | Evidence |
|---|---|---|---|---|---|---|
| PHP CLI | 35 | 35 | 0 | 0 | 0 | `php.exe -c "config/generated/php.ini"` from the installation root; `php_ini_loaded_file()`, path/ini values and Unicode text sample round-trip |
| Apache | 35 | 35 | 0 | 0 | 0 | `httpd.exe -t -f <generated httpd.conf>` exits 0 with `Syntax OK`; server not started |
| MariaDB | 35 | 35 | 0 | 0 | 0 | `mariadbd --verbose --help` and `my_print_defaults` parse `mariadb.ini`; socket/pid-file/log-error match; server not started, datadir not initialized |
| EnvBat | 35 | 35 | 0 | 0 | 0 | generated `env.bat` run in disposable child `cmd.exe`; UNIWAMP_ROOT/PHPRC/PHP_HOME/NODE_HOME/COMPOSER_HOME/GIT_HOME/PATH values, parent PATH preserved, BR07_PARENT_MARKER preserved, no global code page change |

Classification: FAIL = consumer rejected the supported configuration or interpreted values
incorrectly; DEFERRED = required executable/environment unavailable; UNSUPPORTED = product rejects
the combination before modifying config. No row was DEFERRED or UNSUPPORTED because php74 was
present; the script retains DEFERRED reporting for php74 when absent.

Known limitation: the bundled Windows PHP CLI converts `PHPRC` and absolute `-c` argv through the
ANSI code page (ACP 1252), so Devanagari/Gujarati roots only work with relative `-c` from the root
(see `BR07-encoding-contract.md`). Production `env.bat` was not modified for this.

Not implemented / open:

| Scenario | Evidence/status |
|---|---|
| Live Apache/MariaDB/PHP service start-stop integration (native qualification) | Deferred — no qualified native environment in this workspace (`NATIVE-QUALIFICATION.md`) |

## Checks on current tree (2026-12-22, after BR07-C)

- App build: `cd src && dcc32 UniWamp.dpr -B -Q -UCore -UUi -Ebuild-check` — exit 0, 0 errors,
  33299 lines (hints only).
- DUnitX: `dcc32 -E./tests -I"<DUnitX>" -U"<DUnitX>;./Core;./Ui" -R"<DUnitX>" ./tests/UniWampTests.dpr`
  — exit 0; `./tests/UniWampTests.exe` — 354 found, 354 passed, 0 failed, 0 errored, exit 0
  (300 existing + 35 BR07-R1 + 18 BR07-B + 1 BR07-C `T15b`).
- Dashboard matrix: `runtime/php/php85/php.exe scripts/verify-br07-dashboard.php` — exit 0,
  15/15 passed, 0 failed, 0 deferred across php74/php82/php83/php84/php85; see
  `BR07-dashboard-compatibility.md`.
- Portability matrix: `scripts/verify-br07-portability.ps1` — exit 0, 140/140 pass (table above).
- Distribution manifest unchanged (`git diff --exit-code -- installer/distribution-manifest.json`
  exit 0); `git diff --check` exit 0 (CRLF warnings only).
- Prior BR07-B checks (build, focused DUnitX filters 56/56 and 41/41, runner exit contract,
  harness builds, smoke, catalog 41 items) were recorded in the earlier section; the catalog and
  harness files were not modified by BR07-C.


## BR07-B — Virtual Host Transactional Recovery (T36–T45)

Fixture: `TVHostTransactionBR07Tests` in `src/tests/Test.UniWamp.VHostManager.pas`.
All tests use isolated BR01 fixture directories, synthetic certificates and deterministic
collaborators (certificate generator, hosts writer, configuration persister, Apache config
generator, Apache restart/readiness/start, rollback step filter); no real services run.

| Test ID | Scenario | Test | Result |
|---|---|---|---|
| BR07-T36 | Successful isolated vhost creation | `TestT36SuccessfulIsolatedVHostCreation` | PASS |
| BR07-T36b | Missing or invalid input rejected before mutation | `TestT36bMissingOrInvalidInputRejectedBeforeMutation` | PASS |
| BR07-T37 | Failed hosts update restores previous state | `TestT37FailedHostsUpdateRestoresPreviousState` | PASS |
| BR07-T38 | Configuration save failure rolls back mutations | `TestT38ConfigurationSaveFailureRollsBackMutations` | PASS |
| BR07-T39 | Certificate generation failure preserves prior certificates and project data | `TestT39CertificateFailurePreservesPriorCertificatesAndData` | PASS |
| BR07-T39b | Built-in certificate toolchain failure preserves prior certificate/key files | `TestT39bBuiltInCertificateFailurePreservesPriorFiles` | PASS |
| BR07-T40 | Apache configuration generation failure restores generated configuration | `TestT40ApacheGenerationFailureRestoresGeneratedConfig` | PASS |
| BR07-T41 | Apache restart failure restores previous service and configuration state | `TestT41ApacheRestartFailureRestoresPreviousServiceAndState` | PASS |
| BR07-T41b | Apache readiness failure restores state; retry with readiness succeeds | `TestT41bApacheReadinessFailureRestoresStateAndRetrySucceeds` | PASS |
| BR07-T42 | External certificates and document-root data are never deleted | `TestT42ExternalCertificateAndDocumentRootNeverDeleted` | PASS |
| BR07-T43 | Existing user document roots and files survive failed creation and deletion operations | `TestT43UserDocumentRootsAndFilesSurviveFailedOperations` | PASS |
| BR07-T43b | External edit inside managed hosts block reports recovery conflict and retains artifacts | `TestT43bManagedHostsBlockExternalEditConflictReported` | PASS |
| BR07-T43c | Hosts rollback restores prior managed block and preserves external lines appended after it | `TestT43cHostsRollbackPreservesExternalAppendAfterBlock` | PASS |
| BR07-T43d | Hosts rollback to a file without a managed block preserves external appended lines | `TestT43dHostsRollbackToNoBlockPreservesExternalAppend` | PASS |
| BR07-T44 | Failed deletion produces recoverable state; retry succeeds | `TestT44FailedDeletionProducesRecoverableState` | PASS |
| BR07-T45 | Primary operation failure and secondary rollback failure are both preserved and reported; cleanup failure retains recovery artifacts and independent rollback steps continue | `TestT45RollbackCleanupFailureRetainsArtifacts` | PASS |
| BR07-T45b | Commit cleanup failure is reported and retains recovery artifacts | `TestT45bCommitCleanupFailureRetainsArtifactsAndReports` | PASS |
| BR07-T45c | Recovery artifact directories are created exclusively; repeated names get a collision suffix instead of overwriting prior artifacts | `TestT45cRecoveryArtifactDirectoryCollisionAvoided` | PASS |

Implementation verified by these tests:

- `src/Core/Core.UniWamp.VHostTransaction.pas` — staged Add/Update/Delete pipeline, prior-state
  capture, ownership-aware cleanup, rollback across independent subsystems, primary/secondary
  error preservation, recovery-required reporting and recovery artifact retention. Recovery
  artifact directories are created exclusively (`CreateDirectory`) with a `-<n>` suffix retry on
  collision, so timestamp reuse cannot overwrite a prior operation's artifacts.
- `src/Core/Core.UniWamp.HostsFileService.pas` — managed-region capture and rollback restore with
  external-modification conflict detection; external lines outside the block are preserved.
- `src/Core/Core.UniWamp.VHostManager.pas` — public interface preserved; Add/Update/Delete routed
  through the transaction; built-in certificate generation preserves prior certificate/key bytes
  when a failed attempt overwrites or removes them.
- `src/Core/Core.UniWamp.Runtime.pas` — runtime AddVHost/DeleteVHost wire Apache restart/start
  through the lifecycle gate when Apache is running.

Local verification on the final tree (2026-12-22):

- `cd src && ./build.bat` — exit 0, `Build succeeded. 36 Warning(s) 0 Error(s)`.
- `cd src && ./test.bat` — exit 0, 353 found / 353 passed / 0 failed / 0 errored.
- Five focused repeats of `UniWampTests.exe --run:Test.UniWamp.VHostManager` — 41/41 passed each run, exit 0.
- `UniWampTests.exe --run:Test.UniWamp.ConfigGenerator` — 56/56 passed, exit 0.
- Runner self-tests — failed-assertion 1, test-exception 1, runner-exception 2, zero-tests 3,
  zero-tests with `--allow-zero-tests` 0, zero-match 3.
- Harness builds (`build-regtest.bat`, `build-config-harness.bat`, `build-process-harness.bat`) and
  `tests/smoke.ps1` — exit 0.
- `git diff --check` — exit 0 (only pre-existing line-ending warnings); `installer/distribution-manifest.json` unchanged.
- Native qualification remains deferred (no real Apache restart/readiness/service qualification on this machine).

BR07-D final verification (2026-12-22, before the local checkpoint):

- `src/build.bat` — exit 0, 0 errors, 36 warnings.
- `src/test.bat` — exit 0, 361 found / 361 passed / 0 failed / 0 errored.
- Focused: ConfigGenerator 57/57, VHostManager 41/41, ScriptEngine 72/72; five repetitions of
  ConfigGenerator and VHostManager exit 0.
- `scripts/verify-br07-portability.ps1` — pass=140 fail=0 deferred=0 unsupported=0; `-SelfTest`
  7/7 negative controls; empty-root harness control exit 1.
- Dashboard matrix 15/15 on php74/php82/php83/php84/php85 (see `BR07-dashboard-compatibility.md`).
- Harness builds (`build-config-harness.bat`, `build-process-harness.bat`, `build-regtest.bat`)
  exit 0; `tests/smoke.ps1` exit 0.
- Runner self-tests — failed-assertion 1, test-exception 1, runner-exception 2, zero-tests 3,
  zero-tests with `--allow-zero-tests` 0, zero-match 3.
- Catalog 41 items / 41 unique / 2 disabled with reasons; `git diff --check` exit 0; distribution
  manifest unchanged.
