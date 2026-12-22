# Installation

This guide covers a local source checkout. UniWamp is a portable Windows
application, so the repository folder is the installation root.

## Prerequisites

- Windows 10 or Windows 11 x64 for the current beta target
- Delphi 12.4 or a compatible RAD Studio version with `dcc32.exe` available on
  `PATH`
- Apache, MariaDB, and PHP binaries placed into the expected `runtime\`
  folders
- Optional: Node.js, Cmder, and other bundled developer tools when you want the
  extended launchers to work

See the [beta support matrix](testing/BETA_SUPPORT_MATRIX.md) for the current
validated desktop targets, runtime expectations, and known beta limits.

## Clone the repository

```powershell
git clone https://github.com/ketandholakia/uniwamp.git
cd uniwamp
```

## Prepare the runtime layout

UniWamp expects a portable directory structure under the repository root. The
main application creates missing folders on first launch, but the runtime
executables themselves must be provided.

Required files include:

- `runtime/apache/bin/httpd.exe`
- `runtime/mariadb/bin/mariadbd.exe`
- `runtime/mariadb/bin/mysqladmin.exe`
- `runtime/php/<version>/php.exe`
- `runtime/php/<version>/php8apache2_4.dll` or a compatible Apache PHP module

## Build the desktop app

From a Delphi command prompt:

```bat
cd src
call "<Delphi>\bin\rsvars.bat"
msbuild UniWamp.dproj /t:Build /p:Config=Release /p:Platform=Win32
```

The repo also includes build scripts and verification helpers under `src\`,
`installer\`, and `tests\`.

## Build the installers

From the repository root, pass the profile (`PHP82`, `PHP83`, `PHP84`, `PHP85`, or `Full`):

```bat
installer\build-installer.bat PHP82
```

Use `all` to compile all five active wrappers. The script rebuilds the application first (skip with `UNIWAMP_SKIP_APP_BUILD=1`), then compiles the wrapper with Inno Setup 6 (`ISCC.exe`, located via `UNIWAMP_ISCC`, `ISCC`, Program Files, or `PATH`). Outputs are named from `installer/UniWamp.Version.issinc`, for example `UniWamp-0.2.0-beta-PHP82-x64.exe`.

To run the installer-profile checks without Inno Setup, Delphi, or the redistributable:

```bat
installer\build-installer.bat validate
```

The build script does not regenerate `installer/distribution-manifest.json`; see `docs/RELEASE_PROCESS.md`. The legacy `installer/UniWamp.iss`, `UniWamp.Minimum.iss`, and `UniWamp.Standard.iss` entry points are retired and fail with an explicit `#error`.

The installer bundle includes Microsoft's official `vc_redist.x64.exe`
redistributable so the setup can install the required Visual C++ runtime when
it is missing.

## First launch

1. Start `UniWamp.exe`.
2. Let the app create or load `config\uniwamp.json`.
3. Confirm the selected PHP version and document root are valid.
4. Use the main dashboard to start Apache and MariaDB.

If you want to validate the full repo after a fresh checkout or an upgrade, run:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\tests\run-all.ps1
```

If `pwsh` is not installed, use `powershell.exe` to run the individual helper
scripts from `tests\` and `installer\`.

## Upgrade behavior

- UniWamp upgrades are in-place and keep the portable repository layout
  intact.
- `config\`, `logs\`, `ssl\`, `tmp\`, and generated configuration files stay
  inside the UniWamp folder across upgrades.
- Always rerun `tests\run-all.ps1` after an upgrade to confirm the stack still
  starts, stops, and reports state correctly.

## Paths and Unicode

UniWamp is portable, so the install root can contain spaces, Unicode characters
(Gujarati, Hindi, accented Latin) and special characters such as parentheses or `&`.
Generated Apache, PHP and MariaDB configuration files are UTF-8 without a BOM; the
generated `env.bat` sets `chcp 65001` in its child console and quotes path variables.

- Windows-invalid characters (`" < > | ? *`, control characters) and paths ending in
  a space or period are rejected with an actionable error before generation.
- The Windows hosts file is edited only inside the UniWamp managed block; BOM, line
  endings, comments and unrelated entries are preserved. UTF-16 hosts files are rejected.
- Known limitation: the bundled Windows PHP CLI converts `PHPRC` and absolute `-c`
  paths through the ANSI code page. UniWamp therefore loads the generated `php.ini` with
  a relative `-c` path for non-ASCII roots and reports an actionable error when no
  ASCII-safe relative path exists. See `docs/beta-review/BR07-encoding-contract.md`.
- The bundled dashboard is compatible with the supported PHP runtimes, including PHP 7.4.

## Optional package-specific setup

- Place Adminer at `home\adminer\index.php`.
- Put a terminal launcher at `bin\cmder\Cmder.exe` or update
  `terminalExePath`.
- Add Node.js runtimes under `runtime\nodejs\` if you use the bundled Node
  launchers.
