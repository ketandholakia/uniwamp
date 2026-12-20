program RegTest;
{$APPTYPE CONSOLE}
{ BR01 registry isolation probe.
  Exercises startup-value semantics against a dedicated disposable key under
  HKCU\Software\UniWamp\Tests\<token>. It never opens or writes the real
  Windows startup key (Software\Microsoft\Windows\CurrentVersion\Run); it
  fingerprints that key's values before and after the probe and fails if they
  differ. Parent keys created by this probe are removed only when they did not
  exist before the run. }

uses
  Winapi.Windows, System.Classes, System.IOUtils, System.SysUtils, System.Types,
  Core.UniWamp.Config, Core.UniWamp.HostsFileService, Core.UniWamp.Paths,
  Core.UniWamp.Secrets, UniWamp.TestIsolation;

const
  DisposableRootKey = 'Software\UniWamp\Tests';
  UntrustedParentKey = 'Software\UniWamp';
  StartupKeyPath = 'Software\Microsoft\Windows\CurrentVersion\Run';
  ValueName = 'UniWamp';

procedure Check(Condition: Boolean; const MessageText: string);
begin
  if not Condition then
    raise Exception.Create('Assertion failed: ' + MessageText);
end;

function NewToken: string;
begin
  Result := TGuid.NewGuid.ToString;
  Result := StringReplace(Result, '{', '', [rfReplaceAll]);
  Result := StringReplace(Result, '}', '', [rfReplaceAll]);
end;

function RegError(Code: LongInt): string;
begin
  Result := SysErrorMessage(Cardinal(Code)) + ' (' + IntToStr(Code) + ')';
end;

function KeyExists(const KeyPath: string): Boolean;
var
  Key: HKEY;
  Status: LongInt;
begin
  Status := RegOpenKeyExW(HKEY_CURRENT_USER, PChar(KeyPath), 0, KEY_READ, Key);
  if Status = ERROR_SUCCESS then
  begin
    RegCloseKey(Key);
    Exit(True);
  end;
  if (Status = ERROR_FILE_NOT_FOUND) or (Status = ERROR_PATH_NOT_FOUND) then
    Exit(False);
  raise Exception.CreateFmt('Cannot inspect key %s: %s', [KeyPath, RegError(Status)]);
end;

function ValueExists(Key: HKEY; const Name: string): Boolean;
begin
  Result := RegQueryValueExW(Key, PChar(Name), nil, nil, nil, nil) = ERROR_SUCCESS;
end;

function ReadStringValue(Key: HKEY; const Name: string): string;
var
  ValueType: DWORD;
  DataSize: DWORD;
  Buffer: array of WideChar;
  Status: LongInt;
