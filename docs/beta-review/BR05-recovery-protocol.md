# BR05 — Interrupted Operation Recovery Protocol

File: `src/Core/Core.UniWamp.Recovery.pas`. Journal: `config\recovery\active-operation.json` (`RecoveryJournalFileName`), format version 1 (`RecoveryMetadataVersion`). Snapshot manifest: `.uniwamp-snapshot.json`, version 1.

## Metadata

`TRecoveryMetadata` fields: `FormatVersion`, `OperationId`, `OperationType` (`rotPhpSwitch`, `rotPackagePromotion`, `rotSnapshotRestore`), `Phase`, `PreviousValue`, `IntendedValue`, `StagedDir`, `PreviousDir`, `DestinationDir`, `ConfigBackupFile`, `StartedUtc`. Metadata is written atomically and contains paths/values only; it never contains credentials, passwords, or configuration contents.

## Validation (fail closed)

`ReadRecoveryMetadata` distinguishes no journal (successful no-op), malformed JSON, unsupported format version, and conflicting/unsafe metadata. Validation checks operation id, known operation type and phase, absolute traversal-free paths, containment inside `Paths.AppRoot` (excluding root itself for operation directories where applicable), operation-type destination rules (PHP switch destination must be `Paths.GeneratedConfigDir`; restore/promotion staging/previous naming/overlap rules), and conflicting directory assignments. A journal that fails validation is left on disk for operator review; recovery never deletes it.

## Recovery ordering by operation

- **`rotPhpSwitch`**:
  - `committed`: clear journal; target already committed.
  - `validated` / pre-mutation phases: remove staging directory; clear journal if cleanup succeeds.
  - `promoted` / `restarted` / `verified` / `rollback-failed`: require previous generation directory and configuration backup; restore configuration backup to `Paths.AppConfigFile`, move current generation to a preserved `.interrupted-*` directory, restore previous generation directory, remove staging directory and config backup file, then clear the journal.
  - Interrupted recovery failures (missing previous directory or backup, restore failure, cleanup failure) keep the journal and report primary error and cleanup error.
- **`rotPackagePromotion`**:
  - `moved-previous` or `promoted`: if destination is missing or differs from previous directory, restore destination from preserved previous/backup directory without deleting the backup; clear journal. Missing backup fails safely with destination untouched and journal retained.
  - `committed`: clear journal.
- **`rotSnapshotRestore`**:
  - `prepared` or other non-committed phases: remove staged directory if present; clear journal when cleanup succeeds. `committed`: clear journal.
- **Cleanup failures** in any operation retain the journal, set `Report.CleanupError`, and return failure; a later recovery retries and succeeds after the lock/permission issue is resolved.
- **No journal**: `RecoverInterruptedOperation` returns success, `Performed=False`, `Success=True`.
- **Repeated recovery**: after successful recovery removes the journal, a second call is a no-op; files and retained backup remain intact.

## Report and UI integration

`FormatRecoveryReport` includes primary error, secondary rollback error, cleanup error, rollback state (`complete` / `incomplete` / not attempted), last completed durable phase, and operator guidance. `SanitizeRecoveryText` replaces control characters and bounds length (512 characters plus ellipsis).

`TMainForm.RunStartupRecovery` runs immediately after configuration load and before automatic save/generation. On failure it sets `FRecoveryBlocked` and `FRecoverySummary`; `EnsureRecoveryClear` blocks service/start/update/save actions and displays the recovery report with guidance. On success with cleanup pending it shows the cleanup message.

Runtime `RecoverInterruptedOperations` takes the maintenance gate, runs recovery, and returns `TRecoveryResult`; `HasPendingRecovery` reports whether the journal exists; `IsMaintenanceBusy` exposes maintenance ownership.

## Failure matrix

| Condition | Recovery result | Journal | Files |
| --- | --- | --- | --- |
| No journal | Success, not performed | None | Unchanged |
| Valid prepared/staging state | Success | Removed | Staging cleaned |
| Malformed JSON | Failure | Retained | Untouched |
| Unknown format version | Failure | Retained | Untouched |
| Unsafe destination path | Failure | Retained | Untouched |
| Unknown phase | Failure | Retained | Untouched |
| Overlapping/conflicting dirs | Failure | Retained | Untouched |
| Missing previous/backup | Failure | Retained | Destination untouched |
| Cleanup failure (locked file) | Failure with cleanup error | Retained until retry | Staging partially remains |
| Committed operation | Success | Removed | Target preserved |
| Repeated recovery | No-op after first success | None | Unchanged |

## Tests

Registered in `src/tests/Test.UniWamp.PhpVersionChange.pas`: journal no-op, malformed/unsupported/invalid-path/conflicting/unknown-phase rejection, destination-rename and promotion recovery, PHP-switch config and staging recovery, missing backrest paths, committed journal clearing, cleanup failure retention and retry, repeated recovery idempotency, report sanitization, plus BR05-R1 interrupted package-promotion and snapshot-restore recovery tests (`R1_R03`, `R1_R04`). All pass in the 236-test suite; five consecutive runs deterministic. Kill-at-phase crash simulation (fresh process objects reconstructed from persisted state) is deferred to NQ-27.

## BR05-R1 invariants

- `DeleteRecoveryMetadata` verifies the journal file is actually gone after deletion and reports failure otherwise.
- Journaled package promotion rollback returns displaced new package content to its staging path and reports only a failed restore as `rollback-failed`.
- A cleanup-only failure after a completed interrupted operation keeps the existing fail-closed journal retention and manual-review behaviour (`BR05_T44_CleanupFailureRetainsJournal` unchanged); this idempotency edge remains a known conservative behaviour, not a data-safety defect.
