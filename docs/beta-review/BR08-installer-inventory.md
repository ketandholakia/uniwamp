# BR08 Installer Source and Payload Inventory

Date: 2026-12-22. Scope: static inspection of installer sources and workspace payload. No installer was
compiled (`ISCC.exe` is absent; see `BR08-toolchain.md`). "Effective" below means static Inno preprocessor
analysis, not inspected compiled installer contents.

## Entry points and build chain

- `installer/UniWamp.Common.issinc` is the shared Inno Setup include (`[Setup]` lines 7-34, `[Languages]`
  36-37, `[Dirs]` 39-59, `[Files]` 61-154, `[Icons]`/`[Tasks]`/`[Run]` 156-164, `[Code]` 166-258).
- Wrappers: `installer/UniWamp.iss`, `UniWamp.Standard.iss`, `UniWamp.Minimum.iss`, `UniWamp.Php82.iss`,
  `UniWamp.Php83.iss`, `UniWamp.Php84.iss`, `UniWamp.Php85.iss`, `UniWamp.Full.iss`.
- `installer/build-installer.bat` is the only build entry point found. It requires Delphi `rsvars.bat`, loads
  it, requires `src\tmpbuild\bin\UniWamp.exe`, builds the app with `msbuild` only when that exe is absent,
  compiles `src\UniWampAssets.rc` only when `src\UniWampAssets.res` is absent, requires
  `installer\redist\vc_redist.x64.exe`, checks `ISCC.exe` in two standard folders then `PATH`, regenerates
  `installer/distribution-manifest.json` unconditionally, and compiles five wrappers: Php82, Php83, Php84,
  Php85 and Full. It does not compile Standard, Minimum or Generic (no Generic file exists).
- No other installer entry point, provisioning/download script, or release packaging script was found.
  `scripts/bootstrap-beta-release.ps1` does not build or publish installers; see
  `BR08-release-automation-audit.md`.

## Wrapper comparison (static preprocessor result)

`MyAppName=UniWamp`, exe `UniWamp.exe`, `MyAppVersion=0.2.0.0`, `MyAppDisplayVersion=v0.2.0-alpha`;
`OutputBaseFilename=UniWamp-{#InstallerProfileName}-Setup-{#MyAppDisplayVersion}`
(`installer/UniWamp.Common.issinc:1-5,20`).

| Wrapper | Defines in wrapper (lines 1-3) | Effective static profile | Built by build-installer.bat | Status / finding |
|---|---|---|---|---|
| `UniWamp.iss` | `InstallerProfileName "Standard"` only | No `InstallerProfile*` flag matches; Common's `InstallerProfileStandard` remap block (75-78) never fires; no PHP, no composer/wp-cli/node, no Full tools; base payload only | No | Legacy duplicate of `UniWamp.Standard.iss`; unreachable from build script |
| `UniWamp.Standard.iss` | `InstallerProfileName "Standard"` only | Same as above: no PHP runtime selected; no web tool bundle | No | Incomplete wrapper: name set but selector flag missing; not compiled |
| `UniWamp.Minimum.iss` | `InstallerProfileName "Minimum"` only | `InstallerProfileMinimum` remap block (80-83) never fires; no `InstallerProfilePhp82`; no PHP, no web tools | No | Incomplete/dormant wrapper; not compiled |
| `UniWamp.Php82.iss` | name + `InstallerProfilePhp82` | Base + Apache/MariaDB + PHP 8.2 + composer + wp-cli + node-v22.23.1; Git/Mailpit/Redis not included | Yes | Active profile |
| `UniWamp.Php83.iss` | name + `InstallerProfilePhp83` | Same with PHP 8.3 | Yes | Active profile |
| `UniWamp.Php84.iss` | name + `InstallerProfilePhp84` | Same with PHP 8.4 | Yes | Active profile |
| `UniWamp.Php85.iss` | name + `InstallerProfilePhp85` | Same with PHP 8.5 | Yes | Active profile |
| `UniWamp.Full.iss` | name + `InstallerProfileAllPhp` | Base + PHP 82/83/84/85 + composer + wp-cli + node + Git + Mailpit + Redis + memcached directory + WinSCP; duplicate Source entries for composer/wp-cli/winscp (see below) | Yes | Active profile with overlap risk |

`Common.issinc` lines 75-88 contain remap blocks for `InstallerProfileStandard` (sets Php85),
`InstallerProfileMinimum` (sets Php82) and `InstallerProfileFull` (sets AllPhp), but wrappers Standard/Minimum
never define those selector macros, and no wrapper defines `InstallerProfileName`-derived flags. Static
conclusion: Standard/Minimum would build without a PHP runtime if compiled; this is unverified by compilation
because ISCC is absent. Generic wrapper: not present (retire/no-op reference only).

## Shared installer declarations

