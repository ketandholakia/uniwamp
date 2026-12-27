unit Test.UniWamp.ConfigGenerator;

interface

uses
  System.SysUtils,
  System.IOUtils,
  System.Hash,
  DUnitX.TestFramework,
  Core.UniWamp.Paths,
  Core.UniWamp.Config,
  Core.UniWamp.ConfigGenerator,
  UniWamp.TestIsolation;

type
  [TestFixture]
  TConfigGeneratorTests = class
  private
    FPaths: TAppPaths;
    FConfig: TUniWampConfig;
    FConfigGenerator: TConfigurationGenerator;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure TestGeneratePhpConfig;
    [Test]
    procedure TestGeneratedPhpIniHasNoUtf8Bom;
    [Test]
    procedure TestGeneratedMariaDbIniIsUtf8WithoutBom;
    [Test]
    procedure TestMakePortableRelativePath;
  end;

  { BR03-R1 configuration lifecycle and migration qualification tests. }
  [TestFixture]
  TBR03ConfigCompatibilityTests = class
  private
    FIsolation: TTestIsolation;
    FPaths: TAppPaths;
  public
    [Setup] procedure SetUp;
    [TearDown] procedure TearDown;
    [Test] procedure TestCurrentConfigLoadsWithoutMigration;
    [Test] procedure TestLegacyVersionMigrationReportsSuccess;
    [Test] procedure TestMigrationPersistenceFailureIsDistinguishable;
    [Test] procedure TestFailedMigrationCanBeRetriedDeterministically;
    [Test] procedure TestRelativePathsMigrateUnderAppRoot;
    [Test] procedure TestLegacyInstallRootPathsMigrate;
    [Test] procedure TestUnicodeAndSpaceInstallRootPathsMigrate;
    [Test] procedure TestExternalWwwPathsPreserved;
    [Test] procedure TestFutureSchemaRejectedAndPreserved;
    [Test] procedure TestMalformedJsonRejectedAndPreserved;
    [Test] procedure TestInvalidConfigVersionRejected;
    [Test] procedure TestSetDefaultsDoesNotAuthorizeOverwriteOfExistingFile;
    [Test] procedure TestSetDefaultsAuthorizesWhenDestinationIsFree;
    [Test] procedure TestUnknownThemeStylePersistsWithoutMigration;
    [Test] procedure TestInvalidPortAndEmptyFieldsMigrate;
    [Test] procedure TestSaveWritesThroughInjectedPersistence;
    [Test] procedure TestMissingConfigVersionTreatedAsLegacyMigration;
    [Test] procedure TestNegativeConfigVersionRejected;
    [Test] procedure TestInvalidRootStructureRejected;
    [Test] procedure TestUnknownFutureFieldsLoadWithoutMigration;
    [Test] procedure TestExternalSchemaChangeBeforeSaveIsRefused;
    [Test] procedure TestSetDefaultsCannotAuthorizeSaveAfterRejectedLoads;
  end;

  [TestFixture]
  TBR03CredentialMigrationTests = class
  private
    FIsolation: TTestIsolation;
    FPaths: TAppPaths;
  public
    [Setup] procedure SetUp;
    [TearDown] procedure TearDown;
    [Test] procedure TestLegacyCredentialMigratedToProtectedStore;
    [Test] procedure TestProtectedStoreWriteFailureLeavesConfigRecoverable;
    [Test] procedure TestProtectedStoreReadFailureFailsSafely;
    [Test] procedure TestReadbackMismatchFailsMigrationSafely;
    [Test] procedure TestMatchingExistingCredentialRemovesPlaintext;
    [Test] procedure TestConflictingExistingCredentialKeepsProtectedValue;
    [Test] procedure TestCredentialMigrationThenPersistenceFailureRecovers;
    [Test] procedure TestSaveNeverWritesProtectedPasswordInPlaintext;
    [Test] procedure TestCredentialMigrationOperationOrder;
    [Test] procedure TestCredentialMigrationCreatesNoPlaintextBackup;
    [Test] procedure TestUnavailableProtectedCredentialAfterMoveShowsPortabilityHint;
    [Test] procedure TestMigratedConfigWithUnavailableCredentialKeepsPortabilityHint;
  end;

  [TestFixture]
  TBR03MigrationRecoveryTests = class
  private
    FIsolation: TTestIsolation;
    FPaths: TAppPaths;
  public
    [Setup] procedure SetUp;
    [TearDown] procedure TearDown;
    [Test] procedure TestFailedReloadAfterSuccessKeepsPreviousValues;
    [Test] procedure TestReloadOutcomeDistinguishesUnchangedFromFailure;
    [Test] procedure TestSuccessfulReloadPicksUpChangedValues;
    [Test] procedure TestFirstRunInitializesMissingConfiguration;
    [Test] procedure TestFirstRunCreationFailureReportsLoadFailure;
    [Test] procedure TestAtomicPersistenceFailurePreservesOriginalConfig;
  end;

  { BR07-R1 portability and encoding fixtures (BR07-T01..BR07-T15). The dedicated
    Test.UniWamp.PortableFiles.pas unit is not added here; these tests live in the
    existing suite and keep the BR07-Txx identifiers in their names. }
  [TestFixture]
  TBR07PortableFilesTests = class
  public
    [Test] procedure TestT01AsciiInstallRoot;
    [Test] procedure TestT02SpacesInInstallRoot;
    [Test] procedure TestT03GujaratiUnicodeInstallRoot;
    [Test] procedure TestT04HindiUnicodeInstallRoot;
    [Test] procedure TestT05AccentedUnicodeInstallRoot;
    [Test] procedure TestT06MariaDbConfigPreservesUnicodeInstallRootPaths;
    [Test] procedure TestT07ApacheConfigPreservesUnicodeInstallRootPaths;
    [Test] procedure TestT08PhpConfigPreservesUtf8InstallRootAndSpaces;
    [Test] procedure TestT09GeneratedTemplatesAreBomFreeUtf8;
    [Test] procedure TestT10EnvBatEncoding;
    [Test] procedure TestT11EnvBatNoBom;
    [Test] procedure TestT12EnvBatCrlfLineEndings;
    [Test] procedure TestT13EnvBatPercentCharacters;
    [Test] procedure TestT14EnvBatExclamationMarks;
    [Test] procedure TestT15EnvBatTrailingBackslashes;
    [Test] procedure TestT15bEnvBatEchoLinesQuotePathVariables;
  end;

implementation

uses
  System.JSON,
  System.Classes,
  System.Math,
  Core.UniWamp.Secrets,
  Core.UniWamp.TemplateRenderer,
  Core.UniWamp.AtomicFile;

function HasUtf8Bom(const Bytes: TBytes): Boolean;
begin
  Result := (Length(Bytes) >= 3) and (Bytes[0] = $EF) and (Bytes[1] = $BB) and (Bytes[2] = $BF);
end;

procedure TConfigGeneratorTests.Setup;
var
  TempDir: string;
begin
  TempDir := TPath.Combine(TPath.GetTempPath,
    'UniWampTest-' + Copy(StringReplace(TGuid.NewGuid.ToString, '-', '', [rfReplaceAll]), 2, 16));
  if not TDirectory.Exists(TempDir) then
    TDirectory.CreateDirectory(TempDir);

  FPaths.AppRoot := TempDir;
  FPaths.GeneratedConfigDir := TPath.Combine(TempDir, 'generated');
  FPaths.TemplatesDir := TPath.Combine(TempDir, 'templates');
  FPaths.TmpDir := TPath.Combine(TempDir, 'tmp');
  FPaths.LogsDir := TPath.Combine(TempDir, 'logs');
  FPaths.PhpTemplateFile := TPath.Combine(FPaths.TemplatesDir, 'php.ini.tpl');
  FPaths.ActivePhpIniFile := TPath.Combine(FPaths.GeneratedConfigDir, 'php.ini');

  if not TDirectory.Exists(FPaths.TemplatesDir) then
    TDirectory.CreateDirectory(FPaths.TemplatesDir);
  if not TDirectory.Exists(FPaths.GeneratedConfigDir) then
    TDirectory.CreateDirectory(FPaths.GeneratedConfigDir);

  // Write a basic template
  TFile.WriteAllText(FPaths.PhpTemplateFile, 'display_errors={{DISPLAY_ERRORS}}' + sLineBreak + 'extension_dir="{{PHP_EXT_DIR}}"');

  FConfig := TUniWampConfig.Create;
  FConfig.PhpProfile := 'development';

  FConfigGenerator := TConfigurationGenerator.Create(FPaths, FConfig);
end;

procedure TConfigGeneratorTests.TearDown;
begin
  FConfigGenerator.Free;
  FConfig.Free;
  if TDirectory.Exists(FPaths.AppRoot) then
    TDirectory.Delete(FPaths.AppRoot, True);
end;

procedure TConfigGeneratorTests.TestGeneratePhpConfig;
var
  ResultText: string;
begin
  FConfigGenerator.GeneratePhpConfig('C:\php');

  Assert.IsTrue(FileExists(FPaths.ActivePhpIniFile), 'php.ini should be generated');

  ResultText := TFile.ReadAllText(FPaths.ActivePhpIniFile);
  Assert.Contains(ResultText, 'display_errors=On', 'development profile should display errors');
  Assert.Contains(ResultText, 'extension_dir="C:\php\ext"', 'extension dir should be set correctly');
end;

type
  TOrderLog = class
  public
    Entries: string;
    procedure Add(const Entry: string);
  end;

  TFakeConfigPersistence = class(TObject, IConfigPersistence)
  public
    Succeed: Boolean;
    FailureMessage: string;
    WriteCount: Integer;
    LastFileName: string;
    LastContent: string;
    LastBackupFileName: string;
    OrderLog: TOrderLog;
    constructor Create(ASucceed: Boolean = True;
      const AFailureMessage: string = 'simulated persistence failure');
    function QueryInterface(const IID: TGUID; out Obj): HResult; stdcall;
    function _AddRef: Integer; stdcall;
    function _Release: Integer; stdcall;
    function WriteTextFile(const FileName, Content: string; Encoding: TEncoding;
      const BackupFileName: string; out ErrorMessage: string): Boolean;
  end;

  TMemoryMariaDbSecretStore = class(TObject, IMariaDbSecretStore)
  public
    StoredPassword: string;
    WriteSucceeds: Boolean;
    ReadFails: Boolean;
    ReadbackMismatch: Boolean;
    WriteFailureMessage: string;
    WriteCount: Integer;
    ReadCount: Integer;
    OrderLog: TOrderLog;
    constructor Create;
    function QueryInterface(const IID: TGUID; out Obj): HResult; stdcall;
    function _AddRef: Integer; stdcall;
    function _Release: Integer; stdcall;
    function ReadRootPassword(const Paths: TAppPaths): string;
    function WriteRootPassword(const Paths: TAppPaths; const Password: string;
      out ErrorMessage: string): Boolean;
  end;

const
  BR03LegacyPassword = 'legacy-br03-secret';

procedure TOrderLog.Add(const Entry: string);
begin
  if Entries <> '' then
    Entries := Entries + ';';
  Entries := Entries + Entry;
end;

constructor TFakeConfigPersistence.Create(ASucceed: Boolean;
  const AFailureMessage: string);
begin
  inherited Create;
  Succeed := ASucceed;
  FailureMessage := AFailureMessage;
  OrderLog := nil;
end;

function TFakeConfigPersistence.QueryInterface(const IID: TGUID; out Obj): HResult;
begin
  Pointer(Obj) := nil;
  Result := E_NOINTERFACE;
end;

function TFakeConfigPersistence._AddRef: Integer;
begin
  Result := 1;
end;

function TFakeConfigPersistence._Release: Integer;
begin
  Result := 1;
end;

function TFakeConfigPersistence.WriteTextFile(const FileName, Content: string;
  Encoding: TEncoding; const BackupFileName: string;
  out ErrorMessage: string): Boolean;
begin
  Inc(WriteCount);
  if Assigned(OrderLog) then
    OrderLog.Add('config.write');
  LastFileName := FileName;
  LastContent := Content;
  LastBackupFileName := BackupFileName;
  ErrorMessage := '';
  if not Succeed then
  begin
    ErrorMessage := FailureMessage;
    Exit(False);
  end;
  try
    if (BackupFileName <> '') and TFile.Exists(FileName) then
      TFile.Copy(FileName, BackupFileName, True);
    TFile.WriteAllText(FileName, Content, Encoding);
    Result := True;
  except
    on E: Exception do
    begin
      ErrorMessage := E.Message;
      Result := False;
    end;
  end;
end;

constructor TMemoryMariaDbSecretStore.Create;
begin
  inherited Create;
  StoredPassword := '';
  WriteSucceeds := True;
  ReadFails := False;
  ReadbackMismatch := False;
  WriteFailureMessage := 'simulated protected-store write failure';
  WriteCount := 0;
  ReadCount := 0;
  OrderLog := nil;
end;

function TMemoryMariaDbSecretStore.QueryInterface(const IID: TGUID; out Obj): HResult;
begin
  Pointer(Obj) := nil;
  Result := E_NOINTERFACE;
end;

function TMemoryMariaDbSecretStore._AddRef: Integer;
begin
  Result := 1;
end;

function TMemoryMariaDbSecretStore._Release: Integer;
begin
  Result := 1;
end;

function TMemoryMariaDbSecretStore.ReadRootPassword(const Paths: TAppPaths): string;
begin
  Inc(ReadCount);
  if Assigned(OrderLog) then
    OrderLog.Add('secret.read');
  if ReadFails then
    Exit('');
  if ReadbackMismatch and (WriteCount > 0) then
    Result := StoredPassword + '-mismatch'
  else
    Result := StoredPassword;
end;

function TMemoryMariaDbSecretStore.WriteRootPassword(const Paths: TAppPaths;
  const Password: string; out ErrorMessage: string): Boolean;
begin
  Inc(WriteCount);
  if Assigned(OrderLog) then
    OrderLog.Add('secret.write');
  ErrorMessage := '';
  if not WriteSucceeds then
  begin
    ErrorMessage := WriteFailureMessage;
    Exit(False);
  end;
  StoredPassword := Password;
  Result := True;
end;

procedure BR03PreparePaths(Isolation: TTestIsolation; out Paths: TAppPaths);
begin
  Isolation.ApplyLocalAppDataOverride;
  Isolation.ApplyTempOverride;
  Paths := TAppPaths.Detect;
  Paths.AppRoot := Isolation.RootDir;
  Paths.ConfigDir := Isolation.ChildDir('config');
  Paths.GeneratedConfigDir := TPath.Combine(Paths.ConfigDir, 'generated');
  Paths.AppConfigFile := TPath.Combine(Paths.ConfigDir, 'uniwamp.json');
  Paths.WwwDir := TPath.Combine(Paths.AppRoot, 'www');
  Paths.TmpDir := Isolation.ChildDir('tmp');
  Paths.LogsDir := Isolation.ChildDir('logs');
  TDirectory.CreateDirectory(Paths.WwwDir);
