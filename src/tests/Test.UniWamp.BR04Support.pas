unit Test.UniWamp.BR04Support;

interface

uses
  System.Generics.Collections,
  Winapi.Windows,
  Core.UniWamp.ServiceLifecycle;

type
  TBR04FakeBackend = class(TInterfacedObject, IProcessBackend)
  public
    Process: TProcessIdentity;
    ProcessAlive: Boolean;
    ProcessExitsOnWait: Boolean;
    ExitOnTerminate: Boolean;
    IgnoreTerminate: Boolean;
    HelperPid: Cardinal;
    HelperStarted: Boolean;
    HelperExited: Boolean;
    HelperExitCode: Cardinal;
    HelperOutput: string;
    HelperExists: Boolean;
    HelperStartSucceeds: Boolean;
    HelperKilled: Boolean;
    HelperKillSucceeds: Boolean;
    HelperStartCount: Integer;
    HelperKillAttempts: Integer;
    TerminateVerifiedCount: Integer;
    PlainTerminateCount: Integer;
    IdentityInaccessible: Boolean;
    IdentityMutatedOnHelper: Boolean;
    LastHelperArguments: string;
    Ports: TDictionary<Integer, Cardinal>;
    HttpOutcome: THttpProbeOutcome;
    HttpsRejects: Boolean;
    DbOutcome: TDatabaseProbeOutcome;
    constructor Create;
    destructor Destroy; override;
    procedure SetProcess(const AIdentity: TProcessIdentity; const Alive: Boolean);
    procedure HelperSucceeds;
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

function MakeTestIdentity(const ProcessId: Cardinal; const CreationTime: UInt64;
  const Role: TServiceRole): TProcessIdentity;
function BR04TempDirectory(const Tag: string): string;
procedure BR04RemoveTempDirectory(const DirectoryName: string);
function MarkerText(const ProcessId, CreationTime, ImagePath, RootDir, Role: string): string;
function StartSleeperProcess(out ProcessInfo: TProcessInformation): Boolean;

implementation

uses
  System.SysUtils,
  System.IOUtils;

{ BR04 helpers }

function MakeTestIdentity(const ProcessId: Cardinal; const CreationTime: UInt64;
  const Role: TServiceRole): TProcessIdentity;
begin
  Result.ProcessId := ProcessId;
  Result.ImagePath := 'C:\UniWamp\runtime\bin\service.exe';
  Result.CreationTime := CreationTime;
  Result.RootDir := 'C:\UniWamp';
  Result.Role := Role;
end;

function BR04TempDirectory(const Tag: string): string;
var
  Token: string;
begin
  Token := StringReplace(TGuid.NewGuid.ToString, '-', '', [rfReplaceAll]);
  Result := TPath.Combine(GetEnvironmentVariable('TEMP'),
    'UniWampBR04-' + Tag + '-' + Copy(Token, 2, 12));
  TDirectory.CreateDirectory(Result);
end;

procedure BR04RemoveTempDirectory(const DirectoryName: string);
begin
  if (DirectoryName <> '') and TDirectory.Exists(DirectoryName) then
    try
      TDirectory.Delete(DirectoryName, True);
    except
      // Best effort cleanup of the test-owned directory.
    end;
end;

function MarkerText(const ProcessId, CreationTime, ImagePath, RootDir, Role: string): string;
begin
  Result := ProcessId + #13#10 + CreationTime + #13#10 + ImagePath + #13#10 +
    RootDir + #13#10 + Role + #13#10;
end;

function StartSleeperProcess(out ProcessInfo: TProcessInformation): Boolean;
var
  StartupInfo: TStartupInfo;
  CommandLine: string;
begin
  ZeroMemory(@StartupInfo, SizeOf(StartupInfo));
  StartupInfo.cb := SizeOf(StartupInfo);
  ZeroMemory(@ProcessInfo, SizeOf(ProcessInfo));
  CommandLine := 'ping.exe -n 30 127.0.0.1';
  UniqueString(CommandLine);
  Result := CreateProcess(nil, PChar(CommandLine), nil, nil, False, CREATE_NO_WINDOW,
    nil, nil, StartupInfo, ProcessInfo);
end;

{ TBR04FakeBackend }

constructor TBR04FakeBackend.Create;
begin
  inherited Create;
  Ports := TDictionary<Integer, Cardinal>.Create;
  HelperExists := True;
  HelperStartSucceeds := True;
  HelperExited := True;
  HelperExitCode := 0;
  HelperKillSucceeds := True;
  HelperPid := 7777;
  HelperOutput := '';
  ProcessAlive := False;
  ProcessExitsOnWait := False;
  ExitOnTerminate := True;
  IgnoreTerminate := False;
  IdentityInaccessible := False;
  IdentityMutatedOnHelper := False;
  HttpOutcome := hpValidResponse;
  HttpsRejects := False;
  DbOutcome := dbProbeReady;
  HelperStartCount := 0;
  HelperKillAttempts := 0;
  TerminateVerifiedCount := 0;
  PlainTerminateCount := 0;
  LastHelperArguments := '';
end;

destructor TBR04FakeBackend.Destroy;
begin
  Ports.Free;
  inherited Destroy;
end;

procedure TBR04FakeBackend.SetProcess(const AIdentity: TProcessIdentity; const Alive: Boolean);
begin
  Process := AIdentity;
  ProcessAlive := Alive;
