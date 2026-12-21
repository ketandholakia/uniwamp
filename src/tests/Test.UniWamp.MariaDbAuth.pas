unit Test.UniWamp.MariaDbAuth;

interface

uses
  System.Generics.Collections,
  Winapi.Windows,
  DUnitX.TestFramework,
  Core.UniWamp.Paths,
  Core.UniWamp.ServiceLifecycle,
  UniWamp.TestIsolation;

type
  [TestFixture]
  TMariaDbAuthTests = class
  private
    FPaths: TAppPaths;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure TestCreateMariaDbDefaultsExtraFile_WritesPasswordAndDeletesCleanly;
    [Test]
    procedure TestPrependDefaultsExtraFileArg_PrefixesArguments;
    [Test]
    procedure TestCleanupStaleMariaDbCredentialFiles;
  end;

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

  [TestFixture]
  TBR04IdentityTests = class
  private
    FIsolation: TTestIsolation;
    FTempDir: string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure TestIdentityRoundTripsThroughMarker;
    [Test] procedure TestMarkerRoleAndRootBoundToService;
    [Test] procedure TestStaleAndMalformedMarkersRejected;
    [Test] procedure TestPidReuseRejectedByCreationTime;
    [Test] procedure TestExecutablePathMismatchRejected;
    [Test] procedure TestIdentityMismatchNeverTerminates;
    [Test] procedure TestMissingProcessReportsNotFound;
    [Test] procedure TestInaccessibleIdentityReported;
    [Test] procedure TestRoleTextParsing;
    [Test] procedure TestCreationTimePreserves64BitPrecision;
    [Test] procedure TestStaleMarkerDoesNotAuthorizeForeignProcess;
    [Test] procedure TestNormalizedExecutablePathComparison;
    [Test] procedure TestVerifiedHandleTerminationRejectsIdentityRace;
    [Test] procedure TestSupervisorRejectsMissingOrUnverifiedIdentity;
  end;

  [TestFixture]
  TBR04ShutdownTests = class
  private
    function MakeIdentity(const Pid: Cardinal; const Creation: UInt64): TProcessIdentity;
    function MakeRequest(const Role: TServiceRole; const Identity: TProcessIdentity;
      const Backend: TBR04FakeBackend): TShutdownRequest;
  public
    [Test] procedure TestAlreadyStoppedIsSuccess;
    [Test] procedure TestGracefulHelperStopsOwnedProcess;
    [Test] procedure TestHelperMissingIsLaunchFailure;
    [Test] procedure TestHelperLaunchFailureIsReported;
    [Test] procedure TestHelperNonzeroCleanPolicyDoesNotForce;
    [Test] procedure TestServerExitDespiteHelperFailureReportsGraceful;
    [Test] procedure TestMariaDbAuthFailureNeverForces;
    [Test] procedure TestHelperTimeoutIsBoundedAndTerminated;
    [Test] procedure TestHelperTimeoutKillFailureRetainsHelper;
    [Test] procedure TestApacheForceTerminatesVerifiedOwnedProcess;
    [Test] procedure TestMariaDbForcedTerminationDeniedWithoutAuthorization;
    [Test] procedure TestIdentityMismatchNeverTerminates;
    [Test] procedure TestIdentityChangedBeforeForceNeverTerminates;
    [Test] procedure TestForcedTerminationFailureReported;
    [Test] procedure TestArgumentsKeepDefaultsFileFirstAndNoSecretsInDetail;
    [Test] procedure TestAuthFailureClassifier;
    [Test] procedure TestApacheRequestAllowsForceMariaDbDoesNot;
    [Test] procedure TestCredentialFileDeletedAfterHelperExit;
    [Test] procedure TestCredentialFileRetainedWhileHelperActiveThenRemovedOnLateExit;
    [Test] procedure TestCredentialCleanupFailureIsObservable;
    [Test] procedure TestFailureDetailPreservesOriginalOutcomeAndCleanupError;
  end;

  [TestFixture]
  TBR04ReadinessTests = class
  public
    [Test] procedure TestHttpReadinessRequiresOwnedPort;
    [Test] procedure TestForeignListenerRejected;
    [Test] procedure TestHttpsReadinessVerified;
    [Test] procedure TestDatabaseProtocolReadiness;
    [Test] procedure TestReadinessWaitStopsOnProcessDeath;
    [Test] procedure TestReadinessWaitIsBounded;
    [Test] procedure TestReadinessWaitHonorsCancellation;
    [Test] procedure TestTcpListenerAloneDoesNotEstablishReadiness;
    [Test] procedure TestHttpsRejectionBlocksOnlyWhenHttpsConfigured;
    [Test] procedure TestReadinessRejectsChangedProcessIdentity;
    [Test] procedure TestAliveProcessWithoutListenerNotReady;
    [Test] procedure TestLegacyWaitStopsOnProcessDeath;
  end;

  [TestFixture]
  TBR04GateTests = class
  public
    [Test] procedure TestOverlappingOperationsRejected;
    [Test] procedure TestWrongRoleCannotReleaseGate;
    [Test] procedure TestExceptionSafeReleaseAllowsNextOperation;
    [Test] procedure TestLifecycleStateTransitions;
  end;

implementation

uses
  System.SysUtils,
  System.IOUtils,
  Core.UniWamp.MariaDbAuth,
  Core.UniWamp.ServiceSupervisor;

procedure TMariaDbAuthTests.Setup;
var
  TempDir: string;
begin
  TempDir := TPath.Combine(TPath.GetTempPath,
    'UniWampMariaDbAuthTests-' + Copy(StringReplace(TGuid.NewGuid.ToString, '-', '', [rfReplaceAll]), 2, 16));
  if TDirectory.Exists(TempDir) then
    TDirectory.Delete(TempDir, True);
  TDirectory.CreateDirectory(TempDir);
  FPaths.AppRoot := TempDir;
  FPaths.TmpDir := TPath.Combine(TempDir, 'tmp');
end;

procedure TMariaDbAuthTests.TearDown;
begin
  if (FPaths.AppRoot <> '') and TDirectory.Exists(FPaths.AppRoot) then
    TDirectory.Delete(FPaths.AppRoot, True);
end;

procedure TMariaDbAuthTests.TestCreateMariaDbDefaultsExtraFile_WritesPasswordAndDeletesCleanly;
var
  FileName: string;
  ErrorMessage: string;
  Contents: string;
begin
  Assert.IsTrue(CreateMariaDbDefaultsExtraFile(FPaths, 'p@ss"word', FileName, ErrorMessage),
    ErrorMessage);
  Assert.IsTrue(FileExists(FileName), 'Defaults file should be created.');
  Contents := TFile.ReadAllText(FileName, TEncoding.ASCII);
  Assert.Contains(Contents, '[client]', 'Defaults file should contain a client section.');
  Assert.Contains(Contents, 'password="p@ss\"word"', 'Password should be quoted and escaped.');

  DeleteMariaDbDefaultsExtraFile(FileName);
  Assert.IsFalse(FileExists(FileName), 'Defaults file should be deleted after cleanup.');
end;

procedure TMariaDbAuthTests.TestPrependDefaultsExtraFileArg_PrefixesArguments;
var
  Arguments: string;
begin
  Arguments := PrependDefaultsExtraFileArg('C:\temp\client.cnf', '--protocol=tcp -uroot');
  Assert.Contains(Arguments, '--defaults-extra-file="C:\temp\client.cnf"',
    'Defaults file argument should be inserted.');
  Assert.Contains(Arguments, '--protocol=tcp -uroot',
    'Original arguments should be preserved.');
end;

procedure TMariaDbAuthTests.TestCleanupStaleMariaDbCredentialFiles;
var
  OldFile, FreshFile, UnrelatedFile: string;
  OldTime: TDateTime;