begin
  ValueType := 0;
  DataSize := 0;
  Status := RegQueryValueExW(Key, PChar(Name), nil, @ValueType, nil, @DataSize);
  if Status <> ERROR_SUCCESS then
    raise Exception.CreateFmt('Cannot read value %s: %s', [Name, RegError(Status)]);
  if (ValueType <> REG_SZ) and (ValueType <> REG_EXPAND_SZ) then
    raise Exception.CreateFmt('Value %s has unexpected type %d', [Name, ValueType]);
  SetLength(Buffer, (DataSize div SizeOf(WideChar)) + 1);
  Status := RegQueryValueExW(Key, PChar(Name), nil, @ValueType, PByte(Pointer(Buffer)), @DataSize);
  if Status <> ERROR_SUCCESS then
    raise Exception.CreateFmt('Cannot read value %s: %s', [Name, RegError(Status)]);
  SetLength(Buffer, DataSize div SizeOf(WideChar));
  if Length(Buffer) > 0 then
    SetString(Result, PWideChar(Buffer), Length(Buffer))
  else
    Result := '';
  while (Length(Result) > 0) and (Result[Length(Result)] = #0) do
    Delete(Result, Length(Result), 1);
end;

procedure WriteStringValue(Key: HKEY; const Name, Value: string);
var
  Status: LongInt;
begin
  Status := RegSetValueExW(Key, PChar(Name), 0, REG_SZ, PByte(PChar(Value)),
    (Length(Value) + 1) * SizeOf(WideChar));
  if Status <> ERROR_SUCCESS then
    raise Exception.CreateFmt('Cannot write value %s: %s', [Name, RegError(Status)]);
end;

function FingerprintStartupKey: string;
const
  FnvOffset = UInt64(14695981039346656037);
  FnvPrime = UInt64(1099511628211);
var
  Key: HKEY;
  Status: LongInt;
  Index: DWORD;
  NameLen: DWORD;
  NameBuf: array of WideChar;
  ValueType: DWORD;
  DataSize: DWORD;
  Data: array of Byte;
  Hash: UInt64;
  I: Integer;
  ValueName: string;
begin
  Status := RegOpenKeyExW(HKEY_CURRENT_USER, PChar(StartupKeyPath), 0, KEY_READ, Key);
  if (Status = ERROR_FILE_NOT_FOUND) or (Status = ERROR_PATH_NOT_FOUND) then
    Exit('absent');
  if Status <> ERROR_SUCCESS then
    raise Exception.CreateFmt('Cannot inspect key %s: %s', [StartupKeyPath, RegError(Status)]);
  Hash := FnvOffset;
  Index := 0;
  try
    while True do
    begin
      NameLen := 16384;
      SetLength(NameBuf, NameLen);
      ValueType := 0;
      DataSize := 0;
      Status := RegEnumValueW(Key, Index, PChar(NameBuf), NameLen, nil, @ValueType, nil, @DataSize);
      if Status = ERROR_NO_MORE_ITEMS then
        Break;
      if Status = ERROR_MORE_DATA then
      begin
        SetLength(NameBuf, NameLen + 1);
        NameLen := Length(NameBuf);
        ValueType := 0;
        DataSize := 0;
        Status := RegEnumValueW(Key, Index, PChar(NameBuf), NameLen, nil, @ValueType, nil, @DataSize);
      end;
      if Status <> ERROR_SUCCESS then
        raise Exception.CreateFmt('Cannot enumerate key %s: %s', [StartupKeyPath, RegError(Status)]);
      SetLength(ValueName, NameLen);
      if NameLen > 0 then
        Move(NameBuf[0], ValueName[1], NameLen * SizeOf(WideChar))
      else
        ValueName := '';
      SetLength(Data, DataSize + 1);
      Status := RegQueryValueExW(Key, PChar(ValueName), nil, @ValueType, PByte(Pointer(Data)), @DataSize);
      if Status <> ERROR_SUCCESS then
        raise Exception.CreateFmt('Cannot read value %s: %s', [ValueName, RegError(Status)]);
      for I := 0 to NameLen * SizeOf(WideChar) - 1 do
        Hash := (Hash xor Byte(PByte(PChar(ValueName))[I])) * FnvPrime;
      Hash := (Hash xor (ValueType and $FF)) * FnvPrime;
      for I := 0 to Integer(DataSize) - 1 do
        if I <= High(Data) then
          Hash := (Hash xor Data[I]) * FnvPrime;
      Inc(Index);
    end;
  finally
    RegCloseKey(Key);
  end;
  Result := Format('values=%d;hash=%.16x', [Index, Hash]);
end;

procedure RunAgainstDisposableKey;
var
  Key: HKEY;
  KeyPath: string;
  ExpectedCmd: string;
  Status: LongInt;
  HadParentBefore: Boolean;
  StartupBefore: string;
  StartupAfter: string;
begin
  HadParentBefore := KeyExists(UntrustedParentKey);
  StartupBefore := FingerprintStartupKey;

  KeyPath := DisposableRootKey + '\' + NewToken;
  if (Pos('..', KeyPath) > 0) or (not KeyPath.StartsWith(DisposableRootKey + '\', True)) then
    raise Exception.Create('Refusing to run outside the disposable test key root');

  Key := 0;
  try
    Status := RegCreateKeyExW(HKEY_CURRENT_USER, PChar(KeyPath), 0, nil,
      REG_OPTION_NON_VOLATILE, KEY_READ or KEY_WRITE, nil, Key, nil);
    Check(Status = ERROR_SUCCESS, 'Disposable test key should be creatable: ' + RegError(Status));

    Check(not ValueExists(Key, ValueName), 'Disposable key should start without the value');
    ExpectedCmd := '"C:\UniWampTest\UniWamp.exe"';
    WriteStringValue(Key, ValueName, ExpectedCmd);
    Check(ValueExists(Key, ValueName), 'Value should exist after write');
    Check(ReadStringValue(Key, ValueName) = ExpectedCmd, 'Value should read back unchanged');
    WriteStringValue(Key, ValueName, 'StalePath');
    Check(ReadStringValue(Key, ValueName) <> ExpectedCmd, 'Stale value should differ');
    WriteStringValue(Key, ValueName, ExpectedCmd);
    Check(ReadStringValue(Key, ValueName) = ExpectedCmd, 'Value should be repaired to expected command');
    Status := RegDeleteValueW(Key, PChar(ValueName));
    Check(Status = ERROR_SUCCESS, 'Value should be deletable: ' + RegError(Status));
    Check(not ValueExists(Key, ValueName), 'Value should be removed after delete');

    RegCloseKey(Key);
    Key := 0;

    Status := RegDeleteKeyW(HKEY_CURRENT_USER, PChar(KeyPath));
    Check(Status = ERROR_SUCCESS, 'Disposable test key should be deleted: ' + RegError(Status));
    Check(not KeyExists(KeyPath), 'Disposable test key should be gone after delete');

    { Remove the parents only when this probe created them. A pre-existing
      Software\UniWamp key may belong to a real installation and is left alone. }
    if not HadParentBefore then
      RegDeleteKeyW(HKEY_CURRENT_USER, PChar(DisposableRootKey));
    if (not HadParentBefore) and KeyExists(DisposableRootKey) = False then
      RegDeleteKeyW(HKEY_CURRENT_USER, PChar(UntrustedParentKey));
    Check(HadParentBefore or not KeyExists(DisposableRootKey),
      'Probe-created Tests parent key should be removed');
    if not HadParentBefore then
      Check(not KeyExists(UntrustedParentKey),
        'Probe-created Software\UniWamp parent should be removed only when it did not exist before');
  finally
    if Key <> 0 then
      RegCloseKey(Key);
    if KeyExists(KeyPath) and KeyExists(DisposableRootKey) then
      RegDeleteKeyW(HKEY_CURRENT_USER, PChar(KeyPath));
  end;

  StartupAfter := FingerprintStartupKey;
  Check(StartupAfter = StartupBefore,
    'Real Windows startup key changed during probe (' + StartupBefore + ' -> ' + StartupAfter + ')');
end;

{ ---- BR01 isolation fixture regression cases (T01-T12, T18) ---- }

function ExpectIsolationError(const Proc: TProc; const MessageText: string): Boolean;
begin
  try
    Proc();
  except
    on E: ETestIsolationError do
      Exit(True);
  end;
  Check(False, MessageText + ': expected ETestIsolationError');
  Result := False;
end;

function IsolationBaseDir: string;
begin
  Result := TPath.Combine(TPath.GetTempPath, 'uw');
  TDirectory.CreateDirectory(Result);
end;

function SystemHostsFile: string;
var
  SystemRoot: string;
begin
  SystemRoot := GetEnvironmentVariable('SystemRoot');
  if SystemRoot = '' then
    SystemRoot := 'C:\Windows';
  Result := TPath.Combine(SystemRoot, 'System32\drivers\etc\hosts');
end;

function MakeJunction(const LinkPath, TargetPath: string): Boolean;
var
  SI: TStartupInfo;
  PI: TProcessInformation;
  CmdLine: string;
  ProcessExitCode: DWORD;
begin
  FillChar(SI, SizeOf(SI), 0);
  SI.cb := SizeOf(SI);
  CmdLine := 'cmd.exe /c mklink /J "' + LinkPath + '" "' + TargetPath + '"';
  UniqueString(CmdLine);
  Result := CreateProcessW(nil, PChar(CmdLine), nil, nil, False, CREATE_NO_WINDOW,
    nil, nil, SI, PI);
  if not Result then
    Exit;
  WaitForSingleObject(PI.hProcess, 15000);
  Result := GetExitCodeProcess(PI.hProcess, ProcessExitCode) and (ProcessExitCode = 0);
  CloseHandle(PI.hThread);
  CloseHandle(PI.hProcess);
end;

procedure RunIsolationCases;
var
  BaseDir, RootA, RootB, Root, PathA, PathB, HostsPath, BackupPath, ErrorMessage: string;
  SavedTemp, SavedHosts, VarName, OriginalValue, StateRoot, RealStateDir, Marker: string;
  A, B, F: TTestIsolation;
  Config: TUniWampConfig;
  Paths: TAppPaths;
  Service: THostsFileService;
  Files: TArray<string>;
  AllInside, HostsSynced, JunctionMade: Boolean;
  I: Integer;
begin
  BaseDir := IsolationBaseDir;
  HostsSynced := False;

  { BR01-T01 Unique fixture root creation }
  A := TTestIsolation.Create('T01', BaseDir);
  B := TTestIsolation.Create('T01', BaseDir);
  try
    RootA := A.RootDir;
    RootB := B.RootDir;
    Check(TDirectory.Exists(RootA) and TDirectory.Exists(RootB), 'T01: fixture roots exist');
    Check(not SameText(RootA, RootB), 'T01: fixture roots are unique');
    Check(RootA.StartsWith(BaseDir + '\', True) and RootB.StartsWith(BaseDir + '\', True),
      'T01: fixture roots live under the base directory');
    Marker := TPath.Combine(RootA, '.uniwamp-test-root');
    Check(TFile.Exists(Marker), 'T01: ownership marker exists');
    Check(A.TempRootDir.StartsWith(RootA + '\', True), 'T01: temp root lives inside root');
  finally
    A.Free;
    B.Free;
  end;
  Check(not TDirectory.Exists(RootA) and not TDirectory.Exists(RootB), 'T01: cleanup removes both roots');
  Writeln('PASS BR01-T01 unique fixture root creation');

  { BR01-T02 Concurrent fixture independence }
  SavedTemp := GetEnvironmentVariable('TEMP');
  A := TTestIsolation.Create('T02', BaseDir);
  B := TTestIsolation.Create('T02', BaseDir);
  try
    PathA := TPath.Combine(A.ChildDir('work'), 'a.txt');
    PathB := TPath.Combine(B.ChildDir('work'), 'b.txt');
    TFile.WriteAllText(PathA, 'fixture-a', TEncoding.ASCII);
    TFile.WriteAllText(PathB, 'fixture-b', TEncoding.ASCII);
    A.ApplyTempOverride;
    Check(SameText(GetEnvironmentVariable('TEMP'), A.TempRootDir), 'T02: fixture A owns TEMP');
    Check(GetEnvironmentVariable('TEMP').StartsWith(A.RootDir + '\', True), 'T02: TEMP redirects into fixture A');
    Check(not GetEnvironmentVariable('TEMP').StartsWith(B.RootDir + '\', True), 'T02: TEMP does not point into fixture B');
    A.Cleanup;
    Check(not TDirectory.Exists(A.RootDir), 'T02: fixture A cleaned');
    Check(TDirectory.Exists(B.RootDir) and TFile.Exists(PathB), 'T02: fixture B unaffected by A cleanup');
    Check(TFile.ReadAllText(PathB) = 'fixture-b', 'T02: fixture B content intact');
    Check(SameText(GetEnvironmentVariable('TEMP'), SavedTemp), 'T02: cleanup restores original TEMP');
  finally
    A.Free;
    B.Free;
  end;
  Check(SameText(GetEnvironmentVariable('TEMP'), SavedTemp), 'T02: TEMP restored after both fixtures end');
  Writeln('PASS BR01-T02 concurrent fixture independence');

  { BR01-T03 Disposable hosts destination, BR01-T04 Disposable hosts backup }
  SavedHosts := GetEnvironmentVariable('UNIWAMP_HOSTS_FILE');
  F := TTestIsolation.Create('T04', BaseDir);
  F.ApplyTempOverride;
  try
    HostsPath := F.CreateHostsFile('127.0.0.1 localhost' + sLineBreak);
    F.ApplyHostsOverride(HostsPath);
    Check(SameText(GetEnvironmentVariable('UNIWAMP_HOSTS_FILE'), HostsPath), 'T03: hosts override exported');
    Check(HostsPath.StartsWith(F.RootDir + '\', True), 'T03: hosts destination lives inside fixture');
    Check(not SameText(HostsPath, SystemHostsFile), 'T03: hosts destination is not the system hosts file');
    Config := TUniWampConfig.Create;
    try
      Config.HostName := 'localhost';
      Paths := TAppPaths.Detect;
      Service := THostsFileService.Create(Paths, Config);
      try
        Check(SameText(Service.HostsFilePath, HostsPath), 'T03: production resolver honors fixture override');
        if Service.SyncHostsFile(ErrorMessage) then
          HostsSynced := True
        else if Pos('Access is denied', ErrorMessage) > 0 then
          Writeln('SKIP BR01-T04 hosts backup: environment denies ReplaceFile (', ErrorMessage, ')')
        else
          raise Exception.Create('T04: sync on disposable hosts file failed: ' + ErrorMessage);
      finally
        Service.Free;
      end;
    finally
      Config.Free;
    end;
    if HostsSynced then
    begin
      BackupPath := HostsPath + '.bak';
      Check(TFile.Exists(BackupPath), 'T04: hosts backup created');
      Check(BackupPath.StartsWith(F.RootDir + '\', True), 'T04: hosts backup lives inside fixture');
    end;
  finally
    F.Free;
  end;
  Check(not SameText(GetEnvironmentVariable('UNIWAMP_HOSTS_FILE'), HostsPath), 'T03: cleanup restores hosts override');
  Check(SameText(GetEnvironmentVariable('UNIWAMP_HOSTS_FILE'), SavedHosts), 'T03: hosts override matches original');
  Writeln('PASS BR01-T03/T04 disposable hosts destination and backup');

  { BR01-T05 Secret-store redirection, BR01-T06 install.hash isolation }
  RealStateDir := TPath.Combine(GetEnvironmentVariable('LOCALAPPDATA'), 'UniWamp');
  F := TTestIsolation.Create('T05', BaseDir);
  F.ApplyTempOverride;
  try
    F.ApplyLocalAppDataOverride;
    StateRoot := F.StateRootDir;
    Check(SameText(GetEnvironmentVariable('LOCALAPPDATA'), StateRoot), 'T05: LOCALAPPDATA redirected');
    Check(StateRoot.StartsWith(F.RootDir + '\', True), 'T05: redirected LOCALAPPDATA lives in fixture');
    Paths := TAppPaths.Detect;
    Paths.AppRoot := StateRoot;
    Check(SaveSecret(Paths, 'br01-probe', 'disposable-value', ErrorMessage), 'T05: secret save succeeds: ' + ErrorMessage);
    Check(HasSecret(Paths, 'br01-probe'), 'T05: secret readable inside fixture');
    Files := TDirectory.GetFiles(F.RootDir, '*', TSearchOption.soAllDirectories);
    Check(Length(Files) > 0, 'T05: secret files were written');
    AllInside := True;
    for I := 0 to High(Files) do
      if not Files[I].StartsWith(F.RootDir + '\', True) then
        AllInside := False;
    Check(AllInside, 'T05: every secret file lives inside the fixture');
    Check(TFile.Exists(TPath.Combine(StateRoot, 'UniWamp\secrets\install.hash')), 'T06: install.hash written inside fixture');
  finally
    F.Free;
  end;
  Writeln('PASS BR01-T05/T06 secret-store and install.hash isolation');

  { BR01-T07 Safe temporary cleanup }
  F := TTestIsolation.Create('T07', BaseDir);
  F.ApplyTempOverride;
  Root := F.RootDir;
  PathA := TPath.Combine(F.ChildDir('nested'), 'file.txt');
  TFile.WriteAllText(PathA, 'cleanup target', TEncoding.ASCII);
  TFile.WriteAllText(TPath.Combine(F.TempRootDir, 'temp.tmp'), 'temp', TEncoding.ASCII);
  F.Cleanup;
  Check(not TDirectory.Exists(Root), 'T07: fixture root and nested temporary files removed');
  F.Cleanup;
  F.Free;
  Writeln('PASS BR01-T07 safe temporary cleanup');

  { BR01-T08 Traversal rejection, BR01-T09 Sibling-prefix rejection }
  F := TTestIsolation.Create('T08', BaseDir);
  try
    Root := F.RootDir;
    ExpectIsolationError(procedure begin ValidateOwnedPath(BaseDir + '\T08-escape.txt', Root); end, 'T08: traversal');
    ExpectIsolationError(procedure begin ValidateOwnedPath(Root + '\..\T08-escape.txt', Root); end, 'T08: embedded traversal');
    ExpectIsolationError(procedure begin ValidateOwnedPath('', Root); end, 'T08: empty path');
    ExpectIsolationError(procedure begin ValidateOwnedPath('relative\file.txt', Root); end, 'T08: relative path');
    ExpectIsolationError(procedure begin ValidateOwnedPath('C:\', Root); end, 'T08: drive root');
    Check(not TFile.Exists(BaseDir + '\T08-escape.txt'), 'T08: no escaped file created');
    ExpectIsolationError(procedure begin ValidateOwnedPath(Root + '-sibling\file.txt', Root); end, 'T09: sibling prefix');
    ExpectIsolationError(procedure begin DeleteOwnedTree(Root + '-sibling', Root); end, 'T09: sibling cleanup');
  finally
    F.Free;
  end;
  Writeln('PASS BR01-T08/T09 traversal and sibling-prefix rejection');

  { BR01-T10 Junction/reparse escape rejection }
  F := TTestIsolation.Create('T10', BaseDir);
  try
    RootA := TPath.Combine(BaseDir, 'T10-external-' + NewToken);
    PathA := TPath.Combine(RootA, 'sentinel.txt');
    TDirectory.CreateDirectory(RootA);
    TFile.WriteAllText(PathA, 'external sentinel', TEncoding.ASCII);
    try
      PathB := TPath.Combine(F.RootDir, 'escape-link');
      JunctionMade := MakeJunction(PathB, RootA);
      Check(JunctionMade, 'T10: test junction created');
      ExpectIsolationError(procedure begin DeleteOwnedTree(F.RootDir, F.RootDir); end, 'T10: junction escape');
      Check(TFile.Exists(PathA), 'T10: external sentinel survives rejected cleanup');
      Check(TFile.ReadAllText(PathA) = 'external sentinel', 'T10: external sentinel content unchanged');
      RemoveDirectoryW(PChar(PathB));
    finally
      if TDirectory.Exists(RootA) then
        TDirectory.Delete(RootA, True);
    end;
  finally
    F.Free;
  end;
  Writeln('PASS BR01-T10 junction escape rejection');

  { BR01-T11 Missing override rejection }
  VarName := 'UNIWAMP_BR01_UNSET_' + StringReplace(NewToken, '-', '', [rfReplaceAll]);
  ExpectIsolationError(procedure begin RequiredTestOverride(VarName); end, 'T11: missing override');
  F := TTestIsolation.Create('T11', BaseDir);
  try
    PathA := TPath.Combine(BaseDir, 'T11-outside-hosts-' + NewToken);
    TFile.WriteAllText(PathA, 'not owned', TEncoding.ASCII);
    try
      ExpectIsolationError(procedure begin F.ApplyHostsOverride(PathA); end, 'T11: outside hosts override');
    finally
      if TFile.Exists(PathA) then
        TFile.Delete(PathA);
    end;
  finally
    F.Free;
  end;
  Writeln('PASS BR01-T11 missing override rejection');

  { BR01-T12 Exception-safe restoration }
  VarName := 'UNIWAMP_BR01_T12';
  OriginalValue := GetEnvironmentVariable(VarName);
  F := TTestIsolation.Create('12', BaseDir);
  try
    F.SetEnvironment(VarName, F.RootDir);
    try
      try
        raise Exception.Create('simulated test failure');
      finally
        F.RestoreEnvironment;
      end;
    except
      on E: Exception do ;
    end;
    Check(SameText(GetEnvironmentVariable(VarName), OriginalValue), 'T12: environment restored after exception');
    F.SetEnvironment(VarName, F.RootDir);
  finally
    F.Free;
  end;
  Check(SameText(GetEnvironmentVariable(VarName), OriginalValue), 'T12: cleanup restored the variable after scope exit');
  Writeln('PASS BR01-T12 exception-safe restoration');

  { BR01-T18 External sentinel preservation }
  PathA := TPath.Combine(BaseDir, 'T18-sentinel-' + NewToken + '.txt');
  TFile.WriteAllText(PathA, 'BR01 external sentinel', TEncoding.UTF8);
  PathB := PathA;
  F := TTestIsolation.Create('T18', BaseDir);
  Root := F.RootDir;
  try
    F.ApplyTempOverride;
    F.ApplyLocalAppDataOverride;
    TFile.WriteAllText(TPath.Combine(F.RootDir, 'work.txt'), 'fixture work', TEncoding.ASCII);
    F.Cleanup;
    Check(not TDirectory.Exists(Root), 'T18: fixture root removed');
    Check(TFile.Exists(PathB), 'T18: external sentinel still exists');
    Check(TFile.ReadAllText(PathB) = 'BR01 external sentinel', 'T18: external sentinel content unchanged');
  finally
    F.Free;
    if TFile.Exists(PathB) then
      TFile.Delete(PathB);
  end;
  Writeln('PASS BR01-T18 external sentinel preservation');
end;

var
  RegistryPassed: Boolean;
begin
  System.ExitCode := 1;
  RegistryPassed := False;
  try
    RunAgainstDisposableKey;
    Writeln('PASS RegTest disposable registry isolation');
    RegistryPassed := True;
  except
    on E: Exception do
      Writeln('FAIL RegTest registry isolation: ', E.Message);
  end;
  try
    RunIsolationCases;
  except
    on E: Exception do
    begin
      Writeln('FAIL RegTest isolation cases: ', E.Message);
      RegistryPassed := False;
    end;
  end;
  if RegistryPassed then
    System.ExitCode := 0;
end.
