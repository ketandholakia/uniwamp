unit Core.UniWamp.MariaDbAuth;

interface

uses
  System.SysUtils,
  Core.UniWamp.Paths;

const
  MariaDbCredentialFilePattern = 'mariadb-auth-*.cnf';

function CreateMariaDbDefaultsExtraFile(const Paths: TAppPaths; const Password: string;
  out FileName, ErrorMessage: string): Boolean;
procedure DeleteMariaDbDefaultsExtraFile(const FileName: string);
function CleanupStaleMariaDbCredentialFiles(const TmpDir: string;
  const MinAgeSeconds: Cardinal): Integer;
function PrependDefaultsExtraFileArg(const DefaultsFileName, Arguments: string): string;
function BuildMariaDbSourceFileArgs(const SqlFileName, DefaultsFileName: string): string;
function BuildAlterRootPasswordSql(const NewPassword: string): string;
function BuildMariaDbShutdownArgs(const DefaultsFileName: string;
  const DatabasePort: Integer): string;

implementation

uses
  System.Classes,
  System.IOUtils,
  Core.UniWamp.AtomicFile;

function EscapeOptionValue(const Value: string): string;
begin
  Result := StringReplace(Value, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '\"', [rfReplaceAll]);
end;

function EscapeSqlLiteral(const Value: string): string;
begin
  Result := StringReplace(Value, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '''', '''''', [rfReplaceAll]);
end;

function CreateMariaDbDefaultsExtraFile(const Paths: TAppPaths; const Password: string;
  out FileName, ErrorMessage: string): Boolean;
var
  GuidValue: TGuid;
  Contents: TStringList;
begin
  Result := False;
  FileName := '';
  ErrorMessage := '';
  try
    EnsureDirectory(Paths.TmpDir);
    CreateGUID(GuidValue);
    FileName := TPath.Combine(Paths.TmpDir,
      'mariadb-auth-' + GUIDToString(GuidValue).Replace('{', '').Replace('}', '') + '.cnf');
    Contents := TStringList.Create;
    try
      Contents.Add('[client]');
      Contents.Add('password="' + EscapeOptionValue(Password) + '"');
      AtomicWriteTextFile(FileName, Contents.Text, UTF8NoBom);
    finally
      Contents.Free;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      ErrorMessage := E.Message;
      if (FileName <> '') and TFile.Exists(FileName) then
        TFile.Delete(FileName);
      FileName := '';
    end;
  end;
end;

procedure DeleteMariaDbDefaultsExtraFile(const FileName: string);
begin
  if (Trim(FileName) <> '') and TFile.Exists(FileName) then
    TFile.Delete(FileName);
end;

function CleanupStaleMariaDbCredentialFiles(const TmpDir: string;
  const MinAgeSeconds: Cardinal): Integer;
var
  FileName: string;
  AgeSeconds: Double;
begin
  Result := 0;
  if (Trim(TmpDir) = '') or not TDirectory.Exists(TmpDir) then
    Exit;
  for FileName in TDirectory.GetFiles(TmpDir, MariaDbCredentialFilePattern) do
  begin
    try
      AgeSeconds := (Now - TFile.GetLastWriteTime(FileName)) * SecsPerDay;
      if (AgeSeconds < 0) or (AgeSeconds < MinAgeSeconds) then
        Continue;
      TFile.Delete(FileName);
      Inc(Result);
    except
      on E: Exception do
        ; // Best effort: an in-use credential file is retried by a later sweep.
    end;
  end;
end;

function PrependDefaultsExtraFileArg(const DefaultsFileName, Arguments: string): string;
begin
  if Trim(DefaultsFileName) = '' then
    Result := Arguments
  else if Trim(Arguments) = '' then
    Result := '--defaults-extra-file="' + DefaultsFileName + '"'
  else
    Result := '--defaults-extra-file="' + DefaultsFileName + '" ' + Arguments;
end;

function BuildMariaDbSourceFileArgs(const SqlFileName, DefaultsFileName: string): string;
var
  NormalizedSqlFileName: string;
begin
  NormalizedSqlFileName := StringReplace(SqlFileName, '"', '\"', [rfReplaceAll]);
  Result := '--batch --raw --execute="source ' + NormalizedSqlFileName + '"';
  Result := PrependDefaultsExtraFileArg(DefaultsFileName, Result);
end;

function BuildAlterRootPasswordSql(const NewPassword: string): string;
begin
  // PASSWORD() is deprecated in MariaDB; ALTER USER is the supported way to
  // change the root password from a client session.
  Result := 'ALTER USER ''root''@''localhost'' IDENTIFIED BY ''' +
    StringReplace(NewPassword, '''', '''''', [rfReplaceAll]) + ''';';
end;

function BuildMariaDbShutdownArgs(const DefaultsFileName: string;
  const DatabasePort: Integer): string;
begin
  Result := PrependDefaultsExtraFileArg(DefaultsFileName,
    '--protocol=tcp --host=127.0.0.1 --port=' + DatabasePort.ToString +
    ' --user=root shutdown');
end;

end.
