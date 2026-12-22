# BR08-B Installer Profile Matrix

Date: 2026-12-22. Source of truth: active wrappers in `installer/` and
`installer/UniWamp.Common.issinc`. Static and wrapper-simulation verification
only; no installer was compiled (`ISCC.exe` unavailable).

## Active profiles

All profiles share:
- `AppId={{B1E4A0B5-4D8E-4D2A-8D1B-9D7D2A77F3C1}`
- `DefaultDirName={userdocs}\UniWamp`, `UsePreviousAppDir=yes`, `UsePreviousGroup=yes`
- `PrivilegesRequired=admin`, `ArchitecturesAllowed=x64compatible`,
  `ArchitecturesInstallIn64BitMode=x64compatible`
- `AppMutex=UniWamp_SingleInstance_Mutex`, `CloseApplications=no`
- Version identity from `installer/UniWamp.Version.issinc`:
  semantic `0.2.0-beta`, display `v0.2.0-beta`, numeric `0.2.0.0`
- Common payload: `UniWamp.exe`, application icon, Apache, MariaDB (excluding
  local data/config), default templates (`onlyifdoesntexist`), dashboard `home`,
  Cmder (excluding `config\*`), Lite XL, PuTTY `psftp`, WinSCP (excluding
  `WinSCP.ini`, `winscp.rnd`, `temp\*`), repository scripts and
  `redist\vc_redist.x64.exe`.

| Profile | Wrapper | OutputBaseFilename | PHP runtime | Bundled web tools | Full-only tools |
|---|---|---|---|---|---|
| PHP82 | `installer/UniWamp.Php82.iss` | `UniWamp-0.2.0-beta-PHP82-x64` | `runtime\php\php82` | Composer, WP-CLI, Node.js | None |
| PHP83 | `installer/UniWamp.Php83.iss` | `UniWamp-0.2.0-beta-PHP83-x64` | `runtime\php\php83` | Composer, WP-CLI, Node.js | None |
| PHP84 | `installer/UniWamp.Php84.iss` | `UniWamp-0.2.0-beta-PHP84-x64` | `runtime\php\php84` | Composer, WP-CLI, Node.js | None |
| PHP85 | `installer/UniWamp.Php85.iss` | `UniWamp-0.2.0-beta-PHP85-x64` | `runtime\php\php85` | Composer, WP-CLI, Node.js | None |
| Full | `installer/UniWamp.Full.iss` | `UniWamp-0.2.0-beta-Full-x64` | `php82`, `php83`, `php84`, `php85` | Composer, WP-CLI, Node.js | Git, Mailpit, Redis (memcached retired by BR08-C1-R1 operator decision, 2026-12-23) |

Inno Setup appends `.exe` to `OutputBaseFilename`, producing
`UniWamp-0.2.0-beta-<PROFILE>-x64.exe`. No other active wrapper is discovered
by the verifier.

Common tool versions come from the existing installer macros and payload
trees: Composer 2.10.2, WP-CLI 2.12.0, Node.js 22.23.1; Full adds the existing
Git 2.55.0, Mailpit 1.30.4 and Redis 8.8.0 payloads; Memcached was retired from the initial beta
payload by BR08-C1-R1 (operator decision 2026-12-23; runtime launcher support unchanged).

## Retired wrappers

| Legacy wrapper | Disposition | Behavior |
|---|---|---|
| `installer/UniWamp.iss` | Retired (D03) | Explicit `#error`: retired; lists active wrappers; no payload or include. |
| `installer/UniWamp.Minimum.iss` | Retired (D03) | Same explicit `#error`; no payload or include. |
| `installer/UniWamp.Standard.iss` | Retired (D03) | Same explicit `#error`; no payload or include. |

Legacy selector macros (`InstallerProfileGeneric`, `InstallerProfileStandard`,
`InstallerProfileMinimum`, `InstallerProfilePhp82`..`Php85`,
`InstallerProfileAllPhp`, `InstallerProfileFull`) are rejected with a
conflicting/retired-selection `#error` if defined alongside
`InstallerProfileName`.

## Build entry point

```bat
installer\build-installer.bat PHP82
installer\build-installer.bat PHP83
installer\build-installer.bat PHP84
installer\build-installer.bat PHP85
installer\build-installer.bat Full
installer\build-installer.bat all
installer\build-installer.bat validate
```

`build-installer.bat validate` runs `scripts/verify-br08-installer-profiles.ps1`
without requiring ISCC, Delphi or the redistributable. `all` compiles the five
active wrappers explicitly. No profile compiles a legacy wrapper or regenerates
`installer/distribution-manifest.json`.

## Architecture note

The installer requires x64-compatible Windows. Payload inspection in BR08-A
recorded mixed binary architectures (`x64: 1052`, `x86: 96`, `not-MZ: 24`),
including the Win32 application executable and x86 utilities. D05 is therefore
implemented as an OS/platform requirement (`x64compatible`) rather than a
claim that every bundled binary is x64.
