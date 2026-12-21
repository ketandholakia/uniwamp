unit Core.UniWamp.MariaDbManager;

interface

uses
  System.SysUtils,
  Core.UniWamp.Config,
  Core.UniWamp.Paths,
  Core.UniWamp.Types,
  Core.UniWamp.ServiceSupervisor,
  Core.UniWamp.ServiceLifecycle;

type
  IMariaDbManager = interface
    ['{FBAA40F6-5B8D-4E3D-8D7E-8C2F8E74F5B1}']
    function IsRunning: Boolean;
    function Start: TRuntimeActionResult;
    function Stop: TRuntimeActionResult;
    function Restart: TRuntimeActionResult;
    function SetRootPassword(const NewPassword: string): TRuntimeActionResult;
  end;

  TMariaDbManager = class(TInterfacedObject, IMariaDbManager)
  private
    FPaths: TAppPaths;
    FConfig: TUniWampConfig;
    FLastShutdownOutcome: TShutdownOutcome;
    function MariaDbExe: string;
    function MariaDbInstallDbExe: string;
    function MysqlAdminExe: string;
    function MariaDbSystemDatabaseReady(const MysqlDir: string): Boolean;
    function ValidateMariaDbPorts(out ErrorMessage: string): Boolean;
    function EnsureMariaDbInitialized(out ErrorMessage: string): Boolean;
    function WaitForMariaDbStartup(const ProcessId: Cardinal; out ErrorMessage: string;
      out ProcessRetained: Boolean): Boolean;
    function ShutdownOwnedMariaDb(const Expected: TProcessIdentity): TShutdownResult;
    procedure ApplyMariaDbState(const State: TServiceProcessState);
    procedure ClearMariaDbState;
    procedure FailMariaDbStart(const ErrorMessage: string);
    function MariaDbIdentityMarkerFile: string;
    function ReadOwnedMariaDbIdentity(out Identity: TProcessIdentity): Boolean;
  public
    constructor Create(const Paths: TAppPaths; Config: TUniWampConfig);
    function IsRunning: Boolean;
    function Start: TRuntimeActionResult;
    function Stop: TRuntimeActionResult;
    function Restart: TRuntimeActionResult;
    function SetRootPassword(const NewPassword: string): TRuntimeActionResult;
    property LastShutdownOutcome: TShutdownOutcome read FLastShutdownOutcome;
  end;

implementation

uses
  System.Classes,
  System.IOUtils,
  Winapi.Windows,
  Core.UniWamp.ProcessManager,
  Core.UniWamp.ConfigGenerator,
  Core.UniWamp.MariaDbAuth,
  Core.UniWamp.Secrets,
  Core.UniWamp.PortUtils,
  Core.UniWamp.Diagnostics;

constructor TMariaDbManager.Create(const Paths: TAppPaths; Config: TUniWampConfig);
begin
  inherited Create;
  FPaths := Paths;
  FConfig := Config;
end;

function TMariaDbManager.MariaDbExe: string;
begin
  Result := TPath.Combine(FPaths.MariaDbBinDir, 'mariadbd.exe');
end;

function TMariaDbManager.MariaDbIdentityMarkerFile: string;
begin
  Result := TPath.Combine(FPaths.LogsDir, 'mariadb.identity');
end;

function TMariaDbManager.ReadOwnedMariaDbIdentity(out Identity: TProcessIdentity): Boolean;
begin
  Result := ReadIdentityMarker(MariaDbIdentityMarkerFile, Identity);
  if Result and not (IsIdentityBoundToService(Identity, FPaths.AppRoot, srMariaDb) and
    SameText(ExpandFileName(Identity.ImagePath), ExpandFileName(MariaDbExe))) then
  begin
    Identity.ProcessId := 0;
    Identity.CreationTime := 0;
    Identity.ImagePath := '';
    Identity.RootDir := '';
    Result := False;
  end;
end;

