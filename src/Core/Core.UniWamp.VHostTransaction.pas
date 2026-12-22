unit Core.UniWamp.VHostTransaction;

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.DateUtils,
  Core.UniWamp.Config,
  Core.UniWamp.Paths,
  Core.UniWamp.HostsFileService,
  Core.UniWamp.ConfigGenerator,
  Core.UniWamp.PortableFiles,
  Core.UniWamp.AtomicFile,
  Core.UniWamp.Recovery;

type
  TVHostOperationKind = (vhoAdd, vhoUpdate, vhoDelete);
  TVHostFailureStage = (vfsNone, vfsValidation, vfsDocumentRoot, vfsCertificate, vfsHosts,
    vfsConfigSave, vfsApacheConfig, vfsApacheRestart, vfsApacheReadiness);

  TVHostTransactionResult = record
    Success: Boolean;
    Message: string;
    PrimaryError: string;
    SecondaryError: string;
    FailureStage: TVHostFailureStage;
    RecoveryRequired: Boolean;
    Conflict: Boolean;
    ArtifactDirectory: string;
  end;

  TVHostPrepareDocumentRootProc = function(const Operation: TVHostOperationKind;
    const ServerName, DocumentRoot: string; out ErrorMessage: string): Boolean of object;
  TVHostCertificateProc = function(const CommonName, CertFile, KeyFile: string;
    out ErrorMessage: string): Boolean of object;
  TVHostStageProc = function(out ErrorMessage: string): Boolean of object;
  TVHostBooleanFunc = function: Boolean of object;
  TVHostRollbackFilter = function(const StepName: string; out ErrorMessage: string): Boolean of object;
  THostsServiceConfigureProc = procedure(Service: THostsFileService) of object;

  TFileSnapshot = record
    FileName: string;
    Existed: Boolean;
    Bytes: TBytes;
  end;

  TVHostTransaction = class
  private
    FPaths: TAppPaths;
    FConfig: TUniWampConfig;
    FHostsFilePathOverride: string;
    FHostsService: THostsFileService;
    FOperation: TVHostOperationKind;
    FOldEntry: TVHostEntry;
    FNewEntry: TVHostEntry;
    FGenerateCertificate: Boolean;
    FOldManagedSslDir: string;
    FNewManagedSslDir: string;
    FOutcome: TVHostTransactionResult;
    FConfigFileSnap: TFileSnapshot;
    FConfigBakSnap: TFileSnapshot;
    FApacheConfSnap: TFileSnapshot;
    FTargetCertSnaps: TArray<TFileSnapshot>;
    FTargetCertDir: string;
    FTargetCertDirExisted: Boolean;
    FStarterSnap: TFileSnapshot;
    FDocRootDir: string;
    FDocRootExisted: Boolean;
    FDocRootPrepared: Boolean;
    FCertificateAttempted: Boolean;
    FPriorHosts: THostsManagedRegionState;
    FWrittenHosts: THostsManagedRegionState;
    FHostsWritten: Boolean;
    FOldVHosts: TArray<TVHostEntry>;
    FOldHostsStatus: string;
    FApacheWasRunning: Boolean;
    FServiceTouched: Boolean;
    FRecoveryRequired: Boolean;
    FCleanupWarning: string;
    function CaptureFileSnapshot(const FileName: string): TFileSnapshot;
    function FileSnapshotMatches(const Snap: TFileSnapshot): Boolean;
    function RestoreFileSnapshot(const Snap: TFileSnapshot; out ErrorMessage: string): Boolean;
    function IsOwnedCertPath(const FileName: string): Boolean;
    function CheckRollbackAllowed(const StepName: string; out ErrorMessage: string): Boolean;
    function OperationFailurePrefix: string;
    function HostsFailurePrefix: string;
    function GenerateApacheConfig(out ErrorMessage: string): Boolean;
    function PersistConfiguration(out ErrorMessage: string): Boolean;
    procedure RollbackAll;
    procedure CleanupOldCertificates;
    function SaveRecoveryArtifacts: string;
    function FailWithRollback(Stage: TVHostFailureStage; const Primary: string): Boolean;
    function ExecutePipeline: Boolean;
  public
    PrepareDocumentRoot: TVHostPrepareDocumentRootProc;
    CertificateGenerator: TVHostCertificateProc;
    ConfigPersister: TVHostStageProc;
    ApacheConfigGenerator: TVHostStageProc;
    ApacheIsRunning: TVHostBooleanFunc;
    ApacheRestart: TVHostStageProc;
    ApacheWaitReady: TVHostStageProc;
    ApacheStart: TVHostStageProc;
    RollbackStepFilter: TVHostRollbackFilter;
    ConfigureHostsService: THostsServiceConfigureProc;
    constructor Create(const Paths: TAppPaths; Config: TUniWampConfig;
      const AHostsFilePathOverride: string = '');
    function Run(Operation: TVHostOperationKind; const OldEntry, NewEntry: TVHostEntry;
      GenerateCertificate: Boolean; const OldManagedSslDir, NewManagedSslDir: string;
      out Outcome: TVHostTransactionResult): Boolean;
  end;

