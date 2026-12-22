# BR08-B Upgrade and Preservation Policy

Date: 2026-12-22. Branch: `main`. BR08-A parent checkpoint: `5965732d4fc5e74c3c69b689c9235986870b9dae` (not pushed).
Status: **SOURCE COMPLETE — INSTALLER COMPILATION DEFERRED**.

Evidence in this document is the static declarations and `[Code]` routines in
`installer/UniWamp.Common.issinc` plus the fixture simulations in
`scripts/verify-br08-installer-profiles.ps1`. No Inno Setup compiler was available on this host,
no installer was compiled, and no install, upgrade, or uninstall was executed. Static checks
record expected behavior only; they do not verify actual installer runtime, upgrade, or uninstall
behavior (`NQ-46`..`NQ-55` in `NATIVE-QUALIFICATION.md`).

## Ownership matrix

The installer mutates only the payload locations it owns. User state is never a copy, overwrite,
or delete target.

| Item | Paths | Owner | Installer rule and source |
| --- | --- | --- | --- |
| Application executable | `{app}\UniWamp.exe` | Installer | Replaced on install/upgrade with `ignoreversion`; `AppMutex=UniWamp_SingleInstance_Mutex` prevents installing while the app holds the mutex (`UniWamp.Common.issinc:93`, payload section). |
| Bundled runtimes | `{app}\runtime\apache`, `{app}\runtime\mariadb`, `{app}\runtime\php\php82`..`php85` (selected profile), `{app}\runtime\php\<custom>` (user-added, not staged), `{app}\runtime\nodejs`, `{app}\runtime\tools` (Composer, WP-CLI, Git, Mailpit, Redis, memcached, PuTTY `psftp`, WinSCP), `{app}\bin\cmder`, Lite XL | Installer for selected payload; user for excluded mutable files | Selected profile stages only its runtime set; excluded mutable configuration and local data are listed below (`UniWamp.Common.issinc:135-180`). |
| Default templates | `{app}\templates\*` | Installer creates; user edits | Staged with `onlyifdoesntexist` (`UniWamp.Common.issinc:141`); existing template files are never overwritten. Templates are not listed under `[Dirs]` and carry no `uninsneveruninstall` flag, so whether setup-installed default template files are removed at uninstall is an unexecuted native question (`NQ-53`). |
| Existing user configuration | `{app}\config\*`, `{app}\config\generated\*`, `{app}\runtime\apache\httpd.conf`, `httpd.conf.bak*`, `{app}\runtime\mariadb\my.ini`, `my.ini.bak*`, `{app}\bin\cmder\config\*`, `{app}\runtime\tools\composer\cache\*`, `auth.json`, `config.json`, `{app}\runtime\tools\winscp\WinSCP.ini`, `winscp.rnd`, `temp\*` | User | Directories `uninsneveruninstall` (`UniWamp.Common.issinc:108-110,120-121`); mutable files excluded from payload `Source` wildcards (`:139,143,146,170`). No `[InstallDelete]` or `[UninstallDelete]`. |
| User project directories | `{app}\www\*`, `{app}\vhosts\*` | User | Never a payload `Source` target; created only if missing with `uninsneveruninstall` (`UniWamp.Common.issinc:117-118`). |
| Database data directories | `{app}\runtime\mariadb\data\*`, `data.bak-*`, `data_backup\*` | User | Excluded from the MariaDB payload (`UniWamp.Common.issinc:140`); existing database files are never overwritten, copied, or removed. |
| Certificates and private keys | `{app}\ssl\*`, `{app}\certs\*` | User | Created if missing with `uninsneveruninstall`; never listed as payload (`UniWamp.Common.issinc:115`). `{app}\certs` is not a `[Dirs]` entry and is never referenced by setup `[Files]`. |
| Backup archives | `{app}\backups\*`, `{app}\backups\projects\*`, `{app}\backups\databases\*` | User | Created if missing with `uninsneveruninstall`; never a payload target (`UniWamp.Common.issinc:112-114`). |
| Custom runtimes | Any user-added runtime under `{app}\runtime`, e.g. `runtime\php\php74`, or imported PHP directories | User | Not selected by any active profile (D06: no PHP 7.4 profile); never deleted because no install/uninstall delete section exists. Profile-specific payload stages only the selected bundled PHP runtime. |
| Recovery artifacts | `{app}\config\recovery\*` (including `active-operation.json`) | User / application | Directory `uninsneveruninstall` (`UniWamp.Common.issinc:110`); presence of `active-operation.json` blocks installation; installer never deletes or modifies it (`UniWamp.Common.issinc:633-640`). |
| External document roots | Document roots configured outside `{app}` (for example `D:\sites\project`) | User | Installer never references, copies, or deletes paths outside the selected installation directory; virtual host configs and hosts entries are user state not owned by setup. |