- `[Setup]` (`installer/UniWamp.Common.issinc:7-34`): `AppId={{B1E4A0B5-...F3C1}` (one identity for every
  profile), `AppName=UniWamp`, `AppVersion={#MyAppDisplayVersion}` (`v0.2.0-alpha`),
  `DefaultDirName={userdocs}\UniWamp`, `PrivilegesRequired=admin`, `ArchitecturesAllowed=x86compatible
  x64compatible`, `ArchitecturesInstallIn64BitMode=x64compatible`, `UsePreviousAppDir=yes`,
  `UsePreviousGroup=yes`, `CloseApplications=no`, `OutputDir=Output`.
- `[Icons]`/`[Tasks]`: optional desktop icon task (`desktopicon`) and start-menu group shortcut.
- `[Run]`: post-install launch `{app}\UniWamp.exe` with `nowait postinstall skipifsilent`.
- `[Dirs]` (`installer/UniWamp.Common.issinc:39-59`): creates `{app}\config`, `{app}\config\generated`,
  `{app}\logs`, `{app}\ssl`, `{app}\tmp`, `{app}\vhosts`, `{app}\www`,
  `{app}\bin\cmder\config\profile.d`, `{app}\runtime\tools`, `{app}\runtime\tools\composer`,
  `{app}\runtime\tools\git`, `{app}\runtime\tools\putty`, `{app}\runtime\tools\wp-cli`,
  `{app}\runtime\tools\mailpit`, `{app}\runtime\tools\redis`, `{app}\runtime\tools\memcached`,
  `{app}\runtime\tools\winscp`, `{app}\runtime\nodejs`, `{app}\runtime\tools\lite-xl`,
  and `{app}\scripts`. PHP runtime directories are not listed in `[Dirs]`; they are created implicitly by
  `[Files]` DestDir entries. Single-PHP profiles therefore get empty Git/Mailpit/Redis/memcached
  folders; `Full` fills them; `memcached` has only `.gitkeep` in the workspace.
- `[Code]`: `InitializeSetup` checks/install VC++ 2015-2022 x64 runtime from `{tmp}\vc_redist.x64.exe`
  (extracted `dontcopy`), running `/install /quiet /norestart`; registry check tests `Installed=1` and reads
  `Version` without comparing it; file fallback checks `{sys}\vcruntime140.dll`. It returns false on
  failure or restart-required codes 3010/1641 with a blocking `MsgBox`. Unattended silent handling and
  reboot continuation are not coded. No license page or redistributable license text exists in the wrapper.
- No running-process/AppMutex/Restart Manager guard, no previous-version/downgrade check, no
  `[InstallDelete]`, no `[UninstallDelete]`, and no per-user privilege mode exist in the include.

## Effective intended payload by profile

Base payload (all wrappers, including Standard/Minimum if compiled): `src\tmpbuild\bin\UniWamp.exe` ->
`{app}\UniWamp.exe`; `runtime\apache\*`; `runtime\mariadb\*` excluding `data\*` and `data.bak-*`;
`templates\*`; `home\*` (Adminer + dashboard); `bin\cmder\*` excluding `bin\cmder\config\*`; Lite XL;
PuTTY `psftp.exe`; WinSCP; `scripts\*`; embedded `vc_redist.x64.exe` (temp extraction); create
`{app}\config`, `{app}\config\generated`, `{app}\logs`, `{app}\ssl`, `{app}\tmp`, `{app}\vhosts`,
`{app}\www`, `{app}\bin\cmder\config\profile.d`, `{app}\scripts`, `{app}\runtime\tools` (and its tool
subdirectories) and `{app}\runtime\nodejs` folders.

Conditional PHP/web tools: each Php8x profile adds its one PHP runtime plus composer, wp-cli and
`runtime\nodejs\node-v22.23.1-win-x64` (Common lines 90-94 or 96-100/102-106/108-112, 120-134, 150-154). Full
adds all four PHP runtimes, composer, Git, wp-cli, Mailpit, Redis, the empty memcached directory and WinSCP
(`InstallerProfileAllPhp` block lines 136-148), on top of the unconditional WinSCP entry (line 72) and the
BundledWebTools block (lines 150-154), producing two references to WinSCP (lines 72 and 147), two for
composer (lines 141 and 151) and two for wp-cli (lines 143 and 152). This duplicate-Source overlap is a
compile/native qualification item.

Per-profile effective matrix (static): Php82/83/84/85 = base + one PHP + composer/wp-cli/Node; Full = base +
all PHP 82-85 + composer/Git/wp-cli/Mailpit/Redis/memcached(empty)/WinSCP/Node; Standard/Minimum = base only
(no PHP runtime). See `docs/beta-review/inventory/BR08-installer-profiles.csv` for the per-wrapper record.

## Payload inventory highlights (workspace, 2026-12-22)

Detailed rows and sizes are in `docs/beta-review/inventory/BR08-components.csv`. Versions are from
`installer/distribution-manifest.json`; licenses are manifest metadata strings, not verified licence files.
All native tool payloads are x64 components except the Win32 UniWamp app (build-installer selects
`Platform=Win32`).

