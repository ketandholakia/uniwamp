# BR08-C2 — Integrity bindings and invalidation model

## Binding construction

Every downstream record embeds `upstreamBindings`: an array of
`{ role, relativePath, sha256 }` where `sha256` is the SHA-256 of the exact
upstream document bytes at generation time.

| Record | Binds |
|---|---|
| Build artifact inventory | dependency inventory document |
| Payload manifest | dependency inventory document + build artifact inventory document |
| Distribution manifest | dependency inventory + build artifact inventory + payload manifest documents |

Per-file payload entries additionally carry `sha256` of each payload file and
`sourceRelativePath` of the repository source; build-inventory artifacts are
re-hashed at payload generation (content drift since the build inventory is
an error — T09), and the application entry binds the build inventory record.

## Invalidation rules (exit 1, integrity failure)

`VerifyChain` recomputes, in order:

1. **Upstream document drift** — any bound upstream file changed since
   generation (T32 payload, T33 dependency, T34 build inventory).
2. **Payload entry drift** — every payload entry digest re-verified against
   the recorded source file; altered dependency content (T15) is caught here
   even though upstream documents are unchanged.
3. **Final artifact drift** — recorded digest vs actual bytes. Any
   post-record modification, including signing, invalidates the record
   (T31, T35).
4. **Release approval re-check** — Release records re-run the approval gate
   against the bound dependency inventory; approval regression is exit 2.

Missing upstream files are a prerequisite class (exit 2); digest mismatches
are integrity failures (exit 1) and are never masked by pending approvals.

## Consequence guarantee

Changing any upstream inventory or payload file invalidates every downstream
verification until records are regenerated through the mode-consistent
pipeline. There is no path to a passing VerifyChain after substituting an
inventory: the substituted document's SHA differs from the recorded binding.

## Signing order (documented; signing not authorized)

1. Compile installer (BR08-E).
2. Generate Release-mode distribution record over the final bytes
   (`signingStatus: "unsigned"`, digest recorded).
3. If signing is later authorized, sign the artifact; the signature changes
   the bytes, so the pre-signing record becomes invalid by design.
4. The post-signing record must be regenerated with an explicit signing
   status extension (new schemaVersion) — this phase deliberately provides
   no unsigned→signed mutation path.

## SHA-256 usage

Only platform primitives: `Get-FileHash -Algorithm SHA256` for files and
`[System.Security.Cryptography.SHA256]` for the established
`directory-tree-sha256` method (identical construction to
`installer/GenerateDistributionManifest.ps1`: sorted `relative<TAB>sha256`
lines, LF-joined, UTF-8, SHA-256 over the text). No custom cryptography.

## Determinism

- Stable property ordering: records built as ordered dictionaries in fixed order.
- Stable file ordering: ordinal (`StringComparer::Ordinal`) sort on normalized
  forward-slash relative paths; secondary keys for exclusion records; sequence
  suffix makes the total order deterministic (`Sort-ManifestRecords`).
- Explicit UTF-8 without BOM (`UTF8Encoding($false)`).
- Locale-independent serialization (integers, lowercase hex digests).
- Working-directory independent (all paths anchored to `-RootPath`; T06).
- No timestamps anywhere in records; repeated generation is byte-identical (T04).
