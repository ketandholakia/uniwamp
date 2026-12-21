unit Test.UniWamp.ServiceReadiness;

interface

uses
  System.SysUtils,
  Winapi.Windows,
  DUnitX.TestFramework,
  Core.UniWamp.ServiceLifecycle,
  Test.UniWamp.BR04Support;

type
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

implementation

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

initialization
  TDUnitX.RegisterTestFixture(TBR04ReadinessTests);

end.