end;

procedure BR03WriteFile(const FileName, Content: string);
begin
  TDirectory.CreateDirectory(TPath.GetDirectoryName(FileName));
  TFile.WriteAllText(FileName, Content, TEncoding.UTF8);
end;

function BR03ReadFile(const FileName: string): string;
begin
  Result := TFile.ReadAllText(FileName, TEncoding.UTF8);
end;

function BR03JsonEscape(const Value: string): string;
begin
  Result := StringReplace(Value, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '\"', [rfReplaceAll]);
end;

function BR03ConfigJson(const Paths: TAppPaths; const Version: Integer;
  const ExtraPairs: string = ''): string;
var
  DocRoot: string;
begin
  DocRoot := TPath.Combine(Paths.WwwDir, 'site');
  Result :=
    '{' +
    '"configVersion":' + IntToStr(Version) + ',' +
    '"httpPort":8080,' +
    '"httpsPort":8443,' +
    '"databasePort":3307,' +
    '"hostName":"localhost",' +
    '"documentRoot":"' + BR03JsonEscape(DocRoot) + '",' +
    '"selectedPhpVersion":"php85",' +
    '"selectedNodeVersion":"node",' +
    '"terminalExePath":"",' +
    '"phpProfile":"development",' +
    '"themeStyleName":"Windows",' +
    '"enableSsl":false,' +
    '"apachePid":0,' +
    '"mariaDbPid":0,' +
    '"apacheRunning":false,' +
    '"mariaDbRunning":false,' +
    '"lastApacheError":"",' +
    '"lastMariaDbError":"",' +
    '"lastHostsSyncStatus":"",' +
    '"apacheEnabledModules":[],' +
    '"phpVersions":["php85"],' +
    '"phpEnabledExtensions":[],' +
    '"phpSettings":{},' +
    '"nodeVersions":["node"],' +
    '"vhosts":[]' +
    ExtraPairs +
    '}';
end;

function BR03WrittenVersion(const Content: string): Integer;
var
  Value: TJSONValue;
  VersionValue: TJSONValue;
begin
  Result := -1;
  Value := TJSONObject.ParseJSONValue(Content);
  if Value = nil then
    Exit;
  try
    if Value is TJSONObject then
    begin
      VersionValue := TJSONObject(Value).GetValue('configVersion');
      if VersionValue is TJSONNumber then
        Result := TJSONNumber(VersionValue).AsInt;
    end;
  finally
    Value.Free;
  end;
end;

function BR03HasTopLevelKey(const Content, Key: string): Boolean;
var
  Value: TJSONValue;
begin
  Result := False;
  Value := TJSONObject.ParseJSONValue(Content);
  if Value = nil then
    Exit;
  try
    if Value is TJSONObject then
      Result := TJSONObject(Value).GetValue(Key) <> nil;
  finally
    Value.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.SetUp;
begin
  FIsolation := TTestIsolation.Create('BR03CC');
  BR03PreparePaths(FIsolation, FPaths);
end;

procedure TBR03ConfigCompatibilityTests.TearDown;
begin
  if FIsolation <> nil then
  begin
    try
      FIsolation.Cleanup;
    finally
      FIsolation.Free;
      FIsolation := nil;
    end;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestCurrentConfigLoadsWithoutMigration;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create;
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Current configuration must not report migration');
    Assert.IsTrue(Config.LoadState = clsCurrent, 'Current configuration should be in clsCurrent state');
    Assert.IsTrue(Config.Writable, 'Current configuration should be writable');
    Assert.AreEqual('', Config.LastMigrationMessage, 'Current configuration should not report a migration message');
    Assert.IsFalse(Config.LastMigrationFailed, 'Current configuration should not report migration failure');
    Assert.AreEqual(0, Fake.WriteCount, 'Current configuration load must not persist anything');
    Assert.AreEqual(8080, Config.HttpPort, 'Current configuration should load httpPort');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Current configuration bytes must be unchanged');
    Assert.AreEqual(0, Store.WriteCount, 'Current configuration load must not mutate credentials');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestLegacyVersionMigrationReportsSuccess;
var
  Config: TUniWampConfig;
  Reloaded: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Fake2: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  Store2: TMemoryMariaDbSecretStore;
  JsonText, SavedText: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion - 1);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Legacy configuration should report that migration was applied');
    Assert.IsTrue(Config.LoadState = clsLegacyMigrated, 'Legacy configuration should be in clsLegacyMigrated state');
    Assert.IsTrue(Config.Writable, 'Migrated configuration should be writable');
    Assert.IsFalse(Config.LastMigrationFailed, 'Successful migration must not report failure');
    Assert.IsTrue(Config.LastMigrationMessage <> '', 'Successful migration should report a message');
    Assert.AreEqual(1, Fake.WriteCount, 'Migrated configuration should be persisted once');
    Assert.AreEqual(CurrentConfigSchemaVersion, BR03WrittenVersion(Fake.LastContent),
      'Persisted configuration should carry the current schema version');
    SavedText := BR03ReadFile(FPaths.AppConfigFile);
    Assert.AreEqual(CurrentConfigSchemaVersion, BR03WrittenVersion(SavedText),
      'On-disk configuration should carry the current schema version');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;

  Fake2 := TFakeConfigPersistence.Create(True);
  Store2 := TMemoryMariaDbSecretStore.Create;
  Reloaded := TUniWampConfig.Create;
  try
    Reloaded.Persistence := Fake2;
    Reloaded.SecretStore := Store2;
    Assert.IsFalse(Reloaded.LoadOrCreate(FPaths), 'Reload of migrated configuration must not report further migration');
    Assert.IsTrue(Reloaded.LoadState = clsCurrent, 'Reloaded migrated configuration should be current');
    Assert.IsTrue(Reloaded.Writable, 'Reloaded migrated configuration should be writable');
    Assert.AreEqual(0, Fake2.WriteCount, 'Reload of migrated configuration must not persist anything');
  finally
    Reloaded.Free;
    Fake2.Free;
    Store2.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestMigrationPersistenceFailureIsDistinguishable;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before, ErrorMessage: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion - 1);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create(False, 'simulated atomic write failure');
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Failed migration persistence must not report success');
    Assert.IsTrue(Config.LoadState = clsLoadFailed, 'Failed migration persistence should use clsLoadFailed');
    Assert.IsTrue(Config.LastMigrationFailed, 'Failed migration persistence should be distinguishable');
    Assert.IsFalse(Config.Writable, 'Failed migration persistence must leave configuration read-only');
    Assert.IsTrue(Config.LoadError <> '', 'Failed migration persistence should expose an error');
    Assert.AreEqual(1, Fake.WriteCount, 'Persistence should be attempted exactly once');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Original configuration bytes must be unchanged');
    Assert.IsFalse(TFile.Exists(FPaths.AppConfigFile + '.bak'), 'Failed persistence must not create a backup');
    ErrorMessage := '';
    Assert.IsFalse(Config.Save(FPaths, ErrorMessage), 'Save must be refused after failed migration persistence');
    Assert.IsTrue(ErrorMessage <> '', 'Refused Save should explain why it was refused');
    Assert.AreEqual(1, Fake.WriteCount, 'Refused Save must not reach persistence');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Refused Save must leave the file unchanged');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestFailedMigrationCanBeRetriedDeterministically;
var
  Config: TUniWampConfig;
  RetryConfig: TUniWampConfig;
  Failing: TFakeConfigPersistence;
  Working: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  Store2: TMemoryMariaDbSecretStore;
  JsonText: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion - 1);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Failing := TFakeConfigPersistence.Create(False);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Failing;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'First attempt should fail cleanly');
    Assert.IsTrue(Config.LoadState = clsLoadFailed, 'First attempt should report clsLoadFailed');
  finally
    Config.Free;
    Failing.Free;
    Store.Free;
  end;

  Working := TFakeConfigPersistence.Create(True);
  Store2 := TMemoryMariaDbSecretStore.Create;
  RetryConfig := TUniWampConfig.Create;
  try
    RetryConfig.Persistence := Working;
    RetryConfig.SecretStore := Store2;
    Assert.IsTrue(RetryConfig.LoadOrCreate(FPaths), 'Retry should apply the migration');
    Assert.IsTrue(RetryConfig.LoadState = clsLegacyMigrated, 'Retry should reach clsLegacyMigrated');
    Assert.IsTrue(RetryConfig.Writable, 'Retried configuration should be writable');
    Assert.AreEqual(1, Working.WriteCount, 'Retry should persist once');
    Assert.AreEqual(CurrentConfigSchemaVersion, BR03WrittenVersion(BR03ReadFile(FPaths.AppConfigFile)),
      'Retry should write the current schema version');
  finally
    RetryConfig.Free;
    Working.Free;
    Store2.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestRelativePathsMigrateUnderAppRoot;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, DocRootToken, VHostsJson: string;
  VHosts: TArray<TVHostEntry>;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  DocRootToken := '"documentRoot":"' + BR03JsonEscape(TPath.Combine(FPaths.WwwDir, 'site')) + '"';
  JsonText := StringReplace(JsonText, DocRootToken, '"documentRoot":"www\\blog"', [rfReplaceAll]);
  VHostsJson := '"vhosts":[{"serverName":"test.local","serverAliases":"","documentRoot":"www\\test",' +
    '"enableSsl":true,"sslCertFile":"ssl\\cert.pem","sslKeyFile":"ssl\\key.pem"}]';
  JsonText := StringReplace(JsonText, '"vhosts":[]', VHostsJson, [rfReplaceAll]);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Relative paths should report migration');
    Assert.IsTrue(Config.LoadState = clsLegacyMigrated, 'Relative path migration should reach clsLegacyMigrated');
    Assert.IsTrue(SameText(Config.DocumentRoot, TPath.Combine(FPaths.AppRoot, 'www\blog')),
      'Document root should resolve against the application root');
    VHosts := Config.VHosts;
    Assert.AreEqual(1, Length(VHosts), 'Expected one vhost');
    Assert.IsTrue(SameText(VHosts[0].DocumentRoot, TPath.Combine(FPaths.AppRoot, 'www\test')),
      'VHost document root should resolve against the application root');
    Assert.IsTrue(SameText(VHosts[0].SslCertFile, TPath.Combine(FPaths.AppRoot, 'ssl\cert.pem')),
      'VHost certificate path should resolve against the application root');
    Assert.IsTrue(SameText(VHosts[0].SslKeyFile, TPath.Combine(FPaths.AppRoot, 'ssl\key.pem')),
      'VHost key path should resolve against the application root');
    Assert.AreEqual(1, Fake.WriteCount, 'Migrated relative paths should be persisted');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestLegacyInstallRootPathsMigrate;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, DocRootToken, OldRoot, SavedText: string;
  VHosts: TArray<TVHostEntry>;
  I: Integer;
  MigratedFound, ExternalFound: Boolean;
begin
  OldRoot := 'C:\OldUniWamp';
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  DocRootToken := '"documentRoot":"' + BR03JsonEscape(TPath.Combine(FPaths.WwwDir, 'site')) + '"';
  JsonText := StringReplace(JsonText, DocRootToken,
    '"documentRoot":"' + BR03JsonEscape(OldRoot + '\www') + '"', [rfReplaceAll]);
  JsonText := StringReplace(JsonText, '"vhosts":[]',
    '"vhosts":[' +
    '{"serverName":"migrated.local","serverAliases":"","documentRoot":"' + BR03JsonEscape(OldRoot + '\www\app') + '",' +
    '"enableSsl":true,"sslCertFile":"' + BR03JsonEscape(OldRoot + '\ssl\cert.pem') + '",' +
    '"sslKeyFile":"' + BR03JsonEscape(OldRoot + '\ssl\key.pem') + '"},' +
    '{"serverName":"external.local","serverAliases":"","documentRoot":"' +
      BR03JsonEscape('D:\ExternalProject\site') + '",' +
    '"enableSsl":false,"sslCertFile":"","sslKeyFile":""}]', [rfReplaceAll]);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Legacy installation root should report migration');
    Assert.IsTrue(Config.LoadState = clsLegacyMigrated, 'Legacy installation root should reach clsLegacyMigrated');
    Assert.IsTrue(SameText(Config.DocumentRoot, TPath.Combine(FPaths.AppRoot, 'www')),
      'Document root should move under the current application root');
    VHosts := Config.VHosts;
    Assert.AreEqual(2, Length(VHosts), 'Expected two vhosts');
    MigratedFound := False;
    ExternalFound := False;
    for I := 0 to Length(VHosts) - 1 do
    begin
      if SameText(VHosts[I].ServerName, 'migrated.local') then
      begin
        MigratedFound := True;
        Assert.IsTrue(SameText(VHosts[I].DocumentRoot, TPath.Combine(FPaths.AppRoot, 'www\app')),
          'Migrated vhost document root should move under the current application root');
        Assert.IsTrue(SameText(VHosts[I].SslCertFile, TPath.Combine(FPaths.AppRoot, 'ssl\cert.pem')),
          'Migrated vhost certificate should move under the current application root');
        Assert.IsTrue(SameText(VHosts[I].SslKeyFile, TPath.Combine(FPaths.AppRoot, 'ssl\key.pem')),
          'Migrated vhost key should move under the current application root');
      end;
      if SameText(VHosts[I].ServerName, 'external.local') then
      begin
        ExternalFound := True;
        Assert.IsTrue(SameText(VHosts[I].DocumentRoot, 'D:\ExternalProject\site'),
          'External project paths must not be rewritten');
      end;
    end;
    Assert.IsTrue(MigratedFound, 'Expected the migrated vhost');
    Assert.IsTrue(ExternalFound, 'Expected the external vhost');
    SavedText := Fake.LastContent;
    Assert.AreEqual(0, Pos('OldUniWamp', SavedText),
      'Persisted configuration must not reference the old installation root');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestFutureSchemaRejectedAndPreserved;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before, ErrorMessage: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion + 1);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Future schema must be rejected');
    Assert.IsTrue(Config.LoadState = clsReadOnlyFutureSchema, 'Future schema should report clsReadOnlyFutureSchema');
    Assert.IsFalse(Config.Writable, 'Future schema configuration must be read-only');
    Assert.IsTrue(Config.LoadError <> '', 'Future schema rejection should expose an error');
    Assert.AreEqual(0, Fake.WriteCount, 'Future schema rejection must not persist anything');
    Assert.AreEqual(0, Store.WriteCount, 'Future schema rejection must not mutate credentials');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Future schema bytes must be unchanged');
    Assert.IsFalse(TFile.Exists(FPaths.AppConfigFile + '.bak'), 'Future schema rejection must not create a backup');
    ErrorMessage := '';
    Assert.IsFalse(Config.Save(FPaths, ErrorMessage), 'Save must be refused for a future-schema configuration');
    Assert.AreEqual(0, Fake.WriteCount, 'Refused Save must not reach persistence');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Future schema bytes must stay unchanged after Save');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestMalformedJsonRejectedAndPreserved;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before, ErrorMessage: string;
