unit UniWamp.TestIsolation;

interface

uses
  System.SysUtils;

type
  ETestIsolationError = class(Exception);

  { Test-owned isolation fixture. Creates a unique root directory with an ownership
    marker, provides disposable hosts-file and secret-store paths, records environment
    overrides with their original values and restores them on cleanup. }
  TTestIsolation = class
  private
    FRootDir: string;
    FRunBaseDir: string;
    FTempRootDir: string;
    FMarkerFile: string;
    FToken: string;
    FEnvNames: TArray<string>;
    FEnvValues: TArray<string>;
    FEnvHadValue: TArray<Boolean>;
    FCleaned: Boolean;
    function IndexOfEnvironment(const Name: string): Integer;
    procedure ClearEnvironmentRecords;
    procedure RestoreAllEnvironment;
    procedure EnsureActive;
  public
    constructor Create(const FixtureName: string; const BaseDir: string = '');
    destructor Destroy; override;
    property RootDir: string read FRootDir;
    function ChildDir(const ChildName: string): string;
    function OwnedPath(const RelativePath: string): string;
    function CreateHostsFile(const InitialText: string = ''): string;
    function StateRootDir: string;
    property TempRootDir: string read FTempRootDir;
    procedure SetEnvironment(const Name, Value: string);
    procedure ApplyHostsOverride(const HostsFile: string);
    procedure ApplyLocalAppDataOverride;
    procedure ApplyTempOverride;
    procedure RestoreEnvironment;
    procedure Cleanup;
  end;

{ Path safety helpers. All of them reject unsafe paths before any mutation. }
function IsOwnedPathSafe(const CandidatePath, OwnedRoot: string; out Reason: string): Boolean;
function ValidateOwnedPath(const CandidatePath, OwnedRoot: string): string;
procedure DeleteOwnedTree(const CandidatePath, OwnedRoot: string);
function RequiredTestOverride(const Name: string): string;
function EnvironmentVariableExists(const Name: string): Boolean;

implementation

uses
  Winapi.Windows,
  System.StrUtils,
  System.IOUtils,
  System.Classes;

const
  IsolationMarkerFileName = '.uniwamp-test-root';
  IsolationRunsFolderName = 'UniWampTestRuns';

