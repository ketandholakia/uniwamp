unit Core.UniWamp.Secrets;

interface

uses
  Core.UniWamp.Paths;

function LoadMariaDbRootPassword(const Paths: TAppPaths): string;
function SaveMariaDbRootPassword(const Paths: TAppPaths; const Password: string; out ErrorMessage: string): Boolean;
function DeleteMariaDbRootPassword(const Paths: TAppPaths; out ErrorMessage: string): Boolean;
function HasMariaDbRootPassword(const Paths: TAppPaths): Boolean;

// Generic keyed secret store (DPAPI, per-Windows-user, bound to this app install).
// Used for sync profile passwords and SFTP private-key passphrases.
// Key examples: 'sync:MyProfile:password', 'sync:MyProfile:keypassphrase'.
function LoadSecret(const Paths: TAppPaths; const Key: string): string;
function SaveSecret(const Paths: TAppPaths; const Key, Value: string; out ErrorMessage: string): Boolean;
function DeleteSecret(const Paths: TAppPaths; const Key: string; out ErrorMessage: string): Boolean;
function HasSecret(const Paths: TAppPaths; const Key: string): Boolean;
function HasSecretInstallMismatch(const Paths: TAppPaths): Boolean;
function HasUnavailableMariaDbRootPassword(const Paths: TAppPaths): Boolean;

function SyncPasswordKey(const ProfileName: string): string;
function SyncKeyPassphraseKey(const ProfileName: string): string;
procedure DeleteAllSyncSecrets(const Paths: TAppPaths; const ProfileName: string);
function ConnectionPasswordKey(const ProfileName: string): string;
function ConnectionKeyPassphraseKey(const ProfileName: string): string;
function LoadConnectionPassword(const Paths: TAppPaths; const ProfileName: string): string;
function LoadConnectionKeyPassphrase(const Paths: TAppPaths; const ProfileName: string): string;
function SaveConnectionPassword(const Paths: TAppPaths; const ProfileName, Value: string;
  out ErrorMessage: string): Boolean;
function SaveConnectionKeyPassphrase(const Paths: TAppPaths; const ProfileName, Value: string;
  out ErrorMessage: string): Boolean;
procedure DeleteAllConnectionSecrets(const Paths: TAppPaths; const ProfileName: string);

type
  { BR03-R1: injectable seam over the MariaDB root-password secret so migration and
    recovery paths can be exercised deterministically without touching real storage. }
  IMariaDbSecretStore = interface
    ['{2E7C4B18-9A63-4F0D-B5D2-6A1E8C3F7B90}']
    function ReadRootPassword(const Paths: TAppPaths): string;
    function WriteRootPassword(const Paths: TAppPaths; const Password: string;
      out ErrorMessage: string): Boolean;
  end;

function CreateWindowsMariaDbSecretStore: IMariaDbSecretStore;

implementation

uses
  Winapi.Windows,
  System.Classes,
  System.Hash,
  System.IOUtils,
  System.SysUtils,
  Core.UniWamp.PortableFiles;

type
  TBytesArray = TArray<Byte>;
  PDataBlob = ^DATA_BLOB;

const
  CRYPTPROTECT_UI_FORBIDDEN = $1;

function CryptProtectData(pDataIn: PDataBlob; szDataDescr: PWideChar; pOptionalEntropy,
  pvReserved: Pointer; pPromptStruct: Pointer; dwFlags: DWORD; pDataOut: PDataBlob): BOOL; stdcall;
  external 'Crypt32.dll' name 'CryptProtectData';
function CryptUnprotectData(pDataIn: PDataBlob; ppszDataDescr: PPWideChar; pOptionalEntropy,
  pvReserved: Pointer; pPromptStruct: Pointer; dwFlags: DWORD; pDataOut: PDataBlob): BOOL; stdcall;
  external 'Crypt32.dll' name 'CryptUnprotectData';

function SecretDirectory: string;
var
  LocalAppData: string;
begin
  LocalAppData := GetEnvironmentVariable('LOCALAPPDATA');
  if LocalAppData = '' then
    LocalAppData := ExcludeTrailingPathDelimiter(TPath.GetTempPath) + '\UniWamp';
  Result := TPath.Combine(LocalAppData, 'UniWamp\secrets');
end;

function SecretFileName(const Paths: TAppPaths; const Key: string = ''): string;
var
  RootHash: string;
