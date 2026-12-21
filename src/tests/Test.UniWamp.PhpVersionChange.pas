unit Test.UniWamp.PhpVersionChange;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TPhpVersionChangeTests = class
  public
    [Test]
    procedure TestCommitPhpVersionChangeKeepsNewVersionWhenRestartSucceeds;
    [Test]
    procedure TestCommitPhpVersionChangeRollsBackWhenRestartFails;
  end;

  [TestFixture]
  TBR05PhpSwitchTests = class
  public
    [Test] procedure BR05_T01_SuccessfulSwitchCommits;
    [Test] procedure BR05_T02_FailureBeforeCommitRollsBack;
    [Test] procedure BR05_T03_CommittedInterruptionReportsCleanup;
    [Test] procedure BR05_T04_CandidateValidationFailure;
    [Test] procedure BR05_T05_CandidateMissingFiles;
    [Test] procedure BR05_T06_UnsupportedVersionName;
    [Test] procedure BR05_T07_StagedGenerationFailure;
    [Test] procedure BR05_T08_ConfigurationSaveFailure;
    [Test] procedure BR05_T09_ConfigurationBackupFailure;
    [Test] procedure BR05_T10_ApacheStopFailure;
    [Test] procedure BR05_T11_ApacheStartFailure;
    [Test] procedure BR05_T12_ApacheReadinessFailure;
    [Test] procedure BR05_T13_SelectionVerificationFailure;
    [Test] procedure BR05_T14_CancellationBeforeMutation;
    [Test] procedure BR05_T15_CancellationAfterMutation;
    [Test] procedure BR05_T16_SecondSwitchAfterSuccess;
    [Test] procedure BR05_T17_StagedValidationFailure;
    [Test] procedure BR05_T18_MetadataWriteFailure;
    [Test] procedure BR05_T19_MetadataDeleteFailureRollsBack;
    [Test] procedure BR05_T20_RollbackFailureReporting;
  end;

  [TestFixture]
  TBR05PackageRecoveryTests = class
  public
    [Test] procedure BR05_T21_PromoteHappyPath;
    [Test] procedure BR05_T22_PromoteFailureAfterBackupRestores;
    [Test] procedure BR05_T23_PromoteMissingStagingRejected;
    [Test] procedure BR05_T24_RecoveryAfterDestinationRename;
    [Test] procedure BR05_T25_RecoveryAfterPromotion;
    [Test] procedure BR05_T26_RecoveryMissingBackupFailsSafely;
    [Test] procedure BR05_T27_RestorePathContainment;
    [Test] procedure BR05_T28_RestoreSnapshotSuccess;
    [Test] procedure BR05_T29_RestoreTamperedSnapshotRejected;
    [Test] procedure BR05_T30_RestoreMissingManifestRejected;
    [Test] procedure BR05_T31_SnapshotOverwriteRejected;
    [Test] procedure BR05_T32_RestoreDestinationFailureLeavesJournalClean;
    [Test] procedure BR05_T33_PromotePathValidation;
    [Test] procedure BR05_T34_RestoreRefusedWhileServicesRunning;
    [Test] procedure BR05_T35_NoJournalIsNoOp;
    [Test] procedure BR05_T36_MalformedJournalFailsSafely;
    [Test] procedure BR05_T37_UnsupportedVersionRejected;
    [Test] procedure BR05_T38_InvalidJournalPathRejected;
    [Test] procedure BR05_T39_ConflictingJournalRejected;
    [Test] procedure BR05_T40_UnknownPhaseRejected;
    [Test] procedure BR05_T41_PhpSwitchRecoveryRestoresConfig;
    [Test] procedure BR05_T42_PhpSwitchRecoveryMissingBackupFails;
    [Test] procedure BR05_T43_CommittedJournalCleared;
    [Test] procedure BR05_T44_CleanupFailureRetainsJournal;
    [Test] procedure BR05_T45_RepeatedRecoveryIdempotent;
    [Test] procedure BR05_T46_ReportFormattingSanitized;
  end;

  [TestFixture]
  TBR05GateTests = class
  public
    [Test] procedure BR05_T47_MaintenanceGateExcludesServices;
    [Test] procedure BR05_T48_GateOwnershipAndRelease;
  end;

  [TestFixture]
  TBR05ExtraTests = class
  public
    [Test] procedure BR05_SameVersionSelectionNoChange;
    [Test] procedure BR05_MissingApacheModuleRejected;
    [Test] procedure BR05_ConfigNotWritableRejected;
    [Test] procedure BR05_PreviouslyStoppedApacheNotStarted;
    [Test] procedure BR05_PreviouslyRunningApacheRestoredOnFailure;
    [Test] procedure BR05_CancellationAfterSaveRollsBack;
    [Test] procedure BR05_SnapshotMissingRejected;
    [Test] procedure BR05_SnapshotIncompleteRejected;
    [Test] procedure BR05_RestoreCreatesAbsentDestination;
    [Test] procedure BR05_RestoreOverlapRejected;
    [Test] procedure BR05_ForeignBackupDirectoryPreserved;
    [Test] procedure BR05_RecoveryMetadataSecretFree;
    [Test] procedure BR05_ConcurrentMaintenanceRejected;
    [Test] procedure BR05_UserDataPreservedDuringSwitch;
  end;

  [TestFixture]
  TBR05R1AtomicFileTests = class
  private
    FRoot: string;
    function TargetFile: string;
    function TempFilesOfTarget: TArray<string>;
    procedure InstallFakes;
    procedure AssertNoTempFiles;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure R1_T01_WriteCreatesTargetWithExactContent;
    [Test] procedure R1_T02_WriteOverwritesExistingTarget;
    [Test] procedure R1_T03_WriteCreatesMissingDirectories;
    [Test] procedure R1_T04_WriteLeavesNoTemporaryFiles;
    [Test] procedure R1_T05_FlushFailureKeepsTargetAbsentAndRemovesTemp;
    [Test] procedure R1_T06_ReplacePreservesTargetAttributes;
    [Test] procedure R1_T07_MissingTargetCreatedThroughMoveFileEx;
    [Test] procedure R1_T08_ReplaceUsesReplaceFileForExistingTarget;
    [Test] procedure R1_T09_AccessDeniedPreservesOriginalTargetAndError;
    [Test] procedure R1_T10_SharingViolationPreservesTarget;
    [Test] procedure R1_T11_ConcurrentConflictPreservesTargetAndError;
    [Test] procedure R1_T12_ReplacementFailureCleansStagingAndKeepsTarget;
    [Test] procedure R1_T13_CleanupFailureReportedWithoutLosingOriginalError;
    [Test] procedure R1_T14_BackupWrittenOnlyByReplaceFile;
    [Test] procedure R1_T15_RetryAfterFailedReplacementRecovers;
    [Test] procedure R1_P01_NativeApisAreTheProductionDefault;
  end;

  [TestFixture]
  TBR05R1RegressionTests = class
  private
    FRoot: string;
    function Root: string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure R1_R01_FirstTimePromotionRollbackRemovesNewTarget;
    [Test] procedure R1_R02_PackageNamesRejectTraversalAndStayContained;
    [Test] procedure R1_R03_InterruptedPackagePromotionRestoresPreviousContent;
    [Test] procedure R1_R04_InterruptedSnapshotRestoreRestoresPreviousContent;
  end;

implementation

uses
  System.SysUtils,
  System.IOUtils,
  System.Classes,
  Winapi.Windows,
  Core.UniWamp.Config,
  Core.UniWamp.Paths,
  Core.UniWamp.PhpVersionChange,
  Core.UniWamp.Types,
  Core.UniWamp.AtomicFile,
  Core.UniWamp.Recovery,
  Core.UniWamp.PhpSwitchTransaction,
  Core.UniWamp.PackageManager,
  Core.UniWamp.ServiceLifecycle;

procedure TPhpVersionChangeTests.TestCommitPhpVersionChangeKeepsNewVersionWhenRestartSucceeds;
var
  Config: TUniWampConfig;
  Paths: TAppPaths;
  SaveCount: Integer;
  GenerateCount: Integer;
  RestartCount: Integer;
  ErrorMessage: string;
  ResultValue: Boolean;
begin
  Config := TUniWampConfig.Create;
  try
    Paths := Default(TAppPaths);
    Config.SelectedPhpVersion := 'php83';
    SaveCount := 0;
    GenerateCount := 0;
    RestartCount := 0;

    ResultValue := CommitPhpVersionChange(Config, Paths, 'php83', 'php84',
      procedure
      begin
        Inc(SaveCount);
      end,
      procedure
      begin
        Inc(GenerateCount);
      end,
      function: TRuntimeActionResult
      begin
        Inc(RestartCount);
        Result.Success := True;
        Result.Message := 'Apache restarted.';
      end,
      function: Boolean
      begin
        Result := True;
      end,
      ErrorMessage);

    Assert.IsTrue(ResultValue, ErrorMessage);
    Assert.AreEqual('', ErrorMessage);
    Assert.AreEqual('php84', Config.SelectedPhpVersion);
    Assert.AreEqual(1, SaveCount);
    Assert.AreEqual(1, GenerateCount);
    Assert.AreEqual(1, RestartCount);
  finally
    Config.Free;
  end;
end;

procedure TPhpVersionChangeTests.TestCommitPhpVersionChangeRollsBackWhenRestartFails;
var
  Config: TUniWampConfig;
  Paths: TAppPaths;
  SaveCount: Integer;
  GenerateCount: Integer;
  RestartCount: Integer;
  ErrorMessage: string;
  ResultValue: Boolean;
begin
  Config := TUniWampConfig.Create;
  try
    Paths := Default(TAppPaths);
    Config.SelectedPhpVersion := 'php83';
    SaveCount := 0;
    GenerateCount := 0;
    RestartCount := 0;

    ResultValue := CommitPhpVersionChange(Config, Paths, 'php83', 'php84',
      procedure
      begin
        Inc(SaveCount);
      end,
      procedure
      begin
        Inc(GenerateCount);
      end,
      function: TRuntimeActionResult
      begin
        Inc(RestartCount);
        Result.Success := False;
        Result.Message := 'Apache restart failed during start: invalid module';
      end,
      function: Boolean
      begin
        Result := True;
      end,
      ErrorMessage);

    Assert.IsFalse(ResultValue, 'The helper should fail when Apache restart fails.');
    Assert.IsTrue(ErrorMessage.Contains('Apache restart failed'), ErrorMessage);
    Assert.AreEqual('php83', Config.SelectedPhpVersion, 'The old PHP version should be restored.');
    Assert.AreEqual(2, SaveCount, 'The helper should save once for the change and once for the rollback.');
    Assert.AreEqual(2, GenerateCount, 'Configs should be regenerated for both the attempted change and rollback.');
    Assert.AreEqual(1, RestartCount);
  finally
    Config.Free;
  end;
end;

function BR05NewRoot(const Tag: string): string;
var
  Token: string;
begin
  Token := StringReplace(TGUID.NewGuid.ToString, '-', '', [rfReplaceAll]);
  Result := TPath.Combine(GetEnvironmentVariable('TEMP'),
    'UniWampBR05-' + Tag + '-' + Copy(Token, 2, 12));
  TDirectory.CreateDirectory(Result);
end;

procedure BR05RemoveRoot(const Root: string);
begin
  if (Root <> '') and TDirectory.Exists(Root) then
    try
      TDirectory.Delete(Root, True);
    except
      // Best effort cleanup of test-owned directory.
    end;
end;

function BR05Paths(const Root: string): TAppPaths;
begin
  Result := Default(TAppPaths);
  Result.AppRoot := Root;
  Result.ConfigDir := TPath.Combine(Root, 'config');
  Result.GeneratedConfigDir := TPath.Combine(Result.ConfigDir, 'generated');
  Result.TemplatesDir := TPath.Combine(Root, 'templates');
  Result.RuntimeDir := TPath.Combine(Root, 'runtime');
  Result.PhpDir := TPath.Combine(Result.RuntimeDir, 'php');
  Result.TmpDir := TPath.Combine(Root, 'tmp');
  Result.LogsDir := TPath.Combine(Root, 'logs');
  Result.UpdatesDir := TPath.Combine(Root, 'updates');
  Result.AppConfigFile := TPath.Combine(Result.ConfigDir, 'uniwamp.json');
  Result.StateFile := TPath.Combine(Result.ConfigDir, 'state.json');
  TDirectory.CreateDirectory(Result.ConfigDir);
  TDirectory.CreateDirectory(Result.GeneratedConfigDir);
  TDirectory.CreateDirectory(Result.TemplatesDir);
  TDirectory.CreateDirectory(Result.PhpDir);
  TDirectory.CreateDirectory(Result.TmpDir);
  TDirectory.CreateDirectory(Result.LogsDir);
  TDirectory.CreateDirectory(Result.UpdatesDir);
end;

procedure BR05Write(const FileName, Text: string);
begin
  TDirectory.CreateDirectory(TPath.GetDirectoryName(FileName));
  TFile.WriteAllText(FileName, Text, TEncoding.UTF8);
end;

function BR05Read(const FileName: string): string;
begin
  Result := TFile.ReadAllText(FileName, TEncoding.UTF8);
end;

