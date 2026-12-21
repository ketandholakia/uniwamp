# BR05 — Package Promotion and Snapshot Restoration

Core: `src/Core/Core.UniWamp.Recovery.pas`; wrapper: `src/Core/Core.UniWamp.PackageManager.pas`; runtime: `Core.UniWamp.Runtime.RollbackUpdateStagingArea`, `PromoteStagedUpdate`.

## Verified snapshots

`CreateVerifiedSnapshot(SourceDir, SnapshotDir, ErrorMessage)` copies a source directory into a new snapshot directory and writes `.uniwamp-snapshot.json` containing version, relative file paths, sizes and SHA-256 hashes. It refuses to overwrite an existing snapshot. `VerifySnapshotInventory` recomputes the file inventory and hashes and rejects missing metadata, malformed entries, absolute/traversal relative paths, missing/extra files, size changes and hash changes.

## Path containment

`ValidateRestorePathContainment` requires absolute, traversal-free paths without reparse-point escapes: the snapshot must be inside `Paths.UpdatesDir`; the restore destination must be inside `Paths.UpdatesDir` or `Paths.RuntimeDir`; identical or nested/overlapping snapshot and destination directories are rejected.

## Restore transaction

`RestoreSnapshotTransaction(Paths, SnapshotDir, RestoreDir, Report, ErrorMessage)`:

1. Validates containment.
2. Verifies the snapshot manifest and hashes before touching the destination.
3. Copies the snapshot into a staging directory next to the destination and verifies the staged copy.
4. Writes durable journal metadata (`rotSnapshotRestore`, `prepared`).
5. If the destination exists, preserves it as a previous directory (`.previous-*`) rather than deleting it before replacement.
6. Promotes the staged directory to the destination.
7. Removes the journal and reports cleanup errors in `Report.CleanupError`.

Failures preserve the existing destination when possible, report primary error and optional rollback error, and keep the journal when recovery artifacts remain. A locked/incomplete cleanup keeps the journal; retry after unlock succeeds.

## Package promotion

`PromoteStagedDirectoryJournaled(Paths, StagingDir, TargetDir, BackupRootDir, ForceFailureAfterBackup, BackupDir, ErrorMessage)`:

- Rejects empty targets, relative/traversal paths, paths outside `Paths.AppRoot`, and the application root itself as staging/target/backup before touching the filesystem.
- Requires staging to exist.
- Writes durable `rotPackagePromotion` metadata (`prepared`, then `moved-previous`).
- Renames the existing target into a unique backup directory under `BackupRootDir`; foreign sibling backup directories are preserved.
- Moves staging to target; writes `promoted`; removes the journal.
- `ForceFailureAfterBackup=True` simulates a failure after the destination rename: the previous destination is restored from the backup, the backup is retained, staging is left intact for reconciliation, the journal is removed, and the failure is reported.

`TPackageManager.PromoteStagedUpdate` delegates here. `RollbackUpdateStagingArea(SnapshotDir, RestoreDir, ErrorMessage, IsServiceRunning)` refuses while services are running, requires the snapshot to exist, and delegates to `RestoreSnapshotTransaction`. `CreateUpdateRollbackSnapshot` uses `CreateVerifiedSnapshot` and refuses overwrite.

## Failure matrix

| Scenario | Result | Destination / artifacts |
| --- | --- | --- |
| Valid restore, destination exists | Success | Destination replaced with snapshot content; journal removed |
| Valid restore, destination absent | Success | Destination created from staged snapshot |
| Missing snapshot / manifest / incomplete or tampered files | Failure before mutation | Destination untouched; journal absent |
| Destination path is a file / rename fails | Failure | Blocker file kept; journal cleaned when rollback not required |
| Identical or overlapping snapshot/destination | Failure | No mutation |
| Traversal / outside workspace / reparse | Failure | No mutation |
| Services running during rollback restore | Failure | No mutation |
| Promotion happy path | Success | Target new, backup old retained, staging gone, journal gone |
| Failure after destination rename | Failure | Target restored from backup; backup and staging retained; journal gone |
| Missing staging / invalid paths | Failure | No mutation |
| Recovery after destination rename / promotion | Success | Previous target restored; backup retained; journal removed |
| Recovery with missing backup | Failure | Target untouched; journal retained |
| Locked cleanup during recovery | Failure with `CleanupError` | Journal retained until retry succeeds |
| Repeated recovery | Idempotent | Second call performs nothing, files unchanged |

## Limits

Deterministic tests use temporary directories and injected callbacks. Real disk-full, injected mid-copy failures, reparse-point containment, locked restore destinations, and promotion/rollback rename fault injection are native qualification NQ-26.

## BR05-R1 invariants

- Rollback of a journaled promotion that already replaced the target restores the backed-up previous package to the destination and returns the displaced new package content to its staging path; it is reported as `rollback-failed` only if that restore fails (`Core.UniWamp.Recovery.PromoteStagedDirectoryJournaled`).
- Update staging and rollback snapshot names (`TPackageManager.PrepareUpdateStagingArea`, `CreateUpdateRollbackSnapshot`) are sanitized and containment-checked: `.`, `..`, names starting or ending with a dot, invalid characters and anything resolving outside the updates directory are rejected (`TBR05R1RegressionTests.R1_R02_PackageNamesRejectTraversalAndStayContained`).
- Interrupted package promotion recovery restores the previous package content into the destination and retains the previous package directory as evidence (`R1_R03_InterruptedPackagePromotionRestoresPreviousContent`).
