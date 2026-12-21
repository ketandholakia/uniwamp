# BR05-R1 — Atomic File Safety Review

Unit under review: `src/Core/Core.UniWamp.AtomicFile.pas`.
Related: `docs/beta-review/BR05-atomic-file-review.md` is referenced from `BR05-R1-exit-review.md`, `BR05.md`, `BR05-exit-review.md` and `NATIVE-QUALIFICATION.md` (NQ-29, NQ-30).

## 1. Original BR05 change and why it existed

BR05 added an unconditional fallback inside `AtomicWriteTextFile`:

```
ReplaceFile(Target, Source, Backup, REPLACEFILE_WRITE_THROUGH)
  -> on any failure: CopyFile(Target, Backup, overwrite=True)   // return value ignored
  -> MoveFileEx(Source, Target, MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH)
```

The BR05 exit review recorded the reason: the development sandbox denies `ReplaceFile` with
Win32 error 5 (`ERROR_ACCESS_DENIED`). The fallback kept the BR05 DUnitX suite green in that
sandbox, but it changed production filesystem behaviour to satisfy an environment limitation.

## 2. Why the fallback is unsafe

| Property | `ReplaceFile` | `MoveFileEx(REPLACE_EXISTING)` |
| --- | --- | --- |
| Destination security descriptor (DACL) | Preserved on the replaced file | Discarded; the source file's security becomes the destination's |
| Destination owner | Preserved | Discarded |
| Destination attributes (hidden, system, archive, read-only handling) | Preserved | Discarded |
| Alternate data streams and existing file identity | Preserved | Discarded |
| Backup file | Written atomically by the OS as part of replacement | Not produced by `MoveFileEx`; BR05 used a separate, non-atomic `CopyFile` whose result was ignored |
| Failure behaviour | Destination untouched, original error returned | Deletes/replaces destination by rename; a denied `ReplaceFile` was retried with different semantics |
| Error reporting | Original `ReplaceFile` error | `MoveFileEx` error could mask the original `ReplaceFile` error |

The fallback was unconditional: it ran for every failure reason (access denied, sharing
violation, read-only destination, concurrent replacement conflict), not only for the sandbox's
error 5. For protected configuration files and credentials it could silently replace a
restricted file with a weaker one, and it could destroy the destination without a verified
backup. `CopyFile`'s ignored return value meant a failed backup still proceeded to overwrite the
destination.

## 3. Final policy (implemented)

`AtomicReplaceFile` in `src/Core/Core.UniWamp.AtomicFile.pas`:

1. **Existing destination**: `ReplaceFile(Target, Source, Backup, REPLACEFILE_WRITE_THROUGH, nil, nil)`
   only. Any failure (access denied, sharing violation, read-only destination, concurrent
   replacement conflict, backup failure) leaves the destination intact, deletes only the
   temporary staging file, and raises `EAtomicFileError` with the original Win32 error code
   and text (`Win32 error <n>`). There is no `MoveFileEx` fallback and no delete-before-replace.
2. **Missing destination**: `MoveFileEx(Source, Target, MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH)`
   creates the destination from the temporary file. Here the source is the only file and no
   destination properties can be lost.
3. **Temporary write**: the temporary file is created exclusively, written, flushed and
   `FlushFileBuffers`-checked; a failure removes the temporary file and propagates the original
   write/flush error. The destination is untouched.
4. **Backup**: only the backup path argument handed to `ReplaceFile`; no copy is created by
   application code. A failed `ReplaceFile` produces no backup and no unencrypted copy of
   credentials or configuration. Callers that write credentials (for example the protected
   MariaDB credential file) pass no backup name.
5. **Cleanup failure**: if deleting the temporary staging file also fails after a failed
   replacement, the original Win32 error is still the raised `ErrorCode`; the message adds
   `temporary file cleanup failed for "<path>": ...` and the staging file remains visible.

## 4. Injectable collaborators (deterministic verification)

`Core.UniWamp.AtomicFile` exposes platform collaborator variables with native defaults bound
in `initialization` via `ResetAtomicFilePlatformToDefaults`:

