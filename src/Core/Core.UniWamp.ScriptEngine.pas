unit Core.UniWamp.ScriptEngine;

interface

uses
  Core.UniWamp.ProcessManager,
  Core.UniWamp.Paths,
  Core.UniWamp.ScriptCatalog,
  Core.UniWamp.ScriptSecurity,
  System.SysUtils;

type
  TScriptOutputEvent = TProcessOutputEvent;
  TScriptSessionEvent = reference to procedure(const Session: IInteractiveProcessSession);

  TScriptPreflightResult = record
    Success: Boolean;
    Summary: string;
    ErrorMessage: string;
  end;

  TScriptExecutionResult = record
    Success: Boolean;
    CompletedSteps: Integer;
    Message: string;
    Output: string;
  end;

  TScriptEngine = class
  private
    FPaths: TAppPaths;
    FDbName: string;
    FDbUser: string;
    FDbPassword: string;
    FAdminPassword: string;
    FCachedPhpExe: string;
    FPhpExeCached: Boolean;
    FCachedDbPort: Integer;
    FDbPortCached: Boolean;
    function SelectedPhpExe: string;
    function SelectedNodeExe: string;
    function ApacheExe: string;
    function TryPhpCliPrefix(const PhpExe, WorkingDirectory: string;
      out Prefix, ErrorMessage: string): Boolean;
    function MariaDbAdminExe: string;
    function MariaDbClientExe: string;
    function DatabasePort: Integer;
    function MariaDbRootPassword: string;
    function ProbeVersion(const ExecutablePath, Arguments, WorkingDirectory: string;
      const Prefix: string = ''): string;
    class function ExtractVersionToken(const Value: string): string; static;
    class function CompareVersions(const LeftVersion, RightVersion: string): Integer; static;
    function GenerateRandomPassword(const CharCount: Integer): string;
    function CreateDatabase(const DatabaseName: string; out Output: string): Boolean;
    function CreateDatabaseUser(const DatabaseName, Username, Password: string;
      out Output: string): Boolean;
    function ExpandTokens(const Value: string; const Item: TScriptCatalogItem;
      const ProjectName: string): string;
    function SafePath(const Value: string; const Description: string): string;
    function RunStep(const Step: TScriptStep; const Item: TScriptCatalogItem;
      const ProjectName: string; out Output: string; const OnOutput: TScriptOutputEvent = nil;
      const OnSessionStarted: TScriptSessionEvent = nil): Boolean;
    function CopyDirectory(const SourceDirectory, DestinationDirectory: string): Boolean;
  public
    constructor Create(const Paths: TAppPaths);
    function PhpRuntimeDescription: string;
    function SelectedPhpVersion: string;
    function SelectedNodeVersion: string;
    function SelectedMariaDbVersion: string;
    function SelectedApacheVersion: string;
    class function ValidateStepCredentialPolicy(const Step: TScriptStep): string; static;
    class function IsAsciiPath(const Value: string): Boolean; static;
    class function RelativePathBetween(const BaseDirectory, TargetPath: string): string; static;
    class function BuildPhpConfigArgument(const IniFile, ExtDir, WorkingDirectory: string;
      out Argument: string): Boolean; static;
    function ValidateRequirements(const Item: TScriptCatalogItem;
      const CreateDatabase: Boolean): TScriptPreflightResult;
    function Execute(const Item: TScriptCatalogItem; const ProjectName: string;
      const OnOutput: TScriptOutputEvent = nil; const OnSessionStarted: TScriptSessionEvent = nil;
      const CreateDatabase: Boolean = True): TScriptExecutionResult;
    function TakeAdminCredential: TAdminCredentialHandoff;
  end;

function FormatGeneratedAdminPasswordMessage(const DatabaseName, Username: string): string;

implementation

uses
  Core.UniWamp.MariaDbAuth,
  Core.UniWamp.Security,
  Core.UniWamp.Secrets,
  System.Classes,
  System.JSON,
  System.IOUtils,
  System.Net.HttpClient,
  System.Net.URLClient,
  System.Math,
  System.StrUtils,
  System.RegularExpressions,
  System.Generics.Collections,
  System.Zip;

function FormatGeneratedAdminPasswordMessage(const DatabaseName, Username: string): string;
begin
  Result := Format('Created database "%s" and user "%s". Generated admin password: [redacted] (save it now).',
    [DatabaseName, Username]);
end;

constructor TScriptEngine.Create(const Paths: TAppPaths);
begin
  inherited Create;
  FPaths := Paths;
end;

function TScriptEngine.PhpRuntimeDescription: string;
var
  ConfigFile: string;
  JsonValue: TJSONValue;
  JsonObject: TJSONObject;
  Version: string;
  PhpExe: string;
begin
  PhpExe := SelectedPhpExe;
  if PhpExe = '' then
    Exit('No PHP runtime was found under runtime\php or on PATH.');

  Version := '';
  ConfigFile := TPath.Combine(FPaths.ConfigDir, 'uniwamp.json');
  if TFile.Exists(ConfigFile) then
  begin
    JsonValue := TJSONObject.ParseJSONValue(TFile.ReadAllText(ConfigFile, TEncoding.UTF8));
    if Assigned(JsonValue) then
    try
      JsonObject := JsonValue as TJSONObject;
      if Assigned(JsonObject) then
        Version := JsonObject.GetValue<string>('selectedPhpVersion');
    finally
      JsonValue.Free;
    end;
  end;
  if Version <> '' then
    Exit(Format('PHP runtime %s (%s)', [Version, PhpExe]));
  Result := 'PHP runtime: ' + PhpExe;
end;

