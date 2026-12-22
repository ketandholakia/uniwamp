# BR08 Operator Decisions (D01-D12)

Date: 2026-12-22. Status: **operator-approved for the BR08-A documentation checkpoint and BR08-B implementation
(2026-12-22)**. The original recommendations are retained below for provenance; the operator approval record
and mapping at the end of this document are authoritative for BR08-B. No decision below was implemented in
BR08-A. Each decision records current behavior, alternatives, recommended option, supporting evidence,
compatibility implications, required subsequent implementation, and the explicit approval needed.

## D01 — Candidate version: proposed `v0.2.0-beta`

- **Current behavior**: installer constants/manifest generator/manifest/tags/Output names are `v0.2.0-alpha`
  (or historical `v0.1.0-alpha`); README:3,11,235-239 and `docs/releases/v0.2.0-beta.md` target `v0.2.0-beta`;
  no `v0.2.0-beta` tag or installer output exists. About/runtime credits list runtime versions only; Windows
  resources are numeric `0.2.0.0`.
- **Available alternatives**: (a) keep `v0.2.0-beta` as next candidate and reconcile all surfaces; (b) remain on
  `v0.2.0-alpha` and retract beta docs; (c) introduce a new patch version.
- **Recommended option**: (a) adopt `v0.2.0-beta` as the single next candidate release identity; keep existing
  `v0.1.0-alpha`/`v0.2.0-alpha` tags and artifacts immutable as historical.
- **Supporting evidence**: `BR08-version-identity.md`; README beta target and artifact names; existing beta
  release notes; `mkdocs.yml:54-55`.
- **Compatibility implications**: changing display/artifact/manifest version from alpha to beta changes generated
  file names, manifest `releaseVersion`/display version, installer DisplayVersion, and documentation paths; old
  alpha artifacts remain historical and must not be re-labelled.
- **Required subsequent implementation**: one authoritative version source consumed by installer constants,
  manifest generator, README, release notes, and nav; validation script that fails on drift; tag only at
  approved release.
- **Explicit operator approval needed**: approve `v0.2.0-beta` as candidate and the compatibility/handling plan
  for existing alpha artifacts/tags.

## D02 — Supported installers: PHP82, PHP83, PHP84, PHP85 and Full

- **Current behavior**: `build-installer.bat` compiles exactly Php82, Php83, Php84, Php85 and Full; README
  profile scope lists those five; Common also contains dormant Standard/Minimum remap declarations (no Generic
  wrapper exists).
- **Available alternatives**: (a) ship exactly five profiles; (b) add/minus PHP profiles; (c) ship all eight
  wrappers.
- **Recommended option**: (a) keep exactly PHP82, PHP83, PHP84, PHP85 and Full for `v0.2.0-beta`.
- **Supporting evidence**: `build-installer.bat` compiler loop; wrappers Php82-85/Full; README:233-246;
  `BR08-installer-inventory.md`.
- **Compatibility implications**: each single profile carries one PHP runtime plus shared Apache/MariaDB/
  Composer/WP-CLI/Node; Full carries all four PHP runtimes plus Git/Mailpit/Redis/memcached(dir)/WinSCP.
  Supported payload lists must be profile-specific in docs and integrity manifests.
- **Required subsequent implementation**: make wrapper/profile selection explicit and fail build if no PHP
  profile macro is active; align README/manifest/validation tests with the five names; remove obsolete wrapper
  references from tests/docs.
- **Explicit operator approval needed**: confirm the five-profile product scope and PHP version list.

## D03 — Legacy wrappers: retire Generic, Minimum and Standard

- **Current behavior**: no `UniWamp.Generic.iss` exists; `UniWamp.iss` and `UniWamp.Standard.iss` are identical
  Standard-name wrappers defining only `InstallerProfileName` (selector macro missing); `UniWamp.Minimum.iss`
  likewise defines only its name; Common's remap blocks require macros the wrappers never define. They are not
  compiled by `build-installer.bat`, and if compiled statically would lack a PHP runtime/web tools.