begin
  JsonText := '{"configVersion":3,"httpPort":';
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Malformed configuration must be rejected');
    Assert.IsTrue(Config.LoadState = clsRejectedLoad, 'Malformed configuration should report clsRejectedLoad');
    Assert.IsFalse(Config.Writable, 'Malformed configuration must be read-only');
    Assert.IsTrue(Config.LoadError <> '', 'Malformed configuration rejection should expose an error');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Malformed configuration bytes must be unchanged');
    Assert.IsTrue(TFile.Exists(FPaths.AppConfigFile + '.invalid'),
      'Malformed configuration should be copied for recovery');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile + '.invalid'),
      'Recovery copy should match the original bytes');
    Assert.IsFalse(TFile.Exists(FPaths.AppConfigFile + '.bak'), 'Malformed configuration must not create a backup');
    Assert.AreEqual(0, Fake.WriteCount, 'Malformed configuration rejection must not persist anything');
    Assert.AreEqual(0, Store.WriteCount, 'Malformed configuration rejection must not mutate credentials');
    ErrorMessage := '';
    Assert.IsFalse(Config.Save(FPaths, ErrorMessage), 'Save must be refused for a malformed configuration');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Malformed configuration bytes must stay unchanged');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestInvalidConfigVersionRejected;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before, ErrorMessage: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  JsonText := StringReplace(JsonText,
    '"configVersion":' + IntToStr(CurrentConfigSchemaVersion), '"configVersion":"three"', [rfReplaceAll]);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Invalid configVersion must be rejected');
    Assert.IsTrue(Config.LoadState = clsRejectedLoad, 'Invalid configVersion should report clsRejectedLoad');
    Assert.IsFalse(Config.Writable, 'Invalid configVersion configuration must be read-only');
    Assert.IsTrue(Config.LoadError <> '', 'Invalid configVersion rejection should expose an error');
    Assert.AreEqual(0, Fake.WriteCount, 'Invalid configVersion rejection must not persist anything');
    Assert.AreEqual(0, Store.WriteCount, 'Invalid configVersion rejection must not mutate credentials');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Invalid configVersion bytes must be unchanged');
    ErrorMessage := '';
    Assert.IsFalse(Config.Save(FPaths, ErrorMessage), 'Save must be refused for an invalid configVersion');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Invalid configVersion bytes must stay unchanged');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestSetDefaultsDoesNotAuthorizeOverwriteOfExistingFile;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before, ErrorMessage: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion + 1);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Future schema must be rejected');
    Assert.IsFalse(Config.Writable, 'Rejected configuration must be read-only');
    Config.SetDefaults(FPaths);
    Assert.IsFalse(Config.Writable,
      'SetDefaults must not restore writability while an existing configuration file is present');
    ErrorMessage := '';
    Assert.IsFalse(Config.Save(FPaths, ErrorMessage), 'Save must be refused after SetDefaults on an existing file');
    Assert.AreEqual(0, Fake.WriteCount, 'Refused Save must not reach persistence');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Existing configuration bytes must be unchanged');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestSetDefaultsAuthorizesWhenDestinationIsFree;
var
  Config: TUniWampConfig;
begin
  Assert.IsFalse(TFile.Exists(FPaths.AppConfigFile), 'Precondition: no configuration file exists');
  Config := TUniWampConfig.Create;
  try
    Config.SetDefaults(FPaths);
    Assert.IsTrue(Config.Writable,
      'SetDefaults should authorize writing when the destination configuration does not exist');
    Assert.IsTrue(Config.LoadState = clsMissingCreated,
      'SetDefaults should mark a free destination as clsMissingCreated');
  finally
    Config.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestUnknownThemeStylePersistsWithoutMigration;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  JsonText := StringReplace(JsonText, '"themeStyleName":"Windows"', '"themeStyleName":"CustomThemeR1"',
    [rfReplaceAll]);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Unknown theme style must not trigger migration');
    Assert.IsTrue(Config.LoadState = clsCurrent, 'Unknown theme style should stay current');
    Assert.IsTrue(Config.Writable, 'Unknown theme style configuration should remain writable');
    Assert.AreEqual('CustomThemeR1', Config.ThemeStyleName, 'Unknown theme style should persist unchanged');
    Assert.AreEqual(0, Fake.WriteCount, 'Unknown theme style must not trigger persistence');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Unknown theme style bytes must be unchanged');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestInvalidPortAndEmptyFieldsMigrate;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, DocRootToken: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  DocRootToken := '"documentRoot":"' + BR03JsonEscape(TPath.Combine(FPaths.WwwDir, 'site')) + '"';
  JsonText := StringReplace(JsonText, DocRootToken, '"documentRoot":""', [rfReplaceAll]);
  JsonText := StringReplace(JsonText, '"httpPort":8080', '"httpPort":0', [rfReplaceAll]);
  JsonText := StringReplace(JsonText, '"hostName":"localhost"', '"hostName":""', [rfReplaceAll]);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Invalid port and empty fields should report migration');
    Assert.IsTrue(Config.LoadState = clsLegacyMigrated, 'Normalization should reach clsLegacyMigrated');
    Assert.AreEqual(8080, Config.HttpPort, 'Invalid httpPort should be reset to the default');
    Assert.AreEqual('localhost', Config.HostName, 'Empty host name should be reset to the default');
    Assert.IsTrue(SameText(Config.DocumentRoot, FPaths.WwwDir),
      'Empty document root should be reset to the www directory');
    Assert.AreEqual(1, Fake.WriteCount, 'Normalized configuration should be persisted');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestSaveWritesThroughInjectedPersistence;
var
  Config: TUniWampConfig;
  Reloaded: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Fake2: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  Store2: TMemoryMariaDbSecretStore;
  JsonText: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Current configuration should load without migration');
    Config.HttpPort := 8091;
    Assert.IsTrue(Config.Save(FPaths), 'Save should succeed through the injected persistence');
    Assert.AreEqual(1, Fake.WriteCount, 'Save should reach persistence exactly once');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;

  Fake2 := TFakeConfigPersistence.Create(True);
  Store2 := TMemoryMariaDbSecretStore.Create;
  Reloaded := TUniWampConfig.Create;
  try
    Reloaded.Persistence := Fake2;
    Reloaded.SecretStore := Store2;
    Assert.IsFalse(Reloaded.LoadOrCreate(FPaths), 'Saved configuration should reload without migration');
    Assert.IsTrue(Reloaded.LoadState = clsCurrent, 'Reloaded configuration should be current');
    Assert.AreEqual(8091, Reloaded.HttpPort, 'Reloaded configuration should expose the saved httpPort');
  finally
    Reloaded.Free;
    Fake2.Free;
    Store2.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestMissingConfigVersionTreatedAsLegacyMigration;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, SavedText: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  JsonText := StringReplace(JsonText, '"configVersion":' + IntToStr(CurrentConfigSchemaVersion) + ',', '', []);
  Assert.AreEqual(0, Pos('"configVersion"', JsonText), 'Precondition: configVersion field removed');
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Missing configVersion must be treated as legacy migration');
    Assert.IsTrue(Config.LoadState = clsLegacyMigrated,
      'Missing configVersion should reach clsLegacyMigrated');
    Assert.IsTrue(Config.Writable, 'Migrated configuration should be writable');
    Assert.AreEqual(1, Fake.WriteCount, 'Legacy migration should persist exactly once');
    SavedText := BR03ReadFile(FPaths.AppConfigFile);
    Assert.AreEqual(CurrentConfigSchemaVersion, BR03WrittenVersion(SavedText),
      'Migrated configuration should record the current schema version');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestNegativeConfigVersionRejected;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before, ErrorMessage: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  JsonText := StringReplace(JsonText, '"configVersion":' + IntToStr(CurrentConfigSchemaVersion),
    '"configVersion":-1', [rfReplaceAll]);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Negative configVersion must be rejected');
    Assert.IsTrue(Config.LoadState = clsRejectedLoad, 'Negative configVersion should report clsRejectedLoad');
    Assert.IsFalse(Config.Writable, 'Negative configVersion configuration must be read-only');
    Assert.IsTrue(Config.LoadError <> '', 'Negative configVersion rejection should expose an error');
    Assert.AreEqual(0, Fake.WriteCount, 'Negative configVersion rejection must not persist anything');
    Assert.AreEqual(0, Store.WriteCount, 'Negative configVersion rejection must not mutate credentials');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Rejected configuration bytes must be unchanged');
    ErrorMessage := '';
    Assert.IsFalse(Config.Save(FPaths, ErrorMessage), 'Save must be refused for a negative configVersion');
    Assert.AreEqual(0, Fake.WriteCount, 'Refused Save must not reach persistence');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Rejected bytes must stay unchanged after Save');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestInvalidRootStructureRejected;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before, ErrorMessage: string;
begin
  JsonText := '[{"configVersion":' + IntToStr(CurrentConfigSchemaVersion) + '}]';
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Non-object root must be rejected');
    Assert.IsTrue(Config.LoadState = clsRejectedLoad, 'Non-object root should report clsRejectedLoad');
    Assert.IsFalse(Config.Writable, 'Non-object root configuration must be read-only');
    Assert.IsTrue(Config.LoadError <> '', 'Non-object root rejection should expose an error');
    Assert.AreEqual(0, Fake.WriteCount, 'Non-object root rejection must not persist anything');
    Assert.AreEqual(0, Store.WriteCount, 'Non-object root rejection must not mutate credentials');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Rejected configuration bytes must be unchanged');
    Assert.IsTrue(TFile.Exists(FPaths.AppConfigFile + '.invalid'),
      'Non-object root should be copied for recovery');
    ErrorMessage := '';
    Assert.IsFalse(Config.Save(FPaths, ErrorMessage), 'Save must be refused for a non-object root');
    Assert.AreEqual(0, Fake.WriteCount, 'Refused Save must not reach persistence');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Rejected bytes must stay unchanged after Save');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestUnknownFutureFieldsLoadWithoutMigration;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion,
    ',"futureFeature":{"enabled":true},"futureList":[1,2,3]');
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Unknown fields at the current version must not report migration');
    Assert.IsTrue(Config.LoadState = clsCurrent, 'Unknown fields at the current version should report clsCurrent');
    Assert.IsTrue(Config.Writable, 'Current-version configuration with unknown fields should stay writable');
    Assert.AreEqual(8080, Config.HttpPort, 'Known fields should still load');
    Assert.AreEqual(0, Fake.WriteCount, 'Loading unknown fields must not rewrite the file');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Unknown fields must not be discarded on load');
    Assert.IsTrue(BR03HasTopLevelKey(BR03ReadFile(FPaths.AppConfigFile), 'futureFeature'),
      'Unknown field should remain in the untouched file');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestExternalSchemaChangeBeforeSaveIsRefused;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Upgraded, Before, ErrorMessage: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Initial current load must not report migration');
    Assert.IsTrue(Config.Writable, 'Initial current load should be writable');

    Upgraded := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion + 1);
    BR03WriteFile(FPaths.AppConfigFile, Upgraded);
    Before := BR03ReadFile(FPaths.AppConfigFile);
    Config.HttpPort := 8099;
    ErrorMessage := '';
    Assert.IsFalse(Config.Save(FPaths, ErrorMessage),
      'Save must be refused when the on-disk file moved to a newer schema');
    Assert.IsTrue(ErrorMessage <> '', 'Refused Save should explain the schema problem');
    Assert.IsTrue(Config.LoadState = clsRejectedLoad, 'Refused Save should mark the session read-only');
    Assert.IsFalse(Config.Writable, 'Session must be read-only after an external schema change');
    Assert.AreEqual(0, Fake.WriteCount, 'Refused Save must not reach persistence');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Externally upgraded bytes must be unchanged');
    Assert.IsFalse(TFile.Exists(FPaths.AppConfigFile + '.bak'),
      'Refused Save must not create a backup over the newer schema file');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestSetDefaultsCannotAuthorizeSaveAfterRejectedLoads;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  RejectedJson: array[0..2] of string;
  I: Integer;
  Before, ErrorMessage: string;
begin
  RejectedJson[0] := '{"configVersion":3,';
  RejectedJson[1] := '["not-an-object"]';
  RejectedJson[2] := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion + 1);
  for I := 0 to 2 do
  begin
    BR03WriteFile(FPaths.AppConfigFile, RejectedJson[I]);
    Before := BR03ReadFile(FPaths.AppConfigFile);
    Fake := TFakeConfigPersistence.Create(True);
    Store := TMemoryMariaDbSecretStore.Create;
    Config := TUniWampConfig.Create;
    try
      Config.Persistence := Fake;
      Config.SecretStore := Store;
      Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Rejected load case must not succeed');
      Assert.IsFalse(Config.Writable, 'Rejected load case must be read-only');
      Config.SetDefaults(FPaths);
      Assert.IsFalse(Config.Writable,
        'SetDefaults must not authorize overwriting an existing rejected configuration file');
      ErrorMessage := '';
      Assert.IsFalse(Config.Save(FPaths, ErrorMessage),
        'Save must stay refused after SetDefaults on a rejected load');
      Assert.AreEqual(0, Fake.WriteCount, 'Refused Save must not reach persistence');
      Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Rejected configuration bytes must be unchanged');
    finally
      Config.Free;
      Fake.Free;
      Store.Free;
    end;
  end;
end;

procedure TBR03CredentialMigrationTests.SetUp;
begin
  FIsolation := TTestIsolation.Create('BR03Cred');
  BR03PreparePaths(FIsolation, FPaths);
end;

procedure TBR03CredentialMigrationTests.TearDown;
begin
  if FIsolation <> nil then
  begin
    try
      FIsolation.Cleanup;
    finally
      FIsolation.Free;
      FIsolation := nil;
    end;
  end;
end;

