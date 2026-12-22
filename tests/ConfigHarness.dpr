program ConfigHarness;

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  System.Classes,
  System.Generics.Collections,
  System.IOUtils,
  System.SysUtils,
  System.JSON,
  Core.UniWamp.Config,
  Core.UniWamp.ConfigGenerator,
  Core.UniWamp.BackupTypes,
  Core.UniWamp.Interfaces,
  Core.UniWamp.Types,
  Core.UniWamp.TemplateRenderer,
  Core.UniWamp.ProjectBackupService,
  Core.UniWamp.VHostManager,
  Core.UniWamp.Paths,
  Core.UniWamp.Security,
  Core.UniWamp.Secrets,
  Core.UniWamp.ScriptCatalog,
  UniWamp.TestIsolation;

var
  HarnessIsolation: TTestIsolation;
  DefaultHostsFile: string;

procedure Fail(const MessageText: string);
begin
  raise Exception.Create(MessageText);
end;

procedure AssertTrue(const Condition: Boolean; const MessageText: string);
begin
  if not Condition then
    Fail(MessageText);
end;

procedure AssertEquals(const Expected, Actual, MessageText: string);
begin
  if not SameText(Expected, Actual) then
    Fail(Format('%s Expected="%s" Actual="%s"', [MessageText, Expected, Actual]));
end;

procedure AssertContains(const Haystack, Needle, MessageText: string);
begin
  if Pos(LowerCase(Needle), LowerCase(Haystack)) = 0 then
    Fail(Format('%s Haystack="%s" Needle="%s"', [MessageText, Haystack, Needle]));
end;

procedure AssertIntEquals(const Expected, Actual: Integer; const MessageText: string);
begin
  if Expected <> Actual then
    Fail(Format('%s Expected=%d Actual=%d', [MessageText, Expected, Actual]));
end;

function ReadFileBytes(const FileName: string): TBytes;
begin
  if FileExists(FileName) then
    Result := TFile.ReadAllBytes(FileName)
  else
    SetLength(Result, 0);
end;

function BytesEqual(const A, B: TBytes): Boolean;
var
  I: Integer;
begin
  Result := Length(A) = Length(B);
  if Result then
    for I := 0 to High(A) do
      if A[I] <> B[I] then
        Exit(False);
end;

procedure AssertConfigVersion(const FileName: string; const ExpectedVersion: Integer; const MessageText: string);
var
  JsonText: string;
  Root: TJSONObject;
begin
  JsonText := TFile.ReadAllText(FileName, TEncoding.UTF8);
  Root := TJSONObject.ParseJSONValue(JsonText) as TJSONObject;
  try
    AssertTrue(Assigned(Root), MessageText);
    AssertIntEquals(ExpectedVersion, Root.GetValue<Integer>('configVersion'), MessageText);
  finally
    Root.Free;
  end;
end;

function CreateTempRoot(const Name: string): string;
var
  GuidText: string;
begin
  GuidText := StringReplace(GUIDToString(TGUID.NewGuid), '{', '', [rfReplaceAll]);
  GuidText := StringReplace(GuidText, '}', '', [rfReplaceAll]);
  Result := TPath.Combine(TPath.GetTempPath, 'UniWamp-' + Name + '-' + GuidText);
  TDirectory.CreateDirectory(Result);
end;

function BuildPaths(const Root: string): TAppPaths;
begin
  Result := Default(TAppPaths);
  Result.AppRoot := Root;
  Result.BinDir := TPath.Combine(Root, 'bin');
  Result.ConfigDir := TPath.Combine(Root, 'config');
  Result.GeneratedConfigDir := TPath.Combine(Result.ConfigDir, 'generated');
  Result.TemplatesDir := TPath.Combine(Root, 'templates');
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
  Result.MkcertDir := TPath.Combine(Result.ToolsDir, 'mkcert');
  Result.MkcertExe := TPath.Combine(Result.MkcertDir, 'mkcert.exe');
  Result.ApacheDir := TPath.Combine(Result.RuntimeDir, 'apache');
  Result.ApacheBinDir := TPath.Combine(Result.ApacheDir, 'bin');
  Result.ApacheConfDir := TPath.Combine(Result.ApacheDir, 'conf');
  Result.MariaDbDir := TPath.Combine(Result.RuntimeDir, 'mariadb');
  Result.MariaDbBinDir := TPath.Combine(Result.MariaDbDir, 'bin');
  Result.PhpDir := TPath.Combine(Result.RuntimeDir, 'php');
  Result.NodeDir := TPath.Combine(Result.RuntimeDir, 'nodejs');
  Result.CmderDir := TPath.Combine(Result.BinDir, 'cmder');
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
  Result.StateFile := TPath.Combine(Result.ConfigDir, 'state.json');
  Result.AppConfigFile := TPath.Combine(Result.ConfigDir, 'uniwamp.json');
  Result.ApacheTemplateFile := TPath.Combine(Result.TemplatesDir, 'httpd.conf.tpl');
  Result.ApacheSslTemplateFile := TPath.Combine(Result.TemplatesDir, 'httpd-ssl.conf.tpl');
  Result.ApacheVHostsTemplateFile := TPath.Combine(Result.TemplatesDir, 'httpd-vhosts.conf.tpl');
  Result.VHostIndexTemplateFile := TPath.Combine(Result.TemplatesDir, 'vhost-index.html.tpl');
  Result.MariaDbTemplateFile := TPath.Combine(Result.TemplatesDir, 'mariadb.ini.tpl');
  Result.PhpTemplateFile := TPath.Combine(Result.TemplatesDir, 'php.ini.tpl');
  Result.ApacheHttpdConfFile := TPath.Combine(Result.GeneratedConfigDir, 'httpd.conf');
  Result.ApacheSslConfFile := TPath.Combine(Result.GeneratedConfigDir, 'httpd-ssl.conf');
  Result.ApacheVHostsConfFile := TPath.Combine(Result.GeneratedConfigDir, 'httpd-vhosts.conf');
  Result.MariaDbIniFile := TPath.Combine(Result.GeneratedConfigDir, 'mariadb.ini');
  Result.ActivePhpIniFile := TPath.Combine(Result.GeneratedConfigDir, 'php.ini');
  Result.EnvBatFile := TPath.Combine(Result.GeneratedConfigDir, 'env.bat');
end;

procedure SetLocalAppDataForTest(const RootDir: string; out OldLocalAppData: string);
var
  SecretDir: string;
begin
  OldLocalAppData := GetEnvironmentVariable('LOCALAPPDATA');
  SetEnvironmentVariable('LOCALAPPDATA', PChar(RootDir));
  SecretDir := TPath.Combine(RootDir, 'UniWamp\secrets');
  TDirectory.CreateDirectory(SecretDir);
end;

