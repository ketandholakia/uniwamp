unit Core.UniWamp.ServiceLifecycle;

interface

uses
  System.SysUtils,
  System.SyncObjs,
  Core.UniWamp.Config;

type
  TServiceRole = (srApache, srMariaDb);

  TProcessIdentity = record
    ProcessId: Cardinal;
    ImagePath: string;
    CreationTime: UInt64;
    RootDir: string;
    Role: TServiceRole;
  end;

  TIdentityStatus = (idVerified, idNotFound, idMismatchPath, idMismatchCreationTime,
    idInaccessible, idUnverifiable);

  TServiceLifecycleState = (lsStopped, lsStarting, lsReady, lsStopping, lsFailed);

  TLifecycleEvent = (leStart, leStartSucceeded, leStartFailed, leStop,
    leStopSucceeded, leStopFailed);

  TShutdownOutcome = (shAlreadyStopped, shGraceful, shForced, shIdentityUnverified,
    shForeignProcess, shHelperLaunchFailed, shHelperFailed, shAuthFailed, shTimeout,
    shForcedDenied, shForceFailed, shCredentialUnavailable, shCleanupFailed);

  TShutdownResult = record
    Success: Boolean;
    Outcome: TShutdownOutcome;
    ProcessId: Cardinal;
    Detail: string;
    HelperExited: Boolean;
  end;

  TShutdownRequest = record
    Role: TServiceRole;
    Expected: TProcessIdentity;
    HelperExe: string;
    HelperArguments: string;
    HelperWorkingDirectory: string;
    GracefulTimeoutMs: Cardinal;
    ForceTimeoutMs: Cardinal;
    RequireCleanHelperExit: Boolean;
    AllowForcedTermination: Boolean;
  end;

  TReadinessOutcome = record
    Ready: Boolean;
    Reason: string;
    ProcessAlive: Boolean;
    IdentityVerified: Boolean;
    PortsOwned: Boolean;
  end;

  TWaitSleeper = reference to procedure(const Milliseconds: Integer);

  THttpProbeOutcome = (hpNoResponse, hpValidResponse, hpInvalidResponse);

  TDatabaseProbeOutcome = (dbProbeReady, dbProbeUnavailable, dbProbeInvalidProtocol,
    dbProbeAuthFailure);

  TReadinessOptions = record
    Ports: TArray<Integer>;
    HttpPort: Integer;
    HttpsPort: Integer;
    DatabasePort: Integer;
  end;

  IProcessBackend = interface
    ['{B9D4B3C4-AC71-4E8A-8F47-0C2F3A6D5E10}']
    function IsProcessAlive(const ProcessId: Cardinal): Boolean;
    function GetProcessIdentity(const ProcessId: Cardinal; out Identity: TProcessIdentity;
      out ErrorMessage: string): Boolean;
    function StartHelper(const ExecutablePath, Arguments, WorkingDirectory: string;
      out HelperProcessId: Cardinal; out ErrorMessage: string): Boolean;
    function WaitForExit(const ProcessId: Cardinal; const TimeoutMs: Cardinal): Boolean;
    function GetExitCode(const ProcessId: Cardinal; out ExitCode: Cardinal): Boolean;
    function TerminateVerifiedProcess(const Expected: TProcessIdentity;
      out ErrorMessage: string): Boolean;
    function GetHelperOutput(const ProcessId: Cardinal): string;
    function TerminateHelper(const ProcessId: Cardinal): Boolean;
    function IsPortListening(const Port: Integer): Boolean;
    function GetPortOwnerPid(const Port: Integer): Cardinal;
    function FileExists(const FileName: string): Boolean;
    function ReadTextFile(const FileName: string): string;
    function ProbeHttpEndpoint(const Port: Integer; const UseTls: Boolean;
      out StatusCode: Integer): THttpProbeOutcome;
    function ProbeDatabaseProtocol(const Port: Integer): TDatabaseProbeOutcome;
  end;

  TServiceOperationGate = class
  private
    FLock: TCriticalSection;
    FOwnerRole: TServiceRole;
    FBusy: Boolean;
    FMaintenance: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    function TryEnterService(const Role: TServiceRole): Boolean;
    procedure LeaveService(const Role: TServiceRole);
    function TryEnterMaintenance: Boolean;
    procedure LeaveMaintenance;
    function IsMaintenance: Boolean;
    function IsBusy: Boolean;
  end;

function CreateDefaultProcessBackend: IProcessBackend;
function ServiceRoleToText(const Role: TServiceRole): string;
function TryParseServiceRole(const Text: string; out Role: TServiceRole): Boolean;
function BuildServiceIdentity(const Observed: TProcessIdentity; const RootDir: string;
  const Role: TServiceRole): TProcessIdentity;
function IsIdentityBoundToService(const Identity: TProcessIdentity;
  const RootDir: string; const Role: TServiceRole): Boolean;
function IsSameProcessIdentity(const A, B: TProcessIdentity): Boolean;
function VerifyProcessIdentity(const Expected: TProcessIdentity;
  const Backend: IProcessBackend): TIdentityStatus;
function IdentityStatusToText(const Status: TIdentityStatus): string;
function WriteIdentityMarker(const FileName: string; const Identity: TProcessIdentity;
  out ErrorMessage: string): Boolean;
function ReadIdentityMarker(const FileName: string; out Identity: TProcessIdentity): Boolean;
procedure DeleteIdentityMarker(const FileName: string);
procedure FinalizeOwnedShutdownCredentialFile(const FileName: string; const HelperExited: Boolean;
  var Shutdown: TShutdownResult);
function DefaultShutdownRequest(const Role: TServiceRole;
  const Expected: TProcessIdentity): TShutdownRequest;
function ExecuteOwnedShutdown(const Request: TShutdownRequest;
  const Backend: IProcessBackend): TShutdownResult;
function ShutdownOutcomeToText(const Outcome: TShutdownOutcome): string;
function EvaluateReadiness(const Expected: TProcessIdentity; const Ports: array of Integer;
  const Backend: IProcessBackend): TReadinessOutcome;
function WaitForReadiness(const Expected: TProcessIdentity; const Ports: array of Integer;
  const TimeoutMs, PollIntervalMs: Cardinal; const Backend: IProcessBackend;
  const SleepProc: TWaitSleeper = nil): TReadinessOutcome;
