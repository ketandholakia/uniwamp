unit Core.UniWamp.Config;

interface

uses
  System.Generics.Collections,
  System.SyncObjs,
  System.SysUtils,
  Core.UniWamp.Paths,
  Core.UniWamp.Secrets;

function CurrentConfigSchemaVersion: Integer;

type
  { BR03-R1: injectable seam over the atomic configuration writer. Production
    code leaves this nil and keeps using AtomicWriteTextFile unchanged. }
  IConfigPersistence = interface
    ['{B4D1A7C2-5E38-4C9A-8F26-1D9B3E5C7A04}']
    function WriteTextFile(const FileName, Content: string; Encoding: TEncoding;
      const BackupFileName: string; out ErrorMessage: string): Boolean;
  end;
  TVHostEntry = record
    ServerName: string;
    ServerAliases: string;
    DocumentRoot: string;
    EnableSsl: Boolean;
    SslCertFile: string;
    SslKeyFile: string;
    PinnedSyncUploadProfile: string;
    PinnedSyncDownloadProfile: string;
    // vHost-owned sync configuration. Credentials are stored separately via DPAPI.
    SyncProtocol: string;
    SyncHost: string;
    SyncPort: Integer;
    SyncUsername: string;
    SyncPrivateKeyFile: string;
    SyncRemotePath: string;
    SyncDirection: string;
    SyncDeleteEnabled: Boolean;
    SyncVariant: string;
    SyncExcludes: TArray<string>;
  end;

  TPhpRuntime = record
    Name: string;
    Directory: string;
  end;

  TConnectionProfile = record
    Name: string;
    Protocol: string;          // 'ftp' | 'ftps' | 'sftp'
    Host: string;
    Port: Integer;
    Username: string;
    PrivateKeyFile: string;    // sftp only; empty = password auth
    SshHostKeyFingerprint: string;
    TlsCertificateFingerprint: string;
    PassiveMode: Boolean;      // ftp/ftps only
    IgnoreCertErrors: Boolean; // ftps only
  end;

  TSyncProfile = record
    Name: string;
    ConnectionProfileName: string;
    Protocol: string;          // 'ftp' | 'ftps' | 'sftp'
    Direction: string;         // 'upload' | 'download'
    Host: string;
    Port: Integer;
    Username: string;
    PrivateKeyFile: string;    // sftp only; empty = password auth
    SshHostKeyFingerprint: string;
    TlsCertificateFingerprint: string;
    PassiveMode: Boolean;      // ftp/ftps only
    IgnoreCertErrors: Boolean; // ftps only
    DefaultTestVHost: string;
    PreSyncCommand: string;
    PostSyncCommand: string;
    RemotePath: string;
    LocalPath: string;
    WorkingDirectory: string;
    DeleteEnabled: Boolean;
    DryRunByDefault: Boolean;
    Excludes: TArray<string>;
    // FreeFileSync integration (optional; empty = use built-in transport)
    SyncTool: string;     // '' (built-in) | 'freefilesync'
    SyncVariant: string;  // 'update' | 'mirror' | 'twoway'  (FreeFileSync only)
  end;
  // NOTE: Password and (for sftp) the private-key passphrase are never stored
  // in this record or in uniwamp.json. They are persisted separately, DPAPI-encrypted,
  // via Core.UniWamp.Secrets (SaveSyncSecret/LoadSyncSecret), keyed by profile Name.

  TConfigLoadState = (
    clsNotLoaded,
    clsMissingCreated,
    clsCurrent,
    clsLegacyMigrated,
    clsLegacyMigrationRequired,
    clsReadOnlyFutureSchema,
    clsRejectedLoad,
    clsLoadFailed
  );

  TUniWampConfig = class
  private
    FLock: TMultiReadExclusiveWriteSynchronizer;
    FVHosts: TList<TVHostEntry>;
    FApacheModules: TList<string>;
    FPhpVersions: TList<string>;
    FPhpExtensions: TList<string>;
    FPhpSettings: TDictionary<string, string>;
    FNodeVersions: TList<string>;
    FConnectionProfiles: TList<TConnectionProfile>;
    FSyncProfiles: TList<TSyncProfile>;
    FLoadState: TConfigLoadState;
    FLoadError: string;
    FLastMigrationFailed: Boolean;
    FPersistence: IConfigPersistence;
    FSecretStore: IMariaDbSecretStore;
    function IsWritable: Boolean;
    function SaveInternal(const Paths: TAppPaths; out ErrorMessage: string): Boolean;
    function LoadProtectedRootPassword(const Paths: TAppPaths): string;
    function SaveProtectedRootPassword(const Paths: TAppPaths; const Password: string;
      out ErrorMessage: string): Boolean;
  public
    HttpPort: Integer;
    HttpsPort: Integer;
    DatabasePort: Integer;
    HostName: string;
    DocumentRoot: string;
    SelectedPhpVersion: string;
    SelectedNodeVersion: string;
    TerminalExePath: string;
    PhpProfile: string;
    ThemeStyleName: string;
    EnableSsl: Boolean;
    StartAllOnLaunch: Boolean;
    OpenDashboardAfterStart: Boolean;
    ConfirmVHostDelete: Boolean;
    ApachePid: Cardinal;
    MariaDbPid: Cardinal;
    ApacheRunning: Boolean;
    MariaDbRunning: Boolean;
    MariaDbRootPassword: string;
    LastApacheError: string;
    LastMariaDbError: string;
    LastHostsSyncStatus: string;
    LastMigrationMessage: string;
    LastSyncUploadProfile: string;
    LastSyncDownloadProfile: string;
    property LoadState: TConfigLoadState read FLoadState;
    property Writable: Boolean read IsWritable;
    property LoadError: string read FLoadError;
    property LastMigrationFailed: Boolean read FLastMigrationFailed;
    property Persistence: IConfigPersistence read FPersistence write FPersistence;
    property SecretStore: IMariaDbSecretStore read FSecretStore write FSecretStore;
    constructor Create;
    destructor Destroy; override;
    procedure BeginRead;
    procedure EndRead;
    procedure BeginWrite;
    procedure EndWrite;
    function LoadOrCreate(const Paths: TAppPaths): Boolean;
    function Save(const Paths: TAppPaths): Boolean; overload;
    function Save(const Paths: TAppPaths; out ErrorMessage: string): Boolean; overload;
    procedure SaveRuntimeState(const Paths: TAppPaths);
    procedure LoadRuntimeState(const Paths: TAppPaths);
    procedure SetDefaults(const Paths: TAppPaths);
    procedure ReplaceApacheModules(const Modules: TArray<string>);
    function ApacheModules: TArray<string>;
    procedure ReplacePhpVersions(const Versions: TArray<string>);
    function PhpVersions: TArray<string>;
    procedure ReplacePhpExtensions(const Extensions: TArray<string>);
    function PhpExtensions: TArray<string>;
    function PhpSettingValue(const Name, DefaultValue: string): string;
    procedure SetPhpSettingValue(const Name, Value: string);
    procedure ReplaceNodeVersions(const Versions: TArray<string>);
    function NodeVersions: TArray<string>;
    function ConnectionProfiles: TArray<TConnectionProfile>;
    procedure ReplaceConnectionProfiles(const Items: TArray<TConnectionProfile>);
    procedure AddOrUpdateConnectionProfile(const Item: TConnectionProfile);
    procedure DeleteConnectionProfile(const Name: string);
    function SyncProfiles: TArray<TSyncProfile>;
    procedure ReplaceSyncProfiles(const Items: TArray<TSyncProfile>);
    procedure AddOrUpdateSyncProfile(const Item: TSyncProfile);
    procedure DeleteSyncProfile(const Name: string);
    function VHosts: TArray<TVHostEntry>;
    procedure ReplaceVHosts(const Items: TArray<TVHostEntry>);
    procedure AddOrUpdateVHost(const Item: TVHostEntry);
    procedure DeleteVHost(const ServerName: string);
  end;

function MakePortableRelativePath(const FullPath, AppRoot: string): string;

implementation

uses
  System.Classes,
  System.IOUtils,
  System.StrUtils,
  System.JSON,
  Core.UniWamp.AtomicFile;

const
  CurrentConfigVersion = 3;
  SecretPortabilityHint =
    'Protected secrets are bound to this UniWamp installation. If you moved the app folder or copied ' +
    'the install to another machine, re-enter the MariaDB root password and sync credentials.';

function CurrentConfigSchemaVersion: Integer;
begin
  Result := CurrentConfigVersion;
end;

function TryGetStrictConfigVersion(Root: TJSONObject; out Version: Integer;
  out Problem: string): Boolean;
var
  Value: TJSONValue;
  Number: TJSONNumber;
  FloatValue: Double;
begin
  Result := False;
  Version := 0;
  Problem := '';
  Value := Root.GetValue('configVersion');
  if not Assigned(Value) then
  begin
    Result := True;
    Exit;
  end;
  if not (Value is TJSONNumber) then
  begin
    Problem := 'configVersion is not a number';
    Exit;
  end;
  Number := TJSONNumber(Value);
  FloatValue := Number.AsDouble;
  if (FloatValue < 1) or (Frac(FloatValue) <> 0) or (FloatValue > MaxInt) then
  begin
    Problem := Format('configVersion %s is invalid', [Number.ToString]);
    Exit;
  end;
  Version := Trunc(FloatValue);
  Result := True;
end;

function ConfigJsonHasLegacyCredentialKey(Root: TJSONObject): Boolean;
var
  Value: TJSONValue;
begin
  Value := Root.GetValue('mariaDbRootPassword');
  Result := Assigned(Value);
end;

