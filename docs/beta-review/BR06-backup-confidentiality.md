# BR06 Backup Confidentiality

## Default policy

`Core.UniWamp.BackupPolicy` classifies every file relative to the project root:

| Category | Examples | Included by default |
|---|---|---|
| `project-source` | `index.php`, `assets/app.js`, application source | Yes |
| `private-keys` | `*.key`, `*.pem`, `*.pfx`, `*.p12`, `*.ppk`, `*.jks`, `id_rsa*`, `id_ed25519*` | No |
| `project-configuration-credentials` | `.env`, `.env.*`, `wp-config.php`, `configuration.php`, `settings.php`, `uniwamp.json`, `.htpasswd`, `secrets.*` | No |
| `database-exports` | `*.sql`, `*.sql.gz`, `*.dump`, `*.sqlite`, `*.sqlite3`, `*.db` | No |
| `authentication-tokens` | `.git-credentials`, `auth.json`, `credentials.json`, `*.token`, `.netrc` | No |
| `ssh-credentials` | `.ssh/*`, `*.ppk` under ssh/key names | No |

`TProjectBackupService.BackupProjectWithOptions` filters every file through
`BackupPathIncludedWithOptions` and returns the count of excluded files. `BackupProject` keeps the
default policy (nothing sensitive included). Database exports, auth tokens and SSH credentials are
never included, even when the operator opts into private keys or project configuration.

## Explicit options and disclosure

- `TBackupOptions` controls `IncludePrivateKeys` and `IncludeProjectConfigSecrets`; both default
  to `False`. `Ui.UniWamp.MainForm` shows a backup options dialog for each project backup with two
  unchecked checkboxes and a warning label that updates as choices change.
- `BackupSensitiveContentWarning` returns a `WARNING: ... unencrypted form` message whenever either
  option is enabled, and a plain statement that sensitive files are excluded otherwise. The
  warning is also appended to a successful backup status message when sensitive content was
  included.
- SSL certificate files are copied when SSL is enabled; SSL key files are copied only when
  `IncludePrivateKeys` is true. Otherwise the manifest omits the key file name and records
  `privateKeyIncluded: false`.

## Manifest version 2

`ProjectBackupManifestToJson` / `WriteProjectBackupManifest` record non-secret metadata:

- `manifestVersion`: `2`
- `includedCategories`, `excludedCategories`: comma-separated category names for the chosen options
- `excludedSensitiveFileCount`: number of files skipped
- `privateKeyIncluded`, `sensitiveContentIncluded`: booleans
- `sensitiveContentWarning`: disclosure text for the chosen options
- `restoreRequirements`: statement that databases are restored separately and which sensitive
  categories were intentionally omitted

The existing archive name and SHA-256 fields are unchanged. No secret values are written to the
manifest.

## Restore behaviour

- `ReadProjectBackupManifest` treats a missing `manifestVersion` as legacy version 1 and rejects
  versions outside `1..2`. Legacy manifests default to `privateKeyIncluded: true` and the default
  excluded-category list.
- Restore refuses an existing destination project folder and existing server name, preserving
  existing destination secrets.
- The restore success message identifies intentionally omitted sensitive content
  (`excludedCategories`), repeats `restoreRequirements`, and surfaces
  `sensitiveContentWarning` when the backup intentionally contained sensitive content.

## Limitations and native qualification

- Because `.env` / `wp-config.php` and keys are excluded by default, restoring a default backup
  yields source code only; configuration and keys must be recreated or kept separately.
- Native archive/restore validation with real files containing sensitive content is deferred
  (NQ-34). Unit fixtures cover policy defaults, opt-in inclusion, disclosure text and manifest JSON;
  the full `BackupProjectWithOptions`/`RestoreProject` path was not executed against a real archive
  in this environment.