function TMariaDbManager.MariaDbInstallDbExe: string;
begin
  Result := TPath.Combine(FPaths.MariaDbBinDir, 'mariadb-install-db.exe');
  if not FileExists(Result) then
    Result := TPath.Combine(FPaths.MariaDbBinDir, 'mysql_install_db.exe');
end;

function TMariaDbManager.MariaDbSystemDatabaseReady(const MysqlDir: string): Boolean;
const
  RequiredSystemFiles: array[0..5] of string = (
    'db.frm',
    'db.MAD',
    'db.MAI',
    'user.frm',
    'servers.frm',
    'global_priv.frm'
  );
var
  I: Integer;
begin
  Result := DirectoryExists(MysqlDir);
  if not Result then
    Exit;

  for I := Low(RequiredSystemFiles) to High(RequiredSystemFiles) do
    if not FileExists(TPath.Combine(MysqlDir, RequiredSystemFiles[I])) then
      Exit(False);
end;

function TMariaDbManager.IsRunning: Boolean;
var
  State: TServiceProcessState;
  Identity: TProcessIdentity;
begin
  State.Running := False;
  State.ProcessId := 0;
  State.Source := 'verified-identity';
  if ReadOwnedMariaDbIdentity(Identity) and
    (VerifyProcessIdentity(Identity, CreateDefaultProcessBackend) = idVerified) then
  begin
    State.Running := True;
    State.ProcessId := Identity.ProcessId;
  end;
  Result := State.Running;
  if State.Running or (FConfig.MariaDbPid = 0) then
    ApplyMariaDbState(State);
end;

procedure TMariaDbManager.ApplyMariaDbState(const State: TServiceProcessState);
begin
  FConfig.MariaDbPid := State.ProcessId;
  FConfig.MariaDbRunning := State.Running;
end;

procedure TMariaDbManager.ClearMariaDbState;
begin
  FConfig.MariaDbPid := 0;
  FConfig.MariaDbRunning := False;
end;

procedure TMariaDbManager.FailMariaDbStart(const ErrorMessage: string);
begin
  ClearMariaDbState;
  FConfig.LastMariaDbError := ErrorMessage;
end;

function TMariaDbManager.MysqlAdminExe: string;
begin
  Result := TPath.Combine(FPaths.MariaDbBinDir, 'mysqladmin.exe');
end;

function TMariaDbManager.ValidateMariaDbPorts(out ErrorMessage: string): Boolean;
var
  MariaDbRunningNow: Boolean;
  OwnerInfo: string;
begin
  Result := True;
  ErrorMessage := '';
  MariaDbRunningNow := IsRunning or FConfig.MariaDbRunning;
  if not IsTcpPortAvailable(FConfig.DatabasePort) and not MariaDbRunningNow then
  begin
    Result := False;
    OwnerInfo := DescribeTcpPortOwner(FConfig.DatabasePort);
    if OwnerInfo <> '' then
      ErrorMessage := Format('Database port %d is already in use by %s.', [FConfig.DatabasePort, OwnerInfo])
    else
      ErrorMessage := Format('Database port %d is already in use.', [FConfig.DatabasePort]);
    Exit;
  end;
end;

function TMariaDbManager.EnsureMariaDbInitialized(out ErrorMessage: string): Boolean;
const
  MariaDbInitTimeoutMs = 60000;
var
  DataDir: string;
  MysqlDir: string;
  DataSubDirs: TArray<string>;
  DataFiles: TArray<string>;
  BackupDir: string;
  HelperExe: string;
  ServerExe: string;
  BootstrapOutput: string;
  BootstrapCommand: string;
  HadDirtyDataDir: Boolean;