function ConfigJsonHasNonEmptyLegacyCredential(Root: TJSONObject): Boolean;
var
  Value: TJSONValue;
begin
  Result := False;
  Value := Root.GetValue('mariaDbRootPassword');
  if Value is TJSONString then
    Result := TJSONString(Value).Value <> ''
  else
    Result := Assigned(Value) and not (Value is TJSONNull);
end;

function InspectOnDiskConfig(const Paths: TAppPaths; out Version: Integer;
  out HasLegacyCredential: Boolean; out Problem: string): Boolean;
var
  Text: string;
  ParsedValue: TJSONValue;
  ParsedRoot: TJSONObject;
begin
  Result := False;
  Version := 0;
  HasLegacyCredential := False;
  Problem := '';
  if not FileExists(Paths.AppConfigFile) then
  begin
    Result := True;
    Exit;
  end;
  try
    Text := TFile.ReadAllText(Paths.AppConfigFile, TEncoding.UTF8);
  except
    on E: Exception do
    begin
      Problem := 'existing configuration could not be read: ' + E.Message;
      Exit;
    end;
  end;
  ParsedValue := TJSONObject.ParseJSONValue(Text);
  if ParsedValue = nil then
  begin
    Problem := 'existing configuration is not valid JSON';
    Exit;
  end;
  try
    if not (ParsedValue is TJSONObject) then
    begin
      Problem := 'existing configuration root is not a JSON object';
      Exit;
    end;
    ParsedRoot := TJSONObject(ParsedValue);
    if not TryGetStrictConfigVersion(ParsedRoot, Version, Problem) then
      Exit;
    if Version > CurrentConfigVersion then
    begin
      Problem := Format(
        'existing configuration uses schema version %d, newer than supported version %d',
        [Version, CurrentConfigVersion]);
      Version := 0;
      Exit;
    end;
    HasLegacyCredential := ConfigJsonHasNonEmptyLegacyCredential(ParsedRoot);
    Result := True;
  finally
    ParsedValue.Free;
  end;
end;

function FileContainsLegacyCredential(const FileName: string): Boolean;
var
  Text: string;
  ParsedValue: TJSONValue;
begin
  Result := False;
  if not FileExists(FileName) then
    Exit;
  try
    Text := TFile.ReadAllText(FileName, TEncoding.UTF8);
    ParsedValue := TJSONObject.ParseJSONValue(Text);
    if ParsedValue = nil then
    begin
      Result := Pos('"mariaDbRootPassword"', Text) > 0;
      Exit;
    end;
    try
      Result := (ParsedValue is TJSONObject) and
        ConfigJsonHasNonEmptyLegacyCredential(TJSONObject(ParsedValue));
    finally
      ParsedValue.Free;
    end;
  except
    Result := False;
  end;
end;