function TScriptEngine.SelectedPhpVersion: string;
var
  Prefix: string;
  PrefixError: string;
begin
  Result := '';
  if not TryPhpCliPrefix(SelectedPhpExe, FPaths.AppRoot, Prefix, PrefixError) then
    Exit;
  Result := ProbeVersion(SelectedPhpExe, '-r "echo PHP_VERSION;"', FPaths.AppRoot, Prefix);
end;

function TScriptEngine.SelectedPhpExe: string;
var
  ConfigFile: string;
  JsonValue: TJSONValue;
  JsonObject: TJSONObject;
  Version: string;
  Candidate: string;
  FallbackVersions: TArray<string>;
  I: Integer;
begin
  if FPhpExeCached then
    Exit(FCachedPhpExe);

  Result := '';
  FallbackVersions := TArray<string>.Create('php85', 'php84', 'php83', 'php82');
  ConfigFile := TPath.Combine(FPaths.ConfigDir, 'uniwamp.json');
  if TFile.Exists(ConfigFile) then
  begin
    JsonValue := TJSONObject.ParseJSONValue(TFile.ReadAllText(ConfigFile, TEncoding.UTF8));
    if Assigned(JsonValue) then
    try
      JsonObject := JsonValue as TJSONObject;
      if Assigned(JsonObject) then
      begin
        Version := JsonObject.GetValue<string>('selectedPhpVersion');
        if Version <> '' then
        begin
          Candidate := TPath.Combine(TPath.Combine(FPaths.PhpDir, Version), 'php.exe');
          if TFile.Exists(Candidate) then
          begin
            FCachedPhpExe := Candidate;
            FPhpExeCached := True;
            Exit(FCachedPhpExe);
          end;
        end;
      end;
    finally
      JsonValue.Free;
    end;
  end;
  for I := Low(FallbackVersions) to High(FallbackVersions) do
  begin
    Candidate := TPath.Combine(TPath.Combine(FPaths.PhpDir, FallbackVersions[I]), 'php.exe');
    if TFile.Exists(Candidate) then
    begin
      FCachedPhpExe := Candidate;
      FPhpExeCached := True;
      Exit(FCachedPhpExe);
    end;
  end;
  { Deliberately not caching the "nothing found" case: a missing PHP runtime is an
    unusual/error condition, and re-checking disk each time costs nothing extra in
    that path while letting a runtime fixed mid-session be picked up without a restart. }
end;

function TScriptEngine.SelectedNodeExe: string;
var
  Candidate: string;
  Directories: TArray<string>;
  SearchDirectory: string;
  BestCandidate: string;
begin
  Result := '';
  if not TDirectory.Exists(FPaths.NodeDir) then
    Exit;

  Candidate := TPath.Combine(FPaths.NodeDir, 'node.exe');
  if TFile.Exists(Candidate) then
    Exit(Candidate);

  Directories := TDirectory.GetDirectories(FPaths.NodeDir, '*', TSearchOption.soTopDirectoryOnly);
  BestCandidate := '';
  for SearchDirectory in Directories do
  begin
    Candidate := TPath.Combine(SearchDirectory, 'node.exe');
    if TFile.Exists(Candidate) and
      ((BestCandidate = '') or (CompareText(SearchDirectory, ExtractFileDir(BestCandidate)) > 0)) then
      BestCandidate := Candidate;
  end;
  Result := BestCandidate;
end;

function TScriptEngine.SelectedNodeVersion: string;
begin
  Result := ProbeVersion(SelectedNodeExe, '--version', FPaths.AppRoot);
end;

function TScriptEngine.ApacheExe: string;
begin
  Result := TPath.Combine(FPaths.ApacheBinDir, 'httpd.exe');
end;

function TScriptEngine.SelectedApacheVersion: string;
begin
  Result := ProbeVersion(ApacheExe, '-v', FPaths.ApacheBinDir);
end;

function TScriptEngine.SelectedMariaDbVersion: string;
begin
  Result := ProbeVersion(MariaDbClientExe, '--version', FPaths.MariaDbBinDir);
end;

class function TScriptEngine.IsAsciiPath(const Value: string): Boolean;
var
  I: Integer;
begin
  for I := 1 to Length(Value) do
    if (Ord(Value[I]) < 32) or (Ord(Value[I]) > 126) then
      Exit(False);
  Result := True;
end;

class function TScriptEngine.RelativePathBetween(const BaseDirectory,
  TargetPath: string): string;
var
  Base, Target, BaseRoot, TargetRoot: string;
  BaseParts, TargetParts: TArray<string>;
  Common, I: Integer;
begin
  Result := '';
  if (BaseDirectory = '') or (TargetPath = '') then
    Exit;
  Base := TPath.GetFullPath(BaseDirectory);
  Target := TPath.GetFullPath(TargetPath);
  BaseRoot := TPath.GetPathRoot(Base);
  TargetRoot := TPath.GetPathRoot(Target);
  if (BaseRoot = '') or not SameText(BaseRoot, TargetRoot) then
    Exit;
  if Length(Base) > Length(BaseRoot) then
    Base := ExcludeTrailingPathDelimiter(Base);
  if Length(Target) > Length(TargetRoot) then
    Target := ExcludeTrailingPathDelimiter(Target);
  BaseParts := SplitString(Copy(Base, Length(BaseRoot) + 1, MaxInt), PathDelim);
  TargetParts := SplitString(Copy(Target, Length(TargetRoot) + 1, MaxInt), PathDelim);
  Common := 0;
  while (Common < Length(BaseParts)) and (Common < Length(TargetParts)) and
    SameText(BaseParts[Common], TargetParts[Common]) do
    Inc(Common);
  for I := Common to High(BaseParts) do
    if BaseParts[I] <> '' then
      Result := Result + PathDelim + '..';
  for I := Common to High(TargetParts) do
    if TargetParts[I] <> '' then
      Result := Result + PathDelim + TargetParts[I];
  if (Length(Result) > 0) and (Result[1] = PathDelim) then
    Delete(Result, 1, 1);
