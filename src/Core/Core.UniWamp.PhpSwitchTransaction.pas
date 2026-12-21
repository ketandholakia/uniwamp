unit Core.UniWamp.PhpSwitchTransaction;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.DateUtils,
  Core.UniWamp.Config,
  Core.UniWamp.Paths,
  Core.UniWamp.AtomicFile,
  Core.UniWamp.Recovery;

type
  TPhpSwitchReport = record
    Success: Boolean;
    Cancelled: Boolean;
    Changed: Boolean;
    RolledBack: Boolean;
    RollbackComplete: Boolean;
    RecoveryRequired: Boolean;
    CleanupPending: Boolean;
    LastDurablePhase: string;
    PrimaryError: string;
    SecondaryError: string;
    CleanupError: string;
  end;

  TPhpSwitchValidateFunc = reference to function(const CandidateVersion, CandidateDir: string;
    out ErrorMessage: string): Boolean;
  TPhpSwitchStageFunc = reference to function(const StagingDir: string;
    out ErrorMessage: string): Boolean;
  TPhpSwitchCheckFunc = reference to function(const DirectoryName: string;
    out ErrorMessage: string): Boolean;
  TPhpSwitchPromoteFunc = reference to function(const StagedDir, DestinationDir, PreviousDir: string;
    out ErrorMessage: string): Boolean;
  TPhpSwitchDiscardProc = reference to procedure(const DirectoryName: string;
    var CleanupError: string);
  TPhpSwitchServiceFunc = reference to function(out ErrorMessage: string): Boolean;
  TPhpSwitchVerifyFunc = reference to function(const ExpectedVersion: string;
    out ErrorMessage: string): Boolean;
  TPhpSwitchBoolFunc = reference to function: Boolean;
  TPhpSwitchMetaWriteFunc = reference to function(const Meta: TRecoveryMetadata;
    out ErrorMessage: string): Boolean;
  TPhpSwitchMetaDeleteFunc = reference to function(out ErrorMessage: string): Boolean;
  TPhpSwitchPhaseEvent = reference to procedure(const Phase: string; var StopNow: Boolean);

  TPhpSwitchTransaction = class
  public
    Paths: TAppPaths;
    Config: TUniWampConfig;
    OldVersion: string;
    NewVersion: string;
    CandidateDir: string;
    ValidateCandidate: TPhpSwitchValidateFunc;
    StageGeneration: TPhpSwitchStageFunc;
    ValidateStaged: TPhpSwitchCheckFunc;
    PromoteStaged: TPhpSwitchPromoteFunc;
    VerifyPromoted: TPhpSwitchCheckFunc;
    RestorePreviousDirectory: TPhpSwitchPromoteFunc;
    DiscardDirectory: TPhpSwitchDiscardProc;
    CopyConfigurationBackup: TPhpSwitchPromoteFunc;
    RestoreConfigurationBackup: TPhpSwitchPromoteFunc;
    SaveConfiguration: TPhpSwitchServiceFunc;
    VerifySelection: TPhpSwitchVerifyFunc;
    IsApacheRunning: TPhpSwitchBoolFunc;
    StopApache: TPhpSwitchServiceFunc;
    StartApache: TPhpSwitchServiceFunc;
    WaitApacheReady: TPhpSwitchServiceFunc;
    IsCancelled: TPhpSwitchBoolFunc;
    WriteMetadata: TPhpSwitchMetaWriteFunc;
    DeleteMetadata: TPhpSwitchMetaDeleteFunc;
    AfterPhase: TPhpSwitchPhaseEvent;
    constructor Create(const APaths: TAppPaths; AConfig: TUniWampConfig;
      const AOldVersion, ANewVersion: string);
    function MetadataFileName: string;
    function Execute: TPhpSwitchReport;
  end;

function ValidatePhpInstallationCandidate(const Paths: TAppPaths; const Config: TUniWampConfig;
  const CandidateVersion, CandidateDir: string; out ErrorMessage: string): Boolean;
function IsSupportedPhpVersionName(const Version: string): Boolean;
function CreateEmptyPhpSwitchReport: TPhpSwitchReport;
function DescribePhpSwitchOutcome(const Report: TPhpSwitchReport): string;

implementation

function CreateEmptyPhpSwitchReport: TPhpSwitchReport;
begin
  Result.Success := False;
  Result.Cancelled := False;
  Result.Changed := False;
  Result.RolledBack := False;
  Result.RollbackComplete := False;
  Result.RecoveryRequired := False;
  Result.CleanupPending := False;
  Result.LastDurablePhase := 'starting';
  Result.PrimaryError := '';
  Result.SecondaryError := '';
  Result.CleanupError := '';
end;

