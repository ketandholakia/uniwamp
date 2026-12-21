unit Test.UniWamp.ServiceOwnership;

interface

uses
  System.SysUtils,
  System.IOUtils,
  Winapi.Windows,
  DUnitX.TestFramework,
  Core.UniWamp.ServiceLifecycle,
  Core.UniWamp.ServiceSupervisor,
  UniWamp.TestIsolation,
  Test.UniWamp.BR04Support;

type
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

implementation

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

initialization
  TDUnitX.RegisterTestFixture(TBR04IdentityTests);

end.
