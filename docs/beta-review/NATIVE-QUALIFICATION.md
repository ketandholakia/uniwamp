# BR01 Native Windows Qualification Register

All items below are deferred from source acceptance (see `docs/beta-review/BR01-R2-exit-review.md`).
These are environment restrictions of the development sandbox (denied `File.Replace`/`ReplaceFile` and
denied HKCU registry writes even in disposable locations), not known source defects.

Status legend: OPEN — deferred, not executed/passed on a native host. Every item remains a release
blocker until it is resolved and evidence is recorded here.

## Shared prerequisites for all items

- A normal, non-elevated Windows 10/11 x64 host with the repository checked out at the approved
  baseline (`cfdcbda91324f49671c89560a38b372b9aa4a8cf` plus the BR01 changes) and `git` on PATH.
- Delphi with `dcc32.exe` on PATH (or `BDS` set and `%BDS%\bin\rsvars.bat` present).
- No other UniWamp instance modifying the system hosts file while tests run.
- Run from an account allowed to write `%TEMP%`, `%LOCALAPPDATA%` and
  `HKCU\Software\UniWamp\Tests\<token>`; elevation is not required.
- Record for each item: host/OS, commit hash, exact command, full sanitized output and exit code.
- Do not regenerate `installer/distribution-manifest.json` during qualification; if a script runs
  `GenerateDistributionManifest.ps1`, restore the committed manifest before finishing.

## NQ-01 — T04 hosts backup

- Current status: OPEN (deferred).
- Reason for deferral: `ReplaceFile`/atomic host replacement is denied in the development sandbox;
  `RegTest.exe` prints `SKIP BR01-T04 hosts backup: environment denies ReplaceFile`.
- Required environment: native Windows host where `THostsFileService.SyncHostsFile` can replace the
  disposable fixture hosts file and create its `.bak` backup.
- Execution procedure: build `tests/RegTest.exe` with `tests\build-regtest.bat`, then run
  `tests\RegTest.exe` from the repository `tests` directory.
- Expected result: output line `PASS BR01-T04 disposable hosts backup`; no `SKIP` line; the disposable
  hosts file and `.bak` exist only under the unique fixture root and the fixture root is removed at exit.
  The real `%SystemRoot%\System32\drivers\etc\hosts` bytes are unchanged.
- Actual result: SKIP on this machine (Access is denied / Code 5 from `ReplaceFile`).
- Release blocking status: release gate — OPEN.

## NQ-02 — T16 wrapper propagation

- Current status: OPEN (deferred).
- Reason for deferral: full `tests/run-all.ps1` execution reaches harnesses whose config-writing tests
  fail on the sandbox's denied `ReplaceFile`; end-to-end wrapper propagation was not exercised.
- Required environment: native Windows host with `powershell.exe` (Windows PowerShell 5.1) and the
  prerequisites above.
- Execution procedure: from the repository root run
  `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\run-all.ps1 -Root <repo>`.
  Also confirm failure propagation by running it against a deliberately broken copy (or temporarily
  break a test in a disposable clone) and confirm the script exits with the failing native exit code.
- Expected result: every step runs; a failing step causes `run-all.ps1` to exit nonzero with the native
  step's exit code; on success the script exits 0. (If the manifest generator runs, the committed
  manifest must be restored and reported as unchanged after qualification.)
- Actual result: not executed here beyond the individual steps listed in the BR01-R2 exit review;
  RegTest/ConfigHarness/ProcessHarness are blocked by the sandbox before completion.
- Release blocking status: release gate — OPEN.

## NQ-03 — T19 registry isolation

- Current status: OPEN (deferred).
- Reason for deferral: the sandbox denies HKCU writes; `RegTest.exe` reports
  `FAIL RegTest registry isolation: Assertion failed: Disposable test key should be creatable: Access is denied (5)`.
- Required environment: native Windows account able to create/delete keys under
  `HKCU\Software\UniWamp\Tests\<token>` without elevation.
