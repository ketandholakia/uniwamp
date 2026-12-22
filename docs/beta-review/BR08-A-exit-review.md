# BR08-A Exit Review

Date: 2026-12-22. Audit, architecture, and planning checkpoint. The original BR08-A audit changed no
production source, installer source, manifest, version constant, CI workflow, release script, or binary and
compiled/ran no installer. The operator accepted BR08-A on 2026-12-22; D01–D12 are recorded as approved in
`docs/beta-review/BR08-operator-decisions.md`, and these exact 13 BR08-A documentation/inventory files form the
local documentation checkpoint. Nothing was pushed and no GitHub mutation or external publish was attempted.

## Final verdict

**BR08-A PLANNING COMPLETE — OPERATOR ACCEPTED — DOCUMENTATION CHECKPOINT COMMITTED**

All required evidence is inventoried and mapped. D01–D12 were approved by the operator for the BR08-A
checkpoint and BR08-B; BR08-B implementation proceeds in a separate uncommitted change set.

## 1. Verified BR07 checkpoint

- Repository: branch `main`, HEAD `52cda2170afc3d9a2458205e8462f5695846ba26`, parent
  `29de07044e32e18f4bd5178945712f7dbaa27020` (BR06). Tracked working tree clean at audit start and exit.
- Tags: `v0.1.0-alpha` -> `d9ec19917c26c8105f8c002e33a79b0c3537f4b1`; `v0.2.0-alpha` ->
  `bcbc0f9bbb9e70fb48041c2f5f62740ecc33e9be`; both ancestors of HEAD; no `v0.2.0-beta` tag.
- Recorded BR07-D results (from `docs/beta-review/BR07-D-checkpoint.md`; not rerun by BR08-A because this is a
  documentation-only checkpoint): DUnitX 361/361; portability 140/140; negative controls 7/7; PHP dashboard
  75/75 across php74 and php82–php85; catalog 41 entries, 2 disabled (independently recounted `41/2`); build
  exit 0, 0 errors, 36 warnings; distribution manifest unchanged at BR07 exit.
- `tmp/br07-d-verify/php84.log` and `tmp/br07-d-verify`: absent; ignored by `.gitignore` (`/tmp/*`); no Git
  history tracks them; provenance is the prior assistant BR07-D verification cleanup. Not installer or payload
  inputs; not restored.
- Pre-existing untracked files: 27, preserved untouched (see `BR08-A-baseline.md`).

## 2. Installer wrapper inventory

Full mapping: `docs/beta-review/inventory/BR08-installer-profiles.csv`; narrative:
`docs/beta-review/BR08-installer-inventory.md`.

Eight wrapper files exist:

- Active (built by `installer/build-installer.bat`): `UniWamp.Php82.iss`, `UniWamp.Php83.iss`,
  `UniWamp.Php84.iss`, `UniWamp.Php85.iss`, `UniWamp.Full.iss`.
- Dormant/not built: `UniWamp.iss` and `UniWamp.Standard.iss` (identical, define only
  `InstallerProfileName "Standard"`), `UniWamp.Minimum.iss` (defines only `InstallerProfileName "Minimum"`).
  The Common remap blocks (`InstallerProfileStandard`, `InstallerProfileMinimum`, `InstallerProfileFull`) never
  fire for those wrappers because the selector macros are undefined, so static analysis gives them the base
  payload with no PHP runtime and no web tools. Not compiled because `ISCC.exe` is absent.
- No `UniWamp.Generic.iss` exists.
- `build-installer.bat` validates `rsvars.bat`, the app exe (building Win32 Release via `msbuild` if absent),
  `vc_redist.x64.exe`, and `ISCC.exe`; compiles the asset `.res` only if absent; regenerates the manifest; then
  invokes ISCC on the five active wrappers. It has no hash/signature step.

## 3. Active installer profiles