function CreateVHostArtifactDirectory(const RecoveryBaseDir, BaseName: string;
  out ErrorText: string): string;

implementation

constructor TVHostTransaction.Create(const Paths: TAppPaths; Config: TUniWampConfig;
  const AHostsFilePathOverride: string);
begin
  inherited Create;
  FPaths := Paths;
  FConfig := Config;
  FHostsFilePathOverride := AHostsFilePathOverride;
end;

function TVHostTransaction.CaptureFileSnapshot(const FileName: string): TFileSnapshot;
begin
  Result := Default(TFileSnapshot);
  Result.FileName := FileName;
  Result.Existed := (FileName <> '') and FileExists(FileName);
  if Result.Existed then
    Result.Bytes := TFile.ReadAllBytes(FileName)
  else
    Result.Bytes := nil;
end;

function TVHostTransaction.FileSnapshotMatches(const Snap: TFileSnapshot): Boolean;
var
  Current: TFileSnapshot;
begin
  if Snap.FileName = '' then
    Exit(True);
  Current := CaptureFileSnapshot(Snap.FileName);
  Result := Current.Existed = Snap.Existed;
  if Result and Snap.Existed then
    Result := (Length(Current.Bytes) = Length(Snap.Bytes)) and
      ((Length(Snap.Bytes) = 0) or
       CompareMem(@Current.Bytes[0], @Snap.Bytes[0], Length(Snap.Bytes)));
end;

function TVHostTransaction.RestoreFileSnapshot(const Snap: TFileSnapshot;
  out ErrorMessage: string): Boolean;
begin
  Result := False;
  ErrorMessage := '';
  try
    if (Snap.FileName = '') or FileSnapshotMatches(Snap) then
    begin
      Result := True;
      Exit;
    end;
    if Snap.Existed then
    begin
      EnsureDirectory(ExtractFileDir(Snap.FileName));
      AtomicWriteBytesFile(Snap.FileName, Snap.Bytes, '');
    end
    else if FileExists(Snap.FileName) then
      TFile.Delete(Snap.FileName);
    Result := True;
  except
    on E: Exception do
      ErrorMessage := E.Message;
  end;
end;

function TVHostTransaction.IsOwnedCertPath(const FileName: string): Boolean;
var
  Candidate, Root: string;
begin
  if (FileName = '') or (FTargetCertDir = '') then
    Exit(False);
  Candidate := ExpandFileName(FileName);
  Root := IncludeTrailingPathDelimiter(ExpandFileName(FTargetCertDir));
  Result := SameText(Candidate, ExcludeTrailingPathDelimiter(Root)) or
    (Copy(Candidate, 1, Length(Root)) = Root);
end;

function TVHostTransaction.CheckRollbackAllowed(const StepName: string;
  out ErrorMessage: string): Boolean;