- **Available alternatives**: (a) retire all three after reference check; (b) repair wrappers by defining
  selector macros; (c) keep duplicates as-is.
- **Recommended option**: (a) retire `UniWamp.iss`, `UniWamp.Standard.iss`, `UniWamp.Minimum.iss` (and keep
  Generic absent) after verifying references and migration implications; if legacy names are needed, provide
  one fixed non-built alias only if required by operator.
- **Supporting evidence**: wrapper files lines 1-3; Common lines 75-88 selector blocks vs wrapper defines;
  build script compile loop; `BR08-installer-inventory.md`.
- **Compatibility implications**: no supported build-script output uses these names; manually built Standard/
  Minimum installs (if any exist outside this workspace) could have the same AppId and be affected by shared
  installer identity; verify no release artifacts with those names exist before retirement. Removing dormant
  wrappers does not migrate an installed app.
- **Required subsequent implementation**: reference scan (source/docs/CI/release scripts); remove files in
  BR08-B with explicit change record; document migration note for any manual Standard/Minimum installer owners;
  ensure all five active wrappers define a recognized profile macro.
- **Explicit operator approval needed**: approve retirement and any legacy-user migration note.

## D04 — Installation identity: one shared identity initially

- **Current behavior**: one AppId `{{B1E4A0B5-4D8E-4D2A-8D1B-9D7D2A77F3C1}` for all wrappers; default
  `{userdocs}\UniWamp`; `UsePreviousAppDir=yes`; no `[InstallDelete]`; switching profiles reuses directory and
  leaves old components.
- **Available alternatives**: (a) keep one shared AppId for all profiles initially; (b) separate AppId per
  profile; (c) separate AppIds per install scope.
- **Recommended option**: (a) keep one shared installation identity initially for beta compatibility, with
  explicit profile-transition rules and owned-file cleanup; defer side-by-side profiles.
- **Supporting evidence**: Common line 8; startup scripts; `BR08-installation-policy.md` upgrade matrix.
- **Compatibility implications**: existing installs remain upgradeable under one uninstall entry; profiles are
  mutually exclusive in one directory; switching requires managed stale-file removal and must preserve user
  data. Separate AppIds would create parallel installations and duplicate shortcuts/registrations.
- **Required subsequent implementation**: document profile exclusivity; implement/verify managed transition
  behavior and uninstall preservation; future side-by-side only via new AppIds and tested migration.
- **Explicit operator approval needed**: confirm one shared identity for beta and acceptable profile-switch
  semantics.

## D05 — Supported architecture: Windows x64 subject to component inventory

- **Current behavior**: Inno declares `ArchitecturesAllowed=x86compatible x64compatible` and
  `ArchitecturesInstallIn64BitMode=x64compatible`; all bundled runtimes and VC++ redistributable are x64;
  `build-installer.bat` builds UniWamp as Win32 via `msbuild ... Platform=Win32`; manifest has no architecture
  field.
- **Available alternatives**: (a) support Windows x64 only (keep Win32 app or later build x64 app); (b) support
  32-bit Windows (would require x86 runtime payloads and verification); (c) dual architecture builds.
- **Recommended option**: (a) declare Windows x64 as supported subject to the actual component inventory;
  remove `x86compatible` allowance, add explicit Windows minimum version check after qualification, retain the
  Win32 app executable only if it runs correctly on supported x64 Windows, and record architecture per payload.
- **Supporting evidence**: Common architecture directives; `build-installer.bat:27`; workspace binaries and
  manifest architecture absence; BR08 toolchain/x64 payload observation.
- **Compatibility implications**: 32-bit Windows installs are not viable with x64 binaries; blocking them in
  the installer avoids partial/broken installs. x64 Windows can run the Win32 app while launching x64 runtimes.
- **Required subsequent implementation**: correct architecture constraints after verification; add architecture
  column to inventories (x64 payload, Win32 app/verification status); test on clean Windows x64.
- **Explicit operator approval needed**: confirm minimum Windows version/edition and x64-only support.

## D06 — PHP 7.4: imported runtime compatibility only

