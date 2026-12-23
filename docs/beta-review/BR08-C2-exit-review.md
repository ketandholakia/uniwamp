# BR08-C2 — Exit review

Status date: 2026-12-23. Base HEAD: `f0a5e93c6480fddc369bedde86d4b067847e3c01`.
All changes uncommitted for operator review.

Verdict: **BR08-C2 SOURCE COMPLETE — PRODUCTION RELEASE GENERATION BLOCKED AS EXPECTED**

## What was delivered

- Three versioned schemas (`build-artifacts`, `payload-manifest`,
  `distribution-manifest`, all `schemaVersion 1.0`) under
  `installer/integrity/`.
- Shared library + three generators + `VerifyChain` re-verification command.
- 40-case synthetic isolated regression suite, 40/40 exit 0 on the final tree.
- Real-repo development observation chain staged under
  `installer/integrity/staging/` (untracked, operator-reviewable).
- Six C2 documents; `register.md` updated; BR08/23 kept OPEN.

## Goals vs delivery

| Requirement | Status |
|---|---|
| Four separated integrity records | Done (C1 inventory reused unchanged as record 1) |
| Development / SyntheticTest / Release modes | Done; Release blocked exit 2 under pending approvals |
| Deterministic output | Done (T04/T05/T06; no timestamps; ordinal ordering; UTF-8 no BOM) |
| Bind downstream to exact upstream content | Done; drift invalidates (T15, T32–T35) |
| Payload safety classes + rejection rules | Done (T19–T27); policy calibrated against the real tree |
| Single-PHP profile isolation / Full selection / Memcached retired | Done (T16–T18) |
| Tracked manifest byte-identical | Done; SHA `f0261925…90c16d` before and after |
| Exit-code semantics 0/1/2/3 preserved | Done (T40) |
| Documentation | Done |

## Defects found and fixed during this phase

1. **Protected-path guard anchored to the caller's root** — the first T39
   implementation allowed a fixture-root run to write the real tracked
   manifest (the suite overwrote it once). Recovery: `git restore` + SHA
   re-verified `f0261925…90c16d`. Fix: protection anchors to the repository
   hosting the library, independent of any caller-supplied root. This incident
   is recorded verbatim per conventions; the guard is now covered by T39.
2. **Windows PowerShell 5.1 pipeline trap** — piping `List[object]` containing
   `OrderedDictionary` elements (even `@($list)`) throws
   `ArgumentException: Argument types do not match`. Fixed with manual
   `IEnumerator` enumeration + `Array.Sort` over sequence-suffixed ordinal
   composite keys (`Sort-ManifestRecords`); record dictionaries never enter a
   pipeline.
3. **Leading-separator relative paths** — `Substring(root.Length)` produced
   `\installer/...` which failed safe-path checks, silently emptying
   `upstreamBindings` and `finalArtifact.relativePath` (VerifyChain verified
   nothing). Fixed with `Get-ManifestRelativeUnderRoot` (separator-terminated
   root comparison; also prevents sibling-prefix root confusion).
4. **Dotted property paths** — `payloadMapping.sourcePath` reads returned null
   until `Get-ManifestProperty` learned segment walking.
5. **Over-broad safety exclusions** — first real-tree run excluded legitimate
   payload: MariaDB `share/*.sql` (schema bootstrap scripts, `*.sql` rule),
   password-hashing plugins/headers (`caching_sha2_password.dll`,
   `password.h`; `*password*` rule) and Lite XL's shipped `data/colors/*`
   (bare `data` segment rule). Policy recalibrated: those rules removed;
   `data/*` remains authoritatively excluded by the MariaDB mapping itself.
   Exclusions went 1877 → 1575 with zero false positives sampled; the
   rationale is documented inline in the policy function.
6. **`{tmp}` target stage** — `vcpp-redistributable-x64` maps to
   `{tmp}/vc_redist.x64.exe` (bootstrapper). Added `targetStage` `app|tmp`
   plus `sourceRelativePath` so temp-stage payload is hashed and verifiable
   without pretending it installs under `{app}`.
7. **Default root resolution** — default `-RootPath` climbed one directory too
   far; corrected to the repository root.

## Intentional behavior decisions

- Pendings never write in SyntheticTest/Release; Development writes staged
  diagnostics but never overwrites an existing record (T38).
- Release-mode pendings are stricter than the C1 register counts
  (PHP82: 52 vs C1's 34; Full: 70 vs C1's 46): the C2 gate additionally pends
  missing expected hashes/versions/license/provenance for every applicable
  component. The C1 register remains the authoritative approval model;
  BR08-C2 does not change any approval state and both models block release
  (exit 2).
- The legacy tracked manifest is not regenerated; compatibility strategy is
  documented in `BR08-C2-manifest-schemas.md`.

## Limitations and deferred items

- No actual Inno Setup compilation, installation, upgrade, uninstall or
  signing occurred (BR08-E / BR09 / NQ register).
- Compiled-installer content comparison is BR08-E; record 3 is derived
  payload, not extracted archive content.
- `ISCC.exe` availability not re-checked (not needed in C2; no software
  installed per rules).
- Reparse-point handling: files are rejected; PS 5.1 directory-junction
  traversal semantics remain a native-qualification consideration (none
  present in the current tree).
- JSON Schema documents are draft-07 but validation is the hand-written
  structural gate (repo-consistent with C1); full schema-engine validation
  can be added in BR08-C3 negative controls.

## BR08-C3 eligibility

Ready from the C2 side: the pipeline, modes, bindings and negative-control
suite exist and pass. C3 (integrity integration, negative controls,
qualification, checkpoint) can proceed without further C2 work. Release
generation remains blocked until the operator completes BR08-C1 approvals
(BR08/23 OPEN) and actual installer compilation exists (BR08-E).

## Final git state (verification moment)

- Branch `main` at `f0a5e93`; BR08-C2 files present as **untracked new files**
  (`installer/integrity/*.schema.json` ×3 new, `installer/integrity/staging/`
  ×3 diagnostic records, `scripts/UniWamp.Manifest.Common.ps1`,
  `scripts/New-UniWamp*.ps1` ×3, `scripts/verify-br08-manifests.ps1`,
  `docs/beta-review/BR08-C2*.md` ×6).
- Tracked files: no modifications (`git status --short` on
  `installer/distribution-manifest.json`, `installer/integrity/dependencies*.json`
  is empty; `git diff --check` exit 0).
- Pre-existing untracked files and directories preserved untouched.