begin
  ErrorMessage := '';
  if Assigned(RollbackStepFilter) then
    Result := RollbackStepFilter(StepName, ErrorMessage)
  else
    Result := True;
  if (not Result) and (ErrorMessage = '') then
    ErrorMessage := 'Injected failure in step ' + StepName;
end;

function TVHostTransaction.OperationFailurePrefix: string;
begin
  case FOperation of
    vhoAdd: Result := 'VHost save failed';
    vhoUpdate: Result := 'VHost update failed';
    vhoDelete: Result := 'VHost remove failed';
  else
    Result := 'VHost operation failed';
  end;
end;

function TVHostTransaction.HostsFailurePrefix: string;
begin
  case FOperation of
    vhoAdd: Result := 'VHost save failed: ';
    vhoUpdate: Result := 'VHost update failed (hosts file): ';
    vhoDelete: Result := 'VHost remove failed: ';
  else
    Result := 'VHost operation failed: ';
  end;
end;

function TVHostTransaction.GenerateApacheConfig(out ErrorMessage: string): Boolean;
var
  Generator: TConfigurationGenerator;
begin
  ErrorMessage := '';
  if Assigned(ApacheConfigGenerator) then
    Exit(ApacheConfigGenerator(ErrorMessage));
  Generator := TConfigurationGenerator.Create(FPaths, FConfig);
  try
    Generator.GenerateVHostConfig;
    Result := True;
  finally
    Generator.Free;
  end;
end;

function TVHostTransaction.PersistConfiguration(out ErrorMessage: string): Boolean;
begin
  ErrorMessage := '';
  if Assigned(ConfigPersister) then
    Exit(ConfigPersister(ErrorMessage));
  if FConfig.Writable then
    Result := FConfig.Save(FPaths, ErrorMessage)
  else
    Result := True;
end;

procedure TVHostTransaction.RollbackAll;
var
  Err, InjectErr: string;
  Conflict: Boolean;
  ConfigSafe: Boolean;
  I: Integer;
  Ok: Boolean;

  procedure RecordFailure(const StepName, ErrorText: string; IsConflict: Boolean);
  begin
    FRecoveryRequired := True;
    if IsConflict then
      FOutcome.Conflict := True;
    if FOutcome.SecondaryError <> '' then
      FOutcome.SecondaryError := FOutcome.SecondaryError + ' | ';
    FOutcome.SecondaryError := FOutcome.SecondaryError + StepName + ': ' + ErrorText;
  end;