- Execution procedure: build `tests/RegTest.exe` with `tests\build-regtest.bat` and run it from
  `tests\`. Before and after, confirm `HKCU\Software\UniWamp\Tests` and any real startup key values
  were not modified (the probe fingerprints the real `Run`/startup key).
- Expected result: `PASS RegTest registry isolation`, `RegTest` exits 0 only when all cases pass, and
  the disposable key is removed (along with `HKCU\Software\UniWamp\Tests` and the probe-created
  `HKCU\Software\UniWamp` parent if they did not exist before).
- Actual result: FAIL (Access is denied, Code 5) on this machine; all other RegTest T01–T12/T18 cases
  PASS.
- Release blocking status: release gate — OPEN.

## NQ-04 — ConfigHarness complete execution

- Current status: OPEN (deferred).
- Reason for deferral: `ConfigHarness.exe` stops at test `[1] MalformedConfigRecovery` with
  `EOSError Code 5 Access is denied` from the sandbox's `ReplaceFile` restriction.
- Required environment: native Windows host permitting atomic config file replacement and writes to
  the disposable `LOCALAPPDATA` fixture.
- Execution procedure: run `tests\build-config-harness.bat`, then `tests\ConfigHarness.exe` from the
  repository `tests` directory.
- Expected result: all numbered tests (`[1]`..`[15]`) and migration tests `T1`–`T6` run to completion, final line
  `Config harness passed.`, exit code 0, fixture root and per-test temp directories removed, and
  sentinel/system hosts unchanged.
- Actual result: exit 1 at test `[1]` (`Access is denied`); no harness tests executed to completion in
  this sandbox.
- Release blocking status: release gate — OPEN.

## NQ-05 — ProcessHarness complete execution

- Current status: OPEN (deferred).
- Reason for deferral: `ProcessHarness.exe` fails with `EOSError Code 5 Access is denied` on the first
  config-writing test under the sandbox; the complete suite could not run.
- Required environment: native Windows host permitting atomic config replacement, process/port
  operations and writes to the disposable `LOCALAPPDATA`/`TEMP` fixture.
- Execution procedure: run `tests\build-process-harness.bat`, then `tests\ProcessHarness.exe` from the
  repository `tests` directory.
- Expected result: all tests run, including the newly registered
  `TestPreferredTextEditorExecutablePrefersEnvironmentOverride`, final line
  `Process harness passed.`, exit code 0, fixture root removed, fixture hosts file isolated, and the
  real system hosts file bytes unchanged.
- Actual result: exit 1 (`Access is denied`); isolation fixture setup and cleanup completed without
  error.
- Release blocking status: release gate — OPEN.

## NQ-06 — run-all.ps1 end-to-end

- Current status: OPEN (deferred).
- Reason for deferral: depends on NQ-01..NQ-05 passing on a native host; blocked here by the sandbox
  restrictions and the manifest-regeneration caution.
- Required environment: native Windows host with Windows PowerShell 5.1, Delphi, and `ReplaceFile`/
  registry permissions for the test account.
- Execution procedure: run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\run-all.ps1 -Root <repo>`;
  record exit code and sanitized output; verify `installer/distribution-manifest.json` is unchanged
  versus the committed file, or restore it and report the restore.
- Expected result: exit code 0 with app build, DUnitX 25/25, runner self-test contract cases, ConfigHarness,
  ProcessHarness and RegTest all passing.
- Actual result: not executed end-to-end on this machine; individual builds/tests listed in the BR01-R2
  exit review ran, with RegTest/ConfigHarness/ProcessHarness blocked as above.
- Release blocking status: release gate — OPEN.

## NQ-07 — External CI runner trust confirmation

- Current status: OPEN (deferred; requires repository owner confirmation of remote settings).
- Reason for deferral: repository branch-protection, runner-group and approval settings are outside
  the working tree and were not modified; the workflow no longer triggers on any pull request event
  and the job runs only for `main` pushes and `main`-only manual dispatch.
- Required environment: access to the repository hosting settings (not required in the code).
- Execution procedure: owner confirms and records evidence for:
  1. `main` is protected: required pull-request review before merge, no direct pushes by untrusted
     users, and only reviewed revisions merged from approved branches.
  2. The self-hosted Windows runner group is restricted to this repository (not shared with
     repositories or workflows that run untrusted code), with `self-hosted`/`windows` labels used only
     here.
  3. GitHub Actions approvals are configured so outside contributors cannot run workflows on the
     self-hosted runner (e.g. "Require approval for all outside collaborators").
  4. `workflow_dispatch` is restricted to `main` (`github.ref == 'refs/heads/main'`), the checked-out
     revision (`github.sha`) is the one recorded, and no `pull_request` event triggers the workflow in
     `.github/workflows/windows-build.yml`.
  5. No diagnostic artifacts containing secrets or user paths are uploaded by the workflow.
- Expected result: all five confirmations recorded with links/screenshots or setting values; the first
  successful workflow run on the licensed runner reported.
- Local workflow inspection (BR02-R1, 2026-12-20): `.github/workflows/windows-build.yml` triggers
  only on `push` to `main` and `workflow_dispatch`; the verify job is additionally guarded by
  `if: (github.event_name == 'push' || github.event_name == 'workflow_dispatch') && github.ref == 'refs/heads/main'`, uses
  `runs-on: [self-hosted, windows]`, `permissions: contents: read`, `persist-credentials: false`,
  `timeout-minutes: 60`, and has no `pull_request` event. `gh run list --workflow=windows-build.yml`
  showed only older runs (latest 2026-11-26, cancelled) that predate the uncommitted BR02-R1 tree;
  no remote setting was read beyond the run list and no GitHub setting was modified.
