unit Test.UniWamp.VHostManager;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  Core.UniWamp.Config,
  Core.UniWamp.Paths,
  Core.UniWamp.HostsFileService,
  Core.UniWamp.VHostManager,
  Core.UniWamp.VHostTransaction;

type
  [TestFixture]
  TVHostManagerTests = class
  public
    [Test]
    procedure TestDeleteVHostReportsHostsSyncFailureWithoutRemovingConfig;
    [Test]
    procedure TestDeleteVHostKeepsProjectDocumentRootIntact;
    [Test]
    procedure TestGenerateSslCertificateFailsExplicitlyWhenToolchainMissing;
  end;

  { BR07-R1 hosts-file preservation fixtures (BR07-T16..BR07-T35). The dedicated
    Test.UniWamp.HostsFile.pas unit is not added here; these tests live in the
    existing suite and keep the BR07-Txx identifiers in their names. }
  [TestFixture]
  THostsFileBR07Tests = class
  public
    [Test] procedure TestT16ExistingEntriesPreservedExactly;
    [Test] procedure TestT17DuplicateExternalHostnamesLeftUntouched;
    [Test] procedure TestT18WindowsCrlfManagedBlock;
    [Test] procedure TestT19LfManagedBlock;
    [Test] procedure TestT20MissingFinalNewlinePreserved;
    [Test] procedure TestT21Utf8BomPreserved;
    [Test] procedure TestT22Utf16LeBomRejected;
    [Test] procedure TestT23Utf16BeBomRejected;
    [Test] procedure TestT24MixedLineEndingPreservation;
    [Test] procedure TestT25MarkerLikeTextInCommentPreserved;
    [Test] procedure TestT26MissingClosingMarkerRejected;
    [Test] procedure TestT27MissingOpeningMarkerRejected;
    [Test] procedure TestT28DuplicateBlockRejected;
    [Test] procedure TestT29NestedBlockRejected;
    [Test] procedure TestT30ReversedMarkersRejected;
    [Test] procedure TestT31NoOpUpdateAvoidsRewrite;
    [Test] procedure TestT32AccessDeniedPreservesOriginal;
    [Test] procedure TestT33BackupFailurePreservesOriginal;
    [Test] procedure TestT34UnmanagedRegionsByteExact;
    [Test] procedure TestT35ConcurrentModificationConflict;
  end;

  { BR07-B transactional vHost recovery fixtures (BR07-T36..BR07-T45 plus the
    hosts managed-region conflict and rollback-cleanup cases). }
  [TestFixture]
  TVHostTransactionBR07Tests = class
  private
    FPaths: TAppPaths;
    FConfig: TUniWampConfig;
    FHostsPath: string;
    FHostsFailWrites: Integer;
    FConfigFailSaves: Integer;
    FHostsEditOnConfigFail: Integer;
    FCertFail: Boolean;
    FCertWritesPartial: Boolean;
    FApacheGenFail: Boolean;
    FApacheRunning: Boolean;
    FApacheRestartFail: Boolean;
    FApacheReadyFail: Boolean;
    FApacheStartFail: Boolean;
    FRestartCalls: Integer;
    FStartCalls: Integer;
    FFailRollbackStep: string;
    procedure ResetProbes;
    procedure PrepareFixture(const RootDir, HostsInitial: string);
    function NewManager: TVHostManager;
    procedure ConfigureManager(Manager: TVHostManager);
    procedure ConfigureHosts(Service: THostsFileService);
    procedure HostsWriteFail(const FileName: string; const Content: TBytes; const BackupFileName: string);
    function GenerateCertificate(const CommonName, CertFile, KeyFile: string; out ErrorMessage: string): Boolean;
    function PersistConfig(out ErrorMessage: string): Boolean;
    function GenerateApacheConfig(out ErrorMessage: string): Boolean;
    function ApacheIsRunningProbe: Boolean;
    function ApacheRestartProbe(out ErrorMessage: string): Boolean;
    function ApacheWaitReadyProbe(out ErrorMessage: string): Boolean;
    function ApacheStartProbe(out ErrorMessage: string): Boolean;
    function RollbackFilter(const StepName: string; out ErrorMessage: string): Boolean;
  public
    [Test] procedure TestT36SuccessfulIsolatedVHostCreation;
    [Test] procedure TestT36bMissingOrInvalidInputRejectedBeforeMutation;
    [Test] procedure TestT37FailedHostsUpdateRestoresPreviousState;
    [Test] procedure TestT38ConfigurationSaveFailureRollsBackMutations;
    [Test] procedure TestT39CertificateFailurePreservesPriorCertificatesAndData;
    [Test] procedure TestT39bBuiltInCertificateFailurePreservesPriorFiles;
    [Test] procedure TestT40ApacheGenerationFailureRestoresGeneratedConfig;
    [Test] procedure TestT41ApacheRestartFailureRestoresPreviousServiceAndState;
    [Test] procedure TestT41bApacheReadinessFailureRestoresStateAndRetrySucceeds;
    [Test] procedure TestT42ExternalCertificateAndDocumentRootNeverDeleted;
    [Test] procedure TestT43UserDocumentRootsAndFilesSurviveFailedOperations;
    [Test] procedure TestT43bManagedHostsBlockExternalEditConflictReported;
    [Test] procedure TestT43cHostsRollbackPreservesExternalAppendAfterBlock;
    [Test] procedure TestT43dHostsRollbackToNoBlockPreservesExternalAppend;
    [Test] procedure TestT44FailedDeletionProducesRecoverableState;
    [Test] procedure TestT45RollbackCleanupFailureRetainsArtifacts;
    [Test] procedure TestT45bCommitCleanupFailureRetainsArtifactsAndReports;
    [Test] procedure TestT45cRecoveryArtifactDirectoryCollisionAvoided;
  end;

implementation

uses
  Winapi.Windows,
  System.Classes,
  System.IOUtils,
  System.Hash,
  System.JSON,
  Core.UniWamp.AtomicFile,
  Core.UniWamp.ConfigGenerator,
  Core.UniWamp.TemplateRenderer,
  Core.UniWamp.Types,
  UniWamp.TestIsolation;

function SetProcessEnvironmentVariable(const Name, Value: string): Boolean;
  stdcall; external 'kernel32.dll' name 'SetEnvironmentVariableW';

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
  Result.CmderDir := TPath.Combine(Root, 'cmder');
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
  TTemplateRenderer.EnsureDefaultTemplates(Result);
end;

procedure TVHostManagerTests.TestDeleteVHostReportsHostsSyncFailureWithoutRemovingConfig;
var
  RootDir: string;
  HostsPath: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Manager: TVHostManager;
  Entry: TVHostEntry;
  ResultInfo: TRuntimeActionResult;
  OldHostsFile: string;
begin
  RootDir := CreateTempRoot('vhost-delete');
  try
    HostsPath := TPath.Combine(RootDir, 'hosts-dir');
    TDirectory.CreateDirectory(HostsPath);
    OldHostsFile := GetEnvironmentVariable('UNIWAMP_HOSTS_FILE');
    Assert.IsTrue(OldHostsFile <> '', 'BR01: UNIWAMP_HOSTS_FILE must be set by the isolation fixture; refusing to run against the real hosts file.');
    SetProcessEnvironmentVariable('UNIWAMP_HOSTS_FILE', HostsPath);
    try
      Paths := BuildPaths(RootDir);
      Config := TUniWampConfig.Create;
      try
        Config.HostName := 'localhost';
        Entry.ServerName := 'example.local';
        Entry.ServerAliases := '';
        Entry.DocumentRoot := TPath.Combine(RootDir, 'www\example.local');
        Entry.EnableSsl := False;
        Entry.SslCertFile := '';
        Entry.SslKeyFile := '';
        Entry.PinnedSyncUploadProfile := '';
        Entry.PinnedSyncDownloadProfile := '';
        Config.AddOrUpdateVHost(Entry);

        Manager := TVHostManager.Create(Paths, Config);
        try
          ResultInfo := Manager.DeleteVHost('example.local');
          Assert.IsFalse(ResultInfo.Success, 'DeleteVHost should fail when the hosts helper fails.');
          Assert.IsTrue(ResultInfo.Message.Contains('Hosts file update failed'), ResultInfo.Message);
          Assert.AreEqual(1, Length(Config.VHosts), 'The vHost config should remain intact on failure.');
          Assert.AreEqual('example.local', Config.VHosts[0].ServerName);
        finally
          Manager.Free;
        end;
      finally
        Config.Free;
      end;
    finally
      SetProcessEnvironmentVariable('UNIWAMP_HOSTS_FILE', OldHostsFile);
    end;
  finally
    if TDirectory.Exists(RootDir) then
      TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostManagerTests.TestDeleteVHostKeepsProjectDocumentRootIntact;
var
  RootDir: string;
  HostsFile: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Manager: TVHostManager;
  Entry: TVHostEntry;
  ResultInfo: TRuntimeActionResult;
  OldHostsFile: string;
  DocumentRoot: string;
begin
  RootDir := CreateTempRoot('vhost-delete-success');
  try
    HostsFile := TPath.Combine(RootDir, 'hosts.txt');
    OldHostsFile := GetEnvironmentVariable('UNIWAMP_HOSTS_FILE');
    Assert.IsTrue(OldHostsFile <> '', 'BR01: UNIWAMP_HOSTS_FILE must be set by the isolation fixture; refusing to run against the real hosts file.');
    SetProcessEnvironmentVariable('UNIWAMP_HOSTS_FILE', HostsFile);
    try
      Paths := BuildPaths(RootDir);
      Config := TUniWampConfig.Create;
      try
        Config.HostName := 'localhost';
        DocumentRoot := TPath.Combine(RootDir, 'www\example.local');
        TDirectory.CreateDirectory(DocumentRoot);
        TFile.WriteAllText(TPath.Combine(DocumentRoot, 'index.html'), 'hello', TEncoding.UTF8);

        Entry.ServerName := 'example.local';
        Entry.ServerAliases := '';
        Entry.DocumentRoot := DocumentRoot;
        Entry.EnableSsl := False;
        Entry.SslCertFile := '';
        Entry.SslKeyFile := '';
        Entry.PinnedSyncUploadProfile := '';
        Entry.PinnedSyncDownloadProfile := '';
        Config.AddOrUpdateVHost(Entry);

        Manager := TVHostManager.Create(Paths, Config);
        try
          ResultInfo := Manager.DeleteVHost('example.local');
          Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
          Assert.AreEqual(0, Length(Config.VHosts), 'The vHost entry should be removed from config.');
          Assert.IsTrue(TDirectory.Exists(DocumentRoot), 'Deleting a vHost must not remove the project folder.');
          Assert.IsTrue(TFile.Exists(TPath.Combine(DocumentRoot, 'index.html')),
            'Deleting a vHost must not remove project files.');
        finally
          Manager.Free;
        end;
      finally
        Config.Free;
      end;
    finally
      SetProcessEnvironmentVariable('UNIWAMP_HOSTS_FILE', OldHostsFile);
    end;
  finally
    if TDirectory.Exists(RootDir) then
      TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostManagerTests.TestGenerateSslCertificateFailsExplicitlyWhenToolchainMissing;
var
  RootDir: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  CertFile: string;
  KeyFile: string;