end;

class function TScriptEngine.BuildPhpConfigArgument(const IniFile, ExtDir,
  WorkingDirectory: string; out Argument: string): Boolean;
var
  ConfigPath: string;
  RelativePath: string;
begin
  Result := False;
  Argument := '';
  if IniFile <> '' then
    ConfigPath := IniFile
  else
    ConfigPath := ExtDir;
  if ConfigPath = '' then
    Exit;
  if IsAsciiPath(ConfigPath) then
    RelativePath := ''
  else
  begin
    RelativePath := RelativePathBetween(WorkingDirectory, ConfigPath);
    if (RelativePath = '') or not IsAsciiPath(RelativePath) then
      Exit;
  end;
  if IniFile <> '' then
  begin
    if RelativePath = '' then
      Argument := Format('-c "%s"', [ConfigPath])
    else
      Argument := Format('-c "%s"', [RelativePath]);
  end
  else
  begin
    if RelativePath = '' then
      Argument := Format('-d extension_dir="%s" -d extension=php_openssl.dll', [ConfigPath])
    else
      Argument := Format('-d extension_dir="%s" -d extension=php_openssl.dll', [RelativePath]);
  end;
  Result := True;
end;

function TScriptEngine.TryPhpCliPrefix(const PhpExe, WorkingDirectory: string;
  out Prefix, ErrorMessage: string): Boolean;
var
  IniFile: string;
  ExtDir: string;
begin
  Prefix := '';
  ErrorMessage := '';
  if PhpExe = '' then
    Exit(True);
  IniFile := FPaths.ActivePhpIniFile;
  ExtDir := IncludeTrailingPathDelimiter(ExtractFilePath(PhpExe)) + 'ext';
  if TFile.Exists(IniFile) then
  begin
    if BuildPhpConfigArgument(IniFile, '', WorkingDirectory, Prefix) then
      Exit(True);
    ErrorMessage := Format('The PHP configuration "%s" cannot be loaded safely by the Windows ' +
      'PHP CLI from working directory "%s". Use an ASCII-only installation and project path, ' +
      'or move the generated configuration so its relative path uses only ASCII characters.',
      [IniFile, WorkingDirectory]);
    Exit(False);
  end;
  if TDirectory.Exists(ExtDir) then
  begin
    if BuildPhpConfigArgument('', ExtDir, WorkingDirectory, Prefix) then
      Exit(True);
    ErrorMessage := Format('The PHP extension directory "%s" cannot be loaded safely by the ' +
      'Windows PHP CLI from working directory "%s". Use an ASCII-only installation and project path.',
      [ExtDir, WorkingDirectory]);
    Exit(False);
  end;
  Result := True;
end;

function TScriptEngine.MariaDbAdminExe: string;
begin
  Result := TPath.Combine(FPaths.MariaDbBinDir, 'mysqladmin.exe');
  if not TFile.Exists(Result) then
    Result := TPath.Combine(FPaths.MariaDbBinDir, 'mariadb-admin.exe');
end;

function TScriptEngine.DatabasePort: Integer;
var
  ConfigFile: string;
  JsonValue: TJSONValue;
  JsonObject: TJSONObject;
begin
  if FDbPortCached then
    Exit(FCachedDbPort);
  Result := 3307;
  ConfigFile := TPath.Combine(FPaths.ConfigDir, 'uniwamp.json');
  if TFile.Exists(ConfigFile) then
  begin
    JsonValue := TJSONObject.ParseJSONValue(TFile.ReadAllText(ConfigFile, TEncoding.UTF8));
    if Assigned(JsonValue) then
    try
      JsonObject := JsonValue as TJSONObject;
      if Assigned(JsonObject) then
        Result := JsonObject.GetValue<Integer>('databasePort');
    finally
      JsonValue.Free;
    end;
  end;
  FCachedDbPort := Result;
  FDbPortCached := True;
end;

function TScriptEngine.MariaDbRootPassword: string;
begin
  Result := LoadMariaDbRootPassword(FPaths);
end;

function TScriptEngine.MariaDbClientExe: string;
begin
  Result := TPath.Combine(FPaths.MariaDbBinDir, 'mysql.exe');
  if not TFile.Exists(Result) then
    Result := TPath.Combine(FPaths.MariaDbBinDir, 'mariadb.exe');
end;

function TScriptEngine.GenerateRandomPassword(const CharCount: Integer): string;
const
  { Deliberately excludes quote/backslash/space characters so the result is always safe
    to interpolate into a single-quoted SQL literal or a command-line argument. }
  Alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
var
  Guid: TGUID;
  RawBytes: TBytes;
  I: Integer;
begin
  { TGUID.NewGuid is backed by the OS CSPRNG (CoCreateGuid on Windows) - an adequate
    source of randomness for a locally-generated dev-database password. Each GUID
    contributes 16 raw bytes; pull as many GUIDs as needed for CharCount. }
  Result := '';
  while Length(Result) < CharCount do
  begin
    CreateGUID(Guid);
    SetLength(RawBytes, SizeOf(Guid));
    Move(Guid, RawBytes[0], SizeOf(Guid));
    for I := Low(RawBytes) to High(RawBytes) do
      Result := Result + Alphabet[(RawBytes[I] mod Length(Alphabet)) + 1];
  end;
  Result := Copy(Result, 1, CharCount);