`UniWamp.Common.issinc` shared setup: `AppId={{B1E4A0B5-4D8E-4D2A-8D1B-9D7D2A77F3C1}` for all profiles,
`MyAppVersion=0.2.0.0`, `MyAppDisplayVersion=v0.2.0-alpha`, default directory `{userdocs}\UniWamp`,
`PrivilegesRequired=admin`, `ArchitecturesAllowed=x86compatible x64compatible`,
`ArchitecturesInstallIn64BitMode=x64compatible`, `UsePreviousAppDir=yes`, `CloseApplications=no`.

- `Php82`/`Php83`/`Php84`/`Php85`: base payload (app Win32 exe, Apache 2.4.68 x64, MariaDB 11.8.8.0 x64,
  templates, home/Adminer, Cmder without config, Lite XL, PuTTY psftp, WinSCP, scripts, embedded VC++
  redistributable) + one PHP runtime (8.2.32 / 8.3.32 / 8.4.23 / 8.5.8) + Composer 2.10.2 + WP-CLI 2.12.0 +
  Node.js 22.23.1. Git/Mailpit/Redis/memcached directories are created empty.
- `Full`: base + all four PHP runtimes + Composer/WP-CLI/Node + Git 2.55.0.windows.2, Mailpit 1.30.4, Redis
  8.8.0, memcached (empty `.gitkeep` only), WinSCP. Duplicate `Source:` entries exist for Composer, WP-CLI and
  WinSCP.
- No profile has an AppMutex/process guard, downgrade guard, `[InstallDelete]`/`[UninstallDelete]`, or per-user
  mode.

## 4. Payload inconsistencies

Machine-readable inventory: `docs/beta-review/inventory/BR08-components.csv` (18 manifest components plus 15
payload/local-data rows).

- **High risk local data would ship**: `runtime\mariadb\data_backup` (239 files, 144.03 MB, ignored) is not
  matched by the `data\*` / `data.bak-*` exclusions in the wildcard `Source:` and would be installed into
  `{app}\runtime\mariadb\data_backup`. Contents were not inspected.
