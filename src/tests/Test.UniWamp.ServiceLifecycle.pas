unit Test.UniWamp.ServiceLifecycle;

interface

uses
  System.SysUtils,
  System.IOUtils,
  Winapi.Windows,
  DUnitX.TestFramework,
  Core.UniWamp.ServiceLifecycle,
  Test.UniWamp.BR04Support;

type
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
  TBR04GateTests = class
  public
    [Test] procedure TestOverlappingOperationsRejected;
    [Test] procedure TestWrongRoleCannotReleaseGate;
    [Test] procedure TestExceptionSafeReleaseAllowsNextOperation;
    [Test] procedure TestLifecycleStateTransitions;
  end;

  [TestFixture]
  TProcessBackendFileExistsTests = class
  public
    [Test] procedure TestReportsExistingAndMissingFiles;
  end;

implementation

uses
  Core.UniWamp.MariaDbAuth;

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

procedure TProcessBackendFileExistsTests.TestReportsExistingAndMissingFiles;
var
  Backend: IProcessBackend;
  FileName: string;
begin
  // Regression: the default backend once called itself and overflowed the stack.
  FileName := TPath.Combine(TPath.GetTempPath,
    'uniwamp_fileexists_' + IntToStr(GetTickCount) + '.tmp');
  TFile.WriteAllText(FileName, 'x');
  try
    Backend := CreateDefaultProcessBackend;
    Assert.IsTrue(Backend.FileExists(FileName), 'Existing file must be reported.');
    Assert.IsFalse(Backend.FileExists(FileName + '.missing'), 'Missing file must not be reported.');
  finally
    TFile.Delete(FileName);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TBR04ShutdownTests);
  TDUnitX.RegisterTestFixture(TBR04GateTests);
  TDUnitX.RegisterTestFixture(TProcessBackendFileExistsTests);

end.
