# BR08-C3 — Payload exclusion policy review

Principle (per BR08-C3 direction): explicit component mappings and ownership
rules are the primary exclusion mechanism; the mandatory safety policy is a
calibrated safety net. Filename heuristics must not exclude legitimate packaged
resources, must not classify every directory named `data` as customer data, and
must distinguish repository-owned schema resources from user-generated exports.

## Exclusion pipeline (unchanged order, recalibrated rules)

1. Authoritative `payloadMapping.excludePatterns` from the dependency inventory
   (e.g. MariaDB `data/*` and `my.ini`, Apache `httpd.conf*`, Cmder `config/*`,
   Composer `cache/*|auth.json|config.json`, WinSCP `WinSCP.ini|winscp.rnd|temp/*`).
2. Mandatory safety policy (`Get-ManifestSafetyExclusionReason`), reasons:
   `private-key`, `machine-configuration` (new), `credential-file`, `user-data`,
   `recovery-artifact`, `log-file`, `temporary-file`, `git-metadata`,
   `test-executable`, plus the record-level `retired-component` and
   `mapping-exclusion`.
3. Case-insensitive destination collision detection per target stage — duplicates
   are hard errors.

## Inclusion guarantees (proven by C3 suite, fresh mixed-content fixtures)

| Legitimate resource | Case | Proof |
|---|---|---|
| MariaDB `share/*.sql` installation scripts | `runtime/mariadb/share/init.sql` | BR08C3-T18: included in payload entries |
| Authentication plugin binaries | `runtime/mariadb/lib/plugin/caching_sha2_password.dll` | BR08C3-T20: included (the C2-era `*password*` heuristic is gone) |
| Authentication-related headers | `include/mysql/server/private/password.h` (real tree) | included in the real Development payload (3115 files) |
| Lite XL `data/colors/*.lua` resources | `runtime/tools/lite-xl/data/colors/monokai.lua` | BR08C3-T22: included (the bare `data`-segment heuristic is gone) |
| PHP shipped OpenSSL support | `runtime/php/php82/extras/ssl/openssl.cnf`, `legacy.dll` | included in the real Development payload after removing the `ssl/`-directory heuristic (found by the first C3 real-tree run: exclusions 1577→1575) |
| VC++ bootstrapper | `installer/redist/vc_redist.x64.exe` | BR08C3-T24: `{tmp}` stage entry preserved with `targetStage: "tmp"` |

## Exclusion guarantees (same fixtures)

| Content to exclude | Case | Reason recorded | Proof |
|---|---|---|---|
| Actual MariaDB database directories | `runtime/mariadb/data/*` | `mapping-exclusion` (authoritative mapping) | BR08C3-T19 |
| User-created SQL exports | `home/adminer/www/myproject/index.php` (project data) | `user-data` (`www/` family) | C2 T26, BR08C3-T19 family |
| Application credentials | `runtime/tools/composer/auth.json` | `credential-file` | BR08C3-T21 |
| `.env` files | `runtime/tools/composer/.env` | `credential-file` | BR08C3-T21 |
| Private keys | `conf/ssl/server.key` | `private-key` | C2 T24 |
| User-installed certificates | `conf/ssl/server.crt` (and `*.cer`, `*.csr`) | `machine-configuration` (new reason; file-typed only — shipped `extras/ssl` support stays) | policy change proven by real-tree run |
| Real machine configuration | `httpd.conf*`, `my.ini`, `WinSCP.ini`, `config/*` | `mapping-exclusion` (authoritative mappings own machine config) | real-tree run |
| Customer projects | `www/` family at any depth | `user-data` | C2 T26 |
| Recovery journals | `recovery/rollback.journal`, `*.journal` | `recovery-artifact` | C2 T27 |
| Temporary installation files | `temp/scratch.tmp`, `*.tmp`, `*.bak*` | `temporary-file` | fixture coverage |
| Debug and test binaries | `scripts/UniWampTests.exe` (`*tests.exe`, `*test.exe`) | `test-executable` | fixture coverage |
| Build scratch directories | `src/tmpbuild` intermediates | structurally out of payload: only the exact declared artifact file is mapped; undeclared executables in the build output are hard errors (C2 T08) | C2 T08 + build pass |
| Generated observation records | `installer/integrity/staging/*` | never inside a mapped source; writing a record into a source dir is refused (overlap guard) | BR08C3-T23 |
| Git metadata | `.git/config`, `.gitignore`, `.github/*` | `git-metadata` | fixture + real-tree run (3 records) |
| Retired components (Memcached) | stale PHP82 mapping on a RETIRED record | `retired-component` | BR08C3-T25 |

## Deliberate non-rules (documented so they are not re-introduced)

- No `*.sql` filename rule: shipped schema/bootstrap SQL is distributable; user
  exports live under `data/`, `www/`, `backups/` or are `.dump`/`.rdb`/`ibdata*`.
- No `*password*` filename rule: password-hashing plugins and headers are runtime
  components.
- No bare `data` directory rule: application resources ship under `data/`.
- No `ssl`/`certs` directory rule: shipped OpenSSL support lives under
  `extras/ssl`; user certificates are file-typed (`*.crt|*.cer|*.csr`).

## Unexpected payload files cannot silently enter a release

Payload entries exist only where a dependency mapping admits them; undeclared
executables in the build output are errors; staging diagnostics cannot be written
into mapped sources; unexpected staged files fail generation; and the release
gate re-verifies every entry digest against the recorded repository source — any
file added after payload generation fails VerifyChain. Final compiled-installer
content comparison remains BR08-E (NQ-57).
