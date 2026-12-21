# BR05 — 60-Scenario Test Matrix

Status meanings: PASS = deterministic DUnitX assertion exists; PARTIAL = deterministic coverage exists plus an open native/UI qualification item; DEFERRED = requires a qualified native Windows run recorded in `NATIVE-QUALIFICATION.md` (NQ-25..NQ-29 added for BR05).

Test classes live in `src/tests/Test.UniWamp.PhpVersionChange.pas`:
`TBR05PhpSwitchTests` (internal methods `BR05_T01..T20`), `TBR05PackageRecoveryTests` (`BR05_T21..T46`), `TBR05GateTests` (`BR05_T47..T48`), `TBR05ExtraTests` (14 named methods), and from BR05-R1 `TBR05R1AtomicFileTests` (15 atomic-file scenarios `R1_T01..R1_T15` + platform default `R1_P01`) and `TBR05R1RegressionTests` (`R1_R01..R1_R04`). Internal method labels are not the scenario IDs below; this matrix maps the scenario IDs.

| ID | Scenario | Covering test / qualification | Status |
| --- | --- | --- | --- |
| BR05-T01 | Valid PHP switch | `TBR05PhpSwitchTests.BR05_T01_SuccessfulSwitchCommits`, `BR05_T16_SecondSwitchAfterSuccess` | PASS |
| BR05-T02 | Same-version selection | `TBR05ExtraTests.BR05_SameVersionSelectionNoChange` | PASS |
| BR05-T03 | Missing candidate executable | `TBR05PhpSwitchTests.BR05_T05_CandidateMissingFiles` | PASS |
| BR05-T04 | Missing Apache module | `TBR05ExtraTests.BR05_MissingApacheModuleRejected` | PASS |
| BR05-T05 | Unsupported candidate | `TBR05PhpSwitchTests.BR05_T06_UnsupportedVersionName`, `BR05_T04_CandidateValidationFailure` | PASS |
| BR05-T06 | Configuration is not writable | `TBR05ExtraTests.BR05_ConfigNotWritableRejected` | PASS |
| BR05-T07 | Generation failure | `TBR05PhpSwitchTests.BR05_T07_StagedGenerationFailure` | PASS |
| BR05-T08 | Configuration save failure | `BR05_T08_ConfigurationSaveFailure`, `BR05_T02_FailureBeforeCommitRollsBack` | PASS |
| BR05-T09 | Apache stop failure | `BR05_T10_ApacheStopFailure` | PASS |
| BR05-T10 | Promotion failure | `BR05_T17_StagedValidationFailure`, `BR05_T23_PromoteMissingStagingRejected`, `BR05_T33_PromotePathValidation`, `TBR05R1RegressionTests.R1_R01_FirstTimePromotionRollbackRemovesNewTarget`; real rename failure NQ-25/NQ-26 | PARTIAL |
| BR05-T11 | Restart failure | `BR05_T11_ApacheStartFailure` | PASS |
| BR05-T12 | Readiness failure | `BR05_T12_ApacheReadinessFailure` | PASS |
| BR05-T13 | Previously stopped Apache stays stopped | `TBR05ExtraTests.BR05_PreviouslyStoppedApacheNotStarted` | PASS |
| BR05-T14 | Previously running Apache restored | `TBR05ExtraTests.BR05_PreviouslyRunningApacheRestoredOnFailure` | PASS |
| BR05-T15 | Cancellation before mutation | `TBR05PhpSwitchTests.BR05_T14_CancellationBeforeMutation` | PASS |
| BR05-T16 | Cancellation after mutation | `TBR05ExtraTests.BR05_CancellationAfterSaveRollsBack` | PASS |
| BR05-T17 | In-memory selection restored | `BR05_T02_FailureBeforeCommitRollsBack`, `BR05_T08_ConfigurationSaveFailure`, `BR05_T19_MetadataDeleteFailureRollsBack` | PASS |
| BR05-T18 | Persisted selection restored | `BR05_T02_FailureBeforeCommitRollsBack`, `TBR05ExtraTests.BR05_CancellationAfterSaveRollsBack` | PASS |
| BR05-T19 | Generated configuration byte restoration | `BR05_T02_FailureBeforeCommitRollsBack`, `BR05_T08_ConfigurationSaveFailure`, `BR05_CancellationAfterSaveRollsBack` | PASS |
| BR05-T20 | Rollback failure reported | `BR05_T20_RollbackFailureReporting`, `BR05_T09_ConfigurationBackupFailure`, `BR05_T13_SelectionVerificationFailure`, `BR05_T46_ReportFormattingSanitized`, `TBR05R1RegressionTests.R1_R01_FirstTimePromotionRollbackRemovesNewTarget` | PASS |
| BR05-T21 | Valid snapshot restoration | `TBR05PackageRecoveryTests.BR05_T28_RestoreSnapshotSuccess` | PASS |
| BR05-T22 | Missing snapshot | `TBR05ExtraTests.BR05_SnapshotMissingRejected` | PASS |
| BR05-T23 | Incomplete snapshot | `TBR05ExtraTests.BR05_SnapshotIncompleteRejected` | PASS |
| BR05-T24 | Corrupt snapshot | `BR05_T29_RestoreTamperedSnapshotRejected`, `BR05_T30_RestoreMissingManifestRejected` | PASS |
| BR05-T25 | Destination absent | `TBR05ExtraTests.BR05_RestoreCreatesAbsentDestination` | PASS |
| BR05-T26 | Destination already exists | `BR05_T28_RestoreSnapshotSuccess` (existing content replaced) | PASS |
| BR05-T27 | Identical source and destination rejected | `TBR05ExtraTests.BR05_RestoreOverlapRejected` | PASS |
| BR05-T28 | Overlapping directories rejected | `TBR05ExtraTests.BR05_RestoreOverlapRejected`, `BR05_T27_RestorePathContainment` | PASS |
| BR05-T29 | Traversal rejection | `BR05_T27_RestorePathContainment`, `BR05_T31_SnapshotOverwriteRejected`, `TBR05R1RegressionTests.R1_R02_PackageNamesRejectTraversalAndStayContained` | PASS |
| BR05-T30 | Reparse-point containment | source check present; native junction/symlink run NQ-26 | PARTIAL |
| BR05-T31 | Mid-copy failure | verification/rename failures `BR05_T29_RestoreTamperedSnapshotRejected`, `BR05_T32_RestoreDestinationFailureLeavesJournalClean`, interrupted restore `TBR05R1RegressionTests.R1_R04_InterruptedSnapshotRestoreRestoresPreviousContent`; injected mid-copy fault NQ-26 | PARTIAL |
| BR05-T32 | Simulated disk-full failure | NQ-26 | DEFERRED |
| BR05-T33 | Locked destination | lock cleanup `BR05_T44_CleanupFailureRetainsJournal`; locked restore destination NQ-26 | PARTIAL |
| BR05-T34 | First rename failure | `BR05_T22_PromoteFailureAfterBackupRestores`, `BR05_T21_PromoteHappyPath`, `TBR05R1RegressionTests.R1_R01_FirstTimePromotionRollbackRemovesNewTarget` | PASS |
| BR05-T35 | Promotion rename failure | post-rename failure `BR05_T22_PromoteFailureAfterBackupRestores`; injected promotion rename fault NQ-26 | PARTIAL |
| BR05-T36 | Post-promotion validation failure | `BR05_T29_RestoreTamperedSnapshotRejected`; native package validation fault NQ-26 | PARTIAL |
| BR05-T37 | Previous destination restoration | `BR05_T22_PromoteFailureAfterBackupRestores`, `BR05_T25_RecoveryAfterPromotion` | PASS |
| BR05-T38 | Rollback rename failure | `BR05_T20_RollbackFailureReporting`; native filesystem rename fault NQ-26 | PARTIAL |
| BR05-T39 | Foreign directory preservation | `TBR05ExtraTests.BR05_ForeignBackupDirectoryPreserved` | PASS |
| BR05-T40 | Cleanup failure reporting | `BR05_T44_CleanupFailureRetainsJournal`, `BR05_T46_ReportFormattingSanitized` | PASS |
| BR05-T41 | Crash before staging | `BR05_T14_CancellationBeforeMutation`, `BR05_T18_MetadataWriteFailure`; process-kill simulation NQ-27 | PARTIAL |
| BR05-T42 | Crash during staging | staging failure `BR05_T07_StagedGenerationFailure`; process-kill simulation NQ-27 | PARTIAL |
| BR05-T43 | Crash after staging validation | `BR05_T15_CancellationAfterMutation` (fail-stop at `validated`, then recovery); process-kill simulation NQ-27 | PARTIAL |
| BR05-T44 | Crash after original destination rename | `BR05_T24_RecoveryAfterDestinationRename`, `TBR05R1RegressionTests.R1_R03_InterruptedPackagePromotionRestoresPreviousContent`, `TBR05R1RegressionTests.R1_R04_InterruptedSnapshotRestoreRestoresPreviousContent` | PASS |
| BR05-T45 | Crash after promotion | `BR05_T25_RecoveryAfterPromotion`, `BR05_T41_PhpSwitchRecoveryRestoresConfig`, `TBR05R1RegressionTests.R1_R03_InterruptedPackagePromotionRestoresPreviousContent` | PASS |
| BR05-T46 | Crash before final verification | `BR05_T42_PhpSwitchRecoveryMissingBackupFails`; process-kill simulation NQ-27 | PARTIAL |
| BR05-T47 | Crash after commit | `BR05_T03_CommittedInterruptionReportsCleanup`, `BR05_T43_CommittedJournalCleared`, `BR05_T35_NoJournalIsNoOp` | PASS |
| BR05-T48 | Crash during rollback | `BR05_T26_RecoveryMissingBackupFailsSafely`, `BR05_T42_PhpSwitchRecoveryMissingBackupFails`; process-kill NQ-27 | PARTIAL |
| BR05-T49 | Repeated recovery idempotency | `BR05_T45_RepeatedRecoveryIdempotent` | PASS |
| BR05-T50 | Malformed recovery metadata | `BR05_T36_MalformedJournalFailsSafely` | PASS |
| BR05-T51 | Unknown recovery format | `BR05_T37_UnsupportedVersionRejected` | PASS |
| BR05-T52 | Conflicting recovery state | `BR05_T39_ConflictingJournalRejected`, `BR05_T40_UnknownPhaseRejected`, `BR05_T38_InvalidJournalPathRejected` | PASS |
| BR05-T53 | Recovery precedes automatic startup | constructor ordering source-reviewed; interactive/startup UI run NQ-28 | PARTIAL |
| BR05-T54 | Concurrent operations rejected or serialized | `BR05_T47_MaintenanceGateExcludesServices`, `BR05_T48_GateOwnershipAndRelease`, `BR05_T34_RestoreRefusedWhileServicesRunning`, `TBR05ExtraTests.BR05_ConcurrentMaintenanceRejected` | PASS |
| BR05-T55 | Operation gate released after exception | `BR05_T48_GateOwnershipAndRelease`; exception path in runtime workers NQ-25/NQ-28 | PARTIAL |
| BR05-T56 | Foreign Apache instance preserved | BR04 ownership tests + `BR05_T10_ApacheStopFailure`; live foreign Apache NQ-19 | PARTIAL |
| BR05-T57 | User data directories preserved | `TBR05ExtraTests.BR05_UserDataPreservedDuringSwitch` | PASS |
| BR05-T58 | External project paths preserved | `BR05_UserDataPreservedDuringSwitch` (in-root projects); external-path native check NQ-28 | PARTIAL |
| BR05-T59 | Secret-free recovery metadata | `TBR05ExtraTests.BR05_RecoveryMetadataSecretFree`, `BR05_T46_ReportFormattingSanitized` | PASS |
| BR05-T60 | Primary and secondary errors retained | `BR05_T20_RollbackFailureReporting`, `BR05_T46_ReportFormattingSanitized` | PASS |