- Actual result: pending owner confirmation (workflow-side evidence recorded above; licensed runner
  confirmation and a run of the BR02-R1 revision remain open).
- Release blocking status: release gate — OPEN.

## Native qualification runner (TASK 4)

`tests/verify-br01-native.ps1` is the single-run harness for the native host. It was syntax-validated
with the PowerShell parser, and its identity guards were exercised (wrong root and wrong origin both
exit 1). Full execution is deferred to the native host under NQ-01..NQ-06. Behaviour:

- Normal non-elevated Windows execution; repository identity verification (git top level, origin
  `https://github.com/ketandholakia/uniwamp.git`, required markers, HEAD reported).
- Unique disposable run directory under `%TEMP%` with explicit `TEMP`, `TMP`, `LOCALAPPDATA` and
  `UNIWAMP_HOSTS_FILE` isolation; original values captured and restored in `finally`.
- Independent collection of build, DUnitX, runner exit-contract self-tests, ConfigHarness,
  ProcessHarness and RegTest results; sanitized failure output; nonzero exit on any mandatory failure.
- Confirms the system hosts file and `installer\distribution-manifest.json` are unchanged, cleans up
  the disposable directory, and never regenerates the distribution manifest.

## BR02 Native Qualification Items (open, release-blocking)

- **NQ-08 — Real FreeFileSync launch.** Run a confirmed password-free local sync with a real FreeFileSync install on a qualified Windows machine; confirm it starts once, completes, and the generated batch file is removed afterward.
  - Reason for deferral: unit tests use a fake `FreeFileSync.exe` and recording launcher, and no real FreeFileSync is installed in this sandbox.
- **NQ-09 — Live FTP/FTPS/SFTP/manual UX.** With disposable hosts/accounts, confirm FTPS and SFTP profiles show the explicit unsupported-transport error without network traffic or fallback artifacts, and that explicit FTP runs password-free (interactive FreeFileSync prompt or explicit failure, never embedded credentials).
  - Reason for deferral: tests must not open network connections or use real credentials.
- **NQ-10 — Execution lifecycle under real process conditions.** Verify real timeout/cancellation path, concurrent executions from two UI windows/tasks, hard-kill recovery (stale credential-free batch files), and foreign-file preservation in a shared `tmp\ffs`.
  - Reason for deferral: unit fake covers success/failure/timeout-output/cleanup only; ProcessManager timeout and concurrency need a native run.
  - BR02-R1 local status: overlapping jobs (reentrant controlled fake launcher) and interrupted-run orphan recovery are now covered by `TestOverlappingJobsUseIndependentFilesAndCleanup` and `TestInterruptedExecutionOrphanIsPreservedAndNewRunRecovers`; launch-exception cleanup by `TestLaunchExceptionStillCleansUpBatchFile`. Real timeout, real two-process concurrency and hard-kill of a live process remain native.
- **NQ-11 — UI disabled states and confirmation.** Visually inspect MainForm dry-run menu items (disabled), sync confirmation dialog (No exits without launch), Sync Profiles dry-run checkbox disabled with hint, and legacy warning display.
  - Reason for deferral: UI requires a desktop session; not verified in sandbox.
- **NQ-12 — History/log audit.** Confirm logs and any sync history contain no passwords, passphrases, pass64 or generated-file credentials after local and rejected-path operations.
  - Reason for deferral: code inspection shows no credential writes; no automated history artifact test exists.
  - BR02-R1 local status: `TestResultMessagesAndArtifactsContainNoCanaryRawOrBase64` now checks raw and Base64 password/passphrase canaries are absent from generated GUI/batch files, all service result messages (success, failure, timeout-output, launch exception) and every file under the test root; `TMainForm.AppendSyncHistory` was re-inspected and writes only server/direction/profile names, run kind, status and `RedactSensitiveText(MessageText)`. The live UI history file itself is still verified only by this native check.
- **NQ-13 — Native XML parse.** Parse generated `.ffs_gui` and `.ffs_batch` with a native XML parser including double-quote, Unicode and space-containing paths; confirm both variants and policy values.
  - Reason for deferral: DUnitX MSXML DOM test was unstable in the console runner; external PowerShell `[xml]` parse of generated fixtures passed for root/Left/Right, and full native qualification remains open.
  - BR02-R1 local status: an MSXML 6 late-bound COM test still crashed inside `oleaut32.dll` in this sandbox and was removed; `TestXmlWithQuotesAndApostrophesParsesSemantically` now parses both generated files with a strict test-local XML parser (tag nesting, quoted attributes, entity decoding, no double escaping) and confirms paths/excludes containing `"`, `'`, `&`, `<`, `>` round-trip semantically. Native parser/FreeFileSync acceptance remains open.

## BR03 Native Qualification Items (open, release-blocking)

