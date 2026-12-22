# UniWamp

Current release target: `v0.2.0-beta`

UniWamp is currently preparing for a beta release. The beta is intended for early validation on Windows development machines, not for production use or unattended deployment.

UniWamp is a portable Windows WAMP dashboard built in Delphi 12.4. It controls a local Apache, MariaDB, and PHP stack from a single VCL app and keeps its runtime state inside the UniWamp folder.

## Beta Status

Target version: `v0.2.0-beta`

Beta scope:

- Portable Windows WAMP dashboard for Apache, MariaDB, PHP, local vHosts, generated config, and developer tools.
- Script catalog and installer flow for common PHP applications.
- Early release packaging and clean-machine validation.

Known beta limitations:

- Runtime binaries must be provided in the expected folders unless using a package profile that includes them.
- Clean-machine, portability, and long-running stability validation are tracked in `BETA_RELEASE_CHECKLIST.md` and the beta docs.
- The script manager is under active validation and may need catalog-specific fixes for individual upstream installers.
- The app is intended for local development only.

## What It Does

- Starts, stops, and restarts Apache
- Starts, stops, and restarts MariaDB
- Detects bundled PHP versions and lets you select the active one
- Manages enabled PHP extensions for the active PHP runtime
- Generates Apache, PHP, and MariaDB config files from UniWamp templates
- Manages local virtual hosts
- Manages FTP, FTPS, and SFTP connection profiles and project sync profiles through FreeFileSync
- Bundles WinSCP portable for manual FTP/SFTP transfers; scripted sync requires a FreeFileSync executable
- The virtual-host grid provides browser, folder, code editor, terminal, delete, and SSL actions per row
- Launches the local site, Adminer, logs, terminals, and local developer tools
- Optionally generates a self-signed SSL certificate
- Checks for basic port conflicts before startup

## Repository Layout

- `src/` - Delphi source code
- `runtime/` - bundled runtime folders for Apache, MariaDB, PHP, and optional Node.js
- `config/` - app state and generated configuration output
- `templates/` - UniWamp-owned config templates
- `www/` - default web root and vhost content
- `home/` - local app tools such as Adminer
- `ssl/` - local certificate output
- `logs/` - activity and service logs
- `tmp/` - temporary files
- `tests/` - smoke test script
- `src/assets/` - embedded PNG icon and header sources used to build the UI resource bundle

## Documentation

- MkDocs site: `mkdocs.yml`
- Start here in the repo docs: [`docs/index.md`](docs/index.md)
- Installation guide: [`docs/installation.md`](docs/installation.md)
- Usage guide: [`docs/usage.md`](docs/usage.md)
- Reference docs: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md), [`docs/CONFIG_SCHEMA.md`](docs/CONFIG_SCHEMA.md), [`docs/SYNC_PROFILES.md`](docs/SYNC_PROFILES.md), [`docs/SECURITY_AND_OPERATIONS.md`](docs/SECURITY_AND_OPERATIONS.md), [`docs/TEST_PLAN.md`](docs/TEST_PLAN.md)
- Beta support matrix: [`docs/testing/BETA_SUPPORT_MATRIX.md`](docs/testing/BETA_SUPPORT_MATRIX.md)
- Beta release checklist: [`BETA_RELEASE_CHECKLIST.md`](BETA_RELEASE_CHECKLIST.md)
- Published static site output is built into `site/` when you run `mkdocs build`

## Requirements

- Windows 10 or Windows 11 x64 for the beta target
- Delphi 12.4 to build the VCL app
- PowerShell 7 (`pwsh`) or Windows PowerShell 5.1 for the repo verification script
- Apache, MariaDB, and PHP binaries placed into the expected runtime folders
- UI icon PNGs are embedded into the EXE at build time from `src/assets`

## Defaults

The app ships with sensible defaults stored in `config/uniwamp.json`. Current defaults in the repository are:

- **HTTP port:** 8080
- **HTTPS port:** 8443
- **MariaDB port:** 3309
- **Default document root:** `www`
- **Selected PHP version:** php85
- **Selected Node version:** node-v22.23.1-win-x64
- **Terminal executable (terminalExePath):** bin\\cmder\\Cmder.exe

## Runtime Files To Provide

Place your own binaries into these locations:

- `runtime/apache/bin/httpd.exe`
- `runtime/mariadb/bin/mariadbd.exe`
- `runtime/mariadb/bin/mysqladmin.exe`
- `runtime/php/<version>/php.exe`
- `runtime/php/<version>/php8apache2_4.dll` or a compatible Apache PHP module

Optional:

- `runtime/apache/bin/openssl.exe`
- `runtime/nodejs/<version>/...`
- `bin/cmder/Cmder.exe`

Adminer should be placed at:

