# BR08 Release Identity Audit

Date: 2026-12-22. Audit only; no version constant, manifest, release note, tag, or installer output was changed.

## Version references found

Machine-readable mapping: `docs/beta-review/inventory/BR08-version-references.csv`.

| Location | Observed value / definition | Consistent with alpha baseline? |
|---|---|---|
| `installer/UniWamp.Common.issinc:3-4` | `MyAppVersion "0.2.0.0"`, `MyAppDisplayVersion "v0.2.0-alpha"` | Yes for installer identity |
| `installer/UniWamp.Common.issinc:10-11,20,32-34` | `AppVersion={#MyAppDisplayVersion}` (`v0.2.0-alpha`), `AppVerName=UniWamp v0.2.0-alpha`, `VersionInfoVersion=0.2.0.0`, `OutputBaseFilename=UniWamp-{#InstallerProfileName}-Setup-{#MyAppDisplayVersion}` | Yes |
| `src/UniWamp.dproj:61,67,97` | `VerInfo_Keys` set `FileVersion=0.2.0.0`, `ProductVersion=0.2.0.0` (numeric Windows resource only; no display channel or ProductName value in these keys) | Numeric consistent; no pre-release channel in exe |
| `src/Ui/Ui.UniWamp.AboutForm.pas` | Hard-coded credit list gives runtime versions (Apache 2.4.68, Composer 2.10.2, Git 2.55.0.windows.2, Lite XL release-3.2.14-0-g8d604353a, Mailpit 1.30.4, MariaDB 11.8.8.0, Node 22.23.1, PHP 8.2.32-8.5.8, Redis 8.8.0, WP-CLI 2.12.0); no product display-version string | Credit/version table only, not authoritative release identity |
| `installer/GenerateDistributionManifest.ps1:110-121` | Literal values `releaseVersion = 'v0.2.0-alpha'`, `version = '0.2.0.0'`, `displayVersion = 'v0.2.0-alpha'` embedded into manifest | Yes (alpha) |
| `installer/distribution-manifest.json` | `releaseVersion: v0.2.0-alpha`; app `version: 0.2.0.0`, `displayVersion: v0.2.0-alpha`; component `UniWamp` version `v0.2.0-alpha` | Yes (alpha) |
| `installer/Output/` | `v0.1.0-alpha` (Php82-85 + Full) and `v0.2.0-alpha` (Php82-85 only; Full v0.2.0-alpha exe absent) | Historical alpha-labeled binaries; untracked/ignored |
| `git tag` | `v0.1.0-alpha` (`d9ec199...`), `v0.2.0-alpha` (`bcbc0f9...`); no `v0.2.0-beta` tag | alpha tags only |
| `README.md:3,11,235-239` | `Current release target: v0.2.0-beta`; `Target version: v0.2.0-beta`; lists `UniWamp-Php82..Php85-Setup-v0.2.0-beta.exe` and `UniWamp-Full-Setup-v0.2.0-beta.exe`; profile scope at 241-246 matches five built profiles | Contradicts alpha build constants, manifest, existing Output names and tags |
| `docs/releases/v0.2.0-beta.md` | Release notes for `v0.2.0-beta` | Planned/beta content, not backed by a tag/installer |
| `docs/releases/v0.2.0-alpha.md` | Release notes for `v0.2.0-alpha` | Exists but absent from `mkdocs.yml` nav |
| `docs/releases/v0.1.0-alpha.md` | Release notes for `v0.1.0-alpha` | Present |
| `mkdocs.yml` nav | Release notes list `v0.1.0-alpha` and `v0.2.0-beta`; omits `v0.2.0-alpha` | Documentation site mismatch |
| `scripts/bootstrap-beta-release.ps1` / `create-beta-issues.ps1` | Issue titles include beta release tasks (`BETA-*`), no version/tag generation; no artifact naming code | No release version automation |
| `.github/workflows/windows-build.yml`, `docs-site.yml` | No artifact/version naming; tests and docs only | No CI artifact naming to reconcile |
| `docs/testing/BETA_SUPPORT_MATRIX.md`, `docs/installation.md` | Support/baseline docs target Windows 10/11 x64, Delphi 12.4; no explicit binary product version string beyond beta target context | Context, not a single source |

## Findings

1. The original reported mismatch is still present and is broader than one line: installer constants, the
   manifest generator, the committed manifest, the existing `installer/Output` names and local Git tags are
   all `v0.2.0-alpha` / `v0.1.0-alpha`; `README.md:3,11,235-239` targets `v0.2.0-beta` and lists beta artifact
   names, and `docs/releases/v0.2.0-beta.md` exists; `mkdocs.yml:54-55` links beta while omitting the alpha
   release-note page. (`README.md` itself does not contain an alpha display-version claim in the audited
   version lines; the inconsistency is README beta target versus alpha installer/manifest/tag surfaces.)
2. `v0.2.0-beta` has no Git tag, no installer output and no manifest identity; it is a proposed next candidate,
   not an existing release identity.
3. Numeric `0.2.0.0` appears consistently in Delphi resource, Inno `MyAppVersion`/`VersionInfoVersion`, and
   manifest app version; the inconsistency is the pre-release display designation and documentation/tag
   surfaces.
4. The current workspace binary hash does not match the committed manifest's app hash
   (`expected f228...`, `observed be124...` after a build); version identity and artifact identity must be
   updated/revalidated together when BR08-B/C changes are made.
5. `release-notes`/`mkdocs` navigation is manually duplicated; there is no generator or validation test that
   fails when the surfaces disagree.
6. `README.md` references `v0.2.0-beta` artifacts for five profiles (`Php82`..`Php85`, `Full`), which
   matches the five profiles built by `build-installer.bat` (not Standard/Minimum).

## Recommendation (proposal pending operator approval)

Adopt one authoritative source for the next candidate `v0.2.0-beta` (D01), with a generator/checker producing:

- semantic product version `0.2.0-beta` (or equivalent documented semver mapping),
- numeric Windows file version `0.2.0.0`,
- installer display/version `v0.2.0-beta`,
- Git tag `v0.2.0-beta` created only at release,
- artifact base name `UniWamp-<Profile>-Setup-v0.2.0-beta`,
- distribution manifest `releaseVersion`/display version from the same source,
- README release target, corresponding release note and `mkdocs.yml` nav.

No version value is changed in BR08-A; this remains a proposal for operator approval. Implementation belongs in
BR08-B/C and must not publish or tag automatically.