- **NQ-14 — Real atomic configuration replacement and migration on a native filesystem.** On a
  qualified Windows host (normal `ReplaceFile`/file ACLs), run first-run creation, legacy v1/v2
  migration, relative-path and moved-install-root migration, failed persistence and retry, and
  shutdown save; confirm version 3 is written, original bytes survive failure, no plaintext `.bak`
  is created, and ConfigHarness `RelativePathMigration` passes.
  - Reason for deferral: sandbox denies `ReplaceFile` with Win32 error 5; DUnitX covers migration
    logic with injected persistence; ConfigHarness fails at the real atomic save.
- **NQ-15 — Rejected file handling on a native host.** Confirm future-schema, malformed, invalid
  version and non-object files are rejected read-only, preserved byte-for-byte (with `.invalid`
  copy where specified), refused for Save/SetDefaults/shutdown, and produce no backup.
  - Reason for deferral: source-level behavior is covered with deterministic doubles in isolation
    directories; operator UI and real concurrent editor writes need a native desktop run.
- **NQ-16 — UI lifecycle and reload messaging.** Visually confirm read-only state messaging after
  rejected load/failed reload, unchanged reload silence, migration success/failure messages, and
  that shutdown does not overwrite a rejected file.
  - Reason for deferral: UI requires a desktop session; not verified in sandbox.
- **NQ-17 — Real DPAPI credential migration, conflict and interruption recovery.** With a
  disposable Windows profile and real protected store: migrate a legacy password, verify saved
  config has no plaintext, induce store write/read/readback/replacement failures, confirm retry
  reuses a stored credential without rewriting it, and confirm a differing existing credential is
  never overwritten and the conflict is reported.
  - Reason for deferral: tests use the in-memory secret store; real DPAPI failure injection and
    machine-move behavior are not reproducible in this sandbox.
- **NQ-18 — Portability edge cases.** Deterministic source coverage now exists for Unicode and
  space-containing application roots, external `www` paths and an unavailable protected credential
  (including the portability hint after migration). Native qualification still needs to verify a
  real undecryptable machine-bound DPAPI credential after moving/copying to another machine;
  confirm paths normalize/resolve correctly on the native target, external projects are preserved,
  and credentials are re-entered via the documented conflict/portability flow.
  - Reason for deferral: parser/path helpers, conflict logic and a garbage/undecryptable credential
  file are unit-tested deterministically; a real cross-machine DPAPI blob transfer requires a
  native Windows qualification run.

## BR04 Native Qualification Items (open, release-blocking)

- **NQ-19 — Apache live ownership, descendants and cleanup failures.** On a qualified Windows
  host with disposable Apache, verify graceful stop of an owned process, foreign listener left
  untouched (busy-port stop message names the owner), port reacquired after original Apache
  exit, PID reuse during shutdown, unknown background descendants remain untouched, stale
  marker refusal when the configured PID is 0, marker-write-failure cleanup after readiness,
  and injected cleanup/forced-termination failure reporting preserves the primary error.
  - Reason for deferral: DUnitX uses fake process backends and disposable paths only; live
    process creation/termination and foreign-listener scenarios need a native run.
- **NQ-20 — Apache live HTTP/HTTPS readiness.** Start real Apache and verify readiness requires
  an owned process plus valid HTTP (and HTTPS when configured), process-alive-but-HTTP-unavailable
  fails safely, startup timeout and cancellation stop waiting promptly, and cancellation cleans up.
  - Reason for deferral: unit tests use fake probes; no live Apache startup in the sandbox.
- **NQ-21 — MariaDB live authenticated shutdown and credential lifetime.** With a disposable
  password-protected test instance, verify authenticated shutdown succeeds with the protected
  option file first and `--user=root` (BR04-R1 fix), wrong password/auth failure never forces
  termination, missing/undecryptable credential is reported without fallback, helper
  missing/launch-failure/nonzero/timeout behavior is correct, the temporary option file
  survives until helper exit and is removed afterward, retained-file diagnostics name the path
  and late helper exit removes the file, stale `mariadb-auth-*.cnf` files older than 24 hours
  are swept on the next stop, password never appears in arguments/diagnostics/logs, a
  helper-succeeds-but-server-alive case is reported, and a foreign database instance on the
  port remains untouched.
  - Reason for deferral: tests use fake helpers, fake probes and temporary option files; real
    MariaDB process/database qualification is required natively.
- **NQ-22 — Resource-handle stress and partial startup cleanup.** Repeated start/stop cycles must
  not leak process handles; failed startup must clean up partial process/listener/credential
  state (including marker-write failure after successful readiness for both managers, with PID
  retained when cleanup fails); primary errors must survive cleanup exceptions.
  - Reason for deferral: deterministic control-flow assertions exist, but handle-leak stress and
    real failed-start cleanup require native execution.
