# BR02 — Regression Test Matrix

All BR02 tests are in the existing unit `src/tests/Test.UniWamp.Security.pas`
(`TFreeFileSyncSafetyTests`, 37 tests: 27 from BR02 plus 10 added in BR02-R1; DUnitX total 62).
Tests use synthetic paths, a fake `FreeFileSync.exe` and a recording launcher subclass; no real
FreeFileSync, network connection or stored credential is used.

Status values: **PASS** = automated test passed in the final local run; **PARTIAL** = path
covered but a sub-case is manual/native; **OPEN** = not automated, tracked for manual/native
qualification (do not read as verified).

Final local evidence (BR02-R1, 2026-12-20): DUnitX build 0 errors; suite **62 found / 62 passed /
0 failed / 0 errored / 0 ignored**, exit 0, repeated five consecutive times with identical results.
Test integrity: `git diff` against the BR01-R2 baseline shows only the `uses` clause edit and
appended declarations/implementations in `Test.UniWamp.Security.pas`; all original tests and
assertions are unchanged. `[Test]` attributes across the 12 registered fixtures: 62 = 62 found.

| Case | Requirement | Status | Evidence |
| --- | --- | --- | --- |
| BR02-T01 | Dry run rejects execution | PASS | `TestDryRunExecuteRejectedWithoutLaunchOrFiles` |
| BR02-T02 | Mirror dry run launches nothing | PASS | Same common pre-flight rejection as T01; mirror policy pinned by `TestTwoWayAndMirrorPolicyInGuiAndBatch` |
| BR02-T03 | Update dry run launches nothing | PASS | Same common rejection as T01 (`TestDryRunByDefaultProfileRequiresExplicitRealRun` uses default update profile) |
| BR02-T04 | Two-way dry run launches nothing | PASS | Same common rejection as T01; two-way policy pinned by `TestTwoWayAndMirrorPolicyInGuiAndBatch` |
| BR02-T05 | Direct service dry-run rejection | PASS | `TestDryRunExecuteRejectedWithoutLaunchOrFiles`, `TestDryRunVHostSyncRejected`, `TestDryRunRejectionDoesNotMutateConfig`, `TestDryRunMessageIsExplicit` |
| BR02-T06 | Rejected dry run creates no batch | PASS | `TestDryRunExecuteRejectedWithoutLaunchOrFiles`, `TestDryRunPreviewDoesNotLaunchOrCreateBatch` |
| BR02-T07 | Confirmed local sync invokes fake once | PASS | `TestConfirmedLocalSyncLaunchesFakeExactlyOnce` |
| BR02-T08 | Cancelled confirmation invokes nothing | PARTIAL | `TestCancelledConfirmationSequenceLeavesNoExecutableJobOrHistory` mirrors the UI sequence (credential-free preview, then no execution call) and asserts zero launcher calls, zero `.ffs_batch`, no `sync-history.log`; the VCL `MessageDlg` click itself is manual/native (NQ-11) |
| BR02-T09 | FTPS execution rejected | PASS | `TestFtpsErrorIsExplicitAndNoFallbackArtifact` |
| BR02-T10 | FTPS serialization rejected | PASS | `TestFtpsGuiSerializationRejected`, `TestFtpsBatchSerializationRejected` |
| BR02-T11 | FTPS profile remains unchanged | PASS | `TestFtpsProfileRoundTripUnchanged` (saved/loaded protocol stays `ftps`) |
| BR02-T12 | No FTPS-to-FTP fallback | PASS | `TestFtpsErrorIsExplicitAndNoFallbackArtifact` (no output artifact, message explicit) |
| BR02-T13 | Unknown protocol rejected | PASS | `TestUnknownProtocolRejected` |
| BR02-T14 | Explicit FTP selection retained | PASS | `TestExplicitFtpSelectionRetainedWithoutCredentials`, `TestFtpUrlEncodingForUserAndPath` |
| BR02-T15 | SFTP fingerprint preserved or rejected | PASS | `TestSftpRejectedWithHostKeyExplanation` (fail-closed rejection; fingerprinted settings are not dropped silently) |
| BR02-T16 | SFTP key settings preserved or rejected | PASS | `TestSftpRejectedWithHostKeyExplanation` sets private-key path and fingerprint; rejects with explanation and no artifact |
| BR02-T17 | Preview excludes plaintext password | PASS | `TestGeneratedFilesContainNoCredentialCanary` (password canary absent from GUI and batch), `TestDryRunPreviewDoesNotLaunchOrCreateBatch` |
| BR02-T18 | Preview excludes encoded password | PASS | Same generated-file canary test plus `TestResultMessagesAndArtifactsContainNoCanaryRawOrBase64` (raw and Base64 canaries absent from GUI/batch); `TestExplicitFtpSelectionRetainedWithoutCredentials` |
| BR02-T19 | Preview excludes pass64 | PASS | `TestGeneratedFilesContainNoCredentialCanary` asserts no `pass64` in GUI or batch |
| BR02-T20 | History contains no credential canary | PARTIAL | `TestResultMessagesAndArtifactsContainNoCanaryRawOrBase64` checks raw and Base64 canaries are absent from every service result message (success, failure, timeout output, launch exception) and every file under the test root; `TMainForm.AppendSyncHistory` re-inspected: writes names, run kind, status and `RedactSensitiveText(MessageText)` only. Live UI history file remains NQ-12 |
| BR02-T21 | Exceptions contain no credential canary | PASS | `TestExceptionMessagesContainNoCredentialCanary` |
| BR02-T22 | Process arguments contain no password | PASS | `TestUniqueExecutionPathsAndTimeoutCleanup` asserts recorded batch argument contains no canary; launcher receives only the batch path |
| BR02-T23 | Unnecessary credential read prevented | PASS | `TestGeneratedFilesContainNoCredentialCanary` with credentials populated in the job spec; `BuildCredentials` populates no password/key passphrase (source inspection) |
| BR02-T24 | Legacy job handling is nondestructive | PASS | `TestLegacyArtifactCountAndWarning`, `TestLegacyGuidSuffixDetectionRequiresHexGuid`, `TestInterruptedExecutionOrphanIsPreservedAndNewRunRecovers` (count, warning, legacy content untouched, GUID-named file not counted) |
| BR02-T25 | Unique execution paths | PASS | `TestUniqueExecutionPathsAndTimeoutCleanup` (two runs use different batch paths) |
| BR02-T26 | Concurrent job independence | PARTIAL | `TestOverlappingJobsUseIndependentFilesAndCleanup` creates overlapping execution lifetimes with a nested controlled fake launcher: distinct batch paths, outer job survives inner cleanup, inner job removed first, no residue; real multi-window/process concurrency remains NQ-10 |
| BR02-T27 | Protected creation or fail-closed refusal | PASS | `TestExclusiveCreationRefusesOverwrite` (`CREATE_NEW` refuses existing target, content untouched) |
| BR02-T28 | Successful completion cleanup | PASS | `TestConfirmedLocalSyncLaunchesFakeExactlyOnce`, `TestUniqueExecutionPathsAndTimeoutCleanup` |
| BR02-T29 | Launch failure cleanup | PASS | `TestLaunchFailureStillCleansUpBatchFile`, `TestLaunchExceptionStillCleansUpBatchFile` (launcher raises: failure reported, batch removed, no residue) |
| BR02-T30 | Cancellation handling | PARTIAL | Mid-run cancellation is deliberately not implemented: `ISyncService` exposes no cancel hook (source inspection). Pre-launch cancellation sequence is covered by `TestCancelledConfirmationSequenceLeavesNoExecutableJobOrHistory`; exception and timeout cleanup covered by `TestLaunchExceptionStillCleansUpBatchFile` and T31; interactive/native cancellation is NQ-10 |
| BR02-T31 | Timeout handling | PARTIAL | `TestUniqueExecutionPathsAndTimeoutCleanup` feeds a timeout output through the fake launcher, checks failure message and cleanup; real ProcessManager timeout is NQ-10 |
| BR02-T32 | Interrupted execution recovery | PARTIAL | `TestInterruptedExecutionOrphanIsPreservedAndNewRunRecovers` leaves an orphaned GUID batch (as from a killed process) and a legacy artifact: new run uses a fresh path, orphan content untouched, legacy warning reported, only own file removed; hard-kill of a live process remains NQ-10 |
| BR02-T33 | Foreign file preservation | PASS | `TestCleanupRemovesOnlyOwnBatchFile` (pre-existing/foreign file remains; own batch removed), `TestInterruptedExecutionOrphanIsPreservedAndNewRunRecovers` |
| BR02-T34 | XML ampersand round trip | PASS | `TestXmlEscapingAndNoDoubleEscaping` (`&amp;`), `TestXmlWithQuotesAndApostrophesParsesSemantically` (strict test-local XML parse of GUI/batch), external PowerShell `[xml]` parse of generated files |
| BR02-T35 | XML quotation handling | PARTIAL | `TestXmlWithQuotesAndApostrophesParsesSemantically` generates paths/excludes containing `"`, `'`, `&`, `<`, `>` and confirms the parsed element text equals the original after entity decoding (no double escaping); an MSXML 6 COM parse test crashed in `oleaut32.dll` in this sandbox and was removed; native parser/FreeFileSync acceptance remains NQ-13 |
| BR02-T36 | Unicode path round trip | PASS | Gujarati and Hindi text in excludes preserved; external `[xml]` parse of generated files; full non-ASCII path test native NQ-13 |
| BR02-T37 | Gujarati and Hindi path handling | PASS | `TestXmlEscapingAndNoDoubleEscaping` asserts both scripts survive XML generation |
| BR02-T38 | Space-containing paths | PASS | `TestFtpUrlEncodingForUserAndPath` (spaces in user/path percent-encoded); local path with spaces in `TestXmlEscapingAndNoDoubleEscaping` |
| BR02-T39 | No double escaping | PASS | `TestXmlEscapingAndNoDoubleEscaping`, `TestXmlWithQuotesAndApostrophesParsesSemantically` (decoded values equal originals exactly once) |
| BR02-T40 | Malformed settings rejected | PASS | `TestFtpHostAndPortValidationRejectsInjectedValues` (hosts with `/`, `?`, `@`, space, `#`; ports -1 and 70000; port 0 omits port), `TestUnknownProtocolRejected`, `TestSftpRejectedWithHostKeyExplanation` |

