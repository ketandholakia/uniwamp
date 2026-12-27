unit Core.UniWamp.HostsFileService;

interface

uses
  Winapi.Windows,
  Winapi.ShellAPI,
  System.StrUtils,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  Core.UniWamp.Config,
  Core.UniWamp.Interfaces,
  Core.UniWamp.Paths,
  Core.UniWamp.PortableFiles;

type
  THostsFileWriteProc = procedure(const FileName: string; const Content: TBytes;
    const BackupFileName: string) of object;

  THostsManagedRegionState = record
    FilePath: string;
    Exists: Boolean;
    Raw: string;
    HadManagedBlock: Boolean;
    ManagedBlock: string;
    Prefix: string;
    Suffix: string;
  end;

  THostsFileService = class(TInterfacedObject, IHostsFileService)
  private
    FPaths: TAppPaths;
    FConfig: TUniWampConfig;
    FHostsFilePathOverride: string;
    FBeforeReplaceVerify: TProc;
    FWriteOverride: THostsFileWriteProc;
    FRestoreWriteOverride: THostsFileWriteProc;
    function ReadRawHosts(out Raw: string; out Exists: Boolean): Boolean;
    function TryWriteElevated(const Bytes: TBytes; out ErrorMessage: string): Boolean;
    class function AnalyzeManagedRegion(const Raw: string; out HadManagedBlock: Boolean;
      out ManagedBlock, Prefix, Suffix, Malformed: string): Boolean;
  public
    function HostsFilePath: string;
    property BeforeReplaceVerify: TProc read FBeforeReplaceVerify write FBeforeReplaceVerify;
    property WriteOverride: THostsFileWriteProc read FWriteOverride write FWriteOverride;
    property RestoreWriteOverride: THostsFileWriteProc read FRestoreWriteOverride write FRestoreWriteOverride;
    constructor Create(const Paths: TAppPaths; Config: TUniWampConfig;
      const AHostsFilePathOverride: string = '');
    function SyncHostsFile(out ErrorMessage: string): Boolean;
    function RenderManagedHostsBlock: string;
    function CaptureManagedRegion(out State: THostsManagedRegionState;
      out ErrorMessage: string): Boolean;
    function RestoreManagedRegion(const PriorState, WrittenState: THostsManagedRegionState;
      out Conflict: Boolean; out ErrorMessage: string): Boolean;
  end;

function CanWriteHostsTarget(const HostsPath: string): Boolean;

// Elevated side of --sync-hosts. The staged file is user-writable and therefore
// untrusted: only its validated UniWamp managed block is applied to the target.
// Everything outside the block comes from the target itself.
function ApplyStagedHostsBlock(const StagedFile, TargetHostsFile: string;
  out ErrorMessage: string): Boolean;

implementation

uses
  Core.UniWamp.Security;

const
  ManagedHostsBeginMarker = '# BEGIN UniWamp Managed Hosts';
  ManagedHostsEndMarker = '# END UniWamp Managed Hosts';
  MaxStagedHostsBytes = 4 * 1024 * 1024;

constructor THostsFileService.Create(const Paths: TAppPaths; Config: TUniWampConfig;
  const AHostsFilePathOverride: string);
begin
  inherited Create;
  FPaths := Paths;
  FConfig := Config;
  FHostsFilePathOverride := AHostsFilePathOverride;
end;

function THostsFileService.HostsFilePath: string;
var
  ConfiguredHostsFile, SystemRoot: string;
begin
  if FHostsFilePathOverride <> '' then
    Exit(FHostsFilePathOverride);
  ConfiguredHostsFile := GetEnvironmentVariable('UNIWAMP_HOSTS_FILE');
  if Trim(ConfiguredHostsFile) <> '' then
    Exit(ConfiguredHostsFile);
  SystemRoot := GetEnvironmentVariable('SystemRoot');
  if SystemRoot = '' then
    SystemRoot := 'C:\Windows';
  Result := TPath.Combine(SystemRoot, 'System32\drivers\etc\hosts');
end;

function CanWriteHostsTarget(const HostsPath: string): Boolean;
var
  Handle: THandle;
  ParentDir: string;
  ProbeFile: string;
  GuidVal: TGUID;