end;

function TScriptEngine.ProbeVersion(const ExecutablePath, Arguments,
  WorkingDirectory: string; const Prefix: string): string;
var
  Output: string;
  FullArguments: string;
begin
  Result := '';
  if (ExecutablePath = '') or not TFile.Exists(ExecutablePath) then
    Exit;
  FullArguments := Trim(Prefix + ' ' + Arguments);
  if not TProcessManager.RunAndCaptureOutput(ExecutablePath, FullArguments, WorkingDirectory, Output, 15000) then
    Exit;
  Result := ExtractVersionToken(Output);
end;

class function TScriptEngine.ExtractVersionToken(const Value: string): string;
var
  Match: TMatch;
begin
  Result := '';
  Match := TRegEx.Match(Value, '(\d+(?:\.\d+)+)');
  if Match.Success then
    Result := Match.Groups[1].Value;
end;

class function TScriptEngine.CompareVersions(const LeftVersion,
  RightVersion: string): Integer;
var
  LeftParts: TArray<string>;
  RightParts: TArray<string>;
  I: Integer;
  LeftPart: Integer;
  RightPart: Integer;
  MaxParts: Integer;
begin
  if SameText(Trim(LeftVersion), Trim(RightVersion)) then
    Exit(0);

  LeftParts := SplitString(ExtractVersionToken(LeftVersion), '.');
  RightParts := SplitString(ExtractVersionToken(RightVersion), '.');
  MaxParts := Max(Length(LeftParts), Length(RightParts));
  for I := 0 to MaxParts - 1 do
  begin
    if I < Length(LeftParts) then
      LeftPart := StrToIntDef(LeftParts[I], 0)
    else
      LeftPart := 0;
    if I < Length(RightParts) then
      RightPart := StrToIntDef(RightParts[I], 0)
    else
      RightPart := 0;
    if LeftPart < RightPart then
      Exit(-1);
    if LeftPart > RightPart then
      Exit(1);
  end;
  Result := 0;
end;

function TScriptEngine.CreateDatabase(const DatabaseName: string; out Output: string): Boolean;
var
  ClientExe: string;
  Arguments: string;
  DefaultsFileName: string;
  AuthError: string;
begin
  Output := '';
  ClientExe := MariaDbAdminExe;
  if not TFile.Exists(ClientExe) then
  begin
    Output := 'MariaDB admin tool not found: ' + ClientExe;
    Exit(False);
  end;
  Arguments := '--protocol=tcp --host=127.0.0.1 --port=' + IntToStr(DatabasePort) + ' -uroot';
  Arguments := Arguments + ' create "' + DatabaseName + '"';
  DefaultsFileName := '';
  if MariaDbRootPassword <> '' then
  begin
    if not CreateMariaDbDefaultsExtraFile(FPaths, MariaDbRootPassword, DefaultsFileName, AuthError) then
    begin
      Output := 'MariaDB auth setup failed: ' + AuthError;
      Exit(False);
    end;
    Arguments := PrependDefaultsExtraFileArg(DefaultsFileName, Arguments);
  end;
  try
    Result := TProcessManager.RunAndCaptureOutput(ClientExe, Arguments, FPaths.MariaDbBinDir, Output, 600000);
  finally
    DeleteMariaDbDefaultsExtraFile(DefaultsFileName);
  end;
end;

function TScriptEngine.CreateDatabaseUser(const DatabaseName, Username, Password: string;
  out Output: string): Boolean;
var
  ClientExe: string;
  Arguments: string;
  Sql: string;
  Session: IInteractiveProcessSession;
  UserOutput: string;
  DefaultsFileName: string;
  AuthError: string;
begin
  Output := '';
  if not CreateDatabase(DatabaseName, Output) then
    Exit(False);

  { Username and Password are only ever generated by GenerateRandomPassword or taken from
    ValidateProjectName-checked project names (alphanumeric, '_' and '-' only), so they are
    safe to interpolate directly into single-quoted SQL literals here. Never pass
    unvalidated/free-form user input into this method. }
  ClientExe := MariaDbClientExe;
  if not TFile.Exists(ClientExe) then
  begin
    Output := 'MariaDB client tool not found: ' + ClientExe;
    Exit(False);
  end;

  Sql := Format('CREATE USER IF NOT EXISTS ''%0:s''@''127.0.0.1'' IDENTIFIED BY ''%1:s''; ' +
    'CREATE USER IF NOT EXISTS ''%0:s''@''localhost'' IDENTIFIED BY ''%1:s''; ' +
    'GRANT ALL PRIVILEGES ON `%2:s`.* TO ''%0:s''@''127.0.0.1''; ' +
    'GRANT ALL PRIVILEGES ON `%2:s`.* TO ''%0:s''@''localhost''; ' +
    'FLUSH PRIVILEGES;', [Username, Password, DatabaseName]);

  Arguments := '--protocol=tcp --host=127.0.0.1 --port=' + IntToStr(DatabasePort) + ' -uroot';
  DefaultsFileName := '';
  if MariaDbRootPassword <> '' then
  begin
    if not CreateMariaDbDefaultsExtraFile(FPaths, MariaDbRootPassword, DefaultsFileName, AuthError) then
    begin
      Output := Output + 'MariaDB auth setup failed: ' + AuthError;
      Exit(False);
    end;
  end;

  UserOutput := '';
  try
    Session := TProcessManager.StartInteractive(ClientExe,
      PrependDefaultsExtraFileArg(DefaultsFileName, Arguments), FPaths.MariaDbBinDir, nil, UserOutput);
    if not Assigned(Session) then
    begin
      Output := UserOutput;
      Exit(False);
    end;
    try
      if not Session.SendLine(Sql) then
      begin
        Output := 'Failed to send SQL to MariaDB client.';
        Exit(False);
      end;
      Session.CloseInput;
      if not Session.WaitForExit(600000) then
      begin
        Session.Terminate;
        Output := 'Timed out while creating the database user.';
        Exit(False);
      end;
      Result := Session.Success;
      UserOutput := Session.CapturedOutput;
    finally
      Session := nil;
    end;
  finally
    DeleteMariaDbDefaultsExtraFile(DefaultsFileName);
  end;
  Output := Output + UserOutput;
  if Result then
  begin
    FDbName := DatabaseName;
    FDbUser := Username;
    FDbPassword := Password;
  end;