function IsSupportedPhpVersionName(const Version: string): Boolean;
var
  Rest: string;
  MajorText: string;
  MinorText: string;
  DotPos: Integer;
  Major: Integer;
  Minor: Integer;
begin
  Result := False;
  Rest := Trim(Version).ToLower;
  if not Rest.StartsWith('php') then
    Exit;
  Rest := Rest.Substring(3);
  DotPos := Pos('.', Rest);
  if DotPos > 0 then
  begin
    MajorText := Rest.Substring(0, DotPos - 1);
    MinorText := Rest.Substring(DotPos);
    if not TryStrToInt(MajorText, Major) then
      Exit;
    MinorText := MinorText.TrimLeft(['.']);
    if (MinorText = '') or not CharInSet(MinorText[1], ['0'..'9']) then
      Exit;
    if not TryStrToInt(MinorText[1], Minor) then
      Exit;
    Exit((Major = 7) or (Major = 8));
  end;
  MajorText := Rest.Substring(0, 1);
  MinorText := Rest.Substring(1);
  if not TryStrToInt(MajorText, Major) then
    Exit;
  if (MinorText = '') or not TryStrToInt(MinorText, Minor) then
    Exit;
  Result := ((Major = 7) or (Major = 8)) and (Minor >= 0) and (Minor <= 9);
end;

function ValidatePhpInstallationCandidate(const Paths: TAppPaths; const Config: TUniWampConfig;
  const CandidateVersion, CandidateDir: string; out ErrorMessage: string): Boolean;
var
  PhpDir: string;
  PhpExe: string;
  ModuleCandidates: TArray<string>;
  TemplateFiles: array[0..3] of string;
  TemplateFile: string;
  DestinationParent: string;
begin
  Result := False;
  ErrorMessage := '';
  if Trim(CandidateVersion) = '' then
  begin
    ErrorMessage := 'Select a PHP runtime version before switching.';
    Exit;
  end;
  if not IsSupportedPhpVersionName(CandidateVersion) then
  begin
    ErrorMessage := 'Unsupported PHP version: ' + CandidateVersion + '. Supported versions are PHP 7.x and PHP 8.x.';
    Exit;
  end;
  if Assigned(Config) and not Config.Writable then
  begin
    ErrorMessage := 'Configuration is not writable: ' + Config.LoadError;
    Exit;
  end;
  PhpDir := Trim(CandidateDir);
  if PhpDir = '' then
    PhpDir := TPath.Combine(Paths.PhpDir, CandidateVersion);
  if not TDirectory.Exists(PhpDir) then
  begin
    ErrorMessage := 'Selected PHP runtime was not found: ' + PhpDir;
    Exit;
  end;
  PhpExe := TPath.Combine(PhpDir, 'php.exe');
  if not FileExists(PhpExe) then
  begin
    ErrorMessage := 'Selected PHP runtime is missing php.exe: ' + PhpExe;
    Exit;
  end;
  ModuleCandidates := TDirectory.GetFiles(PhpDir, 'php*apache2_4.dll');
  if Length(ModuleCandidates) = 0 then
  begin
    ErrorMessage := 'Selected PHP runtime is missing the Apache module for ' + CandidateVersion + '.';
    Exit;
  end;
  TemplateFiles[0] := Paths.PhpTemplateFile;
  TemplateFiles[1] := Paths.ApacheTemplateFile;
  TemplateFiles[2] := Paths.ApacheVHostsTemplateFile;
  TemplateFiles[3] := Paths.MariaDbTemplateFile;
  for TemplateFile in TemplateFiles do
  begin
    if not FileExists(TemplateFile) then
    begin
      ErrorMessage := 'Required configuration template is missing: ' + TemplateFile;
      Exit;
    end;
  end;
  if TFile.Exists(Paths.GeneratedConfigDir) then
  begin
    ErrorMessage := 'Generated configuration destination is not a directory: ' + Paths.GeneratedConfigDir;
    Exit;
  end;
  DestinationParent := TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(Paths.GeneratedConfigDir));
  if (DestinationParent <> '') and not TDirectory.Exists(DestinationParent) then
  begin
    ErrorMessage := 'Generated configuration destination is not accessible: ' + Paths.GeneratedConfigDir;
    Exit;
  end;
  Result := True;
end;