type
  TPhpHarness = class
  public
    Paths: TAppPaths;
    Config: TUniWampConfig;
    FailValidate: Boolean;
    FailStage: Boolean;
    FailValidateStaged: Boolean;
    FailSave: Boolean;
    FailVerify: Boolean;
    FailStop: Boolean;
    FailStart: Boolean;
    FailReady: Boolean;
    FailBackup: Boolean;
    FailMetaWrite: Boolean;
    FailMetaDelete: Boolean;
    FailRestoreConfig: Boolean;
    WasRunning: Boolean;
    CancelNow: Boolean;
    FailStopAtPhase: string;
    StopCount: Integer;
    StartCount: Integer;
    ReadyCount: Integer;
    SaveCount: Integer;
    procedure Wire(Txn: TPhpSwitchTransaction);
  end;

procedure TPhpHarness.Wire(Txn: TPhpSwitchTransaction);
begin
  Txn.ValidateCandidate := function(const CandidateVersion, CandidateDir: string;
    out ErrorMessage: string): Boolean
  begin
    ErrorMessage := '';
    if FailValidate then
    begin
      ErrorMessage := 'Candidate validation failed.';
      Exit(False);
    end;
    Result := True;
  end;
  Txn.StageGeneration := function(const StagingDir: string;
    out ErrorMessage: string): Boolean
  begin
    ErrorMessage := '';
    if FailStage then
    begin
      ErrorMessage := 'Staged configuration generation failed.';
      Exit(False);
    end;
    TDirectory.CreateDirectory(StagingDir);
    BR05Write(TPath.Combine(StagingDir, 'php.ini'), 'new php');
    BR05Write(TPath.Combine(StagingDir, 'httpd.conf'), 'new apache');
    Result := True;
  end;
  Txn.ValidateStaged := function(const DirectoryName: string;
    out ErrorMessage: string): Boolean
  begin
    ErrorMessage := '';
    if FailValidateStaged then
    begin
      ErrorMessage := 'Staged configuration validation failed.';
      Exit(False);
    end;
    Result := TFile.Exists(TPath.Combine(DirectoryName, 'php.ini'));
  end;
  Txn.CopyConfigurationBackup := function(const StagedDir, DestinationDir, PreviousDir: string;
    out ErrorMessage: string): Boolean
  begin
    ErrorMessage := '';
    if FailBackup then
    begin
      ErrorMessage := 'Configuration backup failed.';
      Exit(False);
    end;
    TDirectory.CreateDirectory(Paths.ConfigDir);
    TDirectory.CreateDirectory(TPath.GetDirectoryName(DestinationDir));
    BR05Write(DestinationDir, 'old config');
    Result := True;
  end;
  Txn.SaveConfiguration := function(out ErrorMessage: string): Boolean
  begin
    Inc(SaveCount);
    ErrorMessage := '';
    if FailSave then
    begin
      ErrorMessage := 'Configuration save failed.';
      Exit(False);
    end;
    BR05Write(Paths.AppConfigFile, 'new config ' + Config.SelectedPhpVersion);
    Result := True;
  end;
  Txn.VerifySelection := function(const ExpectedVersion: string;
    out ErrorMessage: string): Boolean
  begin
    ErrorMessage := '';
    if FailVerify then
    begin
      ErrorMessage := 'Selection verification failed.';
      Exit(False);
    end;
    Result := SameText(Config.SelectedPhpVersion, ExpectedVersion);
  end;
  Txn.RestoreConfigurationBackup := function(const StagedDir, DestinationDir, PreviousDir: string;
    out ErrorMessage: string): Boolean
  begin
    ErrorMessage := '';
    if FailRestoreConfig then
    begin
      ErrorMessage := 'Configuration restore failed.';
      Exit(False);
    end;
    BR05Write(Paths.AppConfigFile, 'old config');
    Result := True;
  end;
  Txn.WriteMetadata := function(const Meta: TRecoveryMetadata;
    out ErrorMessage: string): Boolean
  begin
    ErrorMessage := '';
    if FailMetaWrite then
    begin
      ErrorMessage := 'Metadata write failed.';
      Exit(False);
    end;
    Result := WriteRecoveryMetadata(Txn.MetadataFileName, Meta, ErrorMessage);
  end;
  Txn.DeleteMetadata := function(out ErrorMessage: string): Boolean
  begin
    ErrorMessage := '';
    if FailMetaDelete then
    begin
      ErrorMessage := 'Metadata delete failed.';
      Exit(False);
    end;
    Result := DeleteRecoveryMetadata(Txn.MetadataFileName, ErrorMessage);
  end;
  Txn.IsApacheRunning := function: Boolean
  begin
    Result := WasRunning;
  end;
  Txn.StopApache := function(out ErrorMessage: string): Boolean
  begin
    Inc(StopCount);
    ErrorMessage := '';
    if FailStop then
    begin
      ErrorMessage := 'Apache stop failed.';
      Exit(False);
    end;
    WasRunning := False;
    Result := True;
  end;
  Txn.StartApache := function(out ErrorMessage: string): Boolean
  begin
    Inc(StartCount);
    ErrorMessage := '';
    if FailStart and (StartCount = 1) then
    begin
      ErrorMessage := 'Apache start failed.';
      Exit(False);
    end;
    WasRunning := True;
    Result := True;
  end;
  Txn.WaitApacheReady := function(out ErrorMessage: string): Boolean
  begin
    Inc(ReadyCount);
    ErrorMessage := '';
    if FailReady then
    begin
      ErrorMessage := 'Apache readiness failed.';
      Exit(False);
    end;
    Result := True;
  end;
  Txn.IsCancelled := function: Boolean
  begin
    Result := CancelNow;
  end;
  Txn.AfterPhase := procedure(const Phase: string; var StopNow: Boolean)
  begin
    if (FailStopAtPhase <> '') and (Phase = FailStopAtPhase) then
      StopNow := True;
  end;
end;

function PreparePhpHarness(const Root: string; out Harness: TPhpHarness;
  out Txn: TPhpSwitchTransaction): TPhpSwitchReport;
begin
  Harness := TPhpHarness.Create;
  Harness.Paths := BR05Paths(Root);
  Harness.Config := TUniWampConfig.Create;
  Harness.Config.SelectedPhpVersion := 'php83';
  Harness.WasRunning := True;
  BR05Write(Harness.Paths.AppConfigFile, 'old config');
  BR05Write(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini'), 'old php');
  Txn := TPhpSwitchTransaction.Create(Harness.Paths, Harness.Config, 'php83', 'php84');
  Txn.CandidateDir := TPath.Combine(Harness.Paths.PhpDir, 'php84');
  Harness.Wire(Txn);
  Result := CreateEmptyPhpSwitchReport;
end;

procedure TBR05PhpSwitchTests.BR05_T01_SuccessfulSwitchCommits;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t01');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Report := Txn.Execute;
      Assert.IsTrue(Report.Success, Report.PrimaryError);
      Assert.IsTrue(Report.Changed, 'Switch must report a change.');
      Assert.IsFalse(Report.RolledBack, 'Successful switch must not roll back.');
      Assert.AreEqual('php84', Harness.Config.SelectedPhpVersion);
      Assert.AreEqual('new php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
      Assert.IsTrue(TFile.Exists(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'httpd.conf')), 'Generated apache config.');
      Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Harness.Paths)), 'Recovery metadata must be removed.');
      Assert.AreEqual(1, Harness.StopCount);
      Assert.AreEqual(1, Harness.StartCount);
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T02_FailureBeforeCommitRollsBack;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t02');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailSave := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.RolledBack, 'Failure must attempt rollback.');
      Assert.IsTrue(Report.RollbackComplete, Report.SecondaryError);
      Assert.AreEqual('php83', Harness.Config.SelectedPhpVersion);
      Assert.AreEqual('old config', BR05Read(Harness.Paths.AppConfigFile));
      Assert.AreEqual('old php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
      Assert.IsFalse(Report.RecoveryRequired);
      Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Harness.Paths)));
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T03_CommittedInterruptionReportsCleanup;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t03');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailStopAtPhase := 'committed';
      Report := Txn.Execute;
      Assert.IsTrue(Report.Success, Report.PrimaryError);
      Assert.IsTrue(Report.Changed);
      Assert.IsTrue(Report.CleanupPending, 'Cleanup pending must be reported after commit interruption.');
      Assert.IsFalse(Report.RecoveryRequired, 'Committed switch must not require recovery.');
      Assert.AreEqual('php84', Harness.Config.SelectedPhpVersion);
      Assert.AreEqual('new php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T04_CandidateValidationFailure;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t04');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailValidate := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.AreEqual('php83', Harness.Config.SelectedPhpVersion);
      Assert.AreEqual(0, Harness.StopCount);
      Assert.IsTrue(Pos('validation', LowerCase(Report.PrimaryError)) > 0, Report.PrimaryError);
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T05_CandidateMissingFiles;
var
  Root: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  ErrorMessage: string;
begin
  Root := BR05NewRoot('t05');
  Config := TUniWampConfig.Create;
  try
    Paths := BR05Paths(Root);
    Config.SetDefaults(Paths);
    TDirectory.CreateDirectory(TPath.Combine(Paths.PhpDir, 'php84'));
    Assert.IsFalse(ValidatePhpInstallationCandidate(Paths, Config, 'php84',
      TPath.Combine(Paths.PhpDir, 'php84'), ErrorMessage));
    Assert.IsTrue(Pos('php.exe', ErrorMessage) > 0, ErrorMessage);
  finally
    Config.Free;
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T06_UnsupportedVersionName;
begin
  Assert.IsTrue(IsSupportedPhpVersionName('php84'));
  Assert.IsFalse(IsSupportedPhpVersionName('banana'));
  Assert.IsFalse(IsSupportedPhpVersionName(''));
end;

procedure TBR05PhpSwitchTests.BR05_T07_StagedGenerationFailure;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t07');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailStage := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.RolledBack, 'Generation failure must roll back.');
      Assert.AreEqual(0, Harness.StopCount, 'Apache must not stop when generation fails.');
      Assert.AreEqual('old php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
      Assert.AreEqual('php83', Harness.Config.SelectedPhpVersion);
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T08_ConfigurationSaveFailure;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t08');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailSave := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.RollbackComplete, Report.SecondaryError);
      Assert.AreEqual('old config', BR05Read(Harness.Paths.AppConfigFile));
      Assert.AreEqual('old php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T09_ConfigurationBackupFailure;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t09');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailBackup := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Pos('backup', LowerCase(Report.PrimaryError)) > 0, Report.PrimaryError);
      Assert.AreEqual('old config', BR05Read(Harness.Paths.AppConfigFile));
      Assert.AreEqual(0, Harness.StopCount);
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T10_ApacheStopFailure;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t10');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailStop := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.RolledBack);
      Assert.IsTrue(Report.RollbackComplete, Report.SecondaryError);
      Assert.AreEqual('php83', Harness.Config.SelectedPhpVersion);
      Assert.AreEqual('old php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T11_ApacheStartFailure;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t11');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailStart := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.RolledBack);
      Assert.IsTrue(Report.RollbackComplete, Report.SecondaryError);
      Assert.AreEqual('php83', Harness.Config.SelectedPhpVersion);
      Assert.AreEqual('old php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
      Assert.IsTrue(Harness.StartCount >= 1);
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T12_ApacheReadinessFailure;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t12');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailReady := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.RolledBack);
      Assert.IsTrue(Report.RollbackComplete, Report.SecondaryError);
      Assert.AreEqual(1, Harness.ReadyCount, 'Readiness probe failure must trigger rollback.');
      Assert.AreEqual('old config', BR05Read(Harness.Paths.AppConfigFile));
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T13_SelectionVerificationFailure;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t13');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailVerify := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.RolledBack);
      Assert.IsTrue(Report.RollbackComplete, Report.SecondaryError);
      Assert.AreEqual('php83', Harness.Config.SelectedPhpVersion);
      Assert.AreEqual('old config', BR05Read(Harness.Paths.AppConfigFile));
      Assert.AreEqual('old php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T14_CancellationBeforeMutation;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t14');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.CancelNow := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.Cancelled);
      Assert.IsFalse(Report.Changed);
      Assert.AreEqual(0, Harness.StopCount);
      Assert.AreEqual('old config', BR05Read(Harness.Paths.AppConfigFile));
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T15_CancellationAfterMutation;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
  RecoveryResult: TRecoveryResult;
