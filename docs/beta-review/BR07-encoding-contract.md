# BR07 Encoding Contract

## Generated file contracts

| Generated file | Producer | Consumer | Encoding | BOM | Line endings | Path quoting | Unicode |
|---|---|---|---|---|---|---|---|
| `config/generated/httpd.conf`, `httpd-ssl.conf`, `httpd-vhosts.conf` | `ConfigGenerator` + `TemplateRenderer` | Apache 2.4 | UTF-8 | None (template BOM stripped, `AtomicWriteUtf8NoBomFile`) | Template line break (CRLF) | Paths quoted in templates; `"` rejected by path validation | Passed through as UTF-8 |
| `config/generated/php.ini` | `ConfigGenerator` + `TemplateRenderer` | PHP CLI and Apache module | UTF-8 | None | CRLF | Quoted in template | Passed through as UTF-8 |
| `config/generated/mariadb.ini` | `ConfigGenerator` | MariaDB/MySQL option parser | UTF-8 | None | CRLF | Quoted, forward slashes | Passed through as UTF-8 |
| `config/generated/env.bat` | `ConfigGenerator.GenerateEnvBat` | `cmd.exe` in a disposable child console | UTF-8 | None | CRLF | `set "NAME=value"`, `cd /d "..."`; `%` doubled to `%%`; echoed path variables wrapped in double quotes; `"` `<` `>` `|` `?` `*` and control chars rejected; trailing space/period rejected | Passed through; `chcp 65001` runs inside the child console |
| `config/uniwamp.json` | `TUniWampConfig` | UniWamp | JSON UTF-8 | None | CRLF (`TStringList`) | JSON escaping | Preserved |
| Dashboard output (`home/dashboard/*.php`) | dashboard | browser | UTF-8 | n/a | HTML | `dashboardH` escaping | Log tail scrubs invalid UTF-8 and preserves valid multibyte (Gujarati, Hindi, Japanese, emoji) |
| Windows hosts file | `HostsFileService` | Windows resolver | Original bytes preserved (UTF-16 rejected) | Original BOM preserved | Original EOL preserved; managed block uses the file's first EOL | Marker lines exact, entries `127.0.0.1 <name>` | Unmanaged non-ASCII comments preserved byte-for-byte |

## `env.bat` quoting rules

- Every `set` value is written as `set "NAME=value"`; `%` is doubled to `%%`.
- Every `echo` line that expands a path variable wraps the expansion in double quotes
  (`"%PHP_HOME%"`, `"%NODE_HOME%"`, `"%COMPOSER_HOME%"`, `"%GIT_HOME%"`, `"%UNIWAMP_DOCROOT%"`,
  `"%UNIWAMP_MARIADB_BIN%"`). `cmd.exe` expands variables before it parses the surrounding
  `if (...) else (...)` block, so unquoted expansions of roots containing `(`, `)` or `&` would
  close the block or start a second command.
- `chcp 65001 >nul` applies to the child `cmd.exe` console invoked for the session; it does not
  change the parent process environment or system settings.
- Only the generated directives are present in the file (`@echo off`, `chcp 65001 >nul`, `title`,
  `color`, `set "..."`, `if`/`else` block, `echo`, `echo.`, `cd /d "..."`); the verifier rejects any
  other line prefix before executing it.

## Apache / PHP / MariaDB path maps

- `httpd.conf` directives (`ServerRoot`, `PidFile`, `DocumentRoot`, `ErrorLog`, `CustomLog`,
  `PHPIniDir`, `IncludeOptional`, `LoadModule` for the PHP module) quote every target path.
- `php.ini` sets `extension_dir`, `upload_tmp_dir`, `sys_temp_dir` and `error_log` from the
  installation root. PHP CLI verification loads it with `-c "config/generated/php.ini"` while the
  installation root is the working directory; the generated `env.bat` sets
  `PHPRC=<root>\config\generated`.

### Known consumer limitation (Windows PHP CLI)