- **NQ-24 — BR04-R1 verified-handle termination on a native host.** Confirm
  `TerminateVerifiedProcess` terminates only an owned process whose creation time and executable
  path still match the opened handle, rejects a mutated identity, and leaves foreign processes
  untouched under repeated verification/termination races.
  - Reason for deferral: one deterministic own-child positive/negative case runs in DUnitX;
    multi-process race stress requires native execution.
- **NQ-23 — UI lifecycle and callback lifetime.** On a desktop session verify duplicate
  start/stop clicks are rejected, Start All orders MariaDB before Apache, Stop All orders Apache
  before MariaDB, application close during an active operation waits/refuses cleanly without
  orphaned callbacks after form destruction, and status refresh does not race transitions.
  - Reason for deferral: VCL UI/message-loop behavior is not exercised in console DUnitX tests.
- **NQ-25 — BR05 live transactional PHP switch.** On a native host with disposable PHP runtime
  folders and real Apache, switch between two valid PHP versions, verify generated config
  contents, saved selection, Apache stop/start and readiness, and rollback after injected
  real filesystem/start failures; confirm foreign Apache/processes and external project paths
  are untouched and operation-gate release after worker exceptions.
  - Reason for deferral: DUnitX uses temporary directories and injected service callbacks; no
    real PHP runtime switch or live Apache lifecycle was executed.
- **NQ-26 — BR05 filesystem fault injection and containment.** On native NTFS verify reparse
  point/junction containment rejection, mid-copy failure, simulated disk-full, locked restore
  destination, promotion/rollback rename faults, post-promotion validation failure and
  first-rename failure with preserved backups, complete inventories and content hashes.
  - Reason for deferral: tests cover deterministic containment, verification, rename-after-backup
    rollback and locked cleanup; disk-full, injected copy/rename faults and reparse points need
    native filesystem control.
- **NQ-27 — BR05 crash/interruption recovery across every durable phase.** Kill a disposable
  process at before-staging, during-staging, after-staging-validation, after-destination-rename,
  after-promotion, before-final-verification, after-commit and during-rollback points; on
  restart confirm recovery reconstruction from persisted metadata, journal retention on failure,
  no duplicate mutation, and idempotent second recovery.
  - Reason for deferral: deterministic journal-state tests cover each recovery branch, but
    process-kill crash simulation belongs to a native host.
- **NQ-28 — BR05 startup recovery UI and external-path preservation.** In a desktop session
  confirm startup recovery runs before automatic save/generation, reports cleanup/blocked state,
  blocks mutation actions until resolved, and preserves external project paths; also verify
  worker callback exception safety in the interactive UI.
  - Reason for deferral: VCL startup/message-loop behavior is not exercised in console DUnitX;
    constructor ordering and worker guards were source-reviewed only.
- **NQ-29 — BR05 atomic replacement and backup success path.** On a normal Windows host confirm
  `AtomicWriteTextFile` uses `ReplaceFile(REPLACEFILE_WRITE_THROUGH)` successfully for existing
  destinations, preserves the requested backup file, raises the original Win32 error on denial
  or sharing violation with the destination intact, uses `MoveFileEx` only for missing
  destinations, and creates no backup copy outside `ReplaceFile`; verify recovery journal and
  configuration restore under this path. The BR05-R1 fallback no longer exists.
  - Reason for deferral: the development sandbox denies `ReplaceFile` (error 5). BR05-R1
    verifies the production policy deterministically through injectable platform collaborators
    (`TBR05R1AtomicFileTests`); the native `ReplaceFile` call itself was not exercised locally.
- **NQ-30 — BR05-R1 native `ReplaceFile` security and attribute preservation.** On a normal
  Windows host confirm that replacing an existing protected configuration or credential file
  through `ReplaceFile` preserves the destination's DACL, owner, attributes, alternate data
  streams and file identity, and that a denied replacement leaves them unchanged; also confirm
  the protected MariaDB credential write creates no unencrypted backup copy.
  - Reason for deferral: deterministic collaborators emulate replacement semantics, but real
    Windows security descriptors cannot be qualified in this environment.
- **NQ-31 — BR06 WordPress/WooCommerce stdin credential delivery.** On a normal Windows host
  run the WordPress and WooCommerce recipes end to end and confirm `wp config create
  --prompt=dbpass` accepts the password over stdin, no password appears in the process command
  line or streamed output, and the database connection check passes.
  - Reason for deferral: WP-CLI prompt behaviour and live install output were not exercised
    natively; DUnitX fixtures cover credential policy and prompt-channel validation only.
- **NQ-32 — BR06 live output redaction and stream boundary.** Confirm on a native host that
  real `wp`/`php`/`git` output containing credentials is redacted in the Script Manager output
  and log files, including secrets split across output chunks.
  - Reason for deferral: pure redactor/streaming fixtures pass, but no live child process run
    was executed.
