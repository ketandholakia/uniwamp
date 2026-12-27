unit Core.UniWamp.AtomicFile;

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes;

type
  TAtomicFileReplaceFileFn = function(ReplacedFileName, ReplacementFileName,
    BackupFileName: PChar; ReplaceFlags: DWORD; Exclude, Reserved: Pointer): BOOL; stdcall;
  TAtomicFileMoveFileExFn = function(ExistingFileName, NewFileName: PChar;
    Flags: DWORD): BOOL; stdcall;
  TAtomicFileFlushFileBuffersFn = function(FileHandle: THandle): BOOL; stdcall;
  TAtomicFileWriteTextAndFlushProc = procedure(const FileName, Content: string;
    Encoding: TEncoding);

  EAtomicFileError = class(EOSError);

{ Injectable platform collaborators. ResetAtomicFilePlatformToDefaults binds
  them to the native Windows APIs; deterministic tests may replace them and
  must restore them. Production code never chooses an implementation based on
  the environment. }
var
  AtomicFileReplaceFileFn: TAtomicFileReplaceFileFn;
  AtomicFileMoveFileExFn: TAtomicFileMoveFileExFn;
  AtomicFileFlushFileBuffersFn: TAtomicFileFlushFileBuffersFn;
  AtomicFileWriteTextAndFlushFn: TAtomicFileWriteTextAndFlushProc;

procedure ResetAtomicFilePlatformToDefaults;
function AtomicFilePlatformUsesNativeApis: Boolean;
procedure WriteTextAndFlush(const FileName, Content: string; Encoding: TEncoding);
procedure AtomicWriteTextFile(const FileName, Content: string; Encoding: TEncoding;
  const BackupFileName: string = '');
procedure AtomicReplaceFile(const SourceFileName, TargetFileName: string;
  const BackupFileName: string = '');

// UTF-8 without BOM. Generated stack config files (httpd.conf, php.ini,
// mariadb.ini, env.bat) must not carry a BOM.
function UTF8NoBom: TEncoding;

implementation

uses
  System.IOUtils;

type
  TUTF8NoBomEncoding = class(TUTF8Encoding)
  public
    function GetPreamble: TBytes; override;
  end;

var
  GUTF8NoBomEncoding: TUTF8NoBomEncoding;

function TUTF8NoBomEncoding.GetPreamble: TBytes;
begin
  Result := nil;
end;

function UTF8NoBom: TEncoding;
begin
  Result := GUTF8NoBomEncoding;
end;

function TryDeleteQuietly(const FileName: string; out CleanupError: string): Boolean;
begin
  CleanupError := '';
  Result := True;
  if not TFile.Exists(FileName) then
    Exit;
  try
    TFile.Delete(FileName);
  except
    on E: Exception do
    begin
      Result := False;
      CleanupError := 'temporary file cleanup failed for "' + FileName + '": ' + E.Message;
      Exit;
    end;
  end;
  if TFile.Exists(FileName) then
  begin
    Result := False;
    CleanupError := 'temporary file cleanup failed for "' + FileName + '": file still exists';
  end;
end;

procedure RaiseAtomicReplaceError(const TargetFileName: string; ErrorCode: Integer;
  const CleanupError: string);
var
  MessageText: string;
  Error: EAtomicFileError;
begin
  MessageText := Format('Atomic replacement of "%s" failed (Win32 error %d)',
    [TargetFileName, ErrorCode]);
  if CleanupError <> '' then
    MessageText := MessageText + '; ' + CleanupError;
  Error := EAtomicFileError.Create(MessageText);
  Error.ErrorCode := Cardinal(ErrorCode);
  raise Error;
end;

procedure DefaultWriteTextAndFlush(const FileName, Content: string; Encoding: TEncoding);
var
  Stream: TFileStream;
  Writer: TStreamWriter;
begin
  Stream := TFileStream.Create(FileName, fmCreate or fmShareExclusive);
  try
    Writer := TStreamWriter.Create(Stream, Encoding);
    try
      Writer.Write(Content);
      Writer.Flush;
      if not AtomicFileFlushFileBuffersFn(Stream.Handle) then
        RaiseLastOSError;
    finally
      Writer.Free;
    end;
  finally
    Stream.Free;
  end;
end;