begin
  Root := BR05NewRoot('t15');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailStopAtPhase := 'validated';
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.RecoveryRequired, 'Interruption after staged mutation requires recovery.');
      Assert.IsTrue(TFile.Exists(RecoveryJournalPath(Harness.Paths)), 'Recovery metadata must remain.');
      Assert.AreEqual('old php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
      Assert.IsTrue(RecoverInterruptedOperation(Harness.Paths, RecoveryResult), RecoveryResult.Summary);
      Assert.IsTrue(RecoveryResult.Success, RecoveryResult.Summary);
      Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Harness.Paths)));
      Assert.AreEqual('old php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T16_SecondSwitchAfterSuccess;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Txn2: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t16');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Report := Txn.Execute;
      Assert.IsTrue(Report.Success, Report.PrimaryError);
    finally
      Txn.Free;
    end;
    Txn2 := TPhpSwitchTransaction.Create(Harness.Paths, Harness.Config, 'php84', 'php85');
    Txn2.CandidateDir := TPath.Combine(Harness.Paths.PhpDir, 'php85');
    Harness.Wire(Txn2);
    try
      Report := Txn2.Execute;
      Assert.IsTrue(Report.Success, Report.PrimaryError);
      Assert.AreEqual('php85', Harness.Config.SelectedPhpVersion);
      Assert.AreEqual('new php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
      Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Harness.Paths)));
    finally
      Txn2.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T17_StagedValidationFailure;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t17');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailValidateStaged := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.RolledBack);
      Assert.AreEqual(0, Harness.StopCount);
      Assert.AreEqual('php83', Harness.Config.SelectedPhpVersion);
      Assert.AreEqual('old php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T18_MetadataWriteFailure;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t18');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailMetaWrite := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Pos('metadata', LowerCase(Report.PrimaryError)) > 0, Report.PrimaryError);
      Assert.AreEqual('php83', Harness.Config.SelectedPhpVersion);
      Assert.AreEqual('old php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
      Assert.AreEqual(0, Harness.StopCount);
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T19_MetadataDeleteFailureRollsBack;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t19');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailMetaDelete := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.RolledBack, 'Commit metadata failure must roll back.');
      Assert.IsTrue(Report.RollbackComplete, Report.SecondaryError);
      Assert.AreEqual('php83', Harness.Config.SelectedPhpVersion);
      Assert.AreEqual('old php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PhpSwitchTests.BR05_T20_RollbackFailureReporting;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('t20');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.FailSave := True;
      Harness.FailRestoreConfig := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.RolledBack);
      Assert.IsFalse(Report.RollbackComplete, 'Incomplete rollback must be reported.');
      Assert.IsTrue(Report.RecoveryRequired, 'Incomplete rollback must require recovery.');
      Assert.IsTrue(Report.PrimaryError <> '', 'Primary error must be preserved.');
      Assert.IsTrue(Report.SecondaryError <> '', 'Secondary rollback error must be preserved.');
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure BR05MakeJournal(const Paths: TAppPaths; const Kind: TRecoveryOperationType;
  const Phase, DestDir, StagedDir, PrevDir, ConfigBackupFile: string);
var
  Meta: TRecoveryMetadata;
  ErrorMessage: string;
begin
  Meta := Default(TRecoveryMetadata);
  Meta.FormatVersion := RecoveryMetadataVersion;
  Meta.OperationId := NewOperationId;
  Meta.OperationType := Kind;
  Meta.PreviousValue := 'php83';
  Meta.IntendedValue := 'php84';
  Meta.ConfigBackupFile := ConfigBackupFile;
  Meta.StagedDir := StagedDir;
  Meta.PreviousDir := PrevDir;
  Meta.DestinationDir := DestDir;
  Meta.Phase := Phase;
  Meta.StartedUtc := '2026-01-01T00:00:00Z';
  TDirectory.CreateDirectory(RecoveryDirectory(Paths));
  if not WriteRecoveryMetadata(RecoveryJournalPath(Paths), Meta, ErrorMessage) then
    raise Exception.Create('BR05MakeJournal failed: ' + ErrorMessage);
end;

function BR05JsonEscape(const Text: string): string;
begin
  Result := StringReplace(Text, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '\"', [rfReplaceAll]);
end;

procedure TBR05PackageRecoveryTests.BR05_T21_PromoteHappyPath;
var
  Root: string;
  Paths: TAppPaths;
  StagingDir: string;
  TargetDir: string;
  BackupRoot: string;
  BackupDir: string;
  ErrorMessage: string;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t21');
  try
    Paths := BR05Paths(Root);
    StagingDir := TPath.Combine(Paths.UpdatesDir, 'stage-new');
    TargetDir := TPath.Combine(Paths.RuntimeDir, 'php-current');
    BackupRoot := TPath.Combine(Paths.UpdatesDir, 'backup');
    BR05Write(TPath.Combine(StagingDir, 'php.ini'), 'new php');
    BR05Write(TPath.Combine(TargetDir, 'php.ini'), 'old php');
    Ok := PromoteStagedDirectoryJournaled(Paths, StagingDir, TargetDir, BackupRoot,
      False, BackupDir, ErrorMessage);
    Assert.IsTrue(Ok, ErrorMessage);
    Assert.AreEqual('new php', BR05Read(TPath.Combine(TargetDir, 'php.ini')));
    Assert.IsTrue(TDirectory.Exists(BackupDir));
    Assert.AreEqual('old php', BR05Read(TPath.Combine(BackupDir, 'php.ini')));
    Assert.IsFalse(TDirectory.Exists(StagingDir));
    Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T22_PromoteFailureAfterBackupRestores;
var
  Root: string;
  Paths: TAppPaths;
  StagingDir: string;
  TargetDir: string;
  BackupRoot: string;
  BackupDir: string;
  ErrorMessage: string;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t22');
  try
    Paths := BR05Paths(Root);
    StagingDir := TPath.Combine(Paths.UpdatesDir, 'stage-new');
    TargetDir := TPath.Combine(Paths.RuntimeDir, 'php-current');
    BackupRoot := TPath.Combine(Paths.UpdatesDir, 'backup');
    BR05Write(TPath.Combine(StagingDir, 'php.ini'), 'new php');
    BR05Write(TPath.Combine(TargetDir, 'php.ini'), 'old php');
    Ok := PromoteStagedDirectoryJournaled(Paths, StagingDir, TargetDir, BackupRoot,
      True, BackupDir, ErrorMessage);
    Assert.IsFalse(Ok);
    Assert.IsTrue(Pos('failed', LowerCase(ErrorMessage)) > 0, ErrorMessage);
    Assert.AreEqual('old php', BR05Read(TPath.Combine(TargetDir, 'php.ini')));
    Assert.IsTrue(TDirectory.Exists(StagingDir));
    Assert.IsTrue(TDirectory.Exists(BackupDir));
    Assert.AreEqual('old php', BR05Read(TPath.Combine(BackupDir, 'php.ini')));
    Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T23_PromoteMissingStagingRejected;
var
  Root: string;
  Paths: TAppPaths;
  BackupDir: string;
  ErrorMessage: string;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t23');
  try
    Paths := BR05Paths(Root);
    Ok := PromoteStagedDirectoryJournaled(Paths,
      TPath.Combine(Paths.UpdatesDir, 'stage-missing'),
      TPath.Combine(Paths.RuntimeDir, 'php-current'),
      TPath.Combine(Paths.UpdatesDir, 'backup'), False, BackupDir, ErrorMessage);
    Assert.IsFalse(Ok);
    Assert.IsTrue(Pos('not found', LowerCase(ErrorMessage)) > 0, ErrorMessage);
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T24_RecoveryAfterDestinationRename;
var
  Root: string;
  Paths: TAppPaths;
  TargetDir: string;
  BackupDir: string;
  StagedDir: string;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t24');
  try
    Paths := BR05Paths(Root);
    TargetDir := TPath.Combine(Paths.RuntimeDir, 'php-current');
    BackupDir := TPath.Combine(Paths.UpdatesDir, 'backup\old-backup');
    StagedDir := TPath.Combine(Paths.UpdatesDir, 'stage-new');
    BR05Write(TPath.Combine(BackupDir, 'php.exe'), 'old php');
    BR05MakeJournal(Paths, rotPackagePromotion, 'moved-previous', TargetDir,
      StagedDir, BackupDir, '');
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsTrue(Ok, ResultInfo.Summary);
    Assert.IsTrue(ResultInfo.Success, ResultInfo.Summary);
    Assert.IsTrue(ResultInfo.Performed);
    Assert.AreEqual('old php', BR05Read(TPath.Combine(TargetDir, 'php.exe')));
    Assert.IsTrue(TDirectory.Exists(BackupDir));
    Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T25_RecoveryAfterPromotion;
var
  Root: string;
  Paths: TAppPaths;
  TargetDir: string;
  BackupDir: string;
  StagedDir: string;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t25');
  try
    Paths := BR05Paths(Root);
    TargetDir := TPath.Combine(Paths.RuntimeDir, 'php-current');
    BackupDir := TPath.Combine(Paths.UpdatesDir, 'backup\old-backup');
    StagedDir := TPath.Combine(Paths.UpdatesDir, 'stage-new');
    BR05Write(TPath.Combine(TargetDir, 'php.exe'), 'new php');
    BR05Write(TPath.Combine(BackupDir, 'php.exe'), 'old php');
    BR05MakeJournal(Paths, rotPackagePromotion, 'promoted', TargetDir,
      StagedDir, BackupDir, '');
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsTrue(Ok, ResultInfo.Summary);
    Assert.IsTrue(ResultInfo.Success, ResultInfo.Summary);
    Assert.AreEqual('old php', BR05Read(TPath.Combine(TargetDir, 'php.exe')));
    Assert.IsTrue(TDirectory.Exists(BackupDir));
    Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T26_RecoveryMissingBackupFailsSafely;
var
  Root: string;
  Paths: TAppPaths;
  TargetDir: string;
  MissingBackup: string;
  StagedDir: string;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t26');
  try
    Paths := BR05Paths(Root);
    TargetDir := TPath.Combine(Paths.RuntimeDir, 'php-current');
    MissingBackup := TPath.Combine(Paths.UpdatesDir, 'backup\gone');
    StagedDir := TPath.Combine(Paths.UpdatesDir, 'stage-new');
    BR05Write(TPath.Combine(TargetDir, 'php.exe'), 'new php');
    BR05MakeJournal(Paths, rotPackagePromotion, 'promoted', TargetDir,
      StagedDir, MissingBackup, '');
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsFalse(Ok);
    Assert.IsFalse(ResultInfo.Success);
    Assert.IsTrue(ResultInfo.Performed);
    Assert.AreEqual('new php', BR05Read(TPath.Combine(TargetDir, 'php.exe')));
    Assert.IsTrue(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T27_RestorePathContainment;
var
  Root: string;
  Paths: TAppPaths;
  SnapshotDir: string;
  ErrorMessage: string;
begin
  Root := BR05NewRoot('t27');
  try
    Paths := BR05Paths(Root);
    SnapshotDir := TPath.Combine(Paths.UpdatesDir, 'rollback\snap');
    Assert.IsTrue(ValidateRestorePathContainment(Paths, SnapshotDir,
      TPath.Combine(Paths.UpdatesDir, 'stage-restore'), ErrorMessage),
      ErrorMessage);
    Assert.IsFalse(ValidateRestorePathContainment(Paths,
      TPath.Combine(Root, '..', 'outside-snap'),
      TPath.Combine(Paths.UpdatesDir, 'stage-restore'), ErrorMessage));
    Assert.IsFalse(ValidateRestorePathContainment(Paths,
      Paths.UpdatesDir + '\..\..\escape',
      TPath.Combine(Paths.UpdatesDir, 'stage-restore'), ErrorMessage));
    Assert.IsFalse(ValidateRestorePathContainment(Paths,
      TPath.Combine(Paths.ConfigDir, 'not-a-snapshot'),
      TPath.Combine(Paths.UpdatesDir, 'stage-restore'), ErrorMessage));
    Assert.IsFalse(ValidateRestorePathContainment(Paths, SnapshotDir,
      TPath.Combine(Paths.ConfigDir, 'generated'), ErrorMessage));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T28_RestoreSnapshotSuccess;
var
  Root: string;
  Paths: TAppPaths;
  SourceDir: string;
  SnapshotDir: string;
  RestoreDir: string;
  Report: TRecoveryReport;
  ErrorMessage: string;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t28');
  try
    Paths := BR05Paths(Root);
    SourceDir := TPath.Combine(Paths.UpdatesDir, 'stage-old');
    SnapshotDir := TPath.Combine(Paths.UpdatesDir, 'rollback\snap');
    RestoreDir := TPath.Combine(Paths.UpdatesDir, 'stage-restore');
    BR05Write(TPath.Combine(SourceDir, 'app.bin'), 'original content');
    BR05Write(TPath.Combine(RestoreDir, 'app.bin'), 'broken content');
    Assert.IsTrue(CreateVerifiedSnapshot(SourceDir, SnapshotDir, ErrorMessage), ErrorMessage);
    Assert.IsTrue(VerifySnapshotInventory(SnapshotDir, ErrorMessage), ErrorMessage);
    Ok := RestoreSnapshotTransaction(Paths, SnapshotDir, RestoreDir, Report, ErrorMessage);
    Assert.IsTrue(Ok, ErrorMessage);
    Assert.AreEqual('', Report.CleanupError);
    Assert.AreEqual('original content', BR05Read(TPath.Combine(RestoreDir, 'app.bin')));
    Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T29_RestoreTamperedSnapshotRejected;
var
  Root: string;
  Paths: TAppPaths;
  SourceDir: string;
  SnapshotDir: string;
  RestoreDir: string;
  Report: TRecoveryReport;
  ErrorMessage: string;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t29');
  try
    Paths := BR05Paths(Root);
    SourceDir := TPath.Combine(Paths.UpdatesDir, 'stage-old');
    SnapshotDir := TPath.Combine(Paths.UpdatesDir, 'rollback\snap');
    RestoreDir := TPath.Combine(Paths.UpdatesDir, 'stage-restore');
    BR05Write(TPath.Combine(SourceDir, 'app.bin'), 'AAAA');
    BR05Write(TPath.Combine(RestoreDir, 'app.bin'), 'keep me');
    Assert.IsTrue(CreateVerifiedSnapshot(SourceDir, SnapshotDir, ErrorMessage), ErrorMessage);
    BR05Write(TPath.Combine(SnapshotDir, 'app.bin'), 'BBBB');
    Assert.IsFalse(VerifySnapshotInventory(SnapshotDir, ErrorMessage));
    Ok := RestoreSnapshotTransaction(Paths, SnapshotDir, RestoreDir, Report, ErrorMessage);
    Assert.IsFalse(Ok);
    Assert.AreEqual('keep me', BR05Read(TPath.Combine(RestoreDir, 'app.bin')));
    Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T30_RestoreMissingManifestRejected;
var
  Root: string;
  Paths: TAppPaths;
  SourceDir: string;
  SnapshotDir: string;
  RestoreDir: string;
  Report: TRecoveryReport;
  ErrorMessage: string;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t30');
  try
    Paths := BR05Paths(Root);
    SourceDir := TPath.Combine(Paths.UpdatesDir, 'stage-old');
    SnapshotDir := TPath.Combine(Paths.UpdatesDir, 'rollback\snap');
    RestoreDir := TPath.Combine(Paths.UpdatesDir, 'stage-restore');
    BR05Write(TPath.Combine(SourceDir, 'app.bin'), 'original');
    BR05Write(TPath.Combine(RestoreDir, 'app.bin'), 'keep me');
    Assert.IsTrue(CreateVerifiedSnapshot(SourceDir, SnapshotDir, ErrorMessage), ErrorMessage);
    TFile.Delete(TPath.Combine(SnapshotDir, SnapshotManifestFileName));
    Ok := RestoreSnapshotTransaction(Paths, SnapshotDir, RestoreDir, Report, ErrorMessage);
    Assert.IsFalse(Ok);
    Assert.IsTrue(Pos('metadata', LowerCase(ErrorMessage)) > 0, ErrorMessage);
    Assert.AreEqual('keep me', BR05Read(TPath.Combine(RestoreDir, 'app.bin')));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T31_SnapshotOverwriteRejected;
var
  Root: string;
  SourceDir: string;
  SnapshotDir: string;
  ErrorMessage: string;
  FirstOk: Boolean;
  SecondOk: Boolean;
begin
  Root := BR05NewRoot('t31');
  try
    SourceDir := TPath.Combine(Root, 'updates\stage-old');
    SnapshotDir := TPath.Combine(Root, 'updates\rollback\snap');
    BR05Write(TPath.Combine(SourceDir, 'app.bin'), 'original');
    FirstOk := CreateVerifiedSnapshot(SourceDir, SnapshotDir, ErrorMessage);
    Assert.IsTrue(FirstOk, ErrorMessage);
    ErrorMessage := '';
    SecondOk := CreateVerifiedSnapshot(SourceDir, SnapshotDir, ErrorMessage);
    Assert.IsFalse(SecondOk);
    Assert.IsTrue(ErrorMessage <> '', 'Overwrite refusal must explain itself.');
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T32_RestoreDestinationFailureLeavesJournalClean;
var
  Root: string;
  Paths: TAppPaths;
  SourceDir: string;
  SnapshotDir: string;
  RestoreDir: string;
  Report: TRecoveryReport;
  ErrorMessage: string;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t32');
  try
    Paths := BR05Paths(Root);
    SourceDir := TPath.Combine(Paths.UpdatesDir, 'stage-old');
    SnapshotDir := TPath.Combine(Paths.UpdatesDir, 'rollback\snap');
    RestoreDir := TPath.Combine(Paths.UpdatesDir, 'stage-restore');
    BR05Write(TPath.Combine(SourceDir, 'app.bin'), 'original');
    Assert.IsTrue(CreateVerifiedSnapshot(SourceDir, SnapshotDir, ErrorMessage), ErrorMessage);
    BR05Write(RestoreDir, 'blocker file');
    Ok := RestoreSnapshotTransaction(Paths, SnapshotDir, RestoreDir, Report, ErrorMessage);
    Assert.IsFalse(Ok);
    Assert.IsTrue(TFile.Exists(RestoreDir));
    Assert.AreEqual('blocker file', BR05Read(RestoreDir));
    Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T33_PromotePathValidation;
var
  Root: string;
  Paths: TAppPaths;
  StagingDir: string;
  TargetDir: string;
  BackupDir: string;
  ErrorMessage: string;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t33');
  try
    Paths := BR05Paths(Root);
    StagingDir := TPath.Combine(Paths.UpdatesDir, 'stage-new');
    TargetDir := TPath.Combine(Paths.RuntimeDir, 'php-current');
    BR05Write(TPath.Combine(StagingDir, 'php.ini'), 'new php');
    Ok := PromoteStagedDirectoryJournaled(Paths, StagingDir, Root,
      TPath.Combine(Paths.UpdatesDir, 'backup'), False, BackupDir, ErrorMessage);
    Assert.IsFalse(Ok);
    Assert.IsTrue(Pos('outside the application workspace', LowerCase(ErrorMessage)) > 0, ErrorMessage);
    ErrorMessage := '';
    Ok := PromoteStagedDirectoryJournaled(Paths, 'relative-stage', TargetDir,
      TPath.Combine(Paths.UpdatesDir, 'backup'), False, BackupDir, ErrorMessage);
    Assert.IsFalse(Ok);
    Assert.IsTrue(Pos('outside the application workspace', LowerCase(ErrorMessage)) > 0, ErrorMessage);
    ErrorMessage := '';
    Ok := PromoteStagedDirectoryJournaled(Paths, StagingDir, TargetDir,
      'relative-backup', False, BackupDir, ErrorMessage);
    Assert.IsFalse(Ok);
    Assert.IsTrue(Pos('outside the application workspace', LowerCase(ErrorMessage)) > 0, ErrorMessage);
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T34_RestoreRefusedWhileServicesRunning;
var
  Root: string;
  Paths: TAppPaths;
  SourceDir: string;
  SnapshotDir: string;
  RestoreDir: string;
  Manager: TPackageManager;
  ErrorMessage: string;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t34');
  try
    Paths := BR05Paths(Root);
    SourceDir := TPath.Combine(Paths.UpdatesDir, 'stage-old');
    SnapshotDir := TPath.Combine(Paths.UpdatesDir, 'rollback\snap');
    RestoreDir := TPath.Combine(Paths.UpdatesDir, 'stage-restore');
    BR05Write(TPath.Combine(SourceDir, 'app.bin'), 'restored');
    BR05Write(TPath.Combine(RestoreDir, 'app.bin'), 'broken');
    Manager := TPackageManager.Create(Paths);
    try
      Assert.IsTrue(Manager.CreateUpdateRollbackSnapshot(SourceDir, 'snap', SnapshotDir, ErrorMessage), ErrorMessage);
      Ok := Manager.RollbackUpdateStagingArea(SnapshotDir, RestoreDir, ErrorMessage,
        function: Boolean
        begin
          Result := True;
        end);
      Assert.IsFalse(Ok);
      Assert.IsTrue(Pos('running', LowerCase(ErrorMessage)) > 0, ErrorMessage);
      Assert.AreEqual('broken', BR05Read(TPath.Combine(RestoreDir, 'app.bin')));
      ErrorMessage := '';
      Ok := Manager.RollbackUpdateStagingArea(SnapshotDir, RestoreDir, ErrorMessage,
        function: Boolean
        begin
          Result := False;
        end);
      Assert.IsTrue(Ok, ErrorMessage);
      Assert.AreEqual('restored', BR05Read(TPath.Combine(RestoreDir, 'app.bin')));
      Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
    finally
      Manager.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T35_NoJournalIsNoOp;
var
  Root: string;
  Paths: TAppPaths;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t35');
  try
    Paths := BR05Paths(Root);
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsTrue(Ok);
    Assert.IsFalse(ResultInfo.Performed);
    Assert.IsTrue(ResultInfo.Success);
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T36_MalformedJournalFailsSafely;
var
  Root: string;
  Paths: TAppPaths;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t36');
  try
    Paths := BR05Paths(Root);
    BR05Write(RecoveryJournalPath(Paths), '{ not valid json');
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsFalse(Ok);
    Assert.IsTrue(ResultInfo.Performed);
    Assert.IsFalse(ResultInfo.Success);
    Assert.IsTrue(ResultInfo.Summary <> '');
    Assert.IsTrue(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T37_UnsupportedVersionRejected;
var
  Root: string;
  Paths: TAppPaths;
  Json: string;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t37');
  try
    Paths := BR05Paths(Root);
    Json := '{"formatVersion":99,"operationId":"op-1","operationType":"php-switch",' +
      '"phase":"prepared","destinationDir":"' + BR05JsonEscape(Paths.GeneratedConfigDir) + '"}';
    BR05Write(RecoveryJournalPath(Paths), Json);
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsFalse(Ok);
    Assert.IsTrue(ResultInfo.Performed);
    Assert.IsFalse(ResultInfo.Success);
    Assert.IsTrue(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T38_InvalidJournalPathRejected;
var
  Root: string;
  Paths: TAppPaths;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t38');
  try
    Paths := BR05Paths(Root);
    BR05MakeJournal(Paths, rotPackagePromotion, 'prepared',
      'C:\Windows\Temp\uniwamp-outside', '', '', '');
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsFalse(Ok);
    Assert.IsTrue(ResultInfo.Performed);
    Assert.IsFalse(ResultInfo.Success);
    Assert.IsTrue(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T39_ConflictingJournalRejected;
var
  Root: string;
  Paths: TAppPaths;
  ConflictDir: string;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t39');
  try
    Paths := BR05Paths(Root);
    ConflictDir := TPath.Combine(Paths.GeneratedConfigDir, '..', 'generated.stage-conflict');
    ConflictDir := TPath.GetFullPath(ConflictDir);
    BR05MakeJournal(Paths, rotSnapshotRestore, 'prepared', Paths.GeneratedConfigDir,
      ConflictDir, ConflictDir, '');
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsFalse(Ok);
    Assert.IsTrue(ResultInfo.Performed);
    Assert.IsFalse(ResultInfo.Success);
    Assert.IsTrue(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T40_UnknownPhaseRejected;
var
  Root: string;
  Paths: TAppPaths;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t40');
  try
    Paths := BR05Paths(Root);
    BR05MakeJournal(Paths, rotSnapshotRestore, 'banana', Paths.GeneratedConfigDir,
      TPath.Combine(Paths.ConfigDir, 'generated.stage-x'), '', '');
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsFalse(Ok);
    Assert.IsTrue(ResultInfo.Performed);
    Assert.IsFalse(ResultInfo.Success);
    Assert.IsTrue(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T41_PhpSwitchRecoveryRestoresConfig;
var
  Root: string;
  Paths: TAppPaths;
  StagedDir: string;
  PreviousDir: string;
  BackupFile: string;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t41');
  try
    Paths := BR05Paths(Root);
    StagedDir := TPath.Combine(Paths.ConfigDir, 'generated.stage-abc123');
    PreviousDir := TPath.Combine(Paths.ConfigDir, 'generated.prev-abc123');
    BackupFile := TPath.Combine(RecoveryDirectory(Paths), 'config-backup.json');
    BR05Write(TPath.Combine(Paths.GeneratedConfigDir, 'php.ini'), 'new php');
    BR05Write(Paths.AppConfigFile, 'new config');
    BR05Write(TPath.Combine(StagedDir, 'php.ini'), 'new staged php');
    BR05Write(TPath.Combine(PreviousDir, 'php.ini'), 'old php');
    BR05Write(BackupFile, 'old config');
    BR05MakeJournal(Paths, rotPhpSwitch, 'promoted', Paths.GeneratedConfigDir,
      StagedDir, PreviousDir, BackupFile);
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsTrue(Ok, ResultInfo.Summary);
    Assert.IsTrue(ResultInfo.Success, ResultInfo.Summary);
    Assert.AreEqual('old config', BR05Read(Paths.AppConfigFile));
    Assert.AreEqual('old php', BR05Read(TPath.Combine(Paths.GeneratedConfigDir, 'php.ini')));
    Assert.IsFalse(TDirectory.Exists(StagedDir));
    Assert.IsFalse(TFile.Exists(BackupFile));
    Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
    Assert.AreEqual(1, Length(TDirectory.GetDirectories(Paths.ConfigDir, 'generated.interrupted-*')));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T42_PhpSwitchRecoveryMissingBackupFails;
var
  Root: string;
  Paths: TAppPaths;
  StagedDir: string;
  MissingPreviousDir: string;
  BackupFile: string;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t42');
  try
    Paths := BR05Paths(Root);
    StagedDir := TPath.Combine(Paths.ConfigDir, 'generated.stage-abc123');
    MissingPreviousDir := TPath.Combine(Paths.ConfigDir, 'generated.prev-gone');
    BackupFile := TPath.Combine(RecoveryDirectory(Paths), 'config-backup.json');
    BR05Write(TPath.Combine(Paths.GeneratedConfigDir, 'php.ini'), 'new php');
    BR05Write(Paths.AppConfigFile, 'new config');
    BR05Write(BackupFile, 'old config');
    BR05MakeJournal(Paths, rotPhpSwitch, 'promoted', Paths.GeneratedConfigDir,
      StagedDir, MissingPreviousDir, BackupFile);
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsFalse(Ok);
    Assert.IsFalse(ResultInfo.Success);
    Assert.IsTrue(ResultInfo.Performed);
    Assert.IsTrue(TFile.Exists(RecoveryJournalPath(Paths)));
    Assert.AreEqual('new php', BR05Read(TPath.Combine(Paths.GeneratedConfigDir, 'php.ini')));
    Assert.AreEqual('new config', BR05Read(Paths.AppConfigFile));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T43_CommittedJournalCleared;
var
  Root: string;
  Paths: TAppPaths;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t43');
  try
    Paths := BR05Paths(Root);
    BR05Write(TPath.Combine(Paths.GeneratedConfigDir, 'php.ini'), 'new php');
    BR05MakeJournal(Paths, rotSnapshotRestore, 'committed', Paths.GeneratedConfigDir,
      TPath.Combine(Paths.ConfigDir, 'generated.stage-x'), '', '');
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsTrue(Ok, ResultInfo.Summary);
    Assert.IsTrue(ResultInfo.Success, ResultInfo.Summary);
    Assert.IsTrue(ResultInfo.Performed);
    Assert.AreEqual('new php', BR05Read(TPath.Combine(Paths.GeneratedConfigDir, 'php.ini')));
    Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T44_CleanupFailureRetainsJournal;
var
  Root: string;
  Paths: TAppPaths;
  StagedDir: string;
  LockFile: string;
  LockHandle: THandle;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t44');
  try
    Paths := BR05Paths(Root);
    StagedDir := TPath.Combine(Paths.ConfigDir, 'generated.stage-lock1');
    LockFile := TPath.Combine(StagedDir, 'locked.bin');
    BR05Write(TPath.Combine(Paths.GeneratedConfigDir, 'php.ini'), 'old php');
    BR05Write(TPath.Combine(StagedDir, 'php.ini'), 'new php');
    BR05Write(LockFile, 'locked');
    BR05MakeJournal(Paths, rotSnapshotRestore, 'prepared', Paths.GeneratedConfigDir,
      StagedDir, '', '');
    LockHandle := CreateFile(PChar(LockFile), GENERIC_READ, 0, nil, OPEN_EXISTING,
      FILE_ATTRIBUTE_NORMAL, 0);
    Assert.IsTrue(LockHandle <> INVALID_HANDLE_VALUE, 'Could not lock staged file.');
    try
      Ok := RecoverInterruptedOperation(Paths, ResultInfo);
      Assert.IsFalse(Ok);
      Assert.IsFalse(ResultInfo.Success);
      Assert.IsTrue(ResultInfo.Performed);
      Assert.IsTrue(ResultInfo.Report.CleanupError <> '', 'Cleanup failure must be reported.');
      Assert.IsTrue(TFile.Exists(RecoveryJournalPath(Paths)));
    finally
      CloseHandle(LockHandle);
    end;
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsTrue(Ok, ResultInfo.Summary);
    Assert.IsTrue(ResultInfo.Success, ResultInfo.Summary);
    Assert.IsFalse(TDirectory.Exists(StagedDir));
    Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T45_RepeatedRecoveryIdempotent;
var
  Root: string;
  Paths: TAppPaths;
  TargetDir: string;
  BackupDir: string;
  StagedDir: string;
  ResultInfo: TRecoveryResult;
  Ok: Boolean;
begin
  Root := BR05NewRoot('t45');
  try
    Paths := BR05Paths(Root);
    TargetDir := TPath.Combine(Paths.RuntimeDir, 'php-current');
    BackupDir := TPath.Combine(Paths.UpdatesDir, 'backup\old-backup');
    StagedDir := TPath.Combine(Paths.UpdatesDir, 'stage-new');
    BR05Write(TPath.Combine(TargetDir, 'php.exe'), 'new php');
    BR05Write(TPath.Combine(BackupDir, 'php.exe'), 'old php');
    BR05MakeJournal(Paths, rotPackagePromotion, 'promoted', TargetDir,
      StagedDir, BackupDir, '');
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsTrue(Ok, ResultInfo.Summary);
    Ok := RecoverInterruptedOperation(Paths, ResultInfo);
    Assert.IsTrue(Ok, ResultInfo.Summary);
    Assert.IsFalse(ResultInfo.Performed);
    Assert.IsTrue(ResultInfo.Success);
    Assert.AreEqual('old php', BR05Read(TPath.Combine(TargetDir, 'php.exe')));
    Assert.IsTrue(TDirectory.Exists(BackupDir));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05PackageRecoveryTests.BR05_T46_ReportFormattingSanitized;
var
  Report: TRecoveryReport;
  Text: string;
begin
  Report.PrimaryError := 'save' + #13#10 + 'failed' + #0;
  Report.SecondaryError := 'restore failed';
  Report.RollbackAttempted := True;
  Report.RollbackSucceeded := False;
  Report.CleanupError := 'temp left';
  Text := FormatRecoveryReport(Report, 'saved', 'Check logs.');
  Assert.IsTrue(Pos('Primary error: save  failed', Text) > 0, Text);
  Assert.IsTrue(Pos('Secondary rollback error: restore failed', Text) > 0, Text);
  Assert.IsTrue(Pos('Cleanup error: temp left', Text) > 0, Text);
  Assert.IsTrue(Pos('Rollback: incomplete', Text) > 0, Text);
  Assert.IsTrue(Pos('Last completed durable phase: saved', Text) > 0, Text);
  Assert.IsTrue(Pos('Guidance: Check logs.', Text) > 0, Text);
  Assert.IsTrue(Pos(#0, Text) = 0, 'Control characters must be sanitized.');
  Assert.IsTrue(Length(SanitizeRecoveryText(StringOfChar('x', 700))) < 700);
end;

procedure TBR05GateTests.BR05_T47_MaintenanceGateExcludesServices;
var
  Gate: TServiceOperationGate;
begin
  Gate := TServiceOperationGate.Create;
  try
    Assert.IsTrue(Gate.TryEnterMaintenance);
    Assert.IsTrue(Gate.IsMaintenance);
    Assert.IsTrue(Gate.IsBusy);
    Assert.IsFalse(Gate.TryEnterService(srApache));
    Assert.IsFalse(Gate.TryEnterService(srMariaDb));
    Gate.LeaveMaintenance;
    Assert.IsFalse(Gate.IsMaintenance);
    Assert.IsTrue(Gate.TryEnterService(srApache));
    Gate.LeaveService(srApache);
    Assert.IsTrue(Gate.TryEnterService(srMariaDb));
    Gate.LeaveService(srMariaDb);
    Assert.IsFalse(Gate.IsBusy);
  finally
    Gate.Free;
  end;
end;

procedure TBR05GateTests.BR05_T48_GateOwnershipAndRelease;
var
  Gate: TServiceOperationGate;
begin
  Gate := TServiceOperationGate.Create;
  try
    Assert.IsTrue(Gate.TryEnterService(srApache));
    Assert.IsFalse(Gate.TryEnterMaintenance);
    Gate.LeaveService(srMariaDb);
    Assert.IsTrue(Gate.IsBusy, 'Wrong role must not release the gate.');
    Assert.IsFalse(Gate.TryEnterService(srMariaDb));
    Gate.LeaveService(srApache);
    Assert.IsFalse(Gate.IsBusy);
    Assert.IsTrue(Gate.TryEnterMaintenance);
    Gate.LeaveService(srApache);
    Assert.IsTrue(Gate.IsMaintenance, 'Service leave must not release maintenance ownership.');
    Assert.IsFalse(Gate.TryEnterService(srMariaDb));
    Gate.LeaveMaintenance;
    Assert.IsFalse(Gate.IsBusy);
    Assert.IsTrue(Gate.TryEnterService(srMariaDb));
    Gate.LeaveService(srMariaDb);
  finally
    Gate.Free;
  end;
end;

procedure TBR05ExtraTests.BR05_SameVersionSelectionNoChange;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  SameTxn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('x01');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      SameTxn := TPhpSwitchTransaction.Create(Harness.Paths, Harness.Config, 'php83', 'php83');
      try
        Harness.Wire(SameTxn);
        Harness.StopCount := 0;
        Harness.StartCount := 0;
        Report := SameTxn.Execute;
        Assert.IsTrue(Report.Success);
        Assert.IsFalse(Report.Changed);
        Assert.AreEqual(0, Harness.StopCount);
        Assert.AreEqual(0, Harness.StartCount);
        Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Harness.Paths)));
      finally
        SameTxn.Free;
      end;
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05ExtraTests.BR05_MissingApacheModuleRejected;
var
  Root: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  ErrorMessage: string;
begin
  Root := BR05NewRoot('x02');
  Config := TUniWampConfig.Create;
  try
    Paths := BR05Paths(Root);
    Config.SetDefaults(Paths);
    BR05Write(TPath.Combine(Paths.PhpDir, 'php84\php.exe'), 'exe');
    Assert.IsFalse(ValidatePhpInstallationCandidate(Paths, Config, 'php84', '', ErrorMessage));
    Assert.IsTrue(Pos('module', LowerCase(ErrorMessage)) > 0, ErrorMessage);
  finally
    Config.Free;
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05ExtraTests.BR05_ConfigNotWritableRejected;
var
  Root: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  ErrorMessage: string;
begin
  Root := BR05NewRoot('x03');
  Config := TUniWampConfig.Create;
  try
    Paths := BR05Paths(Root);
    Assert.IsFalse(ValidatePhpInstallationCandidate(Paths, Config, 'php84', '', ErrorMessage));
    Assert.IsTrue(Pos('not writable', LowerCase(ErrorMessage)) > 0, ErrorMessage);
  finally
    Config.Free;
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05ExtraTests.BR05_PreviouslyStoppedApacheNotStarted;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('x04');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.WasRunning := False;
      Harness.FailSave := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.RolledBack);
      Assert.IsTrue(Report.RollbackComplete, Report.SecondaryError);
      Assert.AreEqual(0, Harness.StopCount);
      Assert.AreEqual(0, Harness.StartCount);
      Assert.IsFalse(Harness.WasRunning);
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05ExtraTests.BR05_PreviouslyRunningApacheRestoredOnFailure;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
begin
  Root := BR05NewRoot('x05');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.WasRunning := True;
      Harness.FailSave := True;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.RollbackComplete, Report.SecondaryError);
      Assert.AreEqual(1, Harness.StopCount);
      Assert.AreEqual(1, Harness.StartCount);
      Assert.IsTrue(Harness.WasRunning);
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05ExtraTests.BR05_CancellationAfterSaveRollsBack;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
  PreviousHandler: TPhpSwitchPhaseEvent;
begin
  Root := BR05NewRoot('x06');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      Harness.CancelNow := False;
      PreviousHandler := Txn.AfterPhase;
      Txn.AfterPhase := procedure(const Phase: string; var StopNow: Boolean)
      begin
        if Phase = 'saved' then
          Harness.CancelNow := True;
        PreviousHandler(Phase, StopNow);
      end;
      Report := Txn.Execute;
      Assert.IsFalse(Report.Success);
      Assert.IsTrue(Report.Cancelled);
      Assert.IsTrue(Report.RolledBack);
      Assert.IsTrue(Report.RollbackComplete, Report.SecondaryError);
      Assert.AreEqual('php83', Harness.Config.SelectedPhpVersion);
      Assert.AreEqual('old config', BR05Read(Harness.Paths.AppConfigFile));
      Assert.AreEqual('old php', BR05Read(TPath.Combine(Harness.Paths.GeneratedConfigDir, 'php.ini')));
      Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Harness.Paths)));
      Assert.IsTrue(Harness.WasRunning);
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05ExtraTests.BR05_SnapshotMissingRejected;
var
  Root: string;
  Paths: TAppPaths;
  RestoreDir: string;
  Report: TRecoveryReport;
  ErrorMessage: string;
  Ok: Boolean;
begin
  Root := BR05NewRoot('x07');
  try
    Paths := BR05Paths(Root);
    RestoreDir := TPath.Combine(Paths.UpdatesDir, 'stage-restore');
    BR05Write(TPath.Combine(RestoreDir, 'app.bin'), 'keep me');
    Assert.IsFalse(VerifySnapshotInventory(TPath.Combine(Paths.UpdatesDir, 'rollback\missing'), ErrorMessage));
    Ok := RestoreSnapshotTransaction(Paths,
      TPath.Combine(Paths.UpdatesDir, 'rollback\missing'), RestoreDir, Report, ErrorMessage);
    Assert.IsFalse(Ok);
    Assert.AreEqual('keep me', BR05Read(TPath.Combine(RestoreDir, 'app.bin')));
    Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05ExtraTests.BR05_SnapshotIncompleteRejected;
var
  Root: string;
  Paths: TAppPaths;
  SourceDir: string;
  SnapshotDir: string;
  RestoreDir: string;
  Report: TRecoveryReport;
  ErrorMessage: string;
  Ok: Boolean;
begin
  Root := BR05NewRoot('x08');
  try
    Paths := BR05Paths(Root);
    SourceDir := TPath.Combine(Paths.UpdatesDir, 'stage-old');
    SnapshotDir := TPath.Combine(Paths.UpdatesDir, 'rollback\snap');
    RestoreDir := TPath.Combine(Paths.UpdatesDir, 'stage-restore');
    BR05Write(TPath.Combine(SourceDir, 'a.bin'), 'A');
    BR05Write(TPath.Combine(SourceDir, 'b.bin'), 'B');
    BR05Write(TPath.Combine(RestoreDir, 'a.bin'), 'keep me');
    Assert.IsTrue(CreateVerifiedSnapshot(SourceDir, SnapshotDir, ErrorMessage), ErrorMessage);
    TFile.Delete(TPath.Combine(SnapshotDir, 'b.bin'));
    Assert.IsFalse(VerifySnapshotInventory(SnapshotDir, ErrorMessage));
    Ok := RestoreSnapshotTransaction(Paths, SnapshotDir, RestoreDir, Report, ErrorMessage);
    Assert.IsFalse(Ok);
    Assert.AreEqual('keep me', BR05Read(TPath.Combine(RestoreDir, 'a.bin')));
    Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05ExtraTests.BR05_RestoreCreatesAbsentDestination;
var
  Root: string;
  Paths: TAppPaths;
  SourceDir: string;
  SnapshotDir: string;
  RestoreDir: string;
  Report: TRecoveryReport;
  ErrorMessage: string;
  Ok: Boolean;
begin
  Root := BR05NewRoot('x09');
  try
    Paths := BR05Paths(Root);
    SourceDir := TPath.Combine(Paths.UpdatesDir, 'stage-old');
    SnapshotDir := TPath.Combine(Paths.UpdatesDir, 'rollback\snap');
    RestoreDir := TPath.Combine(Paths.UpdatesDir, 'stage-restore');
    BR05Write(TPath.Combine(SourceDir, 'app.bin'), 'original');
    Assert.IsTrue(CreateVerifiedSnapshot(SourceDir, SnapshotDir, ErrorMessage), ErrorMessage);
    Assert.IsFalse(TDirectory.Exists(RestoreDir));
    Ok := RestoreSnapshotTransaction(Paths, SnapshotDir, RestoreDir, Report, ErrorMessage);
    Assert.IsTrue(Ok, ErrorMessage);
    Assert.AreEqual('original', BR05Read(TPath.Combine(RestoreDir, 'app.bin')));
    Assert.IsTrue(TDirectory.Exists(SnapshotDir));
    Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05ExtraTests.BR05_RestoreOverlapRejected;
var
  Root: string;
  Paths: TAppPaths;
  SnapshotDir: string;
  ErrorMessage: string;
begin
  Root := BR05NewRoot('x10');
  try
    Paths := BR05Paths(Root);
    SnapshotDir := TPath.Combine(Paths.UpdatesDir, 'rollback\snap');
    Assert.IsFalse(ValidateRestorePathContainment(Paths, SnapshotDir, SnapshotDir, ErrorMessage));
    Assert.IsTrue(Pos('overlap', LowerCase(ErrorMessage)) > 0, ErrorMessage);
    ErrorMessage := '';
    Assert.IsFalse(ValidateRestorePathContainment(Paths, SnapshotDir,
      TPath.Combine(SnapshotDir, 'child'), ErrorMessage));
    Assert.IsTrue(Pos('overlap', LowerCase(ErrorMessage)) > 0, ErrorMessage);
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05ExtraTests.BR05_ForeignBackupDirectoryPreserved;
var
  Root: string;
  Paths: TAppPaths;
  StagingDir: string;
  TargetDir: string;
  BackupRoot: string;
  BackupDir: string;
  ErrorMessage: string;
  Ok: Boolean;
begin
  Root := BR05NewRoot('x11');
  try
    Paths := BR05Paths(Root);
    StagingDir := TPath.Combine(Paths.UpdatesDir, 'stage-new');
    TargetDir := TPath.Combine(Paths.RuntimeDir, 'php-current');
    BackupRoot := TPath.Combine(Paths.UpdatesDir, 'backup');
    BR05Write(TPath.Combine(StagingDir, 'php.ini'), 'new php');
    BR05Write(TPath.Combine(TargetDir, 'php.ini'), 'old php');
    BR05Write(TPath.Combine(BackupRoot, 'foreign\keep.txt'), 'foreign data');
    Ok := PromoteStagedDirectoryJournaled(Paths, StagingDir, TargetDir, BackupRoot,
      False, BackupDir, ErrorMessage);
    Assert.IsTrue(Ok, ErrorMessage);
    Assert.AreEqual('foreign data', BR05Read(TPath.Combine(BackupRoot, 'foreign\keep.txt')));
    Assert.AreEqual('new php', BR05Read(TPath.Combine(TargetDir, 'php.ini')));
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05ExtraTests.BR05_RecoveryMetadataSecretFree;
var
  Root: string;
  Paths: TAppPaths;
  Raw: string;
begin
  Root := BR05NewRoot('x12');
  try
    Paths := BR05Paths(Root);
    BR05MakeJournal(Paths, rotPhpSwitch, 'prepared', Paths.GeneratedConfigDir,
      TPath.Combine(Paths.ConfigDir, 'generated.stage-a'), '', '');
    Raw := BR05Read(RecoveryJournalPath(Paths));
    Assert.IsTrue(Pos('password', LowerCase(Raw)) = 0, Raw);
    Assert.IsTrue(Pos('secret', LowerCase(Raw)) = 0, Raw);
    Assert.IsTrue(Pos('old config', LowerCase(Raw)) = 0, Raw);
  finally
    BR05RemoveRoot(Root);
  end;
end;

procedure TBR05ExtraTests.BR05_ConcurrentMaintenanceRejected;
var
  Gate: TServiceOperationGate;
begin
  Gate := TServiceOperationGate.Create;
  try
    Assert.IsTrue(Gate.TryEnterMaintenance);
    Assert.IsFalse(Gate.TryEnterMaintenance);
    Assert.IsFalse(Gate.TryEnterService(srApache));
    Gate.LeaveMaintenance;
    Assert.IsFalse(Gate.IsBusy);
    Assert.IsTrue(Gate.TryEnterMaintenance);
    Gate.LeaveMaintenance;
  finally
    Gate.Free;
  end;
end;

procedure TBR05ExtraTests.BR05_UserDataPreservedDuringSwitch;
var
  Root: string;
  Harness: TPhpHarness;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
  UserFile: string;
  ProjectFile: string;
begin
  Root := BR05NewRoot('x13');
  try
    Report := PreparePhpHarness(Root, Harness, Txn);
    try
      UserFile := TPath.Combine(Root, 'www\project\index.php');
      ProjectFile := TPath.Combine(Root, 'projects\demo\data.txt');
      BR05Write(UserFile, 'user data');
      BR05Write(ProjectFile, 'project data');
      Report := Txn.Execute;
      Assert.IsTrue(Report.Success, Report.PrimaryError);
      Assert.AreEqual('user data', BR05Read(UserFile));
      Assert.AreEqual('project data', BR05Read(ProjectFile));
    finally
      Txn.Free;
      Harness.Free;
    end;
  finally
    BR05RemoveRoot(Root);
  end;
end;

{ BR05-R1: atomic file collaborators and recovery integrity }

const
  R1ErrUnableToRemoveReplaced = 1175;
  R1ErrUnableToMoveReplacement = 1176;

var
  R1ReplaceCalls: Integer;
  R1ReplaceMode: Integer; { 0 success, 1 fail }
  R1ReplaceError: Integer;
  R1ReplaceFlags: DWORD;
  R1ReplaceBackupName: string;
  R1ReplaceBackupWasNil: Boolean;
  R1ReplaceExcludeWasNil: Boolean;
  R1ReplaceReservedWasNil: Boolean;
  R1MoveCalls: Integer;
  R1MoveMode: Integer; { 0 success, 1 fail }
  R1MoveError: Integer;
  R1MoveFlags: DWORD;

procedure R1ResetFakeState;
begin
  R1ReplaceCalls := 0;
  R1ReplaceMode := 0;
  R1ReplaceError := 0;
  R1ReplaceFlags := 0;
  R1ReplaceBackupName := '';
  R1ReplaceBackupWasNil := True;
  R1ReplaceExcludeWasNil := True;
  R1ReplaceReservedWasNil := True;
  R1MoveCalls := 0;
  R1MoveMode := 0;
  R1MoveError := 0;
  R1MoveFlags := 0;
end;

function R1FakeReplaceFile(ReplacedFileName, ReplacementFileName, BackupFileName: PChar;
  ReplaceFlags: DWORD; Exclude, Reserved: Pointer): BOOL; stdcall;
var
  Target: string;
  Source: string;
  Backup: string;
  ReplacedAttributes: TFileAttributes;
begin
  Inc(R1ReplaceCalls);
  R1ReplaceFlags := ReplaceFlags;
  R1ReplaceExcludeWasNil := Exclude = nil;
  R1ReplaceReservedWasNil := Reserved = nil;
  if BackupFileName <> nil then
  begin
    R1ReplaceBackupName := BackupFileName;
    R1ReplaceBackupWasNil := False;
  end
  else
  begin
    R1ReplaceBackupName := '';
    R1ReplaceBackupWasNil := True;
  end;
  if R1ReplaceMode = 1 then
  begin
    SetLastError(R1ReplaceError);
    Exit(False);
  end;
  Target := ReplacedFileName;
  Source := ReplacementFileName;
  if BackupFileName <> nil then
  begin
    Backup := BackupFileName;
    TFile.Copy(Target, Backup, True);
  end;
  ReplacedAttributes := TFile.GetAttributes(Target);
  TFile.Delete(Target);
  TFile.Move(Source, Target);
  TFile.SetAttributes(Target, ReplacedAttributes);
  Result := True;
end;

function R1FakeMoveFileEx(ExistingFileName, NewFileName: PChar; Flags: DWORD): BOOL; stdcall;
begin
  Inc(R1MoveCalls);
  R1MoveFlags := Flags;
  if R1MoveMode = 1 then
  begin
    SetLastError(R1MoveError);
    Exit(False);
  end;
  TFile.Move(ExistingFileName, NewFileName);
  Result := True;
end;

function R1FakeFlushFail(FileHandle: THandle): BOOL; stdcall;
begin
  SetLastError(29);
  Result := False;
end;

function R1EmulatedReplaceFile(ReplacedFileName, ReplacementFileName, BackupFileName: PChar;
  ReplaceFlags: DWORD; Exclude, Reserved: Pointer): BOOL; stdcall;
var
  Target: string;
  Source: string;
  Backup: string;
  ReplacedAttributes: TFileAttributes;
begin
  Result := False;
  Target := ReplacedFileName;
  Source := ReplacementFileName;
  try
    if not TFile.Exists(Target) then
    begin
      SetLastError(ERROR_FILE_NOT_FOUND);
      Exit;
    end;
    if not TFile.Exists(Source) then
    begin
      SetLastError(ERROR_FILE_NOT_FOUND);
      Exit;
    end;
    if BackupFileName <> nil then
    begin
      Backup := BackupFileName;
      TFile.Copy(Target, Backup, True);
    end;
    ReplacedAttributes := TFile.GetAttributes(Target);
    TFile.Delete(Target);
    TFile.Move(Source, Target);
    TFile.SetAttributes(Target, ReplacedAttributes);
    Result := True;
  except
    SetLastError(ERROR_GEN_FAILURE);
    Result := False;
  end;
end;

procedure R1InstallTestPlatform;
begin
  ResetAtomicFilePlatformToDefaults;
  AtomicFileReplaceFileFn := R1EmulatedReplaceFile;
end;

procedure R1RaiseWriteFailure(const FileName, Content: string; Encoding: TEncoding);
begin
  TFile.WriteAllText(FileName, 'partial', Encoding);
  raise EStreamError.Create('injected temporary write failure');
end;

procedure R1ClearReadOnly(const Root: string);
var
  Item: string;
  Attributes: TFileAttributes;
begin
  if not TDirectory.Exists(Root) then
    Exit;
  for Item in TDirectory.GetFiles(Root, '*', TSearchOption.soAllDirectories) do
  begin
    Attributes := TFile.GetAttributes(Item);
    if TFileAttribute.faReadOnly in Attributes then
      TFile.SetAttributes(Item, Attributes - [TFileAttribute.faReadOnly]);
  end;
end;

function R1NewRoot(const Tag: string): string;
begin
  Result := TPath.Combine(TPath.GetTempPath, 'uniwamp-br05r1-' + Tag + '-' +
    GUIDToString(TGUID.NewGuid));
  TDirectory.CreateDirectory(Result);
end;

procedure R1RemoveRoot(const Root: string);
begin
  try
    if TDirectory.Exists(Root) then
    begin
      R1ClearReadOnly(Root);
      TDirectory.Delete(Root, True);
    end;
  except
    { best-effort cleanup of the disposable test root }
  end;
end;

{ TBR05R1AtomicFileTests }

procedure TBR05R1AtomicFileTests.Setup;
begin
  FRoot := R1NewRoot('atomic');
  R1ResetFakeState;
  R1InstallTestPlatform;
  AtomicFileReplaceFileFn := R1FakeReplaceFile;
  AtomicFileMoveFileExFn := R1FakeMoveFileEx;
end;

procedure TBR05R1AtomicFileTests.TearDown;
begin
  R1ResetFakeState;
  R1InstallTestPlatform;
  R1RemoveRoot(FRoot);
end;

function TBR05R1AtomicFileTests.TargetFile: string;
begin
  Result := TPath.Combine(FRoot, 'target.txt');
end;

function TBR05R1AtomicFileTests.TempFilesOfTarget: TArray<string>;
var
  BaseName: string;
  Candidate: string;
  List: TStringList;
  I: Integer;
begin
  Result := nil;
  BaseName := TPath.GetFileName(TargetFile);
  List := TStringList.Create;
  try
    for Candidate in TDirectory.GetFiles(FRoot) do
      if TPath.GetFileName(Candidate).StartsWith(BaseName + '.') and
         TPath.GetFileName(Candidate).EndsWith('.tmp') then
        List.Add(Candidate);
    SetLength(Result, List.Count);
    for I := 0 to List.Count - 1 do
      Result[I] := List[I];
  finally
    List.Free;
  end;
end;

procedure TBR05R1AtomicFileTests.InstallFakes;
begin
  R1ResetFakeState;
  R1InstallTestPlatform;
  AtomicFileReplaceFileFn := R1FakeReplaceFile;
  AtomicFileMoveFileExFn := R1FakeMoveFileEx;
end;

procedure TBR05R1AtomicFileTests.AssertNoTempFiles;
begin
  Assert.AreEqual(0, Length(TempFilesOfTarget), 'No temporary staging file may remain.');
end;

procedure TBR05R1AtomicFileTests.R1_T01_WriteCreatesTargetWithExactContent;
begin
  AtomicWriteTextFile(TargetFile, 'hello'#13#10'world', TEncoding.UTF8);
  Assert.IsTrue(TFile.Exists(TargetFile));
  Assert.AreEqual('hello'#13#10'world', TFile.ReadAllText(TargetFile, TEncoding.UTF8));
  Assert.AreEqual(1, R1MoveCalls, 'A missing destination is created through MoveFileEx.');
  Assert.AreEqual(0, R1ReplaceCalls, 'ReplaceFile is not used when the destination is absent.');
end;

procedure TBR05R1AtomicFileTests.R1_T02_WriteOverwritesExistingTarget;
begin
  BR05Write(TargetFile, 'original');
  AtomicWriteTextFile(TargetFile, 'replacement', TEncoding.UTF8);
  Assert.AreEqual('replacement', TFile.ReadAllText(TargetFile, TEncoding.UTF8));
  Assert.AreEqual(1, R1ReplaceCalls);
  Assert.AreEqual(0, R1MoveCalls, 'Existing destinations never move over the target.');
  AssertNoTempFiles;
end;

procedure TBR05R1AtomicFileTests.R1_T03_WriteCreatesMissingDirectories;
var
  Nested: string;
begin
  Nested := TPath.Combine(FRoot, 'a\b\c\nested.txt');
  AtomicWriteTextFile(Nested, 'nested', TEncoding.UTF8);
  Assert.IsTrue(TFile.Exists(Nested));
  Assert.AreEqual('nested', TFile.ReadAllText(Nested, TEncoding.UTF8));
end;

procedure TBR05R1AtomicFileTests.R1_T04_WriteLeavesNoTemporaryFiles;
begin
  BR05Write(TargetFile, 'original');
  AtomicWriteTextFile(TargetFile, 'replacement', TEncoding.UTF8);
  AssertNoTempFiles;
  Assert.AreEqual('replacement', TFile.ReadAllText(TargetFile, TEncoding.UTF8));
end;

procedure TBR05R1AtomicFileTests.R1_T05_FlushFailureKeepsTargetAbsentAndRemovesTemp;
var
  Caught: Boolean;
  ErrorCode: Cardinal;
begin
  AtomicFileFlushFileBuffersFn := R1FakeFlushFail;
  Caught := False;
  ErrorCode := 0;
  try
    try
      AtomicWriteTextFile(TargetFile, 'content', TEncoding.UTF8);
      Assert.Fail('Flush failure must raise.');
    except
      on E: EOSError do
      begin
        Caught := True;
        ErrorCode := E.ErrorCode;
      end;
    end;
  finally
    InstallFakes;
  end;
  Assert.IsTrue(Caught, 'Flush failure must raise an OS error.');
  Assert.AreEqual(Cardinal(29), ErrorCode);
  Assert.IsFalse(TFile.Exists(TargetFile), 'The destination must not be created on flush failure.');
  AssertNoTempFiles;
  Assert.AreEqual(0, R1ReplaceCalls);
  Assert.AreEqual(0, R1MoveCalls);
end;

procedure TBR05R1AtomicFileTests.R1_T06_ReplacePreservesTargetAttributes;
var
  Attributes: TFileAttributes;
begin
  BR05Write(TargetFile, 'original');
  TFile.SetAttributes(TargetFile, TFile.GetAttributes(TargetFile) + [TFileAttribute.faHidden]);
  try
    AtomicWriteTextFile(TargetFile, 'replacement', TEncoding.UTF8);
    Assert.AreEqual('replacement', TFile.ReadAllText(TargetFile, TEncoding.UTF8));
    Attributes := TFile.GetAttributes(TargetFile);
    Assert.IsTrue(TFileAttribute.faHidden in Attributes,
      'ReplaceFile must preserve destination attributes.');
    Assert.AreEqual(1, R1ReplaceCalls);
    Assert.AreEqual(0, R1MoveCalls);
  finally
    if TFile.Exists(TargetFile) then
      TFile.SetAttributes(TargetFile, TFile.GetAttributes(TargetFile) - [TFileAttribute.faHidden]);
  end;
end;

procedure TBR05R1AtomicFileTests.R1_T07_MissingTargetCreatedThroughMoveFileEx;
var
  SourceFileName: string;
begin
  SourceFileName := TargetFile + '.new';
  BR05Write(SourceFileName, 'new content');
  AtomicReplaceFile(SourceFileName, TargetFile, '');
  Assert.IsTrue(TFile.Exists(TargetFile));
  Assert.AreEqual('new content', TFile.ReadAllText(TargetFile, TEncoding.UTF8));
  Assert.AreEqual(1, R1MoveCalls);
  Assert.AreEqual(0, R1ReplaceCalls);
  Assert.AreEqual(DWORD(MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH), R1MoveFlags);
end;

procedure TBR05R1AtomicFileTests.R1_T08_ReplaceUsesReplaceFileForExistingTarget;
begin
  BR05Write(TargetFile, 'original');
  AtomicWriteTextFile(TargetFile, 'replacement', TEncoding.UTF8, TargetFile + '.bak');
  Assert.AreEqual(1, R1ReplaceCalls, 'Existing destination must go through ReplaceFile.');
  Assert.AreEqual(0, R1MoveCalls, 'The unsafe MoveFileEx fallback must not exist.');
  Assert.AreEqual(DWORD(REPLACEFILE_WRITE_THROUGH), R1ReplaceFlags);
  Assert.IsTrue(R1ReplaceExcludeWasNil and R1ReplaceReservedWasNil,
    'Exclude and Reserved must be nil.');
  Assert.IsFalse(R1ReplaceBackupWasNil);
  Assert.AreEqual(TargetFile + '.bak', R1ReplaceBackupName);
  Assert.IsTrue(TFile.Exists(TargetFile + '.bak'));
  Assert.AreEqual('original', TFile.ReadAllText(TargetFile + '.bak', TEncoding.UTF8));
  Assert.AreEqual('replacement', TFile.ReadAllText(TargetFile, TEncoding.UTF8));
end;

procedure TBR05R1AtomicFileTests.R1_T09_AccessDeniedPreservesOriginalTargetAndError;
var
  Caught: Boolean;
  ErrorCode: Cardinal;
  MessageText: string;
begin
  BR05Write(TargetFile, 'original');
  R1ReplaceMode := 1;
  R1ReplaceError := ERROR_ACCESS_DENIED;
  Caught := False;
  ErrorCode := 0;
  MessageText := '';
  try
    AtomicWriteTextFile(TargetFile, 'replacement', TEncoding.UTF8);
    Assert.Fail('Access denied must raise.');
  except
    on E: EAtomicFileError do
    begin
      Caught := True;
      ErrorCode := E.ErrorCode;
      MessageText := E.Message;
    end;
  end;
  Assert.IsTrue(Caught);
  Assert.AreEqual(Cardinal(ERROR_ACCESS_DENIED), ErrorCode, 'Original OS error must be preserved.');
  Assert.IsTrue(MessageText.Contains('Win32 error 5'), 'Message must name the original error.');
  Assert.AreEqual('original', TFile.ReadAllText(TargetFile, TEncoding.UTF8));
  Assert.AreEqual(1, R1ReplaceCalls);
  Assert.AreEqual(0, R1MoveCalls, 'A denied ReplaceFile must not fall back to MoveFileEx.');
  AssertNoTempFiles;
end;

procedure TBR05R1AtomicFileTests.R1_T10_SharingViolationPreservesTarget;
var
  Caught: Boolean;
  ErrorCode: Cardinal;
begin
  BR05Write(TargetFile, 'original');
  R1ReplaceMode := 1;
  R1ReplaceError := ERROR_SHARING_VIOLATION;
  Caught := False;
  ErrorCode := 0;
  try
    AtomicWriteTextFile(TargetFile, 'replacement', TEncoding.UTF8);
    Assert.Fail('Sharing violation must raise.');
  except
    on E: EAtomicFileError do
    begin
      Caught := True;
      ErrorCode := E.ErrorCode;
    end;
  end;
  Assert.IsTrue(Caught);
  Assert.AreEqual(Cardinal(ERROR_SHARING_VIOLATION), ErrorCode);
  Assert.IsTrue(TFile.Exists(TargetFile));
  Assert.AreEqual('original', TFile.ReadAllText(TargetFile, TEncoding.UTF8));
  Assert.AreEqual(0, R1MoveCalls);
  AssertNoTempFiles;
end;

procedure TBR05R1AtomicFileTests.R1_T11_ConcurrentConflictPreservesTargetAndError;
var
  Caught: Boolean;
  ErrorCode: Cardinal;
begin
  BR05Write(TargetFile, 'original');
  R1ReplaceMode := 1;
  R1ReplaceError := R1ErrUnableToMoveReplacement;
  Caught := False;
  ErrorCode := 0;
  try
    AtomicWriteTextFile(TargetFile, 'replacement', TEncoding.UTF8, TargetFile + '.bak');
    Assert.Fail('Concurrent replacement conflict must raise.');
  except
    on E: EAtomicFileError do
    begin
      Caught := True;
      ErrorCode := E.ErrorCode;
    end;
  end;
  Assert.IsTrue(Caught);
  Assert.AreEqual(Cardinal(R1ErrUnableToMoveReplacement), ErrorCode);
  Assert.AreEqual('original', TFile.ReadAllText(TargetFile, TEncoding.UTF8));
  Assert.IsFalse(TFile.Exists(TargetFile + '.bak'), 'No backup is produced by a failed ReplaceFile.');
  Assert.AreEqual(0, R1MoveCalls);
  AssertNoTempFiles;
end;

procedure TBR05R1AtomicFileTests.R1_T12_ReplacementFailureCleansStagingAndKeepsTarget;
var
  SourceFileName: string;
  Caught: Boolean;
begin
  BR05Write(TargetFile, 'original');
  SourceFileName := TargetFile + '.staging';
  BR05Write(SourceFileName, 'replacement');
  R1ReplaceMode := 1;
  R1ReplaceError := R1ErrUnableToRemoveReplaced;
  Caught := False;
  try
    AtomicReplaceFile(SourceFileName, TargetFile, '');
    Assert.Fail('Replacement failure must raise.');
  except
    on E: EAtomicFileError do
    begin
      Caught := True;
      Assert.AreEqual(Cardinal(R1ErrUnableToRemoveReplaced), E.ErrorCode);
    end;
  end;
  Assert.IsTrue(Caught);
  Assert.IsFalse(TFile.Exists(SourceFileName), 'The staging file must be cleaned after failure.');
  Assert.AreEqual('original', TFile.ReadAllText(TargetFile, TEncoding.UTF8));
  Assert.AreEqual(0, R1MoveCalls);
end;

procedure TBR05R1AtomicFileTests.R1_T13_CleanupFailureReportedWithoutLosingOriginalError;
var
  SourceFileName: string;
  Caught: Boolean;
  ErrorCode: Cardinal;
  MessageText: string;
begin
  BR05Write(TargetFile, 'original');
  SourceFileName := TargetFile + '.readonly-staging';
  BR05Write(SourceFileName, 'replacement');
  TFile.SetAttributes(SourceFileName, TFile.GetAttributes(SourceFileName) + [TFileAttribute.faReadOnly]);
  R1ReplaceMode := 1;
  R1ReplaceError := ERROR_ACCESS_DENIED;
  Caught := False;
  ErrorCode := 0;
  MessageText := '';
  try
    AtomicReplaceFile(SourceFileName, TargetFile, '');
    Assert.Fail('Replacement failure must raise.');
  except
    on E: EAtomicFileError do
    begin
      Caught := True;
      ErrorCode := E.ErrorCode;
      MessageText := E.Message;
    end;
  end;
  Assert.IsTrue(Caught);
  Assert.AreEqual(Cardinal(ERROR_ACCESS_DENIED), ErrorCode,
    'Original error must survive a cleanup failure.');
  Assert.IsTrue(MessageText.Contains('cleanup failed'), 'Cleanup failure must be reported.');
  Assert.IsTrue(TFile.Exists(SourceFileName), 'The undeletable staging file remains visible.');
  Assert.AreEqual('original', TFile.ReadAllText(TargetFile, TEncoding.UTF8));
end;

procedure TBR05R1AtomicFileTests.R1_T14_BackupWrittenOnlyByReplaceFile;
var
  BackupFile: string;
begin
  BackupFile := TargetFile + '.bak';
  BR05Write(TargetFile, 'protected-original');
  { Failure: the collaborator never runs its backup step, and no other copy appears. }
  R1ReplaceMode := 1;
  R1ReplaceError := ERROR_ACCESS_DENIED;
  try
    AtomicWriteTextFile(TargetFile, 'replacement', TEncoding.UTF8, BackupFile);
    Assert.Fail('Access denied must raise.');
  except
    on E: EAtomicFileError do
      Assert.AreEqual(Cardinal(ERROR_ACCESS_DENIED), E.ErrorCode);
  end;
  Assert.IsFalse(TFile.Exists(BackupFile), 'No backup may be created outside ReplaceFile.');
  { Success: the backup argument is handed to ReplaceFile, which owns backup creation. }
  R1ReplaceMode := 0;
  AtomicWriteTextFile(TargetFile, 'replacement', TEncoding.UTF8, BackupFile);
  Assert.AreEqual(2, R1ReplaceCalls);
  Assert.AreEqual(BackupFile, R1ReplaceBackupName);
  Assert.AreEqual('protected-original', TFile.ReadAllText(BackupFile, TEncoding.UTF8));
  AssertNoTempFiles;
end;

procedure TBR05R1AtomicFileTests.R1_T15_RetryAfterFailedReplacementRecovers;
var
  Caught: Boolean;
begin
  BR05Write(TargetFile, 'original');
  R1ReplaceMode := 1;
  R1ReplaceError := ERROR_ACCESS_DENIED;
  Caught := False;
  try
    AtomicWriteTextFile(TargetFile, 'first attempt', TEncoding.UTF8);
    Assert.Fail('First attempt must fail.');
  except
    on E: EAtomicFileError do
      Caught := True;
  end;
  Assert.IsTrue(Caught);
  Assert.AreEqual('original', TFile.ReadAllText(TargetFile, TEncoding.UTF8));
  AssertNoTempFiles;
  R1ReplaceMode := 0;
  AtomicWriteTextFile(TargetFile, 'second attempt', TEncoding.UTF8);
  Assert.AreEqual('second attempt', TFile.ReadAllText(TargetFile, TEncoding.UTF8));
  Assert.AreEqual(2, R1ReplaceCalls);
  Assert.AreEqual(0, R1MoveCalls);
  AssertNoTempFiles;
end;

procedure TBR05R1AtomicFileTests.R1_P01_NativeApisAreTheProductionDefault;
begin
  try
    ResetAtomicFilePlatformToDefaults;
    Assert.IsTrue(AtomicFilePlatformUsesNativeApis,
      'Production defaults must bind ReplaceFile, MoveFileEx and FlushFileBuffers.');
    AtomicFileWriteTextAndFlushFn := R1RaiseWriteFailure;
  finally
    R1InstallTestPlatform;
  end;
end;

{ TBR05R1RegressionTests }

procedure TBR05R1RegressionTests.Setup;
begin
  FRoot := R1NewRoot('regression');
  R1InstallTestPlatform;
end;

procedure TBR05R1RegressionTests.TearDown;
begin
  R1InstallTestPlatform;
  R1RemoveRoot(FRoot);
end;

function TBR05R1RegressionTests.Root: string;
begin
  Result := FRoot;
end;

procedure TBR05R1RegressionTests.R1_R01_FirstTimePromotionRollbackRemovesNewTarget;
var
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Txn: TPhpSwitchTransaction;
  Report: TPhpSwitchReport;
  SaveReached: Boolean;
begin
  Paths := BR05Paths(Root);
  if TDirectory.Exists(Paths.GeneratedConfigDir) then
    TDirectory.Delete(Paths.GeneratedConfigDir, True);
  BR05Write(Paths.AppConfigFile, 'old config');
  SaveReached := False;
  Config := TUniWampConfig.Create;
  Config.SelectedPhpVersion := 'php82';
  Txn := TPhpSwitchTransaction.Create(Paths, Config, 'php82', 'php83');
  try
    Txn.ValidateCandidate := function(const CandidateVersion, CandidateDir: string;
      out ErrorMessage: string): Boolean
    begin
      ErrorMessage := '';
      Result := True;
    end;
    Txn.StageGeneration := function(const StagingDir: string;
      out ErrorMessage: string): Boolean
    begin
      ErrorMessage := '';
      TDirectory.CreateDirectory(StagingDir);
      BR05Write(TPath.Combine(StagingDir, 'php.ini'), 'new php');
      Result := True;
    end;
    Txn.ValidateStaged := function(const DirectoryName: string;
      out ErrorMessage: string): Boolean
    begin
      ErrorMessage := '';
      Result := TFile.Exists(TPath.Combine(DirectoryName, 'php.ini'));
    end;
    Txn.CopyConfigurationBackup := function(const StagedDir, DestinationDir, PreviousDir: string;
      out ErrorMessage: string): Boolean
    begin
      ErrorMessage := '';
      Result := True;
    end;
    Txn.SaveConfiguration := function(out ErrorMessage: string): Boolean
    begin
      ErrorMessage := '';
      SaveReached := True;
      Config.SelectedPhpVersion := 'php83';
      BR05Write(Paths.AppConfigFile, 'new config');
      Result := True;
    end;
    Txn.VerifySelection := function(const ExpectedVersion: string;
      out ErrorMessage: string): Boolean
    begin
      ErrorMessage := '';
      Result := SameText(Config.SelectedPhpVersion, ExpectedVersion);
    end;
    Txn.RestoreConfigurationBackup := function(const StagedDir, DestinationDir, PreviousDir: string;
      out ErrorMessage: string): Boolean
    begin
      ErrorMessage := '';
      Config.SelectedPhpVersion := 'php82';
      BR05Write(Paths.AppConfigFile, 'old config');
      Result := True;
    end;
    Txn.IsApacheRunning := function: Boolean
    begin
      Result := False;
    end;
    Txn.StopApache := function(out ErrorMessage: string): Boolean
    begin
      ErrorMessage := '';
      Result := True;
    end;
    Txn.StartApache := function(out ErrorMessage: string): Boolean
    begin
      ErrorMessage := '';
      Result := True;
    end;
    Txn.WaitApacheReady := function(out ErrorMessage: string): Boolean
    begin
      ErrorMessage := '';
      Result := True;
    end;
    { Post-promotion verification fails after the first-time promotion succeeded. }
    Txn.VerifyPromoted := function(const DirectoryName: string;
      out ErrorMessage: string): Boolean
    begin
      ErrorMessage := 'injected post-promotion verification failure';
      Result := False;
    end;
    Report := Txn.Execute;
  finally
    Txn.Free;
    Config.Free;
  end;
  Assert.IsTrue(SaveReached, 'Precondition: the transaction reached configuration save.');
  Assert.IsTrue(Report.RolledBack, Report.PrimaryError);
  Assert.IsFalse(Report.RecoveryRequired, 'Rollback must be complete: ' + Report.SecondaryError);
  Assert.IsFalse(TDirectory.Exists(Paths.GeneratedConfigDir),
    'First-time promotion rollback must remove the newly promoted directory.');
  Assert.AreEqual('old config', BR05Read(Paths.AppConfigFile));
  Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)), 'Journal must be cleared after complete rollback.');
