unit Core.UniWamp.SyncTypes;

interface

uses
  System.SysUtils;

const
  SYNC_DRY_RUN_DISABLED_MESSAGE =
    'Dry run is disabled for safety: UniWamp cannot perform a comparison-only run yet. ' +
    'Use the FreeFileSync preview to open a review file, or run a real synchronization with explicit confirmation.';

  // BR02/05: warning surfaced when legacy credential-bearing job files are found.
  // The files themselves are never opened, logged or deleted by UniWamp.
  SYNC_LEGACY_ARTIFACT_WARNING =
    'Warning: %d legacy FreeFileSync job file(s) possibly containing saved passwords were found in "%s". ' +
    'UniWamp does not open, use or delete them. Remove them manually; see docs/beta-review/BR02.md for the remediation procedure.';

type
  EFreeFileSyncTransportError = class(Exception);

  TSyncCredentials = record
    Protocol: string;          // 'ftp' | 'ftps' | 'sftp'
    Host: string;
    Port: Integer;
    Username: string;
    Password: string;          // may be blank for sftp key-only auth
    PrivateKeyFile: string;    // sftp only
    KeyPassphrase: string;     // sftp only
    SshHostKeyFingerprint: string;      // sftp only
    TlsCertificateFingerprint: string;   // ftps only
    PassiveMode: Boolean;      // ftp/ftps only
    IgnoreCertErrors: Boolean; // ftps only
  end;

implementation

end.