- **NQ-33 — BR06 administrator credential reveal UI.** Confirm on a native desktop host that the
  credential panel starts masked, Reveal requires a click, Hide re-masks, Copy requires a click
  and does not populate the clipboard automatically, the value clears on dialog close, and
  nothing persists across sessions.
  - Reason for deferral: the panel is implemented and the application compiles, but the UI was
    not visually exercised; the handoff class behaviour is covered by fixtures T41..T48.
- **NQ-34 — BR06 project backup exclusion and manifest.** On a normal Windows host create a
  project backup containing `.env`, keys and SQL dumps, confirm default exclusion and explicit
  opt-in inclusion, verify the manifest v2 fields and warning text, and confirm restore reports
  intentionally omitted sensitive content and leaves existing destination secrets untouched.
  - Reason for deferral: policy, options, disclosure text and manifest JSON are covered by
    fixtures T49..T64; the real archive/restore path was not executed natively.
- **NQ-35 — BR06 native re-verification.** On an unrestricted Windows host repeat the
  verification (app build, DUnitX 300 tests, focused BR06 filter, five repeated runs, runner
  self-tests, harness executables, smoke, catalog validation, diff check, manifest) and confirm
  the three harness executables run without sandbox restrictions.
  - Reason for deferral: local verification passed in this environment (build 0 errors, 300/300
    tests, focused 64/64, self-tests 1/1/2/3/0, harness builds exit 0, smoke passed); harness
    executables were compiled but not run here due to sandbox restrictions.

## BR07 Native Qualification Items (open, release-blocking)

- **NQ-36 — Actual Apache startup with generated configuration.** On a qualified Windows host
  start Apache through the lifecycle gate using `httpd.conf` generated for Unicode, spaces,
  parentheses and ampersand roots; confirm Apache accepts the configuration, binds the configured
  port, serves the document root, writes logs to the generated paths and stops cleanly.
  - Reason for deferral: `httpd.exe -t -f <generated httpd.conf>` returned `Syntax OK` for all
    7 root kinds, but no live Apache process was started in this environment.
- **NQ-37 — Disposable Windows hosts integration and standard-user access-denied behavior.** With
  administrator rights on a disposable Windows hosts file, exercise add/update/delete of the
  managed UniWamp block, confirm unmanaged entries, BOM, comments and line endings are preserved,
  backup/normalization behavior matches fixtures, and concurrent edits are not overwritten; then
  repeat as a standard user and confirm the original file is untouched with the actionable
  Administrator message.
  - Reason for deferral: hosts editing is covered by byte-level fixtures with injected
    access-denied and write failures; the real system hosts file and a limited Windows token were
    not used.
- **NQ-38 — Native vhost certificate creation and rollback.** On a qualified host with the bundled
  OpenSSL toolchain, create a new SSL vhost, confirm the certificate/key are generated for the
  requested hostname, and inject a later failure to confirm prior certificate/key and project
  files survive rollback; also exercise failed built-in generation preserving prior files.
  - Reason for deferral: rollback uses synthetic certificates and a deterministic certificate
    generator; no live certificate was issued or verified by a TLS client.
- **NQ-39 — Real Apache restart recovery.** With Apache running, perform Add/Update/Delete vhost
  operations that require an Apache restart, confirm the restart goes through the lifecycle gate
  and that a restart/readiness failure restores the previous configuration, hosts block,
  certificates and service state, with retry succeeding and recovery artifacts readable.
  - Reason for deferral: restart, readiness and start are injected collaborators in DUnitX; live
    Apache restart and readiness were not exercised.
- **NQ-40 — Actual MariaDB startup with Unicode paths.** Initialize a disposable MariaDB data
  directory under Unicode and special-character roots and start MariaDB through the lifecycle
  gate using the generated `mariadb.ini`; confirm startup, socket/pid/log paths, authenticated
  shutdown and credential cleanup.
  - Reason for deferral: `mariadbd --verbose --help` and `my_print_defaults` parsed the generated
    option file for all 7 root kinds; the server was not started and the data directory was not
    initialized.
- **NQ-41 — Apache `PHPIniDir` configuration selection.** Load a bundled PHP module in live
  Apache using the generated `httpd.conf`/`php.ini` (including Unicode and special-character
  roots), confirm `php_ini_loaded_file()` points at the generated `php.ini` and directives take
  effect.
  - Reason for deferral: only `httpd -t` configuration validation ran; live Apache module loading
    was not performed.
- **NQ-42 — PHP CLI configuration from different working directories.** On a normal Windows host
  confirm the Script Manager's relative `-c` resolution loads the generated `php.ini` for
  script steps with different working directories and Unicode roots, that an ASCII absolute `-c`
  path keeps its existing behavior, and that non-ASCII roots without an ASCII-safe relative path
  fail with the actionable error.
  - Reason for deferral: the relative `-c` behavior is pinned by DUnitX fixtures and the ACP 1252
    CLI matrix; interactive Script Manager runs and other code pages were not executed.