## Notes on deliberately disabled features

- Dry run is intentionally disabled (fail-closed): the tests assert rejection, no launch, no batch,
  no config mutation and explicit message — they do not claim dry-run preview equivalence.
- FTPS/SFTP support is intentionally deferred (fail-closed): tests assert explicit rejection, no
  downgrade and no credential-bearing artifact.
- Mid-run cancellation is deliberately not implemented: no cancel API exists; the pre-launch
  cancellation sequence is tested, and real interactive cancellation remains NQ-10.
- Tests do not assert that unsupported lifecycle scenarios work merely because credential-bearing
  execution is disabled; T08, T20, T26, T30, T31, T32 and T35 are PARTIAL above and the native
  qualification items remain open.

## Legacy artifact detection limitations

`CountLegacyCredentialJobFiles` scans only `tmp\ffs` for `*.ffs_gui` and `*.ffs_batch`. A file is
treated as current (not legacy) only when its basename ends in a 36-character hexadecimal GUID,
braced or unbraced (for example `run-<profile>-{GUID}.ffs_batch`); checks require dashes at
positions 9, 14, 19 and 24 and hexadecimal digits elsewhere. Files written to other directories,
other extensions, or legacy basenames that accidentally end in a GUID-shaped string are not
detected. Detection only reports and never deletes or opens legacy files.

## R1 source-review fixes with covering tests

- FTP host/port validation (`BuildRemoteUrl`): `TestFtpHostAndPortValidationRejectsInjectedValues`.
- Strict GUID-suffix legacy detection: `TestLegacyGuidSuffixDetectionRequiresHexGuid`.
- Profile-name sanitization in generated job/log file names: `TestProfileNameCannotEscapeJobDirectory`.
- vHost sync no longer mutates configured sync profiles: `TestVHostSyncPreservesUserProfiles`.
- Launcher exception cleanup: `TestLaunchExceptionStillCleansUpBatchFile`.
