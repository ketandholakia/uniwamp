unit Core.UniWamp.PortableFiles;

interface

uses
  System.SysUtils,
  Core.UniWamp.AtomicFile;

function StripUtf8Bom(const Value: string): string;
function BinaryStringToBytes(const Value: string): TBytes;
function BytesToBinaryString(const Value: TBytes): string;
function Utf8NoBomBytes(const Value: string): TBytes;
procedure AtomicWriteBytesFile(const FileName: string; const Content: TBytes;
  const BackupFileName: string = '');
procedure AtomicWriteUtf8NoBomFile(const FileName, Content: string;
  const BackupFileName: string = '');
function ValidatePortableWindowsPath(const PathValue, ConsumerName: string;
  var ErrorMessage: string): Boolean;
function EscapeBatchSetValue(const Value: string; var EscapedValue: string;
  var ErrorMessage: string): Boolean;

implementation

uses
  Winapi.Windows,
  System.Classes,
  System.IOUtils;

function StripUtf8Bom(const Value: string): string;
begin
  if (Length(Value) >= 1) and (Value[1] = #$FEFF) then
    Result := Copy(Value, 2, MaxInt)
  else
    Result := Value;
end;

function BinaryStringToBytes(const Value: string): TBytes;
var
  Index: Integer;
begin
  SetLength(Result, Length(Value));
  for Index := 1 to Length(Value) do
    Result[Index - 1] := Byte(Ord(Value[Index]) and $FF);
end;

function BytesToBinaryString(const Value: TBytes): string;
var
  Index: Integer;
begin
  SetLength(Result, Length(Value));
  for Index := 0 to High(Value) do
    Result[Index + 1] := Char(Value[Index]);
end;

function Utf8NoBomBytes(const Value: string): TBytes;
begin
  Result := TEncoding.UTF8.GetBytes(StripUtf8Bom(Value));
end;

procedure AtomicWriteBytesFile(const FileName: string; const Content: TBytes;
  const BackupFileName: string);
var
  DirectoryName, TempFileName, CleanupError: string;
  Stream: TFileStream;
begin
  DirectoryName := ExtractFileDir(FileName);
  if DirectoryName <> '' then
    ForceDirectories(DirectoryName);
  TempFileName := FileName + '.' + GUIDToString(TGUID.NewGuid) + '.tmp';
  try
    Stream := TFileStream.Create(TempFileName, fmCreate or fmShareExclusive);
    try
      if Length(Content) > 0 then
        Stream.WriteBuffer(Content[0], Length(Content));
      if not FlushFileBuffers(Stream.Handle) then
        RaiseLastOSError;
    finally
      Stream.Free;
    end;
  except
    try
      if FileExists(TempFileName) then
        TFile.Delete(TempFileName);
    except
    end;
    raise;
  end;
  AtomicReplaceFile(TempFileName, FileName, BackupFileName);
end;

procedure AtomicWriteUtf8NoBomFile(const FileName, Content: string;
  const BackupFileName: string);
begin
  AtomicWriteBytesFile(FileName, Utf8NoBomBytes(Content), BackupFileName);
end;

function ValidatePortableWindowsPath(const PathValue, ConsumerName: string;
  var ErrorMessage: string): Boolean;
const
  Forbidden = ['"', '<', '>', '|', '?', '*', #0, #1, #2, #3, #4, #5, #6, #7,
    #8, #9, #10, #11, #12, #13, #14, #15, #16, #17, #18, #19, #20, #21, #22,
    #23, #24, #25, #26, #27, #28, #29, #30, #31];
var
  Index: Integer;
begin
  ErrorMessage := '';
  if Trim(PathValue) = '' then
  begin
    ErrorMessage := ConsumerName + ' path is empty.';
    Exit(False);
  end;
  for Index := 1 to Length(PathValue) do
    if PathValue[Index] in Forbidden then
    begin
      ErrorMessage := ConsumerName + ' path contains a character that cannot be ' +
        'represented safely ("< > | ? * or a control character): "' + PathValue + '". ' +
        'Move the installation to a supported path before generating configuration.';
      Exit(False);
    end;
  if (PathValue[Length(PathValue)] = ' ') or (PathValue[Length(PathValue)] = '.') then
  begin
    ErrorMessage := ConsumerName + ' path ends with a space or period, which Windows APIs ' +
      'normalize silently: "' + PathValue + '". Move the installation to a supported path.';
    Exit(False);
  end;
  Result := True;
end;

function EscapeBatchSetValue(const Value: string; var EscapedValue: string;
  var ErrorMessage: string): Boolean;
var
  Index: Integer;
begin
  ErrorMessage := '';
  EscapedValue := '';
  if not ValidatePortableWindowsPath(Value, 'Batch environment file', ErrorMessage) then
    Exit(False);
  for Index := 1 to Length(Value) do
  begin
    if Value[Index] = '%' then
      EscapedValue := EscapedValue + '%%'
    else
      EscapedValue := EscapedValue + Value[Index];
  end;
  Result := True;
end;

end.
