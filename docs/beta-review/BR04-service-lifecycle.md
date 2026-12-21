# BR04-R1 — Service Lifecycle, Readiness and Credential Lifetime

This document describes the start/stop lifecycle contracts for Apache and MariaDB, the readiness
probes, MariaDB credential-file lifetime, the runtime operation gate and UI callback lifetime.

## Readiness

`EvaluateReadinessEx` in `src/Core/Core.UniWamp.ServiceLifecycle.pas` combines:

- process alive and identity verified against the owned identity;
- every configured port listening and owned by the owned process (foreign owner or unverifiable
  owner fails readiness);
- HTTP endpoint on `Options.HttpPort` returning a valid HTTP response (`hpValidResponse`);
  no response or an invalid response fails readiness;
- HTTPS endpoint on `Options.HttpsPort` when HTTPS is configured (`HttpsPort > 0`); ignored when
  HTTPS is not configured;
- MariaDB protocol handshake on `Options.DatabasePort`: a valid handshake is required, and an
  authentication-failure handshake is reported distinctly. A successful TCP connection alone
  never establishes readiness.

`WaitForReadinessEx` and the legacy `WaitForReadiness` are bounded by timeout and poll interval,
support cancellation, and exit early when the process dies, identity cannot be verified or
changes, the process is foreign, or listener ownership cannot be verified. BR04-R1 added the
early-exit reasons that the legacy wait previously missed (it now also stops on
`exited before becoming ready`, `changed during readiness verification` and
`listener ownership could not be verified` instead of waiting for the timeout).

## Shutdown policy

`ExecuteOwnedShutdown` verifies identity first, launches the configured graceful helper, waits
for helper and server outcomes, and only then applies the role policy:

- Apache: force-terminate only after graceful helper failure/timeout and a fresh identity
  verification of the same verified handle; failure to terminate is reported as
  `shForceFailed`.
- MariaDB: never force-terminate; authentication failure is classified by
  `IsMariaDbShutdownAuthFailure` and reported as `shAuthFailed` while leaving the server
  running.
- Server exit is observed independently of helper exit status: if the owned process exits even
  though the helper returned a failure, the shutdown reports `shGraceful`.

## MariaDB credential lifetime

- `BuildMariaDbAuthenticatedShutdownArgs` now passes `--defaults-extra-file="<file>"` first,
  then `--protocol=tcp --host=127.0.0.1 --port=<port> --user=root shutdown`. BR04-R1 fixed the
  missing `--user=root`; the temporary option file only carries the password, so without the
  explicit user `mysqladmin` would connect as the Windows account name instead of the MariaDB
  root account.
- Passwords never appear in arguments or redacted diagnostics (`RedactLifecycleDetail`).
- When no root password is configured and no protected credential exists, shutdown connects as
  root without a password file (default fresh-install behavior). When a protected credential
  exists but cannot be decrypted, shutdown refuses with `shCredentialUnavailable` and does not
  fall back to an unauthenticated helper.
- `FinalizeOwnedShutdownCredentialFile` (new in BR04-R1) owns option-file cleanup:
  - helper exited and deletion succeeds: file is removed, outcome unchanged;
  - helper exited and deletion fails (file still present or exception): outcome becomes
    `shCleanupFailed` (or the cleanup error is appended to an existing failure detail);
  - helper has not exited: the file is retained, the outcome becomes `shCleanupFailed` and the
    detail includes the retained file path and that it is retained until the administrative
    helper exits. A later finalization after late helper exit removes the file.
- Recovery of unresolved helpers: the retained file path is reported in the shutdown detail.
  On each new shutdown attempt `CleanupStaleMariaDbCredentialFiles` removes leftover
  `mariadb-auth-*.cnf` files in the temp directory older than 24 hours (best effort; in-use
  files are skipped). Operators can also delete the reported file once the `mysqladmin` helper
  has exited.

## Operation gate

`TServiceOperationGate` serializes all service-mutating runtime actions (`StartApache`,
`StopApache`, `RestartApache`, `StartMariaDb`, `StopMariaDb`, `RestartMariaDb`). Only the
current role may release the gate; release happens in `finally` so exceptions and failed
operations always free the gate for the next call. Overlapping and duplicate operations are
rejected immediately.

## UI lifetime

- `TMainForm` runs service operations with status refresh suspended (`FStatusRefreshSuspended`,
  `SetStatusRefreshEnabled`), restores controls/refresh exactly once in completion callbacks,
  captures worker exceptions into result messages, and preserves Start All (MariaDB before
  Apache) and Stop All (Apache before MariaDB) ordering.
- `TShutdownProgressForm` executes shutdown on a worker thread, queues UI updates with
  `TThread.Queue`, refuses close while work is active, and on destruction sets the shutting-down
  flag, waits for the worker and removes queued callbacks before freeing.
- `TStartProgressForm` uses the same worker/queue pattern, captures startup failures and waits
  for the worker before reuse.

## Defects corrected in BR04-R1

1. Missing `--user=root` in the authenticated MariaDB shutdown arguments (now tested).
2. Inline option-file cleanup logic replaced by the testable
   `FinalizeOwnedShutdownCredentialFile`; retained-file diagnostics now include the path and
   late helper completion is tested; stale credential files are swept after 24 hours.
3. Legacy `WaitForReadiness` waits now exit promptly on process death and unverifiable identity.
4. Apache and MariaDB stop messages describe only actually busy ports and their owners.

## Remaining native qualification

- **NQ-20** — live Apache HTTP/HTTPS readiness and readiness timeout/cancellation.
- **NQ-21** — live MariaDB authenticated shutdown (`--user=root`), option-file lifetime,
  undecryptable credential, helper timeout/kill failure, retained-file recovery on a real
  instance.
- **NQ-22** — failed-start cleanup and handle-leak stress.
- **NQ-23** — UI duplicate clicks, Start All/Stop All ordering, close during operation,
  callback lifetime after form destruction.