procedure TBR03CredentialMigrationTests.TestLegacyCredentialMigratedToProtectedStore;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, SavedText: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion,
    ',"mariaDbRootPassword":"' + BR03LegacyPassword + '"');
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Legacy credential migration should report migration applied');
    Assert.IsTrue(Config.LoadState = clsLegacyMigrated, 'Legacy credential migration should reach clsLegacyMigrated');
    Assert.IsTrue(Config.Writable, 'Migrated configuration should be writable');
    Assert.IsFalse(Config.LastMigrationFailed, 'Successful credential migration must not report failure');
    Assert.IsTrue(Config.LastMigrationMessage <> '', 'Successful credential migration should report a message');
    Assert.AreEqual(BR03LegacyPassword, Store.StoredPassword,
      'Legacy password should move into the protected store');
    Assert.AreEqual(1, Store.WriteCount, 'Protected store should be written exactly once');
    Assert.AreEqual(BR03LegacyPassword, Config.MariaDbRootPassword,
      'Configuration should expose the migrated password');
    Assert.AreEqual(1, Fake.WriteCount, 'Configuration should be persisted exactly once');
    Assert.AreEqual(0, Pos(BR03LegacyPassword, Fake.LastContent),
      'Persisted configuration must not contain the plaintext password');
    Assert.IsFalse(BR03HasTopLevelKey(Fake.LastContent, 'mariaDbRootPassword'),
      'Persisted configuration must not keep the legacy password field');
    SavedText := BR03ReadFile(FPaths.AppConfigFile);
    Assert.AreEqual(0, Pos(BR03LegacyPassword, SavedText),
      'On-disk configuration must not contain the plaintext password');
    Assert.IsFalse(BR03HasTopLevelKey(SavedText, 'mariaDbRootPassword'),
      'On-disk configuration must not keep the legacy password field');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03CredentialMigrationTests.TestProtectedStoreWriteFailureLeavesConfigRecoverable;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before, ErrorMessage: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion,
    ',"mariaDbRootPassword":"' + BR03LegacyPassword + '"');
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Store.WriteSucceeds := False;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Failed protected-store write must not report success');
    Assert.IsTrue(Config.LoadState = clsLegacyMigrationRequired,
      'Failed credential migration should report clsLegacyMigrationRequired');
    Assert.IsTrue(Config.LastMigrationFailed, 'Failed credential migration should be distinguishable');
    Assert.IsFalse(Config.Writable, 'Failed credential migration must leave configuration read-only');
    Assert.IsTrue(Config.LoadError <> '', 'Failed credential migration should expose an error');
    Assert.AreEqual('', Store.StoredPassword, 'Protected store must remain empty after a failed write');
    Assert.AreEqual(1, Store.WriteCount, 'Protected store write should be attempted exactly once');
    Assert.AreEqual(0, Fake.WriteCount, 'Configuration must not be rewritten when the credential was not stored');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Original configuration must remain recoverable');
    Assert.IsFalse(TFile.Exists(FPaths.AppConfigFile + '.bak'), 'Failed credential migration must not create a backup');
    ErrorMessage := '';
    Assert.IsFalse(Config.Save(FPaths, ErrorMessage), 'Save must be refused after a failed credential migration');
    Assert.AreEqual(0, Fake.WriteCount, 'Refused Save must not reach persistence');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Refused Save must leave the file unchanged');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03CredentialMigrationTests.TestProtectedStoreReadFailureFailsSafely;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion,
    ',"mariaDbRootPassword":"' + BR03LegacyPassword + '"');
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Store.StoredPassword := 'existing-protected-secret';
  Store.ReadFails := True;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Protected-store read failure must not report success');
    Assert.IsTrue(Config.LoadState = clsLegacyMigrationRequired,
      'Protected-store read failure should report clsLegacyMigrationRequired');
    Assert.IsTrue(Config.LastMigrationFailed, 'Protected-store read failure should be distinguishable');
    Assert.IsFalse(Config.Writable, 'Protected-store read failure must leave configuration read-only');
    Assert.IsTrue(Config.LoadError <> '', 'Protected-store read failure should expose an error');
    Assert.AreEqual(2, Store.ReadCount, 'Protected store should be read for resolution and readback');
    Assert.AreEqual(1, Store.WriteCount, 'Protected store write should be attempted once');
    Assert.AreEqual(0, Fake.WriteCount, 'Configuration must not be rewritten when readback failed');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Original configuration must remain recoverable');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03CredentialMigrationTests.TestReadbackMismatchFailsMigrationSafely;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion,
    ',"mariaDbRootPassword":"' + BR03LegacyPassword + '"');
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Store.ReadbackMismatch := True;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Readback mismatch must not report success');
    Assert.IsTrue(Config.LoadState = clsLegacyMigrationRequired,
      'Readback mismatch should report clsLegacyMigrationRequired');
    Assert.IsTrue(Config.LastMigrationFailed, 'Readback mismatch should be distinguishable');
    Assert.IsFalse(Config.Writable, 'Readback mismatch must leave configuration read-only');
    Assert.IsTrue(Config.LoadError <> '', 'Readback mismatch should expose an error');
    Assert.AreEqual(1, Store.WriteCount, 'Protected store write should be attempted once');
    Assert.AreEqual(0, Fake.WriteCount, 'Configuration must not be rewritten after a readback mismatch');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Original configuration must remain recoverable');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03CredentialMigrationTests.TestMatchingExistingCredentialRemovesPlaintext;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, SavedText: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion,
    ',"mariaDbRootPassword":"' + BR03LegacyPassword + '"');
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Store.StoredPassword := BR03LegacyPassword;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Matching credential migration should report migration applied');
    Assert.IsTrue(Config.LoadState = clsLegacyMigrated, 'Matching credential should reach clsLegacyMigrated');
    Assert.IsFalse(Config.LastMigrationFailed, 'Matching existing credential must not report failure');
    Assert.IsTrue(Config.Writable, 'Matching existing credential configuration should be writable');
    Assert.IsTrue(Store.ReadCount >= 1, 'Protected store should be consulted for an existing credential');
    Assert.AreEqual(0, Store.WriteCount, 'Matching existing credential must not be rewritten');
    Assert.AreEqual(1, Fake.WriteCount, 'Configuration should be rewritten once to remove the plaintext copy');
    Assert.AreEqual(BR03LegacyPassword, Config.MariaDbRootPassword, 'Password should remain available in memory');
    SavedText := BR03ReadFile(FPaths.AppConfigFile);
    Assert.AreEqual(0, Pos(BR03LegacyPassword, SavedText),
      'On-disk configuration must not contain the plaintext password');
    Assert.IsFalse(BR03HasTopLevelKey(SavedText, 'mariaDbRootPassword'),
      'On-disk configuration must not keep the legacy password field');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03CredentialMigrationTests.TestConflictingExistingCredentialKeepsProtectedValue;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, SavedText: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion,
    ',"mariaDbRootPassword":"' + BR03LegacyPassword + '"');
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Store.StoredPassword := 'existing-protected-secret';
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Conflicting credential migration should report migration applied');
    Assert.IsTrue(Config.LoadState = clsLegacyMigrated, 'Conflicting credential should reach clsLegacyMigrated');
    Assert.IsFalse(Config.LastMigrationFailed, 'Conflicting existing credential must not report failure');
    Assert.IsTrue(Config.Writable, 'Conflicting credential configuration should be writable');
    Assert.AreEqual(0, Store.WriteCount, 'Conflicting existing credential must not be overwritten');
    Assert.AreEqual('existing-protected-secret', Config.MariaDbRootPassword,
      'Protected credential value should be kept over the legacy plaintext value');
    Assert.Contains(Config.LastMigrationMessage, 'differed',
      'Conflicting credential migration should be explained');
    SavedText := BR03ReadFile(FPaths.AppConfigFile);
    Assert.AreEqual(0, Pos(BR03LegacyPassword, SavedText),
      'On-disk configuration must not contain the plaintext password');
    Assert.IsFalse(BR03HasTopLevelKey(SavedText, 'mariaDbRootPassword'),
      'On-disk configuration must not keep the legacy password field');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03CredentialMigrationTests.TestCredentialMigrationThenPersistenceFailureRecovers;
var
  Config: TUniWampConfig;
  RetryConfig: TUniWampConfig;
  Failing: TFakeConfigPersistence;
  Working: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Before, SavedText: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion,
    ',"mariaDbRootPassword":"' + BR03LegacyPassword + '"');
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Failing := TFakeConfigPersistence.Create(False, 'simulated atomic write failure');
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Failing;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths),
      'Credential migration with failed persistence must not report success');
    Assert.IsTrue(Config.LoadState = clsLoadFailed,
      'Credential migration with failed persistence should report clsLoadFailed');
    Assert.IsTrue(Config.LastMigrationFailed, 'Credential migration with failed persistence should be distinguishable');
    Assert.IsFalse(Config.Writable, 'Failed configuration write must leave configuration read-only');
    Assert.IsTrue(Config.LoadError <> '', 'Failed configuration write should expose an error');
    Assert.AreEqual(BR03LegacyPassword, Store.StoredPassword,
      'Credential should already be protected before the configuration write failed');
    Assert.AreEqual(1, Store.WriteCount, 'Protected store should be written once');
    Assert.AreEqual(1, Failing.WriteCount, 'Configuration persistence should be attempted once');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Original configuration must remain recoverable');
    Assert.IsFalse(TFile.Exists(FPaths.AppConfigFile + '.bak'),
      'Failed configuration persistence must not create a backup');
  finally
    Config.Free;
    Failing.Free;
  end;

  Working := TFakeConfigPersistence.Create(True);
  RetryConfig := TUniWampConfig.Create;
  try
    RetryConfig.Persistence := Working;
    RetryConfig.SecretStore := Store;
    Assert.IsTrue(RetryConfig.LoadOrCreate(FPaths), 'Retry should complete the interrupted migration');
    Assert.IsTrue(RetryConfig.LoadState = clsLegacyMigrated, 'Retry should reach clsLegacyMigrated');
    Assert.IsFalse(RetryConfig.LastMigrationFailed, 'Retry should not report migration failure');
    Assert.IsTrue(RetryConfig.Writable, 'Retried configuration should be writable');
    Assert.AreEqual(1, Store.WriteCount, 'Retry must not rewrite the already-protected credential');
    Assert.AreEqual(1, Working.WriteCount, 'Retry should persist the configuration once');
    SavedText := BR03ReadFile(FPaths.AppConfigFile);
    Assert.AreEqual(0, Pos(BR03LegacyPassword, SavedText),
      'Retry must remove the plaintext copy from the configuration');
    Assert.IsFalse(BR03HasTopLevelKey(SavedText, 'mariaDbRootPassword'),
      'Retry must remove the legacy password field');
  finally
    RetryConfig.Free;
    Working.Free;
    Store.Free;
  end;
end;

procedure TBR03CredentialMigrationTests.TestSaveNeverWritesProtectedPasswordInPlaintext;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion,
    ',"mariaDbRootPassword":"' + BR03LegacyPassword + '"');
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Setup migration should succeed');
    Config.HttpPort := 8093;
    Assert.IsTrue(Config.Save(FPaths), 'Save after migration should succeed');
    Assert.AreEqual(2, Fake.WriteCount, 'Save should request persistence again');
    Assert.AreEqual(0, Pos(BR03LegacyPassword, Fake.LastContent),
      'Save must not write the protected password in plaintext');
    Assert.IsFalse(BR03HasTopLevelKey(Fake.LastContent, 'mariaDbRootPassword'),
      'Save must not reintroduce the legacy password field');
    Assert.AreEqual(1, Store.WriteCount, 'Save must not rewrite the protected credential');
    Assert.AreEqual(BR03LegacyPassword, Store.StoredPassword, 'Protected credential must stay intact');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03CredentialMigrationTests.TestCredentialMigrationOperationOrder;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  Log: TOrderLog;
  JsonText: string;
begin
  Log := TOrderLog.Create;
  try
    JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion,
      ',"mariaDbRootPassword":"' + BR03LegacyPassword + '"');
    BR03WriteFile(FPaths.AppConfigFile, JsonText);
    Fake := TFakeConfigPersistence.Create(True);
    Store := TMemoryMariaDbSecretStore.Create;
    Fake.OrderLog := Log;
    Store.OrderLog := Log;
    Config := TUniWampConfig.Create;
    try
      Config.Persistence := Fake;
      Config.SecretStore := Store;
      Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Credential migration should succeed');
      Assert.AreEqual('secret.read;secret.write;secret.read;config.write', Log.Entries,
        'Migration must read existing state, write the credential, verify readback, then persist config');
    finally
      Config.Free;
      Fake.Free;
      Store.Free;
    end;

    Log.Entries := '';
    BR03WriteFile(FPaths.AppConfigFile, JsonText);
    Fake := TFakeConfigPersistence.Create(True);
    Store := TMemoryMariaDbSecretStore.Create;
    Fake.OrderLog := Log;
    Store.OrderLog := Log;
    Store.StoredPassword := BR03LegacyPassword;
    Config := TUniWampConfig.Create;
    try
      Config.Persistence := Fake;
      Config.SecretStore := Store;
      Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Migration with matching protected credential should succeed');
      Assert.AreEqual('secret.read;config.write', Log.Entries,
        'Existing protected credential must not be rewritten; config is persisted after validation');
    finally
      Config.Free;
      Fake.Free;
      Store.Free;
    end;
  finally
    Log.Free;
  end;
end;

procedure TBR03MigrationRecoveryTests.SetUp;
begin
  FIsolation := TTestIsolation.Create('BR03Rec');
  BR03PreparePaths(FIsolation, FPaths);
end;

procedure TBR03MigrationRecoveryTests.TearDown;
begin
  if FIsolation <> nil then
  begin
    try
      FIsolation.Cleanup;
    finally
      FIsolation.Free;
      FIsolation := nil;
    end;
  end;
end;

procedure TBR03MigrationRecoveryTests.TestFailedReloadAfterSuccessKeepsPreviousValues;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, BadJson, BadBefore, ErrorMessage, ExpectedDocRoot: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  JsonText := StringReplace(JsonText, '"httpPort":8080', '"httpPort":8095', [rfReplaceAll]);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  ExpectedDocRoot := TPath.Combine(FPaths.WwwDir, 'site');
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Initial load should not report migration');
    Assert.IsTrue(Config.Writable, 'Initial load should be writable');
    Assert.AreEqual(8095, Config.HttpPort, 'Initial load should expose the configured httpPort');

    BadJson := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion + 1);
    BR03WriteFile(FPaths.AppConfigFile, BadJson);
    BadBefore := BR03ReadFile(FPaths.AppConfigFile);
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Failed reload must not report success or migration');
    Assert.IsTrue(Config.LoadState = clsReadOnlyFutureSchema, 'Failed reload should expose its rejection state');
    Assert.IsFalse(Config.Writable, 'Failed reload must leave the configuration read-only');
    Assert.IsTrue(Config.LoadError <> '', 'Failed reload should expose an error');
    Assert.AreEqual(8095, Config.HttpPort, 'Failed reload must not fall back to defaults');
    Assert.AreEqual('localhost', Config.HostName, 'Failed reload must keep previous values');
    Assert.IsTrue(SameText(ExpectedDocRoot, Config.DocumentRoot),
      'Failed reload must keep the previous document root');
    Assert.AreEqual(BadBefore, BR03ReadFile(FPaths.AppConfigFile), 'Failed reload must not alter the rejected file');
    ErrorMessage := '';
    Assert.IsFalse(Config.Save(FPaths, ErrorMessage), 'Save must be refused after a failed reload');
    Assert.AreEqual(0, Fake.WriteCount, 'Refused Save after failed reload must not reach persistence');
    Assert.AreEqual(BadBefore, BR03ReadFile(FPaths.AppConfigFile), 'Rejected file bytes must stay unchanged');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03MigrationRecoveryTests.TestReloadOutcomeDistinguishesUnchangedFromFailure;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Initial current load must not report migration');
    Assert.IsTrue(Config.LoadState = clsCurrent, 'Initial current load should be current');
    Assert.IsTrue(Config.Writable, 'Initial current load should be writable');
    Assert.AreEqual('', Config.LoadError, 'Initial current load should not report an error');

    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Unchanged reload must not report migration');
    Assert.IsTrue(Config.LoadState = clsCurrent, 'Unchanged reload should stay current');
    Assert.IsTrue(Config.Writable, 'Unchanged reload should stay writable');
    Assert.AreEqual('', Config.LoadError, 'Unchanged configuration load must not report an error');
    Assert.AreEqual(0, Fake.WriteCount, 'Unchanged reload must not persist anything');

    BR03WriteFile(FPaths.AppConfigFile, '{"configVersion":3,');
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Failed reload must not report success');
    Assert.IsTrue(Config.LoadState = clsRejectedLoad, 'Failed reload should report clsRejectedLoad');
    Assert.IsFalse(Config.Writable, 'Failed reload must not remain writable');
    Assert.IsTrue(Config.LoadError <> '', 'Failed reload must be distinguishable from an unchanged load');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03MigrationRecoveryTests.TestSuccessfulReloadPicksUpChangedValues;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, Changed: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Initial load should not report migration');
    Assert.AreEqual(8080, Config.HttpPort, 'Initial load should expose httpPort');

    Changed := StringReplace(JsonText, '"httpPort":8080', '"httpPort":8092', [rfReplaceAll]);
    BR03WriteFile(FPaths.AppConfigFile, Changed);
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Reload of a changed current configuration must not report migration');
    Assert.IsTrue(Config.LoadState = clsCurrent, 'Reloaded configuration should be current');
    Assert.IsTrue(Config.Writable, 'Reloaded configuration should be writable');
    Assert.AreEqual(8092, Config.HttpPort, 'Reload should pick up the changed value');
    Assert.AreEqual(0, Fake.WriteCount, 'Reload of a current configuration must not persist anything');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03MigrationRecoveryTests.TestFirstRunInitializesMissingConfiguration;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