begin
  ConfigSafe := True;

  if FHostsWritten then
  begin
    if not CheckRollbackAllowed('restore-hosts', InjectErr) then
      RecordFailure('restore hosts', InjectErr, False)
    else
      try
        if not FHostsService.RestoreManagedRegion(FPriorHosts, FWrittenHosts, Conflict, Err) then
          RecordFailure('restore hosts', Err, Conflict);
      except
        on E: Exception do
          RecordFailure('restore hosts', E.Message, False);
      end;
  end;

  if not FileSnapshotMatches(FConfigFileSnap) then
  begin
    if not CheckRollbackAllowed('restore-config-file', InjectErr) then
    begin
      RecordFailure('restore configuration file', InjectErr, False);
      ConfigSafe := False;
    end
    else if not RestoreFileSnapshot(FConfigFileSnap, Err) then
    begin
      RecordFailure('restore configuration file', Err, False);
      ConfigSafe := False;
    end;
  end;
  if not FileSnapshotMatches(FConfigBakSnap) then
  begin
    if not CheckRollbackAllowed('restore-config-file', InjectErr) then
    begin
      RecordFailure('restore configuration backup', InjectErr, False);
      ConfigSafe := False;
    end
    else if not RestoreFileSnapshot(FConfigBakSnap, Err) then
    begin
      RecordFailure('restore configuration backup', Err, False);
      ConfigSafe := False;
    end;
  end;

  if not FileSnapshotMatches(FApacheConfSnap) then
  begin
    if not CheckRollbackAllowed('restore-apache-config', InjectErr) then
    begin
      RecordFailure('restore Apache configuration', InjectErr, False);
      ConfigSafe := False;
    end
    else if not RestoreFileSnapshot(FApacheConfSnap, Err) then
    begin
      RecordFailure('restore Apache configuration', Err, False);
      ConfigSafe := False;
    end;
  end;

  if FCertificateAttempted then
  begin
    if not CheckRollbackAllowed('restore-certificates', InjectErr) then
      RecordFailure('restore certificates', InjectErr, False)
    else
      try
        for I := 0 to High(FTargetCertSnaps) do
          if not RestoreFileSnapshot(FTargetCertSnaps[I], Err) then
            RecordFailure('restore certificate file', Err, False);
        if (FTargetCertDir <> '') and (not FTargetCertDirExisted) and
           TDirectory.Exists(FTargetCertDir) and TDirectory.IsEmpty(FTargetCertDir) then
          TDirectory.Delete(FTargetCertDir);
      except
        on E: Exception do
          RecordFailure('restore certificates', E.Message, False);
      end;
  end;

  if FDocRootPrepared then
  begin
    if not CheckRollbackAllowed('restore-docroot', InjectErr) then
      RecordFailure('restore document root', InjectErr, False)
    else
      try
        if FStarterSnap.FileName <> '' then
          if not RestoreFileSnapshot(FStarterSnap, Err) then
            RecordFailure('restore starter page', Err, False);
        if (not FDocRootExisted) and (FDocRootDir <> '') and
           TDirectory.Exists(FDocRootDir) and TDirectory.IsEmpty(FDocRootDir) then
          TDirectory.Delete(FDocRootDir);
      except
        on E: Exception do
          RecordFailure('restore document root', E.Message, False);
      end;
  end;

  if FApacheWasRunning and FServiceTouched then
  begin
    if not ConfigSafe then
      RecordFailure('restore Apache service', 'skipped because configuration rollback was incomplete', False)
    else if not CheckRollbackAllowed('restore-service', InjectErr) then
      RecordFailure('restore Apache service', InjectErr, False)
    else
      try
        Ok := True;
        Err := '';
        if Assigned(ApacheStart) then
          Ok := ApacheStart(Err)
        else if Assigned(ApacheRestart) then
          Ok := ApacheRestart(Err);
        if not Ok then
        begin
          if Err = '' then
            Err := 'previous Apache service state could not be restored.';
          RecordFailure('restore Apache service', Err, False);
        end;
      except
        on E: Exception do
          RecordFailure('restore Apache service', E.Message, False);
      end;
  end;

  FConfig.ReplaceVHosts(FOldVHosts);
  FConfig.LastHostsSyncStatus := FOldHostsStatus;
end;

procedure TVHostTransaction.CleanupOldCertificates;
var
  Err: string;
begin
  FCleanupWarning := '';
  if FOperation = vhoAdd then
    Exit;
  if not FOldEntry.EnableSsl then
    Exit;
  if FOperation = vhoUpdate then
    if FNewEntry.EnableSsl and SameText(FNewEntry.ServerName, FOldEntry.ServerName) then
      Exit;
  if FOldManagedSslDir = '' then
    Exit;

  if not CheckRollbackAllowed('remove-old-certificates', Err) then
  begin
    FCleanupWarning := Err;
    FRecoveryRequired := True;
    Exit;
  end;
  try
    if (FOldEntry.SslCertFile <> '') and
       (ExpandFileName(FOldEntry.SslCertFile) <> '') and
       (Copy(ExpandFileName(FOldEntry.SslCertFile), 1, Length(IncludeTrailingPathDelimiter(ExpandFileName(FOldManagedSslDir)))) =
        IncludeTrailingPathDelimiter(ExpandFileName(FOldManagedSslDir))) and
       FileExists(FOldEntry.SslCertFile) then
      TFile.Delete(FOldEntry.SslCertFile);
    if (FOldEntry.SslKeyFile <> '') and
       (Copy(ExpandFileName(FOldEntry.SslKeyFile), 1, Length(IncludeTrailingPathDelimiter(ExpandFileName(FOldManagedSslDir)))) =
        IncludeTrailingPathDelimiter(ExpandFileName(FOldManagedSslDir))) and
       FileExists(FOldEntry.SslKeyFile) then
      TFile.Delete(FOldEntry.SslKeyFile);
    if TDirectory.Exists(FOldManagedSslDir) and TDirectory.IsEmpty(FOldManagedSslDir) then
      TDirectory.Delete(FOldManagedSslDir);
  except
    on E: Exception do
    begin
      FCleanupWarning := 'Old certificate cleanup failed: ' + E.Message;
      FRecoveryRequired := True;
    end;
  end;