function NormalizePortablePath(const PathValue: string): string;
begin
  Result := StringReplace(PathValue, '/', '\', [rfReplaceAll]);
end;

function MakePortableRelativePath(const FullPath, AppRoot: string): string;
var
  NormFull: string;
  NormRoot: string;
begin
  if Trim(FullPath) = '' then
    Exit('');
  NormFull := ExcludeTrailingPathDelimiter(ExpandFileName(NormalizePortablePath(FullPath)));
  NormRoot := IncludeTrailingPathDelimiter(ExpandFileName(NormalizePortablePath(AppRoot)));
  if SameText(NormFull, ExcludeTrailingPathDelimiter(NormRoot)) then
    Exit('.');
  if StartsText(NormRoot, NormFull) then
    Result := Copy(NormFull, Length(NormRoot) + 1, MaxInt)
  else
    Result := NormFull;
end;

function ResolveConfiguredPath(const PathValue, AppRoot: string): string;
begin
  Result := NormalizePortablePath(PathValue);
  if (Result <> '') and not TPath.IsPathRooted(Result) then
    Result := TPath.Combine(AppRoot, Result);
end;

function IsValidTcpPort(const Port: Integer): Boolean;
begin
  Result := (Port >= 1) and (Port <= 65535);
end;

function ReplacePathPrefix(const PathValue, OldPrefix, NewPrefix: string): string;
var
  PathText: string;
  OldText: string;
  NewText: string;
  TailText: string;
begin
  Result := PathValue;
  if (PathValue = '') or (OldPrefix = '') or (NewPrefix = '') then
    Exit;

  PathText := IncludeTrailingPathDelimiter(NormalizePortablePath(PathValue));
  OldText := IncludeTrailingPathDelimiter(NormalizePortablePath(OldPrefix));
  if not SameText(Copy(PathText, 1, Length(OldText)), OldText) then
    Exit;

  NewText := ExcludeTrailingPathDelimiter(NormalizePortablePath(NewPrefix));
  TailText := Copy(PathText, Length(OldText) + 1, MaxInt);
  Result := NewText;
  if TailText <> '' then
    Result := TPath.Combine(Result, TailText);
  Result := ExcludeTrailingPathDelimiter(Result);
end;

function TryExtractLegacyRoot(const PathValue, AnchorName: string; out LegacyRoot: string): Boolean;
var
  PathText: string;
begin
  Result := False;
  LegacyRoot := '';
  if (PathValue = '') or not TPath.IsPathRooted(PathValue) then
    Exit;

  PathText := ExcludeTrailingPathDelimiter(NormalizePortablePath(PathValue));
  // Only the canonical UniWamp layout is accepted: the value must END with the
  // anchor folder (for example <root>\www). Matching an arbitrary interior
  // "\www\", "\bin\" or "\ssl\" segment is unsafe because an external project
  // folder can legitimately contain a directory with that name, which would
  // otherwise be misread as the previous UniWamp root.
  if SameText(ExtractFileName(PathText), AnchorName) then
  begin
    LegacyRoot := ExtractFileDir(PathText);
    Result := LegacyRoot <> '';
  end;
end;

function ReadStringOrDefault(const Json: TJSONObject; const Name, DefaultValue: string): string;
var
  Value: TJSONValue;
begin
  Value := Json.GetValue(Name);
  if Assigned(Value) then
    Result := Value.Value
  else
    Result := DefaultValue;
end;

function ReadIntegerOrDefault(const Json: TJSONObject; const Name: string; DefaultValue: Integer): Integer;
var
  Value: TJSONValue;
begin
  Value := Json.GetValue(Name);
  if Assigned(Value) and TryStrToInt(Value.Value, Result) then
    Exit;
  Result := DefaultValue;
end;

function ReadBooleanOrDefault(const Json: TJSONObject; const Name: string; DefaultValue: Boolean): Boolean;
var
  Value: TJSONValue;
begin
  Value := Json.GetValue(Name);
  if Assigned(Value) and SameText(Value.Value, 'true') then
    Exit(True);
  if Assigned(Value) and SameText(Value.Value, 'false') then
    Exit(False);
  Result := DefaultValue;
end;

function ReadConfigVersionOrDefault(const Json: TJSONObject; DefaultValue: Integer): Integer;
begin
  Result := ReadIntegerOrDefault(Json, 'configVersion', DefaultValue);
end;

function ReadObjectOrNil(const Json: TJSONObject; const Name: string): TJSONObject;
var
  Value: TJSONValue;
begin
  Result := nil;
  Value := Json.GetValue(Name);
  if Value is TJSONObject then
    Result := TJSONObject(Value);
end;

function ReadArrayOrNil(const Json: TJSONObject; const Name: string): TJSONArray;
var
  Value: TJSONValue;
begin
  Result := nil;
  Value := Json.GetValue(Name);
  if Value is TJSONArray then
    Result := TJSONArray(Value);
end;

function NormalizeSyncProfile(const Profile: TSyncProfile): TSyncProfile;
var
  I: Integer;
  NormalizedExcludes: TList<string>;
  Value: string;
begin
  Result := Profile;
  Result.Name := Trim(Profile.Name);
  Result.ConnectionProfileName := Trim(Profile.ConnectionProfileName);
  Result.Protocol := LowerCase(Trim(Profile.Protocol));
  Result.Direction := LowerCase(Trim(Profile.Direction));
  Result.Host := Trim(Profile.Host);
  Result.Username := Trim(Profile.Username);
  Result.PrivateKeyFile := Trim(Profile.PrivateKeyFile);
  Result.SshHostKeyFingerprint := Trim(Profile.SshHostKeyFingerprint);
  Result.TlsCertificateFingerprint := Trim(Profile.TlsCertificateFingerprint);
  Result.DefaultTestVHost := Trim(Profile.DefaultTestVHost);
  Result.PreSyncCommand := Trim(Profile.PreSyncCommand);
  Result.PostSyncCommand := Trim(Profile.PostSyncCommand);
  Result.RemotePath := Trim(Profile.RemotePath);
  Result.LocalPath := Trim(Profile.LocalPath);
  Result.WorkingDirectory := Trim(Profile.WorkingDirectory);
  Result.SyncTool := LowerCase(Trim(Profile.SyncTool));
  Result.SyncVariant := LowerCase(Trim(Profile.SyncVariant));
  if Result.Port <= 0 then
  begin
    if Result.Protocol = 'sftp' then
      Result.Port := 22
    else
      Result.Port := 21;
  end;

  NormalizedExcludes := TList<string>.Create;
  try
    for I := Low(Profile.Excludes) to High(Profile.Excludes) do
    begin
      Value := Trim(Profile.Excludes[I]);
      if Value <> '' then
        NormalizedExcludes.Add(Value);
    end;
    Result.Excludes := NormalizedExcludes.ToArray;
  finally
    NormalizedExcludes.Free;
  end;
end;

function NormalizeConnectionProfile(const Profile: TConnectionProfile): TConnectionProfile;
begin
  Result := Profile;
  Result.Name := Trim(Profile.Name);
  Result.Protocol := LowerCase(Trim(Profile.Protocol));
  Result.Host := Trim(Profile.Host);
  Result.Username := Trim(Profile.Username);
  Result.PrivateKeyFile := Trim(Profile.PrivateKeyFile);
  Result.SshHostKeyFingerprint := Trim(Profile.SshHostKeyFingerprint);
  Result.TlsCertificateFingerprint := Trim(Profile.TlsCertificateFingerprint);
  if Result.Port <= 0 then
  begin
    if Result.Protocol = 'sftp' then
      Result.Port := 22
    else
      Result.Port := 21;
  end;
end;

constructor TUniWampConfig.Create;
begin
  inherited Create;
  FLock := TMultiReadExclusiveWriteSynchronizer.Create;
  FVHosts := TList<TVHostEntry>.Create;
  FApacheModules := TList<string>.Create;
  FPhpVersions := TList<string>.Create;
  FPhpExtensions := TList<string>.Create;
  FPhpSettings := TDictionary<string, string>.Create;
  FNodeVersions := TList<string>.Create;
  FConnectionProfiles := TList<TConnectionProfile>.Create;
  FSyncProfiles := TList<TSyncProfile>.Create;
end;

destructor TUniWampConfig.Destroy;
begin
  FConnectionProfiles.Free;
  FSyncProfiles.Free;
  FNodeVersions.Free;
  FPhpSettings.Free;
  FPhpExtensions.Free;
  FPhpVersions.Free;
  FApacheModules.Free;
  FVHosts.Free;
  FLock.Free;
  inherited;
end;

procedure TUniWampConfig.BeginRead;
begin
  FLock.BeginRead;
end;

procedure TUniWampConfig.EndRead;
begin
  FLock.EndRead;
end;

procedure TUniWampConfig.BeginWrite;
begin
  FLock.BeginWrite;
end;

procedure TUniWampConfig.EndWrite;
begin
  FLock.EndWrite;
end;

procedure TUniWampConfig.SetDefaults(const Paths: TAppPaths);
const
  DefaultApacheModules: array[0..18] of string = (
    'mod_access_compat.so',
    'mod_alias.so',
    'mod_auth_basic.so',
    'mod_authn_core.so',
    'mod_authn_file.so',
    'mod_authz_core.so',
    'mod_authz_host.so',
    'mod_authz_user.so',
    'mod_dir.so',
    'mod_env.so',
    'mod_headers.so',
    'mod_include.so',
    'mod_log_config.so',
    'mod_mime.so',
    'mod_rewrite.so',
    'mod_setenvif.so',
    'mod_ssl.so',
    'mod_socache_shmcb.so',
    'mod_unixd.so'
  );
  DefaultPhpExtensions: array[0..14] of string = (
    'php_bz2.dll',
    'php_curl.dll',
    'php_exif.dll',
    'php_fileinfo.dll',
    'php_gd.dll',
    'php_gettext.dll',
    'php_intl.dll',
    'php_mbstring.dll',
    'php_mysqli.dll',
    'php_opcache.dll',
    'php_openssl.dll',
    'php_pdo_mysql.dll',
    'php_pdo_sqlite.dll',
    'php_sqlite3.dll',
    'php_zip.dll'
  );
var
  Item: string;
  procedure SetPhpSettingDefault(const Name, Value: string);
  begin
    FPhpSettings.AddOrSetValue(Name, Value);
  end;
begin
  HttpPort := 8080;
  HttpsPort := 8443;
  DatabasePort := 3307;
  HostName := 'localhost';
  DocumentRoot := Paths.WwwDir;
  SelectedPhpVersion := 'php83';
  SelectedNodeVersion := '';
  PhpProfile := 'development';
  EnableSsl := False;
  StartAllOnLaunch := False;
  OpenDashboardAfterStart := True;
  ConfirmVHostDelete := True;
  TerminalExePath := 'bin\cmder\Cmder.exe';
  ApachePid := 0;
  MariaDbPid := 0;
  ApacheRunning := False;
  MariaDbRunning := False;
  LastApacheError := '';
  LastMariaDbError := '';
  LastHostsSyncStatus := 'Hosts status unknown';
  LastMigrationMessage := '';
  LastSyncUploadProfile := '';
  LastSyncDownloadProfile := '';
  MariaDbRootPassword := '';
  ThemeStyleName := '';
  FVHosts.Clear;
  FConnectionProfiles.Clear;
  FSyncProfiles.Clear;
  FApacheModules.Clear;
  for Item in DefaultApacheModules do
    FApacheModules.Add(Item);
  FPhpVersions.Clear;
  FPhpVersions.Add('php83');
  FPhpVersions.Add('php84');
  FPhpExtensions.Clear;
  for Item in DefaultPhpExtensions do
    FPhpExtensions.Add(Item);

  FPhpSettings.Clear;
  SetPhpSettingDefault('display_errors', 'On');
  SetPhpSettingDefault('error_reporting', 'E_ALL');
  SetPhpSettingDefault('log_errors', 'On');
  SetPhpSettingDefault('short_open_tag', 'Off');
  SetPhpSettingDefault('expose_php', 'Off');
  SetPhpSettingDefault('memory_limit', '256M');
  SetPhpSettingDefault('upload_max_filesize', '32M');
  SetPhpSettingDefault('post_max_size', '32M');
  SetPhpSettingDefault('max_execution_time', '120');
  SetPhpSettingDefault('max_input_vars', '3000');
  FLoadError := '';
  FLastMigrationFailed := False;
  if FileExists(Paths.AppConfigFile) then
  begin
    FLoadState := clsNotLoaded;
    FLoadError := Format(
      'Configuration file %s already exists; default initialization did not authorize overwriting it.',
      [Paths.AppConfigFile]);
  end
  else
  begin
    FLoadState := clsMissingCreated;
  end;
end;

function TUniWampConfig.LoadOrCreate(const Paths: TAppPaths): Boolean;
var
  JsonText: string;
  Root: TJSONObject;
  ParsedValue: TJSONValue;
  PhpArray: TJSONArray;
  PhpExtensionsArray: TJSONArray;
  PhpSettingsObject: TJSONObject;
  VHostArray: TJSONArray;
  SyncProfilesArray: TJSONArray;
  ConnectionProfilesArray: TJSONArray;
  ExcludesArray: TJSONArray;
  I: Integer;
  J: Integer;
  Entry: TVHostEntry;
  ConnectionProfile: TConnectionProfile;
  SyncProfile: TSyncProfile;
  Obj: TJSONObject;
  OldAppRoot: string;
  LegacyRootFound: Boolean;
  HadRelativePath: Boolean;
  Migrated: Boolean;
  MigratedCount: Integer;
  OriginalValue: string;
  UpdatedValue: string;
  InvalidConfigFile: string;
  SecretError: string;
  LegacyPasswordValue: TJSONValue;
  Version: Integer;
  VersionProblem: string;
  ProtectedPassword: string;
  LoadedBefore: Boolean;
begin
  Result := False;
  LoadedBefore := FLoadState in [clsMissingCreated, clsCurrent, clsLegacyMigrated];
  LastMigrationMessage := '';
  FLoadError := '';
  FLastMigrationFailed := False;
  if not LoadedBefore then
  begin
    SetDefaults(Paths);
    FLoadError := '';
    FLoadState := clsNotLoaded;
  end;

  if not FileExists(Paths.AppConfigFile) then
  begin
    FLoadState := clsMissingCreated;
    if not SaveInternal(Paths, SecretError) then
    begin
      FLoadState := clsLoadFailed;
      FLoadError := Format(
        'Configuration file %s could not be created: %s',
        [Paths.AppConfigFile, SecretError]);
      Exit(False);
    end;
    Result := True;
    Exit;
  end;

  InvalidConfigFile := Paths.AppConfigFile + '.invalid';
  try
    JsonText := TFile.ReadAllText(Paths.AppConfigFile, TEncoding.UTF8);
  except
    on E: Exception do
    begin
      FLoadState := clsLoadFailed;
      FLoadError := Format(
        'Configuration file %s could not be read and was not modified: %s',
        [Paths.AppConfigFile, E.Message]);
      Exit(False);
    end;
  end;

  ParsedValue := nil;
  try
    ParsedValue := TJSONObject.ParseJSONValue(JsonText);
  except
    on E: Exception do
      ParsedValue := nil;
  end;

  if ParsedValue = nil then
  begin
    try
      TFile.Copy(Paths.AppConfigFile, InvalidConfigFile, True);
    except
      on E: Exception do ;
    end;
    FLoadState := clsRejectedLoad;
    FLoadError := Format(
      'Configuration file %s contains malformed JSON and was left unchanged. ' +
      'Fix or restore the file, then restart UniWamp. Configuration saving is disabled.',
      [Paths.AppConfigFile]);
    Exit(False);
  end;

  if not (ParsedValue is TJSONObject) then
  begin
    ParsedValue.Free;
    try
      TFile.Copy(Paths.AppConfigFile, InvalidConfigFile, True);
    except
      on E: Exception do ;
    end;
    FLoadState := clsRejectedLoad;
    FLoadError := Format(
      'Configuration file %s has an unsupported root structure (expected a JSON object) and was left unchanged. ' +
      'Fix or restore the file, then restart UniWamp. Configuration saving is disabled.',
      [Paths.AppConfigFile]);
    Exit(False);
  end;

  Root := TJSONObject(ParsedValue);
  if not TryGetStrictConfigVersion(Root, Version, VersionProblem) then
  begin
    Root.Free;
    FLoadState := clsRejectedLoad;
    FLoadError := Format(
      'Configuration file %s has an invalid configuration version (%s) and was left unchanged. ' +
      'Fix or restore the file, then restart UniWamp. Configuration saving is disabled.',
      [Paths.AppConfigFile, VersionProblem]);
    Exit(False);
  end;

  if Version > CurrentConfigVersion then
  begin
    Root.Free;
    FLoadState := clsReadOnlyFutureSchema;
    FLoadError := Format(
      'Configuration file %s uses schema version %d, but this UniWamp build supports up to version %d. ' +
      'The file was left unchanged and is read-only; use a newer UniWamp build or restore an older configuration.',
      [Paths.AppConfigFile, Version, CurrentConfigVersion]);
    Exit(False);
  end;

  if Version < CurrentConfigVersion then
    FLoadState := clsLegacyMigrationRequired
  else
    FLoadState := clsCurrent;

  try
    HttpPort := ReadIntegerOrDefault(Root, 'httpPort', HttpPort);
    HttpsPort := ReadIntegerOrDefault(Root, 'httpsPort', HttpsPort);
    DatabasePort := ReadIntegerOrDefault(Root, 'databasePort', DatabasePort);
    HostName := ReadStringOrDefault(Root, 'hostName', HostName);
    DocumentRoot := ReadStringOrDefault(Root, 'documentRoot', DocumentRoot);
    SelectedPhpVersion := ReadStringOrDefault(Root, 'selectedPhpVersion', SelectedPhpVersion);
    SelectedNodeVersion := ReadStringOrDefault(Root, 'selectedNodeVersion', SelectedNodeVersion);
    TerminalExePath := ReadStringOrDefault(Root, 'terminalExePath', TerminalExePath);
    PhpProfile := ReadStringOrDefault(Root, 'phpProfile', PhpProfile);
    ThemeStyleName := ReadStringOrDefault(Root, 'themeStyleName', ThemeStyleName);
    EnableSsl := ReadBooleanOrDefault(Root, 'enableSsl', EnableSsl);
    StartAllOnLaunch := ReadBooleanOrDefault(Root, 'startAllOnLaunch', StartAllOnLaunch);
    OpenDashboardAfterStart := ReadBooleanOrDefault(Root, 'openDashboardAfterStart', OpenDashboardAfterStart);
    ConfirmVHostDelete := ReadBooleanOrDefault(Root, 'confirmVHostDelete', ConfirmVHostDelete);
    ApachePid := ReadIntegerOrDefault(Root, 'apachePid', ApachePid);
    MariaDbPid := ReadIntegerOrDefault(Root, 'mariaDbPid', MariaDbPid);
    ApacheRunning := ReadBooleanOrDefault(Root, 'apacheRunning', ApacheRunning);
    MariaDbRunning := ReadBooleanOrDefault(Root, 'mariaDbRunning', MariaDbRunning);
    LastApacheError := ReadStringOrDefault(Root, 'lastApacheError', '');
    LastMariaDbError := ReadStringOrDefault(Root, 'lastMariaDbError', '');
    LastHostsSyncStatus := ReadStringOrDefault(Root, 'lastHostsSyncStatus', LastHostsSyncStatus);
    LastSyncUploadProfile := ReadStringOrDefault(Root, 'lastSyncUploadProfile', '');
    LastSyncDownloadProfile := ReadStringOrDefault(Root, 'lastSyncDownloadProfile', '');
    MariaDbRootPassword := ReadStringOrDefault(Root, 'mariaDbRootPassword', MariaDbRootPassword);
    LegacyPasswordValue := Root.GetValue('mariaDbRootPassword');

  var ApacheModulesArray := ReadArrayOrNil(Root, 'apacheEnabledModules');
    if Assigned(ApacheModulesArray) then
    begin
      FApacheModules.Clear;
      for I := 0 to ApacheModulesArray.Count - 1 do
        if ApacheModulesArray.Items[I].Value <> '' then
          FApacheModules.Add(ApacheModulesArray.Items[I].Value);
    end;

    FPhpVersions.Clear;
    PhpArray := ReadArrayOrNil(Root, 'phpVersions');
    if Assigned(PhpArray) then
      for I := 0 to PhpArray.Count - 1 do
        FPhpVersions.Add(PhpArray.Items[I].Value);

    PhpExtensionsArray := ReadArrayOrNil(Root, 'phpEnabledExtensions');
    if Assigned(PhpExtensionsArray) then
    begin
      FPhpExtensions.Clear;
      for I := 0 to PhpExtensionsArray.Count - 1 do
        if PhpExtensionsArray.Items[I].Value <> '' then
          FPhpExtensions.Add(PhpExtensionsArray.Items[I].Value);
    end;

    PhpSettingsObject := ReadObjectOrNil(Root, 'phpSettings');
    if Assigned(PhpSettingsObject) then
    begin
      for I := 0 to PhpSettingsObject.Count - 1 do
        FPhpSettings.AddOrSetValue(PhpSettingsObject.Pairs[I].JsonString.Value, PhpSettingsObject.Pairs[I].JsonValue.Value);
    end;

    FVHosts.Clear;
    VHostArray := Root.GetValue<TJSONArray>('vhosts');
    if Assigned(VHostArray) then
      for I := 0 to VHostArray.Count - 1 do
      begin
        Obj := VHostArray.Items[I] as TJSONObject;
        if not Assigned(Obj) then
          Continue;
        Entry.ServerName := ReadStringOrDefault(Obj, 'serverName', '');
        Entry.ServerAliases := ReadStringOrDefault(Obj, 'serverAliases', '');
        Entry.DocumentRoot := ReadStringOrDefault(Obj, 'documentRoot', '');
        Entry.EnableSsl := ReadBooleanOrDefault(Obj, 'enableSsl', False);
        Entry.SslCertFile := ReadStringOrDefault(Obj, 'sslCertFile', '');
        Entry.SslKeyFile := ReadStringOrDefault(Obj, 'sslKeyFile', '');
        Entry.PinnedSyncUploadProfile := ReadStringOrDefault(Obj, 'pinnedSyncUploadProfile', '');
        Entry.PinnedSyncDownloadProfile := ReadStringOrDefault(Obj, 'pinnedSyncDownloadProfile', '');
        Entry.SyncProtocol := ReadStringOrDefault(Obj, 'syncProtocol', 'sftp');
        Entry.SyncHost := ReadStringOrDefault(Obj, 'syncHost', '');
        Entry.SyncPort := StrToIntDef(ReadStringOrDefault(Obj, 'syncPort', '0'), 0);
        Entry.SyncUsername := ReadStringOrDefault(Obj, 'syncUsername', '');
        Entry.SyncPrivateKeyFile := ReadStringOrDefault(Obj, 'syncPrivateKeyFile', '');
        Entry.SyncRemotePath := ReadStringOrDefault(Obj, 'syncRemotePath', '');
        Entry.SyncDirection := ReadStringOrDefault(Obj, 'syncDirection', 'upload');
        Entry.SyncDeleteEnabled := ReadBooleanOrDefault(Obj, 'syncDeleteEnabled', False);
        Entry.SyncVariant := ReadStringOrDefault(Obj, 'syncVariant', 'update');
        SetLength(Entry.SyncExcludes, 0);
        ExcludesArray := ReadArrayOrNil(Obj, 'syncExcludes');
        if Assigned(ExcludesArray) then
        begin
          SetLength(Entry.SyncExcludes, ExcludesArray.Count);
          for J := 0 to ExcludesArray.Count - 1 do
            Entry.SyncExcludes[J] := ExcludesArray.Items[J].Value;
        end;
        if Entry.ServerName <> '' then
          FVHosts.Add(Entry);
      end;

    FSyncProfiles.Clear;
    SyncProfilesArray := ReadArrayOrNil(Root, 'syncProfiles');
    if Assigned(SyncProfilesArray) then
      for I := 0 to SyncProfilesArray.Count - 1 do
      begin
        Obj := SyncProfilesArray.Items[I] as TJSONObject;
        if not Assigned(Obj) then
          Continue;
        SyncProfile.Name := ReadStringOrDefault(Obj, 'name', '');
        SyncProfile.ConnectionProfileName := ReadStringOrDefault(Obj, 'connectionProfileName',
          ReadStringOrDefault(Obj, 'connectionProfile', ''));
        SyncProfile.Protocol := ReadStringOrDefault(Obj, 'protocol', LowerCase(ReadStringOrDefault(Obj, 'backend', 'sftp')));
        if not ((SyncProfile.Protocol = 'ftp') or (SyncProfile.Protocol = 'ftps') or (SyncProfile.Protocol = 'sftp')) then
          SyncProfile.Protocol := 'sftp';
        SyncProfile.Direction := ReadStringOrDefault(Obj, 'direction', 'upload');
        SyncProfile.Host := ReadStringOrDefault(Obj, 'host', '');
        SyncProfile.Port := StrToIntDef(ReadStringOrDefault(Obj, 'port', '0'), 0);
        SyncProfile.Username := ReadStringOrDefault(Obj, 'username', '');
        SyncProfile.PrivateKeyFile := ReadStringOrDefault(Obj, 'privateKeyFile', '');
        SyncProfile.SshHostKeyFingerprint := ReadStringOrDefault(Obj, 'sshHostKeyFingerprint', '');
        SyncProfile.TlsCertificateFingerprint := ReadStringOrDefault(Obj, 'tlsCertificateFingerprint', '');
        SyncProfile.PassiveMode := ReadBooleanOrDefault(Obj, 'passiveMode', True);
        SyncProfile.IgnoreCertErrors := ReadBooleanOrDefault(Obj, 'ignoreCertErrors', False);
        SyncProfile.DefaultTestVHost := ReadStringOrDefault(Obj, 'defaultTestVHost', '');
        SyncProfile.PreSyncCommand := ReadStringOrDefault(Obj, 'preSyncCommand', '');
        SyncProfile.PostSyncCommand := ReadStringOrDefault(Obj, 'postSyncCommand', '');
        SyncProfile.RemotePath := ReadStringOrDefault(Obj, 'remotePath', '');
        SyncProfile.LocalPath := ReadStringOrDefault(Obj, 'localPath', '');
        SyncProfile.WorkingDirectory := ReadStringOrDefault(Obj, 'workingDirectory', '');
        SyncProfile.DeleteEnabled := ReadBooleanOrDefault(Obj, 'deleteEnabled', False);
        SyncProfile.DryRunByDefault := ReadBooleanOrDefault(Obj, 'dryRunByDefault', True);
        SyncProfile.SyncTool := ReadStringOrDefault(Obj, 'syncTool', '');
        SyncProfile.SyncVariant := ReadStringOrDefault(Obj, 'syncVariant', '');
        SetLength(SyncProfile.Excludes, 0);
        ExcludesArray := ReadArrayOrNil(Obj, 'excludes');
        if Assigned(ExcludesArray) then
        begin
          SetLength(SyncProfile.Excludes, ExcludesArray.Count);
          for J := 0 to ExcludesArray.Count - 1 do
            SyncProfile.Excludes[J] := ExcludesArray.Items[J].Value;
        end;
        SyncProfile := NormalizeSyncProfile(SyncProfile);
        if SyncProfile.Name <> '' then
          FSyncProfiles.Add(SyncProfile);
      end;

    FConnectionProfiles.Clear;
    ConnectionProfilesArray := ReadArrayOrNil(Root, 'connectionProfiles');
    if Assigned(ConnectionProfilesArray) then
      for I := 0 to ConnectionProfilesArray.Count - 1 do
      begin
        Obj := ConnectionProfilesArray.Items[I] as TJSONObject;
        if not Assigned(Obj) then
          Continue;
        ConnectionProfile := Default(TConnectionProfile);
        ConnectionProfile.Name := ReadStringOrDefault(Obj, 'name', '');
        ConnectionProfile.Protocol := ReadStringOrDefault(Obj, 'protocol', 'sftp');
        ConnectionProfile.Host := ReadStringOrDefault(Obj, 'host', '');
        ConnectionProfile.Port := StrToIntDef(ReadStringOrDefault(Obj, 'port', '0'), 0);
        ConnectionProfile.Username := ReadStringOrDefault(Obj, 'username', '');
        ConnectionProfile.PrivateKeyFile := ReadStringOrDefault(Obj, 'privateKeyFile', '');
        ConnectionProfile.SshHostKeyFingerprint := ReadStringOrDefault(Obj, 'sshHostKeyFingerprint', '');
        ConnectionProfile.TlsCertificateFingerprint := ReadStringOrDefault(Obj, 'tlsCertificateFingerprint', '');
        ConnectionProfile.PassiveMode := ReadBooleanOrDefault(Obj, 'passiveMode', True);
        ConnectionProfile.IgnoreCertErrors := ReadBooleanOrDefault(Obj, 'ignoreCertErrors', False);
        ConnectionProfile := NormalizeConnectionProfile(ConnectionProfile);
        if ConnectionProfile.Name <> '' then
          FConnectionProfiles.Add(ConnectionProfile);
      end
    else
      for SyncProfile in FSyncProfiles do
      begin
        ConnectionProfile := Default(TConnectionProfile);
        ConnectionProfile.Name := SyncProfile.Name;
        ConnectionProfile.Protocol := SyncProfile.Protocol;
        ConnectionProfile.Host := SyncProfile.Host;
        ConnectionProfile.Port := SyncProfile.Port;
        ConnectionProfile.Username := SyncProfile.Username;
        ConnectionProfile.PrivateKeyFile := SyncProfile.PrivateKeyFile;
        ConnectionProfile.SshHostKeyFingerprint := SyncProfile.SshHostKeyFingerprint;
        ConnectionProfile.TlsCertificateFingerprint := SyncProfile.TlsCertificateFingerprint;
        ConnectionProfile.PassiveMode := SyncProfile.PassiveMode;
        ConnectionProfile.IgnoreCertErrors := SyncProfile.IgnoreCertErrors;
        ConnectionProfile := NormalizeConnectionProfile(ConnectionProfile);
        if ConnectionProfile.Name <> '' then
          FConnectionProfiles.Add(ConnectionProfile);
      end;

    Migrated := False;
    MigratedCount := 0;

    if Version <> CurrentConfigVersion then
    begin
      Inc(MigratedCount);
      Migrated := True;
    end;
    if Assigned(LegacyPasswordValue) then
    begin
      Inc(MigratedCount);
      Migrated := True;
    end;

    if not IsValidTcpPort(HttpPort) then
    begin
      HttpPort := 8080;
      Inc(MigratedCount);
      Migrated := True;
    end;
    if not IsValidTcpPort(HttpsPort) or (HttpsPort = HttpPort) then
    begin
      HttpsPort := 8443;
      if HttpsPort = HttpPort then
        HttpsPort := 8444;
      Inc(MigratedCount);
      Migrated := True;
    end;
    if not IsValidTcpPort(DatabasePort) or (DatabasePort = HttpPort) or
      (DatabasePort = HttpsPort) then
    begin
      DatabasePort := 3307;
      if (DatabasePort = HttpPort) or (DatabasePort = HttpsPort) then
        DatabasePort := 3308;
      Inc(MigratedCount);
      Migrated := True;
    end;
    if Trim(HostName) = '' then
    begin
      HostName := 'localhost';
      Inc(MigratedCount);
      Migrated := True;
    end;
    if Trim(DocumentRoot) = '' then
    begin
      DocumentRoot := Paths.WwwDir;
      Inc(MigratedCount);
      Migrated := True;
    end;

    HadRelativePath := False;
    if (DocumentRoot <> '') and not TPath.IsPathRooted(DocumentRoot) then
    begin
      DocumentRoot := ResolveConfiguredPath(DocumentRoot, Paths.AppRoot);
      HadRelativePath := True;
    end;

    for I := 0 to FVHosts.Count - 1 do
    begin
      Entry := FVHosts[I];
      if (Entry.DocumentRoot <> '') and not TPath.IsPathRooted(Entry.DocumentRoot) then
      begin
        Entry.DocumentRoot := ResolveConfiguredPath(Entry.DocumentRoot, Paths.AppRoot);
        HadRelativePath := True;
      end;
      if (Entry.SslCertFile <> '') and not TPath.IsPathRooted(Entry.SslCertFile) then
      begin
        Entry.SslCertFile := ResolveConfiguredPath(Entry.SslCertFile, Paths.AppRoot);
        HadRelativePath := True;
      end;
      if (Entry.SslKeyFile <> '') and not TPath.IsPathRooted(Entry.SslKeyFile) then
      begin
        Entry.SslKeyFile := ResolveConfiguredPath(Entry.SslKeyFile, Paths.AppRoot);
        HadRelativePath := True;
      end;
      FVHosts[I] := Entry;
    end;

    for I := 0 to FSyncProfiles.Count - 1 do
    begin
      SyncProfile := FSyncProfiles[I];
      if (SyncProfile.LocalPath <> '') and not TPath.IsPathRooted(SyncProfile.LocalPath) then
      begin
        SyncProfile.LocalPath := ResolveConfiguredPath(SyncProfile.LocalPath, Paths.AppRoot);
        HadRelativePath := True;
      end;
      if (SyncProfile.WorkingDirectory <> '') and not TPath.IsPathRooted(SyncProfile.WorkingDirectory) then
      begin
        SyncProfile.WorkingDirectory := ResolveConfiguredPath(SyncProfile.WorkingDirectory, Paths.AppRoot);
        HadRelativePath := True;
      end;
      FSyncProfiles[I] := NormalizeSyncProfile(SyncProfile);
    end;

    OldAppRoot := Trim(ReadStringOrDefault(Root, 'lastAppRoot', ''));
    if (OldAppRoot = '') and HadRelativePath then
    begin
      Inc(MigratedCount);
      Migrated := True;
    end;
    LegacyRootFound := (OldAppRoot <> '') and
      not SameText(ExcludeTrailingPathDelimiter(NormalizePortablePath(OldAppRoot)),
        ExcludeTrailingPathDelimiter(NormalizePortablePath(Paths.AppRoot)));
    if not LegacyRootFound then
    begin
      OldAppRoot := '';
      if TryExtractLegacyRoot(DocumentRoot, 'www', OldAppRoot) and
        not SameText(ExcludeTrailingPathDelimiter(NormalizePortablePath(OldAppRoot)),
          ExcludeTrailingPathDelimiter(NormalizePortablePath(Paths.AppRoot))) then
        LegacyRootFound := True;
    end;

    if LegacyRootFound and (OldAppRoot <> '') and
      not SameText(ExcludeTrailingPathDelimiter(NormalizePortablePath(OldAppRoot)),
        ExcludeTrailingPathDelimiter(NormalizePortablePath(Paths.AppRoot))) then
    begin

      OriginalValue := DocumentRoot;
      UpdatedValue := ReplacePathPrefix(DocumentRoot, OldAppRoot, Paths.AppRoot);
      if not SameText(NormalizePortablePath(OriginalValue), NormalizePortablePath(UpdatedValue)) then
      begin
        DocumentRoot := UpdatedValue;
        Inc(MigratedCount);
        Migrated := True;
      end;

      for I := 0 to FVHosts.Count - 1 do
      begin
        Entry := FVHosts[I];
        OriginalValue := Entry.DocumentRoot;
        UpdatedValue := ReplacePathPrefix(Entry.DocumentRoot, OldAppRoot, Paths.AppRoot);
        if not SameText(NormalizePortablePath(OriginalValue), NormalizePortablePath(UpdatedValue)) then
        begin
          Entry.DocumentRoot := UpdatedValue;
          Inc(MigratedCount);
          Migrated := True;
        end;

        OriginalValue := Entry.SslCertFile;
        UpdatedValue := ReplacePathPrefix(Entry.SslCertFile, OldAppRoot, Paths.AppRoot);
        if not SameText(NormalizePortablePath(OriginalValue), NormalizePortablePath(UpdatedValue)) then
        begin
          Entry.SslCertFile := UpdatedValue;
          Inc(MigratedCount);
          Migrated := True;
        end;

        OriginalValue := Entry.SslKeyFile;
        UpdatedValue := ReplacePathPrefix(Entry.SslKeyFile, OldAppRoot, Paths.AppRoot);
        if not SameText(NormalizePortablePath(OriginalValue), NormalizePortablePath(UpdatedValue)) then
        begin
          Entry.SslKeyFile := UpdatedValue;
          Inc(MigratedCount);
          Migrated := True;
        end;
        FVHosts[I] := Entry;
      end;

      OriginalValue := TerminalExePath;
      UpdatedValue := ReplacePathPrefix(TerminalExePath, OldAppRoot, Paths.AppRoot);
      if not SameText(NormalizePortablePath(OriginalValue), NormalizePortablePath(UpdatedValue)) then
      begin
        TerminalExePath := UpdatedValue;
        Inc(MigratedCount);
        Migrated := True;
      end;

      for I := 0 to FSyncProfiles.Count - 1 do
      begin
        SyncProfile := FSyncProfiles[I];

        OriginalValue := SyncProfile.LocalPath;
        UpdatedValue := ReplacePathPrefix(SyncProfile.LocalPath, OldAppRoot, Paths.AppRoot);
        if not SameText(NormalizePortablePath(OriginalValue), NormalizePortablePath(UpdatedValue)) then
        begin
          SyncProfile.LocalPath := UpdatedValue;
          Inc(MigratedCount);
          Migrated := True;
        end;

        OriginalValue := SyncProfile.WorkingDirectory;
        UpdatedValue := ReplacePathPrefix(SyncProfile.WorkingDirectory, OldAppRoot, Paths.AppRoot);
        if not SameText(NormalizePortablePath(OriginalValue), NormalizePortablePath(UpdatedValue)) then
        begin
          SyncProfile.WorkingDirectory := UpdatedValue;
          Inc(MigratedCount);
          Migrated := True;
        end;

        FSyncProfiles[I] := NormalizeSyncProfile(SyncProfile);
      end;

      if Migrated then
        LastMigrationMessage := Format(
          'Migrated %d path(s) from %s to %s.',
          [MigratedCount, OldAppRoot, Paths.AppRoot]);
    end;

    if Assigned(LegacyPasswordValue) and (MariaDbRootPassword <> '') then
    begin
      ProtectedPassword := LoadProtectedRootPassword(Paths);
      if ProtectedPassword = '' then
      begin
        if not SaveProtectedRootPassword(Paths, MariaDbRootPassword, SecretError) then
        begin
          FLastMigrationFailed := True;
          FLoadState := clsLegacyMigrationRequired;
          FLoadError := Format(
            'Configuration file %s could not be migrated: the legacy plaintext MariaDB root password ' +
            'could not be moved into protected local storage (%s). The existing configuration file was left ' +
            'unchanged so the migration can be retried on the next start. Configuration saving is disabled ' +
            'for this session.',
            [Paths.AppConfigFile, SecretError]);
          Exit(False);
        end;
        ProtectedPassword := LoadProtectedRootPassword(Paths);
        if not SameStr(ProtectedPassword, MariaDbRootPassword) then
        begin
          FLastMigrationFailed := True;
          FLoadState := clsLegacyMigrationRequired;
          FLoadError := Format(
            'Configuration file %s could not be migrated: the legacy MariaDB root password was written to ' +
            'protected local storage but could not be verified by reading it back. The existing configuration ' +
            'file was left unchanged so the migration can be retried on the next start. Configuration saving ' +
            'is disabled for this session.',
            [Paths.AppConfigFile]);
          Exit(False);
        end;
        LastMigrationMessage := 'Migrated MariaDB root password into protected local storage.';
      end
      else if not SameStr(ProtectedPassword, MariaDbRootPassword) then
      begin
        MariaDbRootPassword := ProtectedPassword;
        LastMigrationMessage :=
          'Legacy plaintext MariaDB root password in the configuration differed from the existing protected ' +
          'credential; the protected credential was kept and the plaintext copy was removed from the configuration.';
      end
      else
        LastMigrationMessage := 'Legacy plaintext MariaDB root password already exists in protected local storage; ' +
          'the plaintext copy was removed from the configuration.';
    end;

    if Migrated then
    begin
      if LastMigrationMessage = '' then
        LastMigrationMessage := Format(
          'Configuration was updated for the current UniWamp installation at %s.',
          [Paths.AppRoot]);
      if not SaveInternal(Paths, SecretError) then
      begin
        FLastMigrationFailed := True;
        FLoadState := clsLoadFailed;
        FLoadError := Format(
          'Configuration file %s could not be updated after migrating the configuration (%s). ' +
          'A migrated protected credential, if any, was already stored; restart UniWamp to retry updating the ' +
          'configuration file. Configuration saving is disabled for this session.',
          [Paths.AppConfigFile, SecretError]);
        Exit(False);
      end;
      FLoadState := clsLegacyMigrated;
    end
    else
      FLoadState := clsCurrent;

    if MariaDbRootPassword = '' then
      MariaDbRootPassword := LoadProtectedRootPassword(Paths);
    if (MariaDbRootPassword = '') and
      ((not Assigned(FSecretStore) and HasUnavailableMariaDbRootPassword(Paths)) or
       HasSecretInstallMismatch(Paths)) and
      (Pos(SecretPortabilityHint, LastMigrationMessage) = 0) then
    begin
      if LastMigrationMessage = '' then
        LastMigrationMessage := SecretPortabilityHint
      else
        LastMigrationMessage := LastMigrationMessage + ' ' + SecretPortabilityHint;
    end;
    LoadRuntimeState(Paths);
    Result := Migrated;
  finally
    Root.Free;
  end;
end;

function TUniWampConfig.LoadProtectedRootPassword(const Paths: TAppPaths): string;
begin
  if Assigned(FSecretStore) then
    Result := FSecretStore.ReadRootPassword(Paths)
  else
    Result := LoadMariaDbRootPassword(Paths);
end;

function TUniWampConfig.SaveProtectedRootPassword(const Paths: TAppPaths;
  const Password: string; out ErrorMessage: string): Boolean;
begin
  if Assigned(FSecretStore) then
    Result := FSecretStore.WriteRootPassword(Paths, Password, ErrorMessage)
  else
    Result := SaveMariaDbRootPassword(Paths, Password, ErrorMessage);
end;

function TUniWampConfig.IsWritable: Boolean;
begin
  Result := FLoadState in [clsMissingCreated, clsCurrent, clsLegacyMigrated];
end;

function TUniWampConfig.Save(const Paths: TAppPaths): Boolean;
var
  ErrorMessage: string;
begin
  Result := Save(Paths, ErrorMessage);
end;

function TUniWampConfig.Save(const Paths: TAppPaths; out ErrorMessage: string): Boolean;
begin
  ErrorMessage := '';
  if not IsWritable then
  begin
    case FLoadState of
      clsNotLoaded:
        ErrorMessage := 'Configuration was not loaded; saving is refused. Load the configuration before saving.';
      clsReadOnlyFutureSchema:
        ErrorMessage := 'Configuration saving is refused because the loaded file uses a newer schema: ' + FLoadError;
      clsLegacyMigrationRequired:
        ErrorMessage := 'Configuration saving is refused because legacy migration did not complete: ' + FLoadError;
    else
      ErrorMessage := 'Configuration saving is refused because the configuration load did not complete: ' + FLoadError;
    end;
    Exit(False);
  end;
  Result := SaveInternal(Paths, ErrorMessage);
end;

procedure TUniWampConfig.SaveRuntimeState(const Paths: TAppPaths);
var
  Root: TJSONObject;
  StateFile: string;
begin
  StateFile := TPath.Combine(Paths.TmpDir, 'runtime-state.json');
  Root := TJSONObject.Create;
  BeginRead;
  try
    Root.AddPair('apachePid', TJSONNumber.Create(ApachePid));
    Root.AddPair('mariaDbPid', TJSONNumber.Create(MariaDbPid));
    Root.AddPair('apacheRunning', TJSONBool.Create(ApacheRunning));
    Root.AddPair('mariaDbRunning', TJSONBool.Create(MariaDbRunning));
    Root.AddPair('lastApacheError', LastApacheError);
    Root.AddPair('lastMariaDbError', LastMariaDbError);
    Root.AddPair('lastHostsSyncStatus', LastHostsSyncStatus);
    AtomicWriteTextFile(StateFile, Root.Format(2), TEncoding.UTF8);
  finally
    EndRead;
    Root.Free;
  end;
end;

procedure TUniWampConfig.LoadRuntimeState(const Paths: TAppPaths);
var
  StateFile: string;
  JsonText: string;
  Root: TJSONObject;
begin
  StateFile := TPath.Combine(Paths.TmpDir, 'runtime-state.json');
  if not FileExists(StateFile) then
    Exit;
  try
    JsonText := TFile.ReadAllText(StateFile, TEncoding.UTF8);
    Root := TJSONObject.ParseJSONValue(JsonText) as TJSONObject;
  except
    Exit;
  end;
  if not Assigned(Root) then
    Exit;
  BeginWrite;
  try
    ApachePid := ReadIntegerOrDefault(Root, 'apachePid', ApachePid);
    MariaDbPid := ReadIntegerOrDefault(Root, 'mariaDbPid', MariaDbPid);
    ApacheRunning := ReadBooleanOrDefault(Root, 'apacheRunning', ApacheRunning);
    MariaDbRunning := ReadBooleanOrDefault(Root, 'mariaDbRunning', MariaDbRunning);
    LastApacheError := ReadStringOrDefault(Root, 'lastApacheError', LastApacheError);
    LastMariaDbError := ReadStringOrDefault(Root, 'lastMariaDbError', LastMariaDbError);
    LastHostsSyncStatus := ReadStringOrDefault(Root, 'lastHostsSyncStatus', LastHostsSyncStatus);
  finally
    EndWrite;
    Root.Free;
  end;
end;

function TUniWampConfig.SaveInternal(const Paths: TAppPaths; out ErrorMessage: string): Boolean;
var
  Root: TJSONObject;
  PhpArray: TJSONArray;
  PhpExtensionsArray: TJSONArray;
  PhpSettingsObject: TJSONObject;
  VHostArray: TJSONArray;
  SyncProfilesArray: TJSONArray;
  ConnectionProfilesArray: TJSONArray;
  ExcludesArray: TJSONArray;
  Item: string;
  ExcludePattern: string;
  Entry: TVHostEntry;
  ConnectionProfile: TConnectionProfile;
  SyncProfile: TSyncProfile;
  Obj: TJSONObject;
  JsonText: string;
  BackupFile: string;
  WriteBackup: string;
  PersistError: string;
  OnDiskVersion: Integer;
  OnDiskHasLegacyCredential: Boolean;
  OnDiskProblem: string;
begin
  Result := False;
  ErrorMessage := '';
  if not InspectOnDiskConfig(Paths, OnDiskVersion, OnDiskHasLegacyCredential, OnDiskProblem) then
  begin
    ErrorMessage := Format(
      'Configuration file %s was not replaced because the existing file is unsafe to overwrite: %s. ' +
      'Restore or fix the file, then restart UniWamp.',
      [Paths.AppConfigFile, OnDiskProblem]);
    FLoadState := clsRejectedLoad;
    FLoadError := ErrorMessage;
    Exit(False);
  end;

  Root := TJSONObject.Create;
  BeginRead;
  try
    Root.AddPair('httpPort', TJSONNumber.Create(HttpPort));
    Root.AddPair('httpsPort', TJSONNumber.Create(HttpsPort));
    Root.AddPair('databasePort', TJSONNumber.Create(DatabasePort));
    Root.AddPair('hostName', HostName);
    Root.AddPair('configVersion', TJSONNumber.Create(CurrentConfigVersion));
    Root.AddPair('lastAppRoot', Paths.AppRoot);
    Root.AddPair('documentRoot', MakePortableRelativePath(DocumentRoot, Paths.AppRoot));
    Root.AddPair('selectedPhpVersion', SelectedPhpVersion);
    Root.AddPair('selectedNodeVersion', SelectedNodeVersion);
    Root.AddPair('terminalExePath', MakePortableRelativePath(TerminalExePath, Paths.AppRoot));
    Root.AddPair('phpProfile', PhpProfile);
    Root.AddPair('themeStyleName', ThemeStyleName);
    Root.AddPair('enableSsl', TJSONBool.Create(EnableSsl));
    Root.AddPair('startAllOnLaunch', TJSONBool.Create(StartAllOnLaunch));
    Root.AddPair('openDashboardAfterStart', TJSONBool.Create(OpenDashboardAfterStart));
    Root.AddPair('confirmVHostDelete', TJSONBool.Create(ConfirmVHostDelete));
    Root.AddPair('lastSyncUploadProfile', LastSyncUploadProfile);
    Root.AddPair('lastSyncDownloadProfile', LastSyncDownloadProfile);

  var ApacheModulesArray := TJSONArray.Create;
    for Item in FApacheModules do
      ApacheModulesArray.Add(Item);
    Root.AddPair('apacheEnabledModules', ApacheModulesArray);

    PhpArray := TJSONArray.Create;
    for Item in FPhpVersions do
      PhpArray.Add(Item);
    Root.AddPair('phpVersions', PhpArray);

    PhpExtensionsArray := TJSONArray.Create;
    for Item in FPhpExtensions do
      PhpExtensionsArray.Add(Item);
    Root.AddPair('phpEnabledExtensions', PhpExtensionsArray);

    PhpSettingsObject := TJSONObject.Create;
    for Item in FPhpSettings.Keys do
      PhpSettingsObject.AddPair(Item, FPhpSettings.Items[Item]);
    Root.AddPair('phpSettings', PhpSettingsObject);

    VHostArray := TJSONArray.Create;
    for Entry in FVHosts do
    begin
      Obj := TJSONObject.Create;
      Obj.AddPair('serverName', Entry.ServerName);
      Obj.AddPair('serverAliases', Entry.ServerAliases);
      Obj.AddPair('documentRoot', MakePortableRelativePath(Entry.DocumentRoot, Paths.AppRoot));
      Obj.AddPair('enableSsl', TJSONBool.Create(Entry.EnableSsl));
      Obj.AddPair('sslCertFile', MakePortableRelativePath(Entry.SslCertFile, Paths.AppRoot));
      Obj.AddPair('sslKeyFile', MakePortableRelativePath(Entry.SslKeyFile, Paths.AppRoot));
      Obj.AddPair('pinnedSyncUploadProfile', Entry.PinnedSyncUploadProfile);
      Obj.AddPair('pinnedSyncDownloadProfile', Entry.PinnedSyncDownloadProfile);
      Obj.AddPair('syncProtocol', Entry.SyncProtocol);
      Obj.AddPair('syncHost', Entry.SyncHost);
      Obj.AddPair('syncPort', TJSONNumber.Create(Entry.SyncPort));
      Obj.AddPair('syncUsername', Entry.SyncUsername);
      Obj.AddPair('syncPrivateKeyFile', MakePortableRelativePath(Entry.SyncPrivateKeyFile, Paths.AppRoot));
      Obj.AddPair('syncRemotePath', Entry.SyncRemotePath);
      Obj.AddPair('syncDirection', Entry.SyncDirection);
      Obj.AddPair('syncDeleteEnabled', TJSONBool.Create(Entry.SyncDeleteEnabled));
      Obj.AddPair('syncVariant', Entry.SyncVariant);
      ExcludesArray := TJSONArray.Create;
      for ExcludePattern in Entry.SyncExcludes do
        ExcludesArray.Add(ExcludePattern);
      Obj.AddPair('syncExcludes', ExcludesArray);
      VHostArray.Add(Obj);
    end;
    Root.AddPair('vhosts', VHostArray);

    SyncProfilesArray := TJSONArray.Create;
    for SyncProfile in FSyncProfiles do
    begin
      Obj := TJSONObject.Create;
      Obj.AddPair('name', SyncProfile.Name);
      Obj.AddPair('connectionProfileName', SyncProfile.ConnectionProfileName);
      Obj.AddPair('protocol', SyncProfile.Protocol);
      Obj.AddPair('direction', SyncProfile.Direction);
      Obj.AddPair('host', SyncProfile.Host);
      Obj.AddPair('port', TJSONNumber.Create(SyncProfile.Port));
      Obj.AddPair('username', SyncProfile.Username);
      Obj.AddPair('privateKeyFile', MakePortableRelativePath(SyncProfile.PrivateKeyFile, Paths.AppRoot));
      Obj.AddPair('sshHostKeyFingerprint', SyncProfile.SshHostKeyFingerprint);
      Obj.AddPair('tlsCertificateFingerprint', SyncProfile.TlsCertificateFingerprint);
      Obj.AddPair('passiveMode', TJSONBool.Create(SyncProfile.PassiveMode));
      Obj.AddPair('ignoreCertErrors', TJSONBool.Create(SyncProfile.IgnoreCertErrors));
      Obj.AddPair('defaultTestVHost', SyncProfile.DefaultTestVHost);
      Obj.AddPair('preSyncCommand', SyncProfile.PreSyncCommand);
      Obj.AddPair('postSyncCommand', SyncProfile.PostSyncCommand);
      Obj.AddPair('remotePath', SyncProfile.RemotePath);
      Obj.AddPair('localPath', MakePortableRelativePath(SyncProfile.LocalPath, Paths.AppRoot));
      Obj.AddPair('workingDirectory', MakePortableRelativePath(SyncProfile.WorkingDirectory, Paths.AppRoot));
      Obj.AddPair('deleteEnabled', TJSONBool.Create(SyncProfile.DeleteEnabled));
      Obj.AddPair('dryRunByDefault', TJSONBool.Create(SyncProfile.DryRunByDefault));
      Obj.AddPair('syncTool', SyncProfile.SyncTool);
      Obj.AddPair('syncVariant', SyncProfile.SyncVariant);
      ExcludesArray := TJSONArray.Create;
      for ExcludePattern in SyncProfile.Excludes do
        ExcludesArray.Add(ExcludePattern);
      Obj.AddPair('excludes', ExcludesArray);
      SyncProfilesArray.Add(Obj);
    end;
    Root.AddPair('syncProfiles', SyncProfilesArray);

    ConnectionProfilesArray := TJSONArray.Create;
    for ConnectionProfile in FConnectionProfiles do
    begin
      Obj := TJSONObject.Create;
      Obj.AddPair('name', ConnectionProfile.Name);
      Obj.AddPair('protocol', ConnectionProfile.Protocol);
      Obj.AddPair('host', ConnectionProfile.Host);
      Obj.AddPair('port', TJSONNumber.Create(ConnectionProfile.Port));
      Obj.AddPair('username', ConnectionProfile.Username);
      Obj.AddPair('privateKeyFile', MakePortableRelativePath(ConnectionProfile.PrivateKeyFile, Paths.AppRoot));
      Obj.AddPair('sshHostKeyFingerprint', ConnectionProfile.SshHostKeyFingerprint);
      Obj.AddPair('tlsCertificateFingerprint', ConnectionProfile.TlsCertificateFingerprint);
      Obj.AddPair('passiveMode', TJSONBool.Create(ConnectionProfile.PassiveMode));
      Obj.AddPair('ignoreCertErrors', TJSONBool.Create(ConnectionProfile.IgnoreCertErrors));
      ConnectionProfilesArray.Add(Obj);
    end;
    Root.AddPair('connectionProfiles', ConnectionProfilesArray);

    JsonText := Root.Format(2);
    BackupFile := Paths.AppConfigFile + '.bak';
    if OnDiskHasLegacyCredential then
      WriteBackup := ''
    else
      WriteBackup := BackupFile;
    if Assigned(FPersistence) then
    begin
      if not FPersistence.WriteTextFile(Paths.AppConfigFile, JsonText, TEncoding.UTF8,
        WriteBackup, PersistError) then
      begin
        ErrorMessage := Format('Configuration file %s could not be written: %s',
          [Paths.AppConfigFile, PersistError]);
        Exit(False);
      end;
    end
    else
    begin
      try
        AtomicWriteTextFile(Paths.AppConfigFile, JsonText, TEncoding.UTF8, WriteBackup);
      except
        on E: Exception do
        begin
          ErrorMessage := Format('Configuration file %s could not be written: %s',
            [Paths.AppConfigFile, E.Message]);
          Exit(False);
        end;
      end;
    end;
    if FileContainsLegacyCredential(BackupFile) then
    begin
      try
        TFile.Delete(BackupFile);
      except
        on E: Exception do ;
      end;
    end;
    Result := True;
  finally
    EndRead;
    Root.Free;
  end;
end;

procedure TUniWampConfig.ReplacePhpVersions(const Versions: TArray<string>);
var
  Item: string;
begin
  BeginWrite;
  try
    FPhpVersions.Clear;
    for Item in Versions do
      if (Trim(Item) <> '') and (FPhpVersions.IndexOf(Item) < 0) then
        FPhpVersions.Add(Item);
  finally
    EndWrite;
  end;
end;

procedure TUniWampConfig.ReplaceApacheModules(const Modules: TArray<string>);
var
  Item: string;
begin
  BeginWrite;
  try
    FApacheModules.Clear;
    for Item in Modules do
      if (Trim(Item) <> '') and (FApacheModules.IndexOf(Item) < 0) then
        FApacheModules.Add(Item);
  finally
    EndWrite;
  end;
end;

function TUniWampConfig.ApacheModules: TArray<string>;
begin
  BeginRead;
  try
    Result := FApacheModules.ToArray;
  finally
    EndRead;
  end;
end;

function TUniWampConfig.PhpVersions: TArray<string>;
begin
  BeginRead;
  try
    Result := FPhpVersions.ToArray;
  finally
    EndRead;
  end;
end;

procedure TUniWampConfig.ReplacePhpExtensions(const Extensions: TArray<string>);
var
  Item: string;
begin
  BeginWrite;
  try
    FPhpExtensions.Clear;
    for Item in Extensions do
      if (Trim(Item) <> '') and (FPhpExtensions.IndexOf(Item) < 0) then
        FPhpExtensions.Add(Item);
  finally
    EndWrite;
  end;
end;

function TUniWampConfig.PhpExtensions: TArray<string>;
begin
  BeginRead;
  try
    Result := FPhpExtensions.ToArray;
  finally
    EndRead;
  end;
end;

function TUniWampConfig.PhpSettingValue(const Name, DefaultValue: string): string;
begin
  BeginRead;
  try
    if not FPhpSettings.TryGetValue(Name, Result) then
      Result := DefaultValue;
  finally
    EndRead;
  end;
end;

procedure TUniWampConfig.SetPhpSettingValue(const Name, Value: string);
begin
  if Trim(Name) = '' then
    Exit;
  BeginWrite;
  try
    FPhpSettings.AddOrSetValue(Name, Value);
  finally
    EndWrite;
  end;
end;

procedure TUniWampConfig.ReplaceNodeVersions(const Versions: TArray<string>);
begin
  BeginWrite;
  try
    FNodeVersions.Clear;
    FNodeVersions.AddRange(Versions);
  finally
    EndWrite;
  end;
end;

function TUniWampConfig.NodeVersions: TArray<string>;
begin
  BeginRead;
  try
    Result := FNodeVersions.ToArray;
  finally
    EndRead;
  end;
end;

function TUniWampConfig.ConnectionProfiles: TArray<TConnectionProfile>;
begin
  BeginRead;
  try
    Result := FConnectionProfiles.ToArray;
  finally
    EndRead;
  end;
end;

procedure TUniWampConfig.ReplaceConnectionProfiles(const Items: TArray<TConnectionProfile>);
var
  Item: TConnectionProfile;
  Profile: TConnectionProfile;
begin
  BeginWrite;
  try
    FConnectionProfiles.Clear;
    for Item in Items do
    begin
      Profile := NormalizeConnectionProfile(Item);
      if Profile.Name <> '' then
        FConnectionProfiles.Add(Profile);
    end;
  finally
    EndWrite;
  end;
end;

procedure TUniWampConfig.AddOrUpdateConnectionProfile(const Item: TConnectionProfile);
var
  I: Integer;
  Profile: TConnectionProfile;
begin
  Profile := NormalizeConnectionProfile(Item);
  if Profile.Name = '' then
    Exit;
  BeginWrite;
  try
    for I := 0 to FConnectionProfiles.Count - 1 do
      if SameText(FConnectionProfiles[I].Name, Profile.Name) then
      begin
        FConnectionProfiles[I] := Profile;
        Exit;
      end;
    FConnectionProfiles.Add(Profile);
  finally
    EndWrite;
  end;
end;

procedure TUniWampConfig.DeleteConnectionProfile(const Name: string);
var
  I: Integer;
begin
  BeginWrite;
  try
    for I := FConnectionProfiles.Count - 1 downto 0 do
      if SameText(FConnectionProfiles[I].Name, Name) then
        FConnectionProfiles.Delete(I);
  finally
    EndWrite;
  end;
end;

function TUniWampConfig.SyncProfiles: TArray<TSyncProfile>;
begin
  BeginRead;
  try
    Result := FSyncProfiles.ToArray;
  finally
    EndRead;
  end;
end;

procedure TUniWampConfig.ReplaceSyncProfiles(const Items: TArray<TSyncProfile>);
var
  I: Integer;
  Profile: TSyncProfile;
begin
  BeginWrite;
  try
    FSyncProfiles.Clear;
    for I := Low(Items) to High(Items) do
    begin
      Profile := NormalizeSyncProfile(Items[I]);
      if Profile.Name <> '' then
        FSyncProfiles.Add(Profile);
    end;
  finally
    EndWrite;
  end;
end;

procedure TUniWampConfig.AddOrUpdateSyncProfile(const Item: TSyncProfile);
var
  I: Integer;
  Profile: TSyncProfile;
begin
  Profile := NormalizeSyncProfile(Item);
  if Profile.Name = '' then
    Exit;
  BeginWrite;
  try
    for I := 0 to FSyncProfiles.Count - 1 do
      if SameText(FSyncProfiles[I].Name, Profile.Name) then
      begin
        FSyncProfiles[I] := Profile;
        Exit;
      end;
    FSyncProfiles.Add(Profile);
  finally
    EndWrite;
  end;
end;

procedure TUniWampConfig.DeleteSyncProfile(const Name: string);
var
  I: Integer;
begin
  BeginWrite;
  try
    for I := FSyncProfiles.Count - 1 downto 0 do
      if SameText(FSyncProfiles[I].Name, Name) then
        FSyncProfiles.Delete(I);
  finally
    EndWrite;
  end;
end;

function TUniWampConfig.VHosts: TArray<TVHostEntry>;
begin
  BeginRead;
  try
    Result := FVHosts.ToArray;
  finally
    EndRead;
  end;
end;

procedure TUniWampConfig.ReplaceVHosts(const Items: TArray<TVHostEntry>);
var
  Entry: TVHostEntry;
begin
  BeginWrite;
  try
    FVHosts.Clear;
    for Entry in Items do
      FVHosts.Add(Entry);
  finally
    EndWrite;
  end;
end;

procedure TUniWampConfig.AddOrUpdateVHost(const Item: TVHostEntry);
var
  I: Integer;
begin
  BeginWrite;
  try
    for I := 0 to FVHosts.Count - 1 do
      if SameText(FVHosts[I].ServerName, Item.ServerName) then
      begin
        FVHosts[I] := Item;
        Exit;
      end;
    FVHosts.Add(Item);
  finally
    EndWrite;
  end;
end;

procedure TUniWampConfig.DeleteVHost(const ServerName: string);
var
  I: Integer;
begin
  BeginWrite;
  try
    for I := FVHosts.Count - 1 downto 0 do
      if SameText(FVHosts[I].ServerName, ServerName) then
        FVHosts.Delete(I);
  finally
    EndWrite;
  end;
end;

end.