begin
  Assert.IsFalse(TFile.Exists(FPaths.AppConfigFile), 'Precondition: no configuration file exists');
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsTrue(Config.LoadOrCreate(FPaths), 'First run should report that it initialized the configuration');
    Assert.IsTrue(Config.LoadState = clsMissingCreated, 'First run should reach clsMissingCreated');
    Assert.IsTrue(Config.Writable, 'First run configuration should be writable');
    Assert.AreEqual(1, Fake.WriteCount, 'First run should persist the initial configuration once');
    Assert.IsTrue(TFile.Exists(FPaths.AppConfigFile), 'First run should leave a configuration file on disk');
    Assert.AreEqual(CurrentConfigSchemaVersion, BR03WrittenVersion(Fake.LastContent),
      'First run should write the current schema version');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03MigrationRecoveryTests.TestFirstRunCreationFailureReportsLoadFailure;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
begin
  Assert.IsFalse(TFile.Exists(FPaths.AppConfigFile), 'Precondition: no configuration file exists');
  Fake := TFakeConfigPersistence.Create(False, 'simulated first-run write failure');
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Failed first-run creation must not report success');
    Assert.IsTrue(Config.LoadState = clsLoadFailed, 'Failed first-run creation should report clsLoadFailed');
    Assert.IsFalse(Config.Writable, 'Failed first-run creation must leave configuration read-only');
    Assert.IsTrue(Config.LoadError <> '', 'Failed first-run creation should expose an error');
    Assert.AreEqual(1, Fake.WriteCount, 'First-run creation should attempt persistence once');
    Assert.IsFalse(TFile.Exists(FPaths.AppConfigFile),
      'Failed first-run creation must not leave a configuration file');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03MigrationRecoveryTests.TestAtomicPersistenceFailurePreservesOriginalConfig;
var
  Config: TUniWampConfig;
  Reloaded: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Fake2: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  Store2: TMemoryMariaDbSecretStore;
  JsonText, Before, ErrorMessage: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Initial load should not report migration');
    Assert.IsTrue(Config.Writable, 'Initial load should be writable');
    Config.HttpPort := 8098;
    Fake.Succeed := False;
    Fake.FailureMessage := 'simulated atomic replacement failure';
    ErrorMessage := '';
    Assert.IsFalse(Config.Save(FPaths, ErrorMessage), 'Save should fail when atomic persistence fails');
    Assert.IsTrue(ErrorMessage <> '', 'Failed Save should report an error');
    Assert.AreEqual(1, Fake.WriteCount, 'Failed Save should reach persistence once');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Failed Save must preserve the original configuration');
    Assert.IsTrue(Config.Writable, 'Failed Save should leave the session able to retry');
    Fake.Succeed := True;
    Assert.IsTrue(Config.Save(FPaths), 'Retry Save should succeed once persistence is available');
    Assert.AreEqual(2, Fake.WriteCount, 'Retry Save should reach persistence a second time');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;

  Fake2 := TFakeConfigPersistence.Create(True);
  Store2 := TMemoryMariaDbSecretStore.Create;
  Reloaded := TUniWampConfig.Create;
  try
    Reloaded.Persistence := Fake2;
    Reloaded.SecretStore := Store2;
    Assert.IsFalse(Reloaded.LoadOrCreate(FPaths), 'Saved configuration should reload without migration');
    Assert.IsTrue(Reloaded.LoadState = clsCurrent, 'Reloaded configuration should be current');
    Assert.AreEqual(8098, Reloaded.HttpPort, 'Reloaded configuration should expose the saved value');
  finally
    Reloaded.Free;
    Fake2.Free;
    Store2.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestUnicodeAndSpaceInstallRootPathsMigrate;
var
  Config: TUniWampConfig;
  Reloaded: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Fake2: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  Store2: TMemoryMariaDbSecretStore;
  Paths: TAppPaths;
  OldRoot, UnicodeRoot, DocRootToken, JsonText: string;
  VHosts: TArray<TVHostEntry>;
begin
  OldRoot := 'C:\Ancien Uni Wamp ' + Chr($00E9);
  UnicodeRoot := TPath.Combine(FIsolation.RootDir, 'Uni Wamp Caf' + Chr($00E9));
  Paths := FPaths;
  Paths.AppRoot := UnicodeRoot;
  Paths.ConfigDir := TPath.Combine(UnicodeRoot, 'config');
  Paths.GeneratedConfigDir := TPath.Combine(Paths.ConfigDir, 'generated');
  Paths.AppConfigFile := TPath.Combine(Paths.ConfigDir, 'uniwamp.json');
  Paths.WwwDir := TPath.Combine(UnicodeRoot, 'www');
  Paths.TmpDir := TPath.Combine(UnicodeRoot, 'tmp');
  Paths.LogsDir := TPath.Combine(UnicodeRoot, 'logs');
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion - 1);
  DocRootToken := '"documentRoot":"' + BR03JsonEscape(TPath.Combine(FPaths.WwwDir, 'site')) + '"';
  JsonText := StringReplace(JsonText, DocRootToken,
    '"documentRoot":"' + BR03JsonEscape(OldRoot + '\www') + '"', [rfReplaceAll]);
  JsonText := StringReplace(JsonText, '"vhosts":[]',
    '"vhosts":[{"serverName":"unicode.local","serverAliases":"","documentRoot":"' +
    BR03JsonEscape(OldRoot + '\www\app') +
    '","enableSsl":false,"sslCertFile":"","sslKeyFile":""}]', [rfReplaceAll]);
  BR03WriteFile(Paths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsTrue(Config.LoadOrCreate(Paths), 'Unicode root should report migration');
    Assert.IsTrue(Config.LoadState = clsLegacyMigrated, 'Unicode root should reach clsLegacyMigrated');
    Assert.IsTrue(SameText(Config.DocumentRoot, TPath.Combine(UnicodeRoot, 'www')),
      'Document root should move under the Unicode/space application root');
    VHosts := Config.VHosts;
    Assert.AreEqual(1, Length(VHosts), 'Expected one migrated vhost');
    Assert.IsTrue(SameText(VHosts[0].DocumentRoot, TPath.Combine(UnicodeRoot, 'www\app')),
      'Vhost document root should move under the Unicode/space application root');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
  Fake2 := TFakeConfigPersistence.Create(True);
  Store2 := TMemoryMariaDbSecretStore.Create;
  Reloaded := TUniWampConfig.Create;
  try
    Reloaded.Persistence := Fake2;
    Reloaded.SecretStore := Store2;
    Assert.IsFalse(Reloaded.LoadOrCreate(Paths), 'Reloaded Unicode config should be current');
    Assert.IsTrue(Reloaded.LoadState = clsCurrent, 'Reloaded Unicode config should reach clsCurrent');
    Assert.IsTrue(SameText(Reloaded.DocumentRoot, TPath.Combine(UnicodeRoot, 'www')),
      'Reloaded Unicode document root should round-trip');
    VHosts := Reloaded.VHosts;
    Assert.AreEqual(1, Length(VHosts), 'Reloaded Unicode config should keep one vhost');
    Assert.IsTrue(SameText(VHosts[0].DocumentRoot, TPath.Combine(UnicodeRoot, 'www\app')),
      'Reloaded Unicode vhost path should round-trip');
  finally
    Reloaded.Free;
    Fake2.Free;
    Store2.Free;
  end;
end;

procedure TBR03ConfigCompatibilityTests.TestExternalWwwPathsPreserved;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  OldRoot, DocRootToken, JsonText, SavedText: string;
  VHosts: TArray<TVHostEntry>;
  I: Integer;
  GenuineFound, ExactWwwFound, NestedWwwFound: Boolean;
begin
  OldRoot := 'C:\OldUniWamp';
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  DocRootToken := '"documentRoot":"' + BR03JsonEscape(TPath.Combine(FPaths.WwwDir, 'site')) + '"';
  JsonText := StringReplace(JsonText, DocRootToken,
    '"documentRoot":"' + BR03JsonEscape(OldRoot + '\www') + '"', [rfReplaceAll]);
  JsonText := StringReplace(JsonText, '"vhosts":[]',
    '"vhosts":[' +
    '{"serverName":"genuine.local","serverAliases":"","documentRoot":"' + BR03JsonEscape(OldRoot + '\www\app') + '",' +
    '"enableSsl":false,"sslCertFile":"","sslKeyFile":""},' +
    '{"serverName":"exact-www.local","serverAliases":"","documentRoot":"' + BR03JsonEscape('D:\ExternalProject\www') + '",' +
    '"enableSsl":false,"sslCertFile":"","sslKeyFile":""},' +
    '{"serverName":"nested-www.local","serverAliases":"","documentRoot":"' + BR03JsonEscape('D:\ExternalProject\www\site') + '",' +
    '"enableSsl":false,"sslCertFile":"","sslKeyFile":""}]', [rfReplaceAll]);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Legacy installation root should report migration');
    Assert.IsTrue(SameText(Config.DocumentRoot, TPath.Combine(FPaths.AppRoot, 'www')),
      'Canonical document root should move under the current application root');
    VHosts := Config.VHosts;
    Assert.AreEqual(3, Length(VHosts), 'Expected three vhosts');
    GenuineFound := False;
    ExactWwwFound := False;
    NestedWwwFound := False;
    for I := 0 to Length(VHosts) - 1 do
    begin
      if SameText(VHosts[I].ServerName, 'genuine.local') then
      begin
        GenuineFound := True;
        Assert.IsTrue(SameText(VHosts[I].DocumentRoot, TPath.Combine(FPaths.AppRoot, 'www\app')),
          'Genuine legacy vhost should move under the current root');
      end
      else if SameText(VHosts[I].ServerName, 'exact-www.local') then
      begin
        ExactWwwFound := True;
        Assert.IsTrue(SameText(VHosts[I].DocumentRoot, 'D:\ExternalProject\www'),
          'External www vhost must not be rewritten');
      end
      else if SameText(VHosts[I].ServerName, 'nested-www.local') then
      begin
        NestedWwwFound := True;
        Assert.IsTrue(SameText(VHosts[I].DocumentRoot, 'D:\ExternalProject\www\site'),
          'External nested www vhost must not be rewritten');
      end;
    end;
    Assert.IsTrue(GenuineFound, 'Expected genuine vhost');
    Assert.IsTrue(ExactWwwFound, 'Expected exact external www vhost');
    Assert.IsTrue(NestedWwwFound, 'Expected nested external www vhost');
    SavedText := Fake.LastContent;
    Assert.IsTrue(Pos('D:\\ExternalProject\\www', SavedText) > 0,
      'Saved configuration should preserve external www paths');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03CredentialMigrationTests.TestCredentialMigrationCreatesNoPlaintextBackup;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  Store: TMemoryMariaDbSecretStore;
  JsonText, SavedText, BackupText, BackupFile: string;
begin
  BackupFile := FPaths.AppConfigFile + '.bak';
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion,
    ',"mariaDbRootPassword":"' + BR03LegacyPassword + '"');
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  BR03WriteFile(BackupFile, JsonText);
  Fake := TFakeConfigPersistence.Create(True);
  Store := TMemoryMariaDbSecretStore.Create;
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Config.SecretStore := Store;
    Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Legacy credential migration should report migration');
    Assert.AreEqual('', Fake.LastBackupFileName, 'Credential migration must not request a backup');
    Assert.IsFalse(TFile.Exists(BackupFile), 'Stale plaintext backup must be removed after migration');
    SavedText := Fake.LastContent;
    Assert.AreEqual(0, Pos(BR03LegacyPassword, SavedText), 'Saved config must not contain the legacy password');
    Assert.IsTrue(Config.Save(FPaths), 'Save after migration should succeed');
    Assert.AreEqual(BackupFile, Fake.LastBackupFileName, 'Normal save after migration should rotate the sanitized backup');
    Assert.IsTrue(TFile.Exists(BackupFile), 'Sanitized backup should exist after normal save');
    BackupText := BR03ReadFile(BackupFile);
    Assert.AreEqual(0, Pos(BR03LegacyPassword, BackupText), 'Backup after migration must not contain the legacy password');
    Assert.IsFalse(BR03HasTopLevelKey(BackupText, 'mariaDbRootPassword'),
      'Backup after migration must not contain the legacy credential key');
  finally
    Config.Free;
    Fake.Free;
    Store.Free;
  end;
end;