- **Local configs/cache/credentials would ship** via directory wildcards: `runtime\mariadb\my.ini` (327 bytes),
  `runtime\apache\httpd.conf` (21001 bytes), `runtime\tools\winscp\WinSCP.ini` (9381 bytes), Composer `cache\`
  (698 files, 251.65 MB), `auth.json` (167 bytes) and `config.json` (21 bytes) — all ignored by Git, contents
  not read.
- **Workspace payload absent from installer**: rclone (5 files, 78.80 MB) and PHP 7.4.33 (87 files, 67.18 MB)
  are not selected by any wrapper; `runtime\tools\memcached` contains only `.gitkeep`.
- **Manifest gaps**: VC++ redistributable (`installer\redist\vc_redist.x64.exe`, 25,635,768 bytes), templates,
  dashboard (`home\dashboard`, 66 files, 5.68 MB), scripts, application icon, memcached, and every non-primary
  file of wildcard directories have no manifest hash; only one leaf `PrimaryArtifact` is hashed per component.
- **Duplicate `Source:` entries** in Full (Composer, WP-CLI, WinSCP); unverified by compilation.
- **Architecture**: app is Win32 (x86), bundled runtimes are x64; installer still allows x86-compatible
  selection.

## 5. Version inconsistencies

Machine-readable mapping: `docs/beta-review/inventory/BR08-version-references.csv` (34 rows); narrative:
`docs/beta-review/BR08-version-identity.md`.

- Alpha surfaces: `UniWamp.Common.issinc` display version `v0.2.0-alpha`, manifest generator defaults
  (`releaseVersion`, `displayVersion`), tracked `distribution-manifest.json`, `UniWamp` component version,
  `installer/Output` filenames (`v0.1.0-alpha` x5 including Full; `v0.2.0-alpha` x4 without Full), and Git tags.
- Beta surfaces: `README.md:3,11,235-239` target `v0.2.0-beta` and list five beta artifact names;
  `docs/releases/v0.2.0-beta.md` exists; `mkdocs.yml` nav lists `v0.1.0-alpha` and `v0.2.0-beta` but omits the
  existing `v0.2.0-alpha` release notes.
- Numeric `0.2.0.0` is consistent across Delphi version resources (`src/UniWamp.dproj:61,67,97`), Inno
  `MyAppVersion`/`VersionInfoVersion`, and manifest `app.version`. `src/UniWamp.dproj:11` `ProjectVersion 20.2`
  is the Delphi project format, not a product version.
- `AboutForm.pas` carries runtime credits only, no product display version.
- Toolchain docs (`README.md:69`, `docs/installation.md:9`, `docs/testing/BETA_SUPPORT_MATRIX.md:18`) say
  Delphi 12.4 while local discovery reports Studio 23.0 / compiler `29.0.55362.2017`; exact marketing version is
  unverified and must be reconciled before BR08-E.
- No automated drift check exists.

## 6. User-data preservation risks

Narrative: `docs/beta-review/BR08-installation-policy.md`.

- Reinstall/upgrade overwrites matching files from wildcards (including local edits under `runtime/`,
  `templates/`, `home/`); no ownership list, no `[InstallDelete]` stale-file cleanup; profile switches
  (single PHP <-> Full) leave orphaned runtimes/tools; silent downgrade is possible.
- Running stack is not detected (`CloseApplications=no`, no AppMutex); locked files may fail or partially
  update.
- No `[UninstallDelete]`; config/www/vhosts/projects/backups/ssl/logs/tmp and MariaDB data are not in `[Files]`,
  so default uninstall is expected to preserve user files, but custom files installed by wildcard under
  `runtime/`, `templates/`, `home/` may be removed and uninstall with user data is not runtime-verified.
- Default root `{userdocs}\UniWamp` is user-writable; selecting Program Files breaks standard-user operation;
  path validation is absent in the installer; network/UNC, removable, long-path, `%`/`!` cases are unsupported
  or unverified claims.

## 7. Distribution integrity gaps

Narrative: `docs/beta-review/BR08-distribution-integrity.md`.

- Manifest compared against current workspace: 18 components, 17 primary hashes match, 1 mismatch (`UniWamp`:
  expected `f22895bd0acb0f1286e2574e6dc3b3b52bae2afcb19251812bcbbeeb2e3d2e84`, observed
  `be124faf6d99e61f35dd4f6ce3c85070130b51222c95cffc60ab846e5fb9016b`); app block has the same mismatch.
- Trust-on-first-use hashing of the local workspace; no independently approved upstream hashes, immutable
  archive URLs, SBOM, or license-text policy; `sourceUrl` values are mutable landing pages; `required` is not
  serialized and Cmder can be silently omitted.
- No final artifact hash/signature verification, no signing step in the build, no unsigned-artifact marker;
  all 9 existing `installer/Output/*.exe` and the current app exe are Authenticode `NotSigned`.
- `docs/RELEASE_PROCESS.md` describes an external manual signing order without commands; signing the installer
  after packaging leaves the embedded app unsigned unless the app is signed before packaging, and hashing
  before signing invalidates hashes.
- Manifest has no architecture field.

## 8. Release automation risks

Narrative: `docs/beta-review/BR08-release-automation-audit.md`.

- `tests/run-all.ps1:63-78` regenerates the tracked `installer/distribution-manifest.json` on every test/CI
  run and validates only `schemaVersion=1` and at least one component; it can dirty the manifest while passing
  and does not detect stale hashes.
- `.github/workflows/windows-build.yml` runs self-hosted on push to `main` and `workflow_dispatch`, executes
  `tests/run-all.ps1`, has no installer build/upload/signing/publish, and no `pull_request` trigger.
- `.github/workflows/docs-site.yml` builds MkDocs on Ubuntu Python 3.11 with unpinned latest `mkdocs-material`
  (`mkdocs build --strict`) and deploys Pages; it does not check version consistency.
- Three `scripts/bootstrap-*.ps1`/`create-beta-issues.ps1` helpers declare `SupportsShouldProcess` but honor it
  partially or not at all, ignore native exit codes, lack duplicate-issue checks, assume issue numbers 1..18 in
  the project script, and duplicate issue catalogs. None creates releases, tags, or uploads artifacts. No
  script was executed.

## 9. Missing build prerequisites

Narrative: `docs/beta-review/BR08-toolchain.md`.

- **Missing**: Inno Setup 6 `ISCC.exe` (installer compilation, BR08-E) — not installed here.
- **Missing**: trusted code-signing certificate (stores checked for metadata only; none found). Windows SDK
  `signtool.exe` is installed but not on `PATH`.
- **Present**: RAD Studio install at `Studio\23.0` (`dcc32.exe` `29.0.55362.2017`, `rsvars.bat`); msbuild
  resolution after `rsvars.bat` not yet verified. PowerShell 7.7.1 / 5.1, Git, `gh` 2.108.0, Python launcher,
  Windows SDK. `jq` absent and not used by the scripts; `innounp`/`sigcheck` absent; MkDocs absent locally.
- **Not available here**: disposable clean Windows x64 machine/standard-user test account for native
  qualification; local developer machine is not a substitute.

## 10. Recommended D01–D12 decisions

Full analysis (current behavior, alternatives, recommended option, evidence, compatibility, subsequent
implementation, approval needed) is in `docs/beta-review/BR08-operator-decisions.md`. Status of every decision:
**Awaiting operator approval**.

| Decision | Recommendation |
|---|---|
| D01 | Adopt `v0.2.0-beta` as the single next candidate release identity; keep alpha tags/artifacts immutable |
| D02 | Ship exactly PHP82, PHP83, PHP84, PHP85 and Full installers |
| D03 | Retire `UniWamp.iss`, `UniWamp.Standard.iss`, `UniWamp.Minimum.iss` after reference/migration check (Generic absent) |
| D04 | Keep one shared installation identity initially for beta compatibility, with profile-transition/ownership rules |
| D05 | Declare Windows x64 as supported subject to the component inventory (app stays Win32 x86) |
| D06 | Keep PHP 7.4 as imported-runtime compatibility only, not bundled |
| D07 | Retain VC++ redistributable until clean-machine evidence supports change; harden detection/failure/exit-code handling |
| D08 | Produce a privilege requirements analysis in BR08-B; keep elevation for beta pending safer alternatives |
| D09 | Separate approved upstream inputs, local build outputs, effective payload, and final artifact inventories with independent approved hashes and complete coverage |
| D10 | Define signing-compatible order (build -> sign app if required -> package -> sign installer -> hash/verify) and explicitly label unsigned artifacts |
| D11 | No automatic installer/release/tag publishing during BR08-B..E; publication is a separate operator-approved step |
| D12 | Routine upgrade/uninstall may replace/remove only installer-owned files; never user data; clean staging excludes local configs/caches/data |

## 11. BR08-B eligibility

**Eligible after operator decision gate; not started.** Entry condition: operator approves D01–D12 (or records
amendments) in `docs/beta-review/BR08-operator-decisions.md` and commits the BR08-A documentation baseline.
BR08-B scope is installer source, profiles, payload staging/exclusions, and ownership-safe upgrade/uninstall
(`docs/beta-review/BR08-implementation-plan.md`); it must not publish artifacts. BR08-E cannot begin until
`ISCC.exe`, a signing decision/certificate, and a disposable Windows x64 test host are provided.

## Deliverables

| Deliverable | Lines |
|---|---|
| `docs/beta-review/BR08-A-baseline.md` | 91 |
| `docs/beta-review/BR08-installer-inventory.md` | 149 |
| `docs/beta-review/BR08-installation-policy.md` | 108 |
| `docs/beta-review/BR08-version-identity.md` | 62 |
| `docs/beta-review/BR08-distribution-integrity.md` | 53 |
| `docs/beta-review/BR08-release-automation-audit.md` | 89 |
| `docs/beta-review/BR08-toolchain.md` | 54 |
| `docs/beta-review/BR08-operator-decisions.md` | 299 |
| `docs/beta-review/BR08-implementation-plan.md` | 114 |
| `docs/beta-review/BR08-A-exit-review.md` | this file |
| `docs/beta-review/inventory/BR08-installer-profiles.csv` | 9 (header + 8 wrappers) |
| `docs/beta-review/inventory/BR08-components.csv` | 34 (header + 33 rows) |
| `docs/beta-review/inventory/BR08-version-references.csv` | 35 (header + 34 rows) |

`docs/beta-review/BR08-prerequisites.md` pre-existed (tracked from BR07-D) and was not modified. The 13 new
files are the reviewed BR08-A documentation checkpoint: they are staged and committed together after operator
approval, with all 27 unrelated pre-existing untracked files preserved and untouched.

## Validation performed (read-only)

| Check | Command / method | Result |
|---|---|---|
| Tracked tree unchanged | `git status --short --untracked-files=no`; `git diff --stat` | Empty |
| Staging untouched | `git diff --cached --name-only` | Empty |
| Manifest unchanged | `git diff --exit-code -- installer/distribution-manifest.json` | Exit 0; file size 11628, mtime unchanged (2026-12-20 16:17:39 +0530) |
| Installer/source/scripts/CI unchanged | `git diff --exit-code -- installer src templates scripts .github config` | Exit 0 |
| Whitespace check | `git diff --check`; trailing-whitespace grep on BR08 docs/CSVs | Exit 0; no trailing whitespace matches |
| Deliverables exist and wrapper coverage | File existence check; `ls installer/*.iss` compared with profile CSV | 10 docs + 3 CSVs present; 8 wrappers = 8 profile rows |
| CSV parse and column/row counts | Node CSV parser | `BR08-installer-profiles.csv`: 12 cols, 8 rows, 0 malformed; `BR08-components.csv`: 14 cols, 33 rows, 0 malformed; `BR08-version-references.csv`: 7 cols, 34 rows, 0 malformed |
| Manifest hash recheck | Node crypto check of each component `primaryArtifact` and app against manifest | 18 components: 17 match, 1 mismatch (`UniWamp`); app block same mismatch |
| Source line-reference check | Node assertions against `UniWamp.Common.issinc`, `AboutForm.pas`, `GenerateDistributionManifest.ps1` | All cited ranges resolve to the described declarations (7-34 Setup, 39-59 Dirs, 61-154 Files, 156-164 Icons/Tasks/Run, 166-258 Code; WinSCP at lines 72 and 147) |
| Untracked files | `git status --short --untracked-files=all` | 27 pre-existing untracked preserved; 13 new untracked BR08-A files (10 docs, 3 CSVs) |
| No leftover probe process | `tasklist` filtered for `lite-xl` | None |

## Limitations and open items

- No installer was compiled or executed (`ISCC.exe` absent); all profile/payload conclusions for compiled
  installers are static preprocessor analysis.
- No native qualification ran (`NQ-36`..`NQ-45` remain deferred; BR08-NQ-01..11 proposed in the implementation
  plan, not registered).
- BR07 tests/builds and the BR07-D verification scripts were not rerun by BR08-A (documentation-only boundary,
  no application rebuild); recorded BR07 results are cited, not re-measured.
- The docs site was not rebuilt locally (MkDocs not installed); Markdown changes are source-only. `mkdocs.yml`,
  `README.md`, and existing docs were intentionally not edited in BR08-A.
- No external download or provenance check was performed; `sourceUrl` values were inspected statically.
- No user configuration, credential, private key, or database content was read.
- Decisions D01–D12 were approved by the operator on 2026-12-22 and are recorded in the operator decision
  document. This review records BR08-A only; BR08-B proceeds as a separate uncommitted change set, and nothing
  is pushed.
