# BR08 Distribution Integrity Audit

Date: 2026-12-22. Read-only inspection; the manifest was not regenerated or modified. No external update was
performed to validate `sourceUrl` references.

## Current manifest and generator behavior

`installer/GenerateDistributionManifest.ps1` writes `installer/distribution-manifest.json` with top-level
`schemaVersion 1`, `repository`, `releaseVersion`, an `app` block and a `components` array (18 entries, including
a `UniWamp` component that duplicates the app block). Every component has `SourcePath`, `TargetPath`,
`PrimaryArtifact`, `Sha256`, `Version`, `License` and `Required` semantics. Hashes are SHA-256 of one leaf
`PrimaryArtifact` file via `Get-Sha256Hash`; a directory-hash helper exists in the script but no component uses
it. The script skips a component when `-Required $false` and its path is absent; `Cmder` is the only optional
entry. It does not download or verify upstream archives; it hashes whatever exists locally and records
`sourceUrl` as a metadata string. It writes to a temp file and replaces the output only when content changes.

Component primary artifacts were compared against current workspace files in this audit:

- Manifest components: 18 total, 17 primary artifacts match, 1 mismatch (`UniWamp`, expected
  `f22895bd...e3d2e84`, observed `be124faf...fb9016b`).
- Manifest app block: same source `src\tmpbuild\bin\UniWamp.exe`, same expected hash, same mismatch; the
  separate current `src\UniWamp.exe` is `ba660c28...734f852` and is not the manifest source path.
- All 17 third-party component primary hashes match their current workspace files. That proves the local
  manifest is consistent with this workspace for those files, not that the upstream inputs are authentic or
  approved.

## Findings by required category

| Area | Finding | Evidence |
|---|---|---|
| Manifest hash coverage | One leaf file per component; directories and multi-file runtime payloads are not fully covered. `Composer` covers only `composer.phar`; `Apache`/`MariaDB`/`Git`/`Node`/`PHP` cover one exe each; `home\*`, `templates\*`, `scripts\*`, `bin\cmder\*`, `docs\*` are unhashed; `unpackedFiles` records filenames only. | `installer/GenerateDistributionManifest.ps1:8-42` (`Get-Sha256Hash`); manifest component entries |
| Version source duplication | Version literals are repeated in Common.issinc, generator script, AboutForm credit table and release notes with no single source of truth. | `installer/UniWamp.Common.issinc:3-4`; `installer/GenerateDistributionManifest.ps1:113,116,117` |
| Optional component handling | `-Required $false` silently omits missing components; `Cmder` path missing would remove it from manifest without failure; memcached has no component entry at all and is silently empty. | `installer/GenerateDistributionManifest.ps1:56-62,110-123`; `installer/UniWamp.Common.issinc:55,146` |
| Wildcard workspace leakage | Wildcard `[Files]` Sources pack any workspace content present at build time: MariaDB `data_backup`, local `my.ini`/`httpd.conf`/`WinSCP.ini`, Composer cache and `auth.json`/`config.json`, Cmder `scripts\*`. Ignored/untracked files can therefore enter a signed installer without any manifest hash. | `installer/UniWamp.Common.issinc:61-154`; workspace inspection |
| Archive/update signature verification | No download/signature verification exists in the installer build path; `sourceUrl` values are unverified metadata; the generator does not check upstream authenticity. | `installer/GenerateDistributionManifest.ps1:44-132`; `installer/UniWamp.Common.issinc:61-154` |
| Installer binary signing | No Authenticode signing step in build-installer.bat; release process defers signing to an external manual step; existing `installer/Output` binaries are all `NotSigned`. | `installer/build-installer.bat:1-63`; `docs/RELEASE_PROCESS.md:38-50` |
| VC++ redistributable integrity | `vc_redist.x64.exe` is embedded at compile time and extracted at setup time, but it is absent from the manifest, unversioned and has no license/component hash. | `installer/UniWamp.Common.issinc:62,166-258`; `installer/build-installer.bat:18,60-61` |
| Existing verification-script interaction | `tests/run-all.ps1:63-78` runs `GenerateDistributionManifest.ps1` and writes the tracked manifest on every test run; test execution can dirty the tracked manifest. | `tests/run-all.ps1:63-78`; `installer/GenerateDistributionManifest.ps1:5,123-132` |
| Error handling / partial output | Missing optional entries are silent; generator throws on missing required paths; `build-installer.bat` overwrites manifest unconditionally before ISCC; no transaction/rollback for partially built installers. | `installer/GenerateDistributionManifest.ps1:51-64`; `installer/build-installer.bat:10-63` |
| Untracked / ignored artifact ambiguity | `installer/Output/*.exe` and ignored runtime config/data are outside version control; existing output names do not match current README beta target; compiled binaries cannot be reproduced from tracked sources alone. | `installer/Output/` listing; `.gitignore`; `README.md:235-239` |
| Architecture consistency | Everything in `[Files]` is x64 except the Win32 UniWamp executable; installer declares `ArchitecturesAllowed=x86compatible x64compatible` and `ArchitecturesInstallIn64BitMode=x64compatible`, so a 32-bit-only host could install a payload containing 64-bit runtimes; VC++ runtime is x64 only. | `installer/UniWamp.Common.issinc:26-27,62,166-258`; `installer/build-installer.bat:27` |
| License compliance metadata | Manifest records license strings only; no license files, EULA page or notices are shipped in `[Files]`; redistribution terms of bundled tools are not verified. | manifest `license` fields; `installer/UniWamp.Common.issinc:61-154` |
| Testability / verification gaps | No installer build could be run (`ISCC.exe` absent); manifest hashes verify workspace files only; no clean-machine install/uninstall test evidence exists; tests cover generator behavior but not Inno compile semantics. | `BR08-toolchain.md`; `tests/run-all.ps1:63-78` |
| Rollback/recovery | No installer-level rollback or previous-version restore; Inno default uninstall removes installed files but `[InstallDelete]`/`[UninstallDelete]` are absent; user data under `{app}` is mixed with program files. | `installer/UniWamp.Common.issinc:7-34,39-59,166-258` |
| Central trust / allowlist model | No repository of approved components/versions or allowlist check in generator; any file at expected path is accepted and hashed; `Cmder` optional omission weakens completeness. | `installer/GenerateDistributionManifest.ps1:44-123`; manifest component list |

## Integrity summary

- Manifest presence and hash verification are workspace-consistency checks, not supply-chain provenance.
- Largest risks are wildcard workspace leakage into installer payloads, one-file hash coverage, unsigned
  installers, and version/name drift between README (`v0.2.0-beta`) and manifest/installer (`v0.2.0-alpha`).
- Recommendations are captured as D06, D07, D08, D09, D10 and D12 in `BR08-operator-decisions.md`; all remain
  proposals pending operator approval.