end;

type
  TOutputRedactorSink = class
  private
    FRedactor: TDiagnosticRedactor;
    FInner: TScriptOutputEvent;
    procedure Emit(const Text: string);
  public
    constructor Create(const Inner: TScriptOutputEvent);
    destructor Destroy; override;
    function MakeHandler: TScriptOutputEvent;
    procedure Flush;
  end;

constructor TOutputRedactorSink.Create(const Inner: TScriptOutputEvent);
begin
  inherited Create;
  FRedactor := TDiagnosticRedactor.Create;
  FInner := Inner;
end;

destructor TOutputRedactorSink.Destroy;
begin
  FRedactor.Free;
  inherited;
end;

procedure TOutputRedactorSink.Emit(const Text: string);
var
  SafeText: string;
begin
  if not Assigned(FInner) then
    Exit;
  SafeText := FRedactor.Push(Text);
  if SafeText <> '' then
    FInner(SafeText);
end;

function TOutputRedactorSink.MakeHandler: TScriptOutputEvent;
begin
  Result := procedure(const Text: string)
    begin
      Emit(Text);
    end;
end;

procedure TOutputRedactorSink.Flush;
var
  SafeText: string;
begin
  if not Assigned(FInner) then
    Exit;
  SafeText := FRedactor.Flush;
  if SafeText <> '' then
    FInner(SafeText);
end;

function TScriptEngine.ExpandTokens(const Value: string;
  const Item: TScriptCatalogItem; const ProjectName: string): string;
