unit Core.UniWamp.VHostManager;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  Core.UniWamp.TemplateRenderer,
  Core.UniWamp.Types,
  Core.UniWamp.Paths,
  Core.UniWamp.Config,
  Core.UniWamp.ProcessManager,
  Core.UniWamp.ConfigGenerator,
  Core.UniWamp.HostsFileService,
  Core.UniWamp.PackageManager,
  Core.UniWamp.Interfaces,
  Core.UniWamp.Security,
  Core.UniWamp.PortableFiles,
  Core.UniWamp.VHostTransaction;

type
  TVHostManager = class(TInterfacedObject, IVHostManager)
  private
    FPaths: TAppPaths;
    FConfig: TUniWampConfig;
    FHostsFilePathOverride: string;
    FCertificateGenerator: TVHostCertificateProc;
    // Server aliases of the vhost currently being saved; they become SAN entries
    // of its generated certificate. Set only around a transaction run.
    FPendingCertAliases: string;
    FConfigPersister: TVHostStageProc;
    FApacheConfigGenerator: TVHostStageProc;
    FApacheIsRunning: TVHostBooleanFunc;
    FApacheRestart: TVHostStageProc;
    FApacheWaitReady: TVHostStageProc;
    FApacheStart: TVHostStageProc;
    FRollbackStepFilter: TVHostRollbackFilter;
    FHostsServiceConfigurator: THostsServiceConfigureProc;
  private
    procedure EnsureVHostStarterPage(const ServerName, DocumentRoot: string);
    function BuildManagedSslDir(const ServerName: string): string;
    function PrepareDocumentRoot(const Operation: TVHostOperationKind;
      const ServerName, DocumentRoot: string; out ErrorMessage: string): Boolean;
    function CertificateGeneratorAdapter(const CommonName, CertFile, KeyFile: string;
      out ErrorMessage: string): Boolean;
    function BuildTransaction: TVHostTransaction;
  public
    constructor Create(const Paths: TAppPaths; Config: TUniWampConfig;
      const AHostsFilePathOverride: string = '');
    function AddVHost(const ServerName, DocumentRoot, ServerAliases: string; EnableSsl: Boolean): TRuntimeActionResult;
    function UpdateVHost(const OldServerName, NewServerName, DocumentRoot,
      ServerAliases: string; EnableSsl: Boolean): TRuntimeActionResult;
    function DeleteVHost(const ServerName: string): TRuntimeActionResult;
    function GenerateSslCertificate: TRuntimeActionResult;
    function GenerateSslCertificateFor(const CommonName, CertFile, KeyFile: string): TRuntimeActionResult;
    function GenerateSslCertificateForWithAliases(const CommonName, ExtraDnsNames,
      CertFile, KeyFile: string): TRuntimeActionResult;
    function RefreshVHostSslCertificate(const ServerName: string): TRuntimeActionResult;
    function EnsureDefaultSslCertificate(out ErrorMessage: string): Boolean;
    property CertificateGenerator: TVHostCertificateProc read FCertificateGenerator write FCertificateGenerator;
    property ConfigPersister: TVHostStageProc read FConfigPersister write FConfigPersister;
    property ApacheConfigGenerator: TVHostStageProc read FApacheConfigGenerator write FApacheConfigGenerator;
    property ApacheIsRunning: TVHostBooleanFunc read FApacheIsRunning write FApacheIsRunning;
    property ApacheRestart: TVHostStageProc read FApacheRestart write FApacheRestart;
    property ApacheWaitReady: TVHostStageProc read FApacheWaitReady write FApacheWaitReady;
    property ApacheStart: TVHostStageProc read FApacheStart write FApacheStart;
    property RollbackStepFilter: TVHostRollbackFilter read FRollbackStepFilter write FRollbackStepFilter;
    property HostsServiceConfigurator: THostsServiceConfigureProc read FHostsServiceConfigurator write FHostsServiceConfigurator;
  end;

implementation

function TVHostManager.BuildManagedSslDir(const ServerName: string): string;
var
  SslDirName: string;
