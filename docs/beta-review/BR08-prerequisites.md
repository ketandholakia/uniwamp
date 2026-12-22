# BR08 Prerequisites

Date: 2026-12-22. Branch: `main`. BR07 checkpoint parent: `29de07044e32e18f4bd5178945712f7dbaa27020`;
the BR07-D checkpoint is the local commit recorded by `git log -1 --format=%H -- docs/beta-review/BR07-D-checkpoint.md`.

## Baseline assumptions for BR08

- BR07 (BR07-A/B/C/D) is source-qualified and committed locally; no BR07 change is left uncommitted
  in the repository source, tests or documentation.
- The working tree may still contain untracked or build-generated files documented in
  `BR07-D-checkpoint.md`; they are not part of the BR07 checkpoint and must not be committed by BR08.
- Verification baseline on the BR07 checkpoint: application build 0 errors / 36 warnings, DUnitX
  361/361, dashboard verifier 15/15 across php74/php82..php85, portability matrix 140/140 with 7/7
  negative controls, runner self-tests 1/1/2/3/0 and zero-match 3, harness builds and smoke exit 0,
  catalog 41 items / 41 unique / 2 disabled, distribution manifest unchanged, `git diff --check`
  exit 0.

## Existing installer wrappers

All wrappers include `installer/UniWamp.Common.issinc` and set `InstallerProfileName`:

| Wrapper | `InstallerProfileName` | Effective PHP payload | Compiled by `build-installer.bat` |
| --- | --- | --- | --- |
| `UniWamp.iss` | `Standard` | Php85 (Standard maps to Php85) | No |
| `UniWamp.Standard.iss` | `Standard` | Php85 | No |
| `UniWamp.Minimum.iss` | `Minimum` | Php82 (Minimum maps to Php82) | No |
| `UniWamp.Php82.iss` | `Php82` | php82 | Yes |
| `UniWamp.Php83.iss` | `Php83` | php83 | Yes |
| `UniWamp.Php84.iss` | `Php84` | php84 | Yes |
| `UniWamp.Php85.iss` | `Php85` | php85 | Yes |
| `UniWamp.Full.iss` | `Full` | php82, php83, php84, php85 | Yes |

- `UniWamp.iss` and `UniWamp.Standard.iss` are byte-identical duplicate Standard wrappers
  (BR08/22); `build-installer.bat` compiles neither Standard nor Minimum.
- `build-installer.bat` requires the Delphi `rsvars.bat` environment, Inno Setup 6 `ISCC.exe`,
  and `installer/redist/vc_redist.x64.exe`; it regenerates the manifest and then compiles the
  Php82, Php83, Php84, Php85 and Full wrappers.

## Current application version identity

- `installer/UniWamp.Common.issinc`: `MyAppVersion "0.2.0.0"`, `MyAppDisplayVersion "v0.2.0-alpha"`,
  `OutputBaseFilename=UniWamp-{#InstallerProfileName}-Setup-{#MyAppDisplayVersion}`.
- `installer/GenerateDistributionManifest.ps1` and `installer/distribution-manifest.json`:
  `releaseVersion "v0.2.0-alpha"`, app `version "0.2.0.0"`, `displayVersion "v0.2.0-alpha"`.
- `installer/Output/` contains existing `v0.1.0-alpha` and `v0.2.0-alpha` installers.

## Existing release naming inconsistencies

- `README.md` states the current release target is `v0.2.0-beta` (lines 3 and 11) and lists
  `UniWamp-Php82..Php85-Setup-v0.2.0-beta.exe` and `UniWamp-Full-Setup-v0.2.0-beta.exe`
  (lines 235-239), while the installer version definitions and generated manifest remain
  `v0.2.0-alpha` (BR08/25).
- `docs/releases/` contains both `v0.2.0-alpha.md` and `v0.2.0-beta.md`; the beta notes describe
  `v0.2.0-beta` while the build scripts do not emit that display version.
- Deferred to BR08; do not rewrite installer version constants or README naming in BR07.

## PHP profile support

- Installer profiles bundle PHP 8.2, 8.3, 8.4 and 8.5 only; `Full` bundles all four and each
  `Php8x` profile bundles that single runtime.
- `runtime/php/php74` exists in the workspace and the dashboard is compatible with PHP 7.4, but no
  installer wrapper or profile bundles PHP 7.4.
- Application defaults select `php85` (`docs/testing/BETA_SUPPORT_MATRIX.md`).

## Installation path restrictions

- Inno Setup uses `DefaultDirName={userdocs}\UniWamp` with `PrivilegesRequired=admin`.
- The portable root can contain spaces, Unicode characters and special characters such as
  parentheses or `&`; Windows-invalid characters (`" < > | ? *`, control characters) and paths
  ending in a space or period are rejected before generation.
- Non-ASCII roots rely on the relative `-c` PHP CLI path (see restrictions below).

## VC++ runtime prerequisites

- `installer/UniWamp.Common.issinc` bundles `redist\vc_redist.x64.exe` with `dontcopy`; setup
  checks for the Apache Visual C++ 2015-2022 (x64) runtime and otherwise extracts and runs the
  redistributable with `/install /quiet /norestart`, handling restart codes 3010/1641 and manual
  repair guidance.
- No licence text for the bundled redistributable or PuTTY binaries is included in the installer
  payload (BR08/23).
- The bundled Apache is Apache 2.4.68 Win64 (Apache Lounge VS18).

## Manifest requirements

- `installer/GenerateDistributionManifest.ps1` writes `installer/distribution-manifest.json`
  (`schemaVersion 1`) with repository, `releaseVersion`, the `app` block (name, version,
  displayVersion, source/target paths, sha256) and `components` entries carrying name, version,
  sourceUrl, license, sourcePath, targetPath, primaryArtifact, sha256 and optional required flag.
- The manifest is regenerated by `build-installer.bat` before Inno Setup compiles; the committed
  manifest must be restored and reported unchanged if qualification regenerates it.

## Inno Setup availability

- `build-installer.bat` locates Inno Setup 6 at `%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe`,
  `%ProgramFiles%\Inno Setup 6\ISCC.exe`, or via `where ISCC.exe`.
- Checked on this workspace machine on 2026-12-22: `ISCC.exe` is not present in either Program
  Files location or on `PATH`, so installer compilation was not run for BR07 or BR08 preparation.

## Deferred native qualification carried into BR08

`NQ-36`..`NQ-45` in `docs/beta-review/NATIVE-QUALIFICATION.md` remain open and release-blocking:

- `NQ-36` actual Apache startup with generated configuration
- `NQ-37` disposable Windows hosts integration and standard-user access-denied behavior
- `NQ-38` native vhost certificate creation and rollback
- `NQ-39` real Apache restart recovery
- `NQ-40` actual MariaDB startup with Unicode paths
- `NQ-41` Apache `PHPIniDir` configuration selection
- `NQ-42` PHP CLI configuration from different working directories
- `NQ-43` generated environment script behavior
- `NQ-44` dashboard behavior under actual Apache
- `NQ-45` VCL visual acceptance

## Known restrictions to carry forward

- The bundled Windows PHP CLI converts `PHPRC` and absolute `-c` paths through the ANSI code page;
  non-ASCII roots rely on a verified relative `-c` path in `Core.UniWamp.ScriptEngine.pas` and fail
  with an actionable error when no ASCII-safe relative path exists.
- `site/` documentation output is generated and git-ignored; `mkdocs` is not installed in this
  workspace, so documentation changes are made in `docs/` only.
- BR07 remains local (not pushed, not tagged).