- `AtomicFileReplaceFileFn` (default `@ReplaceFile`)
- `AtomicFileMoveFileExFn` (default `@MoveFileEx`)
- `AtomicFileFlushFileBuffersFn` (default `@FlushFileBuffers`)
- `AtomicFileWriteTextAndFlushFn` (default exclusive write + `FlushFileBuffers`)

`AtomicFilePlatformUsesNativeApis` reports whether the three OS bindings equal the native APIs.
Production code never selects an implementation from the environment; only tests replace the
collaborators and restore them in `TearDown`.

The DUnitX test harness (`initialization` of `Test.UniWamp.PhpVersionChange.pas`) installs
`R1EmulatedReplaceFile`, a deterministic collaborator with `ReplaceFile`-equivalent semantics
(backup copy, destination attribute preservation, replacement, source consumption, error codes),
because the development sandbox denies the native `ReplaceFile`. This harness-only emulation
does not exist in the shipped application and does not reintroduce the fallback. Native
`ReplaceFile` and security descriptor behaviour remain a native qualification item (NQ-29,
NQ-30).

## 5. BR05-R1 deterministic tests

All tests are in `src/tests/Test.UniWamp.PhpVersionChange.pas`, fixture
`TBR05R1AtomicFileTests`. Every test uses the injectable collaborators and a disposable
temporary root; no test depends on sandbox `ReplaceFile` access.

| ID | Test method | Scenario |
| --- | --- | --- |
| T01 | `R1_T01_WriteCreatesTargetWithExactContent` | Missing destination is created through `MoveFileEx`; exact content |
| T02 | `R1_T02_WriteOverwritesExistingTarget` | Existing destination goes through `ReplaceFile`; no move over target |
| T03 | `R1_T03_WriteCreatesMissingDirectories` | Missing parent directories are created |
| T04 | `R1_T04_WriteLeavesNoTemporaryFiles` | Success leaves no temporary staging files |
| T05 | `R1_T05_FlushFailureKeepsTargetAbsentAndRemovesTemp` | Flush failure raises the OS error, target absent, temp removed |
| T06 | `R1_T06_ReplacePreservesTargetAttributes` | `ReplaceFile` path preserves destination attributes |
| T07 | `R1_T07_MissingTargetCreatedThroughMoveFileEx` | Missing destination uses `MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH` |
| T08 | `R1_T08_ReplaceUsesReplaceFileForExistingTarget` | Existing destination: one `ReplaceFile` call, zero `MoveFileEx` calls, `REPLACEFILE_WRITE_THROUGH`, backup path passed |
| T09 | `R1_T09_AccessDeniedPreservesOriginalTargetAndError` | `ERROR_ACCESS_DENIED` (5) preserved, destination intact, no fallback, temp cleaned |
| T10 | `R1_T10_SharingViolationPreservesTarget` | `ERROR_SHARING_VIOLATION` (32) preserved, destination intact |
| T11 | `R1_T11_ConcurrentConflictPreservesTargetAndError` | `ERROR_UNABLE_TO_MOVE_REPLACEMENT` (1176) preserved, no backup produced |
| T12 | `R1_T12_ReplacementFailureCleansStagingAndKeepsTarget` | `ERROR_UNABLE_TO_REMOVE_REPLACED` (1175): staging cleaned, target intact |
| T13 | `R1_T13_CleanupFailureReportedWithoutLosingOriginalError` | Undeletable staging: cleanup failure reported, original error code preserved, staging visible |
| T14 | `R1_T14_BackupWrittenOnlyByReplaceFile` | Backup appears only through `ReplaceFile`; failure produces no backup copy |
| T15 | `R1_T15_RetryAfterFailedReplacementRecovers` | After a failed replacement (target intact, no temp), retry succeeds |
| P01 | `R1_P01_NativeApisAreTheProductionDefault` | Production defaults bind the native `ReplaceFile`, `MoveFileEx` and `FlushFileBuffers` |

## 6. Remaining native qualification

- **NQ-29 (updated)** — native `ReplaceFile` success path, backup creation and error codes on a
  normal Windows host. The fallback no longer exists.
- **NQ-30 (new)** — actual Windows security descriptor, owner, attributes, alternate data
  streams and file identity preservation on `ReplaceFile`, including protected configuration and
  credential files; deterministic fakes cannot qualify OS security descriptors.