procedure TBR03CredentialMigrationTests.TestUnavailableProtectedCredentialAfterMoveShowsPortabilityHint;
var
  Config: TUniWampConfig;
  JsonText, Before, SecretDir, DataFile, MarkerFile, RootHash: string;
  SecretBytes: TBytes;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  Before := BR03ReadFile(FPaths.AppConfigFile);
  // Protected data lives under LOCALAPPDATA; the install marker lives in the
  // portable config directory (see Core.UniWamp.Secrets).
  SecretDir := TPath.Combine(GetEnvironmentVariable('LOCALAPPDATA'), 'UniWamp\secrets');
  TDirectory.CreateDirectory(SecretDir);
  TDirectory.CreateDirectory(TPath.Combine(FPaths.ConfigDir, 'secrets'));
  RootHash := THashSHA2.GetHashString(LowerCase(ExpandFileName(FPaths.AppRoot)));
  DataFile := TPath.Combine(SecretDir, RootHash + '.dat');
  MarkerFile := TPath.Combine(TPath.Combine(FPaths.ConfigDir, 'secrets'), 'install.hash');
  SecretBytes := TBytes.Create($00, $01, $02, $03, $04, $05);
  TFile.WriteAllBytes(DataFile, SecretBytes);
  TFile.WriteAllText(MarkerFile, RootHash, TEncoding.ASCII);
  Config := TUniWampConfig.Create;
  try
    Assert.IsFalse(Config.LoadOrCreate(FPaths), 'Current configuration should not report migration');
    Assert.IsTrue(Config.LoadState = clsCurrent, 'Current configuration should reach clsCurrent');
    Assert.AreEqual('', Config.MariaDbRootPassword, 'Undecryptable protected credential should be unavailable');
    Assert.IsTrue(Pos('re-enter the MariaDB root password', Config.LastMigrationMessage) > 0,
      'Unavailable protected credential should expose the portability hint');
    Assert.AreEqual(Before, BR03ReadFile(FPaths.AppConfigFile), 'Unavailable credential must not rewrite configuration');
    Assert.IsFalse(TFile.Exists(FPaths.AppConfigFile + '.bak'), 'Unavailable credential must not create a backup');
    Assert.IsTrue(TFile.Exists(DataFile), 'Unavailable credential file must be preserved');
    Assert.AreEqual(Length(SecretBytes), Length(TFile.ReadAllBytes(DataFile)),
      'Unavailable credential file must not be overwritten');
  finally
    Config.Free;
  end;
end;

procedure TBR03CredentialMigrationTests.TestMigratedConfigWithUnavailableCredentialKeepsPortabilityHint;
var
  Config: TUniWampConfig;
  Fake: TFakeConfigPersistence;
  JsonText, DocRootToken, SecretDir, MarkerFile: string;
begin
  JsonText := BR03ConfigJson(FPaths, CurrentConfigSchemaVersion - 1);
  DocRootToken := '"documentRoot":"' + BR03JsonEscape(TPath.Combine(FPaths.WwwDir, 'site')) + '"';
  JsonText := StringReplace(JsonText, DocRootToken,
    '"documentRoot":"' + BR03JsonEscape('C:\OldUniWamp\www') + '"', [rfReplaceAll]);
  JsonText := StringReplace(JsonText, '"vhosts":[]',
    '"vhosts":[{"serverName":"moved.local","serverAliases":"","documentRoot":"' +
    BR03JsonEscape('C:\OldUniWamp\www\app') +
    '","enableSsl":false,"sslCertFile":"","sslKeyFile":""}]', [rfReplaceAll]);
  BR03WriteFile(FPaths.AppConfigFile, JsonText);
  // The install marker lives in the portable config directory (origin/main).
  SecretDir := TPath.Combine(FPaths.ConfigDir, 'secrets');
  TDirectory.CreateDirectory(SecretDir);
  MarkerFile := TPath.Combine(SecretDir, 'install.hash');
  TFile.WriteAllText(MarkerFile, 'old-installation-hash', TEncoding.ASCII);
  Fake := TFakeConfigPersistence.Create(True);
  Config := TUniWampConfig.Create;
  try
    Config.Persistence := Fake;
    Assert.IsTrue(Config.LoadOrCreate(FPaths), 'Moved legacy configuration should report migration');
    Assert.IsTrue(Config.LoadState = clsLegacyMigrated, 'Moved legacy configuration should reach clsLegacyMigrated');
    Assert.AreEqual('', Config.MariaDbRootPassword, 'No protected credential should be available after move');
    Assert.IsTrue(Pos('re-enter the MariaDB root password', Config.LastMigrationMessage) > 0,
      'Migrated configuration with unavailable credential should keep the portability hint');
  finally
    Config.Free;
    Fake.Free;
  end;
end;

{ BR07-R1 portability and encoding fixtures (BR07-T01..BR07-T15). }

function BR07TempRoot(const Prefix: string): string;
var
  GuidText: string;
begin
  GuidText := StringReplace(GUIDToString(TGUID.NewGuid), '{', '', [rfReplaceAll]);
  GuidText := StringReplace(GuidText, '}', '', [rfReplaceAll]);
  GuidText := StringReplace(GuidText, '-', '', [rfReplaceAll]);
  Result := TPath.Combine(TPath.GetTempPath, 'UniWamp-BR07-' + Prefix + '-' + Copy(GuidText, 1, 16));
  TDirectory.CreateDirectory(Result);
end;

procedure BR07DeleteTree(const Root: string);
begin
  if (Root <> '') and TDirectory.Exists(Root) then
    TDirectory.Delete(Root, True);
end;

function BR07BuildPaths(const Root: string): TAppPaths;
begin
  Result := Default(TAppPaths);
  Result.AppRoot := Root;
  Result.BinDir := TPath.Combine(Root, 'bin');
  Result.ConfigDir := TPath.Combine(Root, 'config');
  Result.GeneratedConfigDir := TPath.Combine(Result.ConfigDir, 'generated');
  Result.TemplatesDir := TPath.Combine(Root, 'templates');
  Result.ApacheTemplateFile := TPath.Combine(Result.TemplatesDir, 'httpd.conf.tpl');
  Result.ApacheSslTemplateFile := TPath.Combine(Result.TemplatesDir, 'httpd-ssl.conf.tpl');
  Result.ApacheVHostsTemplateFile := TPath.Combine(Result.TemplatesDir, 'httpd-vhosts.conf.tpl');
  Result.VHostIndexTemplateFile := TPath.Combine(Result.TemplatesDir, 'vhost-index.html.tpl');
  Result.MariaDbTemplateFile := TPath.Combine(Result.TemplatesDir, 'mariadb.ini.tpl');
  Result.PhpTemplateFile := TPath.Combine(Result.TemplatesDir, 'php.ini.tpl');
  Result.RuntimeDir := TPath.Combine(Root, 'runtime');
  Result.ToolsDir := TPath.Combine(Result.RuntimeDir, 'tools');
  Result.ComposerDir := TPath.Combine(Result.ToolsDir, 'composer');
  Result.GitDir := TPath.Combine(Result.ToolsDir, 'git');
  Result.PuttyDir := TPath.Combine(Result.ToolsDir, 'putty');
  Result.WpCliDir := TPath.Combine(Result.ToolsDir, 'wp-cli');
  Result.MailpitDir := TPath.Combine(Result.ToolsDir, 'mailpit');
  Result.RedisDir := TPath.Combine(Result.ToolsDir, 'redis');
  Result.MemcachedDir := TPath.Combine(Result.ToolsDir, 'memcached');
  Result.FreeFileSyncDir := TPath.Combine(Result.ToolsDir, 'freefilesync');
  Result.ApacheDir := TPath.Combine(Result.RuntimeDir, 'apache');
  Result.ApacheBinDir := TPath.Combine(Result.ApacheDir, 'bin');
  Result.ApacheConfDir := TPath.Combine(Result.ApacheDir, 'conf');
  Result.ApacheHttpdConfFile := TPath.Combine(Result.GeneratedConfigDir, 'httpd.conf');
  Result.ApacheSslConfFile := TPath.Combine(Result.GeneratedConfigDir, 'httpd-ssl.conf');
  Result.ApacheVHostsConfFile := TPath.Combine(Result.GeneratedConfigDir, 'httpd-vhosts.conf');
  Result.MariaDbDir := TPath.Combine(Result.RuntimeDir, 'mariadb');
  Result.MariaDbBinDir := TPath.Combine(Result.MariaDbDir, 'bin');
  Result.PhpDir := TPath.Combine(Result.RuntimeDir, 'php');
  Result.NodeDir := TPath.Combine(Result.RuntimeDir, 'nodejs');
  Result.CmderDir := TPath.Combine(Result.BinDir, 'cmder');
  Result.MkcertDir := TPath.Combine(Result.ToolsDir, 'mkcert');
  Result.MkcertExe := TPath.Combine(Result.MkcertDir, 'mkcert.exe');
  Result.HomeDir := TPath.Combine(Root, 'home');
  Result.AdminerDir := TPath.Combine(Result.HomeDir, 'adminer');
  Result.DashboardDir := TPath.Combine(Result.HomeDir, 'dashboard');
  Result.LogsDir := TPath.Combine(Root, 'logs');
  Result.TmpDir := TPath.Combine(Root, 'tmp');
  Result.UpdatesDir := TPath.Combine(Result.TmpDir, 'updates');
  Result.BackupsDir := TPath.Combine(Root, 'backups');
  Result.ProjectBackupsDir := TPath.Combine(Result.BackupsDir, 'projects');
  Result.DatabaseBackupsDir := TPath.Combine(Result.BackupsDir, 'databases');
  Result.WwwDir := TPath.Combine(Root, 'www');
  Result.VHostsDir := Result.WwwDir;
  Result.SslDir := TPath.Combine(Root, 'ssl');
  Result.AppConfigFile := TPath.Combine(Result.ConfigDir, 'uniwamp.json');
  Result.MariaDbIniFile := TPath.Combine(Result.GeneratedConfigDir, 'mariadb.ini');
  Result.ActivePhpIniFile := TPath.Combine(Result.GeneratedConfigDir, 'php.ini');
  Result.EnvBatFile := TPath.Combine(Result.GeneratedConfigDir, 'env.bat');
  EnsureDirectory(Result.BinDir);
  EnsureDirectory(Result.ConfigDir);
  EnsureDirectory(Result.GeneratedConfigDir);
  EnsureDirectory(Result.TemplatesDir);
  EnsureDirectory(Result.RuntimeDir);
  EnsureDirectory(Result.ToolsDir);
  EnsureDirectory(Result.ComposerDir);
  EnsureDirectory(Result.GitDir);
  EnsureDirectory(Result.PuttyDir);
  EnsureDirectory(Result.WpCliDir);
  EnsureDirectory(Result.MailpitDir);
  EnsureDirectory(Result.RedisDir);
  EnsureDirectory(Result.MemcachedDir);
  EnsureDirectory(Result.FreeFileSyncDir);
  EnsureDirectory(Result.ApacheDir);
  EnsureDirectory(Result.ApacheBinDir);
  EnsureDirectory(Result.ApacheConfDir);
  EnsureDirectory(Result.MariaDbDir);
  EnsureDirectory(Result.MariaDbBinDir);
  EnsureDirectory(Result.PhpDir);
  EnsureDirectory(Result.NodeDir);
  EnsureDirectory(Result.CmderDir);
  EnsureDirectory(Result.HomeDir);
  EnsureDirectory(Result.AdminerDir);
  EnsureDirectory(Result.DashboardDir);
  EnsureDirectory(Result.LogsDir);
  EnsureDirectory(Result.TmpDir);
  EnsureDirectory(Result.UpdatesDir);
  EnsureDirectory(Result.BackupsDir);
  EnsureDirectory(Result.ProjectBackupsDir);
  EnsureDirectory(Result.DatabaseBackupsDir);
  EnsureDirectory(Result.WwwDir);
  EnsureDirectory(Result.VHostsDir);
  EnsureDirectory(Result.SslDir);
end;

function BR07UnicodeFromCodePoints(const CodePoints: array of Cardinal): string;
var
  Index: Integer;
  Wide: WideString;
begin
  Wide := '';
  for Index := 0 to High(CodePoints) do
    Wide := Wide + WideChar(CodePoints[Index]);
  Result := string(Wide);
end;

function BR07GujaratiWord: string;
begin
  // "Gujarati" written in Gujarati script.
  Result := BR07UnicodeFromCodePoints([$0A97, $0AC1, $0A9C, $0AB0, $0ABE, $0AA4, $0AC0]);
end;

function BR07HindiWord: string;
begin
  // "Hindi" written in Devanagari script.
  Result := BR07UnicodeFromCodePoints([$0939, $093F, $0928, $094D, $0926, $0940]);
end;

function BR07AccentedWord: string;
begin
  Result := BR07UnicodeFromCodePoints([$0052, $00E9, $0073, $0075, $006D, $00E9]);
end;

function BR07ReadBytes(const FileName: string): TBytes;
begin
  Result := TFile.ReadAllBytes(FileName);
end;

function BR07BytesToHex(const Data: TBytes): string;
const
  Digits: array[0..15] of Char = '0123456789ABCDEF';
var
  Index: Integer;
begin
  Result := '';
  for Index := 0 to High(Data) do
    Result := Result + Digits[Data[Index] shr 4] + Digits[Data[Index] and $0F];
end;

function BR07HasUtf8Bom(const Data: TBytes): Boolean;
begin
  Result := (Length(Data) >= 3) and (Data[0] = $EF) and (Data[1] = $BB) and (Data[2] = $BF);
end;

function BR07IsValidUtf8(const Data: TBytes): Boolean;
var
  Index, Count, Continuation: Integer;
  Lead, Second: Byte;
begin
  Index := 0;
  while Index < Length(Data) do
  begin
    Lead := Data[Index];
    if Lead < $80 then
    begin
      Inc(Index);
      Continue;
    end
    else if (Lead >= $C2) and (Lead <= $DF) then
    begin
      Count := 2;
      Continuation := 1;
    end
    else if (Lead >= $E0) and (Lead <= $EF) then
    begin
      Count := 3;
      Continuation := 2;
    end
    else if (Lead >= $F0) and (Lead <= $F4) then
    begin
      Count := 4;
      Continuation := 3;
    end
    else
      Exit(False);
    if Index + Count > Length(Data) then
      Exit(False);
    Second := Data[Index + 1];
    for Count := 1 to Continuation do
      if (Data[Index + Count] and $C0) <> $80 then
        Exit(False);
    if (Lead = $E0) and (Second < $A0) then
      Exit(False);
    if (Lead = $ED) and (Second >= $A0) then
      Exit(False);
    if (Lead = $F0) and (Second < $90) then
      Exit(False);
    if (Lead = $F4) and (Second >= $90) then
      Exit(False);
    if Lead < $E0 then
      Inc(Index, 2)
    else if Lead < $F0 then
      Inc(Index, 3)
    else
      Inc(Index, 4);
  end;
  Result := True;
end;

function BR07HasBareLf(const Data: TBytes): Boolean;
var
  Index: Integer;
begin
  for Index := 0 to High(Data) do
    if (Data[Index] = $0A) and ((Index = 0) or (Data[Index - 1] <> $0D)) then
      Exit(True);
  Result := False;
end;

function BR07HasBareCr(const Data: TBytes): Boolean;
var
  Index: Integer;
begin
  for Index := 0 to High(Data) do
    if (Data[Index] = $0D) and ((Index = High(Data)) or (Data[Index + 1] <> $0A)) then
      Exit(True);
  Result := False;
end;

procedure BR07AssertGeneratedFileIsBomFreeUtf8(const FileName: string);
var
  Bytes: TBytes;
  Prefix: TBytes;
