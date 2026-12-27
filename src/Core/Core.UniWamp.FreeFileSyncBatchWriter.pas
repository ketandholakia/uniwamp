unit Core.UniWamp.FreeFileSyncBatchWriter;

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  Core.UniWamp.Config,
  Core.UniWamp.SyncTypes;

type
  // Encapsulates the data needed to build an .ffs_gui file.
  TFreeFileSyncJobSpec = record
    LocalPath: string;      // Full local directory path
    RemotePath: string;     // POSIX-style remote path (e.g. /home/user/public_html)
    Credentials: TSyncCredentials;
    Direction: string;      // 'upload' | 'download'
    SyncVariant: string;    // 'update' | 'mirror' | 'twoway'  (default: 'update')
    DeleteEnabled: Boolean;
    DryRun: Boolean;        // true = comparison only; never permanently delete
    Excludes: TArray<string>;
    LogFilePath: string;    // Where FFS should write its log (empty = no log)
  end;

  TFreeFileSyncBatchWriter = class
  private
    class function BuildRemoteUrl(const Credentials: TSyncCredentials;
      const RemotePath: string): string; static;
    class function BuildRemoteSideXml(const Spec: TFreeFileSyncJobSpec): string; static;
    class function BuildExcludeBlock(const Excludes: TArray<string>): string; static;
    class function EscapeXml(const Value: string): string; static;
    class function QuoteForXml(const Path: string): string; static;
    class function UrlEncodeText(const Value: string; AllowSlash: Boolean): string; static;
    class procedure WriteNewFileExclusive(const FilePath, Content: string); static;
  public
    // Writes an .ffs_gui file (opens the FreeFileSync GUI) to GuiFilePath.
    class procedure WriteGuiFile(const Spec: TFreeFileSyncJobSpec;
      const GuiFilePath: string); static;

    // Writes an .ffs_batch file (for unattended batch execution) to BatchFilePath.
    class procedure WriteBatchFile(const Spec: TFreeFileSyncJobSpec;
      const BatchFilePath: string); static;

    // Resolves the FreeFileSync executable, searching bundled location then system.
    class function ResolveFreeFileSyncExe(const FreeFileSyncDir: string): string; static;

    // Counts legacy (pre-BR02) job files in Directory. Legacy files are every
    // *.ffs_gui / *.ffs_batch whose name does not carry the per-execution GUID
    // suffix used by current UniWamp. Their contents are never read or logged.
    class function CountLegacyCredentialJobFiles(const Directory: string): Integer; static;
  end;

implementation