- **Current behavior**: `runtime/php/php74` (7.4.33) exists and BR07 dashboard/PHP CLI matrix passed on 7.4.33,
  but no installer profile/wrapper or manifest entry bundles it; dashboard compatibility includes PHP 7.4
  (`BR07-dashboard-compatibility.md`). Five shipped profiles bundle PHP 8.2-8.5 only.
- **Available alternatives**: (a) optional imported runtime compatibility only; (b) add a Php74 installer
  profile; (c) drop 7.4 support entirely.
- **Recommended option**: (a) keep PHP 7.4 as an optional imported runtime compatibility target, not bundled in
  `v0.2.0-beta` installers; document it clearly as supported by dashboard/CLI fixtures but absent from
  installer profiles unless later a dedicated profile is approved.
- **Supporting evidence**: `BR08-installer-inventory.md`; `BETA_SUPPORT_MATRIX.md`; `BR07-dashboard-compatibility.md`;
  wrappers/build script; manifest PHP component list.
- **Compatibility implications**: users needing 7.4 must import/provide it separately; manifest/uninstaller do
  not own it and must not delete it; adding a bundled profile later needs payload, license, hash, profile,
  and native service qualification.
- **Required subsequent implementation**: document optional import and supported/unsupported limits; add
  regression that installer payload/report never silently includes or deletes php74; defer new profile to
  roadmap.
- **Explicit operator approval needed**: confirm PHP 7.4 remains unbundled optional compatibility.

## D07 — VC++ redistributable: retain until clean-machine evidence supports change

- **Current behavior**: `[Code]` checks registry `Installed=1`/reads `Version` without comparison or checks
  `{sys}\vcruntime140.dll`, extracts bundled `vc_redist.x64.exe` (`dontcopy`), runs `/install /quiet /norestart`;
  handles 0 as success, 3010/1641 with blocking MsgBox and returns false; failure shows MsgBox and aborts;
  redistributable absent from manifest/license inventory.
- **Available alternatives**: (a) retain bundled installation now, harden detection/silent/restart handling and
  inventory; (b) require users to pre-install VC++ runtime and remove bundling; (c) bundle but do not auto-run.
- **Recommended option**: (a) retain until reproducible clean-machine evidence on supported Windows 10/11 x64
  shows baseline availability and supports removal/change; add version comparison, non-blocking/silent-safe
  behavior, exit-code/reboot orchestration, approved hash/license/provenance in inventory.
- **Supporting evidence**: Common `[Code]` lines 166-258; build script redist check; manifest omission;
  BR08-A toolchain/clean-machine gap (no clean VM run).
- **Compatibility implications**: loading Apache/PHP/MariaDB requires VC++ 2015-2022 x64 runtime; removal
  could leave users unable to start stack. Keep elevation implication while bundled installer requires system
  installation.
- **Required subsequent implementation**: inventory `vc_redist.x64.exe` with version/license/hash; revise
  detection to minimum version and silent/restart semantics; test missing/current/old/failure/reboot codes on
  clean VM; decide post-qualification.
- **Explicit operator approval needed**: confirm retention for beta and approval of revised VC++ failure
  behavior.

## D08 — Installation privileges: justify elevation requirements and identify safer alternatives

- **Current behavior**: `PrivilegesRequired=admin`; default install path is per-user `{userdocs}\UniWamp`;
  no `PrivilegesRequiredOverridesAllowed`, no per-user mode; VC++ redistributable auto-install requires
  elevation; no explicit path writability check.
- **Available alternatives**: (a) justify and keep elevation short-term with strict path validation; (b) per-user
  install with no elevation and conditional/separate elevated VC++ bootstrap; (c) request elevation only when
  redist needed.
- **Recommended option**: in BR08-B produce a privilege threat/requirements analysis; for beta keep elevation
  only while D07 retains automatic redist installation but reject non-user-writable roots (e.g. Program Files)
  and document why; target lowest-privilege per-user installer in a later checkpoint if VC++ provisioning is
  handled separately.
- **Supporting evidence**: Common `[Setup]` privilege/path directives; `BR08-installation-policy.md`;
  standard-user runtime writes and `NQ` clean-machine gap.