end;

function CreateVHostArtifactDirectory(const RecoveryBaseDir, BaseName: string;
  out ErrorText: string): string;
const
  MaxAttempts = 100;
var
  Candidate: string;
  Attempt: Integer;
  LastError: Cardinal;
begin
  Result := '';
  ErrorText := '';
  if (Trim(RecoveryBaseDir) = '') or (Trim(BaseName) = '') then
  begin
    ErrorText := 'Recovery base directory or artifact name is empty.';
    Exit;
  end;
  try
    EnsureDirectory(RecoveryBaseDir);
  except
    on E: Exception do
    begin
      ErrorText := E.Message;
      Exit;
    end;
  end;
  for Attempt := 1 to MaxAttempts do
  begin
    if Attempt = 1 then
      Candidate := TPath.Combine(RecoveryBaseDir, BaseName)
    else
      Candidate := TPath.Combine(RecoveryBaseDir, BaseName + '-' + IntToStr(Attempt));
    if CreateDirectory(PChar(Candidate), nil) then
    begin
      Result := Candidate;
      Exit;
    end;
    LastError := GetLastError;
    if LastError <> ERROR_ALREADY_EXISTS then
    begin
      ErrorText := SysErrorMessage(LastError);
      Exit;
    end;
  end;
  ErrorText := 'Could not allocate a unique recovery directory after ' +
    IntToStr(MaxAttempts) + ' attempts.';
end;

function TVHostTransaction.SaveRecoveryArtifacts: string;
var
  Dir: string;
  ConfErr: string;
  Lines: TStringList;

  procedure SaveSnapshot(const Tag: string; const Snap: TFileSnapshot);
  begin
    if (Snap.FileName = '') then
      Exit;
    if Snap.Existed then
    begin
      TFile.WriteAllBytes(TPath.Combine(Dir, Tag), Snap.Bytes);
      Lines.Add(Tag + ' = ' + Snap.FileName + ' (saved)');
    end
    else
      Lines.Add(Tag + ' = ' + Snap.FileName + ' (did not exist before the operation)');
  end;