end;

procedure TBR05R1RegressionTests.R1_R02_PackageNamesRejectTraversalAndStayContained;
var
  Paths: TAppPaths;
  Manager: TPackageManager;
  Area: string;
  SnapshotArea: string;
  ErrorMessage: string;
  UpdatesRoot: string;
begin
  Paths := BR05Paths(Root);
  UpdatesRoot := IncludeTrailingPathDelimiter(TPath.GetFullPath(Paths.UpdatesDir));
  Manager := TPackageManager.Create(Paths);
  try
    Assert.IsFalse(Manager.PrepareUpdateStagingArea('..', Area, ErrorMessage),
      'Parent traversal must be rejected.');
    Assert.AreEqual('', Area);
    Assert.IsFalse(Manager.PrepareUpdateStagingArea('..\escape', Area, ErrorMessage));
    Assert.IsFalse(Manager.PrepareUpdateStagingArea('.', Area, ErrorMessage));
    Assert.IsFalse(Manager.PrepareUpdateStagingArea('bad<name', Area, ErrorMessage));
    Assert.IsTrue(Manager.PrepareUpdateStagingArea('1.2.3', Area, ErrorMessage), ErrorMessage);
    Assert.IsTrue(TDirectory.Exists(Area));
    Assert.IsTrue(TPath.GetFullPath(Area).StartsWith(UpdatesRoot, True),
      'Staging area must stay inside the updates directory.');
    Assert.IsFalse(Manager.CreateUpdateRollbackSnapshot(Area, '..', SnapshotArea, ErrorMessage), ErrorMessage);
    Assert.AreEqual('', SnapshotArea);
    Assert.IsTrue(Manager.CreateUpdateRollbackSnapshot(Area, 'snap1', SnapshotArea, ErrorMessage), ErrorMessage);
    Assert.IsTrue(TPath.GetFullPath(SnapshotArea).StartsWith(UpdatesRoot, True),
      'Snapshot area must stay inside the updates directory.');
    Assert.IsTrue(TDirectory.Exists(TPath.Combine(Paths.UpdatesDir, 'rollback\snap1')));
  finally
    Manager.Free;
  end;