- **Compatibility implications**: changing privilege model changes default directories, uninstall registry
  scope, multi-user visibility, shortcuts, and upgrade behavior; existing per-machine installs need migration
  plan.
- **Required subsequent implementation**: operator-approved requirement statement; install path validation and
  writable-root enforcement; limited-user and UAC tests; redesign elevation only with migration plan.
- **Explicit operator approval needed**: approve elevation posture for beta and whether per-user/no-admin is
  required.

## D09 — Distribution integrity: independent approved input hashes and final artifact hashes

- **Current behavior**: manifest hashes local inputs only; one leaf primary artifact per component; missing
  VC++ redist/dashboard/templates/scripts/icon/memcached coverage; mutable URLs; no independent expected
  hashes; local build output trusted; optional Cmder silently skipped; app hash drifted; tests regenerate tracked
  manifest; no final artifact hash list. Full analysis: `BR08-distribution-integrity.md`.
- **Available alternatives**: (a) independent approved-input inventory + complete payload manifest + post-sign
  final artifact hashes; (b) keep self-hashing local manifest; (c) rely only on Authenticode signatures.
- **Recommended option**: (a) split the four inventories described in `BR08-distribution-integrity.md`; approve
  upstream SHA-256/signature/license records independently; manifest schema v2 covers every staged file/tree
  and final signed artifacts; CI validates read-only, never mutates the tracked manifest.
- **Supporting evidence**: generator/manifest behavior; workspace hash comparison; Common omissions; test
  script mutation; `BR08-release-automation-audit.md`.
- **Compatibility implications**: schema change requires versioned reader/validation and migration of
  release tooling; old v0.2.0-alpha manifest remains historical; adding coverage may require publishing missing
  tool licenses/redist metadata.
- **Required subsequent implementation**: design/implement approved-input lock + complete schema; fix optional
  component failure policy; make run-all read-only; add CI validation and tamper/drift tests; generate final
  artifact hashes after signing (D10).
- **Explicit operator approval needed**: approve schema/inventory split, upstream hash approval process, and
  supply/policy for redistributable/license materials.

## D10 — Signing: signing-compatible build order and unsigned-artifact identification

- **Current behavior**: build script never signs; `docs/RELEASE_PROCESS.md:38-50` documents manual signing after
  building; no signing commands/time stamp/signer policy; all existing Output exes and current app are
  `NotSigned`; `signtool.exe` exists in Windows SDK but no code-signing certificates exist in CurrentUser/My or
  LocalMachine/My; no unsigned marker file.
- **Available alternatives**: (a) build/sign app before packaging and sign final installers after compile,
  timestamp, hash after signing; label unsigned interim artifacts explicitly; (b) sign only installers (leaves
  embedded app unsigned); (c) no signing.
- **Recommended option**: (a) define deterministic signing-compatible order: reproducible build → sign
  `UniWamp.exe` (and approved standalone executables) → assemble/compile installers → sign final installers
  with same approved cert/timestamp → compute final SHA-256 list → verify signature/status; any intermediate
  artifact delivered before signing is clearly marked `UNSIGNED — NOT FOR RELEASE`.
- **Supporting evidence**: build/script inspection; `docs/RELEASE_PROCESS.md:38-50`; Authenticode read results;
  toolchain SDK/cert scan; no private key accessed.
- **Compatibility implications**: signing before packaging embeds signed app inside installer; hashes/manifest
  must reference final signed bytes; re-signing or rebuilding invalidates hashes; certificate rotation requires
  signer identity and timestamp records.
- **Required subsequent implementation**: update release process/scripts later; add explicit unsigned flag/label
  in build metadata; signing CI step with operator-approved secret/certificate; signature verification gate;
  test signed artifact install in NQ.
- **Explicit operator approval needed**: approve signing order, certificate/identity provisioning, timestamp
  service, and whether unsigned beta artifacts may ever be distributed.

## D11 — Publication: no automatic publishing during remediation