procedure EnsureTestLayout(const Paths: TAppPaths);
begin
  AssertTrue(Paths.AppRoot <> '', 'AppRoot must be initialized');
  AssertTrue(Paths.BinDir <> '', 'BinDir must be initialized');
  AssertTrue(Paths.ConfigDir <> '', 'ConfigDir must be initialized');
  AssertTrue(Paths.GeneratedConfigDir <> '', 'GeneratedConfigDir must be initialized');
  AssertTrue(Paths.TemplatesDir <> '', 'TemplatesDir must be initialized');
  AssertTrue(Paths.RuntimeDir <> '', 'RuntimeDir must be initialized');
  AssertTrue(Paths.ToolsDir <> '', 'ToolsDir must be initialized');
  AssertTrue(Paths.MkcertDir <> '', 'MkcertDir must be initialized');
  AssertTrue(Paths.ComposerDir <> '', 'ComposerDir must be initialized');
  AssertTrue(Paths.GitDir <> '', 'GitDir must be initialized');
  AssertTrue(Paths.PuttyDir <> '', 'PuttyDir must be initialized');
  AssertTrue(Paths.WpCliDir <> '', 'WpCliDir must be initialized');
  AssertTrue(Paths.MailpitDir <> '', 'MailpitDir must be initialized');
  AssertTrue(Paths.RedisDir <> '', 'RedisDir must be initialized');
  AssertTrue(Paths.MemcachedDir <> '', 'MemcachedDir must be initialized');
  AssertTrue(Paths.FreeFileSyncDir <> '', 'FreeFileSyncDir must be initialized');
  AssertTrue(Paths.ApacheDir <> '', 'ApacheDir must be initialized');
  AssertTrue(Paths.ApacheBinDir <> '', 'ApacheBinDir must be initialized');
  AssertTrue(Paths.ApacheConfDir <> '', 'ApacheConfDir must be initialized');
  AssertTrue(Paths.MariaDbDir <> '', 'MariaDbDir must be initialized');
  AssertTrue(Paths.MariaDbBinDir <> '', 'MariaDbBinDir must be initialized');
  AssertTrue(Paths.PhpDir <> '', 'PhpDir must be initialized');
  AssertTrue(Paths.NodeDir <> '', 'NodeDir must be initialized');
  AssertTrue(Paths.CmderDir <> '', 'CmderDir must be initialized');
  AssertTrue(Paths.HomeDir <> '', 'HomeDir must be initialized');
  AssertTrue(Paths.AdminerDir <> '', 'AdminerDir must be initialized');
  AssertTrue(Paths.DashboardDir <> '', 'DashboardDir must be initialized');
  AssertTrue(Paths.LogsDir <> '', 'LogsDir must be initialized');
  AssertTrue(Paths.TmpDir <> '', 'TmpDir must be initialized');
  AssertTrue(Paths.UpdatesDir <> '', 'UpdatesDir must be initialized');
  AssertTrue(Paths.BackupsDir <> '', 'BackupsDir must be initialized');
  AssertTrue(Paths.ProjectBackupsDir <> '', 'ProjectBackupsDir must be initialized');
  AssertTrue(Paths.DatabaseBackupsDir <> '', 'DatabaseBackupsDir must be initialized');
  AssertTrue(Paths.WwwDir <> '', 'WwwDir must be initialized');
  AssertTrue(Paths.VHostsDir <> '', 'VHostsDir must be initialized');
  AssertTrue(Paths.SslDir <> '', 'SslDir must be initialized');
  EnsurePortableLayout(Paths);
end;

procedure WriteTextFile(const FileName, Content: string);
begin
  TFile.WriteAllText(FileName, Content, TEncoding.UTF8);
end;