begin
  RootDir := CreateTempRoot('ssl-generate-missing-tools');
  try
    Paths := BuildPaths(RootDir);
    Config := TUniWampConfig.Create;
    try
      Config.HostName := 'localhost';
      Manager := TVHostManager.Create(Paths, Config);
      try
        CertFile := TPath.Combine(Paths.SslDir, 'server.crt');
        KeyFile := TPath.Combine(Paths.SslDir, 'server.key');
        ResultInfo := Manager.GenerateSslCertificateFor('localhost', CertFile, KeyFile);
        Assert.IsFalse(ResultInfo.Success, 'Certificate generation should fail when both toolchains are missing.');
        Assert.IsTrue(ResultInfo.Message.Contains('OpenSSL executable not found'), ResultInfo.Message);
        Assert.IsFalse(TFile.Exists(CertFile), 'No certificate file should be created on failure.');
        Assert.IsFalse(TFile.Exists(KeyFile), 'No key file should be created on failure.');
      finally
        Manager.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    if TDirectory.Exists(RootDir) then
      TDirectory.Delete(RootDir, True);
  end;
end;

{ BR07-R1 hosts-file preservation fixtures (BR07-T16..BR07-T35). }

type
  TBR07HostsWriteRecorder = class
  public
    Calls: Integer;
    LastFileName: string;
    LastContent: TBytes;
    FailOnCall: Integer;
    FailErrorCode: Cardinal;
    FailMessage: string;
    procedure Write(const FileName: string; const Content: TBytes; const BackupFileName: string);
  end;

procedure TBR07HostsWriteRecorder.Write(const FileName: string; const Content: TBytes;
  const BackupFileName: string);
begin
  Inc(Calls);
  LastFileName := FileName;
  LastContent := Copy(Content, 0, Length(Content));
  if (FailOnCall > 0) and (Calls = FailOnCall) then
  begin
    SetLastError(FailErrorCode);
    RaiseLastOSError(Integer(FailErrorCode), FailMessage);
  end;
  TFile.WriteAllBytes(FileName, Content);
end;

const
  BR07HostsBeginMarker = '# BEGIN UniWamp Managed Hosts';
  BR07HostsEndMarker = '# END UniWamp Managed Hosts';

function BR07RawToBytes(const Raw: string): TBytes;
var
  Index: Integer;
begin
  SetLength(Result, Length(Raw));
  for Index := 1 to Length(Raw) do
    Result[Index - 1] := Byte(Ord(Raw[Index]) and $FF);
end;

function BR07BytesToRaw(const Data: TBytes): string;
var
  Index: Integer;
begin
  SetLength(Result, Length(Data));
  for Index := 0 to High(Data) do
    Result[Index + 1] := Char(Data[Index]);
end;

function BR07ReadRaw(const FileName: string): string;
begin
  Result := BR07BytesToRaw(TFile.ReadAllBytes(FileName));
end;

procedure BR07WriteRaw(const FileName, Raw: string);
begin
  TFile.WriteAllBytes(FileName, BR07RawToBytes(Raw));
end;

function BR07BytesEqual(const Left, Right: TBytes): Boolean;
var
  Index: Integer;
begin
  if Length(Left) <> Length(Right) then
    Exit(False);
  for Index := 0 to High(Left) do
    if Left[Index] <> Right[Index] then
      Exit(False);
  Result := True;
end;

function BR07BytesStartWith(const Data, Prefix: TBytes): Boolean;
var
  Index: Integer;
begin
  if Length(Data) < Length(Prefix) then
    Exit(False);
  for Index := 0 to High(Prefix) do
    if Data[Index] <> Prefix[Index] then
      Exit(False);
  Result := True;
end;

function BR07CountOccurrences(const Text, Needle: string): Integer;
var
  Offset: Integer;
begin
  Result := 0;
  Offset := 1;
  while True do
  begin
    Offset := Pos(Needle, Text, Offset);
    if Offset = 0 then
      Break;
    Inc(Result);
    Inc(Offset, Length(Needle));
  end;
end;

function BR07ExpectedHostsBlock(const Eol: string): string;
begin
  Result := BR07HostsBeginMarker + Eol +
    '127.0.0.1 localhost' + Eol +
    '127.0.0.1 site.test' + Eol +
    BR07HostsEndMarker;
end;

function BR07ExpectedHostsBlockTwoVHosts(const Eol: string): string;
begin
  Result := BR07HostsBeginMarker + Eol +
    '127.0.0.1 localhost' + Eol +
    '127.0.0.1 second.test' + Eol +
    '127.0.0.1 site.test' + Eol +
    BR07HostsEndMarker;
end;

procedure BR07PrepareHostsConfig(const RootDir: string; out Paths: TAppPaths;
  out Config: TUniWampConfig);
var
  Entry: TVHostEntry;
begin
  Paths := BuildPaths(RootDir);
  Config := TUniWampConfig.Create;
  Config.HostName := 'localhost';
  Entry := Default(TVHostEntry);
  Entry.ServerName := 'site.test';
  Entry.DocumentRoot := TPath.Combine(Paths.WwwDir, 'site.test');
  Config.AddOrUpdateVHost(Entry);
end;

procedure BR07AddSecondVHost(Config: TUniWampConfig);
var
  Entry: TVHostEntry;
begin
  Entry := Default(TVHostEntry);
  Entry.ServerName := 'second.test';
  Entry.DocumentRoot := TPath.Combine(Config.DocumentRoot, 'second.test');
  if Trim(Entry.DocumentRoot) = '' then
    Entry.DocumentRoot := 'C:\inetpub\second.test';
  Config.AddOrUpdateVHost(Entry);
end;

