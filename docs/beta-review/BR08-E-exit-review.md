# BR08-E — Exit review

Status date: 2026-12-23. Base HEAD: `a75e8f51ddd2ca923cb3bc1d85097cdcd9044e87`.

Verdict: **BR08-E SOURCE COMPLETE — COMPILED PAYLOAD QUALIFIED (PRODUCTION RELEASE BLOCKED ON BR08/23)**

## What BR08-E changed

- `installer/UniWamp.Common.issinc` (tracked, modified): installed-version
  detection (`GetInstalledDisplayVersion`, shared-AppId uninstall key), semver
  parser (`ParseUniWampVersion` + `TryParseInteger`), `CompareUniWampVersions`,
  `IsDowngradeOverExistingInstall` gate wired into `PrepareToInstall`, template
  `uninsneveruninstall` flag, `[Setup] OutputManifestFile=compile-manifest.txt`.
- `scripts/Invoke-UniWampInstallerCompile.ps1` (new): compiler wrapper with
  authoritative `-IsccPath`, deterministic discovery, atomic staging,
  ShouldProcess, mode separation.
- `scripts/Compare-UniWampInstallerPayload.ps1` (new): NQ-57 comparator
  (compile-manifest and extracted-dir input modes).
- `scripts/Invoke-UniWampRelease.ps1` (tracked, modified): `-CompileInstallers`
  boundary wiring (exit 2 tolerated/recorded; 1/3 stop; Release never compiles).
- `scripts/verify-br08-installer-compile.ps1` (new): T01–T15 suite.
- 5 `BR08-E*.md` documents; `register.md`, `NATIVE-QUALIFICATION.md` updates.

## Toolchain discovery

ISCC.exe **6.7.3 present** (`%LOCALAPPDATA%\Programs\Inno Setup 6`, registry
confirmed) — previously unavailable, which had deferred BR08-B compilation.
innounp.exe / innoextract.exe **absent** (not installed, per boundaries).

## Real compilation and NQ-57 (the headline result)

A real PHP82 installer was compiled (`Development/staged`, ~5 min, 106 MB,
compiler exit 0) using the modified source, and the compiler-issued manifest
was compared against the staged expected payload manifest:

1. First run: **7 findings — genuine drift caught**:
   - `.iss`-vs-manifest drift: cmder vendored `.gitignore`/`.github`/`.gitattributes`
     were compiled into the installer (payload policy excludes git metadata).
     Fixed: cmder `Excludes` extended with `.git*,.git\*,.github\*`.
   - Stale expected manifest (predated BR08-E script additions). Fixed:
     regenerated.
2. Second run: **exit 0 — matched=3118/3118, zero findings** — the compiled
   installer payload exactly matches the expected manifest, including the
   `{tmp}`-stage VC++ redist and all policy/mapping exclusions.

The evidence is compiler-issued (ISCC's own `OutputManifestFile` with per-file
SHA-256 + size from the actual compiled payload). Raw-exe extraction
(innounp/innoextract) is unavailable and prohibited to install; it is recorded
in `NATIVE-QUALIFICATION.md` as an optional re-verification layer.

## Inno-Pascal constraints solved during implementation

Inno's Pascal Script lacks `PosEx`, `TryStrToInt` and `Val` — discovered by
actual compilation and replaced with a manual second-dot search loop and a
digit-by-digit parser. Every fix was verified by a real recompile; the final
compile succeeds, which also proves the new `[Code]` safeguards compile.

## Defects found and fixed during BR08-E

1. `PosEx`/`TryStrToInt`/`Val` unavailable in Inno Pascal Script (compile
   failures) — replaced; final compile clean.
2. First comparator run exposed real `.iss`-vs-manifest drift (cmder git
   metadata) — fixed in the installer source (this is NQ-57 working as
   designed).
3. Stale staged expected manifest after BR08-E script additions — chain
   regenerated; T13 now compiles after the regeneration in the documented flow.
4. Em dash inside a double-quoted suite string broke PowerShell 5.1 parsing
   (BOM-less file read as CP-1252; 0x94 byte = double quote) — file is now
   ASCII-clean; lesson recorded (PS 5.1 ANSI-read hazard for non-ASCII in
   `.ps1` without BOM).
5. Comparator needed shape-aware property access (pwsh7 `-AsHashtable`
   compatibility) and suffix matching independent of repo location.
6. Explicit `-IsccPath` made authoritative so an absent explicit compiler
   exits 2 instead of silently falling back (required for honest absence
   gating).

## Consolidated verification

See `BR08-E.md` for the full table: BR08-E 15/15, BR08-D 13/13, BR08-C3 30/30,
BR08-C2 40/40, BR08-C1 43/43, BR08-B 30/30 + controls 43/43,
`build-installer.bat validate` 30/30, Release `-WhatIf`/eligibility exit 2,
`git diff --check` exit 0, tracked manifest `f0261925…90c16d` unchanged,
DUnitX 361/361 retained.

## Remaining native qualification

- NQ-57: qualified via compiler-issued manifest on a real ISCC 6.7.3
  compilation; raw-exe extraction re-verification optional (innounp/innoextract
  absent, installation prohibited).
- NQ-46..NQ-55: actual installation, upgrade, downgrade-abort presentation,
  uninstall execution on a real machine remain BR09 native qualification; the
  downgrade-abort logic now exists in source and compiles.
- NQ-56 unchanged (symlinks residual).
- Production release generation stays blocked on BR08/23 (23 PENDING
  approvals) — the orchestrator compiles staged non-release installers only.

## Final Git state (verification moment)

- `main` at `a75e8f5`; BR08-E touches for review:
  - **modified tracked**: `installer/UniWamp.Common.issinc`,
    `scripts/Invoke-UniWampRelease.ps1`;
  - **new untracked**: `scripts/Invoke-UniWampInstallerCompile.ps1`,
    `scripts/Compare-UniWampInstallerPayload.ps1`,
    `scripts/verify-br08-installer-compile.ps1`, 5 × `docs/beta-review/BR08-E*.md`;
  - plus the still-uncommitted BR08-D-era register/NQ updates were committed
    with 465f7d5/a75e8f5 — the E-phase register/NQ updates are new
    modifications.
- `installer/distribution-manifest.json` byte-identical; `git diff --check`
  exit 0.
- Checkpoint commit `35e24470b6b475933ca98fca525f9586f76f272c` (parent
  `a75e8f51ddd2ca923cb3bc1d85097cdcd9044e87`, 12 files changed, 1595
  insertions, 9 deletions; `git diff --cached --check` exit 0 before commit),
  recorded in `register.md` by follow-up commit
  `docs(br08-e): record local checkpoint SHA`. Not pushed, not tagged.
- Operator spot-checks before commit: (1) comparator matching tightened to
  exact anchored paths (suffix fallback removed) with negative test T15
  proving a same-named file compiled into the wrong directory fails exit 1;
  (2) pre-release ordering contract documented explicitly in
  `BR08-E-upgrade-safeguards.md` (deterministic case-insensitive lexical
  comparison, stable > prerelease; the `0.2.0-rc.1` vs `0.2.0-beta` example
  blocks as a downgrade in the installed-rc.1 direction and upgrades in the
  installed-beta direction).