- **NQ-43 — Generated environment script behavior.** Open the generated `env.bat` in an
  interactive child `cmd.exe`, run project commands, and confirm echoed path lines remain inside
  their `if`/`else` block for roots containing `(`, `)`, `&`, `%`, `!` and Unicode; confirm code
  page and parent environment changes are scoped to the child session.
  - Reason for deferral: `env.bat` was executed in disposable child `cmd.exe` processes by the
    portability verifier for all 7 roots; an interactive terminal session and non-ASCII console
    fonts/input were not exercised.
- **NQ-44 — Dashboard behavior under actual Apache.** Serve the dashboard through live Apache
  with the bundled PHP 7.4 runtime, confirm pages load without warnings/fatals, service states
  reflect real lifecycle state, logs tail with UTF-8 content, and credential-free diagnostics hold.
  - Reason for deferral: dashboard scenarios ran on a loopback-only PHP 7.4 built-in server with
    disposable fixtures; Apache-served execution was not tested.
- **NQ-45 — VCL visual acceptance.** In a desktop session visually confirm BR07 messages and
  controls: portable path validation errors, vhost rollback/recovery-required dialogs and
  retained-artifact paths, hosts conflict/Administrator guidance, dashboard compatibility
  notices and recovery status presentation.
  - Reason for deferral: the application compiles and unit fixtures cover the underlying
    results, but the UI was not visually exercised in this environment.

## BR08 — Installer profile, payload, and upgrade qualification (NQ-46..NQ-55)

These items qualify the BR08-B installer changes. The BR08-B verifier
(`scripts/verify-br08-installer-profiles.ps1`) proves static declarations and fixture simulations
only; none of the items below was executed on this host.

- **NQ-46 — Inno Setup compilation of all five active profiles.** On a host with Inno Setup 6
  (`ISCC.exe`), Delphi, and the payload inputs, run `installer\build-installer.bat all` (and each
  profile `PHP82`, `PHP83`, `PHP84`, `PHP85`, `Full`); confirm exit 0, five uniquely named
  `UniWamp-0.2.0-beta-<Profile>-x64.exe` outputs, `x64compatible` architecture acceptance, and
  that retired wrappers fail with their `#error`.
  - Reason for deferral: `ISCC.exe` is not installed on this machine; only static assertions,
    fixture simulation, negative controls, and `build-installer.bat validate` ran.
- **NQ-47 — Compiled payload inventory per profile.** Inspect the compiled installers' file
  lists and confirm PHP82/83/84/85 stage only their own `runtime\php\phpXX`, Full stages PHP
  8.2–8.5, common tools and Node.js are staged once, Full-only tools appear only in Full, and no
  payload targets `www`, `vhosts`, `ssl`, `config`, `mariadb\data`, or excluded mutable config.
  - Reason for deferral: requires compiled installers; simulation checks only prove the source
    declarations.
- **NQ-48 — Clean-machine first installation.** On a disposable elevated Windows x64 host,
  install a profile through the real wizard: elevation, Visual C++ prerequisite path, default
  `{userdocs}\UniWamp` or chosen local fixed folder, shortcuts, `HKLM64\Software\UniWamp`
  registry values, and first launch with generated directory layout.
  - Reason for deferral: no installer was compiled and no disposable elevated host was used.
- **NQ-49 — Same-profile reinstall and upgrade.** After creating projects, database data,
  config and template edits, certificates, and backups, rerun the same-profile installer (same
  and newer version) and confirm installer-owned files update while user state, `data`, `my.ini`,
  `httpd.conf`, `config`, and templates are preserved. Also confirm the recorded downgrade
  behavior: an older same-profile installer is allowed because no installed-version check exists.
  - Reason for deferral: native installer execution is unavailable on this host.
- **NQ-50 — Cross-profile additive upgrade.** Upgrade PHP82 to PHP83 and single-PHP to Full in
  place; confirm the shared AppId, additive payload staging, retention of previously installed
  runtime files, and preservation of user state.
  - Reason for deferral: native installer execution is unavailable on this host.
- **NQ-51 — Blocked profile transitions.** Pre-seed `InstallProfile=Full` and an unknown value,
  then run a single-PHP installer; confirm refusal before any file write with recovery guidance.
  Confirm same-profile downgrade behavior matches `BR08-B-upgrade-policy.md` scenario 7.
  - Reason for deferral: native installer execution is unavailable on this host.
- **NQ-52 — Guarded conditions and prerequisite exit codes.** With UniWamp running (AppMutex),
  real Apache/MariaDB identity markers, locked runtime files, and an active
  `config\recovery\active-operation.json`, confirm installation refuses without terminating
  processes or deleting markers/journal; exercise Visual C++ prerequisite missing/current/
  failure/reboot-required exit codes.
  - Reason for deferral: native execution with real services and prerequisite states was not
    performed.
