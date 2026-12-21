# BR05 — Transactional PHP Switching

File: `src/Core/Core.UniWamp.PhpSwitchTransaction.pas`. Runtime wiring: `Core.UniWamp.Runtime.SwitchPhpVersion`; UI entry: `TMainForm.SaveConfigClick`.

## Contract

`TPhpSwitchTransaction.Execute` returns `TPhpSwitchReport`:
`Success`, `Cancelled`, `Changed`, `RolledBack`, `RollbackComplete`, `RecoveryRequired`, `CleanupPending`, `LastDurablePhase`, `PrimaryError`, `SecondaryError`, `CleanupError`.

Completed version names are `phpNN` (for example `php83`, `php84`, matching repository runtime folders) and `phpX.Y`; supported major versions are 7 and 8. `ValidatePhpInstallationCandidate` checks selected version, supported name, writable configuration, PHP runtime directory, `php.exe`, and Apache PHP module presence.

## Phases and transaction boundary

1. No-op: same old/new version returns `Success=True, Changed=False`.
2. Cancellation/validation: cancelled before mutation or invalid candidate leaves service, configuration, and generated files untouched.
3. Configuration backup: original `uniwamp.json` copied to the recovery area; backup failure aborts before mutation.
4. Durable journal: `prepared` metadata written through the injected `WriteMetadata` callback (production: `Core.UniWamp.Recovery.WriteRecoveryMetadata`).
5. Staging: generated PHP, Apache, vHosts and MariaDB configuration is produced in a staging directory, then validated (`staging` → `validated`).
6. Owned Apache stop: only if running; stop failure aborts before live mutation. The runtime callback uses `TApacheManager.Stop` (BR04 ownership rules).
7. Staged promotion: previous generation directory is preserved as `.prev-*`; staged generation is moved into place.
8. Configuration save and selection verification: configuration is saved, then reloaded and verified against the selected version.
9. Apache restart and readiness: owned Apache is restarted and readiness waited; selection is re-verified after restart when applicable.
10. Commit: `committed` metadata update and journal delete; cleanup pending is reported when post-commit cleanup could not finish.

## Failure handling and rollback

- Every failure after mutation calls rollback: restore configuration backup (or absence), restore previous generated directory, restore previous selection in memory and on disk, and restore Apache to its prior running state (start only if it was running before the switch).
- Cancellation after mutation triggers the same rollback path and sets `Cancelled=True`.
- Rollback success sets `RolledBack=True, RollbackComplete=True`. Rollback failure keeps recovery artifacts and journal, sets `RollbackComplete=False, RecoveryRequired=True`, and fills `SecondaryError` while `PrimaryError` remains the original failure.
- `CleanupError` reports failed temporary/metadata cleanup. `LastDurablePhase` identifies the last completed durable phase for operator diagnosis.
- Recovery metadata contains version names, phase, paths, operation id and timestamps only — no credentials or configuration contents (backup file contents are stored separately and deleted after successful commit/rollback).

## Failure matrix

| Failure point | Observable result | Durable state |
| --- | --- | --- |
| Same version | Success, unchanged | No journal |
| Invalid/empty/unsupported candidate, missing files/module, unwritable config | Failure before mutation | No journal, unchanged files |
| Config backup failure | Failure before mutation | No journal, unchanged files |
| Staging/validation failure | Failure before mutation; staging cleaned/reported | Journal prepared or removed per cleanup |
| Metadata write failure | Failure; no live mutation | Journal retained if partially written for review |
| Apache stop failure | Rollback not needed; success false | Prior running state preserved |
| Config save/selection verification failure | Rollback restores config, generated files, selection, Apache | Journal removed on complete rollback |
| Apache start/readiness failure | Rollback restores config/generated/selection and Apache state | Secondary error if restore/restart fails; recovery required |
| Metadata delete failure after commit | Rollback runs to keep configuration and generated files consistent | `CleanupPending`/journal retained when cleanup fails |
| Cancellation before mutation | Cancelled, unchanged | No journal |
| Cancellation after save | Cancelled, full rollback | Journal removed |

## UI behavior

`SaveConfigClick` calls `EnsureRecoveryClear`; when startup recovery is blocked it refuses actions and shows the recovery report. A changed PHP selection calls `SwitchPhpVersion` and reports journal/recovery/rollback/cleanup details via `DescribePhpSwitchOutcome` status text. Unchanged selections keep the existing save-and-generate path. Mutation handlers (`ApacheStartClick`, `MariaDbStartClick`, `StartButtonClick`, `StageUpdateClick`) are also guarded by `EnsureRecoveryClear`.

## Tests

Implemented in `src/tests/Test.UniWamp.PhpVersionChange.pas` classes `TBR05PhpSwitchTests` (20), `TBR05PackageRecoveryTests` (26), `TBR05GateTests` (2), `TBR05ExtraTests` (14), plus BR05-R1 `TBR05R1RegressionTests.R1_R01_FirstTimePromotionRollbackRemovesNewTarget`. Internal method labels `BR05_Txx` are not the scenario IDs; see `BR05-test-matrix.md` for scenario mapping. All BR05 tests pass in the 236-test combined suite; five consecutive runs were deterministic.

## BR05-R1 invariants

- Rollback after a failure once promotion succeeded removes the newly promoted generated configuration directory when no previous directory existed (first-time switch), restoring the prior absence; a failure to remove it keeps `RecoveryRequired` (`R1_R01_FirstTimePromotionRollbackRemovesNewTarget`).
- A configuration backup created before the durable journal is deleted if the journal cannot be established; a cleanup failure is reported in `PrimaryError`.
- A failed metadata update before staging sets `PrimaryError` instead of an empty error; `LastDurablePhase` advances only after a successful durable write.