begin
  TDirectory.CreateDirectory(FPaths.TmpDir);
  OldFile := TPath.Combine(FPaths.TmpDir, 'mariadb-auth-old.cnf');
  FreshFile := TPath.Combine(FPaths.TmpDir, 'mariadb-auth-fresh.cnf');
  UnrelatedFile := TPath.Combine(FPaths.TmpDir, 'other-old.cnf');
  TFile.WriteAllText(OldFile, '[client]' + sLineBreak + 'password="old"', TEncoding.ASCII);
  TFile.WriteAllText(FreshFile, '[client]' + sLineBreak + 'password="fresh"', TEncoding.ASCII);
  TFile.WriteAllText(UnrelatedFile, '[client]', TEncoding.ASCII);
  OldTime := Now - 2;
  TFile.SetLastWriteTime(OldFile, OldTime);
  TFile.SetLastWriteTime(UnrelatedFile, OldTime);

  Assert.AreEqual(1, CleanupStaleMariaDbCredentialFiles(FPaths.TmpDir, 24 * 60 * 60),
    'Only stale credential files should be removed.');
  Assert.IsFalse(TFile.Exists(OldFile), 'Stale credential file should be removed.');
  Assert.IsTrue(TFile.Exists(FreshFile), 'Fresh credential file must be kept.');
  Assert.IsTrue(TFile.Exists(UnrelatedFile), 'Unrelated files must be kept.');
  Assert.AreEqual(0, CleanupStaleMariaDbCredentialFiles('', 0),
    'Empty temp directory must be a no-op.');
end;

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

{ TBR04IdentityTests }

procedure TBR04IdentityTests.Setup;
begin
  FIsolation := TTestIsolation.Create('BR04Identity');
  FTempDir := FIsolation.ChildDir('markers');
end;

procedure TBR04IdentityTests.TearDown;
begin
  if Assigned(FIsolation) then
  begin
    FIsolation.Cleanup;
    FIsolation.Free;
    FIsolation := nil;
  end;
end;

procedure TBR04IdentityTests.TestIdentityRoundTripsThroughMarker;
var
  Identity, Loaded, Incomplete: TProcessIdentity;
  FileName, ErrorMessage: string;
begin
  Identity := MakeTestIdentity(4321, 638000000000000000, srMariaDb);
  Identity.ImagePath := 'C:\UniWamp\runtime\mariadb\bin\mariadbd.exe';
  FileName := TPath.Combine(FTempDir, 'service.identity');
  Assert.IsTrue(WriteIdentityMarker(FileName, Identity, ErrorMessage), ErrorMessage);
  Assert.IsTrue(FileExists(FileName), 'Marker file should exist.');
  Assert.IsTrue(ReadIdentityMarker(FileName, Loaded), 'Written marker should parse.');
  Assert.AreEqual(Identity.ProcessId, Loaded.ProcessId, 'PID mismatch.');
  Assert.IsTrue(Identity.CreationTime = Loaded.CreationTime, 'Creation time mismatch.');
  Assert.AreEqual(Identity.ImagePath, Loaded.ImagePath, 'Image path mismatch.');
  Assert.AreEqual(Identity.RootDir, Loaded.RootDir, 'Root directory mismatch.');
  Assert.AreEqual(Ord(Identity.Role), Ord(Loaded.Role), 'Role mismatch.');

  Incomplete := Identity;
  Incomplete.ProcessId := 0;
  Assert.IsFalse(WriteIdentityMarker(FileName + '.bad', Incomplete, ErrorMessage),
    'Incomplete identity must not be persisted.');
  Assert.IsTrue(ErrorMessage <> '', 'Failure must explain rejection.');
  Assert.IsFalse(FileExists(FileName + '.bad'), 'Rejected marker must not be written.');

  DeleteIdentityMarker(FileName);
  Assert.IsFalse(FileExists(FileName), 'DeleteIdentityMarker should remove the file.');
  Assert.IsFalse(ReadIdentityMarker(FileName, Loaded), 'Deleted marker must not parse.');
end;

procedure TBR04IdentityTests.TestMarkerRoleAndRootBoundToService;
var
  Identity: TProcessIdentity;
begin
  Identity := MakeTestIdentity(4321, 123456789, srApache);
  Identity.RootDir := 'C:\UniWamp\';
  Assert.IsTrue(IsIdentityBoundToService(Identity, 'c:\uniwamp', srApache),
    'Case and trailing separator should normalize.');
  Assert.IsFalse(IsIdentityBoundToService(Identity, 'C:\UniWamp', srMariaDb),
    'Role mismatch must be rejected.');
  Assert.IsFalse(IsIdentityBoundToService(Identity, 'D:\OtherRoot', srApache),
    'Root mismatch must be rejected.');
  Identity.RootDir := '';
  Assert.IsFalse(IsIdentityBoundToService(Identity, 'C:\UniWamp', srApache),
    'Empty root must not be bound to a service.');

  Identity := BuildServiceIdentity(MakeTestIdentity(77, 999, srMariaDb),
    'C:\UniWamp', srMariaDb);
  Assert.AreEqual('C:\UniWamp', Identity.RootDir, 'Root should be normalized.');
  Assert.AreEqual(Ord(srMariaDb), Ord(Identity.Role), 'Role should be stored.');
end;

procedure TBR04IdentityTests.TestStaleAndMalformedMarkersRejected;
var
  FileName, ErrorMessage: string;
  Loaded: TProcessIdentity;
  Identity: TProcessIdentity;

  procedure CheckMalformed(const Text, LabelText: string);
  begin
    TFile.WriteAllText(FileName, Text, TEncoding.UTF8);
    Assert.IsFalse(ReadIdentityMarker(FileName, Loaded), LabelText);
  end;

begin
  FileName := TPath.Combine(FTempDir, 'stale.identity');
  Assert.IsFalse(ReadIdentityMarker(FileName, Loaded), 'Missing marker must fail closed.');
  Assert.IsFalse(ReadIdentityMarker('', Loaded), 'Empty marker path must fail closed.');

  Identity := MakeTestIdentity(4321, 987654321, srApache);
  Assert.IsTrue(WriteIdentityMarker(FileName, Identity, ErrorMessage), ErrorMessage);
  Assert.IsTrue(ReadIdentityMarker(FileName, Loaded), 'Baseline marker should parse.');

  CheckMalformed('4321' + #13#10 + '987654321' + #13#10 + 'C:\svc.exe',
    'Truncated marker must be rejected.');
  CheckMalformed(MarkerText('abc', '987654321', 'C:\svc.exe', 'C:\UniWamp', 'apache'),
    'Non-numeric PID must be rejected.');
  CheckMalformed(MarkerText('4294967296', '987654321', 'C:\svc.exe', 'C:\UniWamp', 'apache'),
    'Out-of-range PID must be rejected.');
  CheckMalformed(MarkerText('0', '987654321', 'C:\svc.exe', 'C:\UniWamp', 'apache'),
    'Zero PID must be rejected.');
  CheckMalformed(MarkerText('4321', '0', 'C:\svc.exe', 'C:\UniWamp', 'apache'),
    'Zero creation time must be rejected.');
  CheckMalformed(MarkerText('4321', '987654321', '', 'C:\UniWamp', 'apache'),
    'Empty image path must be rejected.');
  CheckMalformed(MarkerText('4321', '987654321', 'C:\svc.exe', '', 'apache'),
    'Empty root must be rejected.');
  CheckMalformed(MarkerText('4321', '987654321', 'C:\svc.exe', 'C:\UniWamp', 'mysql'),
    'Unknown role must be rejected.');
end;