end;

procedure TBR05R1RegressionTests.R1_R03_InterruptedPackagePromotionRestoresPreviousContent;
var
  Paths: TAppPaths;
  DestDir: string;
  PrevDir: string;
  StagedDir: string;
  ResultInfo: TRecoveryResult;
begin
  Paths := BR05Paths(Root);
  DestDir := TPath.Combine(Paths.RuntimeDir, 'php\php83');
  PrevDir := DestDir + '.prev-token1';
  StagedDir := DestDir + '.stage-token1';
  { Crash state: previous package renamed aside, new package promoted, journal still 'prepared'. }
  BR05Write(TPath.Combine(PrevDir, 'version.txt'), 'old package');
  BR05Write(TPath.Combine(DestDir, 'version.txt'), 'new package');
  BR05MakeJournal(Paths, rotPackagePromotion, 'prepared', DestDir, StagedDir, PrevDir, '');
  ResultInfo := Default(TRecoveryResult);
  Assert.IsTrue(RecoverInterruptedOperation(Paths, ResultInfo), ResultInfo.Summary);
  Assert.IsTrue(ResultInfo.Success, ResultInfo.Summary);
  Assert.AreEqual('old package', BR05Read(TPath.Combine(DestDir, 'version.txt')));
  Assert.IsTrue(TDirectory.Exists(PrevDir),
    'The previous package copy is retained as evidence, never deleted.');
  Assert.AreEqual('old package', BR05Read(TPath.Combine(PrevDir, 'version.txt')));
  Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)), 'Journal must be cleared after recovery.');