end;

procedure TBR04FakeBackend.HelperSucceeds;
begin
  HelperExists := True;
  HelperStartSucceeds := True;
  HelperExited := True;
  HelperExitCode := 0;
  HelperOutput := '';
end;

function TBR04FakeBackend.IsProcessAlive(const ProcessId: Cardinal): Boolean;
begin
  Result := ProcessAlive and (ProcessId <> 0) and (Process.ProcessId = ProcessId);
end;

function TBR04FakeBackend.GetProcessIdentity(const ProcessId: Cardinal;
  out Identity: TProcessIdentity; out ErrorMessage: string): Boolean;
begin
  Identity.ProcessId := 0;
  Identity.ImagePath := '';
  Identity.CreationTime := 0;
  Identity.RootDir := '';
  Identity.Role := srApache;
  ErrorMessage := '';
  if not IsProcessAlive(ProcessId) then
  begin
    ErrorMessage := 'Process is not running.';
    Exit(False);
  end;
  if IdentityInaccessible then
  begin
    ErrorMessage := 'Process identity is inaccessible: access denied.';
    Exit(False);
  end;
  Identity := Process;
  Result := True;
end;

function TBR04FakeBackend.StartHelper(const ExecutablePath, Arguments,
  WorkingDirectory: string; out HelperProcessId: Cardinal;
  out ErrorMessage: string): Boolean;
begin
  Inc(HelperStartCount);
  LastHelperArguments := Arguments;
  HelperProcessId := 0;
  ErrorMessage := '';
  if (Trim(ExecutablePath) = '') or not HelperExists then
  begin
    ErrorMessage := 'Helper executable was not found: ' + ExecutablePath;
    Exit(False);
  end;
  if not HelperStartSucceeds then
  begin
    ErrorMessage := 'Helper could not be started.';
    Exit(False);
  end;
  HelperProcessId := HelperPid;
  if IdentityMutatedOnHelper then
    Process.CreationTime := Process.CreationTime + 1;
  Result := True;
end;

function TBR04FakeBackend.WaitForExit(const ProcessId: Cardinal;
  const TimeoutMs: Cardinal): Boolean;
begin
  if (ProcessId = HelperPid) and (HelperPid <> Process.ProcessId) then
  begin
    Result := HelperExited;
    Exit;
  end;
  if ProcessId = Process.ProcessId then
  begin
    if ProcessExitsOnWait and ProcessAlive then
      ProcessAlive := False;
    Result := not ProcessAlive;
    Exit;
  end;
  Result := True;
end;

function TBR04FakeBackend.GetExitCode(const ProcessId: Cardinal;
  out ExitCode: Cardinal): Boolean;
begin
  ExitCode := 0;
  if ProcessId = HelperPid then
  begin
    ExitCode := HelperExitCode;
    Exit(True);
  end;
  if ProcessId = Process.ProcessId then
    Exit(not ProcessAlive);
  Result := False;
end;

function TBR04FakeBackend.TerminateVerifiedProcess(const Expected: TProcessIdentity;
  out ErrorMessage: string): Boolean;
begin
  Inc(TerminateVerifiedCount);
  ErrorMessage := '';
  if not IsProcessAlive(Expected.ProcessId) then
  begin
    ErrorMessage := 'Process is not running.';
    Exit(False);
  end;
  if not IsSameProcessIdentity(Expected, Process) then
  begin
    ErrorMessage := 'Process identity mismatch.';
    Exit(False);
  end;
  if IgnoreTerminate then
  begin
    ErrorMessage := 'Termination was denied.';
    Exit(False);
  end;
  if ExitOnTerminate then
    ProcessAlive := False;
  Result := True;
end;

function TBR04FakeBackend.TerminateHelper(const ProcessId: Cardinal): Boolean;
begin
  Inc(HelperKillAttempts);
  if ProcessId <> HelperPid then
    Exit(False);
  if not HelperKillSucceeds then
    Exit(False);
  HelperExited := True;
  Result := True;
end;

function TBR04FakeBackend.GetHelperOutput(const ProcessId: Cardinal): string;
begin
  if ProcessId = HelperPid then
    Result := HelperOutput
  else
    Result := '';
end;

function TBR04FakeBackend.FileExists(const FileName: string): Boolean;
begin
  Result := (Trim(FileName) <> '') and HelperExists;
end;

function TBR04FakeBackend.ReadTextFile(const FileName: string): string;
begin
  Result := '';
end;

function TBR04FakeBackend.IsPortListening(const Port: Integer): Boolean;
begin
  Result := Ports.ContainsKey(Port);
end;

function TBR04FakeBackend.GetPortOwnerPid(const Port: Integer): Cardinal;
begin
  if not Ports.TryGetValue(Port, Result) then
    Result := 0;
end;

function TBR04FakeBackend.ProbeHttpEndpoint(const Port: Integer;
  const UseTls: Boolean; out StatusCode: Integer): THttpProbeOutcome;
begin
  if UseTls and HttpsRejects then
  begin
    StatusCode := 0;
    Exit(hpNoResponse);
  end;
  StatusCode := 200;
  Result := HttpOutcome;
end;

function TBR04FakeBackend.ProbeDatabaseProtocol(const Port: Integer): TDatabaseProbeOutcome;
begin
  Result := DbOutcome;
end;

end.