begin
  Result := False;
  ErrorMessage := '';
  HadDirtyDataDir := False;
  DataDir := TPath.Combine(FPaths.MariaDbDir, 'data');
  MysqlDir := TPath.Combine(DataDir, 'mysql');

  if MariaDbSystemDatabaseReady(MysqlDir) then
  begin
    Result := True;
    Exit;
  end;

  HelperExe := MariaDbInstallDbExe;
  if not FileExists(HelperExe) then
  begin
    ErrorMessage := 'MariaDB initializer not found: ' + HelperExe;
    Exit;
  end;

  if DirectoryExists(DataDir) then
  begin
    DataSubDirs := TDirectory.GetDirectories(DataDir);
    DataFiles := TDirectory.GetFiles(DataDir);
    if (Length(DataSubDirs) > 0) or (Length(DataFiles) > 0) or DirectoryExists(MysqlDir) then
    begin
      HadDirtyDataDir := True;
      BackupDir := TPath.Combine(TPath.GetDirectoryName(DataDir),
        'data.bak-' + FormatDateTime('yyyymmdd-hhnnss', Now));
      AppendTextToLogFile(TPath.Combine(FPaths.LogsDir, 'mariadb-error.log'),
        'MariaDB data directory is not clean. Moving "' + DataDir + '" to "' + BackupDir + '".');
      try
        TDirectory.Move(DataDir, BackupDir);
      except
        on E: Exception do
        begin
          ErrorMessage := 'MariaDB data directory could not be backed up: ' + E.Message;
          Exit;
        end;
      end;
    end;
    ForceDirectories(DataDir);
  end
  else
    ForceDirectories(DataDir);

  if not DirectoryExists(DataDir) then
  begin
    ErrorMessage := 'MariaDB data directory could not be created.';
    Exit;
  end;

  ServerExe := TPath.Combine(FPaths.MariaDbBinDir, 'mysqld.exe');
  if not FileExists(ServerExe) and FileExists(MariaDbExe) then
    TFile.Copy(MariaDbExe, ServerExe, True);

  BootstrapCommand := '--datadir="' + DataDir + '" --port=' + FConfig.DatabasePort.ToString +
    ' --default-user --verbose-bootstrap';
  AppendTextToLogFile(TPath.Combine(FPaths.LogsDir, 'mariadb-error.log'),
    'MariaDB init command: "' + HelperExe + '" ' + BootstrapCommand);

  if not TProcessManager.RunAndCaptureOutput(
    HelperExe,
    BootstrapCommand,
    FPaths.MariaDbBinDir,
    BootstrapOutput,
    MariaDbInitTimeoutMs) then
  begin
    ErrorMessage := Trim(BootstrapOutput);
    if ErrorMessage = '' then
      ErrorMessage := 'MariaDB initialization timed out while creating the system database.';
    if HadDirtyDataDir then
      ErrorMessage := ErrorMessage + ' The dirty data directory was backed up before retrying initialization.';
    AppendTextToLogFile(TPath.Combine(FPaths.LogsDir, 'mariadb-error.log'),
      'MariaDB init output:' + sLineBreak + ErrorMessage);
    Exit;
  end;

  AppendTextToLogFile(TPath.Combine(FPaths.LogsDir, 'mariadb-error.log'),
    'MariaDB init output:' + sLineBreak + Trim(BootstrapOutput));
  if not MariaDbSystemDatabaseReady(MysqlDir) then
  begin
    ErrorMessage := 'MariaDB initialization did not create the mysql system database.';
    if HadDirtyDataDir then
      ErrorMessage := ErrorMessage + ' The dirty data directory was backed up before retrying initialization.';
    Exit;
  end;

  Result := True;
end;

function TMariaDbManager.ShutdownOwnedMariaDb(const Expected: TProcessIdentity): TShutdownResult;
const
  StaleCredentialAgeSeconds = 24 * 60 * 60;
var
  Backend: IProcessBackend;
  Request: TShutdownRequest;
  Password, DefaultsFileName, AuthError: string;