end;

procedure TBR05R1RegressionTests.R1_R04_InterruptedSnapshotRestoreRestoresPreviousContent;
var
  Paths: TAppPaths;
  DestDir: string;
  PrevDir: string;
  StagedDir: string;
  ResultInfo: TRecoveryResult;
begin
  Paths := BR05Paths(Root);
  DestDir := TPath.Combine(Root, 'www\site');
  PrevDir := DestDir + '.prev-token2';
  StagedDir := DestDir + '.stage-token2';
  { Crash state: destination renamed aside before staging promotion, journal 'prepared'. }
  BR05Write(TPath.Combine(PrevDir, 'index.php'), 'old site');
  BR05MakeJournal(Paths, rotSnapshotRestore, 'prepared', DestDir, StagedDir, PrevDir, '');
  ResultInfo := Default(TRecoveryResult);
  Assert.IsTrue(RecoverInterruptedOperation(Paths, ResultInfo), ResultInfo.Summary);
  Assert.IsTrue(ResultInfo.Success, ResultInfo.Summary);
  Assert.AreEqual('old site', BR05Read(TPath.Combine(DestDir, 'index.php')));
  Assert.IsFalse(TDirectory.Exists(PrevDir));
  Assert.IsFalse(TFile.Exists(RecoveryJournalPath(Paths)));
end;

initialization
  R1InstallTestPlatform;
  TDUnitX.RegisterTestFixture(TPhpVersionChangeTests);
  TDUnitX.RegisterTestFixture(TBR05PhpSwitchTests);
  TDUnitX.RegisterTestFixture(TBR05PackageRecoveryTests);
  TDUnitX.RegisterTestFixture(TBR05GateTests);
  TDUnitX.RegisterTestFixture(TBR05ExtraTests);
  TDUnitX.RegisterTestFixture(TBR05R1AtomicFileTests);
  TDUnitX.RegisterTestFixture(TBR05R1RegressionTests);

end.