- **NQ-53 — Uninstall with existing user data.** After creating projects, database data,
  config, templates, certificates, and backups, uninstall and confirm only installer-owned
  files, shortcuts, and the `InstallProfile` registry value are removed; user-state directories
  and files survive and no recursive delete occurs.
  - Reason for deferral: native uninstall execution is unavailable on this host.
- **NQ-54 — Real wizard path validation and Unicode root.** Exercise UNC/network/mapped/
  removable/protected/too-long/invalid-character/trailing space-or-period paths at Next and
  `PrepareToInstall`; install successfully into a valid local fixed Unicode path and confirm the
  BR07 runtime path contract holds.
  - Reason for deferral: real wizard interaction and installation were not executed.
- **NQ-55 — Compiled version metadata and release identity.** Inspect compiled installer file
  and Add/Remove Programs version metadata (`0.2.0.0` numeric, `v0.2.0-beta` display) and output
  filenames against `installer/UniWamp.Version.issinc`; track distribution manifest identity
  alignment (`0.2.0-beta`) as the separate BR08-C deliverable.
  - Reason for deferral: compilation is unavailable; manifest regeneration is out of BR08-B
    scope.

## BR08-C — Manifest pipeline native qualification (NQ-56..NQ-58)

- **NQ-56 — Reparse-point containment across all reparse variants.** Directory
  junctions inside mapped payload sources were created and rejected natively on
  this host during BR08-C3 (`verify-br08-integrity-chain.ps1` T15/T16: rejection
  error, subtree never enumerated). Remaining: admin-gated symbolic links,
  symlinked files, and reparse parents above mapped roots on real deployment
  volumes.
  - Reason for deferral: privileged symlink creation and deployment-volume
    layouts were not exercised.
- **NQ-57 — Compiled installer payload comparison.** Extract the compiled
  installer payload (BR08-E) and reconcile it against the staged payload manifest
  entries, exclusions and `{tmp}`-stage records; any drift invalidates the
  distribution record for that profile.
  - Reason for deferral: no Inno Setup compilation exists yet.
- **NQ-58 — Production release generation with completed approvals.** Execute the
  full Release-mode chain (build inventory → payload manifest → compiled artifact
  → distribution record → VerifyChain) against the authoritative repository once
  BR08/23 approvals and redistribution evidence are recorded; confirm exit 0 and
  `releaseEligible: true` on a real profile.
  - Reason for deferral: all 23 active dependency approvals remain PENDING
    (BR08/23 OPEN); actual release generation stays disabled.

## BR08-D note (2026-12-23)

No new native qualification items were required by BR08-D. The PowerShell
runtime question (5.1 vs pwsh 7 record formatting) was resolved in software via
the canonical JSON writer (`UniWamp.Manifest.Common.ps1`), so no runtime-pin
native item exists; CI additionally pins Windows PowerShell 5.1
(`windows-build.yml`, `shell: powershell`). The orchestrator
(`scripts/Invoke-UniWampRelease.ps1`) introduces a compiler **boundary** for
BR08-E: when compilation is authorized, NQ-57 (compiled installer payload
comparison) and NQ-46..NQ-55 execute against the orchestrator-driven chain, and
NQ-58 (production release generation with completed approvals) runs the Release
mode end-to-end. Existing NQ-01..NQ-58 identifiers and states are unchanged.

## BR08-E NQ-57 update (2026-12-23)

- **NQ-57 — compiled installer payload comparison: QUALIFIED via
  compiler-issued manifest.** ISCC.exe 6.7.3 is now present on this host, a
  real PHP82 installer was compiled (`Development/staged`, compiler exit 0),
  and `scripts/Compare-UniWampInstallerPayload.ps1` compared the compiler-issued
  `OutputManifestFile` (per-file SHA-256 + original size of the actual compiled
  payload) against the staged expected payload manifest: **matched=3118/3118,
  findings=0, exit 0**. The first run caught and fixed genuine drift (cmder
  vendored `.git*` files compiled into the installer; cmder `Excludes` now
  `.git*,.git\*,.github\*`). Residual (optional re-verification layer, not a
  gap in the exact-match evidence): raw-exe extraction comparison with
  innounp.exe/innoextract.exe is unavailable on this host and their
  installation is prohibited by boundaries; if an extraction tool is later
  approved, `-ExtractedDir` mode of the same comparator re-verifies the compiled
  .exe directly.
- NQ-49/NQ-51 partial source progress: installed-version detection and the
  downgrade-protection gate now exist in `installer/UniWamp.Common.issinc` and
  compile (real ISCC run); actual execution of an upgrade/downgrade-abort on a
  real machine remains the BR09 native pass (NQ-46..NQ-55 unchanged).