function DescribePhpSwitchOutcome(const Report: TPhpSwitchReport): string;
begin
  if Report.Success then
  begin
    if Report.CleanupPending then
      Result := 'Success with pending cleanup: ' + Report.CleanupError
    else
      Result := 'Success.';
    Exit;
  end;
  if Report.Cancelled then
  begin
    if Report.RolledBack and Report.RollbackComplete then
      Result := 'Cancelled after mutation; previous state restored.'
    else
      Result := 'Cancelled before mutation.';
    Exit;
  end;
  if Report.RolledBack and Report.RollbackComplete then
    Result := 'Failed with successful rollback: ' + Report.PrimaryError
  else if Report.RecoveryRequired then
    Result := 'Failed with incomplete rollback; recovery required: ' + Report.PrimaryError +
      ' | Secondary: ' + Report.SecondaryError
  else
    Result := 'Validation rejected: ' + Report.PrimaryError;
end;

function CombineErrors(const First, Second: string): string;
begin
  if First = '' then
    Result := Second
  else if Second = '' then
    Result := First
  else
    Result := First + ' | ' + Second;
end;

function AppendError(const Existing, Extra: string): string;
begin
  if Extra = '' then
    Result := Existing
  else if Existing = '' then
    Result := Extra
  else
    Result := Existing + ' | ' + Extra;
end;

function DefaultValidateCandidate(const Paths: TAppPaths; Config: TUniWampConfig;
  const CandidateVersion, CandidateDir: string; out ErrorMessage: string): Boolean;
begin
  Result := ValidatePhpInstallationCandidate(Paths, Config, CandidateVersion, CandidateDir, ErrorMessage);
end;

function DefaultPromoteStaged(const StagedDir, DestinationDir, PreviousDir: string;
  out ErrorMessage: string): Boolean;
var
  MovedDestination: Boolean;
  RollbackError: string;
begin
  Result := False;
  ErrorMessage := '';
  RollbackError := '';
  if not TDirectory.Exists(StagedDir) then
  begin
    ErrorMessage := 'Generated-file promotion failed: staging directory not found: ' + StagedDir;
    Exit;
  end;
  MovedDestination := False;
  try
    if TDirectory.Exists(DestinationDir) then
    begin
      TDirectory.Move(DestinationDir, PreviousDir);
      MovedDestination := True;
    end;
    try
      TDirectory.Move(StagedDir, DestinationDir);
      Result := True;
    except
      on E: Exception do
      begin
        if MovedDestination then
        begin
          try
            TDirectory.Move(PreviousDir, DestinationDir);
          except
            on E2: Exception do
              RollbackError := 'Previous generated configuration restore failed: ' + E2.Message;
          end;
        end;
        if RollbackError <> '' then
          ErrorMessage := 'Generated-file promotion failed: ' + E.Message + ' | ' + RollbackError
        else
          ErrorMessage := 'Generated-file promotion failed: ' + E.Message;
      end;
    end;
  except
    on E: Exception do
      ErrorMessage := 'Generated-file promotion failed: ' + E.Message;
  end;
end;

function DefaultRestorePreviousDirectory(const StagedDir, DestinationDir, PreviousDir: string;
  out ErrorMessage: string): Boolean;
var
  FailedDir: string;
  Token: string;
  MovedCurrent: Boolean;
begin
  // StagedDir parameter is unused for restore; signature keeps one delegate shape.
  Result := False;
  ErrorMessage := '';
  if not TDirectory.Exists(PreviousDir) then
  begin
    ErrorMessage := 'Previous generated configuration directory is missing: ' + PreviousDir;
    Exit;
  end;
  Token := NewOperationToken;
  FailedDir := ExcludeTrailingPathDelimiter(DestinationDir) + '.rollback-' + Token;
  MovedCurrent := False;
  try
    if TDirectory.Exists(DestinationDir) then
    begin
      TDirectory.Move(DestinationDir, FailedDir);
      MovedCurrent := True;
    end;
    try
      TDirectory.Move(PreviousDir, DestinationDir);
      Result := True;
      if MovedCurrent then
      try
        TDirectory.Delete(FailedDir, True);
      except
        on E: Exception do
        begin
          // Cleanup failure does not invalidate the restored previous configuration.
          ErrorMessage := '';
        end;
      end;
    except
      on E: Exception do
      begin
        ErrorMessage := 'Previous generated configuration restore failed: ' + E.Message;
        if MovedCurrent then
          try
            TDirectory.Move(FailedDir, DestinationDir);
            ErrorMessage := 'Previous generated configuration restore failed: ' + E.Message;
          except
            on E2: Exception do
              ErrorMessage := ErrorMessage + ' | Restoring interrupted destination failed: ' + E2.Message +
                ' (preserved at ' + PreviousDir + ')';
          end;
      end;
    end;
  except
    on E: Exception do
      ErrorMessage := 'Previous generated configuration restore failed: ' + E.Message;
  end;
end;