procedure TBR04IdentityTests.TestPidReuseRejectedByCreationTime;
var
  Backend: TBR04FakeBackend;
  Expected: TProcessIdentity;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Expected := MakeTestIdentity(4242, 100, srApache);
    Backend.SetProcess(Expected, True);
    Assert.AreEqual(Ord(idVerified), Ord(VerifyProcessIdentity(Expected, Backend)),
      'Matching identity should verify.');
    Backend.Process.CreationTime := 101;
    Assert.AreEqual(Ord(idMismatchCreationTime),
      Ord(VerifyProcessIdentity(Expected, Backend)),
      'Reused PID with a newer creation time must be rejected.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04IdentityTests.TestExecutablePathMismatchRejected;
var
  Backend: TBR04FakeBackend;
  Expected: TProcessIdentity;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Expected := MakeTestIdentity(4242, 100, srApache);
    Backend.SetProcess(Expected, True);
    Backend.Process.ImagePath := 'D:\Fake\service.exe';
    Assert.AreEqual(Ord(idMismatchPath), Ord(VerifyProcessIdentity(Expected, Backend)),
      'Wrong executable path must be rejected.');
    Backend.Process.ImagePath := Expected.ImagePath;
    Backend.Process.RootDir := 'D:\OtherRoot';
    Assert.AreEqual(Ord(idMismatchPath), Ord(VerifyProcessIdentity(Expected, Backend)),
      'Wrong installation root must be rejected.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04IdentityTests.TestIdentityMismatchNeverTerminates;
var
  Backend: TBR04FakeBackend;
  Expected: TProcessIdentity;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Expected := MakeTestIdentity(4242, 100, srApache);
    Backend.SetProcess(Expected, True);
    Backend.Process.CreationTime := 555;
    Assert.AreEqual(Ord(idMismatchCreationTime),
      Ord(VerifyProcessIdentity(Expected, Backend)),
      'Foreign process with reused PID must not verify.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0,
      'Verification alone must never terminate a process.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04IdentityTests.TestMissingProcessReportsNotFound;
var
  Backend: TBR04FakeBackend;
  Expected: TProcessIdentity;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Expected := MakeTestIdentity(4242, 100, srApache);
    Backend.SetProcess(Expected, False);
    Assert.AreEqual(Ord(idNotFound), Ord(VerifyProcessIdentity(Expected, Backend)),
      'Dead process must report not found.');
    Backend.SetProcess(Expected, True);
    Expected.ImagePath := '';
    Assert.AreEqual(Ord(idUnverifiable), Ord(VerifyProcessIdentity(Expected, Backend)),
      'Incomplete expected identity must be unverifiable.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04IdentityTests.TestInaccessibleIdentityReported;
var
  Backend: TBR04FakeBackend;
  Expected: TProcessIdentity;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Expected := MakeTestIdentity(4242, 100, srApache);
    Backend.SetProcess(Expected, True);
    Backend.IdentityInaccessible := True;
    Assert.AreEqual(Ord(idInaccessible), Ord(VerifyProcessIdentity(Expected, Backend)),
      'Access denied must not be reported as a verified identity.');
    Assert.AreEqual('identity inaccessible',
      IdentityStatusToText(idInaccessible), 'Status text mismatch.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04IdentityTests.TestRoleTextParsing;
var
  Role: TServiceRole;
begin
  Assert.AreEqual('apache', ServiceRoleToText(srApache), 'Apache role text.');
  Assert.AreEqual('mariadb', ServiceRoleToText(srMariaDb), 'MariaDB role text.');
  Assert.IsTrue(TryParseServiceRole('MARIADB', Role), 'Case-insensitive role parse.');
  Assert.AreEqual(Ord(srMariaDb), Ord(Role), 'Parsed role mismatch.');
  Assert.IsTrue(TryParseServiceRole('Apache', Role), 'Apache role parse.');
  Assert.AreEqual(Ord(srApache), Ord(Role), 'Parsed role mismatch.');
  Assert.IsFalse(TryParseServiceRole('mysql', Role), 'Unknown role must be rejected.');
  Assert.IsFalse(TryParseServiceRole('', Role), 'Empty role must be rejected.');
end;

procedure TBR04IdentityTests.TestCreationTimePreserves64BitPrecision;
var
  Identity, Loaded: TProcessIdentity;
  FileName, ErrorMessage: string;
  Backend: TBR04FakeBackend;
begin
  Identity := MakeTestIdentity(4321, 123456789012345679, srMariaDb);
  FileName := TPath.Combine(FTempDir, 'precision.identity');
  Assert.IsTrue(WriteIdentityMarker(FileName, Identity, ErrorMessage), ErrorMessage);
  Assert.IsTrue(ReadIdentityMarker(FileName, Loaded), 'Marker should parse.');
  Assert.IsTrue(Loaded.CreationTime = Identity.CreationTime,
    'Full 64-bit creation time must survive marker serialization.');
  Assert.IsTrue(Loaded.CreationTime <> (Identity.CreationTime and $FFFFFFFF),
    'Creation time must not be truncated to 32 bits.');

  Backend := TBR04FakeBackend.Create;
  try
    Backend.SetProcess(Identity, True);
    Assert.AreEqual(Ord(idVerified), Ord(VerifyProcessIdentity(Loaded, Backend)),
      'Exact creation time should verify.');
    Backend.Process.CreationTime := Identity.CreationTime - 1;
    Assert.AreEqual(Ord(idMismatchCreationTime),
      Ord(VerifyProcessIdentity(Loaded, Backend)),
      'A low-bit difference in creation time must be rejected.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04IdentityTests.TestStaleMarkerDoesNotAuthorizeForeignProcess;
var
  Identity, Loaded: TProcessIdentity;
  FileName, ErrorMessage: string;
  Backend: TBR04FakeBackend;
  Request: TShutdownRequest;
  ResultInfo: TShutdownResult;
begin
  Identity := MakeTestIdentity(4321, 100, srApache);
  FileName := TPath.Combine(FTempDir, 'owned.identity');
  Assert.IsTrue(WriteIdentityMarker(FileName, Identity, ErrorMessage), ErrorMessage);
  Assert.IsTrue(ReadIdentityMarker(FileName, Loaded), 'Marker should parse.');

  Backend := TBR04FakeBackend.Create;
  try
    Backend.SetProcess(MakeTestIdentity(4321, 200, srApache), True);
    Request := DefaultShutdownRequest(srApache, Loaded);
    Request.HelperExe := 'C:\UniWamp\runtime\bin\helper.exe';
    Request.HelperArguments := '--graceful';
    ResultInfo := ExecuteOwnedShutdown(Request, Backend);
    Assert.IsFalse(ResultInfo.Success,
      'Stale marker must not authorize shutdown of a reused PID.');
    Assert.AreEqual(Ord(shIdentityUnverified), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(Backend.HelperStartCount = 0, 'Helper must not run against a foreign process.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0, 'Foreign process must not be terminated.');
    Assert.IsTrue(Backend.IsProcessAlive(4321), 'Foreign process must remain running.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04IdentityTests.TestNormalizedExecutablePathComparison;
var
  A, B: TProcessIdentity;
begin
  A := MakeTestIdentity(4321, 100, srApache);
  A.ImagePath := 'C:\UniWamp\runtime\bin\SERVICE.EXE';
  B := A;
  B.ImagePath := 'c:\uniwamp\runtime\bin\service.exe';
  Assert.IsTrue(IsSameProcessIdentity(A, B),
    'Executable path comparison must be case-insensitive.');
  B.ImagePath := 'D:\Other\service.exe';
  Assert.IsFalse(IsSameProcessIdentity(A, B),
    'Different executable paths must not match.');
  B := A;
  B.CreationTime := A.CreationTime + 1;
  Assert.IsFalse(IsSameProcessIdentity(A, B),
    'Different creation times must not match.');
end;

procedure TBR04IdentityTests.TestVerifiedHandleTerminationRejectsIdentityRace;
var
  Backend: IProcessBackend;
  ProcessInfo: TProcessInformation;
  Identity, Mismatch: TProcessIdentity;
  ErrorMessage: string;
begin
  Assert.IsTrue(StartSleeperProcess(ProcessInfo), 'Could not start test child process.');
  try
    Backend := CreateDefaultProcessBackend;
    Assert.IsTrue(Backend.GetProcessIdentity(ProcessInfo.dwProcessId, Identity, ErrorMessage),
      ErrorMessage);
    Assert.AreEqual(Ord(idVerified), Ord(VerifyProcessIdentity(Identity, Backend)),
      'Own child process identity should verify.');
    Mismatch := Identity;
    Mismatch.CreationTime := Identity.CreationTime + 1;
    Assert.IsFalse(Backend.TerminateVerifiedProcess(Mismatch, ErrorMessage),
      'Termination must reject an identity changed after verification.');
    Assert.IsTrue(Backend.IsProcessAlive(ProcessInfo.dwProcessId),
      'Process must remain alive after rejected termination.');
    Assert.IsTrue(Backend.TerminateVerifiedProcess(Identity, ErrorMessage), ErrorMessage);
    Assert.IsTrue(Backend.WaitForExit(ProcessInfo.dwProcessId, 5000),
      'Own child process should exit after verified termination.');
    Assert.IsFalse(Backend.IsProcessAlive(ProcessInfo.dwProcessId),
      'Own child process should be stopped.');
  finally
    if WaitForSingleObject(ProcessInfo.hProcess, 0) = WAIT_TIMEOUT then
      Winapi.Windows.TerminateProcess(ProcessInfo.hProcess, 1);
    CloseHandle(ProcessInfo.hThread);
    CloseHandle(ProcessInfo.hProcess);
  end;
end;

procedure TBR04IdentityTests.TestSupervisorRejectsMissingOrUnverifiedIdentity;
var
  State: TServiceProcessState;
begin
  State := TServiceProcessSupervisor.ResolveOwnedProcess(0, '', '');
  Assert.IsFalse(State.Running, 'No stored PID and no pid file must resolve nothing.');

  State.Running := True;
  State.ProcessId := 4242;
  State.Identity := Default(TProcessIdentity);
  Assert.IsFalse(TServiceProcessSupervisor.StopOwnedProcess(State),
    'Supervisor must refuse termination without a complete identity.');

  State.Running := False;
  Assert.IsTrue(TServiceProcessSupervisor.StopOwnedProcess(State),
    'A not-running state is already stopped.');
end;

{ TBR04ShutdownTests }

function TBR04ShutdownTests.MakeIdentity(const Pid: Cardinal;
  const Creation: UInt64): TProcessIdentity;
begin
  Result := MakeTestIdentity(Pid, Creation, srApache);
end;

function TBR04ShutdownTests.MakeRequest(const Role: TServiceRole;
  const Identity: TProcessIdentity; const Backend: TBR04FakeBackend): TShutdownRequest;
var
  Adjusted: TProcessIdentity;
begin
  Adjusted := Identity;
  Adjusted.Role := Role;
  Result := DefaultShutdownRequest(Role, Adjusted);
  Result.HelperExe := 'C:\UniWamp\runtime\bin\helper.exe';
  Result.HelperArguments := '--graceful';
  Result.HelperWorkingDirectory := 'C:\UniWamp\runtime\bin';
  Result.GracefulTimeoutMs := 50;
  Result.ForceTimeoutMs := 50;
  if Backend = nil then
    Result.HelperWorkingDirectory := '';
end;

procedure TBR04ShutdownTests.TestAlreadyStoppedIsSuccess;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, False);
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srApache, Identity, Backend), Backend);
    Assert.IsTrue(ResultInfo.Success, ResultInfo.Detail);
    Assert.AreEqual(Ord(shAlreadyStopped), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(Backend.HelperStartCount = 0, 'Helper must not start for a stopped service.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0, 'Nothing may be terminated.');

    Identity.ProcessId := 0;
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srApache, Identity, Backend), Backend);
    Assert.IsTrue(ResultInfo.Success, 'Missing PID should report already stopped.');
    Assert.AreEqual(Ord(shAlreadyStopped), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestGracefulHelperStopsOwnedProcess;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, True);
    Backend.HelperSucceeds;
    Backend.ProcessExitsOnWait := True;
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srApache, Identity, Backend), Backend);
    Assert.IsTrue(ResultInfo.Success, ResultInfo.Detail);
    Assert.AreEqual(Ord(shGraceful), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(ResultInfo.HelperExited, 'Helper should be reported exited.');
    Assert.IsTrue(Backend.HelperStartCount = 1, 'Helper should start once.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0,
      'Graceful shutdown must not force termination.');

    Backend.SetProcess(Identity, True);
    Backend.HelperSucceeds;
    Backend.ProcessExitsOnWait := True;
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srMariaDb, Identity, Backend), Backend);
    Assert.IsTrue(ResultInfo.Success, ResultInfo.Detail);
    Assert.AreEqual(Ord(shGraceful), Ord(ResultInfo.Outcome), 'MariaDB outcome mismatch.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestHelperMissingIsLaunchFailure;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  Request: TShutdownRequest;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, True);
    Backend.HelperSucceeds;
    Backend.HelperExists := False;
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srMariaDb, Identity, Backend), Backend);
    Assert.IsFalse(ResultInfo.Success, 'Missing helper must fail.');
    Assert.AreEqual(Ord(shHelperLaunchFailed), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0, 'Must not force after launch failure.');

    Backend.SetProcess(Identity, True);
    Backend.HelperSucceeds;
    Request := MakeRequest(srMariaDb, Identity, Backend);
    Request.HelperExe := '';
    ResultInfo := ExecuteOwnedShutdown(Request, Backend);
    Assert.IsFalse(ResultInfo.Success, 'Absent helper executable must fail.');
    Assert.AreEqual(Ord(shHelperLaunchFailed), Ord(ResultInfo.Outcome),
      'MariaDB without a helper executable must report launch failure.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0, 'Must not force after launch failure.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestHelperLaunchFailureIsReported;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, True);
    Backend.HelperExists := True;
    Backend.HelperStartSucceeds := False;
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srMariaDb, Identity, Backend), Backend);
    Assert.IsFalse(ResultInfo.Success, 'Helper launch failure must fail.');
    Assert.AreEqual(Ord(shHelperLaunchFailed), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(Backend.HelperStartCount = 1, 'Helper launch should be attempted once.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0, 'Must not force after launch failure.');
    Assert.IsTrue(Pos('could not be started', ResultInfo.Detail) > 0,
      'Detail should explain the launch failure: ' + ResultInfo.Detail);
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestHelperNonzeroCleanPolicyDoesNotForce;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, True);
    Backend.HelperSucceeds;
    Backend.HelperExitCode := 1;
    Backend.HelperOutput := 'mysqladmin: connect to server failed';
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srMariaDb, Identity, Backend), Backend);
    Assert.IsFalse(ResultInfo.Success, 'Helper failure must fail.');
    Assert.AreEqual(Ord(shHelperFailed), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0,
      'MariaDB clean-helper policy must not force termination.');
    Assert.IsTrue(Backend.PlainTerminateCount = 0,
      'Must not fall back to unverified termination.');
    Assert.IsTrue(Backend.HelperKillAttempts = 0,
      'Already-exited helper must not be killed.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestServerExitDespiteHelperFailureReportsGraceful;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, True);
    Backend.HelperSucceeds;
    Backend.HelperExitCode := 1;
    Backend.HelperOutput := 'shutdown command reported an error';
    Backend.ProcessExitsOnWait := True;
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srMariaDb, Identity, Backend), Backend);
    Assert.IsTrue(ResultInfo.Success,
      'Owned process stopped despite helper failure; detail: ' + ResultInfo.Detail);
    Assert.AreEqual(Ord(shGraceful), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0, 'No forced termination is needed.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestMariaDbAuthFailureNeverForces;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, True);
    Backend.HelperSucceeds;
    Backend.HelperExitCode := 1;
    Backend.HelperOutput :=
      'ERROR 1045 (28000): Access denied for user ''root''@''localhost'' (using password: YES)';
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srMariaDb, Identity, Backend), Backend);
    Assert.IsFalse(ResultInfo.Success, 'Authentication failure must fail.');
    Assert.AreEqual(Ord(shAuthFailed), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.AreEqual(Ord(shAuthFailed), Ord(ResultInfo.Outcome), 'Outcome text: ' +
      ShutdownOutcomeToText(ResultInfo.Outcome));
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0,
      'Authentication failure must never trigger forced termination.');
    Assert.IsTrue(Backend.PlainTerminateCount = 0, 'Must not terminate by PID.');
    Assert.IsTrue(Backend.HelperKillAttempts = 0, 'Helper already exited.');
    Assert.IsTrue(Backend.IsProcessAlive(Identity.ProcessId),
      'Owned database process must be preserved after authentication failure.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestHelperTimeoutIsBoundedAndTerminated;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, True);
    Backend.HelperSucceeds;
    Backend.HelperExited := False;
    Backend.HelperKillSucceeds := True;
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srMariaDb, Identity, Backend), Backend);
    Assert.IsFalse(ResultInfo.Success, 'Timeout must not report success.');
    Assert.AreEqual(Ord(shTimeout), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(ResultInfo.HelperExited, 'Timed-out helper should be terminated.');
    Assert.IsTrue(Backend.HelperKillAttempts = 1, 'Helper should be terminated once.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0, 'MariaDB must not be forced.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestHelperTimeoutKillFailureRetainsHelper;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, True);
    Backend.HelperSucceeds;
    Backend.HelperExited := False;
    Backend.HelperKillSucceeds := False;
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srMariaDb, Identity, Backend), Backend);
    Assert.IsFalse(ResultInfo.Success, 'Cleanup failure must not report success.');
    Assert.AreEqual(Ord(shCleanupFailed), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsFalse(ResultInfo.HelperExited,
      'Retained helper must be reported as not exited.');
    Assert.IsTrue(Backend.HelperKillAttempts = 1, 'Helper termination should be attempted.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0, 'MariaDB must not be forced.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestApacheForceTerminatesVerifiedOwnedProcess;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, True);
    Backend.HelperSucceeds;
    Backend.ProcessExitsOnWait := False;
    Backend.ExitOnTerminate := True;
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srApache, Identity, Backend), Backend);
    Assert.IsTrue(ResultInfo.Success, ResultInfo.Detail);
    Assert.AreEqual(Ord(shForced), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 1,
      'Owned Apache process should be force-terminated once.');
    Assert.IsTrue(Backend.PlainTerminateCount = 0,
      'Must not use unverified termination.');
    Assert.IsFalse(Backend.IsProcessAlive(Identity.ProcessId), 'Process should be stopped.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestMariaDbForcedTerminationDeniedWithoutAuthorization;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, True);
    Backend.HelperSucceeds;
    Backend.ProcessExitsOnWait := False;
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srMariaDb, Identity, Backend), Backend);
    Assert.IsFalse(ResultInfo.Success, 'Denied force must not report success.');
    Assert.AreEqual(Ord(shForcedDenied), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0,
      'MariaDB must not be force-terminated without authorization.');
    Assert.IsTrue(Backend.PlainTerminateCount = 0,
      'Must not use unverified termination.');
    Assert.IsTrue(Backend.IsProcessAlive(Identity.ProcessId),
      'Database process must remain running.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestIdentityMismatchNeverTerminates;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, True);
    Backend.Process.CreationTime := 999;
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srApache, Identity, Backend), Backend);
    Assert.IsFalse(ResultInfo.Success, 'Foreign process must not be shut down.');
    Assert.AreEqual(Ord(shIdentityUnverified), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(Backend.HelperStartCount = 0, 'Helper must not run against a foreign process.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0, 'Foreign process must not be terminated.');
    Assert.IsTrue(Backend.IsProcessAlive(Identity.ProcessId), 'Process must remain running.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestIdentityChangedBeforeForceNeverTerminates;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, True);
    Backend.HelperSucceeds;
    Backend.ProcessExitsOnWait := False;
    Backend.IdentityMutatedOnHelper := True;
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srApache, Identity, Backend), Backend);
    Assert.IsFalse(ResultInfo.Success, 'Changed identity must not be force-terminated.');
    Assert.AreEqual(Ord(shForeignProcess), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(Backend.HelperStartCount = 1, 'Initial verify passed and helper ran.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 0,
      'Second verification must block forced termination.');
    Assert.IsTrue(Backend.IsProcessAlive(Identity.ProcessId), 'Process must remain running.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestForcedTerminationFailureReported;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  ResultInfo: TShutdownResult;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeIdentity(4242, 100);
    Backend.SetProcess(Identity, True);
    Backend.HelperSucceeds;
    Backend.ProcessExitsOnWait := False;
    Backend.IgnoreTerminate := True;
    ResultInfo := ExecuteOwnedShutdown(MakeRequest(srApache, Identity, Backend), Backend);
    Assert.IsFalse(ResultInfo.Success, 'Failed force must not report success.');
    Assert.AreEqual(Ord(shForceFailed), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(Backend.TerminateVerifiedCount = 1, 'Forced termination should be attempted.');
    Assert.IsTrue(Backend.PlainTerminateCount = 0, 'Must not use unverified termination.');
    Assert.IsTrue(Backend.IsProcessAlive(Identity.ProcessId), 'Process is still running.');
    Assert.IsTrue(Pos('termination', LowerCase(ResultInfo.Detail)) > 0,
      'Detail should describe the failed termination: ' + ResultInfo.Detail);
  finally
    Backend.Free;
  end;
end;

procedure TBR04ShutdownTests.TestArgumentsKeepDefaultsFileFirstAndNoSecretsInDetail;
var
  Arguments, Redacted, Secret: string;
begin
  Arguments := BuildMariaDbAuthenticatedShutdownArgs('C:\temp\client.cnf', 3307);
  Assert.IsTrue(Pos('--defaults-extra-file="C:\temp\client.cnf"', Arguments) = 1,
    'Protected defaults file must be the first argument: ' + Arguments);
  Assert.IsTrue(Pos('--protocol=tcp', Arguments) > 0, 'Protocol argument missing: ' + Arguments);
  Assert.IsTrue(Pos('--host=127.0.0.1', Arguments) > 0, 'Host argument missing: ' + Arguments);
  Assert.IsTrue(Pos('--port=3307', Arguments) > 0, 'Port argument missing: ' + Arguments);
  Assert.IsTrue(Pos('--user=root', Arguments) > 0,
    'Administrative helper must connect as the root user: ' + Arguments);
  Assert.IsTrue(Pos('shutdown', LowerCase(Arguments)) > 0, 'Shutdown command missing: ' + Arguments);
  Assert.IsTrue(Pos('password', LowerCase(Arguments)) = 0,
    'Password must never appear on the command line: ' + Arguments);

  Secret := 'SuperSecret123';
  Redacted := RedactLifecycleDetail(
    'mysqladmin --defaults-extra-file="C:\temp\client.cnf" --password=' + Secret +
    ' failed for user');
  Assert.IsTrue(Pos(Secret, Redacted) = 0, 'Secret leaked in redacted detail: ' + Redacted);
  Assert.IsTrue(Pos('[redacted]', Redacted) > 0,
    'Redaction marker should be present: ' + Redacted);
  Assert.IsTrue(Pos('client.cnf', Redacted) > 0,
    'Non-secret context should be preserved: ' + Redacted);
end;

procedure TBR04ShutdownTests.TestAuthFailureClassifier;
begin
  Assert.IsTrue(IsMariaDbShutdownAuthFailure(
    'ERROR 1045 (28000): Access denied for user ''root''@''localhost'' (using password: YES)'),
    'Access denied should classify as authentication failure.');
  Assert.IsTrue(IsMariaDbShutdownAuthFailure('mysqladmin: Access denied'),
    'Access denied should classify as authentication failure.');
  Assert.IsTrue(IsMariaDbShutdownAuthFailure('using password: yes'),
    'Password authentication failure should classify.');
  Assert.IsTrue(IsMariaDbShutdownAuthFailure('caching_sha2_password authentication plugin failed'),
    'Authentication plugin failure should classify.');
  Assert.IsFalse(IsMariaDbShutdownAuthFailure(''),
    'Empty output is not an authentication failure.');
  Assert.IsFalse(IsMariaDbShutdownAuthFailure(
    'ERROR 2003 (HY000): Can''t connect to MySQL server on ''127.0.0.1'''),
    'Connection failure is not an authentication failure.');
end;

procedure TBR04ShutdownTests.TestApacheRequestAllowsForceMariaDbDoesNot;
var
  Identity: TProcessIdentity;
  ApacheRequest, MariaDbRequest: TShutdownRequest;
begin
  Identity := MakeIdentity(4242, 100);
  ApacheRequest := DefaultShutdownRequest(srApache, Identity);
  MariaDbRequest := DefaultShutdownRequest(srMariaDb, Identity);
  Assert.IsTrue(ApacheRequest.AllowForcedTermination,
    'Apache policy may force-terminate a verified owned process.');
  Assert.IsFalse(MariaDbRequest.AllowForcedTermination,
    'MariaDB must never be force-terminated by the default policy.');
end;

procedure TBR04ShutdownTests.TestCredentialFileDeletedAfterHelperExit;
var
  Dir, FileName: string;
  ResultInfo: TShutdownResult;
begin
  Dir := BR04TempDirectory('cred');
  try
    FileName := TPath.Combine(Dir, 'mariadb-auth-clean.cnf');
    TFile.WriteAllText(FileName, '[client]' + sLineBreak + 'password="secret"', TEncoding.ASCII);
    ResultInfo.Success := True;
    ResultInfo.Outcome := shGraceful;
    ResultInfo.Detail := '';
    ResultInfo.HelperExited := True;
    FinalizeOwnedShutdownCredentialFile(FileName, True, ResultInfo);
    Assert.IsTrue(ResultInfo.Success, ResultInfo.Detail);
    Assert.IsFalse(FileExists(FileName),
      'Credential file must be removed after the helper exits.');

    FinalizeOwnedShutdownCredentialFile('', False, ResultInfo);
    Assert.IsTrue(ResultInfo.Success, 'Empty credential file name must be a no-op.');
  finally
    BR04RemoveTempDirectory(Dir);
  end;
end;

procedure TBR04ShutdownTests.TestCredentialFileRetainedWhileHelperActiveThenRemovedOnLateExit;
var
  Dir, FileName: string;
  ResultInfo: TShutdownResult;
begin
  Dir := BR04TempDirectory('cred');
  try
    FileName := TPath.Combine(Dir, 'mariadb-auth-retained.cnf');
    TFile.WriteAllText(FileName, '[client]' + sLineBreak + 'password="secret"', TEncoding.ASCII);
    ResultInfo.Success := True;
    ResultInfo.Outcome := shGraceful;
    ResultInfo.Detail := '';
    ResultInfo.HelperExited := False;
    FinalizeOwnedShutdownCredentialFile(FileName, False, ResultInfo);
    Assert.IsFalse(ResultInfo.Success, 'Retained credential file must be reported.');
    Assert.AreEqual(Ord(shCleanupFailed), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
    Assert.IsTrue(FileExists(FileName),
      'Credential file must be retained while the administrative helper is active.');
    Assert.IsTrue(Pos('retained until the administrative helper exits', ResultInfo.Detail) > 0,
      'Detail should explain the retention: ' + ResultInfo.Detail);
    Assert.IsTrue(Pos(FileName, ResultInfo.Detail) > 0,
      'Retained file path must be reported for recovery: ' + ResultInfo.Detail);
    Assert.IsTrue(Pos('secret', LowerCase(ResultInfo.Detail)) = 0,
      'Credential contents must never appear in diagnostics: ' + ResultInfo.Detail);

    ResultInfo.Success := True;
    ResultInfo.Outcome := shGraceful;
    ResultInfo.Detail := '';
    FinalizeOwnedShutdownCredentialFile(FileName, True, ResultInfo);
    Assert.IsTrue(ResultInfo.Success, ResultInfo.Detail);
    Assert.IsFalse(FileExists(FileName),
      'Late helper completion must remove the retained credential file.');
  finally
    BR04RemoveTempDirectory(Dir);
  end;
end;

procedure TBR04ShutdownTests.TestCredentialCleanupFailureIsObservable;
var
  Dir, FileName: string;
  ResultInfo: TShutdownResult;
  BlockingHandle: THandle;
begin
  Dir := BR04TempDirectory('cred');
  try
    FileName := TPath.Combine(Dir, 'mariadb-auth-locked.cnf');
    TFile.WriteAllText(FileName, '[client]' + sLineBreak + 'password="secret"', TEncoding.ASCII);
    BlockingHandle := CreateFile(PChar(FileName), GENERIC_READ, FILE_SHARE_READ, nil,
      OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
    Assert.IsTrue(BlockingHandle <> INVALID_HANDLE_VALUE,
      'Test could not open the credential file for locking.');
    try
      ResultInfo.Success := True;
      ResultInfo.Outcome := shGraceful;
      ResultInfo.Detail := '';
      ResultInfo.HelperExited := True;
      FinalizeOwnedShutdownCredentialFile(FileName, True, ResultInfo);
      Assert.IsFalse(ResultInfo.Success, 'Failed removal must be reported.');
      Assert.AreEqual(Ord(shCleanupFailed), Ord(ResultInfo.Outcome), 'Outcome mismatch.');
      Assert.IsTrue(Pos('could not be removed', ResultInfo.Detail) > 0,
        'Detail should explain the cleanup failure: ' + ResultInfo.Detail);
      Assert.IsTrue(FileExists(FileName), 'Locked credential file is still present.');
      Assert.IsTrue(Pos('secret', LowerCase(ResultInfo.Detail)) = 0,
        'Credential contents must never appear in diagnostics: ' + ResultInfo.Detail);
    finally
      CloseHandle(BlockingHandle);
    end;

    ResultInfo.Success := True;
    ResultInfo.Outcome := shGraceful;
    ResultInfo.Detail := '';
    FinalizeOwnedShutdownCredentialFile(FileName, True, ResultInfo);
    Assert.IsTrue(ResultInfo.Success, ResultInfo.Detail);
    Assert.IsFalse(FileExists(FileName),
      'Credential file should be removed once the lock is released.');
  finally
    BR04RemoveTempDirectory(Dir);
  end;
end;

procedure TBR04ShutdownTests.TestFailureDetailPreservesOriginalOutcomeAndCleanupError;
var
  Dir, FileName: string;
  ResultInfo: TShutdownResult;
begin
  Dir := BR04TempDirectory('cred');
  try
    FileName := TPath.Combine(Dir, 'mariadb-auth-failed.cnf');
    TFile.WriteAllText(FileName, '[client]' + sLineBreak + 'password="secret"', TEncoding.ASCII);
    ResultInfo.Success := False;
    ResultInfo.Outcome := shAuthFailed;
    ResultInfo.Detail := 'ERROR 1045: Access denied';
    ResultInfo.HelperExited := False;
    FinalizeOwnedShutdownCredentialFile(FileName, False, ResultInfo);
    Assert.AreEqual(Ord(shAuthFailed), Ord(ResultInfo.Outcome),
      'Original failure outcome must be preserved.');
    Assert.IsTrue(Pos('Access denied', ResultInfo.Detail) > 0,
      'Original detail must be preserved: ' + ResultInfo.Detail);
    Assert.IsTrue(Pos('retained until the administrative helper exits', ResultInfo.Detail) > 0,
      'Cleanup error must be appended: ' + ResultInfo.Detail);
    Assert.IsTrue(FileExists(FileName), 'Credential file must remain while helper is active.');
  finally
    BR04RemoveTempDirectory(Dir);
  end;
end;

{ TBR04ReadinessTests }

procedure TBR04ReadinessTests.TestHttpReadinessRequiresOwnedPort;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  Options: TReadinessOptions;
  Outcome: TReadinessOutcome;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeTestIdentity(5100, 100, srApache);
    Backend.SetProcess(Identity, True);
    Backend.Ports.Add(8080, 5100);
    Backend.HttpOutcome := hpValidResponse;
    Options := DefaultReadinessOptions([8080]);
    Options.HttpPort := 8080;
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsTrue(Outcome.Ready, Outcome.Reason);
    Assert.IsTrue(Outcome.IdentityVerified, 'Identity should verify.');
    Assert.IsTrue(Outcome.PortsOwned, 'Ports should be owned.');

    Backend.HttpOutcome := hpInvalidResponse;
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsFalse(Outcome.Ready, 'Invalid HTTP response must not be ready.');
    Assert.IsTrue(Pos('invalid HTTP response', Outcome.Reason) > 0, Outcome.Reason);

    Backend.HttpOutcome := hpNoResponse;
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsFalse(Outcome.Ready, 'Missing HTTP response must not be ready.');
    Assert.IsTrue(Pos('did not respond', Outcome.Reason) > 0, Outcome.Reason);
  finally
    Backend.Free;
  end;
end;

procedure TBR04ReadinessTests.TestForeignListenerRejected;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  Outcome: TReadinessOutcome;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeTestIdentity(5100, 100, srApache);
    Backend.SetProcess(Identity, True);
    Backend.Ports.Add(8080, 9999);
    Outcome := EvaluateReadiness(Identity, [8080], Backend);
    Assert.IsFalse(Outcome.Ready, 'Foreign listener must not be ready.');
    Assert.IsFalse(Outcome.PortsOwned, 'Foreign listener must not be treated as owned.');
    Assert.IsTrue(Pos('owned by another process', Outcome.Reason) > 0, Outcome.Reason);

    Backend.Ports.AddOrSetValue(8080, 0);
    Outcome := EvaluateReadiness(Identity, [8080], Backend);
    Assert.IsFalse(Outcome.Ready, 'Unverified listener ownership must not be ready.');
    Assert.IsFalse(Outcome.PortsOwned, 'Unknown owner must not be treated as owned.');
    Assert.IsTrue(Pos('ownership could not be verified', Outcome.Reason) > 0, Outcome.Reason);
  finally
    Backend.Free;
  end;
end;

procedure TBR04ReadinessTests.TestHttpsReadinessVerified;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  Options: TReadinessOptions;
  Outcome: TReadinessOutcome;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeTestIdentity(5100, 100, srApache);
    Backend.SetProcess(Identity, True);
    Backend.Ports.Add(8443, 5100);
    Backend.HttpOutcome := hpValidResponse;
    Options := DefaultReadinessOptions([8443]);
    Options.HttpsPort := 8443;
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsTrue(Outcome.Ready, Outcome.Reason);

    Backend.HttpOutcome := hpInvalidResponse;
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsFalse(Outcome.Ready, 'Invalid HTTPS response must not be ready.');
    Assert.IsTrue(Pos('invalid HTTP response', Outcome.Reason) > 0, Outcome.Reason);

    Backend.HttpOutcome := hpNoResponse;
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsFalse(Outcome.Ready, 'Missing HTTPS response must not be ready.');
    Assert.IsTrue(Pos('did not respond', Outcome.Reason) > 0, Outcome.Reason);
  finally
    Backend.Free;
  end;
end;

procedure TBR04ReadinessTests.TestDatabaseProtocolReadiness;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  Options: TReadinessOptions;
  Outcome: TReadinessOutcome;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeTestIdentity(5100, 100, srMariaDb);
    Backend.SetProcess(Identity, True);
    Backend.Ports.Add(3307, 5100);
    Options := DefaultReadinessOptions([3307]);
    Options.DatabasePort := 3307;

    Backend.DbOutcome := dbProbeReady;
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsTrue(Outcome.Ready, Outcome.Reason);

    Backend.DbOutcome := dbProbeUnavailable;
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsFalse(Outcome.Ready, 'Unreachable database must not be ready.');
    Assert.IsTrue(Pos('not reachable', Outcome.Reason) > 0, Outcome.Reason);

    Backend.DbOutcome := dbProbeInvalidProtocol;
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsFalse(Outcome.Ready, 'Invalid handshake must not be ready.');
    Assert.IsTrue(Pos('database handshake', Outcome.Reason) > 0, Outcome.Reason);

    Backend.DbOutcome := dbProbeAuthFailure;
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsFalse(Outcome.Ready, 'Authentication-specific failure must not be ready.');
    Assert.IsTrue(Pos('authentication failure', Outcome.Reason) > 0, Outcome.Reason);
  finally
    Backend.Free;
  end;
end;

procedure TBR04ReadinessTests.TestReadinessWaitStopsOnProcessDeath;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  Options: TReadinessOptions;
  Outcome: TReadinessOutcome;
  SleepCount: Integer;
  SleepProc: TWaitSleeper;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeTestIdentity(5100, 100, srApache);
    Backend.SetProcess(Identity, True);
    Options := DefaultReadinessOptions([8080]);
    SleepCount := 0;
    SleepProc := procedure(const Milliseconds: Integer)
    begin
      Inc(SleepCount);
      Backend.ProcessAlive := False;
    end;
    Outcome := WaitForReadinessEx(Identity, Options, 5000, 10, Backend, SleepProc);
    Assert.IsFalse(Outcome.Ready, 'Dead process must not become ready.');
    Assert.IsTrue(SleepCount = 1, Format('Wait should stop after process death, slept %d times.',
      [SleepCount]));
    Assert.IsTrue(Pos('exited before becoming ready', Outcome.Reason) > 0,
      'Reason should report process exit: ' + Outcome.Reason);
  finally
    Backend.Free;
  end;
end;

procedure TBR04ReadinessTests.TestReadinessWaitIsBounded;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  Options: TReadinessOptions;
  Outcome: TReadinessOutcome;
  StartTick, Elapsed: UInt64;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeTestIdentity(5100, 100, srApache);
    Backend.SetProcess(Identity, True);
    Options := DefaultReadinessOptions([8080]);
    StartTick := GetTickCount64;
    Outcome := WaitForReadinessEx(Identity, Options, 25, 5, Backend);
    Elapsed := GetTickCount64 - StartTick;
    Assert.IsFalse(Outcome.Ready, 'Non-listening service must not become ready.');
    Assert.IsTrue(Elapsed < 5000, Format('Readiness wait exceeded bound: %d ms', [Elapsed]));
    Assert.IsTrue(Pos('not listening yet', Outcome.Reason) > 0, Outcome.Reason);

    Outcome := WaitForReadinessEx(Identity, Options, 0, 5, Backend);
    Assert.IsFalse(Outcome.Ready, 'Zero timeout must not report ready.');
  finally
    Backend.Free;
  end;
end;

procedure TBR04ReadinessTests.TestReadinessWaitHonorsCancellation;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  Options: TReadinessOptions;
  Outcome: TReadinessOutcome;
  SleepCount: Integer;
  Cancelled: Boolean;
  SleepProc: TWaitSleeper;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeTestIdentity(5100, 100, srApache);
    Backend.SetProcess(Identity, True);
    Options := DefaultReadinessOptions([8080]);
    SleepCount := 0;
    Cancelled := False;
    SleepProc := procedure(const Milliseconds: Integer)
    begin
      Inc(SleepCount);
      Cancelled := True;
    end;
    Outcome := WaitForReadinessEx(Identity, Options, 5000, 10, Backend, SleepProc,
      function: Boolean
      begin
        Result := Cancelled;
      end);
    Assert.IsFalse(Outcome.Ready, 'Cancelled wait must not report ready.');
    Assert.IsTrue(SleepCount = 1, Format('Cancellation should stop the wait, slept %d times.',
      [SleepCount]));
    Assert.IsTrue(Pos('cancelled', LowerCase(Outcome.Reason)) > 0,
      'Reason should report cancellation: ' + Outcome.Reason);
  finally
    Backend.Free;
  end;
end;

procedure TBR04ReadinessTests.TestTcpListenerAloneDoesNotEstablishReadiness;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  Options: TReadinessOptions;
  Outcome: TReadinessOutcome;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeTestIdentity(5100, 100, srApache);
    Backend.SetProcess(Identity, True);
    Backend.Ports.Add(8080, 5100);
    Backend.HttpOutcome := hpNoResponse;
    Options := DefaultReadinessOptions([8080]);
    Options.HttpPort := 8080;
    Assert.IsTrue(Backend.IsPortListening(8080), 'Fake TCP listener is accepting connections.');
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsFalse(Outcome.Ready,
      'A listening TCP port alone must not establish HTTP readiness.');
    Assert.IsTrue(Pos('did not respond', Outcome.Reason) > 0, Outcome.Reason);

    Identity := MakeTestIdentity(5100, 100, srMariaDb);
    Backend.SetProcess(Identity, True);
    Backend.Ports.Clear;
    Backend.Ports.Add(3307, 5100);
    Backend.DbOutcome := dbProbeInvalidProtocol;
    Options := DefaultReadinessOptions([3307]);
    Options.DatabasePort := 3307;
    Assert.IsTrue(Backend.IsPortListening(3307), 'Fake database TCP listener is accepting connections.');
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsFalse(Outcome.Ready,
      'A listening TCP port alone must not establish database readiness.');
    Assert.IsTrue(Pos('database handshake', Outcome.Reason) > 0, Outcome.Reason);
  finally
    Backend.Free;
  end;
end;

procedure TBR04ReadinessTests.TestHttpsRejectionBlocksOnlyWhenHttpsConfigured;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  Options: TReadinessOptions;
  Outcome: TReadinessOutcome;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeTestIdentity(5100, 100, srApache);
    Backend.SetProcess(Identity, True);
    Backend.Ports.Add(8080, 5100);
    Backend.Ports.Add(8443, 5100);
    Backend.HttpOutcome := hpValidResponse;
    Backend.HttpsRejects := True;
    Options := DefaultReadinessOptions([8080, 8443]);
    Options.HttpPort := 8080;
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsTrue(Outcome.Ready,
      'HTTP readiness must not depend on HTTPS when HTTPS is not configured: ' + Outcome.Reason);
    Options.HttpsPort := 8443;
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsFalse(Outcome.Ready, 'Configured HTTPS endpoint must respond.');
    Assert.IsTrue(Pos('HTTPS endpoint on port 8443 did not respond', Outcome.Reason) > 0,
      Outcome.Reason);
  finally
    Backend.Free;
  end;
end;

procedure TBR04ReadinessTests.TestReadinessRejectsChangedProcessIdentity;
var
  Backend: TBR04FakeBackend;
  Expected: TProcessIdentity;
  Options: TReadinessOptions;
  Outcome: TReadinessOutcome;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Expected := MakeTestIdentity(5100, 100, srApache);
    Backend.SetProcess(MakeTestIdentity(5100, 200, srApache), True);
    Backend.Ports.Add(8080, 5100);
    Options := DefaultReadinessOptions([8080]);
    Options.HttpPort := 8080;
    Outcome := EvaluateReadinessEx(Expected, Options, Backend);
    Assert.IsFalse(Outcome.Ready, 'Changed process identity must not be ready.');
    Assert.IsTrue(Pos('identity could not be verified', Outcome.Reason) > 0, Outcome.Reason);
  finally
    Backend.Free;
  end;
end;

procedure TBR04ReadinessTests.TestAliveProcessWithoutListenerNotReady;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  Options: TReadinessOptions;
  Outcome: TReadinessOutcome;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeTestIdentity(5100, 100, srMariaDb);
    Backend.SetProcess(Identity, True);
    Options := DefaultReadinessOptions([3307]);
    Options.DatabasePort := 3307;
    Outcome := EvaluateReadinessEx(Identity, Options, Backend);
    Assert.IsFalse(Outcome.Ready, 'Alive process without listeners must not be ready.');
    Assert.IsTrue(Pos('not listening yet', Outcome.Reason) > 0, Outcome.Reason);
  finally
    Backend.Free;
  end;
end;

procedure TBR04ReadinessTests.TestLegacyWaitStopsOnProcessDeath;
var
  Backend: TBR04FakeBackend;
  Identity: TProcessIdentity;
  Outcome: TReadinessOutcome;
  StartTick, Elapsed: UInt64;
  SleepCount: Integer;
  SleepProc: TWaitSleeper;
begin
  Backend := TBR04FakeBackend.Create;
  try
    Identity := MakeTestIdentity(5100, 100, srApache);
    Backend.SetProcess(Identity, False);
    SleepCount := 0;
    SleepProc := procedure(const Milliseconds: Integer)
    begin
      Inc(SleepCount);
    end;
    StartTick := GetTickCount64;
    Outcome := WaitForReadiness(Identity, [8080], 4000, 50, Backend, SleepProc);
    Elapsed := GetTickCount64 - StartTick;
    Assert.IsFalse(Outcome.Ready, 'Dead process must not become ready.');
    Assert.IsTrue(SleepCount = 0,
      Format('Legacy wait should exit before sleeping, slept %d times.', [SleepCount]));
    Assert.IsTrue(Elapsed < 2000,
      Format('Legacy wait should exit promptly, took %d ms.', [Elapsed]));
    Assert.IsTrue(Pos('exited before becoming ready', Outcome.Reason) > 0, Outcome.Reason);
  finally
    Backend.Free;
  end;
end;

{ TBR04GateTests }

procedure TBR04GateTests.TestOverlappingOperationsRejected;
var
  Gate: TServiceOperationGate;
begin
  Gate := TServiceOperationGate.Create;
  try
    Assert.IsFalse(Gate.IsBusy, 'New gate should be idle.');
    Assert.IsTrue(Gate.TryEnterService(srApache), 'First operation should enter.');
    Assert.IsTrue(Gate.IsBusy, 'Gate should be busy.');
    Assert.IsFalse(Gate.TryEnterService(srApache), 'Overlapping Apache operation rejected.');
    Assert.IsFalse(Gate.TryEnterService(srMariaDb), 'Overlapping MariaDB operation rejected.');
    Gate.LeaveService(srApache);
    Assert.IsFalse(Gate.IsBusy, 'Gate should be idle after release.');
    Assert.IsTrue(Gate.TryEnterService(srMariaDb), 'Next operation should enter.');
    Gate.LeaveService(srMariaDb);
    Assert.IsFalse(Gate.IsBusy, 'Gate should be idle after release.');
  finally
    Gate.Free;
  end;
end;

procedure TBR04GateTests.TestWrongRoleCannotReleaseGate;
var
  Gate: TServiceOperationGate;
begin
  Gate := TServiceOperationGate.Create;
  try
    Assert.IsTrue(Gate.TryEnterService(srMariaDb), 'MariaDB operation should enter.');
    Gate.LeaveService(srApache);
    Assert.IsTrue(Gate.IsBusy, 'Wrong role must not release the gate.');
    Assert.IsFalse(Gate.TryEnterService(srApache), 'Gate should still block overlap.');
    Gate.LeaveService(srMariaDb);
    Assert.IsFalse(Gate.IsBusy, 'Owning role should release the gate.');
  finally
    Gate.Free;
  end;
end;

procedure TBR04GateTests.TestExceptionSafeReleaseAllowsNextOperation;
var
  Gate: TServiceOperationGate;
begin
  Gate := TServiceOperationGate.Create;
  try
    try
      Assert.IsTrue(Gate.TryEnterService(srApache), 'Operation should enter.');
      raise Exception.Create('simulated operation failure');
    finally
      Gate.LeaveService(srApache);
    end;
  except
    on E: Exception do
      Assert.AreEqual('simulated operation failure', E.Message, 'Unexpected exception.');
  end;
  Assert.IsFalse(Gate.IsBusy, 'Exception must not leave the gate stuck.');
  Assert.IsTrue(Gate.TryEnterService(srMariaDb), 'Next operation should enter after failure.');
  Gate.LeaveService(srMariaDb);
  Gate.Free;
end;

procedure TBR04GateTests.TestLifecycleStateTransitions;
var
  Next: TServiceLifecycleState;
  Parsed: TServiceLifecycleState;
begin
  Assert.IsTrue(NextLifecycleState(lsStopped, leStart, Next), 'Stopped + start.');
  Assert.AreEqual(Ord(lsStarting), Ord(Next), 'Expected starting.');
  Assert.IsTrue(NextLifecycleState(lsStarting, leStartSucceeded, Next), 'Starting + success.');
  Assert.AreEqual(Ord(lsReady), Ord(Next), 'Expected ready.');
  Assert.IsTrue(NextLifecycleState(lsStarting, leStartFailed, Next), 'Starting + failure.');
  Assert.AreEqual(Ord(lsFailed), Ord(Next), 'Expected failed.');
  Assert.IsTrue(NextLifecycleState(lsReady, leStart, Next), 'Ready + duplicate start.');
  Assert.AreEqual(Ord(lsReady), Ord(Next), 'Duplicate start should stay ready.');
  Assert.IsTrue(NextLifecycleState(lsReady, leStop, Next), 'Ready + stop.');
  Assert.AreEqual(Ord(lsStopping), Ord(Next), 'Expected stopping.');
  Assert.IsTrue(NextLifecycleState(lsStopping, leStopSucceeded, Next), 'Stopping + success.');
  Assert.AreEqual(Ord(lsStopped), Ord(Next), 'Expected stopped.');
  Assert.IsTrue(NextLifecycleState(lsStopping, leStopFailed, Next), 'Stopping + failure.');
  Assert.AreEqual(Ord(lsFailed), Ord(Next), 'Expected failed.');
  Assert.IsTrue(NextLifecycleState(lsStopped, leStop, Next), 'Stopped + duplicate stop.');
  Assert.AreEqual(Ord(lsStopped), Ord(Next), 'Duplicate stop should stay stopped.');
  Assert.IsTrue(NextLifecycleState(lsFailed, leStart, Next), 'Failed + restart.');
  Assert.AreEqual(Ord(lsStarting), Ord(Next), 'Expected starting.');
  Assert.IsTrue(NextLifecycleState(lsFailed, leStop, Next), 'Failed + stop.');
  Assert.AreEqual(Ord(lsStopping), Ord(Next), 'Expected stopping.');
  Assert.IsFalse(NextLifecycleState(lsStopped, leStartSucceeded, Next),
    'Stopped + start success is invalid.');
  Assert.IsFalse(NextLifecycleState(lsReady, leStartFailed, Next),
    'Ready + start failure is invalid.');
  Assert.IsFalse(NextLifecycleState(lsStarting, leStopSucceeded, Next),
    'Starting + stop success is invalid.');

  Assert.IsTrue(TryParseLifecycleState('READY', Parsed), 'State parse should be case-insensitive.');
  Assert.AreEqual(Ord(lsReady), Ord(Parsed), 'Parsed state mismatch.');
  Assert.IsFalse(TryParseLifecycleState('unknown', Parsed), 'Unknown state must be rejected.');
  Assert.AreEqual('ready', LifecycleStateToText(lsReady), 'State text mismatch.');
end;

initialization
  TDUnitX.RegisterTestFixture(TMariaDbAuthTests);
  TDUnitX.RegisterTestFixture(TBR04IdentityTests);
  TDUnitX.RegisterTestFixture(TBR04ShutdownTests);
  TDUnitX.RegisterTestFixture(TBR04ReadinessTests);
  TDUnitX.RegisterTestFixture(TBR04GateTests);

end.
