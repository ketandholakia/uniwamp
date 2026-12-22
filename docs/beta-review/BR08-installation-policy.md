# BR08 Installation, Upgrade, and Path Policy

Date: 2026-12-22. Evidence is static installer declarations plus BR07 fixture/runtime records; no installer
was executed. Items marked "native qualification" require an actual Windows install test.

## Ownership boundary: installer-owned vs user-owned

Installer-owned (installed by `[Files]` wildcards, can be replaced/removed):
`UniWamp.exe`, `runtime\apache`, `runtime\mariadb` (except declared `data\*`/`data.bak-*` exclusions),
selected `runtime\php\phpXX`, `runtime\nodejs\node-v22.23.1-win-x64`, `runtime\tools` selected tools,
`templates\*`, `home\*`, `bin\cmder` (minus config), and `scripts\*`.

User data intended to remain user-owned: `config\` (including generated configs and any local secrets),
`www\`, `vhosts\`, `projects\`, `backups\`, `logs\`, `tmp\`, `ssl\` certificates/vhosts, external project
paths, MariaDB `data\`/`data.bak-*` data roots, recovery metadata under `src\__recovery`/state locations,
custom files added under runtime folders, and any imported PHP runtimes (including `runtime\php\php74`
when imported). `[Files]` does not list those user roots, and no `[UninstallDelete]` exists, so Inno's
default uninstall removes only files/directories it installed/logged and leaves non-empty user folders.
This is source-level expectation, not runtime proof: native uninstallation with user data present is
unverified (`NQ-46`..`NQ-55` are proposed in `BR08-operator-decisions.md`).

## Upgrade and operation scenarios (current behavior)

| Scenario | Current behavior / risk | Assessment |
|---|---|---|
| Fresh install | Elevates (`PrivilegesRequired=admin`), installs to `{userdocs}\UniWamp` by default, optionally runs VC++ redistributable in `InitializeSetup`, writes Start Menu/optional desktop shortcuts, optionally launches app | Static declarations only; no clean-machine run |
| Reinstall same profile | Same AppId; `UsePreviousAppDir=yes` reuses directory; `[Files]` has no `onlyifdoesntexist`/`ignoreversion`, so installer files overwrite matching files, including local changes under runtime/tools/templates while leaving unrelated user files | Overwrites custom runtime/config edits; installer-owned ownership unclear |
| Upgrade newer version | Same AppId, no version comparison, no AppMutex or running-stack check, no stale-file removal (`[InstallDelete]` absent); new files copy over old; old component files from previous layout remain | Stale files and running-file locks are native-qualification gaps; no downgrade warning |
| Downgrade attempt | No version guard; Inno does not block by default; older installer overwrites newer files and leaves new-only files behind | Silent downgrade possible; must be decided/tested |
| Php82 -> Php85 | Both install same base + selected PHP; destination has php85 added, php82 payload remains on disk because no old-runtime cleanup | Leftover runtime; config selection may change outside installer; no migration cleanup |
| Php85 -> Full | Adds php82/83/84, Git, Mailpit, Redis, memcached, all PHP; existing php85 overwritten; additional files added | Mostly additive; duplicate Source entries in Full are static risk |
| Full -> single PHP | Removes nothing at install time; Git/Mailpit/Redis/memcached/other PHP runtimes remain from Full | Orphaned payload; manifest/inventory no longer matches installed state |
| Existing custom PHP install | If inside app root runtime or referenced by user config, installer writes listed files only; custom runtime folder outside payload untouched; no explicit adoption/migration check | No installer awareness; preserve custom runtime paths in policy |
| Existing portable install | Same default/previous directory if app installed there; registry-less portable copy elsewhere is not discovered; user selecting same directory can overwrite installer-owned files | Two portable copies remain; data in selected tree is not wiped by [Files] except matching runtime paths |
| Install to populated directory | Inno does not detect collisions/unknown files; overwrites matching payload names, leaves others | Collision risk for user-modified `templates`, `home`, `runtime` files |
| Existing running stack | `CloseApplications=no`; no AppMutex/Restart Manager/process stop; postinstall launch may start second process; locked exe/DLL copy can fail or partially update | High risk; native test required |
| Uninstall with user data | No `[UninstallDelete]`; Inno removes installed files and empty installed directories; user files under config/www/vhosts/ssl/data remain; generated config files remain | User data preservation expected by default, but custom payload files installed by wildcard may be removed; NQ required |

Additional risks:

- `config/` is created empty and not populated by installer; generated configs and secrets live there later.
  `www/`, `vhosts/`, `projects/`, `ssl/`, `logs/`, `tmp/`, `backups/` are not installed; user files in
  `log`/`tmp` may be removed only if empty (Inno default).
- Private certificates under `ssl/` are user-owned; no installer write; ensure future update code never
  recurses into `ssl/`.
- `runtime\mariadb\data_backup` is not in the installer exclusion list, so an ignored local backup tree in the
  workspace would be copied into `{app}` if it exists at build time (see inventory).
- `runtime\mariadb\my.ini` and `runtime\apache\httpd.conf` are local config-like files included by wildcards
  and overwritten on reinstall; `config\generated` is not in `[Files]` and stays user-owned.
- Recovery metadata (BR05/BR07 recovery artifacts) is app-created outside installed file list; uninstaller
  does not know about it; installer must not delete it in future cleanup.

## Installation path policy (proposed, not yet implemented)

### Evidence status by path class

BR07 portability evidence (`BR07-encoding-contract.md`, `BR07-D-checkpoint.md`): 140/140 fixture checks across
7 roots x 5 PHP runtimes x 4 consumers, plus 7 negative controls; consumers were PHP CLI with relative
`-c "config/generated/php.ini"`, Apache `httpd.exe -t` (config test only), MariaDB `mariadbd --verbose --help`
+ `my_print_defaults` (no server start), and `cmd.exe` running generated `env.bat`.

| Path class | Status | Evidence / limitation |
|---|---|---|
| ASCII paths | Demonstrated (fixtures) | Root fixture + 35 consumer checks; live services not started |
| Spaces | Demonstrated (fixtures) | Same; quoted templates/env.bat |
| Gujarati paths | Demonstrated fixtures; CLI-only workaround | PHP relative `-c` and env.bat pass; PHP on Windows mangles `PHPRC`/absolute `-c` via ANSI code page; live Apache/MariaDB pending |
| Hindi paths | Demonstrated fixtures; CLI-only workaround | Same as above |
| Accented Unicode paths | Demonstrated fixtures; CLI-only workaround | Same; absolute/PHPRC probe returned empty |
| Parentheses | Demonstrated fixtures | env.bat echoes quote path variables (BR07-C fix) |
| Ampersands | Demonstrated fixtures | Same |
| Percent symbols | Conditional / not in 7-root matrix | Validation accepts; `env.bat` doubles `%` (`BR07-encoding-contract.md`), but no dedicated 7-root consumer result |
| Exclamation marks | Conditional / untested | Not rejected by path validation; not in 7-root matrix; cmd delayed-expansion behavior unverified |
| Long paths (>260 / extended length) | Unverified; not supported claim | No fixture/consumer evidence; PHP/Apache/MariaDB may have MAX_PATH constraints |
| Removable drives | Unverified | No installer or runtime evidence |
| Network shares / UNC paths | Unverified / likely unsupported without qualification | No tests; Apache/MariaDB/PHP path semantics and access rights untested |
| Program Files | Unsupported for normal standard-user operation as currently designed | Installer allows admin choice; app/runtime writes config, logs, tmp, MariaDB data under `{app}`; no redirection; standard user cannot write |
| User-writable installation directories | Supported default | `DefaultDirName={userdocs}\UniWamp`; app expects writable root; native service tests still pending |

Relevant consumer details:

- **PHPIniDir**: generated `httpd.conf` uses `PHPIniDir` with quoted path; Apache `httpd -t` only; actual
  Apache module load from a module path remains native qualification (`NQ-41`).
- **PHPRC / PHP CLI relative `-c`**: generated `env.bat` sets `PHPRC=<root>\config\generated`; bundled PHP
  CLI 7.4-8.5 converts PHPRC and absolute `-c` through ANSI ACP 1252 on non-ASCII roots, so verified CLI path
  is relative `-c "config/generated/php.ini"` from installation root (or actionable failure when no ASCII-safe
  relative path exists; `Core.UniWamp.ScriptEngine.pas`). Do not claim PHPRC works for Unicode roots.
- **Apache/MariaDB configuration loading**: generated files are UTF-8 no BOM with quoted path maps; only
  `httpd -t` and MariaDB option-parser help/dump consumers verified; live services are pending (`NQ-40`,
  `NQ-41`, `NQ-36`).
- **env.bat execution**: verified in disposable child `cmd.exe` for all seven roots (values and PATH
  round-trip; `chcp 65001` inside child); does not prove user double-click behavior under delayed expansion or
  `!` paths.
- Windows privilege: installer requires admin; UAC elevation grants file writes during installation only.
  Standard-user runtime operation depends on install-root permissions. No per-user mode or elevation override
  exists.

### Recommended policy (proposal for operator approval)

1. Default and supported root: local fixed-disk, user-writable directory (default
   `{userdocs}\UniWamp`), no admin-only folders; reject network/UNC, removable media, and Program Files for
   normal operation unless a future data-redirection design is implemented.
2. Validate the selected directory in installer `PrepareToInstall` (before copying files) using the same
   forbidden-character/trailing-period/trailing-space rules as `ValidatePortableWindowsPath` and a write probe;
   show an explicit message and do not rely on a late generation failure.
3. Keep Unicode paths supported at fixture level with the relative `-c`/env.bat contract; explicitly document
   percent, exclamation, long-path, removable, and network/UNC cases as not supported claims with native
   qualification pending.
4. Do not change production versioning or installer code in BR08-A; implement only after operator approval.