function DefaultCheckDirectoryNotEmpty(const DirectoryName: string; out ErrorMessage: string): Boolean;
begin
  Result := False;
  ErrorMessage := '';
  if not TDirectory.Exists(DirectoryName) then
  begin
    ErrorMessage := 'Generated configuration directory not found: ' + DirectoryName;
    Exit;
  end;
  if Length(TDirectory.GetFiles(DirectoryName, '*', TSearchOption.soAllDirectories)) = 0 then
  begin
    ErrorMessage := 'Generated configuration directory is empty: ' + DirectoryName;
    Exit;
  end;
  Result := True;
end;

procedure DefaultDiscardDirectory(const DirectoryName: string; var CleanupError: string);
begin
  try
    if TDirectory.Exists(DirectoryName) then
      TDirectory.Delete(DirectoryName, True);
  except
    on E: Exception do
      CleanupError := AppendError(CleanupError, 'Cleanup of ' + DirectoryName + ' failed: ' + E.Message);
  end;
end;

function DefaultCopyFile(const SourceFile, DestinationFile, UnusedThird: string;
  out ErrorMessage: string): Boolean;
var
  DestDir: string;
begin
  Result := False;
  ErrorMessage := '';
  try
    DestDir := TPath.GetDirectoryName(DestinationFile);
    if DestDir <> '' then
      TDirectory.CreateDirectory(DestDir);
    TFile.Copy(SourceFile, DestinationFile, False);
    if not TFile.Exists(DestinationFile) then
    begin
      ErrorMessage := 'Configuration backup was not created: ' + DestinationFile;
      Exit;
    end;
    Result := True;
  except
    on E: Exception do
      ErrorMessage := 'Configuration backup failed: ' + E.Message;
  end;
end;

function DefaultRestoreFile(const BackupFile, DestinationFile, UnusedThird: string;
  out ErrorMessage: string): Boolean;
var
  Content: string;
begin
  Result := False;
  ErrorMessage := '';
  try
    if not TFile.Exists(BackupFile) then
    begin
      ErrorMessage := 'Configuration backup is missing: ' + BackupFile;
      Exit;
    end;
    Content := TFile.ReadAllText(BackupFile, TEncoding.UTF8);
    AtomicWriteTextFile(DestinationFile, Content, TEncoding.UTF8);
    Result := True;
  except
    on E: Exception do
      ErrorMessage := 'Configuration restore failed: ' + E.Message;
  end;
end;

constructor TPhpSwitchTransaction.Create(const APaths: TAppPaths; AConfig: TUniWampConfig;
  const AOldVersion, ANewVersion: string);
begin
  inherited Create;
  Paths := APaths;
  Config := AConfig;
  OldVersion := AOldVersion;
  NewVersion := ANewVersion;
  CandidateDir := '';
  ValidateCandidate := function(const CandidateVersion, Dir: string;
    out ErrorMessage: string): Boolean
  begin
    Result := DefaultValidateCandidate(Paths, Config, CandidateVersion, Dir, ErrorMessage);
  end;
  StageGeneration := nil;
  ValidateStaged := DefaultCheckDirectoryNotEmpty;
  PromoteStaged := DefaultPromoteStaged;
  VerifyPromoted := DefaultCheckDirectoryNotEmpty;
  RestorePreviousDirectory := DefaultRestorePreviousDirectory;
  DiscardDirectory := DefaultDiscardDirectory;
  CopyConfigurationBackup := DefaultCopyFile;
  RestoreConfigurationBackup := DefaultRestoreFile;
  SaveConfiguration := nil;
  VerifySelection := nil;
  IsApacheRunning := nil;
  StopApache := nil;
  StartApache := nil;
  WaitApacheReady := nil;
  IsCancelled := nil;
  WriteMetadata := function(const Meta: TRecoveryMetadata; out ErrorMessage: string): Boolean
  begin
    Result := WriteRecoveryMetadata(MetadataFileName, Meta, ErrorMessage);
  end;
  DeleteMetadata := function(out ErrorMessage: string): Boolean
  begin
    Result := DeleteRecoveryMetadata(MetadataFileName, ErrorMessage);
  end;
  AfterPhase := nil;
end;

function TPhpSwitchTransaction.MetadataFileName: string;
begin
  Result := RecoveryJournalPath(Paths);
end;

