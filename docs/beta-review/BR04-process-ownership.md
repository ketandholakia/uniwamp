# BR04-R1 — Process Ownership and Identity

This document defines how UniWamp decides that a running service process belongs to the
current installation before it sends a stop helper or terminates the process.

## Identity model

`src/Core/Core.UniWamp.ServiceLifecycle.pas` defines `TProcessIdentity`:

| Field | Meaning |
| --- | --- |
| `ProcessId` | Windows process id captured at start/resolve time. |
| `ImagePath` | Normalized full path of the running executable (`QueryFullProcessImageNameW`). |
| `CreationTime` | Full 64-bit `FILETIME` creation timestamp. |
| `RootDir` | Installation root the service was started for. |
| `Role` | `srApache` or `srMariaDb`. |

`NormalizeIdentityPath` expands and normalizes paths; `IsSameProcessIdentity` and
`IsIdentityBoundToService` compare paths case-insensitively and ignore a trailing separator.
`BuildServiceIdentity` binds an identity to the configured installation root and role.

## Persisted marker

After readiness succeeds the manager writes a marker next to its logs
(`logs/apache.identity`, `logs/mariadb.identity`). The marker stores PID, full 64-bit creation
time, executable path, installation root and role. `ReadIdentityMarker` fails closed on missing,
truncated, non-numeric, zero, out-of-range or unknown-role content. A marker is never trusted on
its own: every shutdown and stop path re-resolves the live process and verifies its creation
time, executable path and installation binding before acting.

## Verification statuses

`VerifyProcessIdentity` returns:

- `idVerified` — live process matches PID, creation time, executable path and root/role binding.
- `idNotFound` — the process is not running.
- `idInaccessible` — the process handle could not be queried (for example access denied); the
  caller fails safely without termination.
- `idMismatchCreationTime` / `idMismatchPath` — the PID now belongs to a different process
  (PID reuse) or a different executable/installation root.
- `idUnverifiable` — the expected identity is incomplete.

## Termination invariants

- Forced termination (`TerminateVerifiedProcess`) opens a handle, re-verifies creation time and
  image path through that same handle and terminates that handle. A PID that changed between
  verification and termination is rejected; verification alone never terminates anything.
- The PID-only `TerminateProcess` member was removed from `IProcessBackend`; no lifecycle code
  can terminate by PID alone. `TServiceProcessSupervisor.StopOwnedProcess` refuses an incomplete
  identity and goes through `TerminateVerifiedProcess`.
- Apache forced termination is reachable only after the graceful helper fails, only after a
  second identity verification, and only when the identity is still verified as owned.
- MariaDB forced termination is denied unconditionally (`AllowForcedTermination = False`).
- Port occupancy never authorizes termination. A listener owned by another PID or a listener
  whose owner cannot be verified is reported and left untouched (`IsTcpPortAvailable`,
  `GetPortOwnerPid`, `DescribeTcpPortOwner`).

## Manager and supervisor behavior

- `TApacheManager.WaitForApacheStartup` and `TMariaDbManager.WaitForMariaDbStartup` capture the
  started process identity, wait for readiness, then persist the marker.
- If readiness succeeds but the marker cannot be written, the manager now runs verified cleanup
  for the process it just started. If cleanup succeeds the failed start is clean; if cleanup
  fails the process id is retained in configuration (`ProcessRetained`) so the running process
  is not silently forgotten.
- `TApacheManager.Stop` refuses to clear state or delete a marker when persisted ownership
  exists (a configured PID or an identity marker file) but live identity cannot be verified.
- Stop messages for busy ports name only the ports that are actually still occupied and include
  the `DescribeTcpPortOwner` description for each.

## Defects corrected in BR04-R1

1. Marker-write failure after successful readiness left a started process running with no
   persisted ownership. Both managers now clean up through verified shutdown or retain the PID.
2. Apache stop cleared state and reported success when a marker existed but the configured PID
   was zero, which could leave a running Apache unowned. It now refuses unless neither a PID nor
   a marker exists.
3. Apache stop always described the HTTPS port even when SSL was disabled; MariaDB stop used a
   generic listener message. Both now describe only the busy ports and their owners.

## Remaining native qualification

- **NQ-19** — live Apache ownership, foreign listener, port reacquisition, PID reuse during
  shutdown, unknown descendants, injected cleanup failure, stale-marker refusal and
  marker-write-failure cleanup.
- **NQ-22** — repeated start/stop handle-leak stress and partial-startup cleanup.