function DefaultReadinessOptions(const Ports: array of Integer): TReadinessOptions;
function EvaluateReadinessEx(const Expected: TProcessIdentity;
  const Options: TReadinessOptions; const Backend: IProcessBackend): TReadinessOutcome;
function WaitForReadinessEx(const Expected: TProcessIdentity;
  const Options: TReadinessOptions; const TimeoutMs, PollIntervalMs: Cardinal;
  const Backend: IProcessBackend; const SleepProc: TWaitSleeper = nil;
  const IsCancelled: TFunc<Boolean> = nil): TReadinessOutcome;
function BuildMariaDbAuthenticatedShutdownArgs(const DefaultsFileName: string;
  const Port: Integer): string;
function IsMariaDbShutdownAuthFailure(const Output: string): Boolean;
function NormalizeIdentityPath(const Path: string): string;
function NextLifecycleState(const Current: TServiceLifecycleState;
  const LifecycleEvent: TLifecycleEvent; out Next: TServiceLifecycleState): Boolean;
function LifecycleStateToText(const State: TServiceLifecycleState): string;
function TryParseLifecycleState(const Text: string; out State: TServiceLifecycleState): Boolean;
function RedactLifecycleDetail(const Text: string): string;

implementation

uses
  Winapi.Windows,
  Winapi.WinSock2,
  System.Classes,
  System.Generics.Collections,
  System.IOUtils,
  System.StrUtils,
  System.Net.HttpClient,
  System.Net.URLClient,
  Core.UniWamp.Diagnostics,
  Core.UniWamp.MariaDbAuth,
  Core.UniWamp.PortUtils,
  Core.UniWamp.ProcessManager;

const
  PROCESS_QUERY_LIMITED_INFORMATION = $1000;

function QueryFullProcessImageNameW(hProcess: THandle; dwFlags: DWORD;
  lpExeName: PWideChar; var lpdwSize: DWORD): BOOL; stdcall;
  external 'kernel32.dll' name 'QueryFullProcessImageNameW';

type
  TDefaultProcessBackend = class(TInterfacedObject, IProcessBackend)
  private
    FSessionLock: TCriticalSection;
    FHelperSessions: TDictionary<Cardinal, IInteractiveProcessSession>;
    procedure AcceptAnyCertificate(const Sender: TObject; const ARequest: TURLRequest;
      const Certificate: TCertificate; var Accepted: Boolean);
  public
    constructor Create;
    destructor Destroy; override;
    function IsProcessAlive(const ProcessId: Cardinal): Boolean;
    function GetProcessIdentity(const ProcessId: Cardinal; out Identity: TProcessIdentity;
      out ErrorMessage: string): Boolean;
    function StartHelper(const ExecutablePath, Arguments, WorkingDirectory: string;
      out HelperProcessId: Cardinal; out ErrorMessage: string): Boolean;
    function WaitForExit(const ProcessId: Cardinal; const TimeoutMs: Cardinal): Boolean;
    function GetExitCode(const ProcessId: Cardinal; out ExitCode: Cardinal): Boolean;
    function TerminateVerifiedProcess(const Expected: TProcessIdentity;
      out ErrorMessage: string): Boolean;
    function GetHelperOutput(const ProcessId: Cardinal): string;
    function TerminateHelper(const ProcessId: Cardinal): Boolean;
    function IsPortListening(const Port: Integer): Boolean;
    function GetPortOwnerPid(const Port: Integer): Cardinal;
    function FileExists(const FileName: string): Boolean;
    function ReadTextFile(const FileName: string): string;
    function ProbeHttpEndpoint(const Port: Integer; const UseTls: Boolean;
      out StatusCode: Integer): THttpProbeOutcome;
    function ProbeDatabaseProtocol(const Port: Integer): TDatabaseProbeOutcome;
  end;

constructor TServiceOperationGate.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FBusy := False;
  FMaintenance := False;
end;

destructor TServiceOperationGate.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

function TServiceOperationGate.TryEnterService(const Role: TServiceRole): Boolean;
begin
  FLock.Enter;
  try
    if FBusy then
      Exit(False);
    FBusy := True;
    FMaintenance := False;
    FOwnerRole := Role;
    Result := True;
  finally
    FLock.Leave;
  end;
end;

procedure TServiceOperationGate.LeaveService(const Role: TServiceRole);
begin
  FLock.Enter;
  try
    if FBusy and (not FMaintenance) and (FOwnerRole = Role) then
      FBusy := False;
  finally
    FLock.Leave;
  end;
end;

function TServiceOperationGate.TryEnterMaintenance: Boolean;
begin
  FLock.Enter;
  try
    if FBusy then
      Exit(False);
    FBusy := True;
    FMaintenance := True;
    Result := True;
  finally
    FLock.Leave;
  end;
end;

procedure TServiceOperationGate.LeaveMaintenance;
begin
  FLock.Enter;
  try
    if FBusy and FMaintenance then
    begin
      FBusy := False;
      FMaintenance := False;
    end;
  finally
    FLock.Leave;
  end;
end;

function TServiceOperationGate.IsMaintenance: Boolean;
begin
  FLock.Enter;
  try
    Result := FBusy and FMaintenance;
  finally
    FLock.Leave;
  end;
end;

function TServiceOperationGate.IsBusy: Boolean;
begin
  FLock.Enter;
  try
    Result := FBusy;
  finally
    FLock.Leave;
  end;
end;

constructor TDefaultProcessBackend.Create;
begin
  inherited Create;
  FSessionLock := TCriticalSection.Create;
  FHelperSessions := TDictionary<Cardinal, IInteractiveProcessSession>.Create;
end;

destructor TDefaultProcessBackend.Destroy;
begin
  FHelperSessions.Free;
  FSessionLock.Free;
  inherited Destroy;
end;

function TDefaultProcessBackend.IsProcessAlive(const ProcessId: Cardinal): Boolean;
begin
  Result := TProcessManager.IsRunning(ProcessId);
end;

function TDefaultProcessBackend.GetProcessIdentity(const ProcessId: Cardinal;
  out Identity: TProcessIdentity; out ErrorMessage: string): Boolean;
var
  Handle: THandle;
  Creation, ExitTime, KernelTime, UserTime: TFileTime;
  Buffer: array[0..MAX_PATH * 2 - 1] of Char;
  Size: DWORD;
  Created: UInt64;