function TPhpSwitchTransaction.Execute: TPhpSwitchReport;
var
  OperationId: string;
  Token: string;
  DestinationDir: string;
  StagingDir: string;
  PreviousDir: string;
  BackupFile: string;
  BackupExisted: Boolean;
  Metadata: TRecoveryMetadata;
  MetadataWritten: Boolean;
  ErrorText: string;
  MetaError: string;
  WasRunning: Boolean;
  ApacheStopped: Boolean;
  ConfigurationTouched: Boolean;
  Promoted: Boolean;
  StopNow: Boolean;

  procedure AppendSecondary(const Text: string);
  begin
    Result.SecondaryError := AppendError(Result.SecondaryError, Text);
  end;

  procedure SetLastPhase(const Value: string);
  begin
    Result.LastDurablePhase := Value;
  end;

  function ShouldStopAfter(const Phase: string): Boolean;
  begin
    StopNow := False;
    if Assigned(AfterPhase) then
      AfterPhase(Phase, StopNow);
    Result := StopNow;
  end;

  function UpdateMetadata(const Phase: string; out UpdateError: string): Boolean;
  begin
    if not MetadataWritten then
    begin
      SetLastPhase(Phase);
      UpdateError := '';
      Result := True;
      Exit;
    end;
    Metadata.Phase := Phase;
    try
      Result := WriteMetadata(Metadata, UpdateError);
    except
      on E: Exception do
      begin
        Result := False;
        UpdateError := 'Recovery metadata update failed: ' + E.Message;
      end;
    end;
    if not Result then
      UpdateError := 'Recovery metadata update failed: ' + UpdateError
    else
      SetLastPhase(Phase);
  end;

  function RunService(const Callback: TPhpSwitchServiceFunc; const DefaultOk: Boolean;
    out ServiceError: string): Boolean;
  begin
    ServiceError := '';
    if not Assigned(Callback) then
    begin
      Result := DefaultOk;
      Exit;
    end;
    try
      Result := Callback(ServiceError);
    except
      on E: Exception do
      begin
        Result := False;
        ServiceError := E.Message;
      end;
    end;
  end;

  procedure Rollback(const Reason: string);
  var
    RollbackError: string;
    Ok: Boolean;
    CleanErr: string;
    CleanupFailed: Boolean;
  begin
    Result.PrimaryError := Reason;
    Result.LastDurablePhase := 'rollback';
    CleanupFailed := False;
    // 1. Restore persisted configuration bytes only if the operation could have touched them.
    if ConfigurationTouched then
    begin
      try
        if BackupExisted then
          Ok := RestoreConfigurationBackup(BackupFile, Paths.AppConfigFile, '', RollbackError)
        else
        begin
          Ok := True;
          try
            if TFile.Exists(Paths.AppConfigFile) then
              TFile.Delete(Paths.AppConfigFile);
          except
            on E: Exception do
            begin
              Ok := False;
              RollbackError := 'Restoring original configuration absence failed: ' + E.Message;
            end;
          end;
        end;
        if not Ok then
          AppendSecondary(RollbackError);
      except
        on E: Exception do
          AppendSecondary('Configuration rollback failed: ' + E.Message);
      end;
    end;
    // 2. Restore previous in-memory selection.
    if Assigned(Config) then
      Config.SelectedPhpVersion := OldVersion;
    // 3. Restore previous generated configuration.
    if TDirectory.Exists(PreviousDir) then
    begin
      try
        Ok := RestorePreviousDirectory(StagingDir, DestinationDir, PreviousDir, RollbackError);
        if not Ok then
          AppendSecondary(RollbackError);
      except
        on E: Exception do
          AppendSecondary('Generated configuration rollback failed: ' + E.Message);
      end;
    end
    else if Promoted and TDirectory.Exists(DestinationDir) then
    begin
      { First-time promotion: there was no previous generated configuration
        directory, so the prior state is restored by removing only the
        directory this operation promoted. A failure keeps RecoveryRequired
        instead of reporting a complete rollback. }
      CleanErr := '';
      try
        TDirectory.Delete(DestinationDir, True);
      except
        on E: Exception do
          CleanErr := 'Generated configuration rollback failed: ' + E.Message;
      end;
      if CleanErr <> '' then
        AppendSecondary(CleanErr);
    end;
    // Discard operation-owned staging only when it cannot be the last remaining copy.
    if TDirectory.Exists(StagingDir) and (Result.SecondaryError = '') then
    begin
      CleanErr := '';
      DiscardDirectory(StagingDir, CleanErr);
      if CleanErr <> '' then
        AppendSecondary(CleanErr);
    end;
    // 4. Restore previous Apache running state only when it was previously running.
    if WasRunning and ApacheStopped then
    begin
      Ok := False;
      if Assigned(IsApacheRunning) then
      begin
        try
          Ok := IsApacheRunning();
        except
          Ok := False;
        end;
      end;
      if not Ok then
      begin
        try
          Ok := RunService(StartApache, True, RollbackError);
          if not Ok then
            AppendSecondary('Apache restore failed: ' + RollbackError)
          else
          begin
            Ok := RunService(WaitApacheReady, True, RollbackError);
            if not Ok then
              AppendSecondary('Apache readiness after rollback failed: ' + RollbackError);
          end;
        except
          on E: Exception do
            AppendSecondary('Apache restore failed: ' + E.Message);
        end;
      end;
    end;
    // 5. Finalize outcome. Metadata and artifacts are kept when rollback is incomplete.
    if Result.SecondaryError = '' then
    begin
      Result.RolledBack := True;
      Result.RollbackComplete := True;
      if MetadataWritten then
      begin
        try
          if not DeleteMetadata(MetaError) then
          begin
            CleanupFailed := True;
            Result.CleanupError := AppendError(Result.CleanupError, MetaError);
          end
          else
            MetadataWritten := False;
        except
          on E: Exception do
          begin
            CleanupFailed := True;
            Result.CleanupError := AppendError(Result.CleanupError,
              'Recovery metadata cleanup failed: ' + E.Message);
          end;
        end;
      end;
      if TDirectory.Exists(PreviousDir) then
      begin
        CleanErr := '';
        DiscardDirectory(PreviousDir, CleanErr);
        if CleanErr <> '' then
        begin
          CleanupFailed := True;
          Result.CleanupError := AppendError(Result.CleanupError, CleanErr);
        end;
      end;
      if BackupExisted and TFile.Exists(BackupFile) then
      try
        TFile.Delete(BackupFile);
      except
        on E: Exception do
        begin
          CleanupFailed := True;
          Result.CleanupError := AppendError(Result.CleanupError,
            'Recovery backup cleanup failed: ' + E.Message);
        end;
      end;
      if CleanupFailed then
        Result.CleanupPending := True;
      Result.PrimaryError := Reason;
    end
    else
    begin
      Result.RolledBack := True;
      Result.RollbackComplete := False;
      Result.RecoveryRequired := True;
      if MetadataWritten then
      begin
        Metadata.Phase := 'rollback-failed';
        try
          WriteMetadata(Metadata, MetaError);
        except
          // Best effort: metadata from the last durable phase is still retained.
        end;
      end;
      Result.PrimaryError := Reason + ' | Recovery artifacts retained at ' + RecoveryDirectory(Paths) +
        ' and ' + StagingDir + ' / ' + PreviousDir;
    end;
  end;

  procedure StopInterrupted(const Phase: string);
  begin
    if Phase = 'committed' then
    begin
      Result.Success := True;
      Result.Changed := True;
      Result.RecoveryRequired := False;
      Result.CleanupPending := True;
      Result.PrimaryError := '';
      Result.LastDurablePhase := 'committed';
      Exit;
    end;
    Result.Success := False;
    Result.RecoveryRequired := True;
    Result.PrimaryError := 'Operation interrupted after phase ' + Phase + '; recovery required.';
  end;