function NormalizeSlashes(const Value: string): string;
begin
  Result := StringReplace(Value, '/', '\', [rfReplaceAll]);
end;

function TrimTrailingSeparators(const Value: string): string;
begin
  Result := Value;
  while (Length(Result) > 3) and (Result[Length(Result)] = '\') do
    Delete(Result, Length(Result), 1);
  if (Length(Result) = 3) and (Result[2] = ':') and (Result[3] <> '\') then
    Result := Result + '\';
end;

function HasParentTraversal(const Value: string): Boolean;
var
  Segment: string;
begin
  Result := False;
  for Segment in NormalizeSlashes(Value).Split(['\']) do
    if Segment = '..' then
      Exit(True);
end;

function NormalizeForCompare(const Value: string): string;
begin
  Result := TrimTrailingSeparators(NormalizeSlashes(TPath.GetFullPath(NormalizeSlashes(Value))));
end;

function IsFilesystemRoot(const NormalizedPath: string): Boolean;
var
  Root: string;
begin
  if (Length(NormalizedPath) = 2) and (NormalizedPath[2] = ':') then
    Exit(True);
  Root := NormalizeSlashes(TPath.GetPathRoot(NormalizedPath));
  Result := (Root <> '') and SameText(TrimTrailingSeparators(NormalizedPath),
    TrimTrailingSeparators(Root));
end;

function PathIsWithin(const Candidate, Root: string): Boolean;
begin
  if SameText(Candidate, Root) then
    Exit(True);
  Result := StartsText(Root + '\', Candidate);
end;

function IsReparsePoint(const Path: string): Boolean;
var
  Attrs: DWORD;
begin
  Attrs := GetFileAttributesW(PChar(Path));
  Result := (Attrs <> INVALID_FILE_ATTRIBUTES) and
    ((Attrs and FILE_ATTRIBUTE_REPARSE_POINT) <> 0);
end;

function HasReparsePointOnPath(const Candidate, OwnedRoot: string): Boolean;
var
  Relative: string;
  Current: string;
  Segment: string;
begin
  Result := False;
  if IsReparsePoint(OwnedRoot) then
    Exit(True);
  Relative := Copy(Candidate, Length(OwnedRoot) + 1, MaxInt);
  Current := OwnedRoot;
  for Segment in Relative.Split(['\']) do
  begin
    if Segment = '' then
      Continue;
    Current := TPath.Combine(Current, Segment);
    if GetFileAttributesW(PChar(Current)) = INVALID_FILE_ATTRIBUTES then
      Break;
    if IsReparsePoint(Current) then
      Exit(True);
  end;
end;

function TryResolveFinalPath(const Path: string; out Resolved: string): Boolean;
var
  Handle: THandle;
  Buffer: array[0..1023] of WideChar;
  LengthNeeded: DWORD;
  Text: string;
begin
  Result := False;
  Resolved := '';
  Handle := CreateFileW(PChar(Path), 0,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, 0);
  if Handle = INVALID_HANDLE_VALUE then
    Exit;
  try
    LengthNeeded := GetFinalPathNameByHandleW(Handle, @Buffer[0], Length(Buffer),
      FILE_NAME_NORMALIZED or VOLUME_NAME_DOS);
    if (LengthNeeded > 0) and (LengthNeeded < DWORD(Length(Buffer))) then
    begin
      SetString(Text, PWideChar(@Buffer[0]), LengthNeeded);
      if StartsText('\\?\', Text) then
        Delete(Text, 1, 4);
      Resolved := TrimTrailingSeparators(NormalizeSlashes(Text));
      Result := Resolved <> '';
    end;
  finally
    CloseHandle(Handle);
  end;
end;

function IsOwnedPathSafe(const CandidatePath, OwnedRoot: string; out Reason: string): Boolean;
var
  Candidate: string;
  Root: string;
  FinalRoot: string;
  FinalCandidate: string;
begin
  Result := False;
  Reason := '';
  if Trim(CandidatePath) = '' then
  begin
    Reason := 'candidate path is empty';
    Exit;
  end;
  if Trim(OwnedRoot) = '' then
  begin
    Reason := 'owned root is empty';
    Exit;
  end;
  if HasParentTraversal(CandidatePath) or HasParentTraversal(OwnedRoot) then
  begin
    Reason := 'parent traversal is not allowed';
    Exit;
  end;
  if (not TPath.IsPathRooted(NormalizeSlashes(CandidatePath))) or
     (not TPath.IsPathRooted(NormalizeSlashes(OwnedRoot))) then
  begin
    Reason := 'path must be absolute';
    Exit;
  end;
  Candidate := NormalizeForCompare(CandidatePath);
  Root := NormalizeForCompare(OwnedRoot);
  if IsFilesystemRoot(Candidate) then
  begin
    Reason := 'drive root is not allowed';
    Exit;
  end;
  if IsFilesystemRoot(Root) then
  begin
    Reason := 'owned root cannot be a drive root';
    Exit;
  end;
  if not PathIsWithin(Candidate, Root) then
  begin
    Reason := 'path is outside the owned root';
    Exit;
  end;
  if HasReparsePointOnPath(Candidate, Root) then
  begin
    Reason := 'junction or reparse-point escape is not allowed';
    Exit;
  end;
  if TryResolveFinalPath(Root, FinalRoot) and TryResolveFinalPath(Candidate, FinalCandidate) then
    if not PathIsWithin(FinalCandidate, FinalRoot) then
    begin
      Reason := 'resolved path escapes the owned root';
      Exit;
    end;
  Result := True;
end;

function ValidateOwnedPath(const CandidatePath, OwnedRoot: string): string;
var
  Reason: string;
begin
  if not IsOwnedPathSafe(CandidatePath, OwnedRoot, Reason) then
    raise ETestIsolationError.CreateFmt('Unsafe isolation path rejected (%s): %s',
      [Reason, CandidatePath]);
  Result := NormalizeForCompare(CandidatePath);
end;

procedure EnsureNoReparseInTree(const DirectoryPath: string);
var
  Entry: string;
begin
  for Entry in TDirectory.GetFileSystemEntries(DirectoryPath) do
  begin
    if IsReparsePoint(Entry) then
      raise ETestIsolationError.Create('Refusing to clean reparse point or junction: ' + Entry);
    if DirectoryExists(Entry) then
      EnsureNoReparseInTree(Entry);
  end;
end;

procedure DeleteTreeRecursive(const DirectoryPath: string);
var
  Entry: string;
  Attrs: DWORD;
begin
  for Entry in TDirectory.GetFileSystemEntries(DirectoryPath) do
  begin
    Attrs := GetFileAttributesW(PChar(Entry));
    if Attrs = INVALID_FILE_ATTRIBUTES then
      Continue;
    if (Attrs and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
    begin
      if (Attrs and FILE_ATTRIBUTE_REPARSE_POINT) <> 0 then
        raise ETestIsolationError.Create('Refusing to clean reparse point or junction: ' + Entry);
      if (Attrs and FILE_ATTRIBUTE_READONLY) <> 0 then
        SetFileAttributesW(PChar(Entry), FILE_ATTRIBUTE_DIRECTORY);
      DeleteTreeRecursive(Entry);
    end
    else
    begin
      if (Attrs and (FILE_ATTRIBUTE_READONLY or FILE_ATTRIBUTE_HIDDEN or FILE_ATTRIBUTE_SYSTEM)) <> 0 then
        SetFileAttributesW(PChar(Entry), FILE_ATTRIBUTE_NORMAL);
      if not DeleteFileW(PChar(Entry)) then
        raise ETestIsolationError.CreateFmt('Failed to delete test file %s: %s',
          [Entry, SysErrorMessage(GetLastError)]);
    end;
  end;
  SetFileAttributesW(PChar(DirectoryPath), FILE_ATTRIBUTE_DIRECTORY);
  if not RemoveDirectoryW(PChar(DirectoryPath)) then
    raise ETestIsolationError.CreateFmt('Failed to remove test directory %s: %s',
      [DirectoryPath, SysErrorMessage(GetLastError)]);
end;

procedure DeleteOwnedTree(const CandidatePath, OwnedRoot: string);
var
  Candidate: string;
  Root: string;
begin
  Candidate := ValidateOwnedPath(CandidatePath, OwnedRoot);
  Root := NormalizeForCompare(OwnedRoot);
  if SameText(Candidate, Root) and not FileExists(TPath.Combine(Candidate, IsolationMarkerFileName)) then
    raise ETestIsolationError.Create('Refusing to delete an unowned directory (ownership marker missing): ' + Candidate);
  if not FileExists(Candidate) and not DirectoryExists(Candidate) then
    Exit;
  if FileExists(Candidate) then
  begin
    if (GetFileAttributesW(PChar(Candidate)) and FILE_ATTRIBUTE_READONLY) <> 0 then
      SetFileAttributesW(PChar(Candidate), FILE_ATTRIBUTE_NORMAL);
    if not DeleteFileW(PChar(Candidate)) then
      raise ETestIsolationError.CreateFmt('Failed to delete test file %s: %s',
        [Candidate, SysErrorMessage(GetLastError)]);
    Exit;
  end;
  EnsureNoReparseInTree(Candidate);
  DeleteTreeRecursive(Candidate);
end;

function EnvironmentVariableExists(const Name: string): Boolean;
var
  Required: DWORD;
  LastError: DWORD;
begin
  SetLastError(0);
  Required := GetEnvironmentVariableW(PChar(Name), nil, 0);
  LastError := GetLastError();
  if Required > 0 then
    Exit(True);
  Result := LastError = 0;
end;

function RequiredTestOverride(const Name: string): string;
begin
  if Trim(Name) = '' then
    raise ETestIsolationError.Create('Required test override name is empty');
  if not EnvironmentVariableExists(Name) then
    raise ETestIsolationError.CreateFmt('Required test override %s is not set; refusing to fall back to a production path', [Name]);
  Result := GetEnvironmentVariable(Name);
  if Trim(Result) = '' then
    raise ETestIsolationError.CreateFmt('Required test override %s is empty; refusing to fall back to a production path', [Name]);
end;

{ TTestIsolation }

constructor TTestIsolation.Create(const FixtureName: string; const BaseDir: string);
var
  CleanName: string;
  Ch: Char;
  Token: string;
  Reason: string;
  ProbePath: string;
begin
  inherited Create;
  CleanName := Trim(FixtureName);
  if CleanName = '' then
    raise ETestIsolationError.Create('Fixture name is required');
  for Ch in CleanName do
    if not CharInSet(Ch, ['A'..'Z', 'a'..'z', '0'..'9', '-', '_']) then
      raise ETestIsolationError.CreateFmt('Fixture name contains unsupported characters: %s', [FixtureName]);
  if Trim(BaseDir) = '' then
    FRunBaseDir := TPath.Combine(TPath.GetTempPath, IsolationRunsFolderName)
  else
  begin
    if HasParentTraversal(BaseDir) or (not TPath.IsPathRooted(NormalizeSlashes(BaseDir))) then
      raise ETestIsolationError.Create('Isolation base directory must be absolute and must not contain parent traversal');
    FRunBaseDir := NormalizeForCompare(BaseDir);
    if IsFilesystemRoot(FRunBaseDir) then
      raise ETestIsolationError.Create('Isolation base directory cannot be a drive root');
  end;
  TDirectory.CreateDirectory(FRunBaseDir);
  ProbePath := TPath.Combine(FRunBaseDir, CleanName);
  if not IsOwnedPathSafe(ProbePath, FRunBaseDir, Reason) then
    raise ETestIsolationError.CreateFmt('Isolation base directory rejected (%s): %s', [Reason, FRunBaseDir]);
  Token := TGuid.NewGuid.ToString;
  Token := StringReplace(Token, '-', '', [rfReplaceAll]);
  Token := StringReplace(Token, '{', '', [rfReplaceAll]);
  Token := StringReplace(Token, '}', '', [rfReplaceAll]);
  Token := Copy(Token, 1, 16);
  FToken := Token;
  FRootDir := TPath.Combine(FRunBaseDir, CleanName + '-' + Token);
  TDirectory.CreateDirectory(FRootDir);
  FMarkerFile := TPath.Combine(FRootDir, IsolationMarkerFileName);
  TFile.WriteAllText(FMarkerFile, FToken, TEncoding.ASCII);
  FTempRootDir := TPath.Combine(FRootDir, 'temp');
  TDirectory.CreateDirectory(FTempRootDir);
end;

destructor TTestIsolation.Destroy;
begin
  if not FCleaned then
    try
      Cleanup;
    except
      on E: Exception do
        ;
    end;
  inherited;
end;

procedure TTestIsolation.EnsureActive;
begin
  if FCleaned then
    raise ETestIsolationError.Create('Isolation fixture has already been cleaned up');
end;

function TTestIsolation.IndexOfEnvironment(const Name: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FEnvNames) do
    if SameText(FEnvNames[I], Name) then
      Exit(I);
  Result := -1;
end;

procedure TTestIsolation.ClearEnvironmentRecords;
begin
  SetLength(FEnvNames, 0);
  SetLength(FEnvValues, 0);
  SetLength(FEnvHadValue, 0);
end;

procedure TTestIsolation.RestoreAllEnvironment;
var
  I: Integer;
  OldValue: string;
  Failure: string;
  FailureCode: DWORD;
begin
  Failure := '';
  FailureCode := 0;
  for I := High(FEnvNames) downto 0 do
  begin
    if FEnvHadValue[I] then
    begin
      OldValue := FEnvValues[I];
      if not SetEnvironmentVariableW(PChar(FEnvNames[I]), PChar(OldValue)) then
        if Failure = '' then
        begin
          Failure := FEnvNames[I];
          FailureCode := GetLastError();
        end;
    end
    else if not SetEnvironmentVariableW(PChar(FEnvNames[I]), nil) then
    begin
      if (Failure = '') and (GetLastError() <> ERROR_ENVVAR_NOT_FOUND) then
      begin
        Failure := FEnvNames[I];
        FailureCode := GetLastError();
      end;
    end;
  end;
  if Failure <> '' then
    raise ETestIsolationError.CreateFmt('Failed to restore environment override %s: %s',
      [Failure, SysErrorMessage(FailureCode)]);
end;

function TTestIsolation.ChildDir(const ChildName: string): string;
var
  CleanName: string;
  Ch: Char;
  Token: string;
begin
  EnsureActive;
  CleanName := Trim(ChildName);
  if CleanName = '' then
    raise ETestIsolationError.Create('Child directory name is required');
  for Ch in CleanName do
    if not CharInSet(Ch, ['A'..'Z', 'a'..'z', '0'..'9', '-', '_']) then
      raise ETestIsolationError.CreateFmt('Child directory name contains unsupported characters: %s', [ChildName]);
  Token := TGuid.NewGuid.ToString;
  Token := StringReplace(Token, '-', '', [rfReplaceAll]);
  Token := StringReplace(Token, '{', '', [rfReplaceAll]);
  Token := StringReplace(Token, '}', '', [rfReplaceAll]);
  Token := Copy(Token, 1, 16);
  Result := TPath.Combine(FRootDir, CleanName + '-' + Token);
  Result := ValidateOwnedPath(Result, FRootDir);
  TDirectory.CreateDirectory(Result);
end;

function TTestIsolation.OwnedPath(const RelativePath: string): string;
var
  Value: string;
begin
  EnsureActive;
  Value := Trim(RelativePath);
  if (Value = '') or TPath.IsPathRooted(Value) or HasParentTraversal(Value) then
    raise ETestIsolationError.CreateFmt('Owned relative path rejected: %s', [RelativePath]);
  Result := ValidateOwnedPath(TPath.Combine(FRootDir, Value), FRootDir);
end;

function TTestIsolation.CreateHostsFile(const InitialText: string): string;
begin
  EnsureActive;
  Result := TPath.Combine(ChildDir('hosts'), 'hosts');
  TFile.WriteAllText(Result, InitialText, TEncoding.ASCII);
  ValidateOwnedPath(Result, FRootDir);
end;

function TTestIsolation.StateRootDir: string;
begin
  EnsureActive;
  Result := TPath.Combine(FRootDir, 'localappdata');
  Result := ValidateOwnedPath(Result, FRootDir);
  TDirectory.CreateDirectory(Result);
end;

procedure TTestIsolation.SetEnvironment(const Name, Value: string);
var
  Index: Integer;
begin
  EnsureActive;
  if Trim(Name) = '' then
    raise ETestIsolationError.Create('Environment variable name is empty');
  if Pos('=', Name) > 0 then
    raise ETestIsolationError.CreateFmt('Environment variable name is invalid: %s', [Name]);
  Index := IndexOfEnvironment(Name);
  if Index < 0 then
  begin
    Index := Length(FEnvNames);
    SetLength(FEnvNames, Index + 1);
    SetLength(FEnvValues, Index + 1);
    SetLength(FEnvHadValue, Index + 1);
    FEnvNames[Index] := Name;
    FEnvHadValue[Index] := EnvironmentVariableExists(Name);
    FEnvValues[Index] := GetEnvironmentVariable(Name);
  end;
  if not SetEnvironmentVariableW(PChar(Name), PChar(Value)) then
    raise ETestIsolationError.CreateFmt('Failed to set environment override %s: %s',
      [Name, SysErrorMessage(GetLastError)]);
end;

procedure TTestIsolation.ApplyHostsOverride(const HostsFile: string);
begin
  EnsureActive;
  if Trim(HostsFile) = '' then
    raise ETestIsolationError.Create('Hosts file override path is empty');
  ValidateOwnedPath(HostsFile, FRootDir);
  if not FileExists(HostsFile) then
    raise ETestIsolationError.Create('Hosts file override must already exist inside the fixture: ' + HostsFile);
  SetEnvironment('UNIWAMP_HOSTS_FILE', NormalizeForCompare(HostsFile));
end;

procedure TTestIsolation.ApplyLocalAppDataOverride;
var
  StateRoot: string;
begin
  EnsureActive;
  StateRoot := StateRootDir;
  if Trim(StateRoot) = '' then
    raise ETestIsolationError.Create('Disposable LOCALAPPDATA path is empty');
  SetEnvironment('LOCALAPPDATA', StateRoot);
end;

procedure TTestIsolation.ApplyTempOverride;
begin
  EnsureActive;
  if Trim(FTempRootDir) = '' then
    raise ETestIsolationError.Create('Disposable TEMP path is empty');
  SetEnvironment('TEMP', FTempRootDir);
  SetEnvironment('TMP', FTempRootDir);
end;

procedure TTestIsolation.RestoreEnvironment;
begin
  try
    RestoreAllEnvironment;
  finally
    ClearEnvironmentRecords;
  end;
end;

procedure TTestIsolation.Cleanup;
var
  RestoreErrorMessage: string;
  DeleteErrorMessage: string;
  Attempt: Integer;
begin
  if FCleaned then
    Exit;
  FCleaned := True;
  RestoreErrorMessage := '';
  DeleteErrorMessage := '';
  try
    RestoreAllEnvironment;
  except
    on E: Exception do
      RestoreErrorMessage := E.ClassName + ': ' + E.Message;
  end;
  ClearEnvironmentRecords;
  Attempt := 0;
  while Attempt < 12 do
  begin
    try
      if (FRootDir <> '') and (FileExists(FRootDir) or DirectoryExists(FRootDir)) then
        DeleteOwnedTree(FRootDir, FRootDir);
      DeleteErrorMessage := '';
      Break;
    except
      on E: Exception do
      begin
        DeleteErrorMessage := E.ClassName + ': ' + E.Message;
        Inc(Attempt);
        if Attempt < 12 then
          Sleep(500);
      end;
    end;
  end;
  if DeleteErrorMessage <> '' then
    raise ETestIsolationError.Create('Isolation cleanup failed: ' + DeleteErrorMessage);
  if RestoreErrorMessage <> '' then
    raise ETestIsolationError.Create('Isolation environment restore failed: ' + RestoreErrorMessage);
end;

end.
