program UniWampTests;

{$APPTYPE CONSOLE}

{ BR01 hardened test runner.

  Exit status contract:
    0  all executed tests passed (or zero tests were allowed explicitly)
    1  at least one test failed or errored, the runner was not configured
       correctly, or cleanup of the isolation fixture failed
    2  the runner raised an exception (initialization, discovery or execution)
    3  no tests were executed and --allow-zero-tests was not passed

  The process starts in the failure state and is only set to 0 after a run that
  executed tests and passed every one of them.

  Self-test switches (each clears the product fixture registry and runs exactly
  one self-test fixture; used by tests/verify-br01-native.ps1):
    --self-test-failed-assertion   intentional failed assertion (T14)
    --self-test-test-exception     exception raised inside a test
    --self-test-runner-exception   exception during fixture initialization (T15)
    --self-test-zero-tests         fixture with no tests (T16 zero-test guard)
    --allow-zero-tests             permit a zero-test run without failing }

uses
  System.IOUtils,
  System.SysUtils,
  DUnitX.Loggers.Console,
  DUnitX.TestFramework,
  UniWamp.TestIsolation in 'UniWamp.TestIsolation.pas',
  Test.UniWamp.ProcessManager in 'Test.UniWamp.ProcessManager.pas',
  Test.UniWamp.ConfigGenerator in 'Test.UniWamp.ConfigGenerator.pas',
  Test.UniWamp.Security in 'Test.UniWamp.Security.pas',
  Test.UniWamp.PackageManager in 'Test.UniWamp.PackageManager.pas',
  Test.UniWamp.VHostManager in 'Test.UniWamp.VHostManager.pas',
  Test.UniWamp.PhpVersionChange in 'Test.UniWamp.PhpVersionChange.pas',
  Test.UniWamp.DatabaseBackupService in 'Test.UniWamp.DatabaseBackupService.pas',
  Test.UniWamp.Secrets in 'Test.UniWamp.Secrets.pas',
  Test.UniWamp.MariaDbAuth in 'Test.UniWamp.MariaDbAuth.pas',
  Test.UniWamp.FreeFileSyncBatchWriter in 'Test.UniWamp.FreeFileSyncBatchWriter.pas',
  Test.UniWamp.BR04Support in 'Test.UniWamp.BR04Support.pas',
  Test.UniWamp.ServiceOwnership in 'Test.UniWamp.ServiceOwnership.pas',
  Test.UniWamp.ServiceLifecycle in 'Test.UniWamp.ServiceLifecycle.pas',
  Test.UniWamp.ServiceReadiness in 'Test.UniWamp.ServiceReadiness.pas',
  Test.UniWamp.ScriptEngine in 'Test.UniWamp.ScriptEngine.pas',
  Test.UniWamp.Diagnostics in 'Test.UniWamp.Diagnostics.pas';

const
  ExitPassed = 0;
  ExitTestFailure = 1;
  ExitRunnerException = 2;
  ExitNoTests = 3;

  SwitchFailedAssertion = '--self-test-failed-assertion';
  SwitchTestException = '--self-test-test-exception';
  SwitchRunnerException = '--self-test-runner-exception';
  SwitchZeroTests = '--self-test-zero-tests';
  SwitchAllowZeroTests = '--allow-zero-tests';

type
  { BR01 runner self-tests. These fixtures are deliberately NOT registered at
    unit initialization: RegisterSelfTestFixture clears the fixture registry and
    registers exactly one of them only when a self-test switch is passed, so
    the normal suite never contains a failing or throwing fixture. }
  TUniWampSelfTestFailedAssertion = class
  public
    [Test]
    procedure IntentionalFailedAssertion;
  end;

  TUniWampSelfTestRaisedTestException = class
  public
    [Test]
    procedure IntentionalUnexpectedException;
  end;

  TUniWampSelfTestInitializationFailure = class
  public
    constructor Create;
    [Test]
    procedure NeverReached;
  end;

  TUniWampSelfTestEmptyFixture = class
  end;

procedure TUniWampSelfTestFailedAssertion.IntentionalFailedAssertion;
begin
  Assert.IsTrue(False, 'BR01-T14 intentional failed assertion');
end;