begin
  Result := False;
  Identity.ProcessId := 0;
  Identity.ImagePath := '';
  Identity.CreationTime := 0;
  Identity.RootDir := '';
  Identity.Role := srApache;
  ErrorMessage := '';
  if ProcessId = 0 then
  begin
    ErrorMessage := 'Process identity is unavailable for PID 0.';
    Exit;
  end;
  Handle := OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION or PROCESS_QUERY_INFORMATION,
    False, ProcessId);
  if Handle = 0 then
  begin
    ErrorMessage := 'Process identity is inaccessible: ' + SysErrorMessage(GetLastError);
    Exit;
  end;
  try
    if not GetProcessTimes(Handle, Creation, ExitTime, KernelTime, UserTime) then
    begin
      ErrorMessage := 'Process creation time is inaccessible: ' + SysErrorMessage(GetLastError);
      Exit;
    end;
    Size := Length(Buffer);
    if not QueryFullProcessImageNameW(Handle, 0, Buffer, Size) then
    begin
      ErrorMessage := 'Process executable path is inaccessible: ' + SysErrorMessage(GetLastError);
      Exit;
    end;
    Created := (UInt64(Creation.dwHighDateTime) shl 32) or Creation.dwLowDateTime;
    Identity.ProcessId := ProcessId;
    Identity.ImagePath := Buffer;
    Identity.CreationTime := Created;
    Result := True;
  finally
    CloseHandle(Handle);
  end;
end;

function TDefaultProcessBackend.StartHelper(const ExecutablePath, Arguments,
  WorkingDirectory: string; out HelperProcessId: Cardinal;
  out ErrorMessage: string): Boolean;
var
  Session: IInteractiveProcessSession;
  SessionError: string;
begin
  Result := False;
  HelperProcessId := 0;
  ErrorMessage := '';
  Session := TProcessManager.StartInteractive(ExecutablePath, Arguments,
    WorkingDirectory, nil, SessionError);
  if Session = nil then
  begin
    ErrorMessage := SessionError;
    Exit;
  end;
  HelperProcessId := Session.ProcessId;
  FSessionLock.Enter;
  try
    FHelperSessions.AddOrSetValue(HelperProcessId, Session);
  finally
    FSessionLock.Leave;
  end;
  Result := True;
end;

function TDefaultProcessBackend.WaitForExit(const ProcessId: Cardinal;
  const TimeoutMs: Cardinal): Boolean;
var
  Session: IInteractiveProcessSession;
begin
  Session := nil;
  FSessionLock.Enter;
  try
    FHelperSessions.TryGetValue(ProcessId, Session);
  finally
    FSessionLock.Leave;
  end;
  if Session <> nil then
    Result := Session.WaitForExit(TimeoutMs)
  else
    Result := TProcessManager.WaitForExit(ProcessId, TimeoutMs);
end;

function TDefaultProcessBackend.GetExitCode(const ProcessId: Cardinal;
  out ExitCode: Cardinal): Boolean;
var
  Handle: THandle;
  Session: IInteractiveProcessSession;
begin
  Result := False;
  ExitCode := Cardinal(-1);
  Session := nil;
  FSessionLock.Enter;
  try
    FHelperSessions.TryGetValue(ProcessId, Session);
  finally
    FSessionLock.Leave;
  end;
  if (Session <> nil) and (not Session.IsRunning) then
  begin
    ExitCode := Session.ExitCode;
    Result := True;
    Exit;
  end;
  Handle := OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION or SYNCHRONIZE, False, ProcessId);
  if Handle = 0 then
    Exit;
  try
    Result := GetExitCodeProcess(Handle, ExitCode);
  finally
    CloseHandle(Handle);
  end;
end;

function TDefaultProcessBackend.GetHelperOutput(const ProcessId: Cardinal): string;
var
  Session: IInteractiveProcessSession;
begin
  Result := '';
  Session := nil;
  FSessionLock.Enter;
  try
    FHelperSessions.TryGetValue(ProcessId, Session);
  finally
    FSessionLock.Leave;
  end;
  if Session <> nil then
    Result := Session.CapturedOutput;
end;

function TDefaultProcessBackend.TerminateHelper(const ProcessId: Cardinal): Boolean;
var
  Session: IInteractiveProcessSession;
begin
  Session := nil;
  FSessionLock.Enter;
  try
    FHelperSessions.TryGetValue(ProcessId, Session);
  finally
    FSessionLock.Leave;
  end;
  if Session <> nil then
    Result := Session.Terminate
  else
    Result := False;
end;

function TDefaultProcessBackend.TerminateVerifiedProcess(const Expected: TProcessIdentity;
  out ErrorMessage: string): Boolean;
var
  Handle: THandle;
  Creation, ExitTime, KernelTime, UserTime: TFileTime;
  Buffer: array[0..MAX_PATH * 2 - 1] of Char;
  Size: DWORD;
  Actual: TProcessIdentity;
begin
  Result := False;
  ErrorMessage := '';
  if Expected.ProcessId = 0 then
  begin
    ErrorMessage := 'Process identity is unavailable for PID 0.';
    Exit;
  end;
  Handle := OpenProcess(PROCESS_TERMINATE or PROCESS_QUERY_LIMITED_INFORMATION or SYNCHRONIZE,
    False, Expected.ProcessId);
  if Handle = 0 then
  begin
    ErrorMessage := 'Process identity is inaccessible: ' + SysErrorMessage(GetLastError);
    Exit;
  end;
  try
    if not GetProcessTimes(Handle, Creation, ExitTime, KernelTime, UserTime) then
    begin
      ErrorMessage := 'Process creation time is inaccessible: ' + SysErrorMessage(GetLastError);
      Exit;
    end;
    Size := Length(Buffer);
    if not QueryFullProcessImageNameW(Handle, 0, Buffer, Size) then
    begin
      ErrorMessage := 'Process executable path is inaccessible: ' + SysErrorMessage(GetLastError);
      Exit;
    end;
    Actual.ProcessId := Expected.ProcessId;
    Actual.ImagePath := Buffer;
    Actual.CreationTime := (UInt64(Creation.dwHighDateTime) shl 32) or Creation.dwLowDateTime;
    Actual.RootDir := '';
    Actual.Role := Expected.Role;
    if not IsSameProcessIdentity(Expected, Actual) then
    begin
      ErrorMessage := 'Process identity changed before termination.';
      Exit;
    end;
    if not Winapi.Windows.TerminateProcess(Handle, 1) then
    begin
      ErrorMessage := 'Termination failed: ' + SysErrorMessage(GetLastError);
      Exit;
    end;
    Result := True;
  finally
    CloseHandle(Handle);
  end;
