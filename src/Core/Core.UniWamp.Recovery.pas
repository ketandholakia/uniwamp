unit Core.UniWamp.Recovery;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.Hash,
  Core.UniWamp.Paths;

const
  RecoveryMetadataVersion = 1;
  RecoveryJournalFileName = 'active-operation.json';
  SnapshotManifestVersion = 1;
  SnapshotManifestFileName = '.uniwamp-snapshot.json';

type
  TRecoveryOperationType = (rotPhpSwitch, rotPackagePromotion, rotSnapshotRestore);

  TRecoveryReadStatus = (rrsNone, rrsValid, rrsMalformed, rrsUnsupportedVersion,
    rrsConflicting, rrsPathRejected, rrsUnreadable);

  TRecoveryMetadata = record
    FormatVersion: Integer;
    OperationId: string;
    OperationType: TRecoveryOperationType;
    PreviousValue: string;
    IntendedValue: string;
    ConfigBackupFile: string;
    StagedDir: string;
    PreviousDir: string;
    DestinationDir: string;
    Phase: string;
    StartedUtc: string;
  end;

  TRecoveryReport = record
    PrimaryError: string;
    SecondaryError: string;
    RollbackAttempted: Boolean;
    RollbackSucceeded: Boolean;
    CleanupError: string;
  end;

  TRecoveryResult = record
    Performed: Boolean;
    Success: Boolean;
    Summary: string;
    Report: TRecoveryReport;
  end;

function RecoveryDirectory(const Paths: TAppPaths): string;
function RecoveryJournalPath(const Paths: TAppPaths): string;
function RecoveryOperationTypeName(const Kind: TRecoveryOperationType): string;
function TryParseRecoveryOperationType(const Name: string; out Kind: TRecoveryOperationType): Boolean;
function NewOperationId: string;
function NewOperationToken: string;
procedure ClearRecoveryReport(out Report: TRecoveryReport);
function WriteRecoveryMetadata(const FileName: string; const Meta: TRecoveryMetadata;
  out ErrorMessage: string): Boolean;
function DeleteRecoveryMetadata(const FileName: string; out ErrorMessage: string): Boolean;
function ReadRecoveryMetadata(const FileName: string; out Meta: TRecoveryMetadata;
  out Status: TRecoveryReadStatus; out ErrorMessage: string): Boolean;
function ValidateRecoveryMetadata(const Meta: TRecoveryMetadata; const Paths: TAppPaths;
  out ErrorMessage: string): Boolean;
function IsRelativePathText(const PathValue: string): Boolean;
function BytesEqual(const A, B: TArray<Byte>): Boolean;
function DirectoriesEqual(const DirA, DirB: string; out ErrorMessage: string): Boolean;
function CopyDirectoryVerified(const SourceDir, DestDir: string; out ErrorMessage: string): Boolean;
function RestoreDirectoryFromSnapshot(const SnapshotDir, RestoreDir: string;
  out Report: TRecoveryReport; out ErrorMessage: string): Boolean;
function PromoteStagedDirectory(const StagingDir, TargetDir, BackupRootDir: string;
  const ForceFailureAfterBackup: Boolean; out BackupDir, ErrorMessage: string): Boolean;
function PromoteStagedDirectoryJournaled(const Paths: TAppPaths; const StagingDir, TargetDir,
  BackupRootDir: string; const ForceFailureAfterBackup: Boolean; out BackupDir,
  ErrorMessage: string): Boolean;
function SanitizeRecoveryText(const Text: string): string;
function FormatRecoveryReport(const Report: TRecoveryReport; const LastDurablePhase,
  Guidance: string): string;
function CreateVerifiedSnapshot(const SourceDir, SnapshotDir: string; out ErrorMessage: string): Boolean;
function VerifySnapshotInventory(const SnapshotDir: string; out ErrorMessage: string): Boolean;
function ValidateRestorePathContainment(const Paths: TAppPaths; const SnapshotDir, RestoreDir: string;
  out ErrorMessage: string): Boolean;
function RestoreSnapshotTransaction(const Paths: TAppPaths; const SnapshotDir, RestoreDir: string;
  out Report: TRecoveryReport; out ErrorMessage: string): Boolean;
function RecoverInterruptedOperation(const Paths: TAppPaths;
  out ResultInfo: TRecoveryResult): Boolean;

implementation

uses
  Winapi.Windows,
  System.DateUtils,
  Core.UniWamp.AtomicFile;

procedure ClearRecoveryReport(out Report: TRecoveryReport);
begin
  Report.PrimaryError := '';
  Report.SecondaryError := '';
  Report.RollbackAttempted := False;
  Report.RollbackSucceeded := False;
  Report.CleanupError := '';
end;

function RecoveryDirectory(const Paths: TAppPaths): string;
begin
  if Trim(Paths.ConfigDir) <> '' then
    Result := TPath.Combine(Paths.ConfigDir, 'recovery')
  else
    Result := TPath.Combine(Paths.AppRoot, 'config', 'recovery');
end;

function RecoveryJournalPath(const Paths: TAppPaths): string;
begin
  Result := TPath.Combine(RecoveryDirectory(Paths), RecoveryJournalFileName);
end;

function RecoveryOperationTypeName(const Kind: TRecoveryOperationType): string;
begin
  case Kind of
    rotPhpSwitch: Result := 'php-switch';
    rotPackagePromotion: Result := 'package-promotion';
    rotSnapshotRestore: Result := 'snapshot-restore';
  else
    Result := '';
  end;
end;

function TryParseRecoveryOperationType(const Name: string; out Kind: TRecoveryOperationType): Boolean;
begin
  Result := True;
  if SameText(Name, 'php-switch') then
    Kind := rotPhpSwitch
  else if SameText(Name, 'package-promotion') then
    Kind := rotPackagePromotion
  else if SameText(Name, 'snapshot-restore') then
    Kind := rotSnapshotRestore
  else
    Result := False;
end;

function NewOperationId: string;
begin
  Result := TGUID.NewGuid.ToString;
end;

function NewOperationToken: string;
begin
  Result := TGUID.NewGuid.ToString;
  Result := StringReplace(Result, '{', '', [rfReplaceAll]);
  Result := StringReplace(Result, '}', '', [rfReplaceAll]);
  Result := StringReplace(Result, '-', '', [rfReplaceAll]);
  Result := Copy(Result, 1, 12);
end;

function EnsureDirectoryExists(const DirectoryName: string; out ErrorMessage: string): Boolean;
begin
  try
    TDirectory.CreateDirectory(DirectoryName);
    Result := TDirectory.Exists(DirectoryName);
    if not Result then
      ErrorMessage := 'Directory could not be created: ' + DirectoryName;
  except
    on E: Exception do
    begin
      Result := False;
      ErrorMessage := 'Directory could not be created: ' + DirectoryName + ': ' + E.Message;
    end;
  end;
end;

procedure DeleteDirectoryQuietly(const DirectoryName: string);
begin
  try
    if TDirectory.Exists(DirectoryName) then
      TDirectory.Delete(DirectoryName, True);
  except
    // Cleanup is best effort; the caller reports verified resources separately.
  end;
end;

procedure DeleteDirectoryReported(const DirectoryName: string; var CleanupError: string);
begin
  if not TDirectory.Exists(DirectoryName) then
    Exit;
  try
    TDirectory.Delete(DirectoryName, True);
    if TDirectory.Exists(DirectoryName) then
    begin
      if CleanupError <> '' then
        CleanupError := CleanupError + '; ';
      CleanupError := CleanupError + 'Directory could not be removed completely: ' + DirectoryName;
    end;
  except
    on E: Exception do
    begin
      if CleanupError <> '' then
        CleanupError := CleanupError + '; ';
      CleanupError := CleanupError + 'Directory cleanup failed for ' + DirectoryName + ': ' + E.Message;
    end;
  end;
end;

function IsKnownRecoveryPhase(const Kind: TRecoveryOperationType; const Phase: string): Boolean;
begin
  if Phase = '' then
    Exit(False);
  case Kind of
    rotPhpSwitch:
      Result := (Phase = 'prepared') or (Phase = 'staging') or (Phase = 'validated') or
        (Phase = 'stopping') or (Phase = 'stopped') or (Phase = 'saving') or
        (Phase = 'saved') or (Phase = 'promoted') or (Phase = 'restarted') or
        (Phase = 'verified') or (Phase = 'committed') or (Phase = 'rollback-failed');
    rotPackagePromotion:
      Result := (Phase = 'prepared') or (Phase = 'moved-previous') or (Phase = 'promoted') or
        (Phase = 'committed') or (Phase = 'rollback-failed');
    rotSnapshotRestore:
      Result := (Phase = 'prepared') or (Phase = 'moved-previous') or (Phase = 'promoted') or
        (Phase = 'committed') or (Phase = 'rollback-failed');
  else
    Result := False;
  end;
end;

function SanitizeRecoveryText(const Text: string): string;
var
  I: Integer;
  C: Char;