Summary: 43 PASS, 16 PARTIAL, 1 DEFERRED. The table maps every scenario either to registered tests or to an explicit native qualification requirement (NQ-25..NQ-29 plus preserved NQ-19/NQ-26). Internal test method labels `BR05_Txx` are sequential unit names and do not equal the scenario IDs above.

## BR05-R1 additional deterministic coverage

| BR05-R1 test | Purpose |
| --- | --- |
| `TBR05R1AtomicFileTests.R1_T01..R1_T15` | Atomic file write/replace safety: missing target via `MoveFileEx`, existing target via `ReplaceFile` only, flags/backup/attributes, access denied, sharing violation, concurrent conflict, backup-failure, staging cleanup, cleanup-failure reporting, no backup copy outside `ReplaceFile`, retry after failure (see `BR05-atomic-file-review.md`) |
| `TBR05R1AtomicFileTests.R1_P01_NativeApisAreTheProductionDefault` | Production collaborator defaults bind the native `ReplaceFile`, `MoveFileEx`, `FlushFileBuffers` |
| `TBR05R1RegressionTests.R1_R01_FirstTimePromotionRollbackRemovesNewTarget` | Rollback after a first-time promotion removes the newly promoted directory and restores configuration |
| `TBR05R1RegressionTests.R1_R02_PackageNamesRejectTraversalAndStayContained` | Package/snapshot names reject traversal and stay inside the updates directory |
| `TBR05R1RegressionTests.R1_R03_InterruptedPackagePromotionRestoresPreviousContent` | Journal `prepared` with previous directory moved aside and new content promoted: recovery restores previous content and retains the previous copy |
| `TBR05R1RegressionTests.R1_R04_InterruptedSnapshotRestoreRestoresPreviousContent` | Journal `prepared` with destination renamed aside: recovery restores previous content |

## Test evidence (final tree)

- Existing regression tests: 154.
- BR05 tests: 62 (48 numbered + 14 extra).
- BR05-R1 tests: 20 (15 atomic-file scenarios + 1 platform default + 4 regression).
- Combined: 236 found, 236 passed, 0 failed, 0 errored, 0 ignored, 0 leaked (exit 0).
- Five consecutive `tests/UniWampTests.exe` runs: 236/236 each, exit 0.
- Focused BR05/BR05-R1 coverage is included in the full suite (no separate filter run because the runner has no documented test-filter option).
- App build `src/build.bat`: 0 errors, 0 compiler warnings (17 hints); harness builds all exit 0; smoke passed; runner self-tests exit 1/1/2/3/0 as designed; `git diff --check` exit 0; manifest unchanged.