- `home/adminer/index.php`

## Terminal Launcher

UniWamp launches a terminal using `terminalExePath` from `config/uniwamp.json`.

Default value:

- `bin\\cmder\\Cmder.exe`

If you want a different Cmder location, update `terminalExePath` to the full path or a path relative to the UniWamp root.

The main Tools menu and tool panel also expose:

- `Open Site` to launch the local root site
- `Open Adminer` to launch Adminer when `home/adminer/index.php` exists
- `Terminal` to launch the configured terminal executable
- `Repo Terminal` to open a terminal at the UniWamp root for Git and maintenance work
- `Composer` launches the bundled `runtime\tools\composer\composer.phar` through the selected PHP runtime or `php.exe` on PATH; `WP-CLI` launches the bundled `runtime\tools\wp-cli\wp-cli.phar` the same way; `npm`, `pnpm`, and `yarn` prefer the selected Node.js runtime's bundled commands or corepack shims before falling back to PATH; `Git`, `Node`, `Mailpit`, `Redis`, `Memcached`, and `Editor` launchers use the corresponding executables when available on PATH; the editor button prefers bundled Lite XL from `runtime\tools\lite-xl\lite-xl.exe`
- `WinSCP` is bundled in `runtime\tools\winscp` for manual FTP/SFTP file transfers; UniWamp launches it with `runtime\tools\winscp\WinSCP.ini` so it stays portable
- `Update` to stage a manifest-driven package into `tmp\updates`
- The second tool row keeps the repository-oriented launchers and update action grouped together for faster maintenance work
- `Copy Report` to copy a diagnostic snapshot with paths, versions, ports, service state, and recent errors
- `Copy Activity` to copy the current activity log to the clipboard
- `Esc` to close the main window through the normal shutdown flow

The dashboard also exposes a read-only JSON status snapshot at
`home/dashboard/status.php` for local tooling and diagnostics.

## Configuration

Primary app state is stored in:

- `config/uniwamp.json`

Common settings include:

- HTTP port
- HTTPS port
- MariaDB port
- host name
- document root
- active PHP version
- active Node.js version
- SSL toggle
- virtual hosts
- connection profiles and sync profiles
- terminal executable path

Profile model:

- Connection profiles describe how to reach a remote system. They hold the host, port, protocol, username, and secret-backed credentials.
- Sync profiles describe what to transfer. They hold the local path, remote path, direction, filters, hooks, and delete behavior.
- A sync profile can point at a named connection profile or keep inline connection fields for compatibility with older layouts.
- Connection secrets live in the Windows secret store, not in `config/uniwamp.json`.
- See [`docs/SYNC_PROFILES.md`](docs/SYNC_PROFILES.md) for the full profile layout and [`docs/CONFIG_SCHEMA.md`](docs/CONFIG_SCHEMA.md) for the JSON fields.

Sync note:

- Sync jobs are generated as FreeFileSync GUI or batch jobs; the selected FreeFileSync build determines protocol and authentication support.
- WinSCP and PuTTY PSFTP remain bundled for manual FTP/SFTP workflows.
- Encrypted private-key passphrases are not supported in unattended batch runs.

Generated config files are written to:

- `config/generated/httpd.conf`
- `config/generated/httpd-ssl.conf`
- `config/generated/httpd-vhosts.conf`
- `config/generated/php.ini`
- `config/generated/mariadb.ini`
- `config/generated/env.bat`

The generated Cmder environment file exports:

- `UNIWAMP_ROOT`
- `UNIWAMP_DOCROOT`
- `UNIWAMP_MARIADB_BIN`
- `PHP_HOME`
- `PHP_BIN`
- `NODE_HOME` when a Node version is selected
- `NODE_BIN` when a Node version is selected

It switches Cmder to a green-on-black color scheme and shows the selected PHP version, Node version, working path, and MariaDB bin path when Cmder opens.

## Build

Build the app from a Delphi command prompt:

```bat
cd src
call "<Delphi>\bin\rsvars.bat"
msbuild UniWamp.dproj /t:Build /p:Config=Release /p:Platform=Win32
```

`tests\run-all.ps1` uses `pwsh` when available, or `powershell.exe` for the
installer and manifest checks if you call the helper scripts directly.

### Script catalog

UniWamp includes a JSON-driven project script catalog under `scripts/catalog.json`. Open `Help -> Scripts` to browse and run the bundled CMS and PHP framework bootstrap scripts. The reusable engine supports directory creation, downloads, ZIP extraction, recursive copies, file writes, and portable command execution. See `scripts/README.md` when adding catalog entries.
For maintainer guidance, see [`docs/SCRIPTS_MAINTENANCE.md`](docs/SCRIPTS_MAINTENANCE.md).