procedure THostsFileBR07Tests.TestT16ExistingEntriesPreservedExactly;
var
  RootDir, HostsPath, Raw: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  Recorder: TBR07HostsWriteRecorder;
  ErrorMessage: string;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Raw := '# existing comment' + #13#10 + '127.0.0.1 old.example' + #13#10;
      BR07WriteRaw(HostsPath, Raw);
      Recorder := TBR07HostsWriteRecorder.Create;
      try
        Service := THostsFileService.Create(Paths, Config, HostsPath);
        try
          Service.WriteOverride := Recorder.Write;
          Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
          Assert.AreEqual(Raw + BR07ExpectedHostsBlock(#13#10), BR07ReadRaw(HostsPath),
            'All pre-existing hosts entries must be preserved byte-for-byte.');
          Assert.AreEqual(1, Recorder.Calls);
        finally
          Service.Free;
        end;
      finally
        Recorder.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure THostsFileBR07Tests.TestT17DuplicateExternalHostnamesLeftUntouched;
var
  RootDir, HostsPath, Raw, Written: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  ErrorMessage: string;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Raw := '127.0.0.1 localhost' + #13#10 + '127.0.0.1 site.test' + #13#10 +
        '127.0.0.1 site.test' + #13#10 + '127.0.0.1 other.test' + #13#10;
      BR07WriteRaw(HostsPath, Raw);
      Service := THostsFileService.Create(Paths, Config, HostsPath);
      try
        Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
        Written := BR07ReadRaw(HostsPath);
        Assert.AreEqual(Raw + BR07ExpectedHostsBlock(#13#10), Written,
          'Duplicate external hostnames must be left untouched.');
        Assert.AreEqual(3, BR07CountOccurrences(Written, '127.0.0.1 site.test'),
          'Two external duplicates stay and one managed entry is added.');
      finally
        Service.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure THostsFileBR07Tests.TestT18WindowsCrlfManagedBlock;
var
  RootDir, HostsPath, Raw, Written: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  Bytes: TBytes;
  ErrorMessage: string;
  Index: Integer;
  HasBareLf: Boolean;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Raw := '# existing' + #13#10 + '127.0.0.1 keep.test' + #13#10;
      BR07WriteRaw(HostsPath, Raw);
      Service := THostsFileService.Create(Paths, Config, HostsPath);
      try
        Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
        Written := BR07ReadRaw(HostsPath);
        Assert.AreEqual(Raw + BR07ExpectedHostsBlock(#13#10), Written,
          'A CRLF hosts file must receive a CRLF managed block.');
        Bytes := TFile.ReadAllBytes(HostsPath);
        HasBareLf := False;
        for Index := 0 to High(Bytes) do
          if (Bytes[Index] = $0A) and ((Index = 0) or (Bytes[Index - 1] <> $0D)) then
            HasBareLf := True;
        Assert.IsFalse(HasBareLf, 'CRLF hosts output must not contain a bare LF.');
      finally
        Service.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure THostsFileBR07Tests.TestT19LfManagedBlock;
var
  RootDir, HostsPath, Raw, Written: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  ErrorMessage: string;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Raw := '# existing' + #10 + '127.0.0.1 keep.test' + #10;
      BR07WriteRaw(HostsPath, Raw);
      Service := THostsFileService.Create(Paths, Config, HostsPath);
      try
        Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
        Written := BR07ReadRaw(HostsPath);
        Assert.AreEqual(Raw + BR07ExpectedHostsBlock(#10), Written,
          'An LF hosts file must receive an LF managed block.');
        Assert.IsFalse(Written.Contains(#13), 'LF hosts output must not introduce CR characters.');
      finally
        Service.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure THostsFileBR07Tests.TestT20MissingFinalNewlinePreserved;
var
  RootDir, HostsPath, Raw, Written, Expected: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  ErrorMessage: string;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      // (a) No managed block and no final newline: the original bytes are kept
      // exactly and one separator newline is inserted before the block.
      Raw := '# no final newline';
      BR07WriteRaw(HostsPath, Raw);
      Service := THostsFileService.Create(Paths, Config, HostsPath);
      try
        Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
        Written := BR07ReadRaw(HostsPath);
        Assert.AreEqual(Raw + #13#10 + BR07ExpectedHostsBlock(#13#10), Written,
          'A missing final newline must not alter the existing content.');
      finally
        Service.Free;
      end;

      // (b) Existing managed block at EOF without a trailing newline: an update
      // keeps the file without a final newline.
      Raw := '# head' + #13#10 + BR07ExpectedHostsBlock(#13#10);
      BR07WriteRaw(HostsPath, Raw);
      BR07AddSecondVHost(Config);
      Service := THostsFileService.Create(Paths, Config, HostsPath);
      try
        Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
        Written := BR07ReadRaw(HostsPath);
        Expected := '# head' + #13#10 + BR07ExpectedHostsBlockTwoVHosts(#13#10);
        Assert.AreEqual(Expected, Written,
          'Updating a block that ends at EOF must not add a trailing newline.');
        Assert.IsFalse(Written.EndsWith(#10));
        Assert.IsFalse(Written.EndsWith(#13));
      finally
        Service.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure THostsFileBR07Tests.TestT21Utf8BomPreserved;
var
  RootDir, HostsPath: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  Recorder: TBR07HostsWriteRecorder;
  Original, Expected, Written: TBytes;
  ErrorMessage: string;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Original := BR07RawToBytes(#$EF#$BB#$BF + '# utf8 bom comment' + #13#10);
      TFile.WriteAllBytes(HostsPath, Original);
      Expected := BR07RawToBytes(BR07BytesToRaw(Original) + BR07ExpectedHostsBlock(#13#10));
      Recorder := TBR07HostsWriteRecorder.Create;
      try
        Service := THostsFileService.Create(Paths, Config, HostsPath);
        try
          Service.WriteOverride := Recorder.Write;
          Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
          Written := TFile.ReadAllBytes(HostsPath);
          Assert.IsTrue(BR07BytesStartWith(Written, Original),
            'The UTF-8 BOM and unmanaged comment must be preserved byte-for-byte.');
          Assert.IsTrue(BR07BytesEqual(Expected, Written),
            'A UTF-8 BOM hosts file must receive the managed block without touching the BOM.');
          Assert.IsTrue((Written[0] = $EF) and (Written[1] = $BB) and (Written[2] = $BF));
          Recorder.Calls := 0;
          Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
          Assert.AreEqual(0, Recorder.Calls, 'A second identical sync must not rewrite the hosts file.');
        finally
          Service.Free;
        end;
      finally
        Recorder.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure BR07AssertUtf16Rejected(const HostPrefix: TBytes; const LabelText: string);
var
  RootDir, HostsPath: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  Recorder: TBR07HostsWriteRecorder;
  Original, After: TBytes;
  ErrorMessage: string;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Original := HostPrefix;
      Original := Copy(Original, 0, Length(Original));
      // append "# ok" encoded as UTF-16 LE/BE matching the BOM endianness
      TFile.WriteAllBytes(HostsPath, Original);
      Recorder := TBR07HostsWriteRecorder.Create;
      try
        Service := THostsFileService.Create(Paths, Config, HostsPath);
        try
          Service.WriteOverride := Recorder.Write;
          Assert.IsFalse(Service.SyncHostsFile(ErrorMessage), LabelText + ' should be rejected.');
          Assert.IsTrue(ErrorMessage.Contains('UTF-16'), 'Expected a UTF-16 rejection message: ' + ErrorMessage);
          Assert.AreEqual('Hosts update failed', Config.LastHostsSyncStatus);
          Assert.AreEqual(0, Recorder.Calls, 'Rejected hosts input must not be written.');
          After := TFile.ReadAllBytes(HostsPath);
          Assert.IsTrue(BR07BytesEqual(Original, After), 'Original hosts bytes must be preserved.');
        finally
          Service.Free;
        end;
      finally
        Recorder.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure THostsFileBR07Tests.TestT22Utf16LeBomRejected;
begin
  BR07AssertUtf16Rejected(BR07RawToBytes(#$FF#$FE + '#' + #0 + ' ' + #0), 'UTF-16 LE hosts file');
end;

procedure THostsFileBR07Tests.TestT23Utf16BeBomRejected;
begin
  BR07AssertUtf16Rejected(BR07RawToBytes(#$FE#$FF + #0 + '#' + #0 + ' '), 'UTF-16 BE hosts file');
end;

procedure THostsFileBR07Tests.TestT24MixedLineEndingPreservation;
var
  RootDir, HostsPath, Raw, Written: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  ErrorMessage: string;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Raw := '# one' + #13#10 + '# two' + #10 + #13#10 + '# tab' + #9 + 'x' + #13#10;
      BR07WriteRaw(HostsPath, Raw);
      Service := THostsFileService.Create(Paths, Config, HostsPath);
      try
        Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
        Written := BR07ReadRaw(HostsPath);
        Assert.IsTrue(Copy(Written, 1, Length(Raw)) = Raw,
          'Mixed line endings in unmanaged lines must be preserved byte-for-byte.');
        Assert.AreEqual(Raw + BR07ExpectedHostsBlock(#13#10), Written,
          'The managed block uses the first detected line ending (CRLF here).');
      finally
        Service.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure THostsFileBR07Tests.TestT25MarkerLikeTextInCommentPreserved;
var
  RootDir, HostsPath, Raw, Written: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  ErrorMessage: string;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Raw := '# note about # BEGIN UniWamp Managed Hosts marker' + #13#10 +
        '#END UniWamp Managed Hosts note' + #13#10 + '127.0.0.1 keep.test' + #13#10;
      BR07WriteRaw(HostsPath, Raw);
      Service := THostsFileService.Create(Paths, Config, HostsPath);
      try
        Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
        Written := BR07ReadRaw(HostsPath);
        Assert.AreEqual(Raw + BR07ExpectedHostsBlock(#13#10), Written,
          'Marker-like text inside unrelated comments must be preserved as ordinary content.');
      finally
        Service.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure BR07AssertMalformedRejected(const Raw, ExpectedReason: string);
var
  RootDir, HostsPath: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  Recorder: TBR07HostsWriteRecorder;
  Original, After: TBytes;
  ErrorMessage: string;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Original := BR07RawToBytes(Raw);
      TFile.WriteAllBytes(HostsPath, Original);
      Recorder := TBR07HostsWriteRecorder.Create;
      try
        Service := THostsFileService.Create(Paths, Config, HostsPath);
        try
          Service.WriteOverride := Recorder.Write;
          Assert.IsFalse(Service.SyncHostsFile(ErrorMessage),
            'Malformed hosts input (' + ExpectedReason + ') must be rejected.');
          Assert.IsTrue(ErrorMessage.Contains(ExpectedReason),
            'Expected malformed reason "' + ExpectedReason + '" in: ' + ErrorMessage);
          Assert.AreEqual('Hosts update failed', Config.LastHostsSyncStatus);
          Assert.AreEqual(0, Recorder.Calls, 'Malformed input must be rejected before any write or backup.');
          After := TFile.ReadAllBytes(HostsPath);
          Assert.IsTrue(BR07BytesEqual(Original, After), 'Original hosts bytes must be preserved.');
        finally
          Service.Free;
        end;
      finally
        Recorder.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure THostsFileBR07Tests.TestT26MissingClosingMarkerRejected;
begin
  BR07AssertMalformedRejected(BR07HostsBeginMarker + #13#10 + '127.0.0.1 localhost' + #13#10,
    'missing closing marker');
end;

procedure THostsFileBR07Tests.TestT27MissingOpeningMarkerRejected;
begin
  BR07AssertMalformedRejected('127.0.0.1 localhost' + #13#10 + BR07HostsEndMarker + #13#10,
    'missing opening marker');
end;

procedure THostsFileBR07Tests.TestT28DuplicateBlockRejected;
var
  Raw: string;
begin
  Raw := BR07ExpectedHostsBlock(#13#10) + #13#10 + BR07ExpectedHostsBlock(#13#10) + #13#10;
  BR07AssertMalformedRejected(Raw, 'duplicate managed block');
end;

procedure THostsFileBR07Tests.TestT29NestedBlockRejected;
begin
  BR07AssertMalformedRejected(BR07HostsBeginMarker + #13#10 + BR07HostsBeginMarker + #13#10 +
    '127.0.0.1 localhost' + #13#10 + BR07HostsEndMarker + #13#10, 'nested markers');
end;

procedure THostsFileBR07Tests.TestT30ReversedMarkersRejected;
begin
  BR07AssertMalformedRejected(BR07HostsEndMarker + #13#10 + '127.0.0.1 localhost' + #13#10 +
    BR07HostsBeginMarker + #13#10, 'reversed markers');
end;

procedure THostsFileBR07Tests.TestT31NoOpUpdateAvoidsRewrite;
var
  RootDir, HostsPath, Raw, FirstWrite: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  Recorder: TBR07HostsWriteRecorder;
  ErrorMessage: string;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Raw := '# existing' + #13#10 + '127.0.0.1 keep.test' + #13#10;
      BR07WriteRaw(HostsPath, Raw);
      Recorder := TBR07HostsWriteRecorder.Create;
      try
        Service := THostsFileService.Create(Paths, Config, HostsPath);
        try
          Service.WriteOverride := Recorder.Write;
          Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
          Assert.AreEqual(1, Recorder.Calls);
          Assert.AreEqual('Hosts synced', Config.LastHostsSyncStatus);
          FirstWrite := BR07ReadRaw(HostsPath);
          Recorder.Calls := 0;
          Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
          Assert.AreEqual(0, Recorder.Calls, 'A no-op update must not rewrite the hosts file.');
          Assert.AreEqual('Hosts synced (unchanged)', Config.LastHostsSyncStatus);
          Assert.AreEqual(FirstWrite, BR07ReadRaw(HostsPath));
        finally
          Service.Free;
        end;
      finally
        Recorder.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure THostsFileBR07Tests.TestT32AccessDeniedPreservesOriginal;
var
  RootDir, HostsPath, ErrorMessage: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  Recorder: TBR07HostsWriteRecorder;
  Original, After: TBytes;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Original := BR07RawToBytes('# original' + #13#10);
      TFile.WriteAllBytes(HostsPath, Original);
      Recorder := TBR07HostsWriteRecorder.Create;
      try
        Recorder.FailOnCall := 1;
        Recorder.FailErrorCode := ERROR_ACCESS_DENIED;
        Recorder.FailMessage := 'Simulated access denied';
        Service := THostsFileService.Create(Paths, Config, HostsPath);
        try
          Service.WriteOverride := Recorder.Write;
          Assert.IsFalse(Service.SyncHostsFile(ErrorMessage));
          Assert.IsTrue(ErrorMessage.Contains('Administrator'), ErrorMessage);
          Assert.AreEqual('Hosts update requires Administrator', Config.LastHostsSyncStatus);
          Assert.AreEqual(1, Recorder.Calls);
          After := TFile.ReadAllBytes(HostsPath);
          Assert.IsTrue(BR07BytesEqual(Original, After), 'The original hosts file must be preserved.');
        finally
          Service.Free;
        end;
      finally
        Recorder.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure THostsFileBR07Tests.TestT33BackupFailurePreservesOriginal;
var
  RootDir, HostsPath, ErrorMessage: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  Recorder: TBR07HostsWriteRecorder;
  Original, After: TBytes;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Original := BR07RawToBytes('# original' + #13#10 + '127.0.0.1 keep.test' + #13#10);
      TFile.WriteAllBytes(HostsPath, Original);
      // Hosts writes use AtomicWriteBytesFile with no backup rotation. A failure
      // in the persistence/backup stage before replacement must leave the original.
      Recorder := TBR07HostsWriteRecorder.Create;
      try
        Recorder.FailOnCall := 1;
        Recorder.FailErrorCode := ERROR_DISK_FULL;
        Recorder.FailMessage := 'Simulated backup rotation failure';
        Service := THostsFileService.Create(Paths, Config, HostsPath);
        try
          Service.WriteOverride := Recorder.Write;
          Assert.IsFalse(Service.SyncHostsFile(ErrorMessage));
          Assert.IsTrue(ErrorMessage.Contains('original hosts file was preserved'), ErrorMessage);
          Assert.IsTrue(ErrorMessage.Contains('Simulated backup rotation failure'), ErrorMessage);
          Assert.AreEqual('Hosts update failed', Config.LastHostsSyncStatus);
          Assert.AreEqual(1, Recorder.Calls);
          After := TFile.ReadAllBytes(HostsPath);
          Assert.IsTrue(BR07BytesEqual(Original, After), 'The original hosts file must be preserved.');
          Assert.IsFalse(FileExists(HostsPath + '.tmp'), 'No temporary hosts file should remain.');
        finally
          Service.Free;
        end;
      finally
        Recorder.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

function BR07ConcatBytes(const Left, Right: TBytes): TBytes;
begin
  SetLength(Result, Length(Left) + Length(Right));
  if Length(Left) > 0 then
    Move(Left[0], Result[0], Length(Left));
  if Length(Right) > 0 then
    Move(Right[0], Result[Length(Left)], Length(Right));
end;

procedure BR07AssertNoBlockFilePreserved(const RawBytes: TBytes);
var
  RootDir, HostsPath: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  Recorder: TBR07HostsWriteRecorder;
  ErrorMessage: string;
  Index, Mismatch: Integer;
  Written, Expected: TBytes;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      TFile.WriteAllBytes(HostsPath, RawBytes);
      Recorder := TBR07HostsWriteRecorder.Create;
      try
        Service := THostsFileService.Create(Paths, Config, HostsPath);
        try
          Service.WriteOverride := Recorder.Write;
          Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
          Written := TFile.ReadAllBytes(HostsPath);
          Mismatch := 0;
          for Index := 0 to High(RawBytes) do
            if (Index > High(Written)) or (Written[Index] <> RawBytes[Index]) then
            begin
              Mismatch := Index + 1;
              Break;
            end;
          if Mismatch > 0 then
            Assert.Fail('Unmanaged region bytes must be identical before and after the sync. rawlen=' +
              IntToStr(Length(RawBytes)) + ' writtenlen=' + IntToStr(Length(Written)) +
              ' mismatch=' + IntToStr(Mismatch) +
              ' rawByte=' + IntToStr(RawBytes[Mismatch - 1]) +
              ' writtenByte=' + IntToStr(Written[Mismatch - 1]));
          Expected := BR07ConcatBytes(RawBytes, BR07RawToBytes(BR07ExpectedHostsBlock(#13#10)));
          Assert.IsTrue(Length(Written) = Length(Expected), 'Unexpected hosts output length.');
          Assert.IsTrue(BR07BytesEqual(Expected, Written),
            'Unmanaged region plus managed block must match the expected bytes exactly.');
          Assert.AreEqual(1, Recorder.Calls);
        finally
          Service.Free;
        end;
      finally
        Recorder.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

function BR07GujaratiText: string;
var
  Wide: WideString;
begin
  Wide := WideChar($0A97) + WideChar($0AC1) + WideChar($0A9C) + WideChar($0AB0) +
    WideChar($0ABE) + WideChar($0AA4) + WideChar($0AC0);
  Result := string(Wide);
end;

function BR07HindiText: string;
var
  Wide: WideString;
begin
  Wide := WideChar($0939) + WideChar($093F) + WideChar($0928) + WideChar($094D) +
    WideChar($0926) + WideChar($0940);
  Result := string(Wide);
end;

procedure THostsFileBR07Tests.TestT34UnmanagedRegionsByteExact;
var
  RootDir, HostsPath, Raw, Written, Expected: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  ErrorMessage: string;
  LegacyBytes, Utf8Bytes, BomBytes: TBytes;
begin
  // Legacy non-ASCII comment bytes (0xE9 in a Windows-1252 file) must survive.
  LegacyBytes := [$23, $20, $63, $61, $66, $E9, $20, $6C, $65, $67, $61, $63, $79, $0D, $0A];
  Utf8Bytes := TEncoding.ASCII.GetBytes('127.0.0.1 legacy.test' + #13#10);
  BR07AssertNoBlockFilePreserved(BR07ConcatBytes(LegacyBytes, Utf8Bytes));

  // UTF-8 with BOM and UTF-8 Gujarati comment bytes must survive.
  Utf8Bytes := TEncoding.UTF8.GetBytes('# ' + BR07GujaratiText + #13#10 +
    '127.0.0.1 gujarati.test' + #13#10);
  BomBytes := [$EF, $BB, $BF];
  BR07AssertNoBlockFilePreserved(BR07ConcatBytes(BomBytes, Utf8Bytes));

  // UTF-8 without BOM and UTF-8 Devanagari comment bytes must survive.
  Utf8Bytes := TEncoding.UTF8.GetBytes('# ' + BR07HindiText + #13#10 +
    '127.0.0.1 hindi.test' + #13#10);
  BR07AssertNoBlockFilePreserved(Utf8Bytes);

  // Tabs and blank lines must survive.
  BR07AssertNoBlockFilePreserved(BR07RawToBytes(#9 + '# tabbed' + #13#10 + #13#10 +
    #9#9 + 'x=y' + #13#10 + #13#10));

  // Existing managed block surrounded by unmanaged regions: prefix and suffix stay exact.
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Raw := '# top' + #13#10 + BR07ExpectedHostsBlock(#13#10) + #13#10 + '# bottom' + #13#10;
      BR07WriteRaw(HostsPath, Raw);
      BR07AddSecondVHost(Config);
      Service := THostsFileService.Create(Paths, Config, HostsPath);
      try
        Assert.IsTrue(Service.SyncHostsFile(ErrorMessage), ErrorMessage);
        Written := BR07ReadRaw(HostsPath);
        Expected := '# top' + #13#10 + BR07ExpectedHostsBlockTwoVHosts(#13#10) + #13#10 +
          '# bottom' + #13#10;
        Assert.AreEqual(Expected, Written,
          'Bytes before and after the managed block must be preserved exactly.');
      finally
        Service.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure THostsFileBR07Tests.TestT35ConcurrentModificationConflict;
var
  RootDir, HostsPath, Raw, ExternalEdit, AfterEdit: string;
  Paths: TAppPaths;
  Config: TUniWampConfig;
  Service: THostsFileService;
  Recorder: TBR07HostsWriteRecorder;
  ErrorMessage: string;
begin
  RootDir := CreateTempRoot('br07hosts');
  try
    BR07PrepareHostsConfig(RootDir, Paths, Config);
    try
      HostsPath := TPath.Combine(RootDir, 'hosts');
      Raw := '# original' + #13#10 + '127.0.0.1 keep.test' + #13#10;
      ExternalEdit := Raw + '# external edit during update' + #13#10;
      BR07WriteRaw(HostsPath, Raw);
      Recorder := TBR07HostsWriteRecorder.Create;
      try
        Service := THostsFileService.Create(Paths, Config, HostsPath);
        try
          Service.WriteOverride := Recorder.Write;
          Service.BeforeReplaceVerify :=
            procedure
            begin
              BR07WriteRaw(HostsPath, ExternalEdit);
            end;
          Assert.IsFalse(Service.SyncHostsFile(ErrorMessage));
          Assert.IsTrue(ErrorMessage.Contains('changed after it was read'), ErrorMessage);
          Assert.AreEqual('Hosts update conflict', Config.LastHostsSyncStatus);
          Assert.AreEqual(0, Recorder.Calls, 'A detected conflict must not write.');
          AfterEdit := BR07ReadRaw(HostsPath);
          Assert.AreEqual(ExternalEdit, AfterEdit, 'The external modification must be preserved.');
        finally
          Service.Free;
        end;
      finally
        Recorder.Free;
      end;
    finally
      Config.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

function BR07BBytesOf(const FileName: string): TBytes;
begin
  if FileExists(FileName) then
    Result := TFile.ReadAllBytes(FileName)
  else
    Result := nil;
end;

procedure BR07BAssertBytes(const Expected, Actual: TBytes; const LabelText: string);
begin
  Assert.AreEqual(Length(Expected), Length(Actual), LabelText + ' (length differs)');
  if Length(Expected) > 0 then
    Assert.IsTrue(CompareMem(@Expected[0], @Actual[0], Length(Expected)), LabelText);
end;

procedure BR07BAssertFileSame(const Expected: TBytes; const FileName, LabelText: string);
begin
  BR07BAssertBytes(Expected, BR07BBytesOf(FileName), LabelText);
end;

procedure BR07BWriteRawHosts(const FileName, Raw: string);
begin
  TFile.WriteAllBytes(FileName, TEncoding.ASCII.GetBytes(Raw));
end;

function BR07BExtractArtifactDir(const MessageText: string): string;
const
  Marker = 'recovery artifacts retained at ';
var
  Offset: Integer;
begin
  Result := '';
  Offset := Pos(LowerCase(Marker), LowerCase(MessageText));
  if Offset = 0 then
    Exit;
  Result := Copy(MessageText, Offset + Length(Marker), MaxInt);
  if (Result <> '') and (Result[Length(Result)] = '.') then
    SetLength(Result, Length(Result) - 1);
end;

function BR07BFindVHost(Config: TUniWampConfig; const ServerName: string): TVHostEntry;
var
  Entry: TVHostEntry;
begin
  Result := Default(TVHostEntry);
  for Entry in Config.VHosts do
    if SameText(Entry.ServerName, ServerName) then
      Exit(Entry);
end;

procedure TVHostTransactionBR07Tests.ResetProbes;
begin
  FConfig := nil;
  FHostsPath := '';
  FHostsFailWrites := 0;
  FConfigFailSaves := 0;
  FHostsEditOnConfigFail := 0;
  FCertFail := False;
  FCertWritesPartial := False;
  FApacheGenFail := False;
  FApacheRunning := False;
  FApacheRestartFail := False;
  FApacheReadyFail := False;
  FApacheStartFail := False;
  FRestartCalls := 0;
  FStartCalls := 0;
  FFailRollbackStep := '';
end;

procedure TVHostTransactionBR07Tests.PrepareFixture(const RootDir, HostsInitial: string);
begin
  ResetProbes;
  FPaths := BuildPaths(RootDir);
  FPaths.AppConfigFile := TPath.Combine(FPaths.ConfigDir, 'uniwamp.json');
  FPaths.ApacheVHostsConfFile := TPath.Combine(FPaths.GeneratedConfigDir, 'httpd-vhosts.conf');
  FHostsPath := TPath.Combine(RootDir, 'hosts');
  if HostsInitial = '' then
    BR07BWriteRawHosts(FHostsPath, '127.0.0.1 localhost' + #13#10)
  else
    BR07BWriteRawHosts(FHostsPath, HostsInitial);
  FConfig := TUniWampConfig.Create;
  Assert.IsTrue(FConfig.LoadOrCreate(FPaths), 'Isolated configuration could not be created.');
end;

procedure TVHostTransactionBR07Tests.ConfigureHosts(Service: THostsFileService);
begin
  if FHostsFailWrites <> 0 then
    Service.WriteOverride := HostsWriteFail;
end;

procedure TVHostTransactionBR07Tests.HostsWriteFail(const FileName: string;
  const Content: TBytes; const BackupFileName: string);
begin
  if FHostsFailWrites > 0 then
    Dec(FHostsFailWrites);
  raise Exception.Create('Simulated hosts write failure');
end;

function TVHostTransactionBR07Tests.GenerateCertificate(const CommonName, CertFile,
  KeyFile: string; out ErrorMessage: string): Boolean;
begin
  ErrorMessage := '';
  Result := False;
  try
    if FCertWritesPartial then
    begin
      EnsureDirectory(TPath.GetDirectoryName(CertFile));
      TFile.WriteAllText(CertFile, 'partial-new-cert:' + CommonName, TEncoding.ASCII);
      TFile.WriteAllText(KeyFile, 'partial-new-key:' + CommonName, TEncoding.ASCII);
    end;
    if FCertFail then
    begin
      ErrorMessage := 'Simulated certificate generation failure';
      Exit;
    end;
    EnsureDirectory(TPath.GetDirectoryName(CertFile));
    TFile.WriteAllText(CertFile, 'SYNTHETIC-CERT:' + CommonName, TEncoding.ASCII);
    TFile.WriteAllText(KeyFile, 'SYNTHETIC-KEY:' + CommonName, TEncoding.ASCII);
    Result := True;
  except
    on E: Exception do
      ErrorMessage := E.Message;
  end;
end;

function TVHostTransactionBR07Tests.PersistConfig(out ErrorMessage: string): Boolean;
var
  Raw, Injected: string;
  Offset: Integer;
begin
  ErrorMessage := '';
  if FConfigFailSaves > 0 then
  begin
    Dec(FConfigFailSaves);
    if FHostsEditOnConfigFail = 1 then
    begin
      Raw := BR07ReadRaw(FHostsPath);
      Offset := Pos(BR07HostsEndMarker, Raw);
      if Offset > 0 then
      begin
        Injected := Copy(Raw, 1, Offset - 1) +
          '127.0.0.1 external-edit.test' + #13#10 +
          Copy(Raw, Offset, MaxInt);
        BR07BWriteRawHosts(FHostsPath, Injected);
      end;
    end
    else if FHostsEditOnConfigFail = 2 then
    begin
      Raw := BR07ReadRaw(FHostsPath);
      if (Raw <> '') and (Raw[Length(Raw)] <> #10) and (Raw[Length(Raw)] <> #13) then
        Raw := Raw + #13#10;
      Raw := Raw + '127.0.0.1 external-append.test' + #13#10;
      BR07BWriteRawHosts(FHostsPath, Raw);
    end;
    ErrorMessage := 'Simulated configuration save failure';
    Exit(False);
  end;
  Result := FConfig.Save(FPaths, ErrorMessage);
end;

function TVHostTransactionBR07Tests.GenerateApacheConfig(out ErrorMessage: string): Boolean;
var
  Generator: TConfigurationGenerator;
begin
  ErrorMessage := '';
  if FApacheGenFail then
  begin
    TFile.WriteAllText(FPaths.ApacheVHostsConfFile, 'partial-broken-apache-config' + #13#10, TEncoding.ASCII);
    ErrorMessage := 'Simulated Apache configuration generation failure';
    Exit(False);
  end;
  Generator := TConfigurationGenerator.Create(FPaths, FConfig);
  try
    Generator.GenerateVHostConfig;
  finally
    Generator.Free;
  end;
  Result := True;
end;

function TVHostTransactionBR07Tests.ApacheIsRunningProbe: Boolean;
begin
  Result := FApacheRunning;
end;

function TVHostTransactionBR07Tests.ApacheRestartProbe(out ErrorMessage: string): Boolean;
begin
  Inc(FRestartCalls);
  ErrorMessage := '';
  if FApacheRestartFail then
  begin
    ErrorMessage := 'Simulated Apache restart failure';
    Exit(False);
  end;
  Result := True;
end;

function TVHostTransactionBR07Tests.ApacheWaitReadyProbe(out ErrorMessage: string): Boolean;
begin
  ErrorMessage := '';
  if FApacheReadyFail then
  begin
    ErrorMessage := 'Simulated Apache readiness failure';
    Exit(False);
  end;
  Result := True;
end;

function TVHostTransactionBR07Tests.ApacheStartProbe(out ErrorMessage: string): Boolean;
begin
  Inc(FStartCalls);
  ErrorMessage := '';
  if FApacheStartFail then
  begin
    ErrorMessage := 'Simulated Apache start failure';
    Exit(False);
  end;
  Result := True;
end;

function TVHostTransactionBR07Tests.RollbackFilter(const StepName: string;
  out ErrorMessage: string): Boolean;
begin
  ErrorMessage := '';
  Result := True;
  if (FFailRollbackStep <> '') and SameText(StepName, FFailRollbackStep) then
  begin
    ErrorMessage := 'Simulated cleanup failure in ' + StepName;
    Result := False;
  end;
end;

procedure TVHostTransactionBR07Tests.ConfigureManager(Manager: TVHostManager);
begin
  Manager.CertificateGenerator := GenerateCertificate;
  Manager.ConfigPersister := PersistConfig;
  Manager.ApacheConfigGenerator := GenerateApacheConfig;
  Manager.ApacheIsRunning := ApacheIsRunningProbe;
  Manager.ApacheRestart := ApacheRestartProbe;
  Manager.ApacheWaitReady := ApacheWaitReadyProbe;
  Manager.ApacheStart := ApacheStartProbe;
  Manager.RollbackStepFilter := RollbackFilter;
  Manager.HostsServiceConfigurator := ConfigureHosts;
end;

function TVHostTransactionBR07Tests.NewManager: TVHostManager;
begin
  Result := TVHostManager.Create(FPaths, FConfig, FHostsPath);
  ConfigureManager(Result);
end;

procedure TVHostTransactionBR07Tests.TestT36SuccessfulIsolatedVHostCreation;
var
  RootDir, DocRoot, ManagedSslDir, HostsRaw, ConfigRaw, GeneratedRaw,
  StarterRaw: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  Found: TVHostEntry;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      Manager := NewManager;
      try
        DocRoot := TPath.Combine(FPaths.WwwDir, 'isolated.test');
        ManagedSslDir := TPath.Combine(FPaths.SslDir, TPath.Combine('vhosts', 'isolated.test'));
        ResultInfo := Manager.AddVHost('isolated.test', DocRoot, '', False);
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        Assert.IsTrue(ResultInfo.Message.Contains('VHost saved: isolated.test'), ResultInfo.Message);

        Found := BR07BFindVHost(FConfig, 'isolated.test');
        Assert.AreEqual('isolated.test', Found.ServerName, 'The created vHost must be stored in the configuration.');
        Assert.AreEqual(DocRoot, Found.DocumentRoot);
        Assert.IsFalse(Found.EnableSsl);

        Assert.IsTrue(TDirectory.Exists(DocRoot), 'The document root must be created.');
        Assert.IsTrue(FileExists(TPath.Combine(DocRoot, 'index.html')),
          'The starter page must be created.');
        StarterRaw := BR07ReadRaw(TPath.Combine(DocRoot, 'index.html'));
        Assert.IsTrue(StarterRaw.Contains('isolated.test'), 'Starter page must name the vHost.');

        HostsRaw := BR07ReadRaw(FHostsPath);
        Assert.IsTrue(HostsRaw.Contains('# external header'), 'Existing hosts content must survive.');
        Assert.IsTrue(HostsRaw.Contains('127.0.0.1 localhost'), 'Existing hosts entry must survive.');
        Assert.IsTrue(HostsRaw.Contains('127.0.0.1 isolated.test'), 'Hosts managed block must contain the new vHost.');

        ConfigRaw := BR07ReadRaw(FPaths.AppConfigFile);
        Assert.IsTrue(ConfigRaw.Contains('isolated.test'), 'Configuration file must persist the new vHost.');
        GeneratedRaw := BR07ReadRaw(FPaths.ApacheVHostsConfFile);
        Assert.IsTrue(GeneratedRaw.Contains('isolated.test'), 'Generated Apache configuration must contain the new vHost.');

        Assert.AreEqual(0, FRestartCalls, 'Apache must not be restarted when it was not running.');
        Assert.AreEqual(0, FStartCalls, 'Apache must not be started by a vHost save.');
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT36bMissingOrInvalidInputRejectedBeforeMutation;
var
  RootDir: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  HostsBefore, ConfigBefore, GeneratedBefore: TBytes;
  InitialCount: Integer;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      Manager := NewManager;
      try
        HostsBefore := BR07BBytesOf(FHostsPath);
        ConfigBefore := BR07BBytesOf(FPaths.AppConfigFile);
        GeneratedBefore := BR07BBytesOf(FPaths.ApacheVHostsConfFile);
        InitialCount := Length(FConfig.VHosts);

        ResultInfo := Manager.AddVHost('bad name', TPath.Combine(FPaths.WwwDir, 'bad'), '', False);
        Assert.IsFalse(ResultInfo.Success, 'Invalid server name must be rejected.');
        ResultInfo := Manager.AddVHost('ok.test', '', '', False);
        Assert.IsFalse(ResultInfo.Success, 'Empty document root must be rejected.');
        ResultInfo := Manager.UpdateVHost('missing.test', 'new.test',
          TPath.Combine(FPaths.WwwDir, 'new.test'), '', False);
        Assert.IsFalse(ResultInfo.Success, 'Updating a missing vHost must be rejected.');
        Assert.IsTrue(ResultInfo.Message.Contains('VHost not found'), ResultInfo.Message);

        Assert.AreEqual(InitialCount, Length(FConfig.VHosts));
        BR07BAssertFileSame(HostsBefore, FHostsPath, 'Rejected input changed the hosts file.');
        BR07BAssertFileSame(ConfigBefore, FPaths.AppConfigFile, 'Rejected input changed the configuration file.');
        BR07BAssertFileSame(GeneratedBefore, FPaths.ApacheVHostsConfFile,
          'Rejected input changed the generated Apache configuration.');
        Assert.IsFalse(TDirectory.Exists(TPath.Combine(FPaths.WwwDir, 'bad')),
          'Rejected input must not create a document root.');
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT37FailedHostsUpdateRestoresPreviousState;
var
  RootDir: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  OldDocRoot, NewDocRoot: string;
  HostsBefore, ConfigBefore, GeneratedBefore: TBytes;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      Manager := NewManager;
      try
        OldDocRoot := TPath.Combine(FPaths.WwwDir, 'site.test');
        ResultInfo := Manager.AddVHost('site.test', OldDocRoot, '', False);
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        HostsBefore := BR07BBytesOf(FHostsPath);
        ConfigBefore := BR07BBytesOf(FPaths.AppConfigFile);
        GeneratedBefore := BR07BBytesOf(FPaths.ApacheVHostsConfFile);

        NewDocRoot := TPath.Combine(FPaths.WwwDir, 'failed-update');
        Assert.IsFalse(TDirectory.Exists(NewDocRoot));
        FHostsFailWrites := 1;
        ResultInfo := Manager.UpdateVHost('site.test', 'site-renamed.test', NewDocRoot, '', False);
        Assert.IsFalse(ResultInfo.Success, 'Hosts write failure must fail the update.');
        Assert.IsTrue(ResultInfo.Message.Contains('Hosts file update failed'), ResultInfo.Message);

        BR07BAssertFileSame(HostsBefore, FHostsPath, 'Failed hosts update changed the hosts file.');
        BR07BAssertFileSame(ConfigBefore, FPaths.AppConfigFile, 'Failed hosts update changed the configuration file.');
        BR07BAssertFileSame(GeneratedBefore, FPaths.ApacheVHostsConfFile,
          'Failed hosts update changed the generated Apache configuration.');
        Assert.AreEqual(OldDocRoot, BR07BFindVHost(FConfig, 'site.test').DocumentRoot,
          'In-memory configuration must be rolled back.');
        Assert.AreEqual('', BR07BFindVHost(FConfig, 'site-renamed.test').ServerName,
          'The renamed vHost must not remain after rollback.');
        Assert.IsFalse(TDirectory.Exists(NewDocRoot),
          'The document root created by the failed update must be removed.');
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT38ConfigurationSaveFailureRollsBackMutations;
var
  RootDir: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  NewDocRoot: string;
  HostsBefore, ConfigBefore, GeneratedBefore: TBytes;
  InitialCount: Integer;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      Manager := NewManager;
      try
        ResultInfo := Manager.AddVHost('site.test', TPath.Combine(FPaths.WwwDir, 'site.test'), '', False);
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        HostsBefore := BR07BBytesOf(FHostsPath);
        ConfigBefore := BR07BBytesOf(FPaths.AppConfigFile);
        GeneratedBefore := BR07BBytesOf(FPaths.ApacheVHostsConfFile);
        InitialCount := Length(FConfig.VHosts);

        NewDocRoot := TPath.Combine(FPaths.WwwDir, 'newsite.test');
        FConfigFailSaves := 1;
        ResultInfo := Manager.AddVHost('newsite.test', NewDocRoot, '', False);
        Assert.IsFalse(ResultInfo.Success, 'Configuration save failure must fail the add.');
        Assert.IsTrue(ResultInfo.Message.Contains('Simulated configuration save failure'), ResultInfo.Message);

        BR07BAssertFileSame(HostsBefore, FHostsPath,
          'Configuration save failure must restore the hosts file byte-exactly.');
        BR07BAssertFileSame(ConfigBefore, FPaths.AppConfigFile,
          'Configuration save failure changed the configuration file.');
        BR07BAssertFileSame(GeneratedBefore, FPaths.ApacheVHostsConfFile,
          'Configuration save failure must restore the generated Apache configuration.');
        Assert.AreEqual(InitialCount, Length(FConfig.VHosts),
          'In-memory configuration must be rolled back.');
        Assert.AreEqual('', BR07BFindVHost(FConfig, 'newsite.test').ServerName);
        Assert.IsFalse(TDirectory.Exists(NewDocRoot),
          'The document root created by the failed add must be removed.');
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT39CertificateFailurePreservesPriorCertificatesAndData;
var
  RootDir, DocRoot, ManagedDir, CertFile, KeyFile: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  CertBefore, KeyBefore, IndexBefore, DataBefore, HostsBefore, ConfigBefore, GeneratedBefore: TBytes;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      DocRoot := TPath.Combine(FPaths.WwwDir, 'existing-project');
      EnsureDirectory(DocRoot);
      TFile.WriteAllText(TPath.Combine(DocRoot, 'index.html'), '<h1>USER INDEX</h1>', TEncoding.ASCII);
      TFile.WriteAllText(TPath.Combine(DocRoot, 'data.txt'), 'USER DATA', TEncoding.ASCII);
      ManagedDir := TPath.Combine(FPaths.SslDir, TPath.Combine('vhosts', 'ssl.test'));
      EnsureDirectory(ManagedDir);
      CertFile := TPath.Combine(ManagedDir, 'server.crt');
      KeyFile := TPath.Combine(ManagedDir, 'server.key');
      TFile.WriteAllText(CertFile, 'PRIOR CERT', TEncoding.ASCII);
      TFile.WriteAllText(KeyFile, 'PRIOR KEY', TEncoding.ASCII);

      CertBefore := BR07BBytesOf(CertFile);
      KeyBefore := BR07BBytesOf(KeyFile);
      IndexBefore := BR07BBytesOf(TPath.Combine(DocRoot, 'index.html'));
      DataBefore := BR07BBytesOf(TPath.Combine(DocRoot, 'data.txt'));
      HostsBefore := BR07BBytesOf(FHostsPath);
      ConfigBefore := BR07BBytesOf(FPaths.AppConfigFile);
      GeneratedBefore := BR07BBytesOf(FPaths.ApacheVHostsConfFile);

      Manager := NewManager;
      try
        FCertWritesPartial := True;
        FCertFail := True;
        ResultInfo := Manager.AddVHost('ssl.test', DocRoot, '', True);
        Assert.IsFalse(ResultInfo.Success, 'Certificate generation failure must fail the add.');
        Assert.IsTrue(ResultInfo.Message.Contains('Simulated certificate generation failure'), ResultInfo.Message);

        BR07BAssertFileSame(CertBefore, CertFile, 'Prior certificate must be restored.');
        BR07BAssertFileSame(KeyBefore, KeyFile, 'Prior private key must be restored.');
        BR07BAssertFileSame(IndexBefore, TPath.Combine(DocRoot, 'index.html'), 'User index page changed.');
        BR07BAssertFileSame(DataBefore, TPath.Combine(DocRoot, 'data.txt'), 'User project data changed.');
        BR07BAssertFileSame(HostsBefore, FHostsPath, 'Certificate failure changed the hosts file.');
        BR07BAssertFileSame(ConfigBefore, FPaths.AppConfigFile, 'Certificate failure changed the configuration file.');
        BR07BAssertFileSame(GeneratedBefore, FPaths.ApacheVHostsConfFile,
          'Certificate failure changed the generated Apache configuration.');
        Assert.AreEqual('', BR07BFindVHost(FConfig, 'ssl.test').ServerName);
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT39bBuiltInCertificateFailurePreservesPriorFiles;
var
  RootDir, ManagedDir, CertFile, KeyFile: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  CertBefore, KeyBefore: TBytes;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      ManagedDir := TPath.Combine(FPaths.SslDir, TPath.Combine('vhosts', 'toolchain.test'));
      EnsureDirectory(ManagedDir);
      CertFile := TPath.Combine(ManagedDir, 'server.crt');
      KeyFile := TPath.Combine(ManagedDir, 'server.key');
      TFile.WriteAllText(CertFile, 'PRIOR CERT', TEncoding.ASCII);
      TFile.WriteAllText(KeyFile, 'PRIOR KEY', TEncoding.ASCII);
      CertBefore := BR07BBytesOf(CertFile);
      KeyBefore := BR07BBytesOf(KeyFile);
      EnsureDirectory(FPaths.ApacheBinDir);
      TFile.WriteAllBytes(TPath.Combine(FPaths.ApacheBinDir, 'openssl.exe'),
        TEncoding.ASCII.GetBytes('not-a-real-executable'));

      Manager := NewManager;
      try
        ResultInfo := Manager.GenerateSslCertificateFor('toolchain.test', CertFile, KeyFile);
        Assert.IsFalse(ResultInfo.Success, 'Broken certificate toolchain must fail explicitly.');
        BR07BAssertFileSame(CertBefore, CertFile, 'Built-in generator failure deleted or changed the prior certificate.');
        BR07BAssertFileSame(KeyBefore, KeyFile, 'Built-in generator failure deleted or changed the prior key.');
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT40ApacheGenerationFailureRestoresGeneratedConfig;
var
  RootDir, NewDocRoot: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  HostsBefore, ConfigBefore, GeneratedBefore: TBytes;
  InitialCount: Integer;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      Manager := NewManager;
      try
        ResultInfo := Manager.AddVHost('site.test', TPath.Combine(FPaths.WwwDir, 'site.test'), '', False);
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        HostsBefore := BR07BBytesOf(FHostsPath);
        ConfigBefore := BR07BBytesOf(FPaths.AppConfigFile);
        GeneratedBefore := BR07BBytesOf(FPaths.ApacheVHostsConfFile);
        InitialCount := Length(FConfig.VHosts);

        NewDocRoot := TPath.Combine(FPaths.WwwDir, 'genfail.test');
        FApacheGenFail := True;
        ResultInfo := Manager.AddVHost('genfail.test', NewDocRoot, '', False);
        Assert.IsFalse(ResultInfo.Success, 'Apache configuration failure must fail the add.');
        Assert.IsTrue(ResultInfo.Message.Contains('Simulated Apache configuration generation failure'), ResultInfo.Message);

        BR07BAssertFileSame(GeneratedBefore, FPaths.ApacheVHostsConfFile,
          'Generated Apache configuration must be restored byte-exactly.');
        BR07BAssertFileSame(ConfigBefore, FPaths.AppConfigFile,
          'Apache configuration failure changed the configuration file.');
        BR07BAssertFileSame(HostsBefore, FHostsPath,
          'Apache configuration failure changed the hosts file.');
        Assert.AreEqual(InitialCount, Length(FConfig.VHosts));
        Assert.AreEqual('', BR07BFindVHost(FConfig, 'genfail.test').ServerName);
        Assert.IsFalse(TDirectory.Exists(NewDocRoot),
          'The document root created by the failed add must be removed.');
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT41ApacheRestartFailureRestoresPreviousServiceAndState;
var
  RootDir, OldDocRoot, NewDocRoot: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  HostsBefore, ConfigBefore, GeneratedBefore: TBytes;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      Manager := NewManager;
      try
        OldDocRoot := TPath.Combine(FPaths.WwwDir, 'site.test');
        ResultInfo := Manager.AddVHost('site.test', OldDocRoot, '', False);
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        HostsBefore := BR07BBytesOf(FHostsPath);
        ConfigBefore := BR07BBytesOf(FPaths.AppConfigFile);
        GeneratedBefore := BR07BBytesOf(FPaths.ApacheVHostsConfFile);

        NewDocRoot := TPath.Combine(FPaths.WwwDir, 'restart-fail');
        FApacheRunning := True;
        FApacheRestartFail := True;
        ResultInfo := Manager.UpdateVHost('site.test', 'site.test', NewDocRoot, '', False);
        Assert.IsFalse(ResultInfo.Success, 'Apache restart failure must fail the update.');
        Assert.IsTrue(ResultInfo.Message.Contains('Simulated Apache restart failure'), ResultInfo.Message);
        Assert.AreEqual(1, FRestartCalls);
        Assert.AreEqual(1, FStartCalls, 'Previous running service state must be restored.');
        Assert.IsFalse(ResultInfo.Message.Contains('Rollback incomplete'), ResultInfo.Message);

        BR07BAssertFileSame(HostsBefore, FHostsPath, 'Apache restart failure changed the hosts file.');
        BR07BAssertFileSame(ConfigBefore, FPaths.AppConfigFile,
          'Apache restart failure changed the configuration file.');
        BR07BAssertFileSame(GeneratedBefore, FPaths.ApacheVHostsConfFile,
          'Apache restart failure must restore the generated Apache configuration.');
        Assert.AreEqual(OldDocRoot, BR07BFindVHost(FConfig, 'site.test').DocumentRoot);
        Assert.IsFalse(TDirectory.Exists(NewDocRoot));
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT41bApacheReadinessFailureRestoresStateAndRetrySucceeds;
var
  RootDir, OldDocRoot, NewDocRoot: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  HostsBefore, ConfigBefore, GeneratedBefore: TBytes;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      Manager := NewManager;
      try
        OldDocRoot := TPath.Combine(FPaths.WwwDir, 'site.test');
        ResultInfo := Manager.AddVHost('site.test', OldDocRoot, '', False);
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        HostsBefore := BR07BBytesOf(FHostsPath);
        ConfigBefore := BR07BBytesOf(FPaths.AppConfigFile);
        GeneratedBefore := BR07BBytesOf(FPaths.ApacheVHostsConfFile);

        NewDocRoot := TPath.Combine(FPaths.WwwDir, 'readiness-fail');
        FApacheRunning := True;
        FApacheReadyFail := True;
        ResultInfo := Manager.UpdateVHost('site.test', 'site.test', NewDocRoot, '', False);
        Assert.IsFalse(ResultInfo.Success, 'Apache readiness failure must fail the update.');
        Assert.IsTrue(ResultInfo.Message.Contains('Simulated Apache readiness failure'), ResultInfo.Message);
        Assert.AreEqual(1, FRestartCalls);
        Assert.AreEqual(1, FStartCalls, 'Previous running service state must be restored.');
        BR07BAssertFileSame(HostsBefore, FHostsPath, 'Readiness failure changed the hosts file.');
        BR07BAssertFileSame(ConfigBefore, FPaths.AppConfigFile, 'Readiness failure changed the configuration file.');
        BR07BAssertFileSame(GeneratedBefore, FPaths.ApacheVHostsConfFile,
          'Readiness failure must restore the generated Apache configuration.');
        Assert.AreEqual(OldDocRoot, BR07BFindVHost(FConfig, 'site.test').DocumentRoot);
        Assert.IsFalse(TDirectory.Exists(NewDocRoot));

        FApacheReadyFail := False;
        FApacheRestartFail := False;
        ResultInfo := Manager.UpdateVHost('site.test', 'site.test', OldDocRoot, '', False);
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        Assert.AreEqual(2, FRestartCalls);
        Assert.AreEqual(1, FStartCalls, 'A successful operation must not restart Apache twice.');
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT42ExternalCertificateAndDocumentRootNeverDeleted;
var
  RootDir, ExternalDir, ExtCert, ExtKey, ExtDoc: string;
  Entry, FoundEntry: TVHostEntry;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  CertBefore, KeyBefore, UserFileBefore: TBytes;
  ErrorText: string;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      ExternalDir := TPath.Combine(RootDir, 'external-certs');
      EnsureDirectory(ExternalDir);
      ExtCert := TPath.Combine(ExternalDir, 'cert.pem');
      ExtKey := TPath.Combine(ExternalDir, 'key.pem');
      TFile.WriteAllText(ExtCert, 'EXTERNAL CERT', TEncoding.ASCII);
      TFile.WriteAllText(ExtKey, 'EXTERNAL KEY', TEncoding.ASCII);
      CertBefore := BR07BBytesOf(ExtCert);
      KeyBefore := BR07BBytesOf(ExtKey);
      ExtDoc := TPath.Combine(RootDir, 'external-project');
      EnsureDirectory(ExtDoc);
      TFile.WriteAllText(TPath.Combine(ExtDoc, 'user-file.txt'), 'USER PROJECT DATA', TEncoding.ASCII);
      UserFileBefore := BR07BBytesOf(TPath.Combine(ExtDoc, 'user-file.txt'));

      Entry := Default(TVHostEntry);
      Entry.ServerName := 'external.test';
      Entry.DocumentRoot := ExtDoc;
      Entry.EnableSsl := True;
      Entry.SslCertFile := ExtCert;
      Entry.SslKeyFile := ExtKey;
      FConfig.AddOrUpdateVHost(Entry);
      Assert.IsTrue(FConfig.Save(FPaths, ErrorText), ErrorText);

      Manager := NewManager;
      try
        ResultInfo := Manager.DeleteVHost('external.test');
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        BR07BAssertFileSame(CertBefore, ExtCert, 'Deleting a vHost must not delete an external certificate.');
        BR07BAssertFileSame(KeyBefore, ExtKey, 'Deleting a vHost must not delete an external key.');
        BR07BAssertFileSame(UserFileBefore, TPath.Combine(ExtDoc, 'user-file.txt'),
          'Deleting a vHost must not delete document-root data.');
        Assert.IsTrue(FileExists(TPath.Combine(ExtDoc, 'user-file.txt')));

        Entry.ServerName := 'external2.test';
        FConfig.AddOrUpdateVHost(Entry);
        Assert.IsTrue(FConfig.Save(FPaths, ErrorText), ErrorText);
        FConfigFailSaves := 1;
        ResultInfo := Manager.UpdateVHost('external2.test', 'external2.test', ExtDoc, '', True);
        Assert.IsFalse(ResultInfo.Success, 'Injected save failure must fail the update.');
        BR07BAssertFileSame(CertBefore, ExtCert, 'Failed update must not change an external certificate.');
        BR07BAssertFileSame(KeyBefore, ExtKey, 'Failed update must not change an external key.');
        BR07BAssertFileSame(UserFileBefore, TPath.Combine(ExtDoc, 'user-file.txt'),
          'Failed update must not change document-root data.');
        FoundEntry := BR07BFindVHost(FConfig, 'external2.test');
        Assert.AreEqual(ExtCert, FoundEntry.SslCertFile,
          'Rollback must keep the external certificate path.');
        Assert.IsFalse(TDirectory.Exists(TPath.Combine(FPaths.SslDir,
          TPath.Combine('vhosts', 'external2.test'))),
          'Only the managed certificate directory created by the attempt may be removed.');
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT43UserDocumentRootsAndFilesSurviveFailedOperations;
var
  RootDir, ExistingDoc, ExistingFile, ExistingStarter, NewDoc: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  HostsBefore, ConfigBefore, GeneratedBefore, UserFileBefore: TBytes;
  VHostCount: Integer;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      ExistingDoc := TPath.Combine(FPaths.WwwDir, 'user-site');
      EnsureDirectory(ExistingDoc);
      ExistingFile := TPath.Combine(ExistingDoc, 'user-file.txt');
      UserFileBefore := TEncoding.UTF8.GetBytes('existing user data' + #13#10);
      TFile.WriteAllBytes(ExistingFile, UserFileBefore);
      Manager := NewManager;
      try
        ResultInfo := Manager.AddVHost('user.test', ExistingDoc, '', False);
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        ExistingStarter := TPath.Combine(ExistingDoc, 'index.html');
        Assert.IsTrue(FileExists(ExistingStarter), 'The starter page must be created for the existing folder.');
        BR07BAssertFileSame(UserFileBefore, ExistingFile,
          'Adding a vHost over an existing user folder must not alter user files.');

        NewDoc := TPath.Combine(FPaths.WwwDir, 'failed-create.test');
        FApacheGenFail := True;
        ResultInfo := Manager.AddVHost('failed-create.test', NewDoc, '', False);
        Assert.IsFalse(ResultInfo.Success, 'Generation failure must fail the creation.');
        Assert.IsTrue(TDirectory.Exists(ExistingDoc),
          'A failed creation must not remove an existing user document root.');
        BR07BAssertFileSame(UserFileBefore, ExistingFile,
          'A failed creation must not alter files in an existing user document root.');
        Assert.IsTrue(FileExists(ExistingStarter),
          'A failed creation must not remove files in an existing user document root.');
        Assert.IsFalse(TDirectory.Exists(NewDoc),
          'A failed creation must remove the document root it created.');
        Assert.IsTrue(BR07BFindVHost(FConfig, 'user.test').ServerName <> '',
          'The existing user vHost must survive a failed creation.');
        Assert.IsTrue(BR07BFindVHost(FConfig, 'failed-create.test').ServerName = '',
          'The failed vHost must not remain in the configuration.');

        HostsBefore := BR07BBytesOf(FHostsPath);
        ConfigBefore := BR07BBytesOf(FPaths.AppConfigFile);
        GeneratedBefore := BR07BBytesOf(FPaths.ApacheVHostsConfFile);
        VHostCount := Length(FConfig.VHosts);
        FConfigFailSaves := 1;
        ResultInfo := Manager.DeleteVHost('user.test');
        Assert.IsFalse(ResultInfo.Success, 'Configuration save failure must fail the deletion.');
        Assert.AreEqual(VHostCount, Length(FConfig.VHosts),
          'A failed deletion must restore the configuration vHost list.');
        Assert.IsTrue(BR07BFindVHost(FConfig, 'user.test').ServerName <> '',
          'The user vHost must remain after a failed deletion.');
        Assert.AreEqual(ExistingDoc, BR07BFindVHost(FConfig, 'user.test').DocumentRoot);
        BR07BAssertFileSame(HostsBefore, FHostsPath,
          'A failed deletion must restore the hosts file.');
        BR07BAssertFileSame(ConfigBefore, FPaths.AppConfigFile,
          'A failed deletion must restore the configuration file.');
        BR07BAssertFileSame(GeneratedBefore, FPaths.ApacheVHostsConfFile,
          'A failed deletion must restore the generated Apache configuration.');
        Assert.IsTrue(TDirectory.Exists(ExistingDoc),
          'A failed deletion must not remove the user document root.');
        BR07BAssertFileSame(UserFileBefore, ExistingFile,
          'A failed deletion must not alter user files in the document root.');
        Assert.IsTrue(FileExists(ExistingStarter),
          'A failed deletion must not remove the starter page.');
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT43bManagedHostsBlockExternalEditConflictReported;
var
  RootDir, NewDocRoot, ArtifactDir, Summary: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  ConfigBefore, GeneratedBefore: TBytes;
  HostsAfter: string;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      Manager := NewManager;
      try
        ResultInfo := Manager.AddVHost('site.test', TPath.Combine(FPaths.WwwDir, 'site.test'), '', False);
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        ConfigBefore := BR07BBytesOf(FPaths.AppConfigFile);
        GeneratedBefore := BR07BBytesOf(FPaths.ApacheVHostsConfFile);

        NewDocRoot := TPath.Combine(FPaths.WwwDir, 'conflict-site');
        FConfigFailSaves := 1;
        FHostsEditOnConfigFail := 1;
        ResultInfo := Manager.UpdateVHost('site.test', 'site-renamed.test', NewDocRoot, '', False);
        Assert.IsFalse(ResultInfo.Success);
        Assert.IsTrue(ResultInfo.Message.Contains('Rollback incomplete'), ResultInfo.Message);
        Assert.IsTrue(ResultInfo.Message.Contains('Hosts rollback conflict'), ResultInfo.Message);

        HostsAfter := BR07ReadRaw(FHostsPath);
        Assert.IsTrue(HostsAfter.Contains('external-edit.test'),
          'The external hosts modification must be preserved, not overwritten by a snapshot.');
        BR07BAssertFileSame(ConfigBefore, FPaths.AppConfigFile,
          'Conflict handling must still roll back the configuration file.');
        BR07BAssertFileSame(GeneratedBefore, FPaths.ApacheVHostsConfFile,
          'Conflict handling must still roll back the generated Apache configuration.');
        Assert.AreEqual(TPath.Combine(FPaths.WwwDir, 'site.test'),
          BR07BFindVHost(FConfig, 'site.test').DocumentRoot);
        Assert.AreEqual('', BR07BFindVHost(FConfig, 'site-renamed.test').ServerName);
        Assert.IsFalse(TDirectory.Exists(NewDocRoot));

        ArtifactDir := BR07BExtractArtifactDir(ResultInfo.Message);
        Assert.IsTrue(ArtifactDir <> '', 'Conflict must report the retained recovery artifact directory: ' + ResultInfo.Message);
        Assert.IsTrue(TDirectory.Exists(ArtifactDir), 'Recovery artifact directory must exist: ' + ArtifactDir);
        Assert.IsTrue(FileExists(TPath.Combine(ArtifactDir, 'summary.txt')), 'Recovery summary must exist.');
        Assert.IsTrue(FileExists(TPath.Combine(ArtifactDir, 'hosts.prior')), 'Prior hosts snapshot must be retained.');
        Summary := BR07ReadRaw(TPath.Combine(ArtifactDir, 'summary.txt'));
        Assert.IsTrue(Summary.Contains('hosts conflict = True'), Summary);
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT43cHostsRollbackPreservesExternalAppendAfterBlock;
var
  RootDir, HostsPrior, HostsAfter, Expected: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      Manager := NewManager;
      try
        ResultInfo := Manager.AddVHost('site.test', TPath.Combine(FPaths.WwwDir, 'site.test'), '', False);
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        HostsPrior := BR07ReadRaw(FHostsPath);

        FConfigFailSaves := 1;
        FHostsEditOnConfigFail := 2;
        ResultInfo := Manager.UpdateVHost('site.test', 'renamed.test',
          TPath.Combine(FPaths.WwwDir, 'renamed.test'), '', False);
        Assert.IsFalse(ResultInfo.Success);
        Assert.IsFalse(ResultInfo.Message.Contains('Rollback incomplete'), ResultInfo.Message);

        HostsAfter := BR07ReadRaw(FHostsPath);
        Expected := HostsPrior + #13#10 + '127.0.0.1 external-append.test' + #13#10;
        Assert.AreEqual(Expected, HostsAfter,
          'Rollback must restore the prior managed block and preserve external lines appended after it.');
        Assert.AreEqual('site.test', BR07BFindVHost(FConfig, 'site.test').ServerName);
        Assert.AreEqual('', BR07BFindVHost(FConfig, 'renamed.test').ServerName);
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT43dHostsRollbackToNoBlockPreservesExternalAppend;
var
  RootDir, HostsAfter, Expected: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  ConfigBefore: TBytes;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      Manager := NewManager;
      try
        ConfigBefore := BR07BBytesOf(FPaths.AppConfigFile);
        FConfigFailSaves := 1;
        FHostsEditOnConfigFail := 2;
        ResultInfo := Manager.AddVHost('first.test', TPath.Combine(FPaths.WwwDir, 'first.test'), '', False);
        Assert.IsFalse(ResultInfo.Success);
        Assert.IsFalse(ResultInfo.Message.Contains('Rollback incomplete'), ResultInfo.Message);

        HostsAfter := BR07ReadRaw(FHostsPath);
        Expected := '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10 +
          '127.0.0.1 external-append.test' + #13#10;
        Assert.AreEqual(Expected, HostsAfter,
          'Rollback to a hosts file without a managed block must preserve external appended lines.');
        BR07BAssertFileSame(ConfigBefore, FPaths.AppConfigFile, 'Configuration file changed.');
        Assert.AreEqual(0, Length(FConfig.VHosts));
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT44FailedDeletionProducesRecoverableState;
var
  RootDir, DocRoot, ManagedDir, CertFile, KeyFile, HostsAfterDelete, GeneratedAfter: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  HostsBefore, ConfigBefore, GeneratedBefore: TBytes;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      DocRoot := TPath.Combine(FPaths.WwwDir, 'recover.test');
      EnsureDirectory(DocRoot);
      TFile.WriteAllText(TPath.Combine(DocRoot, 'project.txt'), 'KEEP PROJECT DATA', TEncoding.ASCII);
      Manager := NewManager;
      try
        ResultInfo := Manager.AddVHost('recover.test', DocRoot, '', True);
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        ManagedDir := TPath.Combine(FPaths.SslDir, TPath.Combine('vhosts', 'recover.test'));
        CertFile := TPath.Combine(ManagedDir, 'server.crt');
        KeyFile := TPath.Combine(ManagedDir, 'server.key');
        Assert.IsTrue(FileExists(CertFile) and FileExists(KeyFile), 'Managed certificate files must exist after add.');

        HostsBefore := BR07BBytesOf(FHostsPath);
        ConfigBefore := BR07BBytesOf(FPaths.AppConfigFile);
        GeneratedBefore := BR07BBytesOf(FPaths.ApacheVHostsConfFile);

        FConfigFailSaves := 1;
        ResultInfo := Manager.DeleteVHost('recover.test');
        Assert.IsFalse(ResultInfo.Success, 'Injected save failure must fail the deletion.');
        Assert.IsTrue(ResultInfo.Message.Contains('Simulated configuration save failure'), ResultInfo.Message);

        BR07BAssertFileSame(HostsBefore, FHostsPath, 'Failed deletion must restore the hosts file.');
        BR07BAssertFileSame(ConfigBefore, FPaths.AppConfigFile, 'Failed deletion changed the configuration file.');
        BR07BAssertFileSame(GeneratedBefore, FPaths.ApacheVHostsConfFile,
          'Failed deletion must restore the generated Apache configuration.');
        Assert.AreEqual('recover.test', BR07BFindVHost(FConfig, 'recover.test').ServerName);
        Assert.IsTrue(FileExists(CertFile) and FileExists(KeyFile),
          'Failed deletion must keep managed certificate files for recovery.');

        ResultInfo := Manager.DeleteVHost('recover.test');
        Assert.IsTrue(ResultInfo.Success, 'Retry after rollback must succeed: ' + ResultInfo.Message);
        Assert.AreEqual('', BR07BFindVHost(FConfig, 'recover.test').ServerName);
        HostsAfterDelete := BR07ReadRaw(FHostsPath);
        Assert.IsFalse(HostsAfterDelete.Contains('recover.test'), HostsAfterDelete);
        GeneratedAfter := TFile.ReadAllText(FPaths.ApacheVHostsConfFile);
        Assert.IsFalse(GeneratedAfter.Contains('recover.test'), GeneratedAfter);
        Assert.IsFalse(FileExists(CertFile) or FileExists(KeyFile),
          'Committed deletion must remove managed certificate files.');
        Assert.IsFalse(TDirectory.Exists(ManagedDir),
          'Empty managed certificate directory must be removed after committed deletion.');
        Assert.IsTrue(FileExists(TPath.Combine(DocRoot, 'project.txt')),
          'Project document root must not be deleted with the vHost.');
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT45RollbackCleanupFailureRetainsArtifacts;
var
  RootDir, DocRoot, ManagedDir, ArtifactDir, Summary: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
  HostsBefore, ConfigBefore, GeneratedBefore: TBytes;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      Manager := NewManager;
      try
        HostsBefore := BR07BBytesOf(FHostsPath);
        ConfigBefore := BR07BBytesOf(FPaths.AppConfigFile);
        GeneratedBefore := BR07BBytesOf(FPaths.ApacheVHostsConfFile);
        DocRoot := TPath.Combine(FPaths.WwwDir, 'cleanup.test');
        ManagedDir := TPath.Combine(FPaths.SslDir, TPath.Combine('vhosts', 'cleanup.test'));

        FApacheGenFail := True;
        FFailRollbackStep := 'restore-docroot';
        ResultInfo := Manager.AddVHost('cleanup.test', DocRoot, '', True);
        Assert.IsFalse(ResultInfo.Success);
        Assert.IsTrue(ResultInfo.Message.Contains('Rollback incomplete'), ResultInfo.Message);
        Assert.IsTrue(ResultInfo.Message.Contains('Simulated Apache configuration generation failure'),
          'The primary failure must be preserved when rollback also fails: ' + ResultInfo.Message);
        Assert.IsTrue(ResultInfo.Message.Contains('Simulated cleanup failure in restore-docroot'),
          'The secondary rollback failure must be reported: ' + ResultInfo.Message);

        ArtifactDir := BR07BExtractArtifactDir(ResultInfo.Message);
        Assert.IsTrue(ArtifactDir <> '', 'Rollback failure must report the recovery artifact directory.');
        Assert.IsTrue(TDirectory.Exists(ArtifactDir), 'Recovery artifact directory must exist.');
        Assert.IsTrue(FileExists(TPath.Combine(ArtifactDir, 'summary.txt')));
        Assert.IsTrue(FileExists(TPath.Combine(ArtifactDir, 'hosts.prior')));
        Summary := BR07ReadRaw(TPath.Combine(ArtifactDir, 'summary.txt'));
        Assert.IsTrue(Summary.Contains('recovery required = True'), Summary);
        Assert.IsTrue(Summary.Contains('primary error =') and
          Summary.Contains('Simulated Apache configuration generation failure'),
          'The recovery summary must preserve the primary failure: ' + Summary);
        Assert.IsTrue(Summary.Contains('secondary error =') and
          Summary.Contains('Simulated cleanup failure in restore-docroot'),
          'The recovery summary must report the secondary rollback failure: ' + Summary);

        BR07BAssertFileSame(HostsBefore, FHostsPath,
          'Rollback must continue to restore the hosts file after another cleanup step fails.');
        BR07BAssertFileSame(ConfigBefore, FPaths.AppConfigFile,
          'Rollback must restore the configuration file after another cleanup step fails.');
        BR07BAssertFileSame(GeneratedBefore, FPaths.ApacheVHostsConfFile,
          'Rollback must restore the generated Apache configuration after another cleanup step fails.');
        Assert.AreEqual(0, Length(FConfig.VHosts));
        Assert.IsFalse(TDirectory.Exists(ManagedDir),
          'Independent certificate cleanup must still succeed when document-root cleanup fails.');
        Assert.IsTrue(TDirectory.Exists(DocRoot),
          'The failed cleanup step leaves its owned resource for recovery instead of reporting success.');
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT45bCommitCleanupFailureRetainsArtifactsAndReports;
var
  RootDir, DocRoot, OldCert, OldKey, ArtifactDir: string;
  Manager: TVHostManager;
  ResultInfo: TRuntimeActionResult;
begin
  RootDir := CreateTempRoot('br07btxn');
  try
    PrepareFixture(RootDir, '# external header' + #13#10 + '127.0.0.1 localhost' + #13#10);
    try
      DocRoot := TPath.Combine(FPaths.WwwDir, 'oldssl');
      EnsureDirectory(DocRoot);
      Manager := NewManager;
      try
        ResultInfo := Manager.AddVHost('oldssl.test', DocRoot, '', True);
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        OldCert := TPath.Combine(FPaths.SslDir, TPath.Combine('vhosts',
          TPath.Combine('oldssl.test', 'server.crt')));
        OldKey := TPath.Combine(FPaths.SslDir, TPath.Combine('vhosts',
          TPath.Combine('oldssl.test', 'server.key')));
        Assert.IsTrue(FileExists(OldCert) and FileExists(OldKey));

        FFailRollbackStep := 'remove-old-certificates';
        ResultInfo := Manager.UpdateVHost('oldssl.test', 'newssl.test', DocRoot, '', True);
        Assert.IsTrue(ResultInfo.Success, ResultInfo.Message);
        Assert.IsTrue(ResultInfo.Message.Contains('Cleanup incomplete'), ResultInfo.Message);
        Assert.IsTrue(ResultInfo.Message.Contains('Simulated cleanup failure in remove-old-certificates'),
          ResultInfo.Message);
        Assert.IsTrue(FileExists(OldCert) and FileExists(OldKey),
          'A failed cleanup step must not report deleted files.');
        Assert.IsTrue(FileExists(TPath.Combine(FPaths.SslDir, TPath.Combine('vhosts',
          TPath.Combine('newssl.test', 'server.crt')))), 'Committed new certificate must exist.');

        ArtifactDir := BR07BExtractArtifactDir(ResultInfo.Message);
        Assert.IsTrue(ArtifactDir <> '', 'Cleanup failure must report retained recovery artifacts: ' + ResultInfo.Message);
        Assert.IsTrue(TDirectory.Exists(ArtifactDir));
        Assert.IsTrue(FileExists(TPath.Combine(ArtifactDir, 'summary.txt')));
        Assert.AreEqual('newssl.test', BR07BFindVHost(FConfig, 'newssl.test').ServerName);
        Assert.AreEqual('', BR07BFindVHost(FConfig, 'oldssl.test').ServerName);
      finally
        Manager.Free;
      end;
    finally
      FConfig.Free;
    end;
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

procedure TVHostTransactionBR07Tests.TestT45cRecoveryArtifactDirectoryCollisionAvoided;
var
  RootDir, FirstDir, SecondDir, Err: string;
begin
  RootDir := CreateTempRoot('br07b-artifacts');
  try
    FirstDir := CreateVHostArtifactDirectory(RootDir, 'vh-collision', Err);
    Assert.IsTrue((FirstDir <> '') and (Err = ''), Err);
    SecondDir := CreateVHostArtifactDirectory(RootDir, 'vh-collision', Err);
    Assert.IsTrue((SecondDir <> '') and (Err = ''), Err);
    Assert.AreNotEqual(FirstDir, SecondDir, 'Recovery artifact directories must not collide.');
    Assert.IsTrue(TDirectory.Exists(FirstDir) and TDirectory.Exists(SecondDir));
  finally
    TDirectory.Delete(RootDir, True);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TVHostManagerTests);
  TDUnitX.RegisterTestFixture(THostsFileBR07Tests);
  TDUnitX.RegisterTestFixture(TVHostTransactionBR07Tests);

end.