begin
  Result := False;
  if Trim(HostsPath) = '' then
    Exit;

  if FileExists(HostsPath) then
  begin
    Handle := CreateFileW(
      PChar(HostsPath),
      GENERIC_WRITE,
      FILE_SHARE_READ or FILE_SHARE_WRITE,
      nil,
      OPEN_EXISTING,
      FILE_ATTRIBUTE_NORMAL,
      0);
    if Handle <> INVALID_HANDLE_VALUE then
    begin
      CloseHandle(Handle);
      Result := True;
    end;
    Exit;
  end;

  ParentDir := ExtractFileDir(HostsPath);
  if (ParentDir = '') or not TDirectory.Exists(ParentDir) then
    Exit;

  CreateGUID(GuidVal);
  ProbeFile := TPath.Combine(ParentDir,
    '.uniwamp-write-probe-' + GUIDToString(GuidVal).Replace('{', '').Replace('}', '') + '.tmp');
  Handle := CreateFileW(
    PChar(ProbeFile),
    GENERIC_WRITE,
    0,
    nil,
    CREATE_NEW,
    FILE_ATTRIBUTE_TEMPORARY or FILE_FLAG_DELETE_ON_CLOSE,
    0);
  if Handle <> INVALID_HANDLE_VALUE then
  begin
    CloseHandle(Handle);
    Result := True;
  end;
end;

function IsSafeManagedBlock(const Block: string): Boolean;
var
  Line, Normalized, Ignored: string;
  Tokens: TArray<string>;
  I: Integer;