begin
  Result := '';
  Dir := CreateVHostArtifactDirectory(RecoveryDirectory(FPaths),
    'vh-' + FormatDateTime('yymmdd-hhnnss-zzz', Now), ConfErr);
  if Dir = '' then
    Exit;
  Lines := TStringList.Create;
  try
    Lines.Add('UniWamp vHost transaction recovery artifact');
    Lines.Add('operation = ' + IntToStr(Ord(FOperation)));
    Lines.Add('stage = ' + IntToStr(Ord(FOutcome.FailureStage)));
    Lines.Add('primary error = ' + FOutcome.PrimaryError);
    Lines.Add('secondary error = ' + FOutcome.SecondaryError);
    Lines.Add('hosts conflict = ' + BoolToStr(FOutcome.Conflict, True));
    Lines.Add('recovery required = ' + BoolToStr(FRecoveryRequired, True));
    Lines.Add('hosts file = ' + FPriorHosts.FilePath);
    Lines.Add('apache was running = ' + BoolToStr(FApacheWasRunning, True));
    Lines.Add('service touched = ' + BoolToStr(FServiceTouched, True));
    SaveSnapshot('cfg.prior', FConfigFileSnap);
    SaveSnapshot('cfg.bak.prior', FConfigBakSnap);
    SaveSnapshot('apache.prior', FApacheConfSnap);
    SaveSnapshot('index.prior', FStarterSnap);
    if FPriorHosts.Exists then
    begin
      TFile.WriteAllBytes(TPath.Combine(Dir, 'hosts.prior'),
        BinaryStringToBytes(FPriorHosts.Raw));
      Lines.Add('hosts.prior = ' + FPriorHosts.FilePath + ' (managed block captured)');
    end;
    Lines.Add('managed block before =');
    Lines.Add(FPriorHosts.ManagedBlock);
    Lines.Add('managed block written =');
    Lines.Add(FWrittenHosts.ManagedBlock);
    TFile.WriteAllText(TPath.Combine(Dir, 'summary.txt'), Lines.Text, TEncoding.UTF8);
    Result := Dir;
  except
    Result := '';
  end;
  Lines.Free;
end;

function TVHostTransaction.FailWithRollback(Stage: TVHostFailureStage;
  const Primary: string): Boolean;
var
  Dir: string;
begin
  FOutcome.Success := False;
  FOutcome.FailureStage := Stage;
  FOutcome.PrimaryError := Primary;
  FOutcome.SecondaryError := '';
  FOutcome.RecoveryRequired := False;
  FOutcome.Conflict := False;
  FOutcome.ArtifactDirectory := '';
  FRecoveryRequired := False;
  RollbackAll;
  FOutcome.RecoveryRequired := FRecoveryRequired;
  if FRecoveryRequired then
  begin
    Dir := SaveRecoveryArtifacts;
    FOutcome.ArtifactDirectory := Dir;
    FOutcome.Message := Primary + ' Rollback incomplete: ' + FOutcome.SecondaryError;
    if Dir <> '' then
      FOutcome.Message := FOutcome.Message +
        ' Manual recovery required; recovery artifacts retained at ' + Dir + '.'
    else
      FOutcome.Message := FOutcome.Message +
        ' Manual recovery required; recovery artifacts could not be written.';
  end
  else
    FOutcome.Message := Primary;
  Result := False;
end;

function TVHostTransaction.ExecutePipeline: Boolean;
var
  ErrorText: string;