end;

function TDefaultProcessBackend.IsPortListening(const Port: Integer): Boolean;
begin
  Result := not IsTcpPortAvailable(Port);
end;

function TDefaultProcessBackend.GetPortOwnerPid(const Port: Integer): Cardinal;
begin
  Result := InspectTcpPort(Port).OwnerPid;
end;

function TDefaultProcessBackend.FileExists(const FileName: string): Boolean;
begin
  Result := System.SysUtils.FileExists(FileName);
end;

function TDefaultProcessBackend.ReadTextFile(const FileName: string): string;
begin
  Result := TFile.ReadAllText(FileName, TEncoding.UTF8);
end;

procedure TDefaultProcessBackend.AcceptAnyCertificate(const Sender: TObject;
  const ARequest: TURLRequest; const Certificate: TCertificate;
  var Accepted: Boolean);
begin
  Accepted := True;
end;

function TDefaultProcessBackend.ProbeHttpEndpoint(const Port: Integer;
  const UseTls: Boolean; out StatusCode: Integer): THttpProbeOutcome;
var
  Client: THTTPClient;
  Response: IHTTPResponse;
  Scheme: string;
begin
  StatusCode := 0;
  Result := hpNoResponse;
  if (Port <= 0) or (Port > 65535) then
    Exit;
  if UseTls then
    Scheme := 'https'
  else
    Scheme := 'http';
  Client := THTTPClient.Create;
  try
    Client.ConnectionTimeout := 1500;
    Client.SendTimeout := 1500;
    Client.ResponseTimeout := 1500;
    Client.OnValidateServerCertificate := AcceptAnyCertificate;
    try
      Response := Client.Get(Scheme + '://127.0.0.1:' + IntToStr(Port) + '/');
      StatusCode := Response.StatusCode;
      if (StatusCode >= 100) and (StatusCode <= 599) then
        Result := hpValidResponse
      else
        Result := hpInvalidResponse;
    except
      Result := hpNoResponse;
    end;
  finally
    Client.Free;
  end;
end;

function TDefaultProcessBackend.ProbeDatabaseProtocol(
  const Port: Integer): TDatabaseProbeOutcome;
var
  WsaData: TWSAData;
  Sock: TSocket;
  Addr: TSockAddrIn;
  Header: array[0..3] of Byte;
  Payload: array[0..63] of Byte;
  Timeout: Integer;
  Received: Integer;
  PayloadLen: Integer;
begin
  Result := dbProbeUnavailable;
  if (Port <= 0) or (Port > 65535) then
    Exit;
  if WSAStartup($0202, WsaData) <> 0 then
    Exit;
  try
    Sock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if Sock = INVALID_SOCKET then
      Exit;
    try
      Timeout := 1500;
      setsockopt(Sock, SOL_SOCKET, SO_RCVTIMEO, @Timeout, SizeOf(Timeout));
      setsockopt(Sock, SOL_SOCKET, SO_SNDTIMEO, @Timeout, SizeOf(Timeout));
      FillChar(Addr, SizeOf(Addr), 0);
      Addr.sin_family := AF_INET;
      Addr.sin_port := htons(Port);
      Addr.sin_addr.S_addr := inet_addr('127.0.0.1');
      if connect(Sock, PSockAddr(@Addr)^, SizeOf(Addr)) <> 0 then
        Exit;
      Received := recv(Sock, Header, SizeOf(Header), MSG_WAITALL);
      if Received <> 4 then
      begin
        Result := dbProbeInvalidProtocol;
        Exit;
      end;
      PayloadLen := Integer(Header[0]) or (Integer(Header[1]) shl 8) or
        (Integer(Header[2]) shl 16);
      if (Header[3] <> 0) or (PayloadLen < 1) then
      begin
        Result := dbProbeInvalidProtocol;
        Exit;
      end;
      Received := recv(Sock, Payload, SizeOf(Payload), MSG_WAITALL);
      if Received < 1 then
      begin
        Result := dbProbeInvalidProtocol;
        Exit;
      end;
      if Payload[0] = $0A then
        Result := dbProbeReady
      else if Payload[0] = $FF then
        Result := dbProbeAuthFailure
      else
        Result := dbProbeInvalidProtocol;
    finally
      closesocket(Sock);
    end;
  finally
    WSACleanup;
  end;
end;

function CreateDefaultProcessBackend: IProcessBackend;
begin
  Result := TDefaultProcessBackend.Create;
end;

