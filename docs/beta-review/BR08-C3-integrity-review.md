# BR08-C3 — Integrity review (implementation, containment, chain)

## C2 implementation review findings and corrections

Every C2 file was re-reviewed against its documented contract. Genuine defects found and fixed in C3:

1. **`@()` array-subexpression operator on `List[object]` throws** — on this host's
   Windows PowerShell 5.1.26100 (FullLanguage mode), `@($list)` — and even
   `foreach ($x in @($list))` — throws `ArgumentException: Argument types do not
   match` for any `List[object]`, regardless of element type; direct iteration of
   the List works. The new input-output overlap guard hit this first; the rule is
   now: collections are iterated directly, `@()` is only applied to arrays,
   pipelines and scalars. (Previously documented dictionary-related behavior in
   C2 belongs to the same family.)
2. **Un-captured `Test-ManifestModeCompatibility` returns** leaked `True` onto the
   child process stdout at three call sites; all call sites now capture with `$null =`.
3. **VerifyChain resolved build-inventory payload entries to nonexistent repo-root
   paths** (`UniWamp.exe` instead of `src/tmpbuild/bin/UniWamp.exe`); it now
   resolves entries without `sourceRelativePath` through the bound build artifact
   inventory by component id.
4. **Structural validation integrated into VerifyChain**: the record and the bound
   payload document are validated against the authoritative schemas by the
   repository-owned validator; validation failure is an integrity error (exit 1)
   and a validator coverage gap is exit 3.

## Filesystem containment results (C3 suite T15–T17 plus hardening)

| Vector | Behavior |
|---|---|
| Relative path normalization | backslash→slash, ordinal, deterministic (`Test-ManifestSafeRelativePath`) |
| Root containment | `Get-ManifestRelativeUnderRoot` separator-terminates the root before comparison — lexical prefix alone cannot establish containment (a sibling `t06x` never matches root `t06`) |
| Sibling-prefix collisions | covered by the same separator-terminated comparison |
| Directory traversal | `..` segments rejected (exit 1); C3 T17 |
| Absolute paths | drive/UNC/leading-slash rejected; C2 T22 |
| Drive-relative paths | `X:` prefix rejected |
| UNC paths | `//` and `\\` prefixes rejected |
| Alternate data streams | `:` anywhere in a segment rejected (covers `file.txt:stream`) |
| Reserved device filenames | CON, PRN, AUX, NUL, COM1–9, LPT1–9 rejected with or without an extension (new in C3) |
| Trailing dots and spaces | per-segment trailing `.`/whitespace rejected (Windows strips them; new in C3) |
| Case-insensitive collisions | destination owners map keyed case-insensitively per target stage (C2 T20) |
| Directory junctions | **natively exercised on this host**: junctions created unprivileged inside mapped sources are rejected with `reparse-point directory rejected` and their subtree is never enumerated (C3 T15, T16) |
| Symbolic links | same reparse-point rejection path applies to any reparse-point file/directory; admin-gated symlink creation itself was not exercised (residual, recorded as NQ-56) |
| Reparse points in parent directories | junction-as-parent case covered by the subtree skip (C3 T16: `jparent/inner.txt` never enters the payload) |
| Input-output directory overlap | new guard refuses an `-OutputPath` that resolves inside any mapped payload source directory or file (exit 3; C3 T23) |

## Chain verification (C3 suite T01–T12, T14, T26–T30)

`VerifyChain` now enforces, in order: structural conformance of the record
(repository-owned validator) → mandatory binding presence (all three roles for a
distribution record; a missing, null or empty binding collection is an integrity
error, never a pass) → null-entry rejection → upstream document drift (recomputed
SHA-256 against every bound file) → record↔payload identity cross-checks
(installer profile, semantic version, source revision, architecture) → per-entry
digest re-verification of every payload file against the repository source
(build-inventory entries resolved via the bound build inventory) → final artifact
digest → Release-record approval re-check.

Substitution matrix proven: profile swap, version swap, source-revision swap,
architecture swap, stale build inventory, stale payload inventory, altered
dependency content, altered/replaced final artifact — every case exits 1.
Authoritative inventory substitution (Release with a fixture inventory path)
exits 3 with `substitution rejected`.

Hash values are never trusted between records alone: every binding and every
payload entry digest is recomputed from the actual referenced files at
verification time.

## Mode separation results (C3 suite T11–T13)

- Release refuses any non-authoritative root (exit 3).
- Release refuses a dependency inventory path that is not the authoritative
  `installer/integrity/dependencies.json` (exit 3).
- Release requires every upstream path (build inventory, payload manifest, final
  artifact, output) to resolve inside the authoritative repository (exit 3).
- Synthetic approved fixtures cannot authorize production output: a full synthetic
  chain presented to Release is refused before any record is written.
- Relabeling is impossible through parameters: mode is recorded at generation
  time inside each record and cross-checked (a relabeled Development record fails
  the payload↔distribution identity cross-check and, on production, the
  mode-consistency gate adds pendings — observed in the real Release
  distribution run: 54 pendings include the two upstream mode mismatches).
- Production eligibility requires technical approvals, redistribution approvals,
  independently established expected hashes, complete required dependencies,
  actual artifact bytes and consistent upstream bindings — enforced by
  `Test-ManifestApprovalState` (Release) plus the binding/cross-check gates.