begin
  if Trim(Paths.AppRoot) = '' then
    Exit('');
  // Key = '' preserves the original hash formula (legacy MariaDB secret file).
  if Key = '' then
    RootHash := THashSHA2.GetHashString(LowerCase(ExpandFileName(Paths.AppRoot)))
  else
    RootHash := THashSHA2.GetHashString(LowerCase(ExpandFileName(Paths.AppRoot)) + '|' + LowerCase(Key));
  Result := TPath.Combine(SecretDirectory, RootHash + '.dat');
end;

function SecretInstallMarkerFile(const Paths: TAppPaths): string;
begin
  Result := TPath.Combine(TPath.Combine(Paths.ConfigDir, 'secrets'), 'install.hash');
end;

function CurrentAppRootHash(const Paths: TAppPaths): string;
begin
  Result := THashSHA2.GetHashString(LowerCase(ExpandFileName(Paths.AppRoot)));
end;

function ReadSecretInstallHash(const Paths: TAppPaths; out InstallHash: string): Boolean;
var
  FileName: string;
begin
  Result := False;
  InstallHash := '';
  FileName := SecretInstallMarkerFile(Paths);
  if not FileExists(FileName) then
    Exit;
  try
    InstallHash := Trim(TFile.ReadAllText(FileName, TEncoding.UTF8));
    Result := InstallHash <> '';
  except
    InstallHash := '';
  end;
end;

function WriteSecretInstallHash(const Paths: TAppPaths; out ErrorMessage: string): Boolean;
var
  FileName: string;
  MarkerDir: string;
begin
  Result := False;
  ErrorMessage := '';
  FileName := SecretInstallMarkerFile(Paths);
  MarkerDir := ExtractFileDir(FileName);
  try
    EnsureDirectory(MarkerDir);
    TFile.WriteAllText(FileName, CurrentAppRootHash(Paths), TEncoding.UTF8);
    Result := True;
  except
    on E: Exception do
      ErrorMessage := 'Secret install marker could not be written: ' + E.Message;
  end;
end;

function ProtectBytes(const PlainText: string; out ProtectedBytes: TBytesArray): Boolean;
var
  InBlob: DATA_BLOB;
  OutBlob: DATA_BLOB;
  Utf8Bytes: TBytesArray;
begin
  Result := False;
  ProtectedBytes := nil;
  Utf8Bytes := TEncoding.UTF8.GetBytes(PlainText);
  InBlob.cbData := Length(Utf8Bytes);
  if InBlob.cbData = 0 then
    InBlob.pbData := nil
  else
    InBlob.pbData := @Utf8Bytes[0];
  if not CryptProtectData(@InBlob, nil, nil, nil, nil, CRYPTPROTECT_UI_FORBIDDEN, @OutBlob) then
    Exit;
  try
    SetLength(ProtectedBytes, OutBlob.cbData);
    if OutBlob.cbData > 0 then
      Move(OutBlob.pbData^, ProtectedBytes[0], OutBlob.cbData);
    Result := True;
  finally
    LocalFree(HLOCAL(OutBlob.pbData));
  end;
end;

function UnprotectBytes(const ProtectedBytes: TBytesArray; out PlainText: string): Boolean;
var
  InBlob: DATA_BLOB;
  OutBlob: DATA_BLOB;
  Utf8Bytes: TBytesArray;
begin
  Result := False;
  PlainText := '';
  InBlob.cbData := Length(ProtectedBytes);
  if InBlob.cbData = 0 then
    InBlob.pbData := nil
  else
    InBlob.pbData := @ProtectedBytes[0];
  if not CryptUnprotectData(@InBlob, nil, nil, nil, nil, CRYPTPROTECT_UI_FORBIDDEN, @OutBlob) then
    Exit;
  try
    SetLength(Utf8Bytes, OutBlob.cbData);
    if OutBlob.cbData > 0 then
      Move(OutBlob.pbData^, Utf8Bytes[0], OutBlob.cbData);
    PlainText := TEncoding.UTF8.GetString(Utf8Bytes);
    Result := True;
  finally
    LocalFree(HLOCAL(OutBlob.pbData));
  end;
end;

function LoadMariaDbRootPassword(const Paths: TAppPaths): string;
var
  FileName: string;
  ProtectedBytes: TBytesArray;
begin
  Result := '';
  FileName := SecretFileName(Paths);
  if (FileName = '') or not FileExists(FileName) then
    Exit;
  try
    ProtectedBytes := TFile.ReadAllBytes(FileName);
    if not UnprotectBytes(ProtectedBytes, Result) then
      Result := '';
  except
    Result := '';
  end;
end;