begin
  Result := Value;
  Result := StringReplace(Result, '${appRoot}', FPaths.AppRoot, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '${runtime}', FPaths.RuntimeDir, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '${tools}', FPaths.ToolsDir, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '${www}', FPaths.WwwDir, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '${vhosts}', FPaths.VHostsDir, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '${tmp}', FPaths.TmpDir, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '${itemId}', Item.Id, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '${projectName}', ProjectName, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '${php}', SelectedPhpExe, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '${dbHost}', '127.0.0.1', [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '${dbPort}', IntToStr(DatabasePort), [rfReplaceAll, rfIgnoreCase]);
  { dbName/dbUser/dbPassword are only populated once a create_database_user step has run.
    A catalog entry must place that step before any step that references these tokens. }
  Result := StringReplace(Result, '${dbName}', FDbName, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '${dbUser}', FDbUser, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '${dbPassword}', FDbPassword, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '${adminPassword}', FAdminPassword, [rfReplaceAll, rfIgnoreCase]);
end;

function TScriptEngine.SafePath(const Value, Description: string): string;
var
  RootPath: string;
  CandidatePath: string;
begin
  CandidatePath := ExpandFileName(Value);
  RootPath := IncludeTrailingPathDelimiter(ExpandFileName(FPaths.AppRoot));
  if (not SameText(CandidatePath, ExcludeTrailingPathDelimiter(RootPath))) and
     (Pos(LowerCase(RootPath), LowerCase(IncludeTrailingPathDelimiter(CandidatePath))) <> 1) then
    raise EArgumentException.CreateFmt('%s is outside the UniWamp root: %s',
      [Description, CandidatePath]);
  Result := CandidatePath;
end;

function TScriptEngine.CopyDirectory(const SourceDirectory,
  DestinationDirectory: string): Boolean;
var
  Directory: string;
  FileName: string;
begin
  Result := False;
  if not TDirectory.Exists(SourceDirectory) then
    Exit;
  EnsureDirectory(DestinationDirectory);
  for FileName in TDirectory.GetFiles(SourceDirectory) do
    TFile.Copy(FileName, TPath.Combine(DestinationDirectory, ExtractFileName(FileName)), True);
  for Directory in TDirectory.GetDirectories(SourceDirectory) do
    if not CopyDirectory(Directory,
      TPath.Combine(DestinationDirectory, ExtractFileName(ExcludeTrailingPathDelimiter(Directory)))) then
      Exit;
  Result := True;
end;

type
  TDownloadProgressHandler = class
    FOnOutput: TScriptOutputEvent;
    procedure ReceiveData(const Sender: TObject; AContentLength, AReadCount: Int64; var AAbort: Boolean);
  end;

procedure TDownloadProgressHandler.ReceiveData(const Sender: TObject; AContentLength, AReadCount: Int64; var AAbort: Boolean);
var
  Percent: Integer;
begin
  if Assigned(FOnOutput) and (AContentLength > 0) then
  begin
    Percent := Trunc((AReadCount / AContentLength) * 100);
    FOnOutput(Format('[PROGRESS] %d', [Percent]));
  end;
end;

function TScriptEngine.RunStep(const Step: TScriptStep;
  const Item: TScriptCatalogItem; const ProjectName: string; out Output: string;
  const OnOutput: TScriptOutputEvent; const OnSessionStarted: TScriptSessionEvent): Boolean;
var
  SourcePath: string;
  DestinationPath: string;
  ExecutablePath: string;
  WorkingDirectory: string;
  Arguments: string;
  Client: THTTPClient;
  FileStream: TFileStream;
  ZipFile: TZipFile;
  ProgressHandler: TDownloadProgressHandler;
  Session: IInteractiveProcessSession;
  StartError: string;
  ArgParts: TArray<string>;
  ArgIndex: Integer;
  BuiltPart: string;
  PolicyError: string;
  PromptSecret: string;
  PromptOk: Boolean;
  PhpPrefix: string;
  PhpPrefixError: string;
begin
  Output := '';
  Result := False;
  if Step.StepType = 'create_directory' then
  begin
    EnsureDirectory(SafePath(ExpandTokens(Step.Destination, Item, ProjectName), 'Directory'));
    Exit(True);
  end;
  if Step.StepType = 'write_file' then
  begin
    DestinationPath := SafePath(ExpandTokens(Step.Destination, Item, ProjectName), 'File');
    EnsureDirectory(ExtractFilePath(DestinationPath));
    TFile.WriteAllText(DestinationPath, ExpandTokens(Step.Content, Item, ProjectName), TEncoding.UTF8);
    Exit(True);
  end;
  if Step.StepType = 'copy_tree' then
  begin
    SourcePath := SafePath(ExpandTokens(Step.Source, Item, ProjectName), 'Source');
    DestinationPath := SafePath(ExpandTokens(Step.Destination, Item, ProjectName), 'Destination');
    Exit(CopyDirectory(SourcePath, DestinationPath));
  end;
  if Step.StepType = 'download' then
  begin
    DestinationPath := SafePath(ExpandTokens(Step.Destination, Item, ProjectName), 'Download destination');
    EnsureDirectory(ExtractFilePath(DestinationPath));
    Client := THTTPClient.Create;
    try
      ProgressHandler := TDownloadProgressHandler.Create;
      try
        ProgressHandler.FOnOutput := OnOutput;
        Client.OnReceiveData := ProgressHandler.ReceiveData;
        FileStream := TFileStream.Create(DestinationPath, fmCreate);
        try
          Client.Get(ExpandTokens(Step.Url, Item, ProjectName), FileStream);
        finally
          FileStream.Free;
        end;
      finally
        ProgressHandler.Free;
      end;
    finally
      Client.Free;
    end;
    Exit(True);
  end;
  if Step.StepType = 'extract_zip' then
  begin
    SourcePath := SafePath(ExpandTokens(Step.Source, Item, ProjectName), 'Archive');
    DestinationPath := SafePath(ExpandTokens(Step.Destination, Item, ProjectName), 'Extraction destination');
    EnsureDirectory(DestinationPath);
    ZipFile := TZipFile.Create;
    try
      ZipFile.Open(SourcePath, zmRead);
      if not ExtractZipSafely(ZipFile, DestinationPath, Output) then
        Exit(False);
    finally
      ZipFile.Free;
    end;
    Exit(True);
  end;
  if Step.StepType = 'run' then
  begin
    PolicyError := ValidateStepCredentialPolicy(Step);
    if PolicyError <> '' then
    begin
      Output := PolicyError;
      Exit(False);
    end;
    ExecutablePath := SafePath(ExpandTokens(Step.Executable, Item, ProjectName), 'Executable');
    WorkingDirectory := SafePath(ExpandTokens(Step.WorkingDirectory, Item, ProjectName), 'Working directory');
    Arguments := '';
    if Trim(Step.Arguments) <> '' then
    begin
      if not TStructuredArguments.SplitTemplate(Step.Arguments, ArgParts, PolicyError) then
      begin
        Output := 'Unsafe script arguments: ' + PolicyError;
        Exit(False);
      end;
      for ArgIndex := Low(ArgParts) to High(ArgParts) do
      begin
        BuiltPart := ExpandTokens(ArgParts[ArgIndex], Item, ProjectName);
        if (Pos('${', BuiltPart) > 0) or ContainsCredentialToken(BuiltPart) then
        begin
          Output := 'Unsafe script arguments: unresolved or credential placeholder in argument ' +
            IntToStr(ArgIndex + 1) + '.';
          Exit(False);
        end;
        if Pos(#0, BuiltPart) > 0 then
        begin
          Output := 'Unsafe script arguments: control character in argument ' +
            IntToStr(ArgIndex + 1) + '.';
          Exit(False);
        end;
        Arguments := Trim(Arguments + ' ' + TStructuredArguments.QuoteArgument(BuiltPart));
      end;
    end;
    if SameText(ExtractFileName(ExecutablePath), 'php.exe') then
    begin
      if not TryPhpCliPrefix(ExecutablePath, WorkingDirectory, PhpPrefix, PhpPrefixError) then
      begin
        Output := PhpPrefixError;
        Exit(False);
      end;
      Arguments := Trim(PhpPrefix + ' ' + Arguments);
    end;
    Session := TProcessManager.StartInteractive(ExecutablePath, Arguments, WorkingDirectory, OnOutput, StartError);
    if not Assigned(Session) then
    begin
      Output := StartError;
      Exit(False);
    end;
    try
      if Assigned(OnSessionStarted) then
        OnSessionStarted(Session);
      if Step.CredentialPrompt <> '' then
      begin
        PromptSecret := '';
        if Step.CredentialPrompt = 'dbpass' then
          PromptSecret := FDbPassword
        else if Step.CredentialPrompt = 'adminpass' then
          PromptSecret := FAdminPassword;
        PromptOk := (PromptSecret <> '') and Session.SendLine(PromptSecret);
        Session.CloseInput;
        if not PromptOk then
        begin
          Session.Terminate;
          Output := 'Credential prompt could not be delivered over standard input.';
          Exit(False);
        end;
      end;
      if (Step.TimeoutMs > 0) and not Session.WaitForExit(Step.TimeoutMs) then
      begin
        Session.Terminate;
        Output := Session.CapturedOutput;
        if Trim(Output) <> '' then
          Output := Output + sLineBreak;
        Output := Output + Format('Timed out after %d ms.', [Step.TimeoutMs]);
        Exit(False);
      end;
      Output := Session.CapturedOutput;
      Exit(Session.Success);
    finally
      if Assigned(OnSessionStarted) then
        OnSessionStarted(nil);
    end;
  end;
  if Step.StepType = 'create_database' then
  begin
    Output := '';
    if not CreateDatabase(ExpandTokens(Step.Destination, Item, ProjectName), Output) then
      Exit(False);
    Exit(True);
  end;
  if Step.StepType = 'create_database_user' then
  begin
    Output := '';
    (* The database name is whatever the catalog entry configures (conventionally
       "${projectName}_db" so it reads clearly in phpMyAdmin/Adminer next to other
       schemas). The username is deliberately derived from the raw project name, not
       from the database name string - otherwise a "_db"-suffixed database would also
       produce a "_db"-suffixed username, which is just noise. MySQL usernames are
       capped at 32 chars; project names are already restricted to a safe charset by
       ValidateProjectName before they ever reach the engine. *)
    DestinationPath := ExpandTokens(Step.Destination, Item, ProjectName);
    PolicyError := GenerateRandomPassword(24);
    if not CreateDatabaseUser(DestinationPath, Copy(ProjectName, 1, 32),
      PolicyError, Output) then
      Exit(False);
    TSecretRegistry.RegisterSecret(PolicyError);
    FAdminPassword := GenerateRandomPassword(16);
    TSecretRegistry.RegisterSecret(FAdminPassword);
    if Assigned(OnOutput) then
      OnOutput(FormatGeneratedAdminPasswordMessage(FDbName, FDbUser));
    Exit(True);
  end;
  Output := 'Unknown script step type: ' + Step.StepType;
end;

function TScriptEngine.Execute(const Item: TScriptCatalogItem; const ProjectName: string;
  const OnOutput: TScriptOutputEvent; const OnSessionStarted: TScriptSessionEvent;
  const CreateDatabase: Boolean): TScriptExecutionResult;
var
  I: Integer;
  StepOutput: string;
  Sink: TOutputRedactorSink;
  SafeOutput: TScriptOutputEvent;
begin
  Result.Success := False;
  Result.CompletedSteps := 0;
  Result.Message := '';
  Result.Output := '';
  Sink := nil;
  SafeOutput := nil;
  if Assigned(OnOutput) then
  begin
    Sink := TOutputRedactorSink.Create(OnOutput);
    SafeOutput := Sink.MakeHandler();
  end;
  FDbName := '';
  FDbUser := '';
  FDbPassword := '';
  FAdminPassword := '';
  StepOutput := '';
  try
    if Item.Disabled then
    begin
      if Trim(Item.DisabledReason) <> '' then
        Result.Message := Item.Name + ' automatic installation is disabled: ' + Item.DisabledReason
      else
        Result.Message := Item.Name + ' automatic installation is disabled because its recipe cannot deliver credentials securely.';
      Exit;
    end;
    try
      for I := Low(Item.Steps) to High(Item.Steps) do
      begin
        if Item.Steps[I].RequiresDatabase and not CreateDatabase then
        begin
          Inc(Result.CompletedSteps);
          if Assigned(SafeOutput) then
            SafeOutput(Format('Skipped step %d (%s) - database creation is disabled for this install.',
              [I + 1, Item.Steps[I].StepType]));
          Continue;
        end;
        if not RunStep(Item.Steps[I], Item, ProjectName, StepOutput, SafeOutput, OnSessionStarted) then
        begin
          Result.Message := Format('Step %d failed.', [I + 1]);
          Result.Output := RedactSensitiveValue(StepOutput);
          Exit;
        end;
        Inc(Result.CompletedSteps);
        if Assigned(SafeOutput) and (Trim(StepOutput) <> '') and
          not SameText(Item.Steps[I].StepType, 'run') then
          SafeOutput(StepOutput);
        if StepOutput <> '' then
          Result.Output := Result.Output + StepOutput + sLineBreak;
      end;
      Result.Success := True;
      if CreateDatabase then
        Result.Message := Format('%s completed successfully.', [Item.Name])
      else
        Result.Message := Format('%s scaffolded (no database was created - install steps that ' +
          'need one were skipped).', [Item.Name]);
    except
      on E: Exception do
      begin
        Result.Success := False;
        Result.Message := RedactSensitiveValue(E.Message);
        Result.Output := RedactSensitiveValue(StepOutput);
      end;
    end;
  finally
    if not Result.Success then
    begin
      if FDbPassword <> '' then
        TSecretRegistry.ForgetSecret(FDbPassword);
      if FAdminPassword <> '' then
        TSecretRegistry.ForgetSecret(FAdminPassword);
      FAdminPassword := '';
    end;
    if Assigned(Sink) then
    begin
      Sink.Flush;
      Sink.Free;
    end;
  end;
end;

function TScriptEngine.TakeAdminCredential: TAdminCredentialHandoff;
begin
  Result := TAdminCredentialHandoff.Create;
  Result.SetCredential(FAdminPassword);
  FAdminPassword := '';
end;

class function TScriptEngine.ValidateStepCredentialPolicy(const Step: TScriptStep): string;
begin
  Result := '';
  if not SameText(Step.StepType, 'run') then
    Exit;
  if TStructuredArguments.ContainsCredentialPlaceholder(Step.Arguments) then
  begin
    Result := 'This recipe step passes a generated credential as a child-process argument, ' +
      'which is not allowed. The recipe must be updated to use a private credential channel.';
    Exit;
  end;
  if (Step.CredentialPrompt <> '') and (Step.CredentialPrompt <> 'dbpass') and
     (Step.CredentialPrompt <> 'adminpass') then
    Result := 'Unsupported credential prompt channel: ' + Step.CredentialPrompt;
end;

function TScriptEngine.ValidateRequirements(const Item: TScriptCatalogItem;
  const CreateDatabase: Boolean): TScriptPreflightResult;
var
  Details: TStringList;
  Errors: TStringList;
  InstalledVersion: string;
  MissingVersionText: string;
  I: Integer;
  PolicyError: string;
begin
  Result.Success := True;
  Result.Summary := '';
  Result.ErrorMessage := '';
  Details := TStringList.Create;
  Errors := TStringList.Create;
  try
    MissingVersionText := 'not detected';

    InstalledVersion := SelectedPhpVersion;
    if InstalledVersion = '' then
      Details.Add('PHP: not detected')
    else
      Details.Add('PHP: ' + InstalledVersion);
    if Trim(Item.Requirements.PhpMinVersion) <> '' then
    begin
      Details[Details.Count - 1] := Details[Details.Count - 1] +
        ' (minimum ' + Item.Requirements.PhpMinVersion + ')';
      if (InstalledVersion = '') or
         (CompareVersions(InstalledVersion, Item.Requirements.PhpMinVersion) < 0) then
        Errors.Add(Format('%s requires PHP %s or newer. Installed: %s.',
          [Item.Name, Item.Requirements.PhpMinVersion, IfThen(InstalledVersion = '', MissingVersionText, InstalledVersion)]));
    end;

    if Trim(Item.Requirements.NodeMinVersion) <> '' then
    begin
      InstalledVersion := SelectedNodeVersion;
      if InstalledVersion = '' then
        Details.Add('Node.js: not detected')
      else
        Details.Add('Node.js: ' + InstalledVersion);
      Details[Details.Count - 1] := Details[Details.Count - 1] +
        ' (minimum ' + Item.Requirements.NodeMinVersion + ')';
      if (InstalledVersion = '') or
         (CompareVersions(InstalledVersion, Item.Requirements.NodeMinVersion) < 0) then
        Errors.Add(Format('%s requires Node.js %s or newer. Installed: %s.',
          [Item.Name, Item.Requirements.NodeMinVersion, IfThen(InstalledVersion = '', MissingVersionText, InstalledVersion)]));
    end;

    if Trim(Item.Requirements.ApacheMinVersion) <> '' then
    begin
      InstalledVersion := SelectedApacheVersion;
      if InstalledVersion = '' then
        Details.Add('Apache: not detected')
      else
        Details.Add('Apache: ' + InstalledVersion);
      Details[Details.Count - 1] := Details[Details.Count - 1] +
        ' (minimum ' + Item.Requirements.ApacheMinVersion + ')';
      if (InstalledVersion = '') or
         (CompareVersions(InstalledVersion, Item.Requirements.ApacheMinVersion) < 0) then
        Errors.Add(Format('%s requires Apache %s or newer. Installed: %s.',
          [Item.Name, Item.Requirements.ApacheMinVersion, IfThen(InstalledVersion = '', MissingVersionText, InstalledVersion)]));
    end;

    if CreateDatabase and (Item.RequiresDatabase or (Trim(Item.Requirements.MariaDbMinVersion) <> '')) then
    begin
      InstalledVersion := SelectedMariaDbVersion;
      if InstalledVersion = '' then
        Details.Add('MariaDB: not detected')
      else
        Details.Add('MariaDB: ' + InstalledVersion);
      if Trim(Item.Requirements.MariaDbMinVersion) <> '' then
      begin
        Details[Details.Count - 1] := Details[Details.Count - 1] +
          ' (minimum ' + Item.Requirements.MariaDbMinVersion + ')';
        if (InstalledVersion = '') or
           (CompareVersions(InstalledVersion, Item.Requirements.MariaDbMinVersion) < 0) then
          Errors.Add(Format('%s requires MariaDB %s or newer. Installed: %s.',
            [Item.Name, Item.Requirements.MariaDbMinVersion, IfThen(InstalledVersion = '', MissingVersionText, InstalledVersion)]));
      end
      else if InstalledVersion = '' then
        Errors.Add(Format('%s needs MariaDB tools for the database setup steps, but no MariaDB client was detected.',
          [Item.Name]));
    end;

    for I := Low(Item.Steps) to High(Item.Steps) do
    begin
      PolicyError := ValidateStepCredentialPolicy(Item.Steps[I]);
      if PolicyError <> '' then
        Errors.Add(Format('Step %d: %s', [I + 1, PolicyError]));
    end;

    if Trim(Item.Requirements.Notes) <> '' then
      Details.Add('Notes: ' + Item.Requirements.Notes);

    if Details.Count = 0 then
      Details.Add('No explicit minimum requirements are declared for this script.');

    Result.Summary := Trim(Details.Text);
    if Errors.Count > 0 then
    begin
      Result.Success := False;
      Result.ErrorMessage := Trim(Errors.Text);
    end;
  finally
    Details.Free;
    Errors.Free;
  end;
end;

end.