begin
  Result := '';
  for I := 1 to Length(Text) do
  begin
    C := Text[I];
    if CharInSet(C, [#0..#31, #127]) then
      C := ' ';
    Result := Result + C;
  end;
  Result := Trim(Result);
  if Length(Result) > 512 then
    Result := Copy(Result, 1, 512) + '...';
end;

function FormatRecoveryReport(const Report: TRecoveryReport; const LastDurablePhase,
  Guidance: string): string;
begin
  Result := '';
  if Report.PrimaryError <> '' then
    Result := Result + 'Primary error: ' + SanitizeRecoveryText(Report.PrimaryError) + sLineBreak;
  if Report.SecondaryError <> '' then
    Result := Result + 'Secondary rollback error: ' + SanitizeRecoveryText(Report.SecondaryError) + sLineBreak;
  if Report.CleanupError <> '' then
    Result := Result + 'Cleanup error: ' + SanitizeRecoveryText(Report.CleanupError) + sLineBreak;
  if Report.RollbackAttempted then
    if Report.RollbackSucceeded then
      Result := Result + 'Rollback: succeeded' + sLineBreak
    else
      Result := Result + 'Rollback: incomplete' + sLineBreak;
  if LastDurablePhase <> '' then
    Result := Result + 'Last completed durable phase: ' + SanitizeRecoveryText(LastDurablePhase) + sLineBreak;
  if Guidance <> '' then
    Result := Result + 'Guidance: ' + SanitizeRecoveryText(Guidance);
  Result := Trim(Result);
end;

function MetadataToJson(const Meta: TRecoveryMetadata): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('formatVersion', TJSONNumber.Create(Meta.FormatVersion));
  Result.AddPair('operationId', Meta.OperationId);
  Result.AddPair('operationType', RecoveryOperationTypeName(Meta.OperationType));
  Result.AddPair('previousValue', Meta.PreviousValue);
  Result.AddPair('intendedValue', Meta.IntendedValue);
  Result.AddPair('configBackupFile', Meta.ConfigBackupFile);
  Result.AddPair('stagedDir', Meta.StagedDir);
  Result.AddPair('previousDir', Meta.PreviousDir);
  Result.AddPair('destinationDir', Meta.DestinationDir);
  Result.AddPair('phase', Meta.Phase);
  Result.AddPair('startedUtc', Meta.StartedUtc);
end;

function WriteRecoveryMetadata(const FileName: string; const Meta: TRecoveryMetadata;
  out ErrorMessage: string): Boolean;
var
  Json: TJSONObject;
  DirectoryName: string;
begin
  Result := False;
  ErrorMessage := '';
  DirectoryName := TPath.GetDirectoryName(FileName);
  if (DirectoryName <> '') and not EnsureDirectoryExists(DirectoryName, ErrorMessage) then
    Exit;
  Json := MetadataToJson(Meta);
  try
    AtomicWriteTextFile(FileName, Json.ToJSON, TEncoding.UTF8);
    Result := True;
  except
    on E: Exception do
      ErrorMessage := 'Recovery metadata could not be written: ' + E.Message;
  end;
  Json.Free;
end;

function DeleteRecoveryMetadata(const FileName: string; out ErrorMessage: string): Boolean;
begin
  Result := False;
  ErrorMessage := '';
  try
    if TFile.Exists(FileName) then
      TFile.Delete(FileName);
    if TFile.Exists(FileName) then
    begin
      ErrorMessage := 'Recovery metadata could not be removed: ' + FileName;
      Exit;
    end;
    Result := True;
  except
    on E: Exception do
      ErrorMessage := 'Recovery metadata could not be removed: ' + E.Message;
  end;
end;

function GetStringField(const Obj: TJSONObject; const Name: string; out Value: string): Boolean;
var
  FieldValue: TJSONValue;
begin
  Value := '';
  Result := False;
  FieldValue := Obj.GetValue(Name);
  if FieldValue = nil then
    Exit;
  if not (FieldValue is TJSONString) then
    Exit;
  Value := TJSONString(FieldValue).Value;
  Result := True;
end;

function ReadRecoveryMetadata(const FileName: string; out Meta: TRecoveryMetadata;
  out Status: TRecoveryReadStatus; out ErrorMessage: string): Boolean;
var
  Text: string;
  JsonValue: TJSONValue;
  JsonObject: TJSONObject;
  VersionValue: TJSONValue;
  OperationTypeName: string;
  OperationId: string;
begin
  Result := False;
  Status := rrsNone;
  ErrorMessage := '';
  Meta.FormatVersion := 0;
  Meta.OperationId := '';
  Meta.OperationType := rotPhpSwitch;
  Meta.PreviousValue := '';
  Meta.IntendedValue := '';
  Meta.ConfigBackupFile := '';
  Meta.StagedDir := '';
  Meta.PreviousDir := '';
  Meta.DestinationDir := '';
  Meta.Phase := '';
  Meta.StartedUtc := '';
  if not TFile.Exists(FileName) then
  begin
    Status := rrsNone;
    Result := True;
    Exit;
  end;
  try
    Text := TFile.ReadAllText(FileName, TEncoding.UTF8);
  except
    on E: Exception do
    begin
      Status := rrsUnreadable;
      ErrorMessage := 'Recovery metadata could not be read: ' + E.Message;
      Exit;
    end;
  end;
  JsonValue := nil;
  try
    try
      JsonValue := TJSONObject.ParseJSONValue(Text);
    except
      on E: Exception do
      begin
        Status := rrsMalformed;
        ErrorMessage := 'Recovery metadata is malformed: ' + E.Message;
        Exit;
      end;
    end;
    if (JsonValue = nil) or not (JsonValue is TJSONObject) then
    begin
      Status := rrsMalformed;
      ErrorMessage := 'Recovery metadata is malformed: expected a JSON object.';
      Exit;
    end;
    JsonObject := TJSONObject(JsonValue);
    VersionValue := JsonObject.GetValue('formatVersion');
    if (VersionValue = nil) or not (VersionValue is TJSONNumber) then
    begin
      Status := rrsMalformed;
      ErrorMessage := 'Recovery metadata is malformed: formatVersion is missing or not a number.';
      Exit;
    end;
    Meta.FormatVersion := TJSONNumber(VersionValue).AsInt;
    if Meta.FormatVersion <> RecoveryMetadataVersion then
    begin
      Status := rrsUnsupportedVersion;
      ErrorMessage := Format('Recovery metadata format version %d is not supported (expected %d).',
        [Meta.FormatVersion, RecoveryMetadataVersion]);
      Exit;
    end;
    if not GetStringField(JsonObject, 'operationId', OperationId) or (Trim(OperationId) = '') then
    begin
      Status := rrsMalformed;
      ErrorMessage := 'Recovery metadata is malformed: operationId is missing.';
      Exit;
    end;
    Meta.OperationId := OperationId;
    if not GetStringField(JsonObject, 'operationType', OperationTypeName) or
       not TryParseRecoveryOperationType(OperationTypeName, Meta.OperationType) then
    begin
      Status := rrsMalformed;
      ErrorMessage := 'Recovery metadata is malformed: operationType is missing or unknown.';
      Exit;
    end;
    if not GetStringField(JsonObject, 'destinationDir', Meta.DestinationDir) or
       (Trim(Meta.DestinationDir) = '') then
    begin
      Status := rrsMalformed;
      ErrorMessage := 'Recovery metadata is malformed: destinationDir is missing.';
      Exit;
    end;
    GetStringField(JsonObject, 'previousValue', Meta.PreviousValue);
    GetStringField(JsonObject, 'intendedValue', Meta.IntendedValue);
    GetStringField(JsonObject, 'configBackupFile', Meta.ConfigBackupFile);
    GetStringField(JsonObject, 'stagedDir', Meta.StagedDir);
    GetStringField(JsonObject, 'previousDir', Meta.PreviousDir);
    GetStringField(JsonObject, 'phase', Meta.Phase);
    GetStringField(JsonObject, 'startedUtc', Meta.StartedUtc);
    if not IsKnownRecoveryPhase(Meta.OperationType, Meta.Phase) then
    begin
      Status := rrsConflicting;
      ErrorMessage := 'Recovery metadata is conflicting: phase is missing or not valid for the operation type.';
      Exit;
    end;
    if ((Meta.StagedDir <> '') and (Meta.PreviousDir <> '') and SameText(Meta.StagedDir, Meta.PreviousDir)) or
       ((Meta.StagedDir <> '') and SameText(Meta.StagedDir, Meta.DestinationDir)) or
       ((Meta.PreviousDir <> '') and SameText(Meta.PreviousDir, Meta.DestinationDir)) then
    begin
      Status := rrsConflicting;
      ErrorMessage := 'Recovery metadata is conflicting: operation directories overlap.';
      Exit;
    end;
    Status := rrsValid;
    Result := True;
  finally
    JsonValue.Free;
  end;
end;

function IsPathInsideRoot(const PathValue, RootValue: string): Boolean;
var
  FullPath: string;
  FullRoot: string;
begin
  FullPath := TPath.GetFullPath(PathValue);
  FullRoot := TPath.GetFullPath(RootValue);
  if not FullRoot.EndsWith(TPath.DirectorySeparatorChar) then
    FullRoot := FullRoot + TPath.DirectorySeparatorChar;
  Result := FullPath.StartsWith(FullRoot, True);
end;

function IsSiblingOperationDirectory(const DirectoryName, DestinationDir, SuffixPrefix: string): Boolean;
var
  FullDir: string;
  FullDest: string;
  ParentDir: string;
  ExpectedPrefix: string;
begin
  Result := False;
  if (Trim(DirectoryName) = '') or (Trim(DestinationDir) = '') then
    Exit;
  if IsRelativePathText(DirectoryName) or IsRelativePathText(DestinationDir) then
    Exit;
  FullDir := ExcludeTrailingPathDelimiter(TPath.GetFullPath(DirectoryName));
  FullDest := ExcludeTrailingPathDelimiter(TPath.GetFullPath(DestinationDir));
  ParentDir := TPath.GetDirectoryName(FullDest);
  if not SameText(TPath.GetDirectoryName(FullDir), ParentDir) then
    Exit;
  ExpectedPrefix := TPath.GetFileName(FullDest) + SuffixPrefix;
  Result := TPath.GetFileName(FullDir).StartsWith(ExpectedPrefix, True);
end;

function HasParentTraversalSegment(const PathValue: string): Boolean;
var
  Normalized: string;
begin
  Normalized := PathValue.Replace('/', '\');
  Result := (Normalized = '..') or Normalized.StartsWith('..\') or
    Normalized.EndsWith('\..') or (Pos('\..\', Normalized) > 0);
end;

function ValidateRecoveryMetadata(const Meta: TRecoveryMetadata; const Paths: TAppPaths;
  out ErrorMessage: string): Boolean;
var
  ExpectedDestination: string;
begin
  Result := False;
  ErrorMessage := '';
  if Meta.FormatVersion <> RecoveryMetadataVersion then
  begin
    ErrorMessage := Format('Recovery metadata format version %d is not supported.', [Meta.FormatVersion]);
    Exit;
  end;
  if Trim(Meta.OperationId) = '' then
  begin
    ErrorMessage := 'Recovery metadata trust validation failed: operationId is empty.';
    Exit;
  end;
  if (Trim(Meta.DestinationDir) = '') or IsRelativePathText(Meta.DestinationDir) or
     HasParentTraversalSegment(Meta.DestinationDir) then
  begin
    ErrorMessage := 'Recovery metadata trust validation failed: destination path is not absolute or contains traversal.';
    Exit;
  end;
  if not IsPathInsideRoot(Meta.DestinationDir, Paths.AppRoot) then
  begin
    ErrorMessage := 'Recovery metadata trust validation failed: destination is outside the application root.';
    Exit;
  end;
  if SameText(ExcludeTrailingPathDelimiter(TPath.GetFullPath(Meta.DestinationDir)),
    ExcludeTrailingPathDelimiter(TPath.GetFullPath(Paths.AppRoot))) then
  begin
    ErrorMessage := 'Recovery metadata trust validation failed: destination is the application root.';
    Exit;
  end;
  if Meta.OperationType = rotPhpSwitch then
  begin
    ExpectedDestination := ExcludeTrailingPathDelimiter(TPath.GetFullPath(Paths.GeneratedConfigDir));
    if not SameText(ExcludeTrailingPathDelimiter(TPath.GetFullPath(Meta.DestinationDir)),
      ExpectedDestination) then
    begin
      ErrorMessage := 'Recovery metadata trust validation failed: PHP switch destination is not the generated configuration directory.';
      Exit;
    end;
    if (Meta.ConfigBackupFile <> '') and
       ((IsRelativePathText(Meta.ConfigBackupFile)) or
        HasParentTraversalSegment(Meta.ConfigBackupFile) or
        not IsPathInsideRoot(Meta.ConfigBackupFile, RecoveryDirectory(Paths))) then
    begin
      ErrorMessage := 'Recovery metadata trust validation failed: configuration backup is outside the recovery directory.';
      Exit;
    end;
  end;
  if Meta.OperationType = rotPackagePromotion then
  begin
    if (Meta.StagedDir <> '') and
       ((IsRelativePathText(Meta.StagedDir)) or HasParentTraversalSegment(Meta.StagedDir) or
        not IsPathInsideRoot(Meta.StagedDir, Paths.AppRoot)) then
    begin
      ErrorMessage := 'Recovery metadata trust validation failed: staging directory is outside the application workspace.';
      Exit;
    end;
    if (Meta.PreviousDir <> '') and
       ((IsRelativePathText(Meta.PreviousDir)) or HasParentTraversalSegment(Meta.PreviousDir) or
        not IsPathInsideRoot(Meta.PreviousDir, Paths.AppRoot)) then
    begin
      ErrorMessage := 'Recovery metadata trust validation failed: previous-version directory is outside the application workspace.';
      Exit;
    end;
  end
  else
  begin
    if (Meta.StagedDir <> '') and
       ((IsRelativePathText(Meta.StagedDir)) or HasParentTraversalSegment(Meta.StagedDir) or
        not IsSiblingOperationDirectory(Meta.StagedDir, Meta.DestinationDir, '.stage-')) then
    begin
      ErrorMessage := 'Recovery metadata trust validation failed: staging directory is not a verified sibling of the destination.';
      Exit;
    end;
    if (Meta.PreviousDir <> '') and
       ((IsRelativePathText(Meta.PreviousDir)) or HasParentTraversalSegment(Meta.PreviousDir) or
        not IsSiblingOperationDirectory(Meta.PreviousDir, Meta.DestinationDir, '.prev-')) then
    begin
      ErrorMessage := 'Recovery metadata trust validation failed: previous-version directory is not a verified sibling of the destination.';
      Exit;
    end;
  end;
  Result := True;
end;

procedure CollectRelativeFiles(const RootDir: string; const RelativePrefix: string;
  const Files: TStringList);
var
  FileName: string;
  SubDirectory: string;
begin
  for FileName in TDirectory.GetFiles(RootDir) do
    Files.Add(RelativePrefix + TPath.GetFileName(FileName));
  for SubDirectory in TDirectory.GetDirectories(RootDir) do
  begin
    Files.Add(RelativePrefix + TPath.GetFileName(SubDirectory) + '\');
    CollectRelativeFiles(SubDirectory, RelativePrefix + TPath.GetFileName(SubDirectory) + '\', Files);
  end;
end;

function DirectoriesEqual(const DirA, DirB: string; out ErrorMessage: string): Boolean;
var
  FilesA: TStringList;
  FilesB: TStringList;
  I: Integer;
  RelA: string;
  FullA: string;
  FullB: string;
  BytesA: TArray<Byte>;
  BytesB: TArray<Byte>;
begin
  Result := False;
  ErrorMessage := '';
  if not TDirectory.Exists(DirA) then
  begin
    ErrorMessage := 'Source directory not found: ' + DirA;
    Exit;
  end;
  if not TDirectory.Exists(DirB) then
  begin
    ErrorMessage := 'Destination directory not found: ' + DirB;
    Exit;
  end;
  FilesA := TStringList.Create;
  FilesB := TStringList.Create;
  try
    CollectRelativeFiles(DirA, '', FilesA);
    CollectRelativeFiles(DirB, '', FilesB);
    FilesA.Sort;
    FilesB.Sort;
    if FilesA.Count <> FilesB.Count then
    begin
      ErrorMessage := Format('Directory file count mismatch: %s has %d entries, %s has %d entries.',
        [DirA, FilesA.Count, DirB, FilesB.Count]);
      Exit;
    end;
    for I := 0 to FilesA.Count - 1 do
    begin
      RelA := FilesA[I];
      if not SameText(RelA, FilesB[I]) then
      begin
        ErrorMessage := 'Directory entry mismatch: ' + RelA + ' vs ' + FilesB[I];
        Exit;
      end;
      if RelA.EndsWith('\') then
        Continue;
      FullA := TPath.Combine(DirA, RelA);
      FullB := TPath.Combine(DirB, RelA);
      BytesA := TFile.ReadAllBytes(FullA);
      BytesB := TFile.ReadAllBytes(FullB);
      if Length(BytesA) <> Length(BytesB) then
      begin
        ErrorMessage := 'File size mismatch after copy: ' + RelA;
        Exit;
      end;
      if not BytesEqual(BytesA, BytesB) then
      begin
        ErrorMessage := 'File content mismatch after copy: ' + RelA;
        Exit;
      end;
    end;
    Result := True;
  except
    on E: Exception do
      ErrorMessage := 'Directory verification failed: ' + E.Message;
  end;
  FilesA.Free;
  FilesB.Free;
end;

function CopyDirectoryVerified(const SourceDir, DestDir: string; out ErrorMessage: string): Boolean;
var
  FileName: string;
  SubDirectory: string;
  RelativePath: string;
  TargetFile: string;
  TargetDir: string;
begin
  Result := False;
  ErrorMessage := '';
  if not TDirectory.Exists(SourceDir) then
  begin
    ErrorMessage := 'Staging copy source not found: ' + SourceDir;
    Exit;
  end;
  if TDirectory.Exists(DestDir) or TFile.Exists(DestDir) then
  begin
    ErrorMessage := 'Staging destination already exists: ' + DestDir;
    Exit;
  end;
  try
    TDirectory.CreateDirectory(DestDir);
    for SubDirectory in TDirectory.GetDirectories(SourceDir, '*', TSearchOption.soAllDirectories) do
    begin
      RelativePath := SubDirectory.Substring(Length(SourceDir)).TrimLeft(['\', '/']);
      TDirectory.CreateDirectory(TPath.Combine(DestDir, RelativePath));
    end;
    for FileName in TDirectory.GetFiles(SourceDir, '*', TSearchOption.soAllDirectories) do
    begin
      RelativePath := FileName.Substring(Length(SourceDir)).TrimLeft(['\', '/']);
      TargetFile := TPath.Combine(DestDir, RelativePath);
      TargetDir := TPath.GetDirectoryName(TargetFile);
      if TargetDir <> '' then
        TDirectory.CreateDirectory(TargetDir);
      TFile.Copy(FileName, TargetFile, False);
    end;
    Result := DirectoriesEqual(SourceDir, DestDir, ErrorMessage);
    if not Result then
      ErrorMessage := 'Staging copy verification failed: ' + ErrorMessage;
  except
    on E: Exception do
    begin
      Result := False;
      ErrorMessage := 'Staging copy failed: ' + E.Message;
    end;
  end;
end;

function RestoreDirectoryFromSnapshot(const SnapshotDir, RestoreDir: string;
  out Report: TRecoveryReport; out ErrorMessage: string): Boolean;
var
  Token: string;
  StageDir: string;
  PrevDir: string;
  FailedDir: string;
  CopyError: string;
  VerifyError: string;
  MovedPrevious: Boolean;
  MovedDestination: Boolean;
begin
  Result := False;
  ErrorMessage := '';
  ClearRecoveryReport(Report);
  if not TDirectory.Exists(SnapshotDir) then
  begin
    Report.PrimaryError := 'Restore snapshot directory not found: ' + SnapshotDir;
    ErrorMessage := Report.PrimaryError;
    Exit;
  end;
  if Trim(RestoreDir) = '' then
  begin
    Report.PrimaryError := 'Restore destination is required.';
    ErrorMessage := Report.PrimaryError;
    Exit;
  end;
  Token := NewOperationToken;
  StageDir := ExcludeTrailingPathDelimiter(RestoreDir) + '.restore-stage-' + Token;
  PrevDir := ExcludeTrailingPathDelimiter(RestoreDir) + '.restore-prev-' + Token;
  FailedDir := ExcludeTrailingPathDelimiter(RestoreDir) + '.restore-failed-' + Token;
  MovedPrevious := False;
  MovedDestination := False;
  try
    if not CopyDirectoryVerified(SnapshotDir, StageDir, CopyError) then
    begin
      Report.PrimaryError := CopyError;
      ErrorMessage := Report.PrimaryError;
      Exit;
    end;
    if TDirectory.Exists(RestoreDir) then
    begin
      try
        TDirectory.Move(RestoreDir, PrevDir);
        MovedPrevious := True;
      except
        on E: Exception do
        begin
          Report.PrimaryError := 'Destination rename failed: ' + E.Message;
          ErrorMessage := Report.PrimaryError;
          Exit;
        end;
      end;
    end;
    try
      TDirectory.Move(StageDir, RestoreDir);
      MovedDestination := True;
    except
      on E: Exception do
      begin
        Report.PrimaryError := 'Stage promotion failed: ' + E.Message;
        Report.RollbackAttempted := MovedPrevious;
        if MovedPrevious then
        begin
          try
            TDirectory.Move(PrevDir, RestoreDir);
            Report.RollbackSucceeded := True;
          except
            on E2: Exception do
              Report.SecondaryError := 'Rollback restore failed: ' + E2.Message;
          end;
          if Report.SecondaryError <> '' then
            ErrorMessage := Report.PrimaryError + ' | ' + Report.SecondaryError
          else
            ErrorMessage := Report.PrimaryError;
        end
        else
          ErrorMessage := Report.PrimaryError;
        Exit;
      end;
    end;
    if not DirectoriesEqual(SnapshotDir, RestoreDir, VerifyError) then
    begin
      Report.PrimaryError := 'Promoted destination verification failed: ' + VerifyError;
      Report.RollbackAttempted := True;
      try
        if TDirectory.Exists(RestoreDir) then
        begin
          TDirectory.Move(RestoreDir, FailedDir);
          MovedDestination := False;
        end;
        if MovedPrevious then
        begin
          TDirectory.Move(PrevDir, RestoreDir);
          Report.RollbackSucceeded := True;
        end;
      except
        on E2: Exception do
          Report.SecondaryError := 'Rollback after verification failure failed: ' + E2.Message;
      end;
      if Report.SecondaryError <> '' then
        ErrorMessage := Report.PrimaryError + ' | ' + Report.SecondaryError
      else
        ErrorMessage := Report.PrimaryError;
      Exit;
    end;
    if MovedPrevious then
    begin
      try
        TDirectory.Delete(PrevDir, True);
      except
        on E2: Exception do
          Report.CleanupError := 'Previous-version cleanup failed: ' + E2.Message;
      end;
    end;
    Result := True;
  finally
    if TDirectory.Exists(StageDir) then
      DeleteDirectoryQuietly(StageDir);
  end;
end;

function RestoreTargetFromBackup(const BackupDir, TargetDir, Token: string;
  out ErrorMessage: string): Boolean;
var
  StageDir: string;
  FailedDir: string;
  CopyError: string;
begin
  Result := False;
  ErrorMessage := '';
  StageDir := ExcludeTrailingPathDelimiter(TargetDir) + '.restore-stage-' + Token;
  FailedDir := ExcludeTrailingPathDelimiter(TargetDir) + '.failed-' + Token;
  DeleteDirectoryQuietly(StageDir);
  DeleteDirectoryQuietly(FailedDir);
  if not CopyDirectoryVerified(BackupDir, StageDir, CopyError) then
  begin
    DeleteDirectoryQuietly(StageDir);
    ErrorMessage := 'Rollback restore of target failed: ' + CopyError;
    Exit;
  end;
  try
    if TDirectory.Exists(TargetDir) then
      TDirectory.Move(TargetDir, FailedDir);
    TDirectory.Move(StageDir, TargetDir);
    Result := True;
  except
    on E: Exception do
    begin
      ErrorMessage := 'Rollback restore of target failed: ' + E.Message;
      if not TDirectory.Exists(TargetDir) and TDirectory.Exists(FailedDir) then
      begin
        try
          TDirectory.Move(FailedDir, TargetDir);
        except
          on E2: Exception do
            ErrorMessage := ErrorMessage + ' | Restoring failed directory failed: ' + E2.Message;
        end;
      end;
      DeleteDirectoryQuietly(StageDir);
    end;
  end;
end;

function PromoteStagedDirectory(const StagingDir, TargetDir, BackupRootDir: string;
  const ForceFailureAfterBackup: Boolean; out BackupDir, ErrorMessage: string): Boolean;
var
  Token: string;
  BackupName: string;
  TargetExisted: Boolean;
  MovedTarget: Boolean;
  PrimaryError: string;
  SecondaryError: string;
begin
  Result := False;
  ErrorMessage := '';
  BackupDir := '';
  PrimaryError := '';
  SecondaryError := '';
  MovedTarget := False;
  if not TDirectory.Exists(StagingDir) then
  begin
    ErrorMessage := 'Staged update promotion failed: staging directory not found: ' + StagingDir;
    Exit;
  end;
  if Trim(TargetDir) = '' then
  begin
    ErrorMessage := 'Staged update promotion failed: target directory is required.';
    Exit;
  end;
  try
    TDirectory.CreateDirectory(BackupRootDir);
    Token := NewOperationToken;
    BackupName := TPath.Combine(BackupRootDir, TPath.GetFileName(ExcludeTrailingPathDelimiter(TargetDir)) +
      '-backup-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '-' + Token);
    TargetExisted := TDirectory.Exists(TargetDir);
    try
      if TargetExisted then
      begin
        TDirectory.Move(TargetDir, BackupName);
        MovedTarget := True;
        BackupDir := BackupName;
      end;
      if ForceFailureAfterBackup then
        raise Exception.Create('Injected promotion failure after backup.');
      TDirectory.Move(StagingDir, TargetDir);
      BackupDir := BackupName;
      Result := True;
    except
      on E: Exception do
      begin
        PrimaryError := 'Staged update promotion failed: ' + E.Message;
        if MovedTarget then
        begin
          if not RestoreTargetFromBackup(BackupName, TargetDir, NewOperationToken, SecondaryError) then
            MovedTarget := True
          else
            MovedTarget := False;
          BackupDir := BackupName;
        end;
        if not TDirectory.Exists(BackupName) then
          BackupDir := '';
        if SecondaryError <> '' then
          ErrorMessage := PrimaryError + ' | ' + SecondaryError
        else
          ErrorMessage := PrimaryError;
        Exit;
      end;
    end;
  except
    on E: Exception do
      ErrorMessage := 'Staged update promotion failed: ' + E.Message;
  end;
end;

function PromoteStagedDirectoryJournaled(const Paths: TAppPaths; const StagingDir, TargetDir,
  BackupRootDir: string; const ForceFailureAfterBackup: Boolean; out BackupDir,
  ErrorMessage: string): Boolean;
var
  JournalFile: string;
  Meta: TRecoveryMetadata;
  Token: string;
  BackupName: string;
  TargetExisted: Boolean;
  MovedTarget: Boolean;
  PromotedTarget: Boolean;
  RollbackToken: string;
  FailedDir: string;
  PrimaryError: string;
  SecondaryError: string;
  WriteError: string;
  CleanupError: string;
begin
  Result := False;
  ErrorMessage := '';
  BackupDir := '';
  PrimaryError := '';
  SecondaryError := '';
  WriteError := '';
  CleanupError := '';
  MovedTarget := False;
  PromotedTarget := False;
  if Trim(TargetDir) = '' then
  begin
    ErrorMessage := 'Staged update promotion failed: target directory is required.';
    Exit;
  end;
  if IsRelativePathText(StagingDir) or HasParentTraversalSegment(StagingDir) or
     not IsPathInsideRoot(StagingDir, Paths.AppRoot) or
     SameText(ExcludeTrailingPathDelimiter(TPath.GetFullPath(StagingDir)),
       ExcludeTrailingPathDelimiter(TPath.GetFullPath(Paths.AppRoot))) then
  begin
    ErrorMessage := 'Staged update promotion failed: staging directory is outside the application workspace.';
    Exit;
  end;
  if IsRelativePathText(TargetDir) or HasParentTraversalSegment(TargetDir) or
     not IsPathInsideRoot(TargetDir, Paths.AppRoot) or
     SameText(ExcludeTrailingPathDelimiter(TPath.GetFullPath(TargetDir)),
       ExcludeTrailingPathDelimiter(TPath.GetFullPath(Paths.AppRoot))) then
  begin
    ErrorMessage := 'Staged update promotion failed: target directory is outside the application workspace.';
    Exit;
  end;
  if IsRelativePathText(BackupRootDir) or HasParentTraversalSegment(BackupRootDir) or
     not IsPathInsideRoot(BackupRootDir, Paths.AppRoot) then
  begin
    ErrorMessage := 'Staged update promotion failed: backup directory is outside the application workspace.';
    Exit;
  end;
  if not TDirectory.Exists(StagingDir) then
  begin
    ErrorMessage := 'Staged update promotion failed: staging directory not found: ' + StagingDir;
    Exit;
  end;
  try
    TDirectory.CreateDirectory(BackupRootDir);
  except
    on E: Exception do
    begin
      ErrorMessage := 'Staged update promotion failed: backup directory could not be created: ' + E.Message;
      Exit;
    end;
  end;
  Token := NewOperationToken;
  BackupName := TPath.Combine(BackupRootDir, TPath.GetFileName(ExcludeTrailingPathDelimiter(TargetDir)) +
    '-backup-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '-' + Token);
  BackupDir := BackupName;
  Meta.FormatVersion := RecoveryMetadataVersion;
  Meta.OperationId := NewOperationId;
  Meta.OperationType := rotPackagePromotion;
  Meta.PreviousValue := '';
  Meta.IntendedValue := '';
  Meta.ConfigBackupFile := '';
  Meta.StagedDir := StagingDir;
  Meta.PreviousDir := BackupName;
  Meta.DestinationDir := TargetDir;
  Meta.Phase := 'prepared';
  Meta.StartedUtc := DateToISO8601(Now, True);
  JournalFile := RecoveryJournalPath(Paths);
  try
    TDirectory.CreateDirectory(RecoveryDirectory(Paths));
  except
    on E: Exception do
    begin
      ErrorMessage := 'Staged update promotion failed: recovery directory could not be created: ' + E.Message;
      Exit;
    end;
  end;
  if not WriteRecoveryMetadata(JournalFile, Meta, WriteError) then
  begin
    BackupDir := '';
    ErrorMessage := 'Staged update promotion failed: recovery metadata could not be established: ' + WriteError;
    Exit;
  end;
  try
    TargetExisted := TDirectory.Exists(TargetDir);
    if TargetExisted then
    begin
      TDirectory.Move(TargetDir, BackupName);
      MovedTarget := True;
      Meta.Phase := 'moved-previous';
      if not WriteRecoveryMetadata(JournalFile, Meta, WriteError) then
        raise Exception.Create('Recovery metadata update failed: ' + WriteError);
    end;
    if ForceFailureAfterBackup then
      raise Exception.Create('Injected promotion failure after backup.');
    TDirectory.Move(StagingDir, TargetDir);
    PromotedTarget := True;
    Meta.Phase := 'promoted';
    if not WriteRecoveryMetadata(JournalFile, Meta, WriteError) then
      raise Exception.Create('Recovery metadata update failed: ' + WriteError);
    Meta.Phase := 'committed';
    if not WriteRecoveryMetadata(JournalFile, Meta, WriteError) then
      raise Exception.Create('Recovery metadata update failed: ' + WriteError);
    if not DeleteRecoveryMetadata(JournalFile, WriteError) then
      CleanupError := 'Recovery metadata could not be removed: ' + WriteError;
    Result := True;
    if CleanupError <> '' then
      ErrorMessage := CleanupError;
    Exit;
  except
    on E: Exception do
      PrimaryError := 'Staged update promotion failed: ' + E.Message;
  end;
  if MovedTarget then
  begin
    RollbackToken := NewOperationToken;
    if RestoreTargetFromBackup(BackupName, TargetDir, RollbackToken, SecondaryError) then
    begin
      MovedTarget := False;
      if PromotedTarget then
      begin
        { The promotion had already replaced the target. Put the displaced new
          package back at its staging path instead of leaving it under the
          promotion-failure name or discarding the only copy. }
        FailedDir := ExcludeTrailingPathDelimiter(TargetDir) + '.failed-' + RollbackToken;
        try
          if TDirectory.Exists(FailedDir) and not TDirectory.Exists(StagingDir) then
            TDirectory.Move(FailedDir, StagingDir);
          PromotedTarget := False;
        except
          on E2: Exception do
            SecondaryError := 'Rollback restore of staging directory failed: ' + E2.Message +
              '; displaced content preserved at: ' + FailedDir;
        end;
      end;
    end;
  end
  else if PromotedTarget then
  begin
    try
      if TDirectory.Exists(TargetDir) and not TDirectory.Exists(StagingDir) then
        TDirectory.Move(TargetDir, StagingDir);
      PromotedTarget := False;
    except
      on E2: Exception do
        SecondaryError := 'Rollback restore of staging directory failed: ' + E2.Message;
    end;
  end;
  if (SecondaryError = '') and (not MovedTarget) and (not PromotedTarget) then
  begin
    if not DeleteRecoveryMetadata(JournalFile, WriteError) then
      CleanupError := 'Recovery metadata could not be removed: ' + WriteError;
  end
  else
  begin
    Meta.Phase := 'rollback-failed';
    WriteRecoveryMetadata(JournalFile, Meta, WriteError);
  end;
  if not TDirectory.Exists(BackupName) then
    BackupDir := '';
  if SecondaryError <> '' then
    ErrorMessage := PrimaryError + ' | ' + SecondaryError
  else
    ErrorMessage := PrimaryError;
  if CleanupError <> '' then
    ErrorMessage := ErrorMessage + ' | ' + CleanupError;
end;

function ReplaceDirectoryKeepingEvidence(const PreviousDir, DestinationDir, InterruptedSuffix: string;
  out InterruptedDir, ErrorMessage: string): Boolean;
var
  Token: string;
  FailedDir: string;
  MovedCurrent: Boolean;
begin
  Result := False;
  ErrorMessage := '';
  InterruptedDir := '';
  Token := NewOperationToken;
  FailedDir := ExcludeTrailingPathDelimiter(DestinationDir) + InterruptedSuffix + Token;
  MovedCurrent := False;
  try
    if TDirectory.Exists(DestinationDir) then
    begin
      TDirectory.Move(DestinationDir, FailedDir);
      InterruptedDir := FailedDir;
      MovedCurrent := True;
    end;
    try
      TDirectory.Move(PreviousDir, DestinationDir);
      Result := True;
    except
      on E: Exception do
      begin
        ErrorMessage := 'Recovery promotion of previous directory failed: ' + E.Message;
        if MovedCurrent then
        begin
          try
            TDirectory.Move(FailedDir, DestinationDir);
            InterruptedDir := '';
          except
            on E2: Exception do
              ErrorMessage := ErrorMessage + ' | Restoring interrupted destination failed: ' + E2.Message;
          end;
        end;
      end;
    end;
  except
    on E: Exception do
      ErrorMessage := 'Recovery prepare failed: ' + E.Message;
  end;
end;

function RestoreConfigFromBackup(const BackupFile, AppConfigFile: string;
  out ErrorMessage: string): Boolean;
var
  Content: string;
begin
  Result := False;
  ErrorMessage := '';
  try
    Content := TFile.ReadAllText(BackupFile, TEncoding.UTF8);
    AtomicWriteTextFile(AppConfigFile, Content, TEncoding.UTF8);
    Result := True;
  except
    on E: Exception do
      ErrorMessage := 'Configuration restore from recovery backup failed: ' + E.Message;
  end;
end;

function RecoverInterruptedOperation(const Paths: TAppPaths;
  out ResultInfo: TRecoveryResult): Boolean;
var
  JournalFile: string;
  Meta: TRecoveryMetadata;
  Status: TRecoveryReadStatus;
  ReadError: string;
  PathError: string;
  StepError: string;
  InterruptedDir: string;
  MetadataError: string;
  Restored: Boolean;
begin
  ResultInfo.Performed := False;
  ResultInfo.Success := True;
  ResultInfo.Summary := 'No interrupted operation was found.';
  ClearRecoveryReport(ResultInfo.Report);
  Result := True;
  JournalFile := RecoveryJournalPath(Paths);
  if not ReadRecoveryMetadata(JournalFile, Meta, Status, ReadError) then
  begin
    ResultInfo.Performed := True;
    ResultInfo.Success := False;
    ResultInfo.Summary := 'Interrupted operation recovery was not performed: ' + ReadError;
    ResultInfo.Report.PrimaryError := ReadError;
    Result := False;
    Exit;
  end;
  case Status of
    rrsNone:
      Exit;
    rrsMalformed, rrsConflicting, rrsPathRejected, rrsUnsupportedVersion, rrsUnreadable:
      begin
        ResultInfo.Performed := True;
        ResultInfo.Success := False;
        ResultInfo.Summary := 'Interrupted operation recovery requires manual review: ' + ReadError;
        ResultInfo.Report.PrimaryError := ReadError;
        Result := False;
        Exit;
      end;
  end;
  if not ValidateRecoveryMetadata(Meta, Paths, PathError) then
  begin
    ResultInfo.Performed := True;
    ResultInfo.Success := False;
    ResultInfo.Summary := 'Interrupted operation recovery was refused: ' + PathError;
    ResultInfo.Report.PrimaryError := PathError;
    Result := False;
    Exit;
  end;
  ResultInfo.Performed := True;

  if Meta.Phase = 'committed' then
  begin
    if not DeleteRecoveryMetadata(JournalFile, MetadataError) then
    begin
      ResultInfo.Success := False;
      ResultInfo.Report.PrimaryError := MetadataError;
      ResultInfo.Summary := 'Interrupted operation recovery could not clear recovery metadata: ' + MetadataError;
      Result := False;
      Exit;
    end;
    ResultInfo.Success := True;
    ResultInfo.Summary := Format('Cleared committed %s operation %s recovery metadata.',
      [RecoveryOperationTypeName(Meta.OperationType), Meta.OperationId]);
    Exit;
  end;

  if Meta.OperationType = rotPhpSwitch then
  begin
    if ((Meta.Phase = 'promoted') or (Meta.Phase = 'restarted') or (Meta.Phase = 'verified') or
        (Meta.Phase = 'rollback-failed')) and
       ((Meta.PreviousDir = '') or not TDirectory.Exists(Meta.PreviousDir)) then
    begin
      ResultInfo.Success := False;
      ResultInfo.Report.PrimaryError := 'Previous-version directory is missing for interrupted PHP switch: ' + Meta.PreviousDir;
      ResultInfo.Summary := 'Interrupted PHP switch recovery requires manual review: previous-version directory is missing.';
      Result := False;
      Exit;
    end;
    if (Meta.ConfigBackupFile <> '') and TFile.Exists(Meta.ConfigBackupFile) then
    begin
      if not RestoreConfigFromBackup(Meta.ConfigBackupFile, Paths.AppConfigFile, StepError) then
      begin
        ResultInfo.Success := False;
        ResultInfo.Report.PrimaryError := StepError;
        ResultInfo.Summary := 'Interrupted PHP switch recovery failed: ' + StepError;
        Result := False;
        Exit;
      end;
    end
    else if (Meta.ConfigBackupFile <> '') and (Meta.Phase <> 'prepared') then
    begin
      ResultInfo.Success := False;
      ResultInfo.Report.PrimaryError := 'Recovery backup is missing for interrupted PHP switch: ' + Meta.ConfigBackupFile;
      ResultInfo.Summary := 'Interrupted PHP switch recovery requires manual review: recovery backup is missing.';
      Result := False;
      Exit;
    end;
    if (Meta.PreviousDir <> '') and TDirectory.Exists(Meta.PreviousDir) then
    begin
      if not ReplaceDirectoryKeepingEvidence(Meta.PreviousDir, Meta.DestinationDir,
        '.interrupted-', InterruptedDir, StepError) then
      begin
        ResultInfo.Success := False;
        ResultInfo.Report.PrimaryError := StepError;
        if InterruptedDir <> '' then
          ResultInfo.Report.SecondaryError := 'Interrupted destination preserved at: ' + InterruptedDir;
        ResultInfo.Summary := 'Interrupted PHP switch recovery failed: ' + StepError;
        Result := False;
        Exit;
      end;
    end;
    if (Meta.StagedDir <> '') and TDirectory.Exists(Meta.StagedDir) then
      DeleteDirectoryReported(Meta.StagedDir, ResultInfo.Report.CleanupError);
    if (Meta.ConfigBackupFile <> '') and TFile.Exists(Meta.ConfigBackupFile) then
    begin
      try
        TFile.Delete(Meta.ConfigBackupFile);
      except
        on E: Exception do
        begin
          if ResultInfo.Report.CleanupError <> '' then
            ResultInfo.Report.CleanupError := ResultInfo.Report.CleanupError + '; ';
          ResultInfo.Report.CleanupError := ResultInfo.Report.CleanupError +
            'Recovery backup cleanup failed: ' + E.Message;
        end;
      end;
    end;
  end
  else if Meta.OperationType = rotPackagePromotion then
  begin
    if (Meta.PreviousDir <> '') and TDirectory.Exists(Meta.PreviousDir) then
    begin
      Restored := False;
      if TDirectory.Exists(Meta.DestinationDir) then
        Restored := DirectoriesEqual(Meta.PreviousDir, Meta.DestinationDir, StepError);
      if not Restored then
        Restored := RestoreTargetFromBackup(Meta.PreviousDir, Meta.DestinationDir,
          NewOperationToken, StepError);
      if not Restored then
      begin
        ResultInfo.Success := False;
        ResultInfo.Report.PrimaryError := StepError;
        ResultInfo.Report.SecondaryError := 'Previous package content retained at: ' + Meta.PreviousDir;
        ResultInfo.Summary := 'Interrupted package promotion recovery failed: ' + StepError;
        Result := False;
        Exit;
      end;
    end
    else if (Meta.Phase = 'moved-previous') or (Meta.Phase = 'promoted') or (Meta.Phase = 'rollback-failed') then
    begin
      ResultInfo.Success := False;
      ResultInfo.Report.PrimaryError := 'Previous-version directory is missing for interrupted package promotion: ' + Meta.PreviousDir;
      ResultInfo.Summary := 'Interrupted package promotion recovery requires manual review: previous-version directory is missing.';
      Result := False;
      Exit;
    end;
  end
  else
  begin
    if (Meta.PreviousDir <> '') and TDirectory.Exists(Meta.PreviousDir) then
    begin
      if not ReplaceDirectoryKeepingEvidence(Meta.PreviousDir, Meta.DestinationDir,
        '.interrupted-', InterruptedDir, StepError) then
      begin
        ResultInfo.Success := False;
        ResultInfo.Report.PrimaryError := StepError;
        if InterruptedDir <> '' then
          ResultInfo.Report.SecondaryError := 'Interrupted destination preserved at: ' + InterruptedDir;
        ResultInfo.Summary := 'Interrupted snapshot restore recovery failed: ' + StepError;
        Result := False;
        Exit;
      end;
    end
    else if (Meta.Phase = 'moved-previous') or (Meta.Phase = 'promoted') or (Meta.Phase = 'rollback-failed') then
    begin
      ResultInfo.Success := False;
      ResultInfo.Report.PrimaryError := 'Previous-version directory is missing for interrupted snapshot restore: ' + Meta.PreviousDir;
      ResultInfo.Summary := 'Interrupted snapshot restore recovery requires manual review: previous-version directory is missing.';
      Result := False;
      Exit;
    end;
    if (Meta.StagedDir <> '') and TDirectory.Exists(Meta.StagedDir) then
      DeleteDirectoryReported(Meta.StagedDir, ResultInfo.Report.CleanupError);
  end;

  if ResultInfo.Report.CleanupError <> '' then
  begin
    ResultInfo.Success := False;
    ResultInfo.Summary := 'Interrupted operation recovery cleanup is incomplete: ' + ResultInfo.Report.CleanupError;
    Result := False;
    Exit;
  end;
  if not DeleteRecoveryMetadata(JournalFile, MetadataError) then
  begin
    ResultInfo.Success := False;
    ResultInfo.Report.PrimaryError := MetadataError;
    ResultInfo.Summary := 'Interrupted operation recovery could not clear recovery metadata: ' + MetadataError;
    Result := False;
    Exit;
  end;
  ResultInfo.Success := True;
  ResultInfo.Summary := Format('Recovered interrupted %s operation %s.',
    [RecoveryOperationTypeName(Meta.OperationType), Meta.OperationId]);
end;

function IsRelativePathText(const PathValue: string): Boolean;
begin
  Result := not ((Length(PathValue) >= 3) and (PathValue[2] = ':') and
    ((PathValue[3] = '\') or (PathValue[3] = '/'))) and not PathValue.StartsWith('\\');
end;

function BytesEqual(const A, B: TArray<Byte>): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Length(A) <> Length(B) then
    Exit;
  for I := 0 to High(A) do
    if A[I] <> B[I] then
      Exit;
  Result := True;
end;

function HashBytes(const Data: TArray<Byte>): string;
var
  Stream: TMemoryStream;
begin
  Stream := TMemoryStream.Create;
  try
    if Length(Data) > 0 then
      Stream.WriteBuffer(Data[0], Length(Data));
    Stream.Position := 0;
    Result := THashSHA2.GetHashString(Stream);
  finally
    Stream.Free;
  end;
end;

function SnapshotManifestPath(const SnapshotDir: string): string;
begin
  Result := TPath.Combine(SnapshotDir, SnapshotManifestFileName);
end;

function CreateVerifiedSnapshot(const SourceDir, SnapshotDir: string; out ErrorMessage: string): Boolean;
var
  Files: TStringList;
  JsonRoot: TJSONObject;
  JsonFiles: TJSONArray;
  JsonEntry: TJSONObject;
  I: Integer;
  RelName: string;
  FullName: string;
  Bytes: TArray<Byte>;
begin
  Result := False;
  ErrorMessage := '';
  if not TDirectory.Exists(SourceDir) then
  begin
    ErrorMessage := 'Snapshot source directory not found: ' + SourceDir;
    Exit;
  end;
  if TDirectory.Exists(SnapshotDir) or TFile.Exists(SnapshotDir) then
  begin
    ErrorMessage := 'Rollback snapshot already exists: ' + SnapshotDir;
    Exit;
  end;
  if not CopyDirectoryVerified(SourceDir, SnapshotDir, ErrorMessage) then
  begin
    DeleteDirectoryQuietly(SnapshotDir);
    Exit;
  end;
  Files := TStringList.Create;
  JsonRoot := TJSONObject.Create;
  try
    CollectRelativeFiles(SnapshotDir, '', Files);
    JsonFiles := TJSONArray.Create;
    for I := 0 to Files.Count - 1 do
    begin
      RelName := Files[I];
      if RelName.EndsWith('\') then
        Continue;
      FullName := TPath.Combine(SnapshotDir, RelName);
      Bytes := TFile.ReadAllBytes(FullName);
      JsonEntry := TJSONObject.Create;
      JsonEntry.AddPair('path', RelName.Replace('\', '/'));
      JsonEntry.AddPair('size', TJSONNumber.Create(Length(Bytes)));
      JsonEntry.AddPair('sha256', HashBytes(Bytes));
      JsonFiles.AddElement(JsonEntry);
    end;
    JsonRoot.AddPair('formatVersion', TJSONNumber.Create(SnapshotManifestVersion));
    JsonRoot.AddPair('files', JsonFiles);
    try
      AtomicWriteTextFile(SnapshotManifestPath(SnapshotDir), JsonRoot.ToJSON, TEncoding.UTF8);
      Result := True;
    except
      on E: Exception do
      begin
        ErrorMessage := 'Rollback snapshot metadata could not be written: ' + E.Message;
        DeleteDirectoryQuietly(SnapshotDir);
      end;
    end;
  finally
    JsonRoot.Free;
    Files.Free;
  end;
end;

function VerifySnapshotInventory(const SnapshotDir: string; out ErrorMessage: string): Boolean;
var
  ManifestFile: string;
  ManifestText: string;
  JsonValue: TJSONValue;
  Root: TJSONObject;
  VersionValue: TJSONValue;
  FilesArrayValue: TJSONValue;
  FilesArray: TJSONArray;
  EntryValue: TJSONValue;
  Entry: TJSONObject;
  PathValue: TJSONValue;
  SizeValue: TJSONValue;
  HashValue: TJSONValue;
  RelName: string;
  FullName: string;
  Bytes: TArray<Byte>;
  Files: TStringList;
  I: Integer;
  Index: Integer;
begin
  Result := False;
  ErrorMessage := '';
  if not TDirectory.Exists(SnapshotDir) then
  begin
    ErrorMessage := 'Restore snapshot directory not found: ' + SnapshotDir;
    Exit;
  end;
  ManifestFile := SnapshotManifestPath(SnapshotDir);
  if not TFile.Exists(ManifestFile) then
  begin
    ErrorMessage := 'Rollback snapshot metadata is missing: ' + ManifestFile;
    Exit;
  end;
  try
    ManifestText := TFile.ReadAllText(ManifestFile, TEncoding.UTF8);
  except
    on E: Exception do
    begin
      ErrorMessage := 'Rollback snapshot metadata could not be read: ' + E.Message;
      Exit;
    end;
  end;
  JsonValue := nil;
  try
    try
      JsonValue := TJSONObject.ParseJSONValue(ManifestText);
    except
      on E: Exception do
      begin
        ErrorMessage := 'Rollback snapshot metadata is malformed: ' + E.Message;
        Exit;
      end;
    end;
    if (JsonValue = nil) or not (JsonValue is TJSONObject) then
    begin
      ErrorMessage := 'Rollback snapshot metadata is malformed: expected a JSON object.';
      Exit;
    end;
    Root := TJSONObject(JsonValue);
    VersionValue := Root.GetValue('formatVersion');
    if (VersionValue = nil) or not (VersionValue is TJSONNumber) or
       (TJSONNumber(VersionValue).AsInt <> SnapshotManifestVersion) then
    begin
      ErrorMessage := 'Rollback snapshot metadata format version is missing or not supported.';
      Exit;
    end;
    FilesArrayValue := Root.GetValue('files');
    if (FilesArrayValue = nil) or not (FilesArrayValue is TJSONArray) then
    begin
      ErrorMessage := 'Rollback snapshot metadata is malformed: files inventory is missing.';
      Exit;
    end;
    FilesArray := TJSONArray(FilesArrayValue);
    Files := TStringList.Create;
    try
      CollectRelativeFiles(SnapshotDir, '', Files);
      for I := Files.Count - 1 downto 0 do
        if SameText(Files[I], SnapshotManifestFileName) then
          Files.Delete(I);
      for I := 0 to FilesArray.Count - 1 do
      begin
        EntryValue := FilesArray.Items[I];
        if not (EntryValue is TJSONObject) then
        begin
          ErrorMessage := 'Rollback snapshot metadata is malformed: file entry is not an object.';
          Exit;
        end;
        Entry := TJSONObject(EntryValue);
        PathValue := Entry.GetValue('path');
        if (PathValue = nil) or not (PathValue is TJSONString) then
        begin
          ErrorMessage := 'Rollback snapshot metadata is malformed: file path is missing.';
          Exit;
        end;
        RelName := TJSONString(PathValue).Value.Replace('/', '\');
        if (RelName = '') or TPath.IsPathRooted(RelName) or HasParentTraversalSegment(RelName) then
        begin
          ErrorMessage := 'Rollback snapshot metadata contains an unsafe path: ' + RelName;
          Exit;
        end;
        Index := Files.IndexOf(RelName);
        if Index < 0 then
        begin
          ErrorMessage := 'Rollback snapshot inventory mismatch: file is not present or listed twice: ' + RelName;
          Exit;
        end;
        FullName := TPath.Combine(SnapshotDir, RelName);
        Bytes := TFile.ReadAllBytes(FullName);
        SizeValue := Entry.GetValue('size');
        if (SizeValue = nil) or not (SizeValue is TJSONNumber) or
           (TJSONNumber(SizeValue).AsInt64 <> Length(Bytes)) then
        begin
          ErrorMessage := 'Rollback snapshot size mismatch for ' + RelName;
          Exit;
        end;
        HashValue := Entry.GetValue('sha256');
        if (HashValue = nil) or not (HashValue is TJSONString) or
           not SameText(TJSONString(HashValue).Value, HashBytes(Bytes)) then
        begin
          ErrorMessage := 'Rollback snapshot hash mismatch for ' + RelName;
          Exit;
        end;
        Files.Delete(Index);
      end;
      if Files.Count > 0 then
      begin
        ErrorMessage := 'Rollback snapshot inventory mismatch: file is missing from metadata: ' + Files[0];
        Exit;
      end;
      Result := True;
    finally
      Files.Free;
    end;
  finally
    JsonValue.Free;
  end;
end;

function HasReparsePointInExistingPath(const PathValue: string): Boolean;
var
  Current: string;
  Parent: string;
  Attributes: Cardinal;
begin
  Result := False;
  Current := ExcludeTrailingPathDelimiter(TPath.GetFullPath(PathValue));
  while Current <> '' do
  begin
    Attributes := GetFileAttributesW(PChar(Current));
    if Attributes <> Cardinal(INVALID_FILE_ATTRIBUTES) then
      if (Attributes and FILE_ATTRIBUTE_REPARSE_POINT) <> 0 then
        Exit(True);
    Parent := TPath.GetDirectoryName(Current);
    if SameText(Parent, Current) then
      Break;
    Current := Parent;
  end;
end;

function ValidateRestorePathContainment(const Paths: TAppPaths; const SnapshotDir, RestoreDir: string;
  out ErrorMessage: string): Boolean;
var
  FullSnapshot: string;
  FullRestore: string;
  FullRoot: string;
begin
  Result := False;
  ErrorMessage := '';
  if Trim(SnapshotDir) = '' then
  begin
    ErrorMessage := 'Restore snapshot path is required.';
    Exit;
  end;
  if Trim(RestoreDir) = '' then
  begin
    ErrorMessage := 'Restore destination path is required.';
    Exit;
  end;
  if IsRelativePathText(SnapshotDir) or HasParentTraversalSegment(SnapshotDir) then
  begin
    ErrorMessage := 'Restore snapshot path must be an absolute path without traversal: ' + SnapshotDir;
    Exit;
  end;
  if IsRelativePathText(RestoreDir) or HasParentTraversalSegment(RestoreDir) then
  begin
    ErrorMessage := 'Restore destination path must be an absolute path without traversal: ' + RestoreDir;
    Exit;
  end;
  FullSnapshot := ExcludeTrailingPathDelimiter(TPath.GetFullPath(SnapshotDir));
  FullRestore := ExcludeTrailingPathDelimiter(TPath.GetFullPath(RestoreDir));
  FullRoot := ExcludeTrailingPathDelimiter(TPath.GetFullPath(Paths.AppRoot));
  if (FullRoot = '') or (Length(FullRoot) < 4) or not IsPathInsideRoot(FullRestore, FullRoot) then
  begin
    ErrorMessage := 'Restore destination is outside the application root: ' + RestoreDir;
    Exit;
  end;
  if not IsPathInsideRoot(FullSnapshot, FullRoot) then
  begin
    ErrorMessage := 'Restore snapshot is outside the application root: ' + SnapshotDir;
    Exit;
  end;
  if not IsPathInsideRoot(FullSnapshot, Paths.UpdatesDir) then
  begin
    ErrorMessage := 'Restore snapshot is outside the rollback snapshot workspace: ' + SnapshotDir;
    Exit;
  end;
  if not (IsPathInsideRoot(FullRestore, Paths.UpdatesDir) or
    IsPathInsideRoot(FullRestore, Paths.RuntimeDir)) then
  begin
    ErrorMessage := 'Restore destination is outside the approved restore workspace: ' + RestoreDir;
    Exit;
  end;
  if SameText(FullSnapshot, FullRestore) or IsPathInsideRoot(FullRestore, FullSnapshot) or
     IsPathInsideRoot(FullSnapshot, FullRestore) then
  begin
    ErrorMessage := 'Restore snapshot and destination must not overlap: ' + SnapshotDir + ' / ' + RestoreDir;
    Exit;
  end;
  if HasReparsePointInExistingPath(FullSnapshot) or HasReparsePointInExistingPath(FullRestore) then
  begin
    ErrorMessage := 'Restore path contains a reparse point that is not safe to replace: ' +
      SnapshotDir + ' / ' + RestoreDir;
    Exit;
  end;
  Result := True;
end;

function RestoreSnapshotInternal(const SnapshotDir, RestoreDir, StageDir, PrevDir: string;
  out Report: TRecoveryReport; out ErrorMessage: string): Boolean;
var
  FailedDir: string;
  Token: string;
  CopyError: string;
  VerifyError: string;
  MovedPrevious: Boolean;
begin
  Result := False;
  ErrorMessage := '';
  ClearRecoveryReport(Report);
  Token := NewOperationToken;
  FailedDir := ExcludeTrailingPathDelimiter(RestoreDir) + '.failed-' + Token;
  MovedPrevious := False;
  try
    if not CopyDirectoryVerified(SnapshotDir, StageDir, CopyError) then
    begin
      Report.PrimaryError := 'Staging copy from snapshot failed: ' + CopyError;
      ErrorMessage := Report.PrimaryError;
      Exit;
    end;
    if TDirectory.Exists(RestoreDir) then
    begin
      try
        TDirectory.Move(RestoreDir, PrevDir);
        MovedPrevious := True;
      except
        on E: Exception do
        begin
          Report.PrimaryError := 'Destination rename failed: ' + E.Message;
          Report.RollbackAttempted := False;
          ErrorMessage := Report.PrimaryError;
          Exit;
        end;
      end;
    end;
    try
      TDirectory.Move(StageDir, RestoreDir);
    except
      on E: Exception do
      begin
        Report.PrimaryError := 'Stage promotion failed: ' + E.Message;
        Report.RollbackAttempted := MovedPrevious;
        if MovedPrevious then
        begin
          try
            TDirectory.Move(PrevDir, RestoreDir);
            Report.RollbackSucceeded := True;
          except
            on E2: Exception do
              Report.SecondaryError := 'Rollback restore failed: ' + E2.Message;
          end;
        end
        else
          Report.RollbackSucceeded := True;
        if Report.SecondaryError <> '' then
          ErrorMessage := Report.PrimaryError + ' | ' + Report.SecondaryError
        else
          ErrorMessage := Report.PrimaryError;
        Exit;
      end;
    end;
    if not DirectoriesEqual(SnapshotDir, RestoreDir, VerifyError) then
    begin
      Report.PrimaryError := 'Promoted destination verification failed: ' + VerifyError;
      Report.RollbackAttempted := True;
      try
        if TDirectory.Exists(RestoreDir) then
          TDirectory.Move(RestoreDir, FailedDir);
        if MovedPrevious then
        begin
          TDirectory.Move(PrevDir, RestoreDir);
          Report.RollbackSucceeded := True;
        end
        else
          Report.RollbackSucceeded := True;
      except
        on E2: Exception do
          Report.SecondaryError := 'Rollback after verification failure failed: ' + E2.Message;
      end;
      if Report.SecondaryError <> '' then
        ErrorMessage := Report.PrimaryError + ' | ' + Report.SecondaryError
      else
        ErrorMessage := Report.PrimaryError;
      Exit;
    end;
    if MovedPrevious then
    begin
      try
        TDirectory.Delete(PrevDir, True);
      except
        on E2: Exception do
          Report.CleanupError := 'Previous-version cleanup failed: ' + E2.Message;
      end;
    end;
    Report.RollbackSucceeded := False;
    Result := True;
  finally
    if TDirectory.Exists(StageDir) then
      DeleteDirectoryQuietly(StageDir);
  end;
end;

function RestoreSnapshotTransaction(const Paths: TAppPaths; const SnapshotDir, RestoreDir: string;
  out Report: TRecoveryReport; out ErrorMessage: string): Boolean;
var
  Token: string;
  StageDir: string;
  PrevDir: string;
  JournalFile: string;
  Metadata: TRecoveryMetadata;
  MetaError: string;
begin
  Result := False;
  ErrorMessage := '';
  ClearRecoveryReport(Report);
  if not ValidateRestorePathContainment(Paths, SnapshotDir, RestoreDir, ErrorMessage) then
  begin
    Report.PrimaryError := ErrorMessage;
    Exit;
  end;
  if not VerifySnapshotInventory(SnapshotDir, ErrorMessage) then
  begin
    Report.PrimaryError := ErrorMessage;
    Exit;
  end;
  Token := NewOperationToken;
  StageDir := ExcludeTrailingPathDelimiter(RestoreDir) + '.stage-' + Token;
  PrevDir := ExcludeTrailingPathDelimiter(RestoreDir) + '.prev-' + Token;
  JournalFile := RecoveryJournalPath(Paths);
  Metadata.FormatVersion := RecoveryMetadataVersion;
  Metadata.OperationId := NewOperationId;
  Metadata.OperationType := rotSnapshotRestore;
  Metadata.PreviousValue := '';
  Metadata.IntendedValue := '';
  Metadata.ConfigBackupFile := '';
  Metadata.StagedDir := StageDir;
  Metadata.PreviousDir := PrevDir;
  Metadata.DestinationDir := RestoreDir;
  Metadata.Phase := 'prepared';
  Metadata.StartedUtc := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', Now);
  if not WriteRecoveryMetadata(JournalFile, Metadata, MetaError) then
  begin
    ErrorMessage := 'Recovery metadata could not be established: ' + MetaError;
    Report.PrimaryError := ErrorMessage;
    Exit;
  end;
  Result := RestoreSnapshotInternal(SnapshotDir, RestoreDir, StageDir, PrevDir, Report, ErrorMessage);
  if Result then
  begin
    Metadata.Phase := 'committed';
    if not WriteRecoveryMetadata(JournalFile, Metadata, MetaError) then
    begin
      if Report.CleanupError <> '' then
        Report.CleanupError := Report.CleanupError + '; ';
      Report.CleanupError := Report.CleanupError + 'Recovery metadata update failed after restore: ' + MetaError;
    end
    else if not DeleteRecoveryMetadata(JournalFile, MetaError) then
    begin
      if Report.CleanupError <> '' then
        Report.CleanupError := Report.CleanupError + '; ';
      Report.CleanupError := Report.CleanupError + 'Recovery metadata cleanup failed: ' + MetaError;
    end;
  end
  else
  begin
    if (not Report.RollbackAttempted) or (Report.RollbackSucceeded and (Report.SecondaryError = '')) then
    begin
      if not DeleteRecoveryMetadata(JournalFile, MetaError) then
      begin
        if Report.CleanupError <> '' then
          Report.CleanupError := Report.CleanupError + '; ';
        Report.CleanupError := Report.CleanupError + 'Recovery metadata cleanup failed: ' + MetaError;
      end;
    end
    else
    begin
      Metadata.Phase := 'rollback-failed';
      WriteRecoveryMetadata(JournalFile, Metadata, MetaError);
    end;
  end;
end;

end.