begin
  Result.Success := False;
  Result.Outcome := shIdentityUnverified;
  Result.ProcessId := Expected.ProcessId;
  Result.Detail := '';
  Result.HelperExited := True;
  CleanupStaleMariaDbCredentialFiles(FPaths.TmpDir, StaleCredentialAgeSeconds);
  Backend := CreateDefaultProcessBackend;
  Request := DefaultShutdownRequest(srMariaDb, Expected);
  Request.HelperExe := MysqlAdminExe;
  Request.HelperWorkingDirectory := FPaths.MariaDbBinDir;
  Request.GracefulTimeoutMs := 8000;
  Request.ForceTimeoutMs := 4000;
  Request.RequireCleanHelperExit := True;
  Request.AllowForcedTermination := False;
  Password := Trim(FConfig.MariaDbRootPassword);
  if (Password = '') and HasUnavailableMariaDbRootPassword(FPaths) then
  begin
    Result.Outcome := shCredentialUnavailable;
    Result.Detail := 'Protected MariaDB credential exists but could not be decrypted.';
    Exit;
  end;
  if Password = '' then
    Password := Trim(LoadMariaDbRootPassword(FPaths));
  DefaultsFileName := '';
  if Password <> '' then
  begin
    if not CreateMariaDbDefaultsExtraFile(FPaths, Password, DefaultsFileName, AuthError) then
    begin
      Result.Outcome := shCredentialUnavailable;
      Result.Detail := RedactLifecycleDetail('Protected temporary credential file could not be created: ' + AuthError);
      Exit;
    end;
  end;
  try
    Request.HelperArguments := BuildMariaDbAuthenticatedShutdownArgs(DefaultsFileName, FConfig.DatabasePort);
    Result := ExecuteOwnedShutdown(Request, Backend);
  finally
    FinalizeOwnedShutdownCredentialFile(DefaultsFileName, Result.HelperExited, Result);
  end;
end;

function TMariaDbManager.WaitForMariaDbStartup(const ProcessId: Cardinal; out ErrorMessage: string;
  out ProcessRetained: Boolean): Boolean;
const
  StartupTimeoutMs = 30000;
  PollIntervalMs = 250;
var
  Backend: IProcessBackend;
  Expected: TProcessIdentity;
  Options: TReadinessOptions;
  Outcome: TReadinessOutcome;
  Shutdown: TShutdownResult;
  MarkerError: string;
begin
  Result := False;
  ErrorMessage := '';
  ProcessRetained := False;
  Backend := CreateDefaultProcessBackend;
  if not Backend.GetProcessIdentity(ProcessId, Expected, ErrorMessage) then
  begin
    ErrorMessage := 'MariaDB process identity could not be established: ' + ErrorMessage;
    Exit;
  end;
  Expected := BuildServiceIdentity(Expected, FPaths.AppRoot, srMariaDb);
  if not SameText(ExpandFileName(Expected.ImagePath), ExpandFileName(MariaDbExe)) then
  begin
    ErrorMessage := 'MariaDB process identity does not match the managed mariadbd executable.';
    Exit;
  end;
  SetLength(Options.Ports, 1);
  Options.Ports[0] := FConfig.DatabasePort;
  Options.HttpPort := 0;
  Options.HttpsPort := 0;
  Options.DatabasePort := FConfig.DatabasePort;
  Outcome := WaitForReadinessEx(Expected, Options, StartupTimeoutMs, PollIntervalMs, Backend);
  if Outcome.Ready then
  begin
    if WriteIdentityMarker(MariaDbIdentityMarkerFile, Expected, MarkerError) then
    begin
      Result := True;
      Exit;
    end;
    ErrorMessage := 'MariaDB readiness succeeded but process identity marker could not be written: ' +
      MarkerError;
    Shutdown := ShutdownOwnedMariaDb(Expected);
    if Shutdown.Success then
    begin
      DeleteIdentityMarker(MariaDbIdentityMarkerFile);
      ErrorMessage := ErrorMessage + '; started process was cleaned up (' +
        ShutdownOutcomeToText(Shutdown.Outcome) + ').';
      Exit;
    end;
    ErrorMessage := ErrorMessage + '; cleanup failed: ' + RedactLifecycleDetail(Shutdown.Detail);
    ProcessRetained := True;
    Exit;
  end;
  ErrorMessage := 'MariaDB readiness failed: ' + Outcome.Reason;
  Shutdown := ShutdownOwnedMariaDb(Expected);
  if Shutdown.Success then
  begin
    DeleteIdentityMarker(MariaDbIdentityMarkerFile);
    ErrorMessage := ErrorMessage + '; partially started process was cleaned up (' +
      ShutdownOutcomeToText(Shutdown.Outcome) + ').';
    Exit;
  end;
  ErrorMessage := ErrorMessage + '; cleanup failed: ' + RedactLifecycleDetail(Shutdown.Detail);
  if WriteIdentityMarker(MariaDbIdentityMarkerFile, Expected, MarkerError) then
    ProcessRetained := True
  else
    ErrorMessage := ErrorMessage + '; identity marker could not be preserved: ' + MarkerError;