## Verification

Run the full local verification flow from the repository root:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\tests\run-all.ps1
```

This builds the app, builds the config harness, runs the smoke test, and runs the config assertions.
It also builds and runs the process harness for process-manager and lifecycle checks.
The process harness now also covers terminal/editor fallback ordering, runtime archive integrity checks, staged update validation, rollback, promotion, promotion rollback recovery, and workspace cleanup helpers.

## Installer

The repo includes profile-specific Inno Setup scripts:

- `installer/UniWamp.Php82.iss`
- `installer/UniWamp.Php83.iss`
- `installer/UniWamp.Php84.iss`
- `installer/UniWamp.Php85.iss`
- `installer/UniWamp.Full.iss`

To build an installer on a machine with Delphi and Inno Setup 6 installed, pass the profile:

```bat
installer\build-installer.bat PHP82
installer\build-installer.bat PHP83
installer\build-installer.bat PHP84
installer\build-installer.bat PHP85
installer\build-installer.bat Full
installer\build-installer.bat all
```

The script rebuilds `src\tmpbuild\bin\UniWamp.exe` first (set `UNIWAMP_SKIP_APP_BUILD=1` to skip the app build), then compiles the selected profile wrapper with `ISCC.exe`. It locates Inno Setup through `UNIWAMP_ISCC`, `ISCC`, `Program Files\Inno Setup 6`, or `PATH`. It does not regenerate `installer\distribution-manifest.json`.

The output names come from the version in `installer/UniWamp.Version.issinc`:

- `UniWamp-0.2.0-beta-PHP82-x64.exe`
- `UniWamp-0.2.0-beta-PHP83-x64.exe`
- `UniWamp-0.2.0-beta-PHP84-x64.exe`
- `UniWamp-0.2.0-beta-PHP85-x64.exe`
- `UniWamp-0.2.0-beta-Full-x64.exe`

To validate the installer profiles without ISCC, Delphi, or the redistributable:

```bat
installer\build-installer.bat validate
```

Profile scope:

- PHP82: Apache, MariaDB, PHP 8.2, plus bundled Composer, WP-CLI, and the Node.js runtime
- PHP83: Apache, MariaDB, PHP 8.3, plus bundled Composer, WP-CLI, and the Node.js runtime
- PHP84: Apache, MariaDB, PHP 8.4, plus bundled Composer, WP-CLI, and the Node.js runtime
- PHP85: Apache, MariaDB, PHP 8.5, plus bundled Composer, WP-CLI, and the Node.js runtime
- Full: Apache, MariaDB, PHP 8.2/8.3/8.4/8.5, bundled Composer, WP-CLI, the Node.js runtime, and the bundled developer tools (Git, Mailpit, Redis); memcached is retired from the initial beta payload
- All installer profiles also include bundled PuTTY PSFTP for manual password-auth SFTP workflows.

Each profile-specific wrapper defines only `InstallerProfileName` and includes the shared payload rules from `installer/UniWamp.Common.issinc`. The legacy entry points `installer/UniWamp.iss`, `installer/UniWamp.Minimum.iss`, and `installer/UniWamp.Standard.iss` are retired and fail with an explicit `#error`. There is no PHP 7.4 profile.

The installer packages the portable app tree into a user-writable install folder and creates the runtime directories UniWamp needs on first launch.
MariaDB system tables are generated on the first MariaDB start instead of being shipped in the installer payload. Existing configuration, database data, projects, templates, certificates, backups, and recovery state are preserved on install, upgrade, and uninstall.

## Update Model

UniWamp now includes a local staged update flow for future package management work:

1. Validate an update manifest that names the package, version, and expected SHA-256.
2. Verify the package hash before extraction.
3. Extract into a portable workspace under `tmp\updates`.
4. Write staging metadata alongside the extracted package.
5. Promote the staged workspace into the target folder with a backup of the previous target tree.
6. Clean up the workspace when the update is complete or cancelled.

Remote downloads are intentionally not part of the current flow.

Example manifest:

```json
{
  "packageFileName": "runtime.zip",
  "expectedSha256": "0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF",
  "packageVersion": "1.0.0"
}
```

Use the `Update` button in the tool panel to select the manifest, stage the package into `tmp\updates`, and record the workspace metadata before any promotion step.

## Notes

- UniWamp does not install Windows services.
- The app keeps its config and generated files inside the repository folder.
- Apache, MariaDB, and PHP are expected to be portable binaries, not system-wide installs.
- No files are copied from `uniserver-master`.

## Development documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Development plan](docs/DEVELOPMENT_PLAN.md)
- [Test and verification plan](docs/TEST_PLAN.md)
- [Security and operations checklist](docs/SECURITY_AND_OPERATIONS.md)