## Installation identity and architecture

- Shared `AppId={{B1E4A0B5-4D8E-4D2A-8D1B-9D7D2A77F3C1}` (`:72`) and `DefaultDirName={userdocs}\UniWamp`
  (`:78`) are preserved for every profile; `PrivilegesRequired=admin` (`:83`),
  `UsePreviousAppDir=yes` and `UsePreviousGroup=yes` (`:96-97`) (`UniWamp.Common.issinc:71-99`).
  No side-by-side installations.
- `ArchitecturesAllowed=x64compatible` and `ArchitecturesInstallIn64BitMode=x64compatible`
  (`UniWamp.Common.issinc:91-92`); the Delphi application remains Win32
  (`<Platform>Win32</Platform>` in `src/UniWamp.dproj`), so this is an OS/platform requirement,
  not a claim that every bundled binary is x64.
- Version identity comes from `installer/UniWamp.Version.issinc`: semantic `0.2.0-beta`, display
  `v0.2.0-beta`, numeric `0.2.0.0`. Output filenames are
  `UniWamp-0.2.0-beta-<PHP82|PHP83|PHP84|PHP85|Full>-x64.exe` (`UniWamp.Common.issinc:85`).

## Pre-installation gate sequence

The wizard validates the directory on Next (`NextButtonClick`, `wpSelectDir`,
`UniWamp.Common.issinc:555-575`) and re-validates everything in `PrepareToInstall`
(`UniWamp.Common.issinc:577-658`) before any payload file is written. The first failing gate
aborts installation with an actionable message and no mutation.

| Order | Gate | Source | Blocks when |
| --- | --- | --- | --- |
| 1 | Path syntax and length | `IsValidInstallPath` (`:307`) | Empty path, UNC/network path, path longer than 240 characters, invalid characters, trailing space or period, or protected roots. |
| 2 | Local fixed drive | `IsLocalFixedDrive` (`:420`) | Drive is network, mapped, removable, or virtual. |
| 3 | Existing ancestor exists | `ExistingAncestor` (`:435`) | No existing drive or parent folder. |
| 4 | Existing ancestor writable | `CanWriteExistingDirectory` (`:452`) | Write probe against the existing ancestor fails. |
| 5 | Profile transition | `IsAllowedProfileTransition` (`:285`) reading `HKLM64\Software\UniWamp\InstallProfile` (`:613`) | Previous profile is unsupported, or previous is `Full` and new is a single-PHP profile. |
| 6 | Interrupted recovery journal | `config\recovery\active-operation.json` exists (`:633`) | Recovery has not finished. The installer never modifies or deletes recovery state. |
| 7 | Owned-service identity markers | `logs\apache.identity` or `logs\mariadb.identity` exists (`:641`) | UniWamp services may still be running; the installer never terminates services or removes markers. |
| 8 | Locked runtime files | `FindLockedRuntimeFile` (`:485`) probes `UniWamp.exe`, `runtime\apache\bin\httpd.exe`, `runtime\mariadb\bin\mariadbd.exe`, and `runtime\php\php82|83|84|85\php.exe` with a share-none probe | A file is locked or its lock state cannot be confirmed. |

The application also blocks the installer through `AppMutex=UniWamp_SingleInstance_Mutex`
(`UniWamp.Common.issinc:93`). `CloseApplications=no` (`UniWamp.Common.issinc:94`): the installer
does not use Restart Manager, does not stop or kill UniWamp, Apache, or MariaDB (no
`taskkill`-style termination), and does not delete ownership markers.

## Profile transition matrix

Evaluated against the `InstallProfile` registry value written by the previous install
(`UniWamp.Common.issinc:183`); the value is deleted on uninstall (`uninsdeletevalue`), so a
clean reinstall starts without a previous profile.

| Previous \ New | PHP82 | PHP83 | PHP84 | PHP85 | Full |
| --- | --- | --- | --- | --- | --- |
| None (fresh) | Allowed | Allowed | Allowed | Allowed | Allowed |
| PHP82 | Allowed (reinstall) | Allowed | Allowed | Allowed | Allowed |
| PHP83 | Allowed | Allowed (reinstall) | Allowed | Allowed | Allowed |
| PHP84 | Allowed | Allowed | Allowed (reinstall) | Allowed | Allowed |
| PHP85 | Allowed | Allowed | Allowed | Allowed (reinstall) | Allowed |
| Full | **Blocked** | **Blocked** | **Blocked** | **Blocked** | Allowed (reinstall) |
| Unknown / unsupported value | **Blocked** | **Blocked** | **Blocked** | **Blocked** | **Blocked** |