function SaveMariaDbRootPassword(const Paths: TAppPaths; const Password: string; out ErrorMessage: string): Boolean;
var
  FileName: string;
  ProtectedBytes: TBytesArray;
  MarkerError: string;
begin
  Result := False;
  ErrorMessage := '';
  if Password = '' then
    Exit(DeleteMariaDbRootPassword(Paths, ErrorMessage));
  if not ProtectBytes(Password, ProtectedBytes) then
  begin
    ErrorMessage := 'MariaDB secret could not be protected.';
    Exit;
  end;
  FileName := SecretFileName(Paths);
  if FileName = '' then
  begin
    ErrorMessage := 'MariaDB secret file path is unavailable.';
    Exit;
  end;
  try
    EnsureDirectory(SecretDirectory);
    AtomicWriteBytesFile(FileName, ProtectedBytes, '');
    // The secret is saved; a missing marker only weakens the moved-install hint.
    if not WriteSecretInstallHash(Paths, MarkerError) then
      OutputDebugString(PChar('UniWamp: secret install marker not written: ' + MarkerError));
    Result := True;
  except
    on E: Exception do
      ErrorMessage := 'MariaDB secret could not be written: ' + E.Message;
  end;
end;

function DeleteMariaDbRootPassword(const Paths: TAppPaths; out ErrorMessage: string): Boolean;
var
  FileName: string;
begin
  Result := True;
  ErrorMessage := '';
  FileName := SecretFileName(Paths);
  if (FileName = '') or not FileExists(FileName) then
    Exit;
  try
    TFile.Delete(FileName);
  except
    on E: Exception do
    begin
      Result := False;
      ErrorMessage := 'MariaDB secret could not be deleted: ' + E.Message;
    end;
  end;
end;

function HasMariaDbRootPassword(const Paths: TAppPaths): Boolean;
begin
  Result := LoadMariaDbRootPassword(Paths) <> '';
end;

function LoadSecret(const Paths: TAppPaths; const Key: string): string;
var
  FileName: string;
  ProtectedBytes: TBytesArray;
begin
  Result := '';
  FileName := SecretFileName(Paths, Key);
  if (FileName = '') or not FileExists(FileName) then
    Exit;
  try
    ProtectedBytes := TFile.ReadAllBytes(FileName);
    if not UnprotectBytes(ProtectedBytes, Result) then
      Result := '';
  except
    Result := '';
  end;
end;

function SaveSecret(const Paths: TAppPaths; const Key, Value: string; out ErrorMessage: string): Boolean;
var
  FileName: string;
  ProtectedBytes: TBytesArray;
  MarkerError: string;
begin
  Result := False;
  ErrorMessage := '';
  if Value = '' then
    Exit(DeleteSecret(Paths, Key, ErrorMessage));
  if not ProtectBytes(Value, ProtectedBytes) then
  begin
    ErrorMessage := 'Secret could not be protected.';
    Exit;
  end;
  FileName := SecretFileName(Paths, Key);
  if FileName = '' then
  begin
    ErrorMessage := 'Secret file path is unavailable.';
    Exit;
  end;
  try
    EnsureDirectory(SecretDirectory);
    AtomicWriteBytesFile(FileName, ProtectedBytes, '');
    // The secret is saved; a missing marker only weakens the moved-install hint.
    if not WriteSecretInstallHash(Paths, MarkerError) then
      OutputDebugString(PChar('UniWamp: secret install marker not written: ' + MarkerError));
    Result := True;
  except
    on E: Exception do
      ErrorMessage := 'Secret could not be written: ' + E.Message;
  end;
end;

function DeleteSecret(const Paths: TAppPaths; const Key: string; out ErrorMessage: string): Boolean;
var
  FileName: string;
begin
  Result := True;
  ErrorMessage := '';
  FileName := SecretFileName(Paths, Key);
  if (FileName = '') or not FileExists(FileName) then
    Exit;
  try
    TFile.Delete(FileName);
  except
    on E: Exception do
    begin
      Result := False;
      ErrorMessage := 'Secret could not be deleted: ' + E.Message;
    end;
  end;
end;

function HasSecret(const Paths: TAppPaths; const Key: string): Boolean;
begin
  Result := LoadSecret(Paths, Key) <> '';
end;

function HasUnavailableMariaDbRootPassword(const Paths: TAppPaths): Boolean;
var
  FileName: string;
begin
  Result := False;
  FileName := SecretFileName(Paths);
  if (FileName = '') or not FileExists(FileName) then
    Exit;
  Result := LoadMariaDbRootPassword(Paths) = '';
end;