begin
  SslDirName := ServerName;
  SslDirName := StringReplace(SslDirName, ':', '_', [rfReplaceAll]);
  SslDirName := StringReplace(SslDirName, '/', '_', [rfReplaceAll]);
  SslDirName := StringReplace(SslDirName, '\', '_', [rfReplaceAll]);
  Result := TPath.Combine(FPaths.SslDir, TPath.Combine('vhosts', SslDirName));
end;

procedure TVHostManager.EnsureVHostStarterPage(const ServerName, DocumentRoot: string);
var
  IndexFile: string;
  Values: TDictionary<string, string>;
begin
  IndexFile := TPath.Combine(DocumentRoot, 'index.html');
  if FileExists(IndexFile) then
    Exit;

  Values := TDictionary<string, string>.Create;
  try
    Values.Add('ServerName', ServerName);
    Values.Add('SERVER_NAME', ServerName);
    Values.Add('DocumentRoot', DocumentRoot);
    Values.Add('DOCUMENT_ROOT', DocumentRoot);
    Values.Add('HTTP_PORT', FConfig.HttpPort.ToString);
    Values.Add('Timestamp', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    TTemplateRenderer.RenderToFile(TPath.Combine(FPaths.TemplatesDir, 'vhost-index.html.tpl'), IndexFile, Values);
  finally
    Values.Free;
  end;
end;

constructor TVHostManager.Create(const Paths: TAppPaths; Config: TUniWampConfig;
  const AHostsFilePathOverride: string);
begin
  inherited Create;
  FPaths := Paths;
  FConfig := Config;
  FHostsFilePathOverride := AHostsFilePathOverride;
end;

function TVHostManager.PrepareDocumentRoot(const Operation: TVHostOperationKind;
  const ServerName, DocumentRoot: string; out ErrorMessage: string): Boolean;
begin
  ErrorMessage := '';
  try
    EnsureDirectory(DocumentRoot);
    if Operation = vhoAdd then
      EnsureVHostStarterPage(ServerName, DocumentRoot);
    Result := True;
  except
    on E: Exception do
    begin
      ErrorMessage := E.Message;
      Result := False;
    end;
  end;
end;

function TVHostManager.CertificateGeneratorAdapter(const CommonName, CertFile,
  KeyFile: string; out ErrorMessage: string): Boolean;
var
  ResultInfo: TRuntimeActionResult;
begin
  ResultInfo := GenerateSslCertificateForWithAliases(CommonName, FPendingCertAliases, CertFile, KeyFile);
  Result := ResultInfo.Success;
  ErrorMessage := ResultInfo.Message;
end;

function TVHostManager.BuildTransaction: TVHostTransaction;
begin
  Result := TVHostTransaction.Create(FPaths, FConfig, FHostsFilePathOverride);
  Result.PrepareDocumentRoot := PrepareDocumentRoot;
  if Assigned(FCertificateGenerator) then
    Result.CertificateGenerator := FCertificateGenerator
  else
    Result.CertificateGenerator := CertificateGeneratorAdapter;
  if Assigned(FConfigPersister) then
    Result.ConfigPersister := FConfigPersister;
  if Assigned(FApacheConfigGenerator) then
    Result.ApacheConfigGenerator := FApacheConfigGenerator;
  if Assigned(FApacheIsRunning) then
    Result.ApacheIsRunning := FApacheIsRunning;
  if Assigned(FApacheRestart) then
    Result.ApacheRestart := FApacheRestart;
  if Assigned(FApacheWaitReady) then
    Result.ApacheWaitReady := FApacheWaitReady;
  if Assigned(FApacheStart) then
    Result.ApacheStart := FApacheStart;
  if Assigned(FRollbackStepFilter) then
    Result.RollbackStepFilter := FRollbackStepFilter;
  if Assigned(FHostsServiceConfigurator) then
    Result.ConfigureHostsService := FHostsServiceConfigurator;
end;

function TVHostManager.AddVHost(const ServerName, DocumentRoot, ServerAliases: string;
  EnableSsl: Boolean): TRuntimeActionResult;
var
  Entry: TVHostEntry;
  NormalizedServerName: string;
  NormalizedDocumentRoot: string;
  NormalizedAliases: string;
  ErrorMessage: string;
  ManagedSslDir: string;
  Transaction: TVHostTransaction;
  Outcome: TVHostTransactionResult;
begin
  Result.Success := False;
  Result.Message := '';

  if not ValidateServerName(ServerName, NormalizedServerName, ErrorMessage) then
  begin
    Result.Message := ErrorMessage;
    Exit;
  end;

  if not ValidateDocumentRoot(DocumentRoot, NormalizedDocumentRoot, ErrorMessage) then
  begin
    Result.Message := ErrorMessage;
    Exit;
  end;

  if not ValidateServerAliases(ServerAliases, NormalizedAliases, ErrorMessage) then
  begin
    Result.Message := ErrorMessage;
    Exit;
  end;

  Entry := Default(TVHostEntry);
  Entry.ServerName := NormalizedServerName;
  Entry.ServerAliases := NormalizedAliases;
  Entry.DocumentRoot := NormalizedDocumentRoot;
  Entry.EnableSsl := EnableSsl;
  Entry.SslCertFile := '';
  Entry.SslKeyFile := '';
  ManagedSslDir := '';
  if EnableSsl then
  begin
    ManagedSslDir := BuildManagedSslDir(NormalizedServerName);
    Entry.SslCertFile := TPath.Combine(ManagedSslDir, 'server.crt');
    Entry.SslKeyFile := TPath.Combine(ManagedSslDir, 'server.key');
  end;

  Transaction := BuildTransaction;
  FPendingCertAliases := NormalizedAliases;
  try
    Transaction.Run(vhoAdd, Default(TVHostEntry), Entry, EnableSsl, '', ManagedSslDir, Outcome);
  finally
    FPendingCertAliases := '';
    Transaction.Free;
  end;
  Result.Success := Outcome.Success;
  Result.Message := Outcome.Message;
end;

function TVHostManager.UpdateVHost(const OldServerName, NewServerName, DocumentRoot,
  ServerAliases: string; EnableSsl: Boolean): TRuntimeActionResult;
var
  OldEntry: TVHostEntry;
  NewEntry: TVHostEntry;
  VHost: TVHostEntry;
  Found: Boolean;
  NormalizedOldServerName: string;
  NormalizedNewServerName: string;
  NormalizedDocumentRoot: string;
  NormalizedAliases: string;
  ErrorMessage: string;
  OldManagedSslDir: string;
  NewManagedSslDir: string;
  ServerNameChanged: Boolean;
  SslWasEnabled: Boolean;
  GenerateCertificate: Boolean;
  Transaction: TVHostTransaction;
  Outcome: TVHostTransactionResult;
begin
  Result.Success := False;
  Result.Message := '';

  if not ValidateServerName(NewServerName, NormalizedNewServerName, ErrorMessage) then
  begin
    Result.Message := ErrorMessage;
    Exit;
  end;
  if not ValidateDocumentRoot(DocumentRoot, NormalizedDocumentRoot, ErrorMessage) then
  begin
    Result.Message := ErrorMessage;
    Exit;
  end;
  if not ValidateServerAliases(ServerAliases, NormalizedAliases, ErrorMessage) then
  begin
    Result.Message := ErrorMessage;
    Exit;
  end;

  NormalizedOldServerName := Trim(OldServerName);
  ServerNameChanged := not SameText(NormalizedOldServerName, NormalizedNewServerName);

  Found := False;
  OldEntry := Default(TVHostEntry);
  for VHost in FConfig.VHosts do
    if SameText(VHost.ServerName, NormalizedOldServerName) then
    begin
      OldEntry := VHost;
      Found := True;
      Break;
    end;
  if not Found then
  begin
    Result.Message := 'VHost not found: ' + OldServerName;
    Exit;
  end;

  if ServerNameChanged then
    for VHost in FConfig.VHosts do
      if SameText(VHost.ServerName, NormalizedNewServerName) then
      begin
        Result.Message := 'A vHost with the server name "' + NormalizedNewServerName + '" already exists.';
        Exit;
      end;

  SslWasEnabled := OldEntry.EnableSsl;
  NewEntry := Default(TVHostEntry);
  NewEntry.ServerName := NormalizedNewServerName;
  NewEntry.ServerAliases := NormalizedAliases;
  NewEntry.DocumentRoot := NormalizedDocumentRoot;
  NewEntry.EnableSsl := EnableSsl;
  NewEntry.PinnedSyncUploadProfile := OldEntry.PinnedSyncUploadProfile;
  NewEntry.PinnedSyncDownloadProfile := OldEntry.PinnedSyncDownloadProfile;

  OldManagedSslDir := BuildManagedSslDir(OldEntry.ServerName);
  NewManagedSslDir := BuildManagedSslDir(NormalizedNewServerName);
  GenerateCertificate := False;

  if EnableSsl then
  begin
    NewEntry.SslCertFile := TPath.Combine(NewManagedSslDir, 'server.crt');
    NewEntry.SslKeyFile := TPath.Combine(NewManagedSslDir, 'server.key');
    if (not SslWasEnabled) or ServerNameChanged or
       (not FileExists(NewEntry.SslCertFile)) or (not FileExists(NewEntry.SslKeyFile)) then
      GenerateCertificate := True
    else
    begin
      NewEntry.SslCertFile := OldEntry.SslCertFile;
      NewEntry.SslKeyFile := OldEntry.SslKeyFile;
    end;
  end;

  Transaction := BuildTransaction;
  FPendingCertAliases := NormalizedAliases;
  try
    Transaction.Run(vhoUpdate, OldEntry, NewEntry, GenerateCertificate,
      OldManagedSslDir, NewManagedSslDir, Outcome);
  finally
    FPendingCertAliases := '';
    Transaction.Free;
  end;
  Result.Success := Outcome.Success;
  Result.Message := Outcome.Message;
end;

function TVHostManager.DeleteVHost(const ServerName: string): TRuntimeActionResult;
var
  OldEntry: TVHostEntry;
  VHost: TVHostEntry;
  Found: Boolean;
  OldManagedSslDir: string;
  Transaction: TVHostTransaction;
  Outcome: TVHostTransactionResult;
begin
  Result.Success := False;
  Result.Message := '';

  Found := False;
  OldEntry := Default(TVHostEntry);
  for VHost in FConfig.VHosts do
    if SameText(VHost.ServerName, ServerName) then
    begin
      OldEntry := VHost;
      Found := True;
      Break;
    end;
  if not Found then
    OldEntry.ServerName := ServerName;

  OldManagedSslDir := BuildManagedSslDir(OldEntry.ServerName);
  Transaction := BuildTransaction;
  try
    Transaction.Run(vhoDelete, OldEntry, Default(TVHostEntry), False,
      OldManagedSslDir, '', Outcome);
  finally
    Transaction.Free;
  end;
  Result.Success := Outcome.Success;
  Result.Message := Outcome.Message;
end;

function TVHostManager.GenerateSslCertificate: TRuntimeActionResult;
begin
  Result := GenerateSslCertificateFor(FConfig.HostName,
    TPath.Combine(FPaths.SslDir, 'server.crt'),
    TPath.Combine(FPaths.SslDir, 'server.key'));
end;

function TVHostManager.GenerateSslCertificateFor(const CommonName, CertFile,
  KeyFile: string): TRuntimeActionResult;
begin
  Result := GenerateSslCertificateForWithAliases(CommonName, '', CertFile, KeyFile);
end;

function TVHostManager.GenerateSslCertificateForWithAliases(const CommonName, ExtraDnsNames,
  CertFile, KeyFile: string): TRuntimeActionResult;
var
  OpenSslExe: string;
  OpenSslConf: string;
  OpenSslArgs: string;
  CommandOutput: string;
  OpenSslSucceeded: Boolean;
  CertDir: string;
  MkcertOutput: string;
  MkcertInstallOutput: string;
  MkcertError: string;
  OpenSslError: string;
  SanList: TStringList;
  AliasParts: TStringList;
  I: Integer;
  Item: string;
  SanDnsArgs: string;
  OpenSslSan: string;
  CertExisted: Boolean;
  KeyExisted: Boolean;
  CertPrior: TBytes;
  KeyPrior: TBytes;
  PreserveError: string;

  function SameBytes(const A, B: TBytes): Boolean;
  begin
    Result := (Length(A) = Length(B)) and
      ((Length(A) = 0) or CompareMem(@A[0], @B[0], Length(A)));
  end;

  procedure RemovePartialFiles;
  begin
    try
      if CertExisted then
      begin
        if (not FileExists(CertFile)) or not SameBytes(TFile.ReadAllBytes(CertFile), CertPrior) then
          AtomicWriteBytesFile(CertFile, CertPrior, '');
      end
      else if FileExists(CertFile) then
        TFile.Delete(CertFile);
    except
      on E: Exception do
        if PreserveError = '' then
          PreserveError := 'previous certificate file could not be restored: ' + E.Message;
    end;
    try
      if KeyExisted then
      begin
        if (not FileExists(KeyFile)) or not SameBytes(TFile.ReadAllBytes(KeyFile), KeyPrior) then
          AtomicWriteBytesFile(KeyFile, KeyPrior, '');
      end
      else if FileExists(KeyFile) then
        TFile.Delete(KeyFile);
    except
      on E: Exception do
        if PreserveError = '' then
          PreserveError := 'previous key file could not be restored: ' + E.Message;
    end;
  end;

  procedure AppendPreserveError;
  begin
    if PreserveError <> '' then
      Result.Message := Result.Message + sLineBreak + PreserveError;
  end;

begin
  Result.Success := False;
  Result.Message := '';
  MkcertError := '';
  OpenSslError := '';
  PreserveError := '';
  SanList := TStringList.Create;
  AliasParts := TStringList.Create;
  try
  SanList.Duplicates := dupIgnore;
  SanList.Add(Trim(CommonName));
  if Trim(ExtraDnsNames) <> '' then
  begin
    AliasParts.StrictDelimiter := True;
    AliasParts.Delimiter := ' ';
    AliasParts.DelimitedText := StringReplace(Trim(ExtraDnsNames), ',', ' ', [rfReplaceAll]);
    for I := 0 to AliasParts.Count - 1 do
    begin
      Item := Trim(AliasParts[I]);
      if (Item <> '') and (SanList.IndexOf(Item) < 0) then
        SanList.Add(Item);
    end;
  end;
  SanDnsArgs := '';
  OpenSslSan := '';
  for I := 0 to SanList.Count - 1 do
  begin
    SanDnsArgs := SanDnsArgs + ' "' + SanList[I] + '"';
    if OpenSslSan <> '' then
      OpenSslSan := OpenSslSan + ',';
    if (Pos('.', SanList[I]) > 0) and CharInSet(SanList[I][1], ['0'..'9']) then
      OpenSslSan := OpenSslSan + 'IP:' + SanList[I]
    else
      OpenSslSan := OpenSslSan + 'DNS:' + SanList[I];
  end;
  if SanList.IndexOf('127.0.0.1') < 0 then
  begin
    SanDnsArgs := SanDnsArgs + ' 127.0.0.1';
    OpenSslSan := OpenSslSan + ',IP:127.0.0.1';
  end;
  SanDnsArgs := SanDnsArgs + ' ::1';
  OpenSslSan := OpenSslSan + ',IP:::1';
  CertExisted := FileExists(CertFile);
  if CertExisted then
    CertPrior := TFile.ReadAllBytes(CertFile)
  else
    CertPrior := nil;
  KeyExisted := FileExists(KeyFile);
  if KeyExisted then
    KeyPrior := TFile.ReadAllBytes(KeyFile)
  else
    KeyPrior := nil;
  CertDir := TPath.GetDirectoryName(CertFile);
  if CertDir <> '' then
    EnsureDirectory(CertDir);

  if FileExists(FPaths.MkcertExe) then
  begin
    // Ensure the CA is installed in the trust store (prompts UAC on first run)
    TProcessManager.RunAndCaptureOutput(FPaths.MkcertExe, '-install', FPaths.MkcertDir, MkcertInstallOutput, 60000);
    if TProcessManager.RunAndCaptureOutput(
      FPaths.MkcertExe,
      '-cert-file "' + CertFile + '" -key-file "' + KeyFile + '"' + SanDnsArgs,
      FPaths.MkcertDir,
      MkcertOutput,
      30000) and FileExists(CertFile) and FileExists(KeyFile) then
    begin
      Result.Success := True;
      Result.Message := 'SSL certificate generated successfully via mkcert (locally trusted).';
      Exit;
    end;
    MkcertError := Trim(MkcertInstallOutput);
    if Trim(MkcertOutput) <> '' then
    begin
      if MkcertError <> '' then
        MkcertError := MkcertError + sLineBreak;
      MkcertError := MkcertError + Trim(MkcertOutput);
    end;
    if MkcertError = '' then
      MkcertError := 'mkcert certificate generation failed.';
    RemovePartialFiles;
  end;

  // 2. Fallback to OpenSSL (untrusted self-signed)
  OpenSslExe := TPath.Combine(FPaths.ApacheBinDir, 'openssl.exe');
  if not FileExists(OpenSslExe) then
  begin
    if MkcertError <> '' then
      Result.Message := 'SSL certificate generation failed: ' + MkcertError + sLineBreak +
        'OpenSSL executable not found.'
    else
      Result.Message := 'OpenSSL executable not found.';
    AppendPreserveError;
    Exit;
  end;

  OpenSslConf := TPath.Combine(FPaths.ApacheConfDir, 'openssl.cnf');
  if not FileExists(OpenSslConf) then
    OpenSslConf := TPath.Combine(FPaths.ApacheBinDir, 'openssl.cnf');
  OpenSslArgs := 'req -x509 -nodes -days 365 -newkey rsa:2048 ';
  if FileExists(OpenSslConf) then
    OpenSslArgs := OpenSslArgs + '-config "' + OpenSslConf + '" ';
  OpenSslArgs := OpenSslArgs +
    '-subj "/CN=' + CommonName + '" ' +
    '-addext "subjectAltName=' + OpenSslSan + '" ' +
    '-keyout "' + KeyFile + '" ' +
    '-out "' + CertFile + '"';
  OpenSslSucceeded := TProcessManager.RunAndCaptureOutput(
    OpenSslExe,
    OpenSslArgs,
    FPaths.SslDir,
    CommandOutput,
    120000);
  if OpenSslSucceeded and FileExists(CertFile) and FileExists(KeyFile) then
  begin
    Result.Success := True;
    Result.Message := 'SSL certificate generated via OpenSSL (untrusted).';
  end
  else
  begin
    OpenSslError := Trim(CommandOutput);
    if OpenSslError = '' then
      OpenSslError := 'OpenSSL certificate generation failed.';
    RemovePartialFiles;
    if MkcertError <> '' then
      Result.Message := 'SSL certificate generation failed: ' + MkcertError + sLineBreak +
        OpenSslError
    else
      Result.Message := OpenSslError;
    AppendPreserveError;
  end;
  finally
    AliasParts.Free;
    SanList.Free;
  end;
end;

function TVHostManager.RefreshVHostSslCertificate(const ServerName: string): TRuntimeActionResult;
var
  Entry: TVHostEntry;
  Found: Boolean;
  ConfigGenerator: TConfigurationGenerator;
begin
  Result.Success := False;
  Result.Message := '';
  Found := False;
  for Entry in FConfig.VHosts do
    if SameText(Entry.ServerName, ServerName) then
    begin
      Found := True;
      Break;
    end;

  if not Found then
  begin
    Result.Message := 'VHost not found: ' + ServerName;
    Exit;
  end;

  if not Entry.EnableSsl then
  begin
    Result.Message := 'SSL is not enabled for this vHost.';
    Exit;
  end;

  if Entry.SslCertFile = '' then
    Entry.SslCertFile := TPath.Combine(BuildManagedSslDir(ServerName), 'server.crt');
  if Entry.SslKeyFile = '' then
    Entry.SslKeyFile := TPath.Combine(BuildManagedSslDir(ServerName), 'server.key');

  Result := GenerateSslCertificateFor(Entry.ServerName, Entry.SslCertFile, Entry.SslKeyFile);
  if not Result.Success then
    Exit;

  FConfig.AddOrUpdateVHost(Entry);
  ConfigGenerator := TConfigurationGenerator.Create(FPaths, FConfig);
  try
    ConfigGenerator.GenerateVHostConfig;
  finally
    ConfigGenerator.Free;
  end;
  Result.Message := 'SSL certificate refreshed for ' + ServerName;
end;

function TVHostManager.EnsureDefaultSslCertificate(out ErrorMessage: string): Boolean;
var
  CertFile: string;
  KeyFile: string;
  ResultInfo: TRuntimeActionResult;
begin
  Result := True;
  ErrorMessage := '';

  CertFile := TPath.Combine(FPaths.SslDir, 'server.crt');
  KeyFile := TPath.Combine(FPaths.SslDir, 'server.key');
  if FileExists(CertFile) and FileExists(KeyFile) then
    Exit;

  ResultInfo := GenerateSslCertificateFor(FConfig.HostName, CertFile, KeyFile);
  Result := ResultInfo.Success;
  if not Result then
    ErrorMessage := ResultInfo.Message;
end;

end.