function BackslashJson(const Value: string): string;
begin
  Result := StringReplace(Value, '\', '\\', [rfReplaceAll]);
end;

function VHostJson(const ServerName, DocumentRoot, SslCert, SslKey: string): string;
begin
  Result := '{"serverName":"' + ServerName + '","serverAliases":"","documentRoot":"' +
    BackslashJson(DocumentRoot) + '","enableSsl":false,"sslCertFile":"' +
    BackslashJson(SslCert) + '","sslKeyFile":"' + BackslashJson(SslKey) + '"}';
end;

function BuildConfigJson(const DocumentRoot, VHostsJson: string): string;
begin
  Result :=
    '{' +
    '"configVersion":3,' +
    '"httpPort":8080,' +
    '"httpsPort":8443,' +
    '"databasePort":3307,' +
    '"hostName":"localhost",' +
    '"documentRoot":"' + BackslashJson(DocumentRoot) + '",' +
    '"selectedPhpVersion":"php85",' +
    '"selectedNodeVersion":"node-v22",' +
    '"terminalExePath":"bin\\cmder\\cmder.exe",' +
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
    '"nodeVersions":["node-v22"],' +
    '"vhosts":[' + VHostsJson + ']' +
    '}';
end;

procedure TestMalformedConfigRecovery;
var
  RootDir: string;
  OldLocalAppData: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  SecretDir: string;
  ErrorMessage: string;
begin
  RootDir := CreateTempRoot('invalid');
  try
    Paths := BuildPaths(RootDir);
    EnsureTestLayout(Paths);
    SetLocalAppDataForTest(RootDir, OldLocalAppData);
    try
      SecretDir := TPath.Combine(RootDir, 'UniWamp\secrets');
      WriteTextFile(Paths.AppConfigFile, '{broken json');

      Config := TUniWampConfig.Create;
      try
        AssertTrue(not Config.LoadOrCreate(Paths), 'Malformed config should not report success or migration');
        AssertTrue(Config.LoadState = clsRejectedLoad, 'Malformed config should report clsRejectedLoad');
        AssertTrue(not Config.LastMigrationFailed, 'Malformed config must not report a migration failure');
        AssertTrue(TFile.Exists(Paths.AppConfigFile + '.invalid'), 'Malformed config should be copied for recovery');
        AssertTrue(TFile.Exists(Paths.AppConfigFile), 'Malformed config should be preserved');
        AssertTrue(TFile.ReadAllText(Paths.AppConfigFile, TEncoding.UTF8) = '{broken json',
          'Malformed config should be preserved byte-for-byte');
        AssertTrue(not TFile.Exists(Paths.AppConfigFile + '.bak'), 'Malformed rejection must not create a backup');
        AssertTrue(Length(TDirectory.GetFiles(SecretDir)) = 0,
          'Malformed rejection must not mutate credential storage');
        AssertTrue(not Config.Writable, 'Rejected config should not be writable');
        AssertTrue(Config.LoadError <> '', 'Malformed rejection should produce an actionable error');

        ErrorMessage := '';
        AssertTrue(not Config.Save(Paths, ErrorMessage), 'Rejected config Save must be refused');
        AssertTrue(ErrorMessage <> '', 'Refused Save should explain why it was refused');
        AssertTrue(TFile.ReadAllText(Paths.AppConfigFile, TEncoding.UTF8) = '{broken json',
          'Refused Save must leave the malformed config unchanged');
        AssertTrue(not TFile.Exists(Paths.AppConfigFile + '.bak'),
          'Refused Save must not create a backup');
        AssertTrue(Length(TDirectory.GetFiles(SecretDir)) = 0,
          'Refused Save must not mutate credential storage');
      finally
        Config.Free;
      end;
    finally
      SetEnvironmentVariable('LOCALAPPDATA', PChar(OldLocalAppData));
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestRelativePathMigration;
var
  RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  JsonText: string;
  VHosts: TArray<TVHostEntry>;
begin
  RootDir := CreateTempRoot('relative');
  try
    Paths := BuildPaths(RootDir);
    EnsureTestLayout(Paths);
    JsonText :=
      '{' +
      '"configVersion":3,' +
      '"httpPort":8080,' +
      '"httpsPort":8443,' +
      '"databasePort":3306,' +
      '"hostName":"localhost",' +
      '"documentRoot":"www\\site",' +
      '"selectedPhpVersion":"php85",' +
      '"selectedNodeVersion":"node",' +
      '"terminalExePath":"bin\\cmder\\cmder.exe",' +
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
      '"phpVersions":[],' +
      '"phpEnabledExtensions":[],' +
      '"phpSettings":{},' +
      '"nodeVersions":[],' +
      '"vhosts":[{"serverName":"test.local","serverAliases":"","documentRoot":"www\\test","enableSsl":false,"sslCertFile":"ssl\\cert.pem","sslKeyFile":"ssl\\key.pem"}]' +
      '}';
    WriteTextFile(Paths.AppConfigFile, JsonText);

    Config := TUniWampConfig.Create;
    try
      AssertTrue(Config.LoadOrCreate(Paths), 'Relative path config should report migration');
      VHosts := Config.VHosts;
      AssertTrue(SameText(Config.DocumentRoot, TPath.Combine(Paths.AppRoot, 'www\site')),
        'Document root should resolve against app root');
      AssertTrue(Length(VHosts) = 1, 'Expected one vhost');
      AssertTrue(SameText(VHosts[0].DocumentRoot, TPath.Combine(Paths.AppRoot, 'www\test')),
        'VHost root should resolve against app root');
      AssertTrue(SameText(VHosts[0].SslCertFile, TPath.Combine(Paths.AppRoot, 'ssl\cert.pem')),
        'SSL cert path should resolve against app root');
      AssertTrue(SameText(VHosts[0].SslKeyFile, TPath.Combine(Paths.AppRoot, 'ssl\key.pem')),
        'SSL key path should resolve against app root');
      AssertTrue(Config.LastMigrationMessage <> '', 'Migration should produce a message');
      AssertConfigVersion(Paths.AppConfigFile, 3, 'Migrated config should persist configVersion');
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestInvalidPortsAndDefaults;
var
  RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
begin
  RootDir := CreateTempRoot('ports');
  try
    Paths := BuildPaths(RootDir);
    EnsureTestLayout(Paths);
    WriteTextFile(Paths.AppConfigFile,
      '{"httpPort":0,"httpsPort":8080,"databasePort":8080,"hostName":"","documentRoot":"","apacheEnabledModules":[],"phpVersions":[],"phpEnabledExtensions":[],"phpSettings":{},"nodeVersions":[],"vhosts":[]}');

    Config := TUniWampConfig.Create;
    try
      AssertTrue(Config.LoadOrCreate(Paths), 'Invalid ports should trigger migration');
      AssertIntEquals(8080, Config.HttpPort, 'HTTP port should fall back to default');
      AssertIntEquals(8443, Config.HttpsPort, 'HTTPS port should be corrected');
      AssertIntEquals(3307, Config.DatabasePort, 'Database port should be corrected');
      AssertEquals('localhost', Config.HostName, 'Empty hostname should default to localhost');
      AssertEquals(Paths.WwwDir, Config.DocumentRoot, 'Empty document root should default to www');
      AssertConfigVersion(Paths.AppConfigFile, 3, 'Saved config should persist configVersion');
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestAtomicSaveCreatesDirectoryAndFile;
var
  RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
begin
  RootDir := CreateTempRoot('save-failure');
  try
    Paths := BuildPaths(RootDir);
    EnsureTestLayout(Paths);
    Config := TUniWampConfig.Create;
    try
      Config.SetDefaults(Paths);
      Config.ThemeStyleName := 'Windows';
      Paths.ConfigDir := TPath.Combine(RootDir, 'missing-config-dir');
      Paths.AppConfigFile := TPath.Combine(Paths.ConfigDir, 'uniwamp.json');
      Config.Save(Paths);
      AssertTrue(TDirectory.Exists(Paths.ConfigDir), 'Save should create the missing config directory');
      AssertTrue(TFile.Exists(Paths.AppConfigFile), 'Save should create the config file');
      AssertTrue(not TFile.Exists(Paths.AppConfigFile + '.tmp'), 'Save should not leave a temp file behind');
      AssertTrue(Config.ThemeStyleName = 'Windows', 'Saved config object should preserve the theme style');
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestCurrentConfigDoesNotMigrate;
var
  RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  OldLocalAppData: string;
begin
  RootDir := CreateTempRoot('current');
  try
    SetLocalAppDataForTest(CreateTempRoot('current-localappdata'), OldLocalAppData);
    try
      Paths := BuildPaths(RootDir);
      EnsureTestLayout(Paths);
      Config := TUniWampConfig.Create;
      try
        Config.SetDefaults(Paths);
        Config.HttpPort := 8080;
        Config.HttpsPort := 8443;
        Config.DatabasePort := 3307;
        Config.HostName := 'localhost';
        Config.DocumentRoot := Paths.WwwDir;
        Config.SelectedPhpVersion := 'php85';
        Config.SelectedNodeVersion := 'node-v22';
        Config.TerminalExePath := 'bin\cmder\cmder.exe';
        Config.PhpProfile := 'development';
        Config.ThemeStyleName := 'Windows';
        Config.EnableSsl := False;
        Config.StartAllOnLaunch := False;
        Config.OpenDashboardAfterStart := False;
        Config.ConfirmVHostDelete := True;
        Config.ReplaceApacheModules([]);
        Config.ReplacePhpVersions(['php85']);
        Config.ReplacePhpExtensions([]);
        Config.ReplaceNodeVersions(['node-v22']);
        Config.ReplaceVHosts([]);
        Config.Save(Paths);

        AssertTrue(not Config.LoadOrCreate(Paths), 'Current config should not report migration');
        AssertTrue(Config.LastMigrationMessage = '', 'Current config should not set a migration message');
        AssertConfigVersion(Paths.AppConfigFile, 3, 'Current config should remain versioned');
        AssertIntEquals(8080, Config.HttpPort, 'Current config should preserve the HTTP port');
        AssertEquals('Windows', Config.ThemeStyleName, 'Current config should preserve the theme style');
      finally
        Config.Free;
      end;
    finally
      SetEnvironmentVariable('LOCALAPPDATA', PChar(OldLocalAppData));
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestUnknownThemeStylePersistsWithoutMigration;
var
  RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  JsonText: string;
  SavedText: string;
begin
  RootDir := CreateTempRoot('theme-style');
  try
    Paths := BuildPaths(RootDir);
    EnsureTestLayout(Paths);
    JsonText :=
      '{' +
      '"configVersion":3,' +
      '"httpPort":8080,' +
      '"httpsPort":8443,' +
      '"databasePort":3307,' +
      '"hostName":"localhost",' +
      '"documentRoot":"' + StringReplace(Paths.WwwDir, '\', '\\', [rfReplaceAll]) + '",' +
      '"selectedPhpVersion":"php85",' +
      '"selectedNodeVersion":"node-v22",' +
      '"terminalExePath":"bin\\cmder\\cmder.exe",' +
      '"phpProfile":"development",' +
      '"themeStyleName":"MissingStyle",' +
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
      '"nodeVersions":["node-v22"],' +
      '"vhosts":[]' +
      '}';
    WriteTextFile(Paths.AppConfigFile, JsonText);

    Config := TUniWampConfig.Create;
    try
      AssertTrue(not Config.LoadOrCreate(Paths), 'Unknown theme styles should not trigger migration');
      AssertEquals('MissingStyle', Config.ThemeStyleName, 'Unknown theme style should still round-trip through config');
      SavedText := TFile.ReadAllText(Paths.AppConfigFile, TEncoding.UTF8);
      AssertTrue(Pos('"themeStyleName":"MissingStyle"', SavedText) > 0, 'Unknown theme style should remain in the saved config');
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestPartiallyValidConfigMigratesOnlyInvalidValues;
var
  RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  JsonText: string;
begin
  RootDir := CreateTempRoot('partial');
  try
    Paths := BuildPaths(RootDir);
    EnsureTestLayout(Paths);
    JsonText :=
      '{' +
      '"configVersion":1,' +
      '"httpPort":8080,' +
      '"httpsPort":8443,' +
      '"databasePort":3306,' +
      '"hostName":"",' +
      '"documentRoot":"",' +
      '"selectedPhpVersion":"php85",' +
      '"selectedNodeVersion":"node-v22",' +
      '"terminalExePath":"bin\\cmder\\cmder.exe",' +
      '"phpProfile":"development",' +
      '"enableSsl":false,' +
      '"apachePid":0,' +
      '"mariaDbPid":0,' +
      '"apacheRunning":false,' +
      '"mariaDbRunning":false,' +
      '"lastApacheError":"",' +
      '"lastMariaDbError":"",' +
      '"lastHostsSyncStatus":"",' +
      '"apacheEnabledModules":[],' +
      '"phpVersions":[],' +
      '"phpEnabledExtensions":[],' +
      '"phpSettings":{},' +
      '"nodeVersions":[],' +
      '"vhosts":[' +
      '{"serverName":"partial.local","serverAliases":"","documentRoot":"www\\partial","enableSsl":false,"sslCertFile":"ssl\\cert.pem","sslKeyFile":"ssl\\key.pem"}' +
      ']'+
      '}';
    WriteTextFile(Paths.AppConfigFile, JsonText);

    Config := TUniWampConfig.Create;
    try
      AssertTrue(Config.LoadOrCreate(Paths), 'Partially valid config should report migration');
      AssertEquals('localhost', Config.HostName, 'Empty hostname should fall back to localhost');
      AssertEquals(Paths.WwwDir, Config.DocumentRoot, 'Empty document root should fall back to www');
      AssertTrue(SameText(Config.TerminalExePath, 'bin\cmder\cmder.exe'),
        'Portable terminal path should remain relative');
      AssertTrue(SameText(Config.VHosts[0].DocumentRoot, TPath.Combine(Paths.AppRoot, 'www\partial')),
        'Relative vHost document root should resolve to the app root');
      AssertTrue(SameText(Config.VHosts[0].SslCertFile, TPath.Combine(Paths.AppRoot, 'ssl\cert.pem')),
        'Relative vHost SSL cert should resolve to the app root');
      AssertTrue(SameText(Config.VHosts[0].SslKeyFile, TPath.Combine(Paths.AppRoot, 'ssl\key.pem')),
        'Relative vHost SSL key should resolve to the app root');
      AssertTrue(Config.LastMigrationMessage <> '', 'Partially valid config should produce a migration message');
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestLegacyMariaDbPasswordMigratesToProtectedStorage;
var
  RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  JsonText: string;
  SavedText: string;
  ErrorMessage: string;
  OldLocalAppData: string;
begin
  RootDir := CreateTempRoot('legacy-secret');
  try
    SetLocalAppDataForTest(RootDir, OldLocalAppData);
    try
    Paths := BuildPaths(RootDir);
    EnsureTestLayout(Paths);
    JsonText :=
      '{' +
      '"configVersion":1,' +
      '"httpPort":8080,' +
      '"httpsPort":8443,' +
      '"databasePort":3307,' +
      '"hostName":"localhost",' +
      '"documentRoot":"' + StringReplace(Paths.WwwDir, '\', '\\', [rfReplaceAll]) + '",' +
      '"selectedPhpVersion":"php85",' +
      '"selectedNodeVersion":"node-v22",' +
      '"terminalExePath":"bin\\cmder\\cmder.exe",' +
      '"phpProfile":"development",' +
      '"enableSsl":false,' +
      '"apachePid":0,' +
      '"mariaDbPid":0,' +
      '"apacheRunning":false,' +
      '"mariaDbRunning":false,' +
      '"lastApacheError":"",' +
      '"lastMariaDbError":"",' +
      '"lastHostsSyncStatus":"",' +
      '"mariaDbRootPassword":"legacy-secret",' +
      '"apacheEnabledModules":[],' +
      '"phpVersions":["php85"],' +
      '"phpEnabledExtensions":[],' +
      '"phpSettings":{},' +
      '"nodeVersions":["node-v22"],' +
      '"vhosts":[]' +
      '}';
    WriteTextFile(Paths.AppConfigFile, JsonText);

    Config := TUniWampConfig.Create;
    try
      AssertTrue(Config.LoadOrCreate(Paths), 'Legacy MariaDB password should trigger migration');
      AssertEquals('legacy-secret', LoadMariaDbRootPassword(Paths), 'Legacy password should be moved into protected storage');
      SavedText := TFile.ReadAllText(Paths.AppConfigFile, TEncoding.UTF8);
      AssertTrue(Pos('mariaDbRootPassword', SavedText) = 0, 'Migrated config should not persist the MariaDB password field');
    finally
      Config.Free;
    end;
    finally
      SetEnvironmentVariable('LOCALAPPDATA', PChar(OldLocalAppData));
    end;
  finally
    DeleteMariaDbRootPassword(Paths, ErrorMessage);
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestMissingProtectedSecretsProduceMigrationHint;
var
  RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  JsonText: string;
  SavedText: string;
  OldLocalAppData: string;
  SecretDir: string;
  MarkerFile: string;
begin
  RootDir := CreateTempRoot('secret-portability');
  try
    SetLocalAppDataForTest(RootDir, OldLocalAppData);
    try
      Paths := BuildPaths(RootDir);
      EnsureTestLayout(Paths);
      SecretDir := TPath.Combine(RootDir, 'UniWamp\secrets');
      MarkerFile := TPath.Combine(SecretDir, 'install.hash');
      TDirectory.CreateDirectory(SecretDir);
      TFile.WriteAllText(MarkerFile, 'different-install-marker', TEncoding.UTF8);

      JsonText :=
        '{' +
        '"configVersion":3,' +
        '"httpPort":8080,' +
        '"httpsPort":8443,' +
        '"databasePort":3307,' +
        '"hostName":"localhost",' +
        '"documentRoot":"' + StringReplace(Paths.WwwDir, '\', '\\', [rfReplaceAll]) + '",' +
        '"selectedPhpVersion":"php85",' +
        '"selectedNodeVersion":"node-v22",' +
        '"terminalExePath":"bin\\cmder\\cmder.exe",' +
        '"phpProfile":"development",' +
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
        '"nodeVersions":["node-v22"],' +
        '"vhosts":[]' +
        '}';
      WriteTextFile(Paths.AppConfigFile, JsonText);

      Config := TUniWampConfig.Create;
      try
        AssertTrue(not Config.LoadOrCreate(Paths), 'Secret portability hint should not count as a config migration');
        AssertContains(Config.LastMigrationMessage, 'Protected secrets are bound to this UniWamp installation',
          'Startup message should explain the portability boundary');
        SavedText := TFile.ReadAllText(Paths.AppConfigFile, TEncoding.UTF8);
        AssertTrue(Pos('configVersion', SavedText) > 0, 'Config should still be rewritten normally');
      finally
        Config.Free;
      end;
    finally
      SetEnvironmentVariable('LOCALAPPDATA', PChar(OldLocalAppData));
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestConnectionSecretsMigrateFromLegacySyncKeys;
var
  RootDir: string;
  Paths: TAppPaths;
  ErrorMessage: string;
  OldLocalAppData: string;
begin
  RootDir := CreateTempRoot('connection-secret-migration');
  try
    SetLocalAppDataForTest(RootDir, OldLocalAppData);
    try
    Paths := BuildPaths(RootDir);
    EnsureTestLayout(Paths);
    AssertTrue(SaveSecret(Paths, SyncPasswordKey('prod-sftp'), 'legacy-pass', ErrorMessage),
      'Legacy sync password should save');
    AssertTrue(SaveSecret(Paths, SyncKeyPassphraseKey('prod-sftp'), 'legacy-key-pass', ErrorMessage),
      'Legacy sync key passphrase should save');

    AssertEquals('legacy-pass', LoadConnectionPassword(Paths, 'prod-sftp'),
      'Connection password should migrate from the legacy sync key');
    AssertEquals('legacy-key-pass', LoadConnectionKeyPassphrase(Paths, 'prod-sftp'),
      'Connection key passphrase should migrate from the legacy sync key');
    AssertTrue(not HasSecret(Paths, SyncPasswordKey('prod-sftp')),
      'Legacy sync password should be deleted after migration');
    AssertTrue(not HasSecret(Paths, SyncKeyPassphraseKey('prod-sftp')),
      'Legacy sync key passphrase should be deleted after migration');
    finally
      SetEnvironmentVariable('LOCALAPPDATA', PChar(OldLocalAppData));
    end;
  finally
    DeleteAllConnectionSecrets(Paths, 'prod-sftp');
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestAkauntingRecipeWritesMysqlEnvFile;
var
  CatalogFile: string;
  Catalog: TScriptCatalog;
  Item: TScriptCatalogItem;
  Step: TScriptStep;
  FoundEnvStep: Boolean;
begin
  CatalogFile := TPath.GetFullPath(TPath.Combine(ExtractFileDir(ParamStr(0)), '..\scripts\catalog.json'));
  Catalog := TScriptCatalog.LoadFromFile(CatalogFile);
  try
    AssertTrue(Catalog.FindById('akaunting', Item), 'Akaunting recipe should exist in the script catalog');
    FoundEnvStep := False;
    for Step in Item.Steps do
      if SameText(Step.StepType, 'write_file') and (Pos('/.env', Step.Destination) > 0) then
      begin
        FoundEnvStep := True;
        AssertContains(Step.Content, 'DB_CONNECTION=mysql',
          'Akaunting .env should force the MySQL/MariaDB connection');
        AssertContains(Step.Content, 'DB_DATABASE=${dbName}',
          'Akaunting .env should use the generated database name');
        AssertContains(Step.Content, 'DB_USERNAME=${dbUser}',
          'Akaunting .env should use the generated database user');
        AssertContains(Step.Content, 'DB_PASSWORD=${dbPassword}',
          'Akaunting .env should use the generated database password');
      end;
    AssertTrue(FoundEnvStep, 'Akaunting recipe should generate a .env file before running migrations');
  finally
    Catalog.Free;
  end;
end;

procedure TestErpsaasRecipeWritesMysqlEnvFile;
var
  CatalogFile: string;
  Catalog: TScriptCatalog;
  Item: TScriptCatalogItem;
  Step: TScriptStep;
  FoundEnvStep: Boolean;
begin
  CatalogFile := TPath.GetFullPath(TPath.Combine(ExtractFileDir(ParamStr(0)), '..\scripts\catalog.json'));
  Catalog := TScriptCatalog.LoadFromFile(CatalogFile);
  try
    AssertTrue(Catalog.FindById('erpsaas', Item), 'ERPSAAS recipe should exist in the script catalog');
    FoundEnvStep := False;
    for Step in Item.Steps do
      if SameText(Step.StepType, 'write_file') and (Pos('/.env', Step.Destination) > 0) then
      begin
        FoundEnvStep := True;
        AssertContains(Step.Content, 'DB_CONNECTION=mysql',
          'ERPSAAS .env should force the MySQL/MariaDB connection');
        AssertContains(Step.Content, 'DB_DATABASE=${dbName}',
          'ERPSAAS .env should use the generated database name');
        AssertContains(Step.Content, 'DB_USERNAME=${dbUser}',
          'ERPSAAS .env should use the generated database user');
        AssertContains(Step.Content, 'DB_PASSWORD=${dbPassword}',
          'ERPSAAS .env should use the generated database password');
      end;
    AssertTrue(FoundEnvStep, 'ERPSAAS recipe should generate a .env file before running migrations');
  finally
    Catalog.Free;
  end;
end;

procedure TestProjectRestoreRollsBackWhenHostsSyncFails;
var
  RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Manager: IVHostManager;
  ResultInfo: TRuntimeActionResult;
  OldHostsFile: string;
  InvalidHostsPath: string;
begin
  RootDir := CreateTempRoot('vhost-rollback');
  try
    Paths := BuildPaths(RootDir);
    EnsureTestLayout(Paths);
    TTemplateRenderer.EnsureDefaultTemplates(Paths);
    InvalidHostsPath := TPath.Combine(RootDir, 'hosts-blocked');
    TDirectory.CreateDirectory(InvalidHostsPath);
    OldHostsFile := GetEnvironmentVariable('UNIWAMP_HOSTS_FILE');
    SetEnvironmentVariable('UNIWAMP_HOSTS_FILE', PChar(InvalidHostsPath));
    Config := TUniWampConfig.Create;
    try
      AssertTrue(Config.LoadOrCreate(Paths), 'Test config should load');
      Manager := TVHostManager.Create(Paths, Config);
      ResultInfo := Manager.AddVHost('restore-rollback.local', TPath.Combine(Paths.WwwDir, 'restore-rollback'),
        '', False);
      AssertTrue(not ResultInfo.Success, 'VHost save should fail when hosts sync fails');
      AssertContains(ResultInfo.Message, 'VHost save failed', 'Failure should be reported as a rollback');
      AssertIntEquals(0, Length(Config.VHosts), 'Config should roll back the failed vHost');
      AssertTrue(Pos('restore-rollback.local', TFile.ReadAllText(Paths.ApacheVHostsConfFile, TEncoding.UTF8)) = 0,
        'Generated vHost config should not keep the rolled-back vHost');
    finally
      Config.Free;
      SetEnvironmentVariable('UNIWAMP_HOSTS_FILE', PChar(OldHostsFile));
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestDeleteVHostLeavesExternalSslFilesUntouched;
var
  RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Manager: IVHostManager;
  ResultInfo: TRuntimeActionResult;
  OldHostsFile: string;
  HostsFilePath: string;
  CertFile: string;
  KeyFile: string;
  Entry: TVHostEntry;
begin
  RootDir := CreateTempRoot('vhost-ssl-cleanup');
  try
    Paths := BuildPaths(RootDir);
    EnsureTestLayout(Paths);
    TTemplateRenderer.EnsureDefaultTemplates(Paths);
    HostsFilePath := TPath.Combine(RootDir, 'hosts');
    OldHostsFile := GetEnvironmentVariable('UNIWAMP_HOSTS_FILE');
    SetEnvironmentVariable('UNIWAMP_HOSTS_FILE', PChar(HostsFilePath));
    CertFile := TPath.Combine(RootDir, 'external-cert.crt');
    KeyFile := TPath.Combine(RootDir, 'external-key.key');
    TFile.WriteAllText(CertFile, 'cert', TEncoding.ASCII);
    TFile.WriteAllText(KeyFile, 'key', TEncoding.ASCII);
    Config := TUniWampConfig.Create;
    try
      AssertTrue(Config.LoadOrCreate(Paths), 'Test config should load');
      Entry.ServerName := 'externalssl.local';
      Entry.ServerAliases := '';
      Entry.DocumentRoot := TPath.Combine(Paths.WwwDir, 'externalssl');
      Entry.EnableSsl := True;
      Entry.SslCertFile := CertFile;
      Entry.SslKeyFile := KeyFile;
      Entry.PinnedSyncUploadProfile := '';
      Entry.PinnedSyncDownloadProfile := '';
      Config.AddOrUpdateVHost(Entry);
      Manager := TVHostManager.Create(Paths, Config);
      ResultInfo := Manager.DeleteVHost('externalssl.local');
      AssertTrue(ResultInfo.Success, ResultInfo.Message);
      AssertTrue(FileExists(CertFile), 'External certificate should not be deleted.');
      AssertTrue(FileExists(KeyFile), 'External key should not be deleted.');
      AssertIntEquals(0, Length(Config.VHosts), 'Config should remove the vHost.');
    finally
      Config.Free;
      SetEnvironmentVariable('UNIWAMP_HOSTS_FILE', PChar(OldHostsFile));
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestProjectRestoreRejectsUnsafeArchiveFileName;
var
  RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  BackupDir: string;
  OutsideArchiveFile: string;
  ManifestFile: string;
  ManifestJson: string;
  BackupService: TProjectBackupService;
  Manifest: TProjectBackupManifest;
  NormalizedName: string;
  ValidationError: string;
begin
  RootDir := CreateTempRoot('project-restore-manifest-safety');
  try
    Paths := BuildPaths(RootDir);
    EnsureTestLayout(Paths);
    TTemplateRenderer.EnsureDefaultTemplates(Paths);
    BackupDir := TPath.Combine(RootDir, 'backups');
    TDirectory.CreateDirectory(BackupDir);
    OutsideArchiveFile := TPath.Combine(RootDir, 'outside.zip');
    TFile.WriteAllText(OutsideArchiveFile, 'zip', TEncoding.ASCII);
    ManifestFile := TPath.Combine(BackupDir, 'backup.json');
    ManifestJson :=
      '{' +
      '"backupKind":"project",' +
      '"createdAtUtc":"2026-07-26T00:00:00Z",' +
      '"uniwampVersion":"1",' +
      '"serverName":"localhost",' +
      '"serverAliases":"",' +
      '"documentRoot":"www\\restore-safe",' +
      '"enableSsl":false,' +
      '"sslCertFile":"server.crt",' +
      '"sslKeyFile":"server.key",' +
      '"projectArchiveFile":"..\\outside.zip",' +
      '"projectArchiveSha256":"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",' +
      '"metadataFileName":"metadata.json"' +
      '}';
    TFile.WriteAllText(ManifestFile, ManifestJson, TEncoding.UTF8);
    AssertTrue(ValidateServerName('localhost', NormalizedName, ValidationError),
      'Sanity check should accept localhost');
    Config := TUniWampConfig.Create;
    try
      AssertTrue(Config.LoadOrCreate(Paths), 'Test config should load');
      BackupService := TProjectBackupService.Create(Paths, Config);
      try
        AssertTrue(not BackupService.ValidateRestoreManifest(ManifestFile, Manifest, ValidationError),
          'Manifest validation should reject unsafe archive file names');
        AssertContains(ValidationError, 'projectArchiveFile must be a plain file name',
          'Manifest validation should report the archive filename error');
      finally
        BackupService.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    if FileExists(OutsideArchiveFile) then
      TFile.Delete(OutsideArchiveFile);
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestLegacyRootMigrationT1;
var
  RootDir, NewRoot, OldRoot, ExtRoot, OldLocalAppData: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  VHosts: TArray<TVHostEntry>;
begin
  RootDir := CreateTempRoot('t1');
  NewRoot := TPath.Combine(RootDir, 'newroot');
  OldRoot := TPath.Combine(RootDir, 'oldroot');
  ExtRoot := TPath.Combine(RootDir, 'external');
  try
    SetLocalAppDataForTest(CreateTempRoot('t1-lad'), OldLocalAppData);
    try
      Paths := BuildPaths(NewRoot);
      EnsureTestLayout(Paths);
      WriteTextFile(Paths.AppConfigFile, BuildConfigJson(TPath.Combine(OldRoot, 'www'),
        VHostJson('genuine.local', TPath.Combine(OldRoot, 'www\site'), '', '') + ',' +
        VHostJson('external.local', TPath.Combine(ExtRoot, 'www\blog'), '', '')));

      Config := TUniWampConfig.Create;
      try
        AssertTrue(Config.LoadOrCreate(Paths), 'T1: legacy-root migration should be reported');
        AssertTrue(SameText(Config.DocumentRoot, TPath.Combine(NewRoot, 'www')),
          'T1: document root should migrate to the new root');
        VHosts := Config.VHosts;
        AssertIntEquals(2, Length(VHosts), 'T1: both virtual hosts should remain');
        AssertTrue(SameText(VHosts[0].DocumentRoot, TPath.Combine(NewRoot, 'www\site')),
          'T1: genuine virtual host should migrate to the new root');
        AssertTrue(SameText(VHosts[1].DocumentRoot, TPath.Combine(ExtRoot, 'www\blog')),
          'T1: external virtual host must remain unchanged');
        AssertContains(Config.LastMigrationMessage, 'Migrated', 'T1: migration should be reported');
      finally
        Config.Free;
      end;
    finally
      SetEnvironmentVariable('LOCALAPPDATA', PChar(OldLocalAppData));
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestLegacyRootDefaultDocumentRootT2;
var
  RootDir, NewRoot, OldLocalAppData: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
begin
  RootDir := CreateTempRoot('t2');
  NewRoot := TPath.Combine(RootDir, 'root');
  try
    SetLocalAppDataForTest(CreateTempRoot('t2-lad'), OldLocalAppData);
    try
      Paths := BuildPaths(NewRoot);
      EnsureTestLayout(Paths);
      WriteTextFile(Paths.AppConfigFile, BuildConfigJson(TPath.Combine(NewRoot, 'www'), ''));

      Config := TUniWampConfig.Create;
      try
        AssertTrue(not Config.LoadOrCreate(Paths),
          'T2: the default <root>\www document root must not trigger migration');
        AssertTrue(Config.LastMigrationMessage = '', 'T2: no migration message is expected');
        AssertTrue(SameText(Config.DocumentRoot, Paths.WwwDir),
          'T2: document root should stay at the application www directory');
      finally
        Config.Free;
      end;
    finally
      SetEnvironmentVariable('LOCALAPPDATA', PChar(OldLocalAppData));
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestLegacyRootExternalDocumentRootT3;
var
  RootDir, NewRoot, ExtRoot, ExternalDocRoot, OldLocalAppData: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
begin
  RootDir := CreateTempRoot('t3');
  NewRoot := TPath.Combine(RootDir, 'root');
  ExtRoot := TPath.Combine(RootDir, 'external');
  ExternalDocRoot := TPath.Combine(ExtRoot, 'mysite');
  try
    SetLocalAppDataForTest(CreateTempRoot('t3-lad'), OldLocalAppData);
    try
      Paths := BuildPaths(NewRoot);
      EnsureTestLayout(Paths);
      WriteTextFile(Paths.AppConfigFile, BuildConfigJson(ExternalDocRoot, ''));

      Config := TUniWampConfig.Create;
      try
        AssertTrue(not Config.LoadOrCreate(Paths),
          'T3: an external document root without a www anchor must not trigger migration');
        AssertTrue(SameText(Config.DocumentRoot, ExternalDocRoot),
          'T3: external document root must remain unchanged');
      finally
        Config.Free;
      end;
    finally
      SetEnvironmentVariable('LOCALAPPDATA', PChar(OldLocalAppData));
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestLegacyRootExternalAnchorPathT4;
var
  RootDir, NewRoot, ExtRoot, ExternalWwwPath, ExternalVHostPath, OldLocalAppData: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  VHosts: TArray<TVHostEntry>;
begin
  RootDir := CreateTempRoot('t4');
  NewRoot := TPath.Combine(RootDir, 'root');
  ExtRoot := TPath.Combine(RootDir, 'external');
  ExternalWwwPath := TPath.Combine(ExtRoot, 'www\blog');
  ExternalVHostPath := TPath.Combine(ExtRoot, 'www\site');
  try
    SetLocalAppDataForTest(CreateTempRoot('t4-lad'), OldLocalAppData);
    try
      Paths := BuildPaths(NewRoot);
      EnsureTestLayout(Paths);
      WriteTextFile(Paths.AppConfigFile, BuildConfigJson(ExternalWwwPath,
        VHostJson('external.local', ExternalVHostPath, '', '')));

      Config := TUniWampConfig.Create;
      try
        AssertTrue(not Config.LoadOrCreate(Paths),
          'T4: a path containing \www\ must never be read as a legacy UniWamp root');
        AssertTrue(SameText(Config.DocumentRoot, ExternalWwwPath),
          'T4: external document root containing \www\ must remain unchanged');
        VHosts := Config.VHosts;
        AssertIntEquals(1, Length(VHosts), 'T4: the external virtual host should remain');
        AssertTrue(SameText(VHosts[0].DocumentRoot, ExternalVHostPath),
          'T4: external virtual host containing \www\ must remain unchanged');
      finally
        Config.Free;
      end;
    finally
      SetEnvironmentVariable('LOCALAPPDATA', PChar(OldLocalAppData));
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestLegacyRootExternalBinSslT5;
var
  RootDir, NewRoot, ExtRoot, ExtBinPath, ExtSslCert, ExtSslKey, OldLocalAppData: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  VHosts: TArray<TVHostEntry>;
begin
  RootDir := CreateTempRoot('t5');
  NewRoot := TPath.Combine(RootDir, 'root');
  ExtRoot := TPath.Combine(RootDir, 'external');
  ExtBinPath := TPath.Combine(ExtRoot, 'bin\project');
  ExtSslCert := TPath.Combine(ExtRoot, 'ssl\server.crt');
  ExtSslKey := TPath.Combine(ExtRoot, 'ssl\server.key');
  try
    SetLocalAppDataForTest(CreateTempRoot('t5-lad'), OldLocalAppData);
    try
      Paths := BuildPaths(NewRoot);
      EnsureTestLayout(Paths);
      WriteTextFile(Paths.AppConfigFile, BuildConfigJson(TPath.Combine(NewRoot, 'www'),
        VHostJson('external.local', ExtBinPath, ExtSslCert, ExtSslKey)));

      Config := TUniWampConfig.Create;
      try
        AssertTrue(not Config.LoadOrCreate(Paths),
          'T5: external \bin\ and \ssl\ paths must not trigger migration');
        VHosts := Config.VHosts;
        AssertIntEquals(1, Length(VHosts), 'T5: the external virtual host should remain');
        AssertTrue(SameText(VHosts[0].DocumentRoot, ExtBinPath),
          'T5: external \bin\ document root must remain unchanged');
        AssertTrue(SameText(VHosts[0].SslCertFile, ExtSslCert),
          'T5: external \ssl\ certificate path must remain unchanged');
        AssertTrue(SameText(VHosts[0].SslKeyFile, ExtSslKey),
          'T5: external \ssl\ key path must remain unchanged');
      finally
        Config.Free;
      end;
    finally
      SetEnvironmentVariable('LOCALAPPDATA', PChar(OldLocalAppData));
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TestLegacyRootOrderingT6;
  function RunOrder(const ExternalFirst: Boolean): Boolean;
  var
    RootDir, NewRoot, OldRoot, ExtRoot, OldLocalAppData, VHostsJson: string;
    Paths: TAppPaths;
    Config: TUniWampConfig;
    VHosts: TArray<TVHostEntry>;
    GenuinePath, ExternalPath: string;
  begin
    RootDir := CreateTempRoot('t6');
    NewRoot := TPath.Combine(RootDir, 'newroot');
    OldRoot := TPath.Combine(RootDir, 'oldroot');
    ExtRoot := TPath.Combine(RootDir, 'external');
    GenuinePath := TPath.Combine(OldRoot, 'www\genuine');
    ExternalPath := TPath.Combine(ExtRoot, 'www\external');
    try
      SetLocalAppDataForTest(CreateTempRoot('t6-lad'), OldLocalAppData);
      try
        Paths := BuildPaths(NewRoot);
        EnsureTestLayout(Paths);
        if ExternalFirst then
          VHostsJson := VHostJson('external.local', ExternalPath, '', '') + ',' +
            VHostJson('genuine.local', GenuinePath, '', '')
        else
          VHostsJson := VHostJson('genuine.local', GenuinePath, '', '') + ',' +
            VHostJson('external.local', ExternalPath, '', '');
        WriteTextFile(Paths.AppConfigFile,
          BuildConfigJson(TPath.Combine(OldRoot, 'www'), VHostsJson));

        Config := TUniWampConfig.Create;
        try
          Config.LoadOrCreate(Paths);
          VHosts := Config.VHosts;
          AssertIntEquals(2, Length(VHosts), 'T6: both virtual hosts should remain');
          // Locate both by name so the assertion is order independent.
          if SameText(VHosts[0].ServerName, 'genuine.local') then
          begin
            AssertTrue(SameText(VHosts[0].DocumentRoot, TPath.Combine(NewRoot, 'www\genuine')),
              'T6: genuine virtual host should migrate regardless of order');
            AssertTrue(SameText(VHosts[1].DocumentRoot, ExternalPath),
              'T6: external virtual host must remain unchanged regardless of order');
          end
          else
          begin
            AssertTrue(SameText(VHosts[1].DocumentRoot, TPath.Combine(NewRoot, 'www\genuine')),
              'T6: genuine virtual host should migrate regardless of order');
            AssertTrue(SameText(VHosts[0].DocumentRoot, ExternalPath),
              'T6: external virtual host must remain unchanged regardless of order');
          end;
          Result := True;
        finally
          Config.Free;
        end;
      finally
        SetEnvironmentVariable('LOCALAPPDATA', PChar(OldLocalAppData));
      end;
    finally
      TDirectory.Delete(RootDir, True);
    end;
  end;
begin
  AssertTrue(RunOrder(True), 'T6: migration must be independent of vhost order (external first)');
  AssertTrue(RunOrder(False), 'T6: migration must be independent of vhost order (genuine first)');
end;

function PortabilityBuildPaths(const Root, RepoRoot: string): TAppPaths;
begin
  Result := Default(TAppPaths);
  Result.AppRoot := Root;
  Result.BinDir := TPath.Combine(Root, 'bin');
  Result.ConfigDir := TPath.Combine(Root, 'config');
  Result.GeneratedConfigDir := TPath.Combine(Result.ConfigDir, 'generated');
  Result.TemplatesDir := TPath.Combine(RepoRoot, 'templates');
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
  Result.ApacheDir := TPath.Combine(Result.RuntimeDir, 'apache');
  Result.ApacheBinDir := TPath.Combine(Result.ApacheDir, 'bin');
  Result.ApacheConfDir := TPath.Combine(Result.ApacheDir, 'conf');
  Result.MariaDbDir := TPath.Combine(Result.RuntimeDir, 'mariadb');
  Result.MariaDbBinDir := TPath.Combine(Result.MariaDbDir, 'bin');
  Result.PhpDir := TPath.Combine(Result.RuntimeDir, 'php');
  Result.NodeDir := TPath.Combine(Result.RuntimeDir, 'nodejs');
  Result.HomeDir := TPath.Combine(Root, 'home');
  Result.AdminerDir := TPath.Combine(Result.HomeDir, 'adminer');
  Result.DashboardDir := TPath.Combine(Result.HomeDir, 'dashboard');
  Result.LogsDir := TPath.Combine(Root, 'logs');
  Result.TmpDir := TPath.Combine(Root, 'tmp');
  Result.WwwDir := TPath.Combine(Root, 'www');
  Result.VHostsDir := Result.WwwDir;
  Result.SslDir := TPath.Combine(Root, 'ssl');
  Result.StateFile := TPath.Combine(Result.ConfigDir, 'state.json');
  Result.AppConfigFile := TPath.Combine(Result.ConfigDir, 'uniwamp.json');
  Result.MariaDbIniFile := TPath.Combine(Result.GeneratedConfigDir, 'mariadb.ini');
  Result.ActivePhpIniFile := TPath.Combine(Result.GeneratedConfigDir, 'php.ini');
  Result.EnvBatFile := TPath.Combine(Result.GeneratedConfigDir, 'env.bat');
  Result.ApacheHttpdConfFile := TPath.Combine(Result.GeneratedConfigDir, 'httpd.conf');
  Result.ApacheSslConfFile := TPath.Combine(Result.GeneratedConfigDir, 'httpd-ssl.conf');
  Result.ApacheVHostsConfFile := TPath.Combine(Result.GeneratedConfigDir, 'httpd-vhosts.conf');
end;

procedure PortabilityEnsureDirs(const Paths: TAppPaths);
const
  DirCount = 9;
var
  Dirs: array[0..DirCount - 1] of string;
  Dir: string;
begin
  Dirs[0] := Paths.ConfigDir;
  Dirs[1] := Paths.GeneratedConfigDir;
  Dirs[2] := Paths.ApacheConfDir;
  Dirs[3] := Paths.AdminerDir;
  Dirs[4] := Paths.DashboardDir;
  Dirs[5] := Paths.LogsDir;
  Dirs[6] := Paths.TmpDir;
  Dirs[7] := Paths.WwwDir;
  Dirs[8] := Paths.SslDir;
  for Dir in Dirs do
    EnsureDirectory(Dir);
end;

function PortabilityPhpApacheModuleName(const SelectedPhpVersion: string): string;
begin
  if SelectedPhpVersion.StartsWith('php7', True) then
    Result := 'php7apache2_4.dll'
  else
    Result := 'php8apache2_4.dll';
end;

procedure PortabilityGenerate(const FixtureRoot, RepoRoot, PhpVersion, Mode: string);
var
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Generator: TConfigurationGenerator;
  NormalizedMode, SelectedPhpDir, NodeDir, ApacheModuleDir, PhpModule: string;
  TemplateFiles: array[0..3] of string;
  TemplateFile: string;
begin
  NormalizedMode := LowerCase(Trim(Mode));
  if (NormalizedMode <> 'full') and (NormalizedMode <> 'php') then
    raise Exception.Create('Unknown portability generation mode: ' + Mode);
  if not TDirectory.Exists(FixtureRoot) then
    raise Exception.Create('Fixture root does not exist: ' + FixtureRoot);

  Paths := PortabilityBuildPaths(FixtureRoot, RepoRoot);
  TemplateFiles[0] := Paths.ApacheTemplateFile;
  TemplateFiles[1] := Paths.ApacheVHostsTemplateFile;
  TemplateFiles[2] := Paths.MariaDbTemplateFile;
  TemplateFiles[3] := Paths.PhpTemplateFile;
  for TemplateFile in TemplateFiles do
    if not FileExists(TemplateFile) then
      raise Exception.Create('Template file not found: ' + TemplateFile);

  PortabilityEnsureDirs(Paths);
  SelectedPhpDir := TPath.Combine(Paths.PhpDir, PhpVersion);
  EnsureDirectory(TPath.Combine(SelectedPhpDir, 'ext'));
  EnsureDirectory(Paths.ApacheBinDir);
  EnsureDirectory(Paths.MariaDbBinDir);
  EnsureDirectory(Paths.NodeDir);
  EnsureDirectory(TPath.Combine(Paths.NodeDir, 'node18'));
  NodeDir := TPath.Combine(Paths.NodeDir, 'node18');

  Config := TUniWampConfig.Create;
  Generator := nil;
  try
    Config.SetDefaults(Paths);
    Config.SelectedPhpVersion := PhpVersion;
    Config.SelectedNodeVersion := 'node18';
    Config.DocumentRoot := Paths.WwwDir;
    Config.PhpProfile := 'development';
    Config.ReplacePhpExtensions(['php_mysqli.dll', 'php_pdo_mysql.dll']);
    Generator := TConfigurationGenerator.Create(Paths, Config);
    if NormalizedMode = 'full' then
    begin
      ApacheModuleDir := TPath.Combine(TPath.Combine(TPath.Combine(RepoRoot, 'runtime'), 'apache'), 'modules');
      PhpModule := TPath.Combine(SelectedPhpDir, PortabilityPhpApacheModuleName(PhpVersion));
      if FileExists(TPath.Combine(RepoRoot, 'runtime\php\' + PhpVersion + '\' + PortabilityPhpApacheModuleName(PhpVersion))) then
        PhpModule := TPath.Combine(RepoRoot, 'runtime\php\' + PhpVersion + '\' + PortabilityPhpApacheModuleName(PhpVersion));
      Generator.GenerateApacheConfig(ApacheModuleDir, PhpModule);
      Generator.GenerateMariaDbConfig;
      Generator.GenerateVHostConfig;
      Generator.GenerateEnvBat(Paths.WwwDir, SelectedPhpDir, NodeDir);
    end;
    Generator.GeneratePhpConfig(SelectedPhpDir);
  finally
    Generator.Free;
    Config.Free;
  end;
  Writeln('Portability configs generated: mode=' + NormalizedMode + ' php=' + PhpVersion + ' root=' + FixtureRoot);
end;

var
  RealTempDir, SentinelPath, FixtureRoot, SentinelToken, SentinelText: string;
  SentinelBefore, SentinelAfter: TBytes;
  CleanupFailure: string;
begin
  if (ParamCount >= 5) and SameText(ParamStr(1), '--generate-portability') then
  begin
    try
      PortabilityGenerate(ParamStr(2), ParamStr(3), ParamStr(4), ParamStr(5));
      Halt(0);
    except
      on E: Exception do
      begin
        Writeln('Portability generation failed: ' + E.ClassName + ': ' + E.Message);
        Halt(1);
      end;
    end;
  end;
  HarnessIsolation := nil;
  CleanupFailure := '';
  SentinelToken := TGuid.NewGuid.ToString;
  SentinelToken := StringReplace(SentinelToken, '{', '', [rfReplaceAll]);
  SentinelToken := StringReplace(SentinelToken, '}', '', [rfReplaceAll]);
  RealTempDir := TPath.GetTempPath;
  SentinelPath := TPath.Combine(RealTempDir, 'UniWamp-br01-sentinel-' + SentinelToken + '.txt');
  SentinelText := 'BR01 external sentinel; must survive the fixture lifecycle unchanged.';
  TFile.WriteAllText(SentinelPath, SentinelText, TEncoding.UTF8);
  SentinelBefore := ReadFileBytes(SentinelPath);
  try
    try
    HarnessIsolation := TTestIsolation.Create('CH', RealTempDir);
    FixtureRoot := HarnessIsolation.RootDir;
    try
      try
        HarnessIsolation.ApplyTempOverride;
        DefaultHostsFile := HarnessIsolation.CreateHostsFile('127.0.0.1 localhost' + sLineBreak);
        HarnessIsolation.ApplyHostsOverride(DefaultHostsFile);
        HarnessIsolation.ApplyLocalAppDataOverride;
        Writeln('[1] MalformedConfigRecovery'); TestMalformedConfigRecovery;
    Writeln('[2] CurrentConfigDoesNotMigrate'); TestCurrentConfigDoesNotMigrate;
    Writeln('[3] UnknownThemeStylePersistsWithoutMigration'); TestUnknownThemeStylePersistsWithoutMigration;
    Writeln('[4] RelativePathMigration'); TestRelativePathMigration;
    Writeln('[5] InvalidPortsAndDefaults'); TestInvalidPortsAndDefaults;
    Writeln('[6] PartiallyValidConfigMigratesOnlyInvalidValues'); TestPartiallyValidConfigMigratesOnlyInvalidValues;
    Writeln('[7] LegacyMariaDbPasswordMigratesToProtectedStorage'); TestLegacyMariaDbPasswordMigratesToProtectedStorage;
    Writeln('[8] MissingProtectedSecretsProduceMigrationHint'); TestMissingProtectedSecretsProduceMigrationHint;
    Writeln('[9] ConnectionSecretsMigrateFromLegacySyncKeys'); TestConnectionSecretsMigrateFromLegacySyncKeys;
    Writeln('[10] AkauntingRecipeWritesMysqlEnvFile'); TestAkauntingRecipeWritesMysqlEnvFile;
    Writeln('[11] ErpsaasRecipeWritesMysqlEnvFile'); TestErpsaasRecipeWritesMysqlEnvFile;
    Writeln('[12] ProjectRestoreRollsBackWhenHostsSyncFails'); TestProjectRestoreRollsBackWhenHostsSyncFails;
    Writeln('[13] DeleteVHostLeavesExternalSslFilesUntouched'); TestDeleteVHostLeavesExternalSslFilesUntouched;
    Writeln('[14] ProjectRestoreRejectsUnsafeArchiveFileName'); TestProjectRestoreRejectsUnsafeArchiveFileName;
    Writeln('[15] AtomicSaveCreatesDirectoryAndFile'); TestAtomicSaveCreatesDirectoryAndFile;
    Writeln('Legacy-root migration regression tests:');
    TestLegacyRootMigrationT1; Writeln('  T1 PASS - normal portable-root migration');
    TestLegacyRootDefaultDocumentRootT2; Writeln('  T2 PASS - default document root');
    TestLegacyRootExternalDocumentRootT3; Writeln('  T3 PASS - external document root');
    TestLegacyRootExternalAnchorPathT4; Writeln('  T4 PASS - external path containing \www\');
    TestLegacyRootExternalBinSslT5; Writeln('  T5 PASS - external paths containing \bin\ or \ssl\');
    TestLegacyRootOrderingT6; Writeln('  T6 PASS - vhost ordering independence');
      finally
        try
          HarnessIsolation.Cleanup;
        except
          on E: Exception do
            CleanupFailure := E.ClassName + ': ' + E.Message;
        end;
      end;
      AssertTrue(TFile.Exists(SentinelPath), 'External sentinel must survive fixture cleanup');
      SentinelAfter := ReadFileBytes(SentinelPath);
      AssertTrue(BytesEqual(SentinelBefore, SentinelAfter),
        'External sentinel content must be unchanged after fixture cleanup');
      AssertTrue(not TDirectory.Exists(FixtureRoot), 'Fixture root must be removed by cleanup');
      if CleanupFailure <> '' then
        raise Exception.Create('Isolation cleanup failed: ' + CleanupFailure);
      Writeln('Config harness passed.');
    finally
      FreeAndNil(HarnessIsolation);
    end;
    finally
      if TFile.Exists(SentinelPath) then
        TFile.Delete(SentinelPath);
    end;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName + ': ' + E.Message);
      if CleanupFailure <> '' then
        Writeln('Isolation cleanup failed: ' + CleanupFailure);
      Writeln(E.StackTrace);
      Halt(1);
    end;
  end;
end.
