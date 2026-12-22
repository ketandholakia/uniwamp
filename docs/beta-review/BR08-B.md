# BR08-B — Installer Standardization and Payload Correctness

Date: 2026-12-22. Branch: `main`.
BR08-A checkpoint (pre-existing local commit, not pushed):
`5965732d4fc5e74c3c69b689c9235986870b9dae`
BR08-B local checkpoint (not pushed): `5496f8dfa989ee52e927320c7f19e186742130b2`
(`docs(br08-a): checkpoint approved installer audit and decisions`).
BR08-B changes form a separate local checkpoint commit on `main` for operator review; nothing was pushed, tagged, signed, or published.

**Verdict: BR08-B SOURCE COMPLETE — INSTALLER COMPILATION DEFERRED.**

Source-level verification, wrapper simulation, negative controls, build-wrapper
validation mode and the DUnitX baseline pass. Inno Setup (`ISCC.exe`) is not
installed on this machine, so no installer was compiled, no compiled payload
was inspected and no native installation was executed.

## Approved decisions implemented

| Decision | Implementation |
|---|---|
| D01 `0.2.0-beta` identity | `installer/UniWamp.Version.issinc` is the single source: semantic `0.2.0-beta`, display `v0.2.0-beta`, numeric `0.2.0.0`. Setup metadata and manifest generator read it; the tracked manifest was not regenerated. |
| D02 PHP82/PHP83/PHP84/PHP85/Full | Five active wrappers select exactly one payload each; single-PHP profiles stage only their PHP runtime; Full stages all four. |
| D03 retire Generic/Minimum/Standard | `UniWamp.iss`, `UniWamp.Minimum.iss` and `UniWamp.Standard.iss` now fail with an explicit retirement `#error` and contain no payload. No legacy selector macro is accepted. |
| D04 shared installation identity | Shared `AppId={{B1E4A0B5-4D8E-4D2A-8D1B-9D7D2A77F3C1}` and `DefaultDirName={userdocs}\UniWamp` preserved for every profile. No side-by-side installations. |
| D05 Windows x64 | `ArchitecturesAllowed=x64compatible` and `ArchitecturesInstallIn64BitMode=x64compatible`. The Delphi application remains Win32 x86-compatible (`<Platform>Win32</Platform>` in `src/UniWamp.dproj`); payload utility bitness is not forced to x64. |
| D06 PHP 7.4 | No PHP 7.4 profile or payload. Imported PHP 7.4 directories are not installer targets and are not deleted. |
| D07 VC++ runtime | Existing `redist\vc_redist.x64.exe` payload and prerequisite handling retained. |
| D08 elevation | `PrivilegesRequired=admin` preserved for the retained prerequisite handling; non-writable/unsafe roots are rejected before payload mutation. |
| D09 integrity | Tracked `installer/distribution-manifest.json` was not regenerated or modified. BR08-C remains the owner of the independent approved-input inventory. |
| D10/D11 signing/publication | No signing, tagging, publishing, uploading or pushing. Build script has no network or release side effects. |
| D12 user data | Protected directories are marked `uninsneveruninstall`; no `[UninstallDelete]` or recursive deletion exists; mutable configuration and local data/config paths are excluded from wildcard payloads. |

## Source changes

- `installer/UniWamp.Version.issinc` (new): authoritative `UniWampSemanticVersion`,
  `UniWampDisplayVersion`, `UniWampNumericVersion`.
- `installer/UniWamp.Php82.iss`, `UniWamp.Php83.iss`, `UniWamp.Php84.iss`,
  `UniWamp.Php85.iss`, `UniWamp.Full.iss`: each defines only
  `InstallerProfileName` and includes `UniWamp.Common.issinc`.
- `installer/UniWamp.iss`, `UniWamp.Minimum.iss`, `UniWamp.Standard.iss`:
  retired with explicit `#error` diagnostics.
- `installer/UniWamp.Common.issinc`:
  - fail-closed profile selection (`#ifndef` missing-selection error, conflict
    detection for retired selector macros, unknown-profile error);
  - five payload selections with explicit PHP, web-tool and Full-only tool
    sources;
  - shared identity, x64 policy, output name
    `UniWamp-{#UniWampSemanticVersion}-{#InstallerProfileName}-x64`,
    `CloseApplications=no`, `AppMutex=UniWamp_SingleInstance_Mutex`;
  - payload exclusions for local mutable configuration/data (`mariadb` data,
    backup data, `my.ini`; `apache` `httpd.conf`; `cmder` `config\*`;
    `composer` `cache\*`, `auth.json`, `config.json`; `winscp` `WinSCP.ini`,
    `winscp.rnd`, `temp\*`);
  - `templates\*` installed with `onlyifdoesntexist`;
  - `[Registry]` writes install profile/version identity under
    `HKLM64\Software\UniWamp`;
  - `[Dirs]` marks user/data directories `uninsneveruninstall`;
  - `[Code]` validates installation path syntax, local fixed drive, writable
    ancestor, previous-profile transition, pending recovery journal
    (`config\recovery\active-operation.json`), owned-service identity markers
    and locked runtime files; it never terminates processes or deletes user
    state.
- `installer/build-installer.bat`: explicit profile argument
  (`PHP82|PHP83|PHP84|PHP85|Full|all|validate`), usage/unsupported errors exit
  2, `validate` runs the profile verifier without ISCC/Delphi/redist, compiler
  discovery via `UNIWAMP_ISCC`, `ISCC`, Program Files and PATH, actionable
  missing-compiler diagnostic exit 1, native compiler exit-code propagation,
  explicit five-wrapper compilation, optional app rebuild unless
  `UNIWAMP_SKIP_APP_BUILD=1`, no manifest regeneration and no signing/pushing.
- `installer/GenerateDistributionManifest.ps1`: `Get-UniWampReleaseIdentity`
  reads `UniWamp.Version.issinc` and validates the numeric and display values;
  the script was not run.
- `scripts/verify-br08-installer-profiles.ps1` (new): ISPP-subset simulator,
  static source checks BR08B-T01..T30, build-script runtime checks for missing
  compiler and compiler-failure propagation, manifest-unchanged check, and
  `-NegativeControls` synthetic fixture mutations.
- Documentation: this file, `BR08-B-profile-matrix.md`,
  `BR08-B-upgrade-policy.md`, `BR08-B-test-matrix.md`,
  `BR08-B-exit-review.md`; README, `docs/installation.md`,
  `docs/RELEASE_PROCESS.md`, `register.md`, `NATIVE-QUALIFICATION.md` (`NQ-46`..`NQ-55`).

## Explicitly unchanged or deferred

- `installer/distribution-manifest.json` is byte-identical to HEAD; its
  identity remains `v0.2.0-alpha` until BR08-C.
- Historical tags, release notes and `installer/Output` artifacts are
  untouched.
- No production Delphi source, version resource or build input changed.
- No Inno Setup compilation or native installer execution occurred (`NQ-46`..
  `NQ-55`).

See `BR08-B-test-matrix.md` for commands and real results and
`BR08-B-exit-review.md` for the exit review and required report.