begin
  FOldVHosts := Copy(FConfig.VHosts);
  FOldHostsStatus := FConfig.LastHostsSyncStatus;
  FConfigFileSnap := CaptureFileSnapshot(FPaths.AppConfigFile);
  FConfigBakSnap := CaptureFileSnapshot(FPaths.AppConfigFile + '.bak');
  FApacheConfSnap := CaptureFileSnapshot(FPaths.ApacheVHostsConfFile);
  FApacheWasRunning := Assigned(ApacheIsRunning) and ApacheIsRunning();

  if not FHostsService.CaptureManagedRegion(FPriorHosts, ErrorText) then
    Exit(FailWithRollback(vfsHosts, HostsFailurePrefix + ErrorText));

  if FOperation in [vhoAdd, vhoUpdate] then
  begin
    FDocRootDir := FNewEntry.DocumentRoot;
    FDocRootExisted := (FDocRootDir <> '') and TDirectory.Exists(FDocRootDir);
    if FOperation = vhoAdd then
      FStarterSnap := CaptureFileSnapshot(TPath.Combine(FDocRootDir, 'index.html'));
  end;

  if FGenerateCertificate and FNewEntry.EnableSsl then
  begin
    FTargetCertDir := FNewManagedSslDir;
    FTargetCertDirExisted := (FTargetCertDir <> '') and TDirectory.Exists(FTargetCertDir);
    SetLength(FTargetCertSnaps, 0);
    if (FNewEntry.SslCertFile <> '') and IsOwnedCertPath(FNewEntry.SslCertFile) then
    begin
      SetLength(FTargetCertSnaps, Length(FTargetCertSnaps) + 1);
      FTargetCertSnaps[High(FTargetCertSnaps)] := CaptureFileSnapshot(FNewEntry.SslCertFile);
    end;
    if (FNewEntry.SslKeyFile <> '') and IsOwnedCertPath(FNewEntry.SslKeyFile) then
    begin
      SetLength(FTargetCertSnaps, Length(FTargetCertSnaps) + 1);
      FTargetCertSnaps[High(FTargetCertSnaps)] := CaptureFileSnapshot(FNewEntry.SslKeyFile);
    end;
  end;

  if FOperation in [vhoAdd, vhoUpdate] then
  begin
    FDocRootPrepared := True;
    try
      if not Assigned(PrepareDocumentRoot) then
        ErrorText := 'No document-root preparation handler is configured.'
      else if not PrepareDocumentRoot(FOperation, FNewEntry.ServerName, FNewEntry.DocumentRoot, ErrorText) then
      begin
        if ErrorText = '' then
          ErrorText := 'The document root could not be prepared.';
        Exit(FailWithRollback(vfsDocumentRoot, OperationFailurePrefix + ' (document root): ' + ErrorText));
      end;
    except
      on E: Exception do
        Exit(FailWithRollback(vfsDocumentRoot, OperationFailurePrefix + ' (document root): ' + E.Message));
    end;
  end;

  if FGenerateCertificate and FNewEntry.EnableSsl then
  begin
    FCertificateAttempted := True;
    try
      if not Assigned(CertificateGenerator) then
        Exit(FailWithRollback(vfsCertificate,
          'SSL certificate generation failed: no certificate generator is configured.'));
      if not CertificateGenerator(FNewEntry.ServerName, FNewEntry.SslCertFile,
        FNewEntry.SslKeyFile, ErrorText) then
      begin
        if ErrorText = '' then
          ErrorText := 'SSL certificate generation failed.';
        Exit(FailWithRollback(vfsCertificate, ErrorText));
      end;
    except
      on E: Exception do
        Exit(FailWithRollback(vfsCertificate, 'SSL certificate generation failed: ' + E.Message));
    end;
  end;

  case FOperation of
    vhoAdd:
      FConfig.AddOrUpdateVHost(FNewEntry);
    vhoUpdate:
      begin
        FConfig.DeleteVHost(FOldEntry.ServerName);
        FConfig.AddOrUpdateVHost(FNewEntry);
      end;
    vhoDelete:
      FConfig.DeleteVHost(FOldEntry.ServerName);
  end;

  try
    if not GenerateApacheConfig(ErrorText) then
    begin
      if ErrorText = '' then
        ErrorText := 'Apache configuration generation failed.';
      Exit(FailWithRollback(vfsApacheConfig, OperationFailurePrefix + ' (Apache configuration): ' + ErrorText));
    end;
  except
    on E: Exception do
      Exit(FailWithRollback(vfsApacheConfig, OperationFailurePrefix + ' (Apache configuration): ' + E.Message));
  end;

  try
    if not FHostsService.SyncHostsFile(ErrorText) then
      Exit(FailWithRollback(vfsHosts, HostsFailurePrefix + ErrorText));
    FHostsWritten := True;
    if not FHostsService.CaptureManagedRegion(FWrittenHosts, ErrorText) then
    begin
      FRecoveryRequired := True;
      Exit(FailWithRollback(vfsHosts, HostsFailurePrefix +
        'the hosts file was updated but its written state could not be captured for rollback: ' + ErrorText));
    end;
  except
    on E: Exception do
      Exit(FailWithRollback(vfsHosts, HostsFailurePrefix + E.Message));
  end;

  try
    if not PersistConfiguration(ErrorText) then
    begin
      if ErrorText = '' then
        ErrorText := 'Configuration could not be saved.';
      Exit(FailWithRollback(vfsConfigSave, OperationFailurePrefix + ' (configuration): ' + ErrorText));
    end;
  except
    on E: Exception do
      Exit(FailWithRollback(vfsConfigSave, OperationFailurePrefix + ' (configuration): ' + E.Message));
  end;

  if FApacheWasRunning and Assigned(ApacheRestart) then
  begin
    FServiceTouched := True;
    try
      if not ApacheRestart(ErrorText) then
      begin
        if ErrorText = '' then
          ErrorText := 'Apache restart failed.';
        Exit(FailWithRollback(vfsApacheRestart, OperationFailurePrefix + ' (Apache restart): ' + ErrorText));
      end;
    except
      on E: Exception do
        Exit(FailWithRollback(vfsApacheRestart, OperationFailurePrefix + ' (Apache restart): ' + E.Message));
    end;
    if Assigned(ApacheWaitReady) then
      try
        if not ApacheWaitReady(ErrorText) then
        begin
          if ErrorText = '' then
            ErrorText := 'Apache did not become ready.';
          Exit(FailWithRollback(vfsApacheReadiness, OperationFailurePrefix + ' (Apache readiness): ' + ErrorText));
        end;
      except
        on E: Exception do
          Exit(FailWithRollback(vfsApacheReadiness, OperationFailurePrefix + ' (Apache readiness): ' + E.Message));
      end;
  end;

  CleanupOldCertificates;

  FOutcome.Success := True;
  case FOperation of
    vhoAdd: FOutcome.Message := 'VHost saved: ' + FNewEntry.ServerName;
    vhoUpdate: FOutcome.Message := 'VHost updated: ' + FNewEntry.ServerName;
    vhoDelete: FOutcome.Message := 'VHost removed: ' + FOldEntry.ServerName;
  end;
  if FCleanupWarning <> '' then
  begin
    FOutcome.SecondaryError := FCleanupWarning;
    FOutcome.RecoveryRequired := True;
    FOutcome.ArtifactDirectory := SaveRecoveryArtifacts;
    FOutcome.Message := FOutcome.Message + ' Cleanup incomplete: ' + FCleanupWarning;
    if FOutcome.ArtifactDirectory <> '' then
      FOutcome.Message := FOutcome.Message +
        ' Recovery artifacts retained at ' + FOutcome.ArtifactDirectory + '.';
  end;
  Result := True;