- **Current behavior**: no automatic publishing in CI or bootstrap scripts; bootstrap scripts mutate only
  labels/milestones/issues/project, and workflows upload built docs only to Pages via docs-site; installer
  Output is local ignored; no tags/releases created in BR08-A.
- **Available alternatives**: (a) keep all installer release publication manual/operator-approved through
  remediation; (b) auto-create GitHub releases from CI; (c) both automation but gated.
- **Recommended option**: (a) no automatic installer/release/tag/package publishing during BR08-B..E; CI may
  compile/test and upload internal artifacts only after explicit approval, with publication as a separate
  operator-approved step after all gates pass.
- **Supporting evidence**: workflows/scripts audit; no release publishing code; strict boundary rules; docs
  release process external flow.
- **Compatibility implications**: none to end users until publication; failure cannot leak unsigned/unreviewed
  artifacts publicly; operator must still publish manually for beta when approved.
- **Required subsequent implementation**: separate packaging workflow with manual environment approval later;
  artifact retention/provenance; release checklist/sign-off; no tag/release commands in BR08-A..D.
- **Explicit operator approval needed**: confirm no publication until final release approval and designate the
  person/channel for publication.

## D12 — User data preservation: only installer-owned files may be replaced or removed

- **Current behavior**: `[Files]` wildcards overwrite installer-owned-looking paths including local
  `runtime/mariadb/my.ini`, `runtime/apache/httpd.conf`, `WinSCP.ini` and everything under `templates`/`home`/
  `runtime`; `data\*`/`data.bak-*` excluded, config/www/vhosts/ssl/backups not in `[Files]`, no
  `[InstallDelete]`/`[UninstallDelete]`; no explicit ownership manifest; wildcard inclusion of local configs/
  data_backup/composer cache; profile switches leave stale files.
- **Available alternatives**: (a) explicit installer-owned manifest/list + diff-preserving upgrade/uninstall
  that touches only owned paths; (b) wildcard overwrite plus full clean install; (c) user-backup prompts only.
- **Recommended option**: (a) define and enforce ownership: routine upgrade/uninstall may replace or remove
  only files installed by UniWamp from a clean staged payload; never touch user data (`config`, `www`,
  `vhosts`, `projects`, `backups`, user certificates in `ssl`, `logs`, `tmp`, MariaDB `data`/backups/recovery
  artifacts, imported runtimes), even when paths are inside `{app}`. Require clean staging excluding local
  configs/caches/data; add managed stale-file cleanup and ownership provenance; explicit user consent/backup for
  uninstall/irreversible actions.
- **Supporting evidence**: Common `[Files]`/`[Dirs]`; upgrade matrix in `BR08-installation-policy.md`; local
  risky payload findings in inventory/integrity docs; BR07 config migration preserves unknown/user hosts data.
- **Compatibility implications**: existing wildcard users may have customized runtime/templates; new behavior
  must preserve them unless confirmed installer-owned; old installs might have stale files; migration must
  report/backup before removal; no user data may be silently deleted.
- **Required subsequent implementation**: clean staging allowlist/excludes; ownership manifest/generated
  uninstall record; preflight collision reporting; profile transition cleanup limited to owned files; backup/
  preserve tests and clean-machine upgrade/uninstall tests; never ordinary delete for user roots.
- **Explicit operator approval needed**: approve ownership boundary, treatment of customized runtime/templates
  and uninstall data-retention policy.

## Operator approval record (2026-12-22)

The operator accepted the BR08-A planning and inventory checkpoint and approved D01–D12 as recorded below for
the BR08-A documentation checkpoint and BR08-B implementation. Scope is limited to the approved decisions;
no additional approvals are inferred. BR08-C work (including the independent approved-input inventory) and
BR08-E work (including signing, compilation, and native installer qualification) remain deferred.

