# BR08-E — Installer compilation, payload comparison (NQ-57) and upgrade/downgrade safeguards

Status date: 2026-12-23. Base HEAD: `a75e8f51ddd2ca923cb3bc1d85097cdcd9044e87` (branch `main`, verified; parent `465f7d5783bba34c598e784fcfe4c8f1dfdc6c17` = BR08-D). All BR08-E changes are **uncommitted for operator review**.

Verdict: **BR08-E SOURCE COMPLETE — COMPILED PAYLOAD QUALIFIED (PRODUCTION RELEASE BLOCKED ON BR08/23)**

## Toolchain discovery (read-only)

| Tool | Status | Detail |
|---|---|---|
| ISCC.exe (Inno Setup 6 compiler) | **PRESENT** | `C:\Users\ketan\AppData\Local\Programs\Inno Setup 6\ISCC.exe`, **Inno Setup 6.7.3** (per-user install, registry-confirmed). Previously unavailable on this host (BR08-B recorded compilation deferred); it is now present, so live compilation and a genuine NQ-57 comparison were executed. Not installed by this work. |
| innounp.exe / innoextract.exe | ABSENT | Raw-exe extraction is unavailable; installation is prohibited by boundaries. NQ-57 evidence therefore uses the **compiler-issued manifest** (below) instead of extraction; raw-exe extraction comparison remains an optional future re-verification. |

## Delivered

| Area | Result |
|---|---|
| .iss upgrade safeguards | `UniWamp.Common.issinc` gains: `GetInstalledDisplayVersion` (reads the shared-AppId Inno uninstall key `...{B1E4A0B5-...}_is1\DisplayVersion`, HKLM64 then HKCU64, read-only), `ParseUniWampVersion`/`TryParseInteger`/`CompareUniWampVersions` (semver triple + pre-release rule: stable beats equal-numbered prerelease; lexical prerelease tie-break), and the `IsDowngradeOverExistingInstall` gate wired into `PrepareToInstall` after the profile-transition gate. Downgrades abort with an actionable message (non-zero setup exit in /SILENT//VERYSILENT); same-version repair and forward upgrades proceed; unparsable installed versions never block. Inno-Pascal constraints solved empirically (`PosEx`, `TryStrToInt`, `Val` unavailable → manual second-dot search and digit parser) |
| Uninstall preservation | Template payload line now carries `uninsneveruninstall` (user-modified templates survive uninstall) alongside `onlyifdoesntexist` (never overwritten on upgrade); still **no** `[InstallDelete]`/`[UninstallDelete]` sections exist — asserted by the suite; all user-state directories keep `uninsneveruninstall` |
| Compile manifest (NQ-57 input) | `[Setup] OutputManifestFile=compile-manifest.txt` — ISCC 6.7.3 emits a TSV of every compiled payload file with per-file SHA-256 and original size; compiler-issued, no unpacker required |
| Compiler wrapper | `scripts/Invoke-UniWampInstallerCompile.ps1`: deterministic ISCC discovery (explicit `-IsccPath` = authoritative — a missing explicit path exits 2 without fallback; then `UNIWAMP_ISCC_PATH`, per-user/machine Program Files, PATH), Development/SyntheticTest compilation into an isolated temp dir with atomic move-to-staged on exit 0, Release independently refused (exit 2, BR08/23), native ShouldProcess (`-WhatIf`: resolves ISCC, prints the exact planned command line, zero writes/invocations; inert `-Force`) |
| Orchestrator integration | `Invoke-UniWampRelease.ps1 -CompileInstallers` invokes the wrapper at the BR08-E boundary for Development/SyntheticTest (exit 2 tolerated and recorded when ISCC is unavailable; 1/3 stop). Release mode never compiles and remains blocked exit 2 on BR08/23 |
| NQ-57 comparator | `scripts/Compare-UniWampInstallerPayload.ps1`: expected payload manifest vs compile-manifest TSV or extracted-dir input; exact repo-relative key match plus longest-suffix matching (root-location independent); detects missing/extra/size/digest mismatches and retired-component (Memcached) plus sensitive leakage (private keys, conf/config certs, `.env`, credentials, DB data, recovery artifacts, test binaries); exit 0 only on exact match, 1 mismatch, 2 input unavailable, 3 invalid schema |

## Live compilation and genuine NQ-57 result

- Real compile (Development/staged, PHP82, ISCC 6.7.3, lzma2/ultra64 solid,
  ~5 min): **`UniWamp-0.2.0-beta-PHP82-x64.exe` compiled successfully**
  (~106 MB) into an isolated temp/staged directory — never a production
  artifact, never overwriting tracked files.
- First comparator run found **7 findings = real drift**, both classes fixed:
  1. `.iss`-vs-manifest drift: cmder's payload line excluded only `config\*`,
     so vendored `.gitignore`/`.github`/`.gitattributes` files were compiled
     into the installer while the payload policy excludes git metadata →
     `Excludes: "config\*,.git*,.git\*,.github\*"` added.
  2. Stale expected manifest (generated before BR08-E script additions) →
     regenerated from the current tree.
- Final comparator run: **`matched=3118/3118, findings=0, exit 0`** — the
  compiled installer payload exactly matches the expected manifest (per-file
  SHA-256 + size, compiler-issued).
- Suite proof: `verify-br08-installer-compile.ps1` **T13 executes the live
  compile + comparison every run** (exit 0 recorded; suite runtime ~7 min
  because of lzma2/ultra64).

## Consolidated verification (final working tree)

| Check | Exit | Result |
|---|---|---|
| PowerShell syntax (5 E-phase scripts) | 0 | 0 errors; all files ASCII-clean (PS 5.1 ANSI-read safety) |
| BR08-E suite `verify-br08-installer-compile.ps1` | 0 | 15/15 |
| BR08-D suite | 0 | 13/13 |
| BR08-C3 suite | 0 | 30/30 |
| BR08-C2 suite | 0 | 40/40 |
| BR08-C1 dependency suite | 0 | 43/43 |
| BR08-B installer verifier | 0 | 30/30 |
| BR08-B negative controls | 0 | 43/43 |
| `build-installer.bat validate` | 0 | 30/30 (with the modified `.issinc`) |
| Release `-WhatIf` / non-WhatIf eligibility | 2 / 2 | real blockers surfaced; no release artifacts |
| `git diff --check` | 0 | clean |
| Tracked manifest SHA-256 | — | `f0261925cd3f7091df1478d4dc9a7f931aa041005c2bdc59a7687c892e90c16d` unchanged |

DUnitX 361/361 retained (no Delphi input touched).

See `BR08-E-compilation-pipeline.md`, `BR08-E-upgrade-safeguards.md`,
`BR08-E-test-matrix.md`, `BR08-E-exit-review.md`.