end;

function TMariaDbManager.Start: TRuntimeActionResult;
var
  StartResult: TProcessStartResult;
  ErrorMessage: string;
  ProcessRetained: Boolean;
begin
  if FConfig.MariaDbRunning and not IsRunning then
  begin
    FConfig.LastMariaDbError := 'Stale MariaDB state detected; retrying start.';
    ClearMariaDbState;
    DeleteIdentityMarker(MariaDbIdentityMarkerFile);
  end;

  if IsRunning then
  begin
    FConfig.LastMariaDbError := '';
    Result.Success := True;
    Result.Message := 'MariaDB already running.';
    Exit;
  end;

  Result.Success := False;
  if not ValidateMariaDbPorts(ErrorMessage) then
  begin
    FailMariaDbStart(ErrorMessage);
    Result.Message := ErrorMessage;
    Exit;
  end;

  if not EnsureMariaDbInitialized(ErrorMessage) then
  begin
    FailMariaDbStart(ErrorMessage);
    Result.Message := ErrorMessage;
    Exit;
  end;

  with TConfigurationGenerator.Create(FPaths, FConfig) do
  try
    GenerateMariaDbConfig;
  finally
    Free;
  end;
  AppendTextToLogFile(TPath.Combine(FPaths.LogsDir, 'mariadb-error.log'), 'Starting MariaDB: ' + MariaDbExe);
  StartResult := TProcessManager.StartDetached(
    MariaDbExe,
    '--defaults-file="' + FPaths.MariaDbIniFile + '" --console',
    FPaths.MariaDbBinDir);

  Result.Success := StartResult.Success;
  if StartResult.Success then
  begin
    FConfig.MariaDbPid := StartResult.ProcessId;
    if WaitForMariaDbStartup(StartResult.ProcessId, ErrorMessage, ProcessRetained) then
    begin
      FConfig.MariaDbRunning := True;
      FConfig.LastMariaDbError := '';
      Result.Message := 'MariaDB started.';
      AppendTextToLogFile(TPath.Combine(FPaths.LogsDir, 'mariadb-error.log'), 'MariaDB successfully started with PID ' + StartResult.ProcessId.ToString);
    end
    else
    begin
      if ProcessRetained then
      begin
        FConfig.MariaDbPid := StartResult.ProcessId;
        FConfig.MariaDbRunning := False;
        FConfig.LastMariaDbError := ErrorMessage;
      end
      else
        FailMariaDbStart(ErrorMessage);
      Result.Success := False;
      Result.Message := ErrorMessage;
    end;
  end
  else
  begin
    FailMariaDbStart(StartResult.ErrorMessage);
    Result.Message := StartResult.ErrorMessage;
    AppendTextToLogFile(TPath.Combine(FPaths.LogsDir, 'mariadb-error.log'), 'MariaDB failed to start: ' + StartResult.ErrorMessage);
  end;
