# Connection and Sync Profiles

UniWamp separates remote access into two layers:

- Connection profiles describe how to reach a remote host.
- Sync profiles describe what to transfer, in which direction, and with which filters.

This split keeps credentials reusable across multiple sync jobs and lets one connection profile back several sync profiles.

## Connection profiles

Connection profiles store transport details:

- Name
- Protocol: `ftp`, `ftps`, or `sftp`
- Host and port
- Username
- Password
- Private key file
- Private key passphrase
- Passive mode for FTP and FTPS
- Certificate-error override for FTPS

Passwords and passphrases are stored in the Windows secret store, not in `config/uniwamp.json`.

## Sync profiles

Sync profiles define the transfer job:

- Name
- Optional linked connection profile
- Direction: upload or download
- Local path
- Remote path
- Working directory for hooks
- Pre-sync and post-sync commands
- Delete mode for mirror-style cleanup
- Dry-run default (legacy setting; dry run is disabled and ignored at execution)
- Exclude patterns

A sync profile can either:

- Use its own inline connection fields, or
- Reference a named connection profile

## Typical flow

1. Create one or more connection profiles for the remote hosts you use.
2. Create a sync profile that points at the correct local folder and remote path.
3. Pick the connection profile if you want to reuse shared credentials.
4. Review the password-free preview and confirm the real sync when prompted.
5. Run the transfer from the Sync Profiles form or from a pinned vHost action. Dry run is disabled.
6. Generated FreeFileSync job files never contain passwords or passphrases. Use an explicit
   password-free FTP or local profile; FTPS and SFTP are rejected until safe support is added.

## Notes

- Explicit password-free FTP and local synchronization are supported. FTPS and SFTP profiles are
  rejected with an explicit unsupported-transport error instead of downgrading or dropping
  verification settings.
- Legacy credential-bearing job files in `tmp\ffs` are reported without being opened; delete them
  manually and rotate affected passwords (see `docs/beta-review/BR02.md`). Detection covers
  `tmp\ffs\*.ffs_gui` and `*.ffs_batch` files whose basename does not end in a 36-character
  hexadecimal GUID (braced or unbraced); files in other folders, other extensions, and legacy
  names ending in a GUID-shaped string are not detected.
- FTP hosts and ports are validated before a job file is written: empty or malformed hosts and
  ports outside 0-65535 are rejected instead of producing a malformed URL. Profile names are
  sanitized when used in generated job and log file names so they stay inside `tmp\ffs`.
- vHost sync actions do not create, overwrite or delete entries in the configured sync-profile
  list; a user profile is never consumed as a temporary vHost helper.
- Sync jobs are executed through FreeFileSync; the installed FreeFileSync build determines available protocol and authentication options.
- WinSCP and PuTTY PSFTP are bundled for manual FTP/SFTP workflows and are not the scripted sync engine.
- Sync profiles are meant for repeated jobs, not one-off ad hoc transfers.
- The app validates local sync paths so downloads and uploads stay inside the chosen root.