begin
  Result := False;
  for Line in Block.Split([#13, #10], TStringSplitOptions.ExcludeEmpty) do
  begin
    if (Line = ManagedHostsBeginMarker) or (Line = ManagedHostsEndMarker) then
      Continue;
    Tokens := Line.Split([' ', #9], TStringSplitOptions.ExcludeEmpty);
    if Length(Tokens) = 0 then
      Continue;
    if (Length(Tokens) < 2) or (Tokens[0] <> '127.0.0.1') then
      Exit;
    for I := 1 to High(Tokens) do
      if not ValidateServerName(Tokens[I], Normalized, Ignored) or (Normalized <> Tokens[I]) then
        Exit;
  end;
  Result := True;
end;

function ApplyStagedHostsBlock(const StagedFile, TargetHostsFile: string;
  out ErrorMessage: string): Boolean;
var
  StagedBytes: TBytes;
  Staged, Raw, Updated, Eol, Block, Prefix, Suffix, Malformed: string;
  StagedBlock, Ignored1, Ignored2: string;
  HadStagedBlock, HadBlock: Boolean;
  BackupFile: string;
begin
  Result := False;
  ErrorMessage := '';
  try
    if not FileExists(StagedFile) then
    begin
      ErrorMessage := 'Staged hosts file was not found.';
      Exit;
    end;
    StagedBytes := TFile.ReadAllBytes(StagedFile);
    if Length(StagedBytes) > MaxStagedHostsBytes then
    begin
      ErrorMessage := 'Staged hosts file is too large.';
      Exit;
    end;
    Staged := BytesToBinaryString(StagedBytes);
    if not THostsFileService.AnalyzeManagedRegion(Staged, HadStagedBlock, StagedBlock,
      Ignored1, Ignored2, Malformed) or not HadStagedBlock or
      not IsSafeManagedBlock(StagedBlock) then
    begin
      ErrorMessage := 'Staged hosts file does not contain a valid UniWamp managed block.';
      Exit;
    end;

    Raw := '';
    BackupFile := '';
    if FileExists(TargetHostsFile) then
    begin
      Raw := BytesToBinaryString(TFile.ReadAllBytes(TargetHostsFile));
      BackupFile := TargetHostsFile + '.uniwamp.bak';
    end;
    if (Length(Raw) >= 2) and
       (((Raw[1] = #$FF) and (Raw[2] = #$FE)) or ((Raw[1] = #$FE) and (Raw[2] = #$FF))) then
    begin
      ErrorMessage := 'Hosts file uses UTF-16 encoding; no changes were written.';
      Exit;
    end;
    if not THostsFileService.AnalyzeManagedRegion(Raw, HadBlock, Block, Prefix, Suffix, Malformed) then
    begin
      ErrorMessage := 'Hosts file has a malformed UniWamp managed block (' + Malformed + ').';
      Exit;
    end;

    if HadBlock then
      Updated := Prefix + StagedBlock + Suffix
    else
    begin
      if (Pos(#13#10, Raw) = 0) and (Pos(#10, Raw) > 0) then
        Eol := #10
      else
        Eol := #13#10;
      Updated := Raw;
      if (Updated <> '') and not CharInSet(Updated[Length(Updated)], [#10, #13]) then
        Updated := Updated + Eol;
      Updated := Updated + StagedBlock + Eol;
    end;

    if Updated <> Raw then
      AtomicWriteBytesFile(TargetHostsFile, BinaryStringToBytes(Updated), BackupFile);
    Result := True;
  except
    on E: Exception do
      ErrorMessage := 'Hosts file update failed: ' + E.Message;
  end;
end;

function TryElevatedHostsSync(const TempHostsFile: string; out ErrorMessage: string): Boolean;
var
  SEI: TShellExecuteInfo;
  ExitCode: DWORD;
  WaitRes: DWORD;
  LastErr: DWORD;
begin
  Result := False;
  ErrorMessage := '';
  if not SameText(ExtractFileName(ParamStr(0)), 'UniWamp.exe') then
  begin
    ErrorMessage := 'Elevated hosts sync is only available from UniWamp.exe.';
    Exit;
  end;
  ZeroMemory(@SEI, SizeOf(SEI));
  SEI.cbSize := SizeOf(SEI);
  SEI.fMask := SEE_MASK_NOCLOSEPROCESS;
  SEI.lpVerb := 'runas';
  SEI.lpFile := PChar(ParamStr(0));
  SEI.lpParameters := PChar('--sync-hosts "' + TempHostsFile + '"');
  SEI.nShow := SW_HIDE;
  if not ShellExecuteEx(@SEI) then
  begin
    LastErr := GetLastError;
    if LastErr = ERROR_CANCELLED then
      ErrorMessage := 'Hosts file update was cancelled at the UAC prompt.'
    else
      ErrorMessage := SysErrorMessage(LastErr);
    Exit;
  end;
  try
    if SEI.hProcess = 0 then
    begin
      ErrorMessage := 'Elevated hosts sync did not return a process handle.';
      Exit;
    end;
    WaitRes := WaitForSingleObject(SEI.hProcess, 30000);
    if WaitRes <> WAIT_OBJECT_0 then
    begin
      ErrorMessage := 'Elevated hosts sync timed out.';
      Exit;
    end;
    if not GetExitCodeProcess(SEI.hProcess, ExitCode) or (ExitCode <> 0) then
    begin
      ErrorMessage := Format('Elevated hosts sync failed with exit code %d.', [ExitCode]);
      Exit;
    end;
    Result := True;
  finally
    if SEI.hProcess <> 0 then
      CloseHandle(SEI.hProcess);
  end;
end;

function THostsFileService.TryWriteElevated(const Bytes: TBytes; out ErrorMessage: string): Boolean;
var
  TempHostsFile: string;
  ElevError: string;
  GuidVal: TGUID;
begin
  Result := False;
  ErrorMessage := '';
  CreateGUID(GuidVal);
  TempHostsFile := TPath.Combine(FPaths.TmpDir,
    'hosts-sync-' + GUIDToString(GuidVal).Replace('{', '').Replace('}', '') + '.tmp');
  try
    EnsureDirectory(FPaths.TmpDir);
    AtomicWriteBytesFile(TempHostsFile, Bytes, '');
    if TryElevatedHostsSync(TempHostsFile, ElevError) then
    begin
      FConfig.LastHostsSyncStatus := 'Hosts synced (elevated)';
      Result := True;
      Exit;
    end;
    FConfig.LastHostsSyncStatus := 'Hosts update requires Administrator';
    if ElevError = 'Hosts file update was cancelled at the UAC prompt.' then
      ErrorMessage := ElevError
    else
      ErrorMessage := 'Hosts file update failed: ' + ElevError;
  finally
    if FileExists(TempHostsFile) then
      TFile.Delete(TempHostsFile);
  end;
end;

function THostsFileService.ReadRawHosts(out Raw: string; out Exists: Boolean): Boolean;
var
  Bytes: TBytes;
begin
  Result := True;
  Raw := '';
  Exists := FileExists(HostsFilePath);
  if not Exists then
    Exit;
  Bytes := TFile.ReadAllBytes(HostsFilePath);
  Raw := BytesToBinaryString(Bytes);
end;

function THostsFileService.RenderManagedHostsBlock: string;
var
  Hosts: TStringList;
  ManagedHosts: TStringList;
  Entry: TVHostEntry;
  ManagedHostEntry: string;
  ManagedHostLine: string;
begin
  Hosts := TStringList.Create;
  ManagedHosts := TStringList.Create;
  try
    for Entry in FConfig.VHosts do
      if Trim(Entry.ServerName) <> '' then
      begin
        ManagedHostLine := '127.0.0.1 ' + Trim(Entry.ServerName);
        if Trim(Entry.ServerAliases) <> '' then
          ManagedHostLine := ManagedHostLine + ' ' + Trim(Entry.ServerAliases);
        if ManagedHosts.IndexOf(ManagedHostLine) < 0 then
          ManagedHosts.Add(ManagedHostLine);
      end;
    ManagedHosts.Sort;

    Hosts.Add(ManagedHostsBeginMarker);
    Hosts.Add('127.0.0.1 ' + FConfig.HostName);
    for ManagedHostEntry in ManagedHosts do
      Hosts.Add(ManagedHostEntry);
    Hosts.Add(ManagedHostsEndMarker);
    Result := Hosts.Text;
  finally
    ManagedHosts.Free;
    Hosts.Free;
  end;
end;

function THostsFileService.SyncHostsFile(out ErrorMessage: string): Boolean;
var
  Raw, Updated, Block, CurrentRaw, DetectedEol: string;
  Exists, CurrentExists: Boolean;
  Bytes: TBytes;
  CanElevate, WriteStarted: Boolean;
  Index, LineStart, MarkerPos, BeginCount, EndCount: Integer;
  BeginLineStart, EndLineStart, EndLineEnd: Integer;
  ContentEnd, MarkerLen: Integer;
  LineText: string;
  Malformed: string;

  function LineMatches(Pos: Integer; Marker: string): Boolean;
  begin
    Result := (Pos >= 1) and
      (Copy(Raw, Pos, Length(Marker)) = Marker) and
      ((Pos + Length(Marker) - 1 = Length(Raw)) or
       (Raw[Pos + Length(Marker)] = #13) or (Raw[Pos + Length(Marker)] = #10));
  end;

  function IsAccessDenied(const E: Exception): Boolean;
  begin
    Result :=
      ((E is EOSError) and (EOSError(E).ErrorCode = ERROR_ACCESS_DENIED)) or
      (((E is EFCreateError) or (E is EInOutError) or (E is EOSError)) and
        ((GetLastError = ERROR_ACCESS_DENIED) or
         (Pos('access is denied', LowerCase(E.Message)) > 0)));
  end;

  procedure MarkMalformed(const Reason: string);
  begin
    Malformed := Reason;
  end;

begin
  Result := False;
  ErrorMessage := '';
  Malformed := '';
  WriteStarted := False;
  // Elevation (UAC) is only for the real system hosts file, never for test
  // overrides or an explicit UNIWAMP_HOSTS_FILE target.
  CanElevate := (FHostsFilePathOverride = '') and not Assigned(FWriteOverride) and
    (Trim(GetEnvironmentVariable('UNIWAMP_HOSTS_FILE')) = '');
  try
    if not ReadRawHosts(Raw, Exists) then
      Exit;
    if (Length(Raw) >= 2) and
       (((Raw[1] = #$FF) and (Raw[2] = #$FE)) or ((Raw[1] = #$FE) and (Raw[2] = #$FF))) then
    begin
      FConfig.LastHostsSyncStatus := 'Hosts update failed';
      ErrorMessage := 'Hosts file uses UTF-16 encoding, which UniWamp does not rewrite safely. ' +
        'Convert it to UTF-8 or ANSI first; no changes were written.';
      Exit;
    end;

    DetectedEol := #13#10;
    MarkerPos := Pos(#10, Raw);
    if Pos(#13#10, Raw) > 0 then
    begin
      if (MarkerPos = 0) or (Pos(#13#10, Raw) < MarkerPos) then
        DetectedEol := #13#10
      else
        DetectedEol := #10;
    end
    else if MarkerPos > 0 then
      DetectedEol := #10
    else if Pos(#13, Raw) > 0 then
      DetectedEol := #13;

    Block := '';
    LineText := RenderManagedHostsBlock;
    Index := 1;
    while Index <= Length(LineText) do
    begin
      MarkerPos := Index;
      while (MarkerPos <= Length(LineText)) and (LineText[MarkerPos] <> #10) and
        (LineText[MarkerPos] <> #13) do
        Inc(MarkerPos);
      if Block <> '' then
        Block := Block + DetectedEol;
      Block := Block + Copy(LineText, Index, MarkerPos - Index);
      while (MarkerPos <= Length(LineText)) and ((LineText[MarkerPos] = #10) or
        (LineText[MarkerPos] = #13)) do
        Inc(MarkerPos);
      Index := MarkerPos;
    end;

    BeginCount := 0;
    EndCount := 0;
    BeginLineStart := 0;
    EndLineStart := 0;
    EndLineEnd := 0;
    Index := 1;
    while Index <= Length(Raw) + 1 do
    begin
      LineStart := Index;
      while (Index <= Length(Raw)) and (Raw[Index] <> #10) and (Raw[Index] <> #13) do
        Inc(Index);
      ContentEnd := Index - 1;
      if LineMatches(LineStart, ManagedHostsBeginMarker) and (ContentEnd = LineStart + Length(ManagedHostsBeginMarker) - 1) then
      begin
        Inc(BeginCount);
        if BeginCount = 1 then
        begin
          BeginLineStart := LineStart;
        end;
      end
      else if LineMatches(LineStart, ManagedHostsEndMarker) and (ContentEnd = LineStart + Length(ManagedHostsEndMarker) - 1) then
      begin
        Inc(EndCount);
        if EndCount = 1 then
        begin
          EndLineStart := LineStart;
          EndLineEnd := ContentEnd;
        end;
      end;
      if Index > Length(Raw) then
        Break;
      if (Raw[Index] = #13) and (Index < Length(Raw)) and (Raw[Index + 1] = #10) then
        Inc(Index, 2)
      else
        Inc(Index);
    end;

    if (BeginCount = 0) and (EndCount > 0) then
      MarkMalformed('missing opening marker')
    else if (BeginCount > 0) and (EndCount = 0) then
      MarkMalformed('missing closing marker')
    else if (BeginCount = 1) and (EndCount = 1) and (EndLineStart < BeginLineStart) then
      MarkMalformed('reversed markers')
    else if (BeginCount > 1) and (EndCount = 1) and (EndLineStart > BeginLineStart) then
      MarkMalformed('nested markers')
    else if (EndCount >= 1) and (EndLineStart < BeginLineStart) then
      MarkMalformed('reversed markers')
    else if (BeginCount > 1) and (EndCount > 1) then
      MarkMalformed('duplicate managed block')
    else if (BeginCount > 1) then
      MarkMalformed('duplicate opening marker')
    else if (EndCount > 1) then
      MarkMalformed('duplicate closing marker');

    if Malformed <> '' then
    begin
      FConfig.LastHostsSyncStatus := 'Hosts update failed';
      ErrorMessage := 'Hosts file has a malformed UniWamp managed block (' + Malformed +
        '). The file was not modified; repair or remove the markers manually.';
      Exit;
    end;

    if BeginCount = 0 then
    begin
      if Raw = '' then
        Updated := Block
      else if (Raw[Length(Raw)] = #10) or (Raw[Length(Raw)] = #13) then
        Updated := Raw + Block
      else
        Updated := Raw + DetectedEol + Block;
    end
    else
    begin
      Updated := Copy(Raw, 1, BeginLineStart - 1) + Block +
        Copy(Raw, EndLineEnd + 1, MaxInt);
    end;

    if Updated = Raw then
    begin
      FConfig.LastHostsSyncStatus := 'Hosts synced (unchanged)';
      Result := True;
      Exit;
    end;

    if Assigned(FBeforeReplaceVerify) then
      FBeforeReplaceVerify();

    CurrentRaw := '';
    CurrentExists := False;
    if not ReadRawHosts(CurrentRaw, CurrentExists) then
      Exit;
    if (CurrentExists <> Exists) or (CurrentRaw <> Raw) then
    begin
      FConfig.LastHostsSyncStatus := 'Hosts update conflict';
      ErrorMessage := 'Hosts file changed after it was read; the external change was preserved and ' +
        'nothing was written. Review the hosts file and run the sync again.';
      Exit;
    end;

    Bytes := BinaryStringToBytes(Updated);
    if CanElevate and not CanWriteHostsTarget(HostsFilePath) then
    begin
      Result := TryWriteElevated(Bytes, ErrorMessage);
      Exit;
    end;
    WriteStarted := True;
    if Assigned(FWriteOverride) then
      FWriteOverride(HostsFilePath, Bytes, '')
    else
      AtomicWriteBytesFile(HostsFilePath, Bytes, '');

    FConfig.LastHostsSyncStatus := 'Hosts synced';
    Result := True;
  except
    on E: Exception do
    begin
      if WriteStarted and CanElevate and IsAccessDenied(E) then
      begin
        Result := TryWriteElevated(Bytes, ErrorMessage);
        Exit;
      end;
      if IsAccessDenied(E) then
      begin
        FConfig.LastHostsSyncStatus := 'Hosts update requires Administrator';
        ErrorMessage := 'Hosts file update failed: Administrator privileges are required ' +
          '(access denied). The original hosts file was preserved. ' + E.Message;
      end
      else
      begin
        FConfig.LastHostsSyncStatus := 'Hosts update failed';
        ErrorMessage := 'Hosts file update failed; the original hosts file was preserved. ' + E.Message;
      end;
    end;
  end;
end;

class function THostsFileService.AnalyzeManagedRegion(const Raw: string;
  out HadManagedBlock: Boolean; out ManagedBlock, Prefix, Suffix, Malformed: string): Boolean;
var
  Index, LineStart, ContentEnd: Integer;
  BeginCount, EndCount, BeginLineStart, EndLineStart, EndLineEnd: Integer;

  function LineMatches(Pos: Integer; Marker: string): Boolean;
  begin
    Result := (Pos >= 1) and
      (Copy(Raw, Pos, Length(Marker)) = Marker) and
      ((Pos + Length(Marker) - 1 = Length(Raw)) or
       (Raw[Pos + Length(Marker)] = #13) or (Raw[Pos + Length(Marker)] = #10));
  end;

begin
  Malformed := '';
  HadManagedBlock := False;
  ManagedBlock := '';
  Prefix := Raw;
  Suffix := '';
  BeginCount := 0;
  EndCount := 0;
  BeginLineStart := 0;
  EndLineStart := 0;
  EndLineEnd := 0;
  Index := 1;
  while Index <= Length(Raw) + 1 do
  begin
    LineStart := Index;
    while (Index <= Length(Raw)) and (Raw[Index] <> #10) and (Raw[Index] <> #13) do
      Inc(Index);
    ContentEnd := Index - 1;
    if LineMatches(LineStart, ManagedHostsBeginMarker) and (ContentEnd = LineStart + Length(ManagedHostsBeginMarker) - 1) then
    begin
      Inc(BeginCount);
      if BeginCount = 1 then
        BeginLineStart := LineStart;;
    end
    else if LineMatches(LineStart, ManagedHostsEndMarker) and (ContentEnd = LineStart + Length(ManagedHostsEndMarker) - 1) then
    begin
      Inc(EndCount);
      if EndCount = 1 then
      begin
        EndLineStart := LineStart;
        EndLineEnd := ContentEnd;
      end;
    end;
    if Index > Length(Raw) then
      Break;
    if (Raw[Index] = #13) and (Index < Length(Raw)) and (Raw[Index + 1] = #10) then
      Inc(Index, 2)
    else
      Inc(Index);
  end;

  if (BeginCount = 0) and (EndCount > 0) then
    Malformed := 'missing opening marker'
  else if (BeginCount > 0) and (EndCount = 0) then
    Malformed := 'missing closing marker'
  else if (BeginCount = 1) and (EndCount = 1) and (EndLineStart < BeginLineStart) then
    Malformed := 'reversed markers'
  else if (BeginCount > 1) and (EndCount = 1) and (EndLineStart > BeginLineStart) then
    Malformed := 'nested markers'
  else if (EndCount >= 1) and (EndLineStart < BeginLineStart) then
    Malformed := 'reversed markers'
  else if (BeginCount > 1) and (EndCount > 1) then
    Malformed := 'duplicate managed block'
  else if (BeginCount > 1) then
    Malformed := 'duplicate opening marker'
  else if (EndCount > 1) then
    Malformed := 'duplicate closing marker';

  Result := Malformed = '';
  if not Result then
    Exit;
  if (BeginCount = 1) and (EndCount = 1) then
  begin
    HadManagedBlock := True;
    ManagedBlock := Copy(Raw, BeginLineStart, EndLineEnd - BeginLineStart + 1);
    Prefix := Copy(Raw, 1, BeginLineStart - 1);
    Suffix := Copy(Raw, EndLineEnd + 1, MaxInt);
  end;
end;

function THostsFileService.CaptureManagedRegion(out State: THostsManagedRegionState;
  out ErrorMessage: string): Boolean;
var
  Raw, Malformed: string;
  Exists: Boolean;
begin
  Result := False;
  ErrorMessage := '';
  State := Default(THostsManagedRegionState);
  State.FilePath := HostsFilePath;
  try
    if not ReadRawHosts(Raw, Exists) then
    begin
      ErrorMessage := 'Hosts file could not be read: ' + State.FilePath;
      Exit;
    end;
    if (Length(Raw) >= 2) and
       (((Raw[1] = #$FF) and (Raw[2] = #$FE)) or ((Raw[1] = #$FE) and (Raw[2] = #$FF))) then
    begin
      ErrorMessage := 'Hosts file uses UTF-16 encoding, which UniWamp does not rewrite safely. ' +
        'Convert it to UTF-8 or ANSI first; no changes were written.';
      Exit;
    end;
    if not AnalyzeManagedRegion(Raw, State.HadManagedBlock, State.ManagedBlock,
      State.Prefix, State.Suffix, Malformed) then
    begin
      ErrorMessage := 'Hosts file has a malformed UniWamp managed block (' + Malformed +
        '). The file was not modified; repair or remove the markers manually.';
      Exit;
    end;
    State.Exists := Exists;
    State.Raw := Raw;
    Result := True;
  except
    on E: Exception do
      ErrorMessage := 'Hosts file could not be read: ' + E.Message;
  end;
end;

function THostsFileService.RestoreManagedRegion(const PriorState, WrittenState: THostsManagedRegionState;
  out Conflict: Boolean; out ErrorMessage: string): Boolean;
var
  FirstRaw, Raw, Updated, DetectedEol, Malformed: string;
  Exists, HadBlock: Boolean;
  Block, Prefix, Suffix: string;
  Bytes: TBytes;
  MarkerPos: Integer;
begin
  Result := False;
  Conflict := False;
  ErrorMessage := '';
  try
    if (WrittenState.Raw = PriorState.Raw) and (WrittenState.Exists = PriorState.Exists) then
    begin
      Result := True;
      Exit;
    end;
    if not WrittenState.HadManagedBlock then
    begin
      Result := True;
      Exit;
    end;
    if not ReadRawHosts(Raw, Exists) then
    begin
      Conflict := True;
      ErrorMessage := 'Hosts rollback conflict: the hosts file could not be read; nothing was overwritten.';
      Exit;
    end;
    FirstRaw := Raw;
    if (Length(Raw) >= 2) and
       (((Raw[1] = #$FF) and (Raw[2] = #$FE)) or ((Raw[1] = #$FE) and (Raw[2] = #$FF))) then
    begin
      Conflict := True;
      ErrorMessage := 'Hosts rollback conflict: the hosts file uses UTF-16 encoding; nothing was overwritten.';
      Exit;
    end;
    if not AnalyzeManagedRegion(Raw, HadBlock, Block, Prefix, Suffix, Malformed) then
    begin
      Conflict := True;
      ErrorMessage := 'Hosts rollback conflict: the hosts file has a malformed UniWamp managed block (' +
        Malformed + '); nothing was overwritten. Manual hosts recovery is required.';
      Exit;
    end;
    if (not HadBlock) or (Block <> WrittenState.ManagedBlock) then
    begin
      Conflict := True;
      ErrorMessage := 'Hosts rollback conflict: the UniWamp managed block was modified externally after it was written; ' +
        'the external change was preserved and nothing was overwritten. Manual hosts recovery is required.';
      Exit;
    end;

    if PriorState.HadManagedBlock then
      Updated := Prefix + PriorState.ManagedBlock + Suffix
    else
    begin
      DetectedEol := #13#10;
      MarkerPos := Pos(#10, Raw);
      if Pos(#13#10, Raw) > 0 then
      begin
        if (MarkerPos = 0) or (Pos(#13#10, Raw) < MarkerPos) then
          DetectedEol := #13#10
        else
          DetectedEol := #10;
      end
      else if MarkerPos > 0 then
        DetectedEol := #10
      else if Pos(#13, Raw) > 0 then
        DetectedEol := #13;

      if Suffix = '' then
      begin
        if PriorState.Exists and (Prefix = PriorState.Raw + DetectedEol) then
          Updated := PriorState.Raw
        else
          Updated := Prefix;
      end
      else
      begin
        Updated := Prefix + Suffix;
        if (Prefix <> '') and ((Prefix[Length(Prefix)] = #10) or (Prefix[Length(Prefix)] = #13)) and
           ((Suffix[1] = #10) or (Suffix[1] = #13)) then
        begin
          if PriorState.Exists and (Prefix = PriorState.Raw + DetectedEol) then
            Updated := PriorState.Raw + Suffix
          else if (Length(Suffix) >= 2) and (Suffix[1] = #13) and (Suffix[2] = #10) then
            Updated := Prefix + Copy(Suffix, 3, MaxInt)
          else
            Updated := Prefix + Copy(Suffix, 2, MaxInt);
        end
        else if Prefix = '' then
        begin
          if (Length(Suffix) >= 2) and (Suffix[1] = #13) and (Suffix[2] = #10) then
            Updated := Copy(Suffix, 3, MaxInt)
          else if (Suffix[1] = #13) or (Suffix[1] = #10) then
            Updated := Copy(Suffix, 2, MaxInt);
        end;
      end;
    end;

    if Updated = Raw then
    begin
      Result := True;
      Exit;
    end;

    Raw := '';
    Exists := False;
    if not ReadRawHosts(Raw, Exists) then
    begin
      Conflict := True;
      ErrorMessage := 'Hosts rollback conflict: the hosts file could not be re-read; nothing was overwritten.';
      Exit;
    end;
    if (not Exists) or (Raw <> FirstRaw) then
    begin
      Conflict := True;
      ErrorMessage := 'Hosts rollback conflict: the hosts file changed while rollback was in progress; ' +
        'the external change was preserved and nothing was overwritten. Manual hosts recovery is required.';
      Exit;
    end;

    Bytes := BinaryStringToBytes(Updated);
    if Assigned(FRestoreWriteOverride) then
      FRestoreWriteOverride(HostsFilePath, Bytes, '')
    else
      AtomicWriteBytesFile(HostsFilePath, Bytes, '');

    FConfig.LastHostsSyncStatus := 'Hosts update rolled back';
    Result := True;
  except
    on E: Exception do
    begin
      if (E is EOSError) and (EOSError(E).ErrorCode = ERROR_ACCESS_DENIED) then
        ErrorMessage := 'Hosts rollback failed: Administrator privileges are required (access denied). ' + E.Message
      else
        ErrorMessage := 'Hosts rollback failed: ' + E.Message;
    end;
  end;
end;

end.