function HasSecretInstallMismatch(const Paths: TAppPaths): Boolean;
var
  InstallHash: string;
begin
  Result := False;
  if not ReadSecretInstallHash(Paths, InstallHash) then
    Exit;
  Result := not SameText(InstallHash, CurrentAppRootHash(Paths));
end;

function ConnectionPasswordKey(const ProfileName: string): string;
begin
  Result := 'connection:' + LowerCase(Trim(ProfileName)) + ':password';
end;

function ConnectionKeyPassphraseKey(const ProfileName: string): string;
begin
  Result := 'connection:' + LowerCase(Trim(ProfileName)) + ':keypassphrase';
end;

function SyncPasswordKey(const ProfileName: string): string;
begin
  Result := 'sync:' + LowerCase(Trim(ProfileName)) + ':password';
end;

function SyncKeyPassphraseKey(const ProfileName: string): string;
begin
  Result := 'sync:' + LowerCase(Trim(ProfileName)) + ':keypassphrase';
end;

function LoadAndMigrateSecret(const Paths: TAppPaths; const CurrentKey, LegacyKey: string): string;
var
  ErrorMessage: string;
begin
  Result := LoadSecret(Paths, CurrentKey);
  if (Result <> '') or (Trim(LegacyKey) = '') then
    Exit;
  Result := LoadSecret(Paths, LegacyKey);
  if Result = '' then
    Exit;
  if SaveSecret(Paths, CurrentKey, Result, ErrorMessage) then
    DeleteSecret(Paths, LegacyKey, ErrorMessage);
end;

function LoadConnectionPassword(const Paths: TAppPaths; const ProfileName: string): string;
begin
  Result := LoadAndMigrateSecret(Paths, ConnectionPasswordKey(ProfileName), SyncPasswordKey(ProfileName));
end;

function LoadConnectionKeyPassphrase(const Paths: TAppPaths; const ProfileName: string): string;
begin
  Result := LoadAndMigrateSecret(Paths, ConnectionKeyPassphraseKey(ProfileName),
    SyncKeyPassphraseKey(ProfileName));
end;

function SaveConnectionPassword(const Paths: TAppPaths; const ProfileName, Value: string;
  out ErrorMessage: string): Boolean;
begin
  Result := SaveSecret(Paths, ConnectionPasswordKey(ProfileName), Value, ErrorMessage);
  if Result then
    DeleteSecret(Paths, SyncPasswordKey(ProfileName), ErrorMessage);
end;

function SaveConnectionKeyPassphrase(const Paths: TAppPaths; const ProfileName, Value: string;
  out ErrorMessage: string): Boolean;
begin
  Result := SaveSecret(Paths, ConnectionKeyPassphraseKey(ProfileName), Value, ErrorMessage);
  if Result then
    DeleteSecret(Paths, SyncKeyPassphraseKey(ProfileName), ErrorMessage);
end;

procedure DeleteAllSyncSecrets(const Paths: TAppPaths; const ProfileName: string);
var
  ErrorMessage: string;
begin
  DeleteSecret(Paths, SyncPasswordKey(ProfileName), ErrorMessage);
  DeleteSecret(Paths, SyncKeyPassphraseKey(ProfileName), ErrorMessage);
end;

procedure DeleteAllConnectionSecrets(const Paths: TAppPaths; const ProfileName: string);
var
  ErrorMessage: string;
begin
  DeleteSecret(Paths, ConnectionPasswordKey(ProfileName), ErrorMessage);
  DeleteSecret(Paths, ConnectionKeyPassphraseKey(ProfileName), ErrorMessage);
  DeleteAllSyncSecrets(Paths, ProfileName);
end;

type
  TWindowsMariaDbSecretStore = class(TInterfacedObject, IMariaDbSecretStore)
  public
    function ReadRootPassword(const Paths: TAppPaths): string;
    function WriteRootPassword(const Paths: TAppPaths; const Password: string;
      out ErrorMessage: string): Boolean;
  end;

function TWindowsMariaDbSecretStore.ReadRootPassword(const Paths: TAppPaths): string;
begin
  Result := LoadMariaDbRootPassword(Paths);
end;

function TWindowsMariaDbSecretStore.WriteRootPassword(const Paths: TAppPaths;
  const Password: string; out ErrorMessage: string): Boolean;
begin
  Result := SaveMariaDbRootPassword(Paths, Password, ErrorMessage);
end;

function CreateWindowsMariaDbSecretStore: IMariaDbSecretStore;
begin
  Result := TWindowsMariaDbSecretStore.Create;
end;

end.