Blocked transitions never mutate the installation. The diagnostic states the reason and the
recovery path (`UniWamp.Common.issinc:617-630`): back up projects and the database, uninstall
UniWamp from Settings > Apps (user state is preserved), then run the installer into the same
folder; or run the Full profile to upgrade in place. Automatic removal of Full-only runtimes or
tools on downgrade to a single-PHP profile is refused because it could delete files the user
changed.

## Upgrade scenarios

Static and fixture-simulation expectations only; none of these has been executed with a compiled
installer.

| # | Scenario | Expected behavior | Implemented protection | Relevant source location | Remaining risks | Native qualification |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Fresh installation | Wizard accepts a valid empty or new folder; copies the selected profile payload; creates user-state directories; writes `InstallProfile` and version; no previous profile required. | Path/drive/ancestor/writability gates; first run of VC++ prerequisite check; fresh selection exempt from transition gate. | `UniWamp.Common.issinc:10-40,91-99,183,307-433,534-575` | Elevation, shortcut creation, prerequisite retry/reboot codes, and payload copy behavior are unexecuted. | `NQ-46`, `NQ-47`, `NQ-48` |
| 2 | Same-profile reinstall | Same profile over an existing install is allowed; installer-owned files refreshed with `ignoreversion`; user config, templates, database data, projects, certificates, backups preserved. | Transition allows identical profile; mutable files excluded or `onlyifdoesntexist`; user-state directories `uninsneveruninstall`; no delete sections. | `UniWamp.Common.issinc:107-134,135-180,285-305,612-631` | Inno overwrite behavior for locked/changed files is unexecuted; user-modified installer-owned files may be replaced. | `NQ-49` |
| 3 | Same-profile upgrade (newer release) | Shared `AppId` upgrades the existing installation in place; updated application/runtime payload replaces old files; user state and mutable configuration remain. | Shared `AppId`, `UsePreviousAppDir=yes`, transition allows identical profile, preserved paths. | `UniWamp.Common.issinc:88-99,285-305` | Version metadata and release payload replacement not executed; running stack must be stopped first (gate 8). | `NQ-49`, `NQ-55` |
| 4 | Cross-profile upgrade (single PHP to different single PHP) | Allowed; additively installs the new single-PHP payload plus common tools; previously installed runtime files are not deleted by setup; user state preserved. | Transition allows any single-PHP to another; payload selection per wrapper; no `[InstallDelete]`/`[UninstallDelete]`. | `UniWamp.Php82.iss`..`UniWamp.Php85.iss`; `UniWamp.Common.issinc:278-305,135-180` | Old profile runtime directories remain on disk (disk growth, multiple PHP runtimes); managed by the application's PHP switch flow, not setup. Not executed. | `NQ-50` |
| 5 | Single PHP to Full | Allowed; stages all four PHP runtimes and Full-only tools in addition to common payload; user state preserved. | Transition allows single-PHP to `Full`; Full wrapper selects all four PHP runtimes and optional tools. | `installer/UniWamp.Full.iss`; `UniWamp.Common.issinc:278-305` | Tool payload conflicts and disk space not exercised; additive payload unexecuted. | `NQ-50` |
| 6 | Full to single PHP | Blocked before mutation with a diagnostic explaining that automatic downgrade could delete files, with recovery guidance (uninstall preserving state, then reinstall the target profile into the same folder). | `IsAllowedProfileTransition` returns false for `Full` to `PHP82..PHP85`; `PrepareToInstall` aborts; no file writes occur before the gate. | `UniWamp.Common.issinc:285-305,612-630` | Diagnostic presentation and actual no-mutation guarantee are unexecuted; registry value tampering or missing value falls back to fresh install. | `NQ-51` |
| 7 | Downgrade attempt (older installer over newer install, same profile) | No explicit version comparison is implemented. Same-profile downgrade is structurally allowed and would overwrite installer-owned files with the older payload while preserving user state. Full to single is blocked. | Only profile transition is checked (`InstallProfile`); user-state and mutable-file exclusions still apply. | `UniWamp.Common.issinc:285-305,612-631` | **Gap acknowledged:** older build can overwrite newer installer-owned files when run over a newer same-profile install. No installed-version comparison exists; users should not run an older installer over a newer install. | `NQ-49`, `NQ-51` |
| 8 | Populated installation directory | A valid folder that already contains unrelated files and has no prior `InstallProfile` is treated as a fresh install: payload is staged there, existing unrelated files are not deleted by setup, and protected user-state directories are created only if absent. | No transition gate for missing registry value; no `[InstallDelete]`/`[UninstallDelete]`; `onlyifdoesntexist` templates; no recursive delete. | `UniWamp.Common.issinc:107-134,278-305,612-631` | There is no empty-folder requirement; same-named files at payload paths can be overwritten, and uninstall never removes pre-existing unrelated files. Native behavior unexecuted. | `NQ-48`, `NQ-54` |
| 9 | Existing portable installation | A portable/unmanaged tree without `HKLM64\Software\UniWamp\InstallProfile` is treated as fresh; existing `config`, `httpd.conf`, `my.ini`, `data`, templates, projects, certificates, backups are preserved because they are excluded, `onlyifdoesntexist`, or `uninsneveruninstall`. | Missing previous profile is allowed as fresh; excluded mutable paths; preserved directories; no delete sections. | `UniWamp.Common.issinc:107-134,135-180,607-616` | Existing portable runtime files at payload paths may be replaced; portable tree version cannot be distinguished from a newer/older install (no registry marker). Unexecuted. | `NQ-48`, `NQ-54` |
| 10 | Installation with running services | Installation is refused before mutation: if the app holds the mutex, or owned-service identity markers exist, or runtime executables/DLLs are locked, the wizard aborts with instructions; setup never kills processes or deletes markers. | `AppMutex`, `CloseApplications=no`, gate 7 (`apache.identity`/`mariadb.identity`), gate 8 lock probe. | `UniWamp.Common.issinc:93-94,485-533,641-650`; `src/Core/Core.UniWamp.ApacheManager.pas`, `Core.UniWamp.MariaDbManager.pas` | Marker format and lock-probe behavior against real running Apache/MariaDB are unexecuted; stale markers block until resolved by the application. | `NQ-52` |
| 11 | Interrupted recovery state | Installation is refused while `config\recovery\active-operation.json` exists; the installer leaves recovery state untouched and tells the user to finish recovery in UniWamp first. | Gate 6 checks the recovery journal path; no deletion primitives in `[Code]`; `config\recovery` is `uninsneveruninstall`. | `UniWamp.Common.issinc:110,633-640`; `src/Core/Core.UniWamp.Recovery.pas` | Recovery completion through the app and the installer's blocking message are unexecuted. | `NQ-52` |
| 12 | Uninstall with existing user data | Uninstall removes installer-created files, shortcuts, and the `InstallProfile` registry value; user-state directories marked `uninsneveruninstall` survive with their contents; no recursive delete. | User-state directories are `uninsneveruninstall` (`:107-134`); there is no `[UninstallDelete]`; registry values use `uninsdeletevalue` (`:183-185`); no deletion primitives in `[Code]`. | `UniWamp.Common.issinc:107-135,182-185` | Inno uninstall behavior with `uninsneveruninstall` and shared directories is statically declared, not executed. Templates staged only with `onlyifdoesntexist` (`:141`) are not flagged `uninsneveruninstall`, so retention of setup-installed default templates at uninstall must be confirmed natively; pre-existing unrelated files in payload paths remain after uninstall. | `NQ-53` |