begin
  Assert.IsTrue(FileExists(FileName), 'Missing generated file: ' + FileName);
  Bytes := BR07ReadBytes(FileName);
  Assert.IsTrue(Length(Bytes) > 0, 'Generated file is empty: ' + FileName);
  Assert.IsFalse(BR07HasUtf8Bom(Bytes), 'Generated file must not start with a UTF-8 BOM: ' + FileName);
  Assert.IsTrue(BR07IsValidUtf8(Bytes), 'Generated file must be valid UTF-8: ' + FileName);
  SetLength(Prefix, 0);
  if Length(Bytes) > 0 then
    Prefix := Copy(Bytes, 0, System.Math.Min(Length(Bytes), 8));
  Assert.IsTrue(True, 'first bytes=' + BR07BytesToHex(Prefix));
end;

function BR07DecodeUtf8(const FileName: string): string;
var
  Bytes: TBytes;
begin
  Bytes := BR07ReadBytes(FileName);
  Result := TEncoding.UTF8.GetString(Bytes);
end;

procedure BR07GenerateAll(const Paths: TAppPaths; const SelectedPhpDir, WorkingDir: string);
var
  Config: TUniWampConfig;
  Generator: TConfigurationGenerator;
begin
  TTemplateRenderer.EnsureDefaultTemplates(Paths);
  Config := TUniWampConfig.Create;
  try
    Config.SetDefaults(Paths);
    Config.SelectedPhpVersion := 'php82';
    Config.SelectedNodeVersion := 'node18';
    Generator := TConfigurationGenerator.Create(Paths, Config);
    try
      Generator.GenerateApacheConfig(Paths.ApacheConfDir, TPath.Combine(Paths.ApacheBinDir, 'php8apache2_4.dll'));
      Generator.GenerateMariaDbConfig;
      Generator.GeneratePhpConfig(SelectedPhpDir);
      Generator.GenerateEnvBat(WorkingDir, SelectedPhpDir, TPath.Combine(Paths.NodeDir, 'node18'));
    finally
      Generator.Free;
    end;
  finally
    Config.Free;
  end;
end;

procedure BR07RunUnicodeRootScenario(const Tag, RootName: string);
var
  ParentDir, RootDir, PhpDir: string;
  Paths: TAppPaths;
  ApacheText, MariaDbText, PhpText, EnvText, MariaDbDir, PhpExtDir: string;