On this machine the bundled PHP CLI (7.4–8.5) converts `PHPRC` environment values and absolute
`-c <path>` argv through the ANSI code page (ACP 1252). For installation roots containing Devanagari
or Gujarati characters the path reaches PHP as `?` characters and the intended `php.ini` is not
loaded; an accented root passed through `PHPRC` returned empty output in a probe. The generated
`php.ini` itself is correct UTF-8 without BOM and was loaded and honoured for all seven roots (ASCII,
spaces, Gujarati, Hindi, accented Unicode, parentheses, ampersands) when PHP is started with the
relative `-c` path and the installation root as working directory, and through the generated
`env.bat` child session. This is a PHP-on-Windows CLI limitation, not a generated-configuration
defect; production `env.bat` and generated configurations were not modified for it. Apache consumes
`PHPIniDir` from `httpd.conf` (validated with `httpd -t` only; live Apache module loading remains
native qualification).
- `mariadb.ini` sets `basedir`, `datadir`, `tmpdir`, `socket`, `pid-file`, `log-error` using forward
  slashes and double quotes; the data directory is a disposable fixture directory and is never
  initialized by verification.

## Hosts managed-region rules

- Markers: `# BEGIN UniWamp Managed Hosts` and `# END UniWamp Managed Hosts` on their own lines.
- Only the byte range from the start of the BEGIN line through the end of the END line is replaced,
  using the file's detected EOL. Unmanaged bytes before and after are copied verbatim.
- No block: the block is appended after existing content, adding one EOL only when the file does not end with one.
- Malformed regions (missing/duplicate/nested/reversed markers) fail before any write or backup.
- Identical result: no rewrite, status `Hosts synced (unchanged)`.
- Before replacement the hosts file is re-read; if it differs from the pre-image the update returns
  `Hosts update conflict`, writes nothing and preserves the external change.
- Access denied returns `Hosts update requires Administrator` and a `Hosts file update failed: ...`
  message containing the original Win32 error.

## Unsupported or deferred combinations

- UTF-16 hosts files: rejected with an actionable error (no rewrite).
- Windows-invalid characters (`" < > | ? *`, control characters) and paths ending in space/period:
  rejected by `ValidatePortableWindowsPath` before generating `env.bat`.
- Spaces, Unicode (Gujarati/Hindi/accented), parentheses and `&` are accepted by validation and are
  exercised against real consumers by `scripts/verify-br07-portability.ps1` (roots: ASCII, spaces,
  Gujarati, Hindi, accented Unicode, parentheses, ampersands; consumers: PHP CLI, Apache `httpd -t`,
  MariaDB `mariadbd --verbose --help` + `my_print_defaults`, `cmd.exe` running `env.bat`).
- A missing consumer executable is reported `DEFERRED`, never `FAIL`; a bundled PHP version whose
  executable is unavailable (for example PHP 7.4 on a machine that does not ship it) is reported
  deferred without removing its compatibility.

## Consumer qualification matrix (BR07-C, 2026-12-22)

`scripts/verify-br07-portability.ps1` generated fixtures for 7 root kinds (ASCII, spaces, Gujarati,
Hindi, accented Unicode, parentheses, ampersands) x 5 PHP runtimes (php74=7.4.33, php82=8.2.32,
php83=8.3.32, php84=8.4.23, php85=8.5.8) x 4 consumers:

| Consumer | Executed | PASS | FAIL | DEFERRED | UNSUPPORTED |
|---|---|---|---|---|---|
| PHP CLI (`-c "config/generated/php.ini"`, CWD = root) | 35 | 35 | 0 | 0 | 0 |
| Apache (`httpd.exe -t -f <httpd.conf>`, server not started) | 35 | 35 | 0 | 0 | 0 |
| MariaDB (`mariadbd --verbose --help` + `my_print_defaults`; server not started, datadir not initialized) | 35 | 35 | 0 | 0 | 0 |
| `cmd.exe` running generated `env.bat` in a disposable child | 35 | 35 | 0 | 0 | 0 |

Summary: `pass=140 fail=0 deferred=0 unsupported=0`, exit 0. PHP CLI load used the relative
`-c "config/generated/php.ini"` from the installation root because of the Windows PHP CLI ANSI code
page limitation on `PHPRC`/absolute argv noted above; `env.bat` itself was verified in child `cmd.exe`
for all seven roots (environment values, PATH append preserving the parent PATH, no global code page
change, no unintended commands). No production configuration was modified.

## Verification entry points

- Byte-level generation and encoding: DUnitX `TBR07PortableFilesTests` (`TestT01`..`TestT15b`).
- Dashboard PHP compatibility, bounded logs and status: `scripts/verify-br07-dashboard.php`.
- Real-consumer path matrix: `scripts/verify-br07-portability.ps1` (fixtures generated by
  `tests/ConfigHarness.exe --generate-portability <root> <repo> <phpVersion> full`).