function NormalizeIdentityPath(const Path: string): string;
begin
  Result := Trim(Path);
  if Result = '' then
    Exit;
  try
    Result := ExpandFileName(Result);
  except
    // Keep the original value when the path cannot be expanded.
  end;
  while (Length(Result) > 1) and
    ((Result[Length(Result)] = '\') or (Result[Length(Result)] = '/')) do
    SetLength(Result, Length(Result) - 1);
end;

function ServiceRoleToText(const Role: TServiceRole): string;
begin
  case Role of
    srApache: Result := 'apache';
    srMariaDb: Result := 'mariadb';
  else
    Result := 'unknown';
  end;
end;

function TryParseServiceRole(const Text: string; out Role: TServiceRole): Boolean;
var
  Lower: string;
begin
  Lower := LowerCase(Trim(Text));
  if Lower = 'apache' then
  begin
    Role := srApache;
    Result := True;
  end
  else if Lower = 'mariadb' then
  begin
    Role := srMariaDb;
    Result := True;
  end
  else
    Result := False;
end;

function BuildServiceIdentity(const Observed: TProcessIdentity; const RootDir: string;
  const Role: TServiceRole): TProcessIdentity;
begin
  Result := Observed;
  Result.RootDir := NormalizeIdentityPath(RootDir);
  Result.Role := Role;
end;

function IsIdentityBoundToService(const Identity: TProcessIdentity;
  const RootDir: string; const Role: TServiceRole): Boolean;
begin
  Result := (Identity.Role = Role) and (NormalizeIdentityPath(Identity.RootDir) <> '') and
    SameText(NormalizeIdentityPath(Identity.RootDir), NormalizeIdentityPath(RootDir));
end;

function IsSameProcessIdentity(const A, B: TProcessIdentity): Boolean;
begin
  Result := (A.ProcessId <> 0) and (A.ProcessId = B.ProcessId) and
    (A.CreationTime <> 0) and (A.CreationTime = B.CreationTime) and
    (A.ImagePath <> '') and
    SameText(NormalizeIdentityPath(A.ImagePath), NormalizeIdentityPath(B.ImagePath)) and
    ((NormalizeIdentityPath(A.RootDir) = '') or (NormalizeIdentityPath(B.RootDir) = '') or
     SameText(NormalizeIdentityPath(A.RootDir), NormalizeIdentityPath(B.RootDir)));
end;

function IdentityStatusToText(const Status: TIdentityStatus): string;
begin
  case Status of
    idVerified: Result := 'verified';
    idNotFound: Result := 'not found';
    idMismatchPath: Result := 'executable path mismatch';
    idMismatchCreationTime: Result := 'process creation time mismatch';
    idInaccessible: Result := 'identity inaccessible';
    idUnverifiable: Result := 'identity incomplete';
  end;
end;

function VerifyProcessIdentity(const Expected: TProcessIdentity;
  const Backend: IProcessBackend): TIdentityStatus;
var
  Actual: TProcessIdentity;
  ErrorMessage: string;
begin
  Result := idUnverifiable;
  if (Expected.ProcessId = 0) or (Trim(Expected.ImagePath) = '') or (Expected.CreationTime = 0) then
    Exit;
  if not Backend.IsProcessAlive(Expected.ProcessId) then
    Exit(idNotFound);
  if not Backend.GetProcessIdentity(Expected.ProcessId, Actual, ErrorMessage) then
  begin
    if Pos('inaccessible', LowerCase(ErrorMessage)) > 0 then
      Exit(idInaccessible);
    Exit(idUnverifiable);
  end;
  if not SameText(NormalizeIdentityPath(Actual.ImagePath), NormalizeIdentityPath(Expected.ImagePath)) then
    Exit(idMismatchPath);
  if Actual.CreationTime <> Expected.CreationTime then
    Exit(idMismatchCreationTime);
  if Actual.ProcessId <> Expected.ProcessId then
    Exit(idMismatchCreationTime);
  if (NormalizeIdentityPath(Expected.RootDir) <> '') and
    (NormalizeIdentityPath(Actual.RootDir) <> '') and
    not SameText(NormalizeIdentityPath(Actual.RootDir), NormalizeIdentityPath(Expected.RootDir)) then
    Exit(idMismatchPath);
  Result := idVerified;
end;

function WriteIdentityMarker(const FileName: string; const Identity: TProcessIdentity;
  out ErrorMessage: string): Boolean;
var
  Content: string;
begin
  Result := False;
  ErrorMessage := '';
  if (FileName = '') or (Identity.ProcessId = 0) or (Identity.ImagePath = '') or
    (Identity.CreationTime = 0) then
  begin
    ErrorMessage := 'Process identity is incomplete and cannot be persisted.';
    Exit;
  end;
  Content := IntToStr(Identity.ProcessId) + #13#10 + UIntToStr(Identity.CreationTime) +
    #13#10 + Identity.ImagePath + #13#10 + Identity.RootDir + #13#10 +
    ServiceRoleToText(Identity.Role) + #13#10;
  try
    TDirectory.CreateDirectory(TPath.GetDirectoryName(FileName));
    TFile.WriteAllText(FileName, Content, TEncoding.UTF8);
    Result := True;
  except
    on E: Exception do
      ErrorMessage := 'Process identity marker could not be written: ' + E.Message;
  end;
end;

function ReadIdentityMarker(const FileName: string; out Identity: TProcessIdentity): Boolean;
var
  Lines: TStringList;
  ParsedPid: UInt64;
  ParsedCreation: UInt64;
  ParsedRole: TServiceRole;
begin
  Result := False;
  Identity.ProcessId := 0;
  Identity.ImagePath := '';
  Identity.CreationTime := 0;
  Identity.RootDir := '';
  Identity.Role := srApache;
  if (FileName = '') or not FileExists(FileName) then
    Exit;
  Lines := TStringList.Create;
  try
    try
      Lines.Text := TFile.ReadAllText(FileName, TEncoding.UTF8);
      if Lines.Count < 5 then
        Exit;
      if not TryStrToUInt64(Trim(Lines[0]), ParsedPid) then
        Exit;
      if ParsedPid > High(Cardinal) then
        Exit;
      if not TryStrToUInt64(Trim(Lines[1]), ParsedCreation) then
        Exit;
      if not TryParseServiceRole(Lines[4], ParsedRole) then
        Exit;
      Identity.ProcessId := Cardinal(ParsedPid);
      Identity.CreationTime := ParsedCreation;
      Identity.ImagePath := Trim(Lines[2]);
      Identity.RootDir := Trim(Lines[3]);
      Identity.Role := ParsedRole;
      Result := (Identity.ProcessId <> 0) and (Identity.CreationTime <> 0) and
        (Identity.ImagePath <> '') and (Identity.RootDir <> '');
    except
      Result := False;
    end;
  finally
    Lines.Free;
  end;
end;

procedure DeleteIdentityMarker(const FileName: string);
begin
  if (FileName <> '') and FileExists(FileName) then
    try
      TFile.Delete(FileName);
    except
      // Marker cleanup is best effort; stale markers fail closed on verification.
    end;
end;

function DefaultShutdownRequest(const Role: TServiceRole;
  const Expected: TProcessIdentity): TShutdownRequest;
begin
  Result.Role := Role;
  Result.Expected := Expected;
  Result.HelperExe := '';
  Result.HelperArguments := '';
  Result.HelperWorkingDirectory := '';
  Result.GracefulTimeoutMs := 4000;
  Result.ForceTimeoutMs := 4000;
  Result.RequireCleanHelperExit := Role = srMariaDb;
  Result.AllowForcedTermination := Role = srApache;
end;

function RedactLifecycleDetail(const Text: string): string;
begin
  Result := RedactSensitiveText(Text);
end;

function ShutdownOutcomeToText(const Outcome: TShutdownOutcome): string;
begin
  case Outcome of
    shAlreadyStopped: Result := 'already stopped';
    shGraceful: Result := 'graceful shutdown';
    shForced: Result := 'forced termination';
    shIdentityUnverified: Result := 'identity could not be verified';
    shForeignProcess: Result := 'process identity mismatch';
    shHelperLaunchFailed: Result := 'shutdown helper launch failed';
    shHelperFailed: Result := 'shutdown helper failed';
    shAuthFailed: Result := 'MariaDB authentication failure during shutdown';
    shTimeout: Result := 'graceful shutdown timed out';
    shForcedDenied: Result := 'forced termination denied by service policy';
    shForceFailed: Result := 'forced termination failed';
    shCredentialUnavailable: Result := 'MariaDB credential unavailable';
    shCleanupFailed: Result := 'shutdown cleanup failed';
  end;
end;

function ExecuteOwnedShutdown(const Request: TShutdownRequest;
  const Backend: IProcessBackend): TShutdownResult;
var
  Status: TIdentityStatus;
  HelperPid: Cardinal;
  HelperExited: Boolean;
  HelperCode: Cardinal;
  ErrorMessage: string;
begin
  Result.Success := False;
  Result.Outcome := shIdentityUnverified;
  Result.ProcessId := Request.Expected.ProcessId;
  Result.Detail := '';
  Result.HelperExited := True;

  if Request.Expected.ProcessId = 0 then
  begin
    Result.Success := True;
    Result.Outcome := shAlreadyStopped;
    Result.Detail := 'No owned process was recorded.';
    Exit;
  end;

  Status := VerifyProcessIdentity(Request.Expected, Backend);
  if Status = idNotFound then
  begin
    Result.Success := True;
    Result.Outcome := shAlreadyStopped;
    Result.Detail := 'Owned process is not running.';
    Exit;
  end;
  if Status <> idVerified then
  begin
    Result.Outcome := shIdentityUnverified;
    Result.Detail := 'Refusing shutdown: process identity could not be verified (' +
      IdentityStatusToText(Status) + ').';
    Exit;
  end;

  if (Request.HelperExe = '') and Request.RequireCleanHelperExit then
  begin
    Result.Outcome := shHelperLaunchFailed;
    Result.Detail := 'Graceful shutdown helper executable is missing.';
    Exit;
  end;

  if Request.HelperExe <> '' then
  begin
    if not Backend.StartHelper(Request.HelperExe, Request.HelperArguments,
      Request.HelperWorkingDirectory, HelperPid, ErrorMessage) then
    begin
      Result.Outcome := shHelperLaunchFailed;
      Result.Detail := RedactLifecycleDetail('Graceful shutdown helper could not be started: ' + ErrorMessage);
      Exit;
    end;
    HelperExited := Backend.WaitForExit(HelperPid, Request.GracefulTimeoutMs);
    HelperCode := Cardinal(-1);
    Backend.GetExitCode(HelperPid, HelperCode);
    if not HelperExited then
    begin
      Result.HelperExited := False;
      if Backend.TerminateHelper(HelperPid) and Backend.WaitForExit(HelperPid, 2000) then
        Result.HelperExited := True;
      if Result.HelperExited then
      begin
        if not Backend.IsProcessAlive(Request.Expected.ProcessId) then
        begin
          Result.Success := True;
          Result.Outcome := shGraceful;
          Result.Detail := 'Owned process stopped despite graceful shutdown helper timeout.';
          Exit;
        end;
        Result.Outcome := shTimeout;
        Result.Detail := RedactLifecycleDetail(
          'Graceful shutdown helper did not finish within the bounded timeout and was terminated.');
      end
      else
      begin
        Result.Outcome := shCleanupFailed;
        Result.Detail := RedactLifecycleDetail(
          'Graceful shutdown helper did not finish and could not be terminated; helper-dependent cleanup was deferred.');
      end;
      Exit;
    end;
    if HelperCode <> 0 then
    begin
      if Backend.WaitForExit(Request.Expected.ProcessId, 250) and
        not Backend.IsProcessAlive(Request.Expected.ProcessId) then
      begin
        Result.Success := True;
        Result.Outcome := shGraceful;
        Result.Detail := 'Owned process stopped despite graceful shutdown helper failure.';
        Exit;
      end;
      if (Request.Role = srMariaDb) and
        IsMariaDbShutdownAuthFailure(Backend.GetHelperOutput(HelperPid)) then
      begin
        Result.Outcome := shAuthFailed;
        Result.Detail := RedactLifecycleDetail(
          Format('MariaDB rejected the authenticated shutdown with exit code %d; the owned process was not forcibly terminated.',
            [HelperCode]));
        Exit;
      end;
      if Request.RequireCleanHelperExit then
      begin
        Result.Outcome := shHelperFailed;
        Result.Detail := RedactLifecycleDetail(Format(
          'Graceful shutdown helper failed with exit code %d; owned process was not forcibly terminated.',
          [HelperCode]));
        Exit;
      end;
    end;
  end;

  if Backend.WaitForExit(Request.Expected.ProcessId, Request.GracefulTimeoutMs) then
  begin
    if Backend.IsProcessAlive(Request.Expected.ProcessId) then
    begin
      Result.Success := False;
      Result.Outcome := shTimeout;
      Result.Detail := 'Owned process is still alive after graceful shutdown timeout.';
      Exit;
    end;
    Result.Success := True;
    Result.Outcome := shGraceful;
    Result.Detail := 'Owned process stopped gracefully.';
    Exit;
  end;

  Status := VerifyProcessIdentity(Request.Expected, Backend);
  if Status = idNotFound then
  begin
    Result.Success := True;
    Result.Outcome := shGraceful;
    Result.Detail := 'Owned process stopped gracefully.';
    Exit;
  end;
  if Status <> idVerified then
  begin
    Result.Outcome := shForeignProcess;
    Result.Detail := 'Refusing forced termination: process identity changed or could not be verified (' +
      IdentityStatusToText(Status) + ').';
    Exit;
  end;

  if not Request.AllowForcedTermination then
  begin
    Result.Outcome := shForcedDenied;
    Result.Detail := 'Owned process remains running after graceful shutdown and forced termination is denied by service policy.';
    Exit;
  end;

  if not Backend.TerminateVerifiedProcess(Request.Expected, ErrorMessage) then
  begin
    Result.Outcome := shForceFailed;
    Result.Detail := RedactLifecycleDetail('Forced termination request failed for the owned process: ' + ErrorMessage);
    Exit;
  end;
  if not Backend.WaitForExit(Request.Expected.ProcessId, Request.ForceTimeoutMs) then
  begin
    Result.Outcome := shForceFailed;
    Result.Detail := 'Forced termination did not complete within the bounded timeout.';
    Exit;
  end;
  if Backend.IsProcessAlive(Request.Expected.ProcessId) then
  begin
    Status := VerifyProcessIdentity(Request.Expected, Backend);
    if Status <> idNotFound then
    begin
      Result.Outcome := shForceFailed;
      Result.Detail := 'Forced termination left the owned process alive.';
      Exit;
    end;
  end;
  Result.Success := True;
  Result.Outcome := shForced;
  Result.Detail := 'Owned process required forced termination after graceful shutdown did not complete.';
end;

function EvaluateReadiness(const Expected: TProcessIdentity; const Ports: array of Integer;
  const Backend: IProcessBackend): TReadinessOutcome;
var
  Status: TIdentityStatus;
  I: Integer;
  OwnerPid: Cardinal;
begin
  Result.Ready := False;
  Result.Reason := '';
  Result.ProcessAlive := Backend.IsProcessAlive(Expected.ProcessId);
  Result.IdentityVerified := False;
  Result.PortsOwned := False;

  Status := VerifyProcessIdentity(Expected, Backend);
  if Status = idNotFound then
  begin
    Result.Reason := 'Expected owned process exited before becoming ready.';
    Exit;
  end;
  if Status <> idVerified then
  begin
    Result.Reason := 'Expected owned process identity could not be verified: ' +
      IdentityStatusToText(Status) + '.';
    Exit;
  end;
  Result.IdentityVerified := True;
  Result.ProcessAlive := True;

  Result.PortsOwned := True;
  for I := Low(Ports) to High(Ports) do
  begin
    if not Backend.IsPortListening(Ports[I]) then
    begin
      Result.PortsOwned := False;
      Result.Reason := Format('Port %d is not listening yet.', [Ports[I]]);
      Exit;
    end;
    OwnerPid := Backend.GetPortOwnerPid(Ports[I]);
    if OwnerPid <> Expected.ProcessId then
    begin
      Result.PortsOwned := False;
      if OwnerPid = 0 then
        Result.Reason := Format('Port %d listener ownership could not be verified.', [Ports[I]])
      else
        Result.Reason := Format('Port %d is owned by another process (PID %d).',
          [Ports[I], OwnerPid]);
      Exit;
    end;
  end;

  Status := VerifyProcessIdentity(Expected, Backend);
  if Status <> idVerified then
  begin
    Result.Ready := False;
    Result.IdentityVerified := False;
    Result.ProcessAlive := Status <> idNotFound;
    Result.Reason := 'Expected owned process exited or changed during readiness verification.';
    Exit;
  end;
  Result.Ready := True;
  Result.Reason := 'Owned process is alive and owns all expected listeners.';
end;

function WaitForReadiness(const Expected: TProcessIdentity; const Ports: array of Integer;
  const TimeoutMs, PollIntervalMs: Cardinal; const Backend: IProcessBackend;
  const SleepProc: TWaitSleeper): TReadinessOutcome;
var
  StartTick: UInt64;
  EffectiveSleep: TWaitSleeper;
begin
  if Assigned(SleepProc) then
    EffectiveSleep := SleepProc
  else
    EffectiveSleep := procedure(const Milliseconds: Integer)
    begin
      Sleep(Milliseconds);
    end;
  StartTick := GetTickCount64;
  repeat
    Result := EvaluateReadiness(Expected, Ports, Backend);
    if Result.Ready then
      Exit;
    if Result.IdentityVerified and not Result.ProcessAlive then
      Exit;
    if Pos('exited before becoming ready', Result.Reason) > 0 then
      Exit;
    if Pos('identity could not be verified', Result.Reason) > 0 then
      Exit;
    if Pos('owned by another process', Result.Reason) > 0 then
      Exit;
    if Pos('changed during readiness verification', Result.Reason) > 0 then
      Exit;
    if Pos('listener ownership could not be verified', Result.Reason) > 0 then
      Exit;
    if (TimeoutMs = 0) or ((GetTickCount64 - StartTick) >= TimeoutMs) then
      Exit;
    EffectiveSleep(PollIntervalMs);
  until False;
end;

function DefaultReadinessOptions(const Ports: array of Integer): TReadinessOptions;
var
  I: Integer;
begin
  SetLength(Result.Ports, Length(Ports));
  for I := Low(Ports) to High(Ports) do
    Result.Ports[I] := Ports[I];
  Result.HttpPort := 0;
  Result.HttpsPort := 0;
  Result.DatabasePort := 0;
end;

function EvaluateReadinessEx(const Expected: TProcessIdentity;
  const Options: TReadinessOptions; const Backend: IProcessBackend): TReadinessOutcome;
var
  StatusCode: Integer;
  ProbeOutcome: THttpProbeOutcome;
begin
  Result := EvaluateReadiness(Expected, Options.Ports, Backend);
  if not Result.Ready then
    Exit;
  if Options.HttpPort > 0 then
  begin
    ProbeOutcome := Backend.ProbeHttpEndpoint(Options.HttpPort, False, StatusCode);
    if ProbeOutcome = hpNoResponse then
    begin
      Result.Ready := False;
      Result.Reason := Format('Configured HTTP endpoint on port %d did not respond.',
        [Options.HttpPort]);
      Exit;
    end;
    if ProbeOutcome = hpInvalidResponse then
    begin
      Result.Ready := False;
      Result.Reason := Format('Configured HTTP endpoint on port %d returned an invalid HTTP response.',
        [Options.HttpPort]);
      Exit;
    end;
  end;
  if Options.HttpsPort > 0 then
  begin
    ProbeOutcome := Backend.ProbeHttpEndpoint(Options.HttpsPort, True, StatusCode);
    if ProbeOutcome = hpNoResponse then
    begin
      Result.Ready := False;
      Result.Reason := Format('Configured HTTPS endpoint on port %d did not respond.',
        [Options.HttpsPort]);
      Exit;
    end;
    if ProbeOutcome = hpInvalidResponse then
    begin
      Result.Ready := False;
      Result.Reason := Format('Configured HTTPS endpoint on port %d returned an invalid HTTP response.',
        [Options.HttpsPort]);
      Exit;
    end;
  end;
  if Options.DatabasePort > 0 then
  begin
    case Backend.ProbeDatabaseProtocol(Options.DatabasePort) of
      dbProbeUnavailable:
        begin
          Result.Ready := False;
          Result.Reason := Format('Configured database endpoint on port %d is not reachable.',
            [Options.DatabasePort]);
          Exit;
        end;
      dbProbeInvalidProtocol:
        begin
          Result.Ready := False;
          Result.Reason := Format('Listener on database port %d did not return a valid database handshake.',
            [Options.DatabasePort]);
          Exit;
        end;
      dbProbeAuthFailure:
        begin
          Result.Ready := False;
          Result.Reason := Format('Listener on database port %d reported an authentication failure.',
            [Options.DatabasePort]);
          Exit;
        end;
    end;
  end;
  Result.Reason := 'Owned process is alive, owns all expected listeners and endpoints are ready.';
end;

function WaitForReadinessEx(const Expected: TProcessIdentity;
  const Options: TReadinessOptions; const TimeoutMs, PollIntervalMs: Cardinal;
  const Backend: IProcessBackend; const SleepProc: TWaitSleeper;
  const IsCancelled: TFunc<Boolean>): TReadinessOutcome;
var
  StartTick: UInt64;
  EffectiveSleep: TWaitSleeper;
begin
  if Assigned(SleepProc) then
    EffectiveSleep := SleepProc
  else
    EffectiveSleep := procedure(const Milliseconds: Integer)
    begin
      Sleep(Milliseconds);
    end;
  StartTick := GetTickCount64;
  repeat
    if Assigned(IsCancelled) and IsCancelled() then
    begin
      Result := EvaluateReadinessEx(Expected, Options, Backend);
      Result.Ready := False;
      Result.Reason := 'Readiness verification was cancelled.';
      Exit;
    end;
    Result := EvaluateReadinessEx(Expected, Options, Backend);
    if Result.Ready then
      Exit;
    if Pos('exited before becoming ready', Result.Reason) > 0 then
      Exit;
    if Pos('identity could not be verified', Result.Reason) > 0 then
      Exit;
    if Pos('owned by another process', Result.Reason) > 0 then
      Exit;
    if Pos('changed during readiness verification', Result.Reason) > 0 then
      Exit;
    if Pos('listener ownership could not be verified', Result.Reason) > 0 then
      Exit;
    if (TimeoutMs = 0) or ((GetTickCount64 - StartTick) >= TimeoutMs) then
      Exit;
    EffectiveSleep(PollIntervalMs);
  until False;
end;

function BuildMariaDbAuthenticatedShutdownArgs(const DefaultsFileName: string;
  const Port: Integer): string;
begin
  Result := PrependDefaultsExtraFileArg(DefaultsFileName,
    '--protocol=tcp --host=127.0.0.1 --port=' + IntToStr(Port) + ' --user=root shutdown');
end;

function IsMariaDbShutdownAuthFailure(const Output: string): Boolean;
var
  Lower: string;
begin
  Lower := LowerCase(Output);
  Result := (Pos('access denied', Lower) > 0) or (Pos('using password: yes', Lower) > 0) or
    (Pos('authentication plugin', Lower) > 0) or (Pos('unknown database', Lower) > 0);
end;

function NextLifecycleState(const Current: TServiceLifecycleState;
  const LifecycleEvent: TLifecycleEvent; out Next: TServiceLifecycleState): Boolean;
begin
  Result := True;
  Next := Current;
  case Current of
    lsStopped:
      if LifecycleEvent = leStart then Next := lsStarting
      else if LifecycleEvent = leStop then Next := lsStopped
      else Result := False;
    lsStarting:
      if LifecycleEvent = leStartSucceeded then Next := lsReady
      else if LifecycleEvent = leStartFailed then Next := lsFailed
      else if LifecycleEvent = leStop then Next := lsStopping
      else Result := False;
    lsReady:
      if LifecycleEvent = leStop then Next := lsStopping
      else if LifecycleEvent = leStart then Next := lsReady
      else if LifecycleEvent = leStopFailed then Next := lsFailed
      else Result := False;
    lsStopping:
      if LifecycleEvent = leStopSucceeded then Next := lsStopped
      else if LifecycleEvent = leStopFailed then Next := lsFailed
      else Result := False;
    lsFailed:
      if LifecycleEvent = leStart then Next := lsStarting
      else if LifecycleEvent = leStop then Next := lsStopping
      else Result := False;
  else
    Result := False;
  end;
end;

function LifecycleStateToText(const State: TServiceLifecycleState): string;
begin
  case State of
    lsStopped: Result := 'stopped';
    lsStarting: Result := 'starting';
    lsReady: Result := 'ready';
    lsStopping: Result := 'stopping';
    lsFailed: Result := 'failed';
  end;
end;

function TryParseLifecycleState(const Text: string; out State: TServiceLifecycleState): Boolean;
var
  Normalized: string;
begin
  Normalized := Trim(LowerCase(Text));
  Result := False;
  State := lsStopped;
  if Normalized = 'stopped' then State := lsStopped
  else if Normalized = 'starting' then State := lsStarting
  else if Normalized = 'ready' then State := lsReady
  else if Normalized = 'stopping' then State := lsStopping
  else if Normalized = 'failed' then State := lsFailed
  else Exit;
  Result := True;
end;

procedure FinalizeOwnedShutdownCredentialFile(const FileName: string; const HelperExited: Boolean;
  var Shutdown: TShutdownResult);
var
  Problem: string;
begin
  if Trim(FileName) = '' then
    Exit;
  Problem := '';
  if HelperExited then
  begin
    try
      DeleteMariaDbDefaultsExtraFile(FileName);
    except
      on E: Exception do
        Problem := 'Temporary credential file could not be removed: ' + FileName + ' (' + E.Message + ')';
    end;
    if (Problem = '') and FileExists(FileName) then
      Problem := 'Temporary credential file could not be removed: ' + FileName;
  end
  else
    Problem := 'Temporary credential file retained until the administrative helper exits: ' + FileName;
  if Problem = '' then
    Exit;
  Problem := RedactLifecycleDetail(Problem);
  if Shutdown.Success then
  begin
    Shutdown.Success := False;
    Shutdown.Outcome := shCleanupFailed;
    Shutdown.Detail := Problem;
  end
  else
    Shutdown.Detail := RedactLifecycleDetail(Shutdown.Detail + '; ' + Problem);
end;

end.