| Component | Version (manifest) | Workspace source | Profiles | Integrity metadata |
|---|---|---|---|---|
| UniWamp app | 0.2.0.0 / display v0.2.0-alpha | `src\tmpbuild\bin\UniWamp.exe` | all | manifest app + `UniWamp` component hash; currently mismatched |
| Apache | 2.4.68 | `runtime\apache` (49 files, 14.86 MB) | all | primary `bin\httpd.exe` SHA-256 |
| MariaDB | 11.8.8.0 | `runtime\mariadb` excluding `data\*`, `data.bak-*` (861 files, 303.36 MB incl. `data_backup`) | all | primary `bin\mariadbd.exe` SHA-256 |
| PHP 8.2/8.3/8.4/8.5 | 8.2.32 / 8.3.32 / 8.4.23 / 8.5.8 | `runtime\php\phpXX` (72/72/70/70 files) | matching profile / Full | primary `php.exe` SHA-256 each |
| PHP 7.4 | 7.4.33 (workspace) | `runtime\php\php74` (87 files, 67.18 MB) | none | absent from manifest and installer; optional import only |
| Node.js | 22.23.1 | `runtime\nodejs\node-v22.23.1-win-x64` (1665 files) | Php8x, Full | primary `node.exe` SHA-256 |
| Composer | 2.10.2 | `runtime\tools\composer` (704 files incl. cache/auth/config) | Php8x, Full | primary `composer.phar` only |
| Git for Windows | 2.55.0.windows.2 | `runtime\tools\git` (5863 files) | Full only | primary `cmd\git.exe` |
| PuTTY (`psftp.exe`) | 0.84 | `runtime\tools\putty` (1 file) | all | primary `psftp.exe` |
| Lite XL | `release-3.2.14-0-g8d604353a` | `runtime\tools\lite-xl` (286 files) | all | primary `lite-xl.exe` |
| Mailpit | 1.30.4 | `runtime\tools\mailpit` (2 files) | Full only | primary `mailpit.exe` |
| Redis | 8.8.0 | `runtime\tools\redis` (18 files) | Full only | primary `redis-server.exe` |
| WP-CLI | 2.12.0 | `runtime\tools\wp-cli` (2 files) | Php8x, Full | primary `wp-cli.phar` |
| WinSCP | 6.5.6 | `runtime\tools\winscp` (6 files) | all | primary `WinSCP.exe` |
| Adminer | 5.4.2 | `home\adminer` | all (inside `home\*`) | primary `index.php` |
| Cmder | 1.3.25.328 | `bin\cmder` (331 files; config excluded) | all | primary `Cmder.exe`; manifest `required=false` |
| VC++ redistributable | not recorded | `installer\redist\vc_redist.x64.exe` (25,635,768 bytes) | all (Code section) | absent from manifest; no component hash/license |
| Memcached | none | `runtime\tools\memcached` (`.gitkeep` only) | Full [Dirs]/[Files] (empty) | absent from manifest; no executable |
| OpenSSL | bundled inside Apache/PHP tree | `runtime\apache\bin\openssl.exe` (within Apache) | all (via Apache) | only Apache primary hash; no separate inventory entry |
| FreeFileSync, mkcert | none | empty directories under `runtime\tools\` | none | declared nowhere; absent payload |
| rclone | workspace present (5 files) | `runtime\tools\rclone` | none | not in installer or manifest |
| phpMyAdmin | not present | no directory found under `home/` or payload | none | not in manifest; Adminer is the bundled DB UI |
| Dashboard, templates, scripts, icon | app-owned | `home\dashboard`, `templates`, `scripts`, `src\UniWamp_Icon.ico` | all | shipped by installer, absent from manifest |
| Documentation | not shipped | `docs\` | none | not in [Files]; no documentation payload |

## Risky wildcard payload admission (workspace-only or ignored)

The installer uses wildcard directory Sources, so files present in the workspace at build time become
payload even when ignored by Git and absent from the manifest:

- `runtime\mariadb`: exclusion is `data\*,data.bak-*` (Common line 66). `runtime\mariadb\data_backup`
  (239 files, 144.03 MB, ignored/untracked) does **not** match those patterns and would be included in
  `{app}\runtime\mariadb\data_backup`. Its contents were not inspected; it is database backup-like data and
  must not be shipped.
- `runtime\mariadb\my.ini`, `runtime\apache\httpd.conf`, and `runtime\tools\winscp\WinSCP.ini` are local
  ignored files inside wildcard Sources; their content was not read. They are not listed in the manifest.
- `runtime\tools\composer` is copied as a whole directory: it currently has 704 files / 255.12 MB, including
  a `cache\` tree (698 files, 251.65 MB) and local `auth.json`/`config.json` (167 bytes and 21 bytes, contents not read).
  Only `composer.phar` is hashed in the manifest. These local Composer credentials/cache would be packed by
  the current wildcard declaration.
- `bin\cmder`: `config\*` is excluded, which is correct; `scripts\*` includes developer verification helpers
  (7 files) in the installer although docs are not shipped.
- `runtime\tools\rclone` (5 files), empty `mkcert`/`freefilesync`, and `runtime\php\php74` are not selected
  by any wrapper.

These are declaration-level findings; no installer was built to test whether Inno Setup would reject any
missing/duplicate Source or how the resulting binary differs from source declarations.
