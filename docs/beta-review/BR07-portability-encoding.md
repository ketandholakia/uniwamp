# BR07 Portability and Encoding Contract

## Generated file contracts

| Generated file | Producer | Consumer | Encoding | BOM | Line endings | Path quoting | Unicode |
|---|---|---|---|---|---|---|---|
| `config/generated/httpd.conf`, `httpd-ssl.conf`, `httpd-vhosts.conf` | `ConfigGenerator` + `TemplateRenderer` | Apache 2.4 | UTF-8 on disk; paths written as supplied | None (template BOM stripped, `AtomicWriteUtf8NoBomFile`) | Template `sLineBreak` (CRLF) | Paths quoted in templates; `"` rejected by path validation where used | Passed through as UTF-8; external Apache Unicode path consumption not qualified |
| `config/generated/php.ini` | `ConfigGenerator` + `TemplateRenderer` | PHP | UTF-8 | None | CRLF | Quoted in template | Passed through as UTF-8; not qualified |
| `config/generated/mariadb.ini` | `ConfigGenerator` | MariaDB/MySQL option parser | UTF-8 (was ASCII) | None | Template CRLF | Directory values wrapped in double quotes, forward slashes | Passed through as UTF-8; not qualified |
| `config/generated/env.bat` | `ConfigGenerator.GenerateEnvBat` | `cmd.exe` in its own console | UTF-8 | None | CRLF | `set "NAME=value"`; `%` doubled to `%%`; `"` `<` `>` `|` `?` `*` and control chars rejected with an actionable error; trailing space/period rejected | Passed through; script runs `chcp 65001` in its own console process only |
| `config/generated/httpd-vhosts.conf` (vhost) | `TemplateRenderer` | Apache | UTF-8 | None | CRLF | As above | As above |
| vhost starter `index.html` | `VHostManager` | browser | unchanged by BR07 | unchanged | unchanged | n/a | n/a |
| `config/uniwamp.json` | `TUniWampConfig` | UniWamp | JSON UTF-8 (BR03 behavior retained) | unchanged | unchanged | JSON escaping | Unicode preserved |
| Dashboard output (`home/dashboard/*.php`) | dashboard | browser | UTF-8 | n/a | HTML | `dashboardH` escaping | UTF-8; log tail sanitizes invalid sequences |
| Windows hosts file | `HostsFileService` | Windows resolver | Original file encoding bytes preserved (UTF-16 rejected) | Original BOM preserved | Original EOL preserved; generated managed block uses the file's first EOL | Marker lines exact, generated entries are `127.0.0.1 <name>` | Unmanaged non-ASCII comments preserved byte-for-byte |

## Hosts managed-region rules

- Markers: `# BEGIN UniWamp Managed Hosts` and `# END UniWamp Managed Hosts` on their own lines.
- Only the byte range from the start of the BEGIN line through the end of the END line is replaced,
  with the file's detected EOL for the generated block. Unmanaged bytes before and after are copied verbatim.
- No block: the block is appended after existing content, adding one EOL only when the file does not end with one.
  Empty file: block only.
- Malformed regions (missing/duplicate/nested/reversed markers) fail before any write or backup.
- Identical result: no rewrite, status `Hosts synced (unchanged)`.
- Before replacement the hosts file is re-read; if it differs from the pre-image the update returns
  `Hosts update conflict`, writes nothing and preserves the external change.
- Atomic replacement uses a flushed temporary file in the target directory followed by `AtomicReplaceFile`
  (BR05 policy). Access denied returns `Hosts update requires Administrator` and a
  `Hosts file update failed: ...` message containing the original Win32 error.

## Unsupported or deferred combinations

- UTF-16 hosts files: rejected with an actionable error (no rewrite).
- Windows-invalid characters (`" < > | ? *`, control characters) and paths ending in space/period:
  rejected by `ValidatePortableWindowsPath` before generating `env.bat`.
- Spaces, Unicode (Gujarati/Hindi/accented), parentheses, `&`, `%`, `!` and trailing backslashes are
  accepted by validation; consumer-level execution tests for each are still open (see `BR07.md`).