begin
  ParentDir := BR07TempRoot(Tag);
  try
    RootDir := TPath.Combine(ParentDir, RootName);
    TDirectory.CreateDirectory(RootDir);
    Paths := BR07BuildPaths(RootDir);
    PhpDir := TPath.Combine(Paths.PhpDir, 'php82');
    BR07GenerateAll(Paths, PhpDir, Paths.WwwDir);

    BR07AssertGeneratedFileIsBomFreeUtf8(Paths.ApacheHttpdConfFile);
    BR07AssertGeneratedFileIsBomFreeUtf8(Paths.MariaDbIniFile);
    BR07AssertGeneratedFileIsBomFreeUtf8(Paths.ActivePhpIniFile);
    BR07AssertGeneratedFileIsBomFreeUtf8(Paths.EnvBatFile);

    ApacheText := BR07DecodeUtf8(Paths.ApacheHttpdConfFile);
    MariaDbText := BR07DecodeUtf8(Paths.MariaDbIniFile);
    PhpText := BR07DecodeUtf8(Paths.ActivePhpIniFile);
    EnvText := BR07DecodeUtf8(Paths.EnvBatFile);

    Assert.IsTrue(ApacheText.Contains('ServerRoot "' + Paths.ApacheDir + '"'),
      'Apache httpd.conf must preserve the install root path exactly: ' + Paths.ApacheDir);
    Assert.IsTrue(Pos('{{', ApacheText) = 0, 'Apache httpd.conf must not contain unexpanded placeholders.');

    MariaDbDir := StringReplace(Paths.MariaDbDir, '\', '/', [rfReplaceAll]);
    Assert.IsTrue(MariaDbText.Contains('basedir="' + MariaDbDir + '"'),
      'mariadb.ini must preserve the install root path as UTF-8 forward-slash path: ' + MariaDbDir);
    Assert.IsTrue(Pos('{{', MariaDbText) = 0, 'mariadb.ini must not contain unexpanded placeholders.');

    PhpExtDir := TPath.Combine(PhpDir, 'ext');
    Assert.IsTrue(PhpText.Contains('extension_dir="' + PhpExtDir + '"'),
      'php.ini must preserve the UTF-8 PHP extension path: ' + PhpExtDir);
    Assert.IsTrue(PhpText.Contains('sys_temp_dir="' + Paths.TmpDir + '"'),
      'php.ini must preserve the UTF-8 temp path.');
    Assert.IsTrue(Pos('{{', PhpText) = 0, 'php.ini must not contain unexpanded placeholders.');

    Assert.IsTrue(EnvText.Contains('set "UNIWAMP_ROOT=' + Paths.AppRoot + '"'),
      'env.bat must preserve the install root path exactly: ' + Paths.AppRoot);
    Assert.IsTrue(EnvText.Contains('set "UNIWAMP_DOCROOT=' + Paths.WwwDir + '"'),
      'env.bat must preserve the working directory exactly: ' + Paths.WwwDir);
    Assert.IsTrue(EnvText.Contains('cd /d "' + Paths.WwwDir + '"'),
      'env.bat must quote the Unicode working directory.');
  finally
    BR07DeleteTree(ParentDir);
  end;
end;

procedure TBR07PortableFilesTests.TestT01AsciiInstallRoot;
begin
  BR07RunUnicodeRootScenario('t01', 'UniWampASCII');
end;

procedure TBR07PortableFilesTests.TestT02SpacesInInstallRoot;
begin
  BR07RunUnicodeRootScenario('t02', 'UniWamp Portable Root');
end;

procedure TBR07PortableFilesTests.TestT03GujaratiUnicodeInstallRoot;
begin
  BR07RunUnicodeRootScenario('t03', 'UniWamp ' + BR07GujaratiWord());
end;

procedure TBR07PortableFilesTests.TestT04HindiUnicodeInstallRoot;
begin
  BR07RunUnicodeRootScenario('t04', 'UniWamp ' + BR07HindiWord());
end;

procedure TBR07PortableFilesTests.TestT05AccentedUnicodeInstallRoot;
begin
  BR07RunUnicodeRootScenario('t05', 'UniWamp ' + BR07AccentedWord());
end;

procedure TBR07PortableFilesTests.TestT06MariaDbConfigPreservesUnicodeInstallRootPaths;
var
  ParentDir, RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Generator: TConfigurationGenerator;
  Text, DataDir, TmpDir, LogsDir: string;
begin
  ParentDir := BR07TempRoot('t06');
  try
    RootDir := TPath.Combine(ParentDir, 'UniWamp ' + BR07GujaratiWord());
    Paths := BR07BuildPaths(RootDir);
    TTemplateRenderer.EnsureDefaultTemplates(Paths);
    Config := TUniWampConfig.Create;
    try
      Config.SetDefaults(Paths);
      Generator := TConfigurationGenerator.Create(Paths, Config);
      try
        Generator.GenerateMariaDbConfig;
      finally
        Generator.Free;
      end;
    finally
      Config.Free;
    end;
    BR07AssertGeneratedFileIsBomFreeUtf8(Paths.MariaDbIniFile);
    Text := BR07DecodeUtf8(Paths.MariaDbIniFile);
    DataDir := StringReplace(TPath.Combine(Paths.MariaDbDir, 'data'), '\', '/', [rfReplaceAll]);
    TmpDir := StringReplace(Paths.TmpDir, '\', '/', [rfReplaceAll]);
    LogsDir := StringReplace(Paths.LogsDir, '\', '/', [rfReplaceAll]);
    Assert.IsTrue(Text.Contains('datadir="' + DataDir + '"'), 'mariadb.ini must preserve the Unicode datadir: ' + DataDir);
    Assert.IsTrue(Text.Contains('tmpdir="' + TmpDir + '"'), 'mariadb.ini must preserve the Unicode tmpdir: ' + TmpDir);
    Assert.IsTrue(Text.Contains('log-error="' + LogsDir + '/mariadb-error.log"'),
      'mariadb.ini must preserve the Unicode log directory: ' + LogsDir);
  finally
    BR07DeleteTree(ParentDir);
  end;
end;

procedure TBR07PortableFilesTests.TestT07ApacheConfigPreservesUnicodeInstallRootPaths;
var
  ParentDir, RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Generator: TConfigurationGenerator;
  Text: string;
begin
  ParentDir := BR07TempRoot('t07');
  try
    RootDir := TPath.Combine(ParentDir, 'UniWamp ' + BR07GujaratiWord());
    Paths := BR07BuildPaths(RootDir);
    TTemplateRenderer.EnsureDefaultTemplates(Paths);
    Config := TUniWampConfig.Create;
    try
      Config.SetDefaults(Paths);
      Generator := TConfigurationGenerator.Create(Paths, Config);
      try
        Generator.GenerateApacheConfig(Paths.ApacheConfDir, TPath.Combine(Paths.ApacheBinDir, 'php8apache2_4.dll'));
      finally
        Generator.Free;
      end;
    finally
      Config.Free;
    end;
    BR07AssertGeneratedFileIsBomFreeUtf8(Paths.ApacheHttpdConfFile);
    Text := BR07DecodeUtf8(Paths.ApacheHttpdConfFile);
    Assert.IsTrue(Text.Contains('ServerRoot "' + Paths.ApacheDir + '"'),
      'Apache config must preserve the Unicode Apache directory.');
    Assert.IsTrue(Text.Contains('ErrorLog "' + Paths.LogsDir + '\apache-error.log"'),
      'Apache config must preserve the Unicode logs directory.');
    Assert.IsTrue(Text.Contains('Alias /dashboard "' + Paths.DashboardDir + '"'),
      'Apache config must preserve the Unicode dashboard directory.');
  finally
    BR07DeleteTree(ParentDir);
  end;
end;

procedure TBR07PortableFilesTests.TestT08PhpConfigPreservesUtf8InstallRootAndSpaces;
var
  ParentDir, RootDir, PhpDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Generator: TConfigurationGenerator;
  Text: string;
begin
  ParentDir := BR07TempRoot('t08');
  try
    RootDir := TPath.Combine(ParentDir, 'UniWamp Portable ' + BR07HindiWord());
    Paths := BR07BuildPaths(RootDir);
    PhpDir := TPath.Combine(Paths.PhpDir, 'php 82 ' + BR07HindiWord());
    TTemplateRenderer.EnsureDefaultTemplates(Paths);
    Config := TUniWampConfig.Create;
    try
      Config.SetDefaults(Paths);
      Generator := TConfigurationGenerator.Create(Paths, Config);
      try
        Generator.GeneratePhpConfig(PhpDir);
      finally
        Generator.Free;
      end;
    finally
      Config.Free;
    end;
    BR07AssertGeneratedFileIsBomFreeUtf8(Paths.ActivePhpIniFile);
    Text := BR07DecodeUtf8(Paths.ActivePhpIniFile);
    Assert.IsTrue(Text.Contains('extension_dir="' + TPath.Combine(PhpDir, 'ext') + '"'),
      'php.ini must preserve the PHP extension path with spaces and Unicode.');
    Assert.IsTrue(Text.Contains('sys_temp_dir="' + Paths.TmpDir + '"'),
      'php.ini must preserve the Unicode temp path.');
    Assert.IsTrue(Text.Contains('error_log="' + Paths.LogsDir + '\php-error.log"'),
      'php.ini must preserve the Unicode logs path.');
  finally
    BR07DeleteTree(ParentDir);
  end;
end;

procedure TBR07PortableFilesTests.TestT09GeneratedTemplatesAreBomFreeUtf8;
var
  ParentDir, RootDir, OutputFile: string;
  Paths: TAppPaths;
  TemplateFiles: TArray<string>;
  FileName: string;
  Bytes: TBytes;
  Config: TUniWampConfig;
  Generator: TConfigurationGenerator;
begin
  ParentDir := BR07TempRoot('t09');
  try
    RootDir := TPath.Combine(ParentDir, 'UniWampTemplates');
    Paths := BR07BuildPaths(RootDir);
    TTemplateRenderer.EnsureDefaultTemplates(Paths);
    TemplateFiles := [
      Paths.ApacheTemplateFile, Paths.ApacheSslTemplateFile, Paths.ApacheVHostsTemplateFile,
      Paths.VHostIndexTemplateFile, Paths.MariaDbTemplateFile, Paths.PhpTemplateFile
    ];
    for FileName in TemplateFiles do
    begin
      Assert.IsTrue(FileExists(FileName), 'Default template should be generated: ' + FileName);
      Bytes := BR07ReadBytes(FileName);
      Assert.IsTrue(Length(Bytes) > 0, 'Default template should not be empty: ' + FileName);
      Assert.IsFalse(BR07HasUtf8Bom(Bytes), 'Default template must be BOM-free UTF-8: ' + FileName +
        ' first bytes=' + BR07BytesToHex(Copy(Bytes, 0, System.Math.Min(Length(Bytes), 8))));
      Assert.IsTrue(BR07IsValidUtf8(Bytes), 'Default template must be valid UTF-8: ' + FileName);
    end;

    // A legacy template that still carries a UTF-8 BOM must render to BOM-free output.
    Bytes := [
      $EF, $BB, $BF,
      Ord('['), Ord('P'), Ord('H'), Ord('P'), Ord(']'), $0D, $0A,
      Ord('d'), Ord('i'), Ord('s'), Ord('p'), Ord('l'), Ord('a'), Ord('y'), Ord('_'),
      Ord('e'), Ord('r'), Ord('r'), Ord('o'), Ord('r'), Ord('s'), Ord('='),
      Ord('{'), Ord('{'), Ord('D'), Ord('I'), Ord('S'), Ord('P'), Ord('L'), Ord('A'), Ord('Y'), Ord('_'),
      Ord('E'), Ord('R'), Ord('R'), Ord('O'), Ord('R'), Ord('S'), Ord('}'), Ord('}'), $0D, $0A
    ];
    TFile.WriteAllBytes(Paths.PhpTemplateFile, Bytes);
    Config := TUniWampConfig.Create;
    try
      Config.SetDefaults(Paths);
      Generator := TConfigurationGenerator.Create(Paths, Config);
      try
        Generator.GeneratePhpConfig(TPath.Combine(Paths.PhpDir, 'php82'));
      finally
        Generator.Free;
      end;
    finally
      Config.Free;
    end;
    OutputFile := Paths.ActivePhpIniFile;
    Assert.IsTrue(FileExists(OutputFile), 'php.ini should be generated from the BOM-carrying legacy template.');
    Bytes := BR07ReadBytes(OutputFile);
    Assert.IsFalse(BR07HasUtf8Bom(Bytes), 'Rendered output of a BOM-carrying template must not carry a BOM.');
    Assert.IsTrue(BR07IsValidUtf8(Bytes), 'Rendered output of a BOM-carrying template must be valid UTF-8.');
    Assert.IsTrue(BR07DecodeUtf8(OutputFile).Contains('display_errors='),
      'Rendered output must contain the rendered template content.');
  finally
    BR07DeleteTree(ParentDir);
  end;
end;

procedure TBR07PortableFilesTests.TestT10EnvBatEncoding;
var
  ParentDir, RootDir, PhpDir, WorkingDir: string;
  Paths: TAppPaths;
  Bytes: TBytes;
  Text: string;
begin
  ParentDir := BR07TempRoot('t10');
  try
    RootDir := TPath.Combine(ParentDir, 'UniWamp ' + BR07GujaratiWord());
    Paths := BR07BuildPaths(RootDir);
    PhpDir := TPath.Combine(Paths.PhpDir, 'php82');
    WorkingDir := TPath.Combine(Paths.WwwDir, 'project ' + BR07HindiWord());
    TDirectory.CreateDirectory(WorkingDir);
    BR07GenerateAll(Paths, PhpDir, WorkingDir);
    Bytes := BR07ReadBytes(Paths.EnvBatFile);
    Assert.IsTrue(BR07IsValidUtf8(Bytes), 'env.bat must be valid UTF-8.');
    Text := TEncoding.UTF8.GetString(Bytes);
    Assert.IsTrue(Text.Contains('chcp 65001'), 'env.bat must select UTF-8 console code page 65001.');
    Assert.IsTrue(Text.Contains('set "UNIWAMP_ROOT=' + RootDir + '"'),
      'env.bat must contain the Unicode install root without lossy conversion.');
    Assert.IsTrue(Text.Contains('set "UNIWAMP_DOCROOT=' + WorkingDir + '"'),
      'env.bat must contain the Unicode working directory without lossy conversion.');
  finally
    BR07DeleteTree(ParentDir);
  end;
end;

procedure TBR07PortableFilesTests.TestT11EnvBatNoBom;
var
  ParentDir, RootDir, PhpDir: string;
  Paths: TAppPaths;
  Bytes: TBytes;
begin
  ParentDir := BR07TempRoot('t11');
  try
    RootDir := TPath.Combine(ParentDir, 'UniWampNoBom');
    Paths := BR07BuildPaths(RootDir);
    PhpDir := TPath.Combine(Paths.PhpDir, 'php82');
    BR07GenerateAll(Paths, PhpDir, Paths.WwwDir);
    Bytes := BR07ReadBytes(Paths.EnvBatFile);
    Assert.IsFalse(BR07HasUtf8Bom(Bytes), 'env.bat must not start with a UTF-8 BOM; first bytes=' +
      BR07BytesToHex(Copy(Bytes, 0, System.Math.Min(Length(Bytes), 8))));
    Assert.IsTrue(Length(Bytes) >= 8, 'env.bat must contain generated content.');
    Assert.IsTrue(Bytes[0] = Ord('@'), 'env.bat must start directly with "@echo off".');
  finally
    BR07DeleteTree(ParentDir);
  end;
end;

procedure TBR07PortableFilesTests.TestT12EnvBatCrlfLineEndings;
var
  ParentDir, RootDir, PhpDir: string;
  Paths: TAppPaths;
  Bytes: TBytes;
  Text: string;
begin
  ParentDir := BR07TempRoot('t12');
  try
    RootDir := TPath.Combine(ParentDir, 'UniWampCrlf');
    Paths := BR07BuildPaths(RootDir);
    PhpDir := TPath.Combine(Paths.PhpDir, 'php82');
    BR07GenerateAll(Paths, PhpDir, Paths.WwwDir);
    Bytes := BR07ReadBytes(Paths.EnvBatFile);
    Assert.IsFalse(BR07HasBareLf(Bytes), 'env.bat must not contain a bare LF line ending.');
    Assert.IsFalse(BR07HasBareCr(Bytes), 'env.bat must not contain a bare CR line ending.');
    Text := TEncoding.UTF8.GetString(Bytes);
    Assert.IsTrue(Text.Contains('@echo off' + #13#10), 'env.bat must use CRLF after @echo off.');
    Assert.IsTrue(Text.Contains('cd /d "' + Paths.WwwDir + '"' + #13#10),
      'env.bat must terminate the cd line with CRLF.');
  finally
    BR07DeleteTree(ParentDir);
  end;
end;

procedure TBR07PortableFilesTests.TestT13EnvBatPercentCharacters;
var
  ParentDir, RootDir, PhpDir, WorkingDir: string;
  Paths: TAppPaths;
  Text, DocRootLine, CdLine, Line: string;
  Lines: TStringList;
begin
  ParentDir := BR07TempRoot('t13');
  try
    RootDir := TPath.Combine(ParentDir, 'UniWamp 100% Portable');
    Paths := BR07BuildPaths(RootDir);
    PhpDir := TPath.Combine(Paths.PhpDir, 'php82');
    WorkingDir := TPath.Combine(Paths.WwwDir, 'site 50% off');
    TDirectory.CreateDirectory(WorkingDir);
    BR07GenerateAll(Paths, PhpDir, WorkingDir);
    Text := BR07DecodeUtf8(Paths.EnvBatFile);
    DocRootLine := '';
    CdLine := '';
    Lines := TStringList.Create;
    try
      Lines.Text := Text;
      for Line in Lines do
      begin
        if Copy(Line, 1, 21) = 'set "UNIWAMP_DOCROOT=' then
          DocRootLine := Line;
        if Copy(Line, 1, 6) = 'cd /d ' then
          CdLine := Line;
      end;
    finally
      Lines.Free;
    end;
    Assert.AreEqual('set "UNIWAMP_DOCROOT=' + StringReplace(WorkingDir, '%', '%%', [rfReplaceAll]) + '"',
      DocRootLine, 'env.bat must double literal percent characters in set values.');
    Assert.AreEqual('cd /d "' + StringReplace(WorkingDir, '%', '%%', [rfReplaceAll]) + '"',
      CdLine, 'env.bat must double literal percent characters in the cd path.');
    Assert.IsTrue(Text.Contains('set "UNIWAMP_ROOT=' + StringReplace(RootDir, '%', '%%', [rfReplaceAll]) + '"'),
      'env.bat must double literal percent characters in the install root.');
    Assert.IsTrue(Text.Contains(';%PATH%"'), 'env.bat must keep %PATH% as a live variable reference.');
  finally
    BR07DeleteTree(ParentDir);
  end;
end;

procedure TBR07PortableFilesTests.TestT14EnvBatExclamationMarks;
var
  ParentDir, RootDir, PhpDir, WorkingDir: string;
  Paths: TAppPaths;
  Text: string;
begin
  ParentDir := BR07TempRoot('t14');
  try
    RootDir := TPath.Combine(ParentDir, 'UniWamp! Ready');
    Paths := BR07BuildPaths(RootDir);
    PhpDir := TPath.Combine(Paths.PhpDir, 'php82');
    WorkingDir := TPath.Combine(Paths.WwwDir, 'site!bang');
    TDirectory.CreateDirectory(WorkingDir);
    BR07GenerateAll(Paths, PhpDir, WorkingDir);
    Text := BR07DecodeUtf8(Paths.EnvBatFile);
    Assert.IsTrue(Text.Contains('set "UNIWAMP_ROOT=' + RootDir + '"'),
      'env.bat must keep exclamation marks literal (delayed expansion is not enabled).');
    Assert.IsTrue(Text.Contains('set "UNIWAMP_DOCROOT=' + WorkingDir + '"'),
      'env.bat must keep exclamation marks literal in the working directory.');
    Assert.IsTrue(Text.Contains('cd /d "' + WorkingDir + '"'),
      'env.bat must keep exclamation marks literal in the cd path.');
    Assert.IsFalse(Text.Contains('^!'), 'env.bat must not caret-escape exclamation marks.');
  finally
    BR07DeleteTree(ParentDir);
  end;
end;

procedure TBR07PortableFilesTests.TestT15EnvBatTrailingBackslashes;
var
  ParentDir, RootDir, PhpDir, WorkingDir: string;
  Paths: TAppPaths;
  Text: string;
begin
  ParentDir := BR07TempRoot('t15');
  try
    RootDir := TPath.Combine(ParentDir, 'UniWampTrailing');
    Paths := BR07BuildPaths(RootDir);
    PhpDir := TPath.Combine(Paths.PhpDir, 'php82') + '\';
    WorkingDir := TPath.Combine(Paths.WwwDir, 'site') + '\';
    BR07GenerateAll(Paths, PhpDir, WorkingDir);
    Text := BR07DecodeUtf8(Paths.EnvBatFile);
    Assert.IsTrue(Text.Contains('set "UNIWAMP_DOCROOT=' + WorkingDir + '"'),
      'env.bat must preserve a trailing backslash inside the quoted set value.');
    Assert.IsTrue(Text.Contains('cd /d "' + WorkingDir + '"'),
      'env.bat must preserve a trailing backslash inside the quoted cd path.');
    Assert.IsTrue(Text.Contains('set "PHP_HOME=' + PhpDir + '"'),
      'env.bat must preserve a trailing backslash in the PHP path value.');
  finally
    BR07DeleteTree(ParentDir);
  end;
end;

procedure TBR07PortableFilesTests.TestT15bEnvBatEchoLinesQuotePathVariables;
var
  ParentDir, RootDir, PhpDir, WorkingDir: string;
  Paths: TAppPaths;
  Text: string;
begin
  ParentDir := BR07TempRoot('t15b');
  try
    RootDir := TPath.Combine(ParentDir, 'UniWamp (Portable) & Ready');
    Paths := BR07BuildPaths(RootDir);
    PhpDir := TPath.Combine(Paths.PhpDir, 'php82');
    WorkingDir := TPath.Combine(Paths.WwwDir, 'site (A&B)');
    TDirectory.CreateDirectory(WorkingDir);
    BR07GenerateAll(Paths, PhpDir, WorkingDir);
    Text := BR07DecodeUtf8(Paths.EnvBatFile);
    Assert.IsTrue(Text.Contains('set "PHP_HOME=' + PhpDir + '"'),
      'env.bat must keep the literal PHP path in the set line.');
    Assert.IsTrue(Text.Contains('set "UNIWAMP_DOCROOT=' + WorkingDir + '"'),
      'env.bat must keep the literal working path in the set line.');
    Assert.IsTrue(Text.Contains('echo  PHP: %UNIWAMP_PHP_VERSION%  -  "%PHP_HOME%"'),
      'env.bat must quote the PHP path echoed inside variable expansions.');
    Assert.IsTrue(Text.Contains('echo  Node: %UNIWAMP_NODE_VERSION%  -  "%NODE_HOME%"'),
      'env.bat must quote the Node path echoed inside the if/else block.');
    Assert.IsTrue(Text.Contains('echo  Composer: "%COMPOSER_HOME%"'),
      'env.bat must quote the Composer path echoed inside variable expansions.');
    Assert.IsTrue(Text.Contains('echo  Git: "%GIT_HOME%"'),
      'env.bat must quote the Git path echoed inside variable expansions.');
    Assert.IsTrue(Text.Contains('echo  Working path: "%UNIWAMP_DOCROOT%"'),
      'env.bat must quote the working path echoed inside variable expansions.');
    Assert.IsTrue(Text.Contains('echo  MariaDB bin: "%UNIWAMP_MARIADB_BIN%"'),
      'env.bat must quote the MariaDB bin path echoed inside variable expansions.');
  finally
    BR07DeleteTree(ParentDir);
  end;
end;

procedure TConfigGeneratorTests.TestGeneratedPhpIniHasNoUtf8Bom;
var
  Bytes: TBytes;
begin
  FConfigGenerator.GeneratePhpConfig('C:\php');

  Assert.IsTrue(FileExists(FPaths.ActivePhpIniFile), 'php.ini should be generated');
  Bytes := TFile.ReadAllBytes(FPaths.ActivePhpIniFile);
  Assert.IsFalse(HasUtf8Bom(Bytes),
    'Generated php.ini must not start with a UTF-8 BOM.');
end;

procedure TConfigGeneratorTests.TestGeneratedMariaDbIniIsUtf8WithoutBom;
var
  TemplateFile: string;
  Bytes: TBytes;
  Utf8Text: string;
  Generator: TConfigurationGenerator;
begin
  TemplateFile := TPath.Combine(FPaths.TemplatesDir, 'mariadb.ini.tpl');
  TFile.WriteAllText(TemplateFile,
    'basedir={{MARIADB_DIR}}' + sLineBreak + 'tmpdir={{TMP_DIR}}', TEncoding.UTF8);
  FPaths.MariaDbTemplateFile := TemplateFile;
  FPaths.MariaDbIniFile := TPath.Combine(FPaths.GeneratedConfigDir, 'mariadb.ini');
  FPaths.MariaDbDir := TPath.Combine(FPaths.AppRoot, 'runtime', 'mariadb');

  // TConfigurationGenerator copies TAppPaths by value, so build it after the
  // MariaDB paths above have been filled in.
  Generator := TConfigurationGenerator.Create(FPaths, FConfig);
  try
    Generator.GenerateMariaDbConfig;

    Assert.IsTrue(FileExists(FPaths.MariaDbIniFile), 'mariadb.ini should be generated');
    Bytes := TFile.ReadAllBytes(FPaths.MariaDbIniFile);
    Assert.IsFalse(HasUtf8Bom(Bytes),
      'Generated mariadb.ini must not start with a UTF-8 BOM.');
  finally
    Generator.Free;
  end;

  // Non-ASCII install path characters must be written as UTF-8 instead of
  // being destroyed by an ASCII-encoded '?'.
  FPaths.MariaDbDir := TPath.Combine(FPaths.AppRoot, 'runtim' + Chr(233));
  Generator := TConfigurationGenerator.Create(FPaths, FConfig);
  try
    Generator.GenerateMariaDbConfig;
    Utf8Text := TEncoding.UTF8.GetString(TFile.ReadAllBytes(FPaths.MariaDbIniFile));
    Assert.Contains(Utf8Text, 'runtim' + Chr(233),
      'Non-ASCII install path characters must be preserved as UTF-8.');
  finally
    Generator.Free;
  end;
end;

procedure TConfigGeneratorTests.TestMakePortableRelativePath;
begin
  Assert.AreEqual('www\site',
    MakePortableRelativePath('C:\UniWamp\www\site', 'C:\UniWamp'));
  Assert.AreEqual('.',
    MakePortableRelativePath('C:\UniWamp', 'C:\UniWamp'));
  Assert.AreEqual('D:\Projects\site',
    MakePortableRelativePath('D:\Projects\site', 'C:\UniWamp'));
end;

initialization
  TDUnitX.RegisterTestFixture(TConfigGeneratorTests);
  TDUnitX.RegisterTestFixture(TBR03ConfigCompatibilityTests);
  TDUnitX.RegisterTestFixture(TBR03CredentialMigrationTests);
  TDUnitX.RegisterTestFixture(TBR03MigrationRecoveryTests);
  TDUnitX.RegisterTestFixture(TBR07PortableFilesTests);

end.