end;

function TVHostTransaction.Run(Operation: TVHostOperationKind; const OldEntry, NewEntry: TVHostEntry;
  GenerateCertificate: Boolean; const OldManagedSslDir, NewManagedSslDir: string;
  out Outcome: TVHostTransactionResult): Boolean;
begin
  FOperation := Operation;
  FOldEntry := OldEntry;
  FNewEntry := NewEntry;
  FGenerateCertificate := GenerateCertificate;
  FOldManagedSslDir := OldManagedSslDir;
  FNewManagedSslDir := NewManagedSslDir;
  FOutcome := Default(TVHostTransactionResult);
  FOutcome.FailureStage := vfsNone;
  FCertificateAttempted := False;
  FDocRootPrepared := False;
  FStarterSnap := Default(TFileSnapshot);
  FHostsWritten := False;
  FServiceTouched := False;
  FRecoveryRequired := False;
  FCleanupWarning := '';
  FTargetCertSnaps := nil;
  FTargetCertDir := '';
  FTargetCertDirExisted := False;
  FPriorHosts := Default(THostsManagedRegionState);
  FWrittenHosts := Default(THostsManagedRegionState);

  FHostsService := THostsFileService.Create(FPaths, FConfig, FHostsFilePathOverride);
  if Assigned(ConfigureHostsService) then
    ConfigureHostsService(FHostsService);
  try
    try
      Result := ExecutePipeline;
    except
      on E: Exception do
        Result := FailWithRollback(vfsNone, OperationFailurePrefix + ': ' + E.Message);
    end;
  finally
    FHostsService.Free;
    FHostsService := nil;
  end;
  Outcome := FOutcome;
end;

end.