end;

function TMariaDbManager.Stop: TRuntimeActionResult;
var
  Expected: TProcessIdentity;
  Shutdown: TShutdownResult;
begin
  Result.Success := True;
  FLastShutdownOutcome := shAlreadyStopped;
  AppendTextToLogFile(TPath.Combine(FPaths.LogsDir, 'mariadb-error.log'), 'Initiating MariaDB shutdown...');
  if not ReadOwnedMariaDbIdentity(Expected) then
  begin
    if (FConfig.MariaDbPid = 0) and not FileExists(MariaDbIdentityMarkerFile) then
    begin
      ClearMariaDbState;
      Result.Message := 'MariaDB stopped.';
      AppendTextToLogFile(TPath.Combine(FPaths.LogsDir, 'mariadb-error.log'), Result.Message);
      Exit;
    end;
    FLastShutdownOutcome := shIdentityUnverified;
    Result.Success := False;
    Result.Message := 'Refusing to stop MariaDB: persisted process identity could not be verified.';
    FConfig.LastMariaDbError := Result.Message;
    AppendTextToLogFile(TPath.Combine(FPaths.LogsDir, 'mariadb-error.log'), Result.Message);
    Exit;
  end;
  Shutdown := ShutdownOwnedMariaDb(Expected);
  FLastShutdownOutcome := Shutdown.Outcome;
  if not Shutdown.Success then
  begin
    Result.Success := False;
    if Shutdown.Outcome = shAuthFailed then
      Result.Message := 'Failed to stop MariaDB cleanly: ' + RedactLifecycleDetail(Shutdown.Detail)
    else if Shutdown.Outcome = shForcedDenied then
      Result.Message := 'MariaDB did not stop gracefully. Forced termination is not performed without explicit authorization.'
    else if Shutdown.Outcome = shCredentialUnavailable then
      Result.Message := 'Failed to stop MariaDB cleanly: ' + RedactLifecycleDetail(Shutdown.Detail)
    else
      Result.Message := 'Failed to stop MariaDB cleanly: ' + RedactLifecycleDetail(Shutdown.Detail);
    FConfig.LastMariaDbError := Result.Message;
    AppendTextToLogFile(TPath.Combine(FPaths.LogsDir, 'mariadb-error.log'), Result.Message);
    Exit;
  end;
  ClearMariaDbState;
  DeleteIdentityMarker(MariaDbIdentityMarkerFile);
  if not IsTcpPortAvailable(FConfig.DatabasePort) then
  begin
    FLastShutdownOutcome := shCleanupFailed;
    Result.Success := False;
    Result.Message := 'MariaDB stopped, but a listener is still held on the database port: ' +
      DescribeTcpPortOwner(FConfig.DatabasePort);
    FConfig.LastMariaDbError := Result.Message;
  end
  else
    Result.Message := 'MariaDB stopped (' + ShutdownOutcomeToText(Shutdown.Outcome) + ').';
  AppendTextToLogFile(TPath.Combine(FPaths.LogsDir, 'mariadb-error.log'), Result.Message);
end;

function TMariaDbManager.Restart: TRuntimeActionResult;
begin
  Result := Stop;
  if not Result.Success then
  begin
    Result.Message := 'MariaDB restart failed during stop: ' + Result.Message;
    FConfig.LastMariaDbError := Result.Message;
    Exit;
  end;
  Result := Start;
  if not Result.Success then
  begin
    Result.Message := 'MariaDB restart failed during start: ' + Result.Message;
    FConfig.LastMariaDbError := Result.Message;
  end;
end;