procedure TUniWampSelfTestRaisedTestException.IntentionalUnexpectedException;
begin
  raise Exception.Create('BR01-T15 intentional test-level exception');
end;

constructor TUniWampSelfTestInitializationFailure.Create;
begin
  inherited Create;
  raise Exception.Create('BR01-T15 injected runner initialization exception');
end;

procedure TUniWampSelfTestInitializationFailure.NeverReached;
begin
  Assert.IsTrue(True, 'This test must never run; fixture initialization raises first');
end;

function HasSwitch(const Switch: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if SameText(ParamStr(I), Switch) then
      Exit(True);
end;

function IsSelfTestRun: Boolean;
begin
  Result := HasSwitch(SwitchFailedAssertion) or HasSwitch(SwitchTestException) or
    HasSwitch(SwitchRunnerException) or HasSwitch(SwitchZeroTests);
end;

procedure RegisterSelfTestFixture;
begin
  TDUnitX.RegisteredFixtures.Clear;
  if HasSwitch(SwitchFailedAssertion) then
    TDUnitX.RegisterTestFixture(TUniWampSelfTestFailedAssertion)
  else if HasSwitch(SwitchTestException) then
    TDUnitX.RegisterTestFixture(TUniWampSelfTestRaisedTestException)
  else if HasSwitch(SwitchRunnerException) then
    TDUnitX.RegisterTestFixture(TUniWampSelfTestInitializationFailure)
  else if HasSwitch(SwitchZeroTests) then
    TDUnitX.RegisterTestFixture(TUniWampSelfTestEmptyFixture);
end;

var
  Runner: ITestRunner;
  Results: IRunResults;
  Logger: ITestLogger;
  Isolation: TTestIsolation;
  BaseDir: string;
  CleanupFailed: Boolean;
begin
  System.ExitCode := ExitTestFailure;
  Isolation := nil;
  try
    if IsSelfTestRun then
      RegisterSelfTestFixture
    else
    begin
      TDUnitX.CheckCommandLine;
      BaseDir := TPath.Combine(TPath.GetTempPath, 'uw');
      Isolation := TTestIsolation.Create('DU', BaseDir);
      Isolation.ApplyTempOverride;
      Isolation.ApplyLocalAppDataOverride;
      Isolation.ApplyHostsOverride(
        Isolation.CreateHostsFile('127.0.0.1 localhost' + sLineBreak));
    end;

    Runner := TDUnitX.CreateRunner;
    Logger := TDUnitXConsoleLogger.Create(True);
    Runner.AddLogger(Logger);

    Results := Runner.Execute;

    if Results = nil then
    begin
      Writeln('Runner error: test run returned no results.');
      System.ExitCode := ExitRunnerException;
    end
    else if Results.TestCount = 0 then
    begin
      if HasSwitch(SwitchAllowZeroTests) then
      begin
        Writeln('No tests were executed; allowed by ' + SwitchAllowZeroTests + '.');
        System.ExitCode := ExitPassed;
      end
      else
      begin
        Writeln('Runner error: no tests were executed; unexpected zero-test runs are failures ',
          '(pass ' + SwitchAllowZeroTests + ' to allow an empty run).');
        System.ExitCode := ExitNoTests;
      end;
    end
    else if Results.AllPassed then
    begin
      Writeln(Format('Tests passed: %d executed, %d passed.', [Results.TestCount, Results.PassCount]));
      System.ExitCode := ExitPassed;
    end
    else
    begin
      Writeln(Format('Tests failed: %d executed, %d failed, %d errors.',
        [Results.TestCount, Results.FailureCount, Results.ErrorCount]));
      System.ExitCode := ExitTestFailure;
    end;
  except
    on E: Exception do
    begin
      Writeln('Runner error: ' + E.ClassName + ': ' + E.Message);
      System.ExitCode := ExitRunnerException;
    end;
  end;

  CleanupFailed := False;
  if Isolation <> nil then
  begin
    try
      Isolation.Cleanup;
    except
      on E: Exception do
      begin
        Writeln('Isolation cleanup error: ' + E.ClassName + ': ' + E.Message);
        CleanupFailed := True;
      end;
    end;
    FreeAndNil(Isolation);
  end;
  if CleanupFailed and (System.ExitCode = ExitPassed) then
    System.ExitCode := ExitTestFailure;
end.
