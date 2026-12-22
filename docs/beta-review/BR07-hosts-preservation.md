# BR07 Hosts Preservation

`Core.UniWamp.HostsFileService` owns all edits to the Windows hosts file. It edits only the
UniWamp managed block (`# BEGIN UniWamp Managed Hosts` / `# END UniWamp Managed Hosts`) on raw
bytes; every byte outside that range is copied verbatim.

## Guarantees (verified by BR07-T16..T35)

- Existing unmanaged entries, comments, blank lines, leading/trailing whitespace and duplicate
  external hostnames are preserved byte-for-byte (`T16`, `T17`, `T34`).
- The original file encoding bytes are retained. UTF-8 BOM is preserved (`T21`); UTF-16 LE/BE
  files are rejected with an actionable error before any write or backup (`T22`, `T23`).
- CRLF, LF and mixed line endings are preserved outside the block (`T18`, `T19`, `T24`);
  the generated block uses the file's first EOL. Missing final newline state is preserved (`T20`).
- Marker-like text inside comments is not treated as a region marker (`T25`).
- Missing, duplicate, nested or reversed markers are rejected before write or backup (`T26`..`T30`).
- An identical result is a no-op and does not rewrite the file (`T31`).
- Access denial and backup failure leave the original untouched and return the existing status
  contract (`T32`, `T33`).
- The file is re-read immediately before replacement; an external edit returns a conflict and
  writes nothing (`T35`).
- Replacement uses a flushed temporary file in the target directory plus the BR05
  `AtomicReplaceFile` policy. `UNIWAMP_HOSTS_FILE` remains the test override (`HostsFileService.pas`).

## Deferred

Writing the real Windows hosts file requires Administrator privileges and is not exercised by
the test suite (`NQ-37`). Fixtures use `UNIWAMP_HOSTS_FILE` and injected hooks
(`BeforeReplaceVerify`, `WriteOverride`).