function TMariaDbManager.SetRootPassword(const NewPassword: string): TRuntimeActionResult;
var
  MysqlClientExePath: string;
  Arguments: string;
  Output: string;
  LowerOutput: string;
  CurrentPassword: string;
  SecretError: string;
  DefaultsFileName: string;
  AuthError: string;
  Session: IInteractiveProcessSession;
  Sql: string;
  StartError: string;
begin
  if Trim(NewPassword) = '' then
  begin
    Result.Success := False;
    Result.Message := 'MariaDB root password cannot be empty.';
    Exit;
  end;

  if not IsRunning then
  begin
    Result.Success := False;
    Result.Message := 'MariaDB must be running before setting the root password.';
    Exit;
  end;

  MysqlClientExePath := TPath.Combine(FPaths.MariaDbBinDir, 'mysql.exe');
  if not FileExists(MysqlClientExePath) then
    MysqlClientExePath := TPath.Combine(FPaths.MariaDbBinDir, 'mariadb.exe');
  if not FileExists(MysqlClientExePath) then
  begin
    Result.Success := False;
    Result.Message := 'MariaDB client executable not found: ' + MysqlClientExePath;
    Exit;
  end;

  CurrentPassword := LoadMariaDbRootPassword(FPaths);
  DefaultsFileName := '';
  if CurrentPassword <> '' then
  begin
    if not CreateMariaDbDefaultsExtraFile(FPaths, CurrentPassword, DefaultsFileName, AuthError) then
    begin
      Result.Success := False;
      Result.Message := 'MariaDB auth setup failed: ' + AuthError;
      Exit;
    end;
  end;

  try
    Arguments := '--protocol=tcp --host=127.0.0.1 --port=' + FConfig.DatabasePort.ToString +
      ' --user=root';
    Arguments := PrependDefaultsExtraFileArg(DefaultsFileName, Arguments);
    Sql := 'SET PASSWORD = PASSWORD(''' + StringReplace(NewPassword, '''', '''''', [rfReplaceAll]) + ''');';
    Session := TProcessManager.StartInteractive(MysqlClientExePath, Arguments, FPaths.MariaDbBinDir, nil, StartError);
    if not Assigned(Session) then
    begin
      Result.Success := False;
      if Trim(StartError) <> '' then
        Result.Message := Trim(StartError)
      else
        Result.Message := 'Failed to start mysql client.';
      Exit;
    end;
    if not Session.SendLine(Sql) then
    begin
      Session.CloseInput;
      Session.WaitForExit(5000);
      Result.Success := False;
      Result.Message := 'Failed to send MariaDB password update command.';
      Exit;
    end;
    Session.CloseInput;
    if not Session.WaitForExit(5000) then
    begin
      Session.Terminate;
      Result.Success := False;
      Result.Message := 'MariaDB password update timed out.';
      Exit;
    end;
    Output := Session.CapturedOutput;
  finally
    DeleteMariaDbDefaultsExtraFile(DefaultsFileName);
  end;

  LowerOutput := LowerCase(Output);
  if not Session.Success then
  begin
    Result.Success := False;
    FConfig.LastMariaDbError := Trim(Output);
    if Trim(Output) <> '' then
      Result.Message := Trim(Output)
    else
      Result.Message := 'MariaDB root password could not be updated.';
    Exit;
  end;
  if (Pos('error', LowerOutput) > 0) or (Pos('access denied', LowerOutput) > 0) then
  begin
    Result.Success := False;
    FConfig.LastMariaDbError := Trim(Output);
    if Trim(Output) <> '' then
      Result.Message := Trim(Output)
    else
      Result.Message := 'MariaDB root password could not be updated.';
    Exit;
  end;

  if not SaveMariaDbRootPassword(FPaths, NewPassword, SecretError) then
  begin
    Result.Success := False;
    Result.Message := SecretError;
    Exit;
  end;
  FConfig.MariaDbRootPassword := NewPassword;
  FConfig.LastMariaDbError := '';
  Result.Success := True;
  Result.Message := 'MariaDB root password updated.';
end;

end.