class function TFreeFileSyncBatchWriter.EscapeXml(const Value: string): string;
begin
  Result := Value;
  Result := StringReplace(Result, '&',  '&' + 'amp;',  [rfReplaceAll]);
  Result := StringReplace(Result, '<',  '&' + 'lt;',   [rfReplaceAll]);
  Result := StringReplace(Result, '>',  '&' + 'gt;',   [rfReplaceAll]);
  Result := StringReplace(Result, '"',  '&' + 'quot;', [rfReplaceAll]);
  Result := StringReplace(Result, '''', '&' + 'apos;', [rfReplaceAll]);
end;

class function TFreeFileSyncBatchWriter.QuoteForXml(const Path: string): string;
begin
  Result := EscapeXml(Path);
end;

class function TFreeFileSyncBatchWriter.UrlEncodeText(const Value: string;
  AllowSlash: Boolean): string;
const
  HexDigits: array[0..15] of Char = '0123456789ABCDEF';
var
  Bytes: TBytes;
  B: Byte;
  I: Integer;
  IsUnreserved: Boolean;
begin
  Result := '';
  Bytes := TEncoding.UTF8.GetBytes(Value);
  for I := 0 to High(Bytes) do
  begin
    B := Bytes[I];
    IsUnreserved :=
      ((B >= Ord('A')) and (B <= Ord('Z'))) or
      ((B >= Ord('a')) and (B <= Ord('z'))) or
      ((B >= Ord('0')) and (B <= Ord('9'))) or
      (B = Ord('-')) or (B = Ord('.')) or (B = Ord('_')) or (B = Ord('~')) or
      (AllowSlash and (B = Ord('/')));
    if IsUnreserved then
      Result := Result + Char(B)
    else
      Result := Result + '%' + HexDigits[B shr 4] + HexDigits[B and $0F];
  end;
end;

function IsValidFtpHostText(const Host: string): Boolean;
var
  I: Integer;
begin
  Result := Host <> '';
  if not Result then
    Exit;
  for I := 1 to Length(Host) do
    if not CharInSet(Host[I], ['A'..'Z', 'a'..'z', '0'..'9', '.', '-', '_', ':', '[', ']']) then
      Exit(False);
end;

function IsGuid36Text(const Value: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Length(Value) <> 36 then
    Exit;
  if (Value[9] <> '-') or (Value[14] <> '-') or (Value[19] <> '-') or (Value[24] <> '-') then
    Exit;
  for I := 1 to 36 do
  begin
    if (I = 9) or (I = 14) or (I = 19) or (I = 24) then
      Continue;
    if not CharInSet(Value[I], ['0'..'9', 'a'..'f', 'A'..'F']) then
      Exit;
  end;
  Result := True;
end;

class function TFreeFileSyncBatchWriter.BuildRemoteUrl(const Credentials: TSyncCredentials;
  const RemotePath: string): string;
var
  Protocol: string;
  UserPart: string;
  HostPart: string;
  PathPart: string;
begin
  Protocol := LowerCase(Trim(Credentials.Protocol));
  if Protocol = 'ftps' then
    raise EFreeFileSyncTransportError.Create(
      'FTPS synchronization is not supported: UniWamp will not downgrade FTPS to plain FTP. Synchronization was not started.');
  if Protocol = 'sftp' then
    raise EFreeFileSyncTransportError.Create(
      'SFTP synchronization is not supported in generated FreeFileSync jobs: host-key verification and private-key configuration cannot be represented safely. Synchronization was not started.');
  if Protocol <> 'ftp' then
    raise EFreeFileSyncTransportError.CreateFmt(
      'Unsupported sync transport "%s". Synchronization was not started.', [Credentials.Protocol]);
  if Trim(Credentials.Host) = '' then
    raise EFreeFileSyncTransportError.Create(
      'FTP host is empty. Synchronization was not started.');
  if not IsValidFtpHostText(Trim(Credentials.Host)) then
    raise EFreeFileSyncTransportError.Create(
      'FTP host contains invalid characters. Synchronization was not started.');
  if (Credentials.Port < 0) or (Credentials.Port > 65535) then
    raise EFreeFileSyncTransportError.Create(
      'FTP port is outside the valid range (0-65535). Synchronization was not started.');

  UserPart := '';
  if Trim(Credentials.Username) <> '' then
    UserPart := UrlEncodeText(Trim(Credentials.Username), False) + '@';

  HostPart := Trim(Credentials.Host);
  if Credentials.Port > 0 then
    HostPart := HostPart + ':' + IntToStr(Credentials.Port);

  PathPart := Trim(StringReplace(RemotePath, '\', '/', [rfReplaceAll]));
  if (PathPart <> '') and (PathPart[1] <> '/') then
    PathPart := '/' + PathPart;
  // Percent-encode the path for the FTP URL (spaces, '%', non-ASCII). XML-significant
  // characters are left for the caller's single XML escape in BuildRemoteSideXml, so the
  // value is escaped exactly once.
  PathPart := UrlEncodeText(PathPart, True);
  PathPart := StringReplace(PathPart, '%3C', '<', [rfReplaceAll]);
  PathPart := StringReplace(PathPart, '%3E', '>', [rfReplaceAll]);
  PathPart := StringReplace(PathPart, '%22', '"', [rfReplaceAll]);
  PathPart := StringReplace(PathPart, '%26', '&', [rfReplaceAll]);
  PathPart := StringReplace(PathPart, '%27', '''', [rfReplaceAll]);

  Result := Protocol + '://' + UserPart + HostPart + PathPart;
end;

class function TFreeFileSyncBatchWriter.BuildRemoteSideXml(
  const Spec: TFreeFileSyncJobSpec): string;
var
  Protocol: string;
begin
  Protocol := LowerCase(Trim(Spec.Credentials.Protocol));
  if (Protocol = '') or (Protocol = 'local') then
    Result := QuoteForXml(Trim(Spec.RemotePath))
  else
    Result := QuoteForXml(BuildRemoteUrl(Spec.Credentials, Spec.RemotePath));
end;

class procedure TFreeFileSyncBatchWriter.WriteNewFileExclusive(const FilePath,
  Content: string);
var
  Handle: THandle;
  Stream: THandleStream;
  Bytes: TBytes;
  ErrorCode: DWORD;
begin
  TDirectory.CreateDirectory(ExtractFileDir(FilePath));
  Handle := CreateFile(PChar(FilePath), GENERIC_WRITE, 0, nil, CREATE_NEW,
    FILE_ATTRIBUTE_NORMAL, 0);
  if Handle = INVALID_HANDLE_VALUE then
  begin
    ErrorCode := GetLastError;
    raise Exception.CreateFmt(
      'Refusing to overwrite or create sync job file (%s): %s',
      [FilePath, SysErrorMessage(ErrorCode)]);
  end;
  try
    Stream := THandleStream.Create(Handle);
    try
      Bytes := TEncoding.UTF8.GetBytes(Content);
      if Length(Bytes) > 0 then
        Stream.WriteBuffer(Bytes[0], Length(Bytes));
    finally
      Stream.Free;
    end;
  except
    CloseHandle(Handle);
    DeleteFile(FilePath);
    raise;
  end;
  CloseHandle(Handle);
end;

class function TFreeFileSyncBatchWriter.BuildExcludeBlock(
  const Excludes: TArray<string>): string;
var
  SB: TStringBuilder;
  Pattern: string;
  First: Boolean;
begin
  if Length(Excludes) = 0 then
  begin
    Result := '';
    Exit;
  end;
  SB := TStringBuilder.Create;
  try
    First := True;
    for Pattern in Excludes do
    begin
      if Trim(Pattern) = '' then
        Continue;
      if not First then
        SB.Append(#10);
      SB.Append('            <Item>' + EscapeXml(StringReplace(Trim(Pattern), '/', '\', [rfReplaceAll])) + '</Item>');
      First := False;
    end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

class procedure TFreeFileSyncBatchWriter.WriteGuiFile(
  const Spec: TFreeFileSyncJobSpec; const GuiFilePath: string);
var
  SB: TStringBuilder;
  LeftPath: string;
  RightPath: string;
  ExcludeBlock: string;
  RemoteValue: string;
  VariantStr: string;
begin
  RemoteValue := BuildRemoteSideXml(Spec);
  ExcludeBlock := BuildExcludeBlock(Spec.Excludes);

  if SameText(Spec.Direction, 'download') then
  begin
    LeftPath  := RemoteValue;
    RightPath := QuoteForXml(Spec.LocalPath);
  end
  else
  begin
    LeftPath  := QuoteForXml(Spec.LocalPath);
    RightPath := RemoteValue;
  end;

  VariantStr := LowerCase(Trim(Spec.SyncVariant));
  if VariantStr = 'mirror' then
    VariantStr := 'Mirror'
  else if VariantStr = 'twoway' then
    VariantStr := 'TwoWay'
  else
    VariantStr := 'Update';

  SB := TStringBuilder.Create;
  try
    SB.AppendLine('<?xml version="1.0" encoding="UTF-8"?>');
    SB.AppendLine('<FreeFileSync XmlType="GUI" XmlFormat="23">');
    SB.AppendLine('    <Notes/>');
    SB.AppendLine('    <Compare>');
    SB.AppendLine('        <Variant>TimeAndSize</Variant>');
    SB.AppendLine('        <Symlinks>Exclude</Symlinks>');
    SB.AppendLine('        <IgnoreTimeShift/>');
    SB.AppendLine('    </Compare>');
    SB.AppendLine('    <Synchronize>');
    SB.AppendLine('        <Changes>');
    if VariantStr = 'Mirror' then
    begin
      SB.AppendLine('            <Left Create="right" Update="right" Delete="right"/>');
      SB.AppendLine('            <Right Create="none" Update="none" Delete="none"/>');
    end
    else if VariantStr = 'TwoWay' then
    begin
      SB.AppendLine('            <Left Create="right" Update="right" Delete="right"/>');
      SB.AppendLine('            <Right Create="left" Update="left" Delete="left"/>');
    end
    else
    begin
      if Spec.DeleteEnabled then
        SB.AppendLine('            <Left Create="right" Update="right" Delete="right"/>')
      else
        SB.AppendLine('            <Left Create="right" Update="right" Delete="none"/>');
      SB.AppendLine('            <Right Create="none" Update="none" Delete="none"/>');
    end;
    SB.AppendLine('        </Changes>');
    if Spec.DryRun then
      SB.AppendLine('        <DeletionPolicy>MoveToRecycleBin</DeletionPolicy>')
    else
      SB.AppendLine('        <DeletionPolicy>Permanent</DeletionPolicy>');
    SB.AppendLine('        <VersioningFolder Style="Replace"/>');
    SB.AppendLine('    </Synchronize>');
    SB.AppendLine('    <Filter>');
    SB.AppendLine('        <Include>');
    SB.AppendLine('            <Item>*</Item>');
    SB.AppendLine('        </Include>');
    if ExcludeBlock <> '' then
    begin
      SB.AppendLine('        <Exclude>');
      SB.AppendLine(ExcludeBlock);
      SB.AppendLine('        </Exclude>');
    end
    else
      SB.AppendLine('        <Exclude/>');
    SB.AppendLine('        <SizeMin Unit="None">0</SizeMin>');
    SB.AppendLine('        <SizeMax Unit="None">0</SizeMax>');
    SB.AppendLine('        <TimeSpan Type="None">0</TimeSpan>');
    SB.AppendLine('    </Filter>');
    SB.AppendLine('    <FolderPairs>');
    SB.AppendLine('        <Pair>');
    SB.AppendLine('            <Left>' + LeftPath + '</Left>');
    SB.AppendLine('            <Right>' + RightPath + '</Right>');
    SB.AppendLine('        </Pair>');
    SB.AppendLine('    </FolderPairs>');
    SB.AppendLine('    <Errors Ignore="false" Retry="0" Delay="5"/>');
    SB.AppendLine('    <PostSyncCommand Condition="Completion"/>');
    SB.AppendLine('    <LogFolder/>');
    SB.AppendLine('    <EmailNotification Condition="Always"/>');
    SB.AppendLine('    <GridViewType>Action</GridViewType>');
    SB.AppendLine('</FreeFileSync>');

    WriteNewFileExclusive(GuiFilePath, SB.ToString);
  finally
    SB.Free;
  end;
end;

class procedure TFreeFileSyncBatchWriter.WriteBatchFile(
  const Spec: TFreeFileSyncJobSpec; const BatchFilePath: string);
var
  SB: TStringBuilder;
  LeftPath: string;
  RightPath: string;
  ExcludeBlock: string;
  RemoteValue: string;
  VariantStr: string;
begin
  RemoteValue := BuildRemoteSideXml(Spec);
  ExcludeBlock := BuildExcludeBlock(Spec.Excludes);

  if SameText(Spec.Direction, 'download') then
  begin
    LeftPath  := RemoteValue;
    RightPath := QuoteForXml(Spec.LocalPath);
  end
  else
  begin
    LeftPath  := QuoteForXml(Spec.LocalPath);
    RightPath := RemoteValue;
  end;

  VariantStr := LowerCase(Trim(Spec.SyncVariant));
  if VariantStr = 'mirror' then
    VariantStr := 'Mirror'
  else if VariantStr = 'twoway' then
    VariantStr := 'TwoWay'
  else
    VariantStr := 'Update';

  SB := TStringBuilder.Create;
  try
    SB.AppendLine('<?xml version="1.0" encoding="UTF-8"?>');
    SB.AppendLine('<FreeFileSync XmlType="Batch" XmlFormat="23">');
    SB.AppendLine('    <Notes/>');
    SB.AppendLine('    <Compare>');
    SB.AppendLine('        <Variant>TimeAndSize</Variant>');
    SB.AppendLine('        <Symlinks>Exclude</Symlinks>');
    SB.AppendLine('        <IgnoreTimeShift/>');
    SB.AppendLine('    </Compare>');
    SB.AppendLine('    <Synchronize>');
    SB.AppendLine('        <Changes>');
    if VariantStr = 'Mirror' then
    begin
      SB.AppendLine('            <Left Create="right" Update="right" Delete="right"/>');
      SB.AppendLine('            <Right Create="none" Update="none" Delete="none"/>');
    end
    else if VariantStr = 'TwoWay' then
    begin
      SB.AppendLine('            <Left Create="right" Update="right" Delete="right"/>');
      SB.AppendLine('            <Right Create="left" Update="left" Delete="left"/>');
    end
    else
    begin
      if Spec.DeleteEnabled then
        SB.AppendLine('            <Left Create="right" Update="right" Delete="right"/>')
      else
        SB.AppendLine('            <Left Create="right" Update="right" Delete="none"/>');
      SB.AppendLine('            <Right Create="none" Update="none" Delete="none"/>');
    end;
    SB.AppendLine('        </Changes>');
    if Spec.DryRun then
      SB.AppendLine('        <DeletionPolicy>MoveToRecycleBin</DeletionPolicy>')
    else
      SB.AppendLine('        <DeletionPolicy>Permanent</DeletionPolicy>');
    SB.AppendLine('        <VersioningFolder Style="Replace"/>');
    SB.AppendLine('    </Synchronize>');
    SB.AppendLine('    <Filter>');
    SB.AppendLine('        <Include>');
    SB.AppendLine('            <Item>*</Item>');
    SB.AppendLine('        </Include>');
    if ExcludeBlock <> '' then
    begin
      SB.AppendLine('        <Exclude>');
      SB.AppendLine(ExcludeBlock);
      SB.AppendLine('        </Exclude>');
    end
    else
      SB.AppendLine('        <Exclude/>');
    SB.AppendLine('        <SizeMin Unit="None">0</SizeMin>');
    SB.AppendLine('        <SizeMax Unit="None">0</SizeMax>');
    SB.AppendLine('        <TimeSpan Type="None">0</TimeSpan>');
    SB.AppendLine('    </Filter>');
    SB.AppendLine('    <FolderPairs>');
    SB.AppendLine('        <Pair>');
    SB.AppendLine('            <Left>' + LeftPath + '</Left>');
    SB.AppendLine('            <Right>' + RightPath + '</Right>');
    SB.AppendLine('        </Pair>');
    SB.AppendLine('    </FolderPairs>');
    SB.AppendLine('    <Errors Ignore="false" Retry="0" Delay="5"/>');
    if Spec.LogFilePath <> '' then
    begin
      SB.AppendLine('    <LogFolder>' + QuoteForXml(Spec.LogFilePath) + '</LogFolder>');
    end
    else
    begin
      SB.AppendLine('    <LogFolder/>');
    end;
    SB.AppendLine('    <PostSyncCommand Condition="Completion"/>');
    SB.AppendLine('    <EmailNotification Condition="Always"/>');
    SB.AppendLine('</FreeFileSync>');

    WriteNewFileExclusive(BatchFilePath, SB.ToString);
  finally
    SB.Free;
  end;
end;

class function TFreeFileSyncBatchWriter.ResolveFreeFileSyncExe(
  const FreeFileSyncDir: string): string;
const
  SystemPaths: array[0..2] of string = (
    'C:\Program Files\FreeFileSync\FreeFileSync.exe',
    'C:\Program Files (x86)\FreeFileSync\FreeFileSync.exe',
    'FreeFileSync.exe'
  );
var
  Candidate: string;
  Buffer: array[0..MAX_PATH] of Char;
  BufferSize: DWORD;
  FilePart: PChar;
begin
  if FreeFileSyncDir <> '' then
  begin
    Candidate := TPath.Combine(FreeFileSyncDir, 'FreeFileSync.exe');
    if FileExists(Candidate) then
    begin
      Result := Candidate;
      Exit;
    end;
  end;

  for Candidate in SystemPaths do
  begin
    if Pos('\', Candidate) > 0 then
    begin
      if FileExists(Candidate) then
      begin
        Result := Candidate;
        Exit;
      end;
    end
    else
    begin
      FilePart := nil;
      BufferSize := SearchPath(nil, PChar(Candidate), nil, Length(Buffer), Buffer, FilePart);
      if BufferSize > 0 then
      begin
        Result := Buffer;
        Exit;
      end;
    end;
  end;

  Result := '';
end;

class function TFreeFileSyncBatchWriter.CountLegacyCredentialJobFiles(
  const Directory: string): Integer;
var
  Files: TArray<string>;
  FileName: string;
  Ext: string;
  Base: string;
  GuidPart: string;
begin
  Result := 0;
  if (Directory = '') or not TDirectory.Exists(Directory) then
    Exit;
  try
    Files := TDirectory.GetFiles(Directory, '*.ffs_*');
  except
    on E: Exception do
      Exit;
  end;
  for FileName in Files do
  begin
    Ext := LowerCase(ExtractFileExt(FileName));
    if (Ext <> '.ffs_gui') and (Ext <> '.ffs_batch') then
      Continue;
    Base := ChangeFileExt(ExtractFileName(FileName), '');
    GuidPart := '';
    if (Length(Base) >= 38) and (Base[Length(Base)] = '}') and (Base[Length(Base) - 37] = '{') then
      GuidPart := Copy(Base, Length(Base) - 36, 36)
    else if Length(Base) >= 36 then
      GuidPart := Copy(Base, Length(Base) - 35, 36);
    if IsGuid36Text(GuidPart) then
      Continue; // current per-execution GUID file, not legacy
    Inc(Result);
  end;
end;

end.