procedure ResetAtomicFilePlatformToDefaults;
begin
  AtomicFileReplaceFileFn := @ReplaceFile;
  AtomicFileMoveFileExFn := @MoveFileEx;
  AtomicFileFlushFileBuffersFn := @FlushFileBuffers;
  AtomicFileWriteTextAndFlushFn := DefaultWriteTextAndFlush;
end;

function ProcValue(const AddrOfProcVar: Pointer): Pointer;
begin
  Result := PPointer(AddrOfProcVar)^;
end;

function AtomicFilePlatformUsesNativeApis: Boolean;
var
  NativeReplace: TAtomicFileReplaceFileFn;
  NativeMove: TAtomicFileMoveFileExFn;
  NativeFlush: TAtomicFileFlushFileBuffersFn;
begin
  NativeReplace := @ReplaceFile;
  NativeMove := @MoveFileEx;
  NativeFlush := @FlushFileBuffers;
  Result := (ProcValue(@AtomicFileReplaceFileFn) = ProcValue(@NativeReplace)) and
    (ProcValue(@AtomicFileMoveFileExFn) = ProcValue(@NativeMove)) and
    (ProcValue(@AtomicFileFlushFileBuffersFn) = ProcValue(@NativeFlush));
end;

procedure WriteTextAndFlush(const FileName, Content: string; Encoding: TEncoding);
begin
  AtomicFileWriteTextAndFlushFn(FileName, Content, Encoding);
end;

procedure AtomicWriteTextFile(const FileName, Content: string; Encoding: TEncoding;
  const BackupFileName: string);
var
  DirectoryName: string;
  TempFileName: string;
  WriteError: string;
begin
  DirectoryName := TPath.GetDirectoryName(FileName);
  if DirectoryName <> '' then
    ForceDirectories(DirectoryName);
  TempFileName := FileName + '.' + GUIDToString(TGUID.NewGuid) + '.tmp';
  try
    WriteTextAndFlush(TempFileName, Content, Encoding);
  except
    { The original write failure propagates; a failed cleanup leaves the
      partial temporary file visible for inspection. }
    TryDeleteQuietly(TempFileName, WriteError);
    raise;
  end;
  AtomicReplaceFile(TempFileName, FileName, BackupFileName);
end;

procedure AtomicReplaceFile(const SourceFileName, TargetFileName: string;
  const BackupFileName: string);
var
  DirectoryName: string;
  SourceWide: string;
  TargetWide: string;
  BackupWide: string;
  BackupPtr: PChar;
  ErrorCode: Integer;
  CleanupError: string;
begin
  DirectoryName := TPath.GetDirectoryName(TargetFileName);
  if DirectoryName <> '' then
    ForceDirectories(DirectoryName);

  SourceWide := SourceFileName;
  TargetWide := TargetFileName;
  if FileExists(TargetFileName) then
  begin
    { Replacing an existing destination uses ReplaceFile only. The operating
      system preserves the destination's security descriptor, owner,
      attributes, streams and identity; a denial, sharing violation or
      concurrent replacement conflict fails without deleting or modifying the
      destination, and the original error is reported unchanged. }
    if BackupFileName <> '' then
      BackupWide := BackupFileName
    else
      BackupWide := '';
    if BackupWide <> '' then
      BackupPtr := PChar(BackupWide)
    else
      BackupPtr := nil;
    if not AtomicFileReplaceFileFn(PChar(TargetWide), PChar(SourceWide), BackupPtr,
      REPLACEFILE_WRITE_THROUGH, nil, nil) then
    begin
      ErrorCode := GetLastError;
      TryDeleteQuietly(SourceFileName, CleanupError);
      RaiseAtomicReplaceError(TargetFileName, ErrorCode, CleanupError);
    end;
  end
  else
  begin
    { The destination does not exist yet, so the source is the only file. }
    if not AtomicFileMoveFileExFn(PChar(SourceWide), PChar(TargetWide),
      MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
    begin
      ErrorCode := GetLastError;
      TryDeleteQuietly(SourceFileName, CleanupError);
      RaiseAtomicReplaceError(TargetFileName, ErrorCode, CleanupError);
    end;
  end;
end;

initialization
  ResetAtomicFilePlatformToDefaults;
  GUTF8NoBomEncoding := TUTF8NoBomEncoding.Create;
finalization
  GUTF8NoBomEncoding.Free;
end.