| Decision | Operator-approved decision | Mapping and BR08-B scope |
|---|---|---|
| D01 | Candidate version `0.2.0-beta` | Product display stays `v0.2.0-beta`; the release/artifact version token is `0.2.0-beta`; numeric Windows/inno compatibility stays four-part `0.2.0.0`. Existing alpha tags, release notes, and historical artifacts are unchanged. |
| D02 | Supported installer profiles: PHP82, PHP83, PHP84, PHP85, Full | The same five active profile names are authoritative; no PHP 7.4 profile is added. |
| D03 | Retire Generic, Minimum, and Standard after reviewing all internal references | "Generic" maps to the generic `UniWamp.iss` entry point (no `UniWamp.Generic.iss` exists) and dormant remap macros in Common; "Standard" maps to `UniWamp.Standard.iss` and the Standard-name `UniWamp.iss`; "Minimum" maps to `UniWamp.Minimum.iss`. Retired wrappers fail explicitly and are never silently redirected. |
| D04 | Preserve one shared installation identity; no side-by-side installations during BR08-B | Existing shared `AppId` is preserved; profile changes remain in-place under one installation entry. |
| D05 | Windows x64, subject to actual payload inspection | Installer architecture is restricted to x64 Windows after inspecting the bundled binaries; the Delphi application executable remains Win32 x86 only if it runs on supported x64 Windows. |
| D06 | PHP 7.4 imported runtime compatibility only; no dedicated PHP 7.4 installer | PHP 7.4 remains outside installer payloads and is never claimed or deleted by the installer. |
| D07 | Retain redistributable and prerequisite handling | Existing bundled VC++ redistributable and prerequisite handling is retained for beta; no automatic removal or live-install redesign is performed in BR08-B. |
| D08 | Minimize installation elevation requirements; preserve justified existing requirements until a replacement is qualified | Existing elevation is retained only while the retained prerequisite handling requires it; unsafe/non-user-writable installation roots are rejected early, with a lower-privilege redesign deferred until qualified. |
| D09 | Independent approved input inventory; implementation belongs to BR08-C | The tracked distribution manifest is not regenerated in BR08-B; the alpha-to-beta manifest identity mismatch is recorded for BR08-C resolution. |
| D10 | Prepare signing-compatible release ordering; do not sign artifacts during BR08-B | Build/release ordering keeps signing as a later approved gate; unsigned BR08-B artifacts are not published or signed. |
| D11 | Manual publication only; no remote release operations | No tags, releases, uploads, pushes, or other remote operations occur in BR08-B. |
| D12 | Preserve user-owned data during installation, upgrade, profile changes, and uninstall | Installer-owned payloads and removal are bounded to clean staged application files; configuration, projects, document roots, MariaDB data, imported/custom PHP, certificates, backups, recovery state, secrets, user scripts, and user-installed components are preserved. |

## Approval summary

| Decision | Proposed | Operator status |
|---|---|---|
| D01 | Candidate version `v0.2.0-beta` | Approved: `0.2.0-beta` candidate; numeric compatibility `0.2.0.0` |
| D02 | Supported installers: PHP82/83/84/85/Full | Approved |
| D03 | Retire Generic/Minimum/Standard after reference/migration check | Approved: retire Generic/generic, Minimum, and Standard entry points |
| D04 | One shared installation identity initially | Approved: preserve shared AppId; no side-by-side |
| D05 | Windows x64 only, subject to inventory | Approved: Windows x64 subject to actual payload inspection |
| D06 | PHP 7.4 imported compatibility only | Approved: no dedicated PHP 7.4 installer |
| D07 | Retain VC++ redistributable with hardening | Approved retention of existing redistributable/prerequisite handling; clean-machine hardening deferred |
| D08 | Elevation justification and safer alternatives analysis | Approved: minimize elevation; preserve justified existing requirements until a replacement is qualified |
| D09 | Independent input + complete + final artifact hashes | Approved scope: independent approved input inventory belongs to BR08-C; manifest not regenerated in BR08-B |
| D10 | Signing-compatible build order + explicit unsigned labels | Approved: prepare signing-compatible ordering; do not sign in BR08-B |
| D11 | No automatic publishing during remediation | Approved: manual publication only; no remote release operations |
| D12 | Installer-owned files only replaced/removed | Approved: preserve all user-owned data across install/upgrade/profile change/uninstall |