begin
  Result := CreateEmptyPhpSwitchReport;
  OperationId := '';
  Token := '';
  MetadataWritten := False;
  BackupExisted := False;
  WasRunning := False;
  ApacheStopped := False;
  ConfigurationTouched := False;
  Promoted := False;

  if SameText(Trim(OldVersion), Trim(NewVersion)) then
  begin
    Result.Success := True;
    Result.Changed := False;
    Result.LastDurablePhase := 'unchanged';
    Exit;
  end;

  Result.LastDurablePhase := 'validate';
  if Assigned(IsCancelled) and IsCancelled() then
  begin
    Result.Cancelled := True;
    Result.PrimaryError := 'Operation cancelled before mutation.';
    Result.LastDurablePhase := 'cancelled-before-mutation';
    Exit;
  end;
  try
    if not ValidateCandidate(NewVersion, CandidateDir, ErrorText) then
    begin
      Result.PrimaryError := ErrorText;
      Result.LastDurablePhase := 'validate';
      Exit;
    end;
  except
    on E: Exception do
    begin
      Result.PrimaryError := 'Candidate validation failed: ' + E.Message;
      Result.LastDurablePhase := 'validate';
      Exit;
    end;
  end;

  // Capture previous recoverable state before any mutation.
  Result.LastDurablePhase := 'capture';
  OperationId := NewOperationId;
  Token := NewOperationToken;
  DestinationDir := ExcludeTrailingPathDelimiter(Paths.GeneratedConfigDir);
  StagingDir := DestinationDir + '.stage-' + Token;
  PreviousDir := DestinationDir + '.prev-' + Token;
  BackupFile := TPath.Combine(TPath.Combine(RecoveryDirectory(Paths), 'backups'),
    OperationId + '\uniwamp.json');
  BackupExisted := TFile.Exists(Paths.AppConfigFile);
  if BackupExisted then
  begin
    try
      if not CopyConfigurationBackup(Paths.AppConfigFile, BackupFile, '', ErrorText) then
      begin
        Result.PrimaryError := ErrorText;
        Exit;
      end;
    except
      on E: Exception do
      begin
        Result.PrimaryError := 'Configuration backup failed: ' + E.Message;
        Exit;
      end;
    end;
  end
  else
    BackupFile := '';

  Metadata.FormatVersion := RecoveryMetadataVersion;
  Metadata.OperationId := OperationId;
  Metadata.OperationType := rotPhpSwitch;
  Metadata.PreviousValue := OldVersion;
  Metadata.IntendedValue := NewVersion;
  Metadata.ConfigBackupFile := BackupFile;
  Metadata.StagedDir := StagingDir;
  Metadata.PreviousDir := PreviousDir;
  Metadata.DestinationDir := DestinationDir;
  Metadata.Phase := 'prepared';
  Metadata.StartedUtc := DateToISO8601(TTimeZone.Local.ToUniversalTime(Now));
  try
    if not WriteMetadata(Metadata, ErrorText) then
    begin
      Result.PrimaryError := 'Durable recovery metadata could not be established: ' + ErrorText;
      if TFile.Exists(BackupFile) then
        try
          TFile.Delete(BackupFile);
        except
          on E2: Exception do
            Result.PrimaryError := Result.PrimaryError +
              '; configuration backup cleanup failed: ' + E2.Message;
        end;
      Exit;
    end;
  except
    on E: Exception do
    begin
      Result.PrimaryError := 'Durable recovery metadata could not be established: ' + E.Message;
      if TFile.Exists(BackupFile) then
        try
          TFile.Delete(BackupFile);
        except
          on E2: Exception do
            Result.PrimaryError := Result.PrimaryError +
              '; configuration backup cleanup failed: ' + E2.Message;
        end;
      Exit;
    end;
  end;
  MetadataWritten := True;
  Result.LastDurablePhase := 'prepared';
  if ShouldStopAfter('prepared') then
  begin
    StopInterrupted('prepared');
    Exit;
  end;

  // Prepare candidate generated configuration in a same-volume sibling stage.
  if Assigned(IsCancelled) and IsCancelled() then
  begin
    Rollback('Operation cancelled before mutation.');
    Result.Cancelled := True;
    Exit;
  end;
  if not UpdateMetadata('staging', ErrorText) then
  begin
    Result.PrimaryError := ErrorText;
    Exit; // metadata write failed; no live mutation yet; startup recovery clears the prepared journal
  end;
  try
    if not Assigned(StageGeneration) then
      raise Exception.Create('Staged configuration generation is not configured.');
    if not StageGeneration(StagingDir, ErrorText) then
      raise Exception.Create(ErrorText);
    if not ValidateStaged(StagingDir, ErrorText) then
      raise Exception.Create('Staged configuration validation failed: ' + ErrorText);
  except
    on E: Exception do
    begin
      Rollback('Configuration generation failed: ' + E.Message);
      Exit;
    end;
  end;
  if not UpdateMetadata('validated', ErrorText) then
  begin
    Rollback(ErrorText);
    Exit;
  end;
  if ShouldStopAfter('validated') then
  begin
    StopInterrupted('validated');
    Exit;
  end;
  if Assigned(IsCancelled) and IsCancelled() then
  begin
    Rollback('Operation cancelled after staging.');
    Result.Cancelled := True;
    Exit;
  end;

  // Determine previous running state; stop owned Apache only when required.
  try
    if Assigned(IsApacheRunning) then
      WasRunning := IsApacheRunning();
  except
    on E: Exception do
    begin
      Rollback('Previous Apache running state could not be determined: ' + E.Message);
      Exit;
    end;
  end;
  if WasRunning then
  begin
    Result.LastDurablePhase := 'stopping';
    try
      if not RunService(StopApache, True, ErrorText) then
      begin
        Rollback('Apache stop failed: ' + ErrorText);
        Exit;
      end;
      ApacheStopped := True;
    except
      on E: Exception do
      begin
        Rollback('Apache stop failed: ' + E.Message);
        Exit;
      end;
    end;
    if not UpdateMetadata('stopped', ErrorText) then
    begin
      Rollback(ErrorText);
      Exit;
    end;
    if ShouldStopAfter('stopped') then
    begin
      StopInterrupted('stopped');
      Exit;
    end;
    if Assigned(IsCancelled) and IsCancelled() then
    begin
      Rollback('Operation cancelled after stopping Apache.');
      Result.Cancelled := True;
      Exit;
    end;
  end;

  // Apply selection and persist configuration.
  if not UpdateMetadata('saving', ErrorText) then
  begin
    Rollback(ErrorText);
    Exit;
  end;
  ConfigurationTouched := True;
  if Assigned(Config) then
    Config.SelectedPhpVersion := NewVersion;
  try
    if Assigned(SaveConfiguration) and not RunService(SaveConfiguration, True, ErrorText) then
    begin
      Rollback('Configuration save failed: ' + ErrorText);
      Exit;
    end;
  except
    on E: Exception do
    begin
      Rollback('Configuration save failed: ' + E.Message);
      Exit;
    end;
  end;
  if not UpdateMetadata('saved', ErrorText) then
  begin
    Rollback(ErrorText);
    Exit;
  end;
  if ShouldStopAfter('saved') then
  begin
    StopInterrupted('saved');
    Exit;
  end;
  if Assigned(IsCancelled) and IsCancelled() then
  begin
    Rollback('Operation cancelled after saving configuration.');
    Result.Cancelled := True;
    Exit;
  end;

  // Promote the validated stage into the active destination.
  try
    if not PromoteStaged(StagingDir, DestinationDir, PreviousDir, ErrorText) then
      raise Exception.Create(ErrorText);
    Promoted := True;
  except
    on E: Exception do
    begin
      Rollback('Generated-file promotion failed: ' + E.Message);
      Exit;
    end;
  end;
  if not UpdateMetadata('promoted', ErrorText) then
  begin
    Rollback(ErrorText);
    Exit;
  end;
  if ShouldStopAfter('promoted') then
  begin
    StopInterrupted('promoted');
    Exit;
  end;

  // Verify the promoted destination.
  try
    if not VerifyPromoted(DestinationDir, ErrorText) then
      raise Exception.Create(ErrorText);
  except
    on E: Exception do
    begin
      Rollback('Promoted configuration verification failed: ' + E.Message);
      Exit;
    end;
  end;

  // Restart Apache only if it was previously running.
  if WasRunning then
  begin
    Result.LastDurablePhase := 'restarting';
    try
      if not RunService(StartApache, True, ErrorText) then
      begin
        Rollback('Apache restart failed: ' + ErrorText);
        Exit;
      end;
      if not RunService(WaitApacheReady, True, ErrorText) then
      begin
        Rollback('Apache readiness failed: ' + ErrorText);
        Exit;
      end;
    except
      on E: Exception do
      begin
        Rollback('Apache restart failed: ' + E.Message);
        Exit;
      end;
    end;
    if not UpdateMetadata('restarted', ErrorText) then
    begin
      Rollback(ErrorText);
      Exit;
    end;
    if ShouldStopAfter('restarted') then
    begin
      StopInterrupted('restarted');
      Exit;
    end;
  end;

  // Verify persisted and in-memory selection.
  if Assigned(VerifySelection) then
  begin
    try
      if not VerifySelection(NewVersion, ErrorText) then
      begin
        Rollback('Selection verification failed: ' + ErrorText);
        Exit;
      end;
    except
      on E: Exception do
      begin
        Rollback('Selection verification failed: ' + E.Message);
        Exit;
      end;
    end;
  end;
  if ShouldStopAfter('verified') then
  begin
    StopInterrupted('verified');
    Exit;
  end;

  // Commit: clear durable recovery metadata first, then clean owned artifacts.
  if MetadataWritten then
  begin
    try
      if not DeleteMetadata(ErrorText) then
      begin
        Rollback('Operation commit failed: ' + ErrorText);
        Exit;
      end;
      MetadataWritten := False;
    except
      on E: Exception do
      begin
        Rollback('Operation commit failed: ' + E.Message);
        Exit;
      end;
    end;
  end;
  Result.LastDurablePhase := 'committed';
  if ShouldStopAfter('committed') then
  begin
    StopInterrupted('committed');
    Exit;
  end;
  // Clean only verified operation-owned resources.
  if TDirectory.Exists(PreviousDir) then
  begin
    ErrorText := '';
    DiscardDirectory(PreviousDir, ErrorText);
    if ErrorText <> '' then
      Result.CleanupError := AppendError(Result.CleanupError, ErrorText);
  end;
  if TDirectory.Exists(StagingDir) then
  begin
    ErrorText := '';
    DiscardDirectory(StagingDir, ErrorText);
    if ErrorText <> '' then
      Result.CleanupError := AppendError(Result.CleanupError, ErrorText);
  end;
  if BackupExisted and TFile.Exists(BackupFile) then
  try
    TFile.Delete(BackupFile);
  except
    on E: Exception do
      Result.CleanupError := AppendError(Result.CleanupError,
        'Recovery backup cleanup failed: ' + E.Message);
  end;
  if Result.CleanupError <> '' then
    Result.CleanupPending := True;
  Result.Success := True;
  Result.Changed := True;
  Result.LastDurablePhase := 'completed';
  Result.PrimaryError := '';
end;

end.