## Prerequisite handling

`InitializeSetup` (`UniWamp.Common.issinc:534`) checks the Apache Visual C++ runtime before
installation. When missing, the embedded `redist\vc_redist.x64.exe` (`dontcopy`,
`UniWamp.Common.issinc:136`) is extracted and run silently by `InstallRequiredApacheVisualCRuntime`
(`:221`); non-success exit codes, including reboot-required codes, produce an explicit message and
abort instead of continuing a broken install (`:255`, `:265`, `:552`). Native execution of each
retry/reboot code is deferred (`NQ-52`).

## Deferred native qualification

- `NQ-46` Inno Setup compilation of all five active profiles with `ISCC.exe`.
- `NQ-47` Compiled payload inventory per profile matches its wrapper.
- `NQ-48` Clean-machine first install with elevation, shortcuts and prerequisite path.
- `NQ-49` Same-profile reinstall and same-profile upgrade preservation.
- `NQ-50` Cross-profile additive upgrade, including single PHP to Full.
- `NQ-51` Blocked transitions (Full to single PHP, unknown previous profile, same-profile downgrade behavior).
- `NQ-52` Guarded conditions: running app/services, locked files, identity markers, recovery journal, prerequisite exit codes.
- `NQ-53` Uninstall with existing user data.
- `NQ-54` Real wizard path validation and Unicode-root installation.
- `NQ-55` Compiled installer version metadata and display identity.

## Verification recorded on this tree

- `scripts/verify-br08-installer-profiles.ps1`: 30 found, 30 passed, 0 failed.
- `scripts/verify-br08-installer-profiles.ps1 -NegativeControls`: 42 found, 42 passed, 0 failed
  (30 checks plus 12 synthetic fixture mutations; not 60 independent tests).
- `installer/build-installer.bat validate`: 30 found, 30 passed, 0 failed.
- `src/tests/UniWampTests.exe`: 361 found, 361 passed, 0 failed, 0 errored.

Not verified: Inno Setup compilation and every native installation/upgrade/uninstall item above.
