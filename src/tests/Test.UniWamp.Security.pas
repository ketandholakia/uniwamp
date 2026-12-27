unit Test.UniWamp.Security;

interface

uses
  DUnitX.TestFramework,
  Core.UniWamp.Paths,
  Core.UniWamp.Types,
  Core.UniWamp.Config,
  Core.UniWamp.SyncTypes,
  Core.UniWamp.FreeFileSyncBatchWriter,
  Core.UniWamp.FreeFileSyncService,
  UniWamp.TestIsolation;

const
  CANARY_TOKEN_A = 'BR02-CANARY-A-7f3a';
  CANARY_TOKEN_B = 'BR02-CANARY-B-91be';

type
  [TestFixture]
  TSecurityTests = class
  public
    [Test]
    procedure TestExtractZipSafelyRejectsTraversalEntry;
    [Test]
    procedure TestValidateProfileNameAcceptsPlainNames;
    [Test]
    procedure TestValidateProfileNameRejectsTraversalAndMarkup;
    [Test]
    procedure TestValidateZipArchiveStructureRejectsTraversalEntry;
    [Test]
    procedure TestValidateZipArchiveStructureRejectsDuplicateEntry;
    [Test]
    procedure TestValidateZipArchiveStructureRejectsOversizedEntry;
    [Test]
    procedure TestValidateServerNameRejectsTrailingAndDoubleDots;
    [Test]
    procedure TestCanWriteHostsTarget;
  end;

  TRecordingFreeFileSyncService = class(TFreeFileSyncService)
  public
    LaunchCalls: Integer;
    LastBatchFile: string;
    BatchExistedAtLaunch: Boolean;
    BatchContentAtLaunch: string;
    LaunchShouldSucceed: Boolean;
    LaunchOutput: string;
    LaunchRaises: Boolean;
    SeenBatchFiles: TArray<string>;
    constructor Create(const Paths: TAppPaths; Config: TUniWampConfig);
  protected
    function LaunchSync(const FreeFileSyncExe, BatchFilePath: string;
      out Output: string): Boolean; override;
  end;

  { BR02 regression tests: FreeFileSync dry-run safety, transport integrity,
    credential protection, execution-file lifecycle and XML correctness.
    Uses the BR01 isolation fixture; never launches real FreeFileSync, never
    opens a network connection and never uses stored credentials. }
  [TestFixture]
  TFreeFileSyncSafetyTests = class
  private
    FIsolation: TTestIsolation;
    FPaths: TAppPaths;
    FConfig: TUniWampConfig;
    FLocalDir: string;
    FRemoteDir: string;
    function FfsTmpDir: string;
    function NewService: TRecordingFreeFileSyncService;
    function NewLocalProfile(const ProfileName: string): TSyncProfile;
    function NewJobSpec(const Protocol: string): TFreeFileSyncJobSpec;
    function ListJobFiles: TArray<string>;
  public
    [Setup]
    procedure SetUp;
    [TearDown]
    procedure TearDown;

    [Test] procedure TestDryRunExecuteRejectedWithoutLaunchOrFiles;
    [Test] procedure TestDryRunVHostSyncRejected;
    [Test] procedure TestDryRunPreviewDoesNotLaunchOrCreateBatch;
    [Test] procedure TestDryRunRejectionDoesNotMutateConfig;
    [Test] procedure TestDryRunMessageIsExplicit;
    [Test] procedure TestConfirmedLocalSyncLaunchesFakeExactlyOnce;
    [Test] procedure TestDryRunByDefaultProfileRequiresExplicitRealRun;
    [Test] procedure TestSavePreservesDryRunByDefaultTrue;
    [Test] procedure TestFtpsGuiSerializationRejected;
    [Test] procedure TestFtpsBatchSerializationRejected;
    [Test] procedure TestFtpsProfileRoundTripUnchanged;
    [Test] procedure TestFtpsErrorIsExplicitAndNoFallbackArtifact;
    [Test] procedure TestUnknownProtocolRejected;
    [Test] procedure TestExplicitFtpSelectionRetainedWithoutCredentials;
    [Test] procedure TestSftpRejectedWithHostKeyExplanation;
    [Test] procedure TestEmptyFtpHostRejected;
    [Test] procedure TestFtpUrlEncodingForUserAndPath;
    [Test] procedure TestGeneratedFilesContainNoCredentialCanary;
    [Test] procedure TestExceptionMessagesContainNoCredentialCanary;
    [Test] procedure TestExclusiveCreationRefusesOverwrite;
    [Test] procedure TestLegacyArtifactCountAndWarning;
    [Test] procedure TestCleanupRemovesOnlyOwnBatchFile;
    [Test] procedure TestLaunchFailureStillCleansUpBatchFile;
    [Test] procedure TestXmlEscapingAndNoDoubleEscaping;
    [Test] procedure TestTwoWayAndMirrorPolicyInGuiAndBatch;
    [Test] procedure TestUnsupportedDirectionRejected;
    [Test] procedure TestUniqueExecutionPathsAndTimeoutCleanup;
    [Test] procedure TestFtpHostAndPortValidationRejectsInjectedValues;
    [Test] procedure TestLegacyGuidSuffixDetectionRequiresHexGuid;
    [Test] procedure TestProfileNameCannotEscapeJobDirectory;
    [Test] procedure TestVHostSyncPreservesUserProfiles;
    [Test] procedure TestCancelledConfirmationSequenceLeavesNoExecutableJobOrHistory;
    [Test] procedure TestResultMessagesAndArtifactsContainNoCanaryRawOrBase64;
    [Test] procedure TestOverlappingJobsUseIndependentFilesAndCleanup;
    [Test] procedure TestLaunchExceptionStillCleansUpBatchFile;
    [Test] procedure TestInterruptedExecutionOrphanIsPreservedAndNewRunRecovers;
    [Test] procedure TestXmlWithQuotesAndApostrophesParsesSemantically;
  end;

  [TestFixture]
  TElevatedHostsAndTemplateTests = class
  private
    FDir: string;
    FTarget: string;
    FStaged: string;
    function Apply: Boolean;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure TestOnlyManagedBlockIsApplied;
    [Test] procedure TestBlockIsAppendedWhenTargetHasNone;
    [Test] procedure TestNonLoopbackLineIsRejected;
    [Test] procedure TestStagedFileWithoutBlockIsRejected;
    [Test] procedure TestFallbackTemplateUsesPhpModuleNamePlaceholder;
    [Test] procedure TestHardcodedPhpModuleTemplateIsMigrated;
  end;

implementation

uses
  System.Classes,
  System.IOUtils,
  System.NetEncoding,
  System.SysUtils,
  System.Zip,
  Core.UniWamp.HostsFileService,
  Core.UniWamp.TemplateRenderer,
  Core.UniWamp.Security;

type
  TNestedLaunchService = class(TRecordingFreeFileSyncService)
  public
    InnerService: TRecordingFreeFileSyncService;
    InnerProfileName: string;
    InnerBatchPath: string;
    OuterExistedDuringInner: Boolean;
    InnerExistedDuringInner: Boolean;
    InnerResultSuccess: Boolean;
    InnerResultMessage: string;
    InnerDeletedAfterInner: Boolean;
    OuterSurvivedInner: Boolean;
  protected
    function LaunchSync(const FreeFileSyncExe, BatchFilePath: string;
      out Output: string): Boolean; override;
  end;

function TNestedLaunchService.LaunchSync(const FreeFileSyncExe, BatchFilePath: string;
  out Output: string): Boolean;
var
  InnerRes: TRuntimeActionResult;
begin
  Result := inherited LaunchSync(FreeFileSyncExe, BatchFilePath, Output);
  OuterExistedDuringInner := TFile.Exists(BatchFilePath);
  InnerRes := InnerService.ExecuteProfileForVHost(InnerProfileName, '', False);
  InnerResultSuccess := InnerRes.Success;
  InnerResultMessage := InnerRes.Message;
  InnerBatchPath := InnerService.LastBatchFile;
  InnerExistedDuringInner := InnerService.BatchExistedAtLaunch;
  InnerDeletedAfterInner := not TFile.Exists(InnerBatchPath);
  OuterSurvivedInner := TFile.Exists(BatchFilePath);
end;

function XmlFindSemicolon(const Text: string; StartPos: Integer): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := StartPos to Length(Text) do
    if Text[I] = ';' then
      Exit(I);
end;

function DecodeXmlTextStrict(const Text: string): string;
var
  I, SemiPos, CodePoint: Integer;
  Entity: string;
begin
  Result := '';
  I := 1;
  while I <= Length(Text) do
  begin
    if Text[I] <> '&' then
    begin
      Result := Result + Text[I];
      Inc(I);
      Continue;
    end;
    SemiPos := XmlFindSemicolon(Text, I + 1);
    if SemiPos = 0 then
      raise Exception.Create('Malformed XML: unterminated entity reference.');
    Entity := Copy(Text, I + 1, SemiPos - I - 1);
    if Entity = 'amp' then
      Result := Result + '&'
    else if Entity = 'lt' then
      Result := Result + '<'
    else if Entity = 'gt' then
      Result := Result + '>'
    else if Entity = 'quot' then
      Result := Result + '"'
    else if Entity = 'apos' then
      Result := Result + ''''
    else if (Length(Entity) > 1) and (Entity[1] = '#') then
    begin
      if (Length(Entity) > 2) and CharInSet(Entity[2], ['x', 'X']) then
        CodePoint := StrToInt('$' + Copy(Entity, 3, MaxInt))
      else
        CodePoint := StrToInt(Copy(Entity, 2, MaxInt));
      Result := Result + Char(CodePoint);
    end
    else
      raise Exception.Create('Malformed XML: unknown entity &' + Entity + ';');
    I := SemiPos + 1;
  end;
end;

procedure ValidateXmlAttributes(const AttributeText: string);
var
  I, NameStart, ValueStart: Integer;
  Quote: Char;
begin
  I := 1;
  while I <= Length(AttributeText) do
  begin
    if AttributeText[I] = ' ' then
    begin
      Inc(I);
      Continue;
    end;
    NameStart := I;
    while (I <= Length(AttributeText)) and not CharInSet(AttributeText[I], ['=', ' ', '/']) do
      Inc(I);
    if (NameStart = I) or (I > Length(AttributeText)) or (AttributeText[I] <> '=') then
      raise Exception.Create('Malformed XML: invalid attribute syntax.');
    Inc(I);
    if (I > Length(AttributeText)) or not CharInSet(AttributeText[I], ['"', '''']) then
      raise Exception.Create('Malformed XML: attribute value must be quoted.');
    Quote := AttributeText[I];
    Inc(I);
    ValueStart := I;
    while (I <= Length(AttributeText)) and (AttributeText[I] <> Quote) do
      Inc(I);
    if I > Length(AttributeText) then
      raise Exception.Create('Malformed XML: unterminated attribute value.');
    DecodeXmlTextStrict(Copy(AttributeText, ValueStart, I - ValueStart));
    Inc(I);
  end;
end;

procedure ParseXmlElements(const Xml: string; out Paths, Texts: TArray<string>);
var
  I, TagEnd, Count, Depth, LastPos, K: Integer;
  TagText, TagName, FullPath, InnerText, RawText: string;
  StackTags: array[0..63] of string;
  StackText: array[0..63] of string;
  StackHasChild: array[0..63] of Boolean;
  SelfClosing, IsClosing, RootSeen: Boolean;

  procedure RecordElement(const ElementPath, ElementText: string);
  var
    Index, Seen: Integer;
  begin
    if Count >= Length(Paths) then
    begin
      SetLength(Paths, Count * 2 + 8);
      SetLength(Texts, Count * 2 + 8);
    end;
    Seen := 0;
    for Index := 0 to Count - 1 do
      if (Paths[Index] = ElementPath) or
         ((Length(Paths[Index]) > Length(ElementPath)) and
          (Copy(Paths[Index], 1, Length(ElementPath) + 1) = ElementPath + '[')) then
        Inc(Seen);
    if Seen = 0 then
      Paths[Count] := ElementPath
    else
      Paths[Count] := ElementPath + '[' + IntToStr(Seen + 1) + ']';
    Texts[Count] := ElementText;
    Inc(Count);
  end;

  function StackPath(const Name: string): string;
  var
    Index: Integer;
  begin
    Result := Name;
    for Index := Depth - 1 downto 0 do
      Result := StackTags[Index] + '/' + Result;
  end;

begin
  if Copy(Xml, 1, 5) <> '<?xml' then
    raise Exception.Create('Malformed XML: missing declaration.');
  Count := 0;
  Depth := 0;
  RootSeen := False;
  Paths := nil;
  Texts := nil;
  LastPos := 1;
  I := 1;
  while I <= Length(Xml) do
  begin
    if Xml[I] <> '<' then
    begin
      Inc(I);
      Continue;
    end;
    RawText := Copy(Xml, LastPos, I - LastPos);
    if Trim(RawText) <> '' then
    begin
      if Depth = 0 then
        raise Exception.Create('Malformed XML: character data outside the root element.');
      StackText[Depth - 1] := StackText[Depth - 1] + RawText;
    end;
    TagEnd := I + 1;
    while (TagEnd <= Length(Xml)) and (Xml[TagEnd] <> '>') do
      Inc(TagEnd);
    if TagEnd > Length(Xml) then
      raise Exception.Create('Malformed XML: unterminated tag.');
    TagText := Copy(Xml, I + 1, TagEnd - I - 1);
    I := TagEnd + 1;
    LastPos := I;
    if Copy(TagText, 1, 1) = '?' then
      Continue;
    if Copy(TagText, 1, 3) = '!--' then
    begin
      if Copy(TagText, Length(TagText) - 1, 2) <> '--' then
        raise Exception.Create('Malformed XML: unterminated comment.');
      Continue;
    end;
    SelfClosing := (Length(TagText) > 1) and (TagText[Length(TagText)] = '/');
    if SelfClosing then
      TagText := Copy(TagText, 1, Length(TagText) - 1);
    IsClosing := Copy(TagText, 1, 1) = '/';
    if IsClosing then
    begin
      TagName := Copy(TagText, 2, MaxInt);
      if (Depth = 0) or (StackTags[Depth - 1] <> TagName) then
        raise Exception.Create('Malformed XML: mismatched closing tag </' + TagName + '>.');
      Dec(Depth);
      FullPath := StackPath(TagName);
      if StackHasChild[Depth] then
      begin
        if Trim(StackText[Depth]) <> '' then
          raise Exception.Create('Malformed XML: mixed content in <' + TagName + '>.');
        InnerText := '';
      end
      else
        InnerText := DecodeXmlTextStrict(StackText[Depth]);
      RecordElement(FullPath, InnerText);
      Continue;
    end;
    TagText := Trim(TagText);
    if (TagText = '') or not CharInSet(TagText[1], ['A'..'Z', 'a'..'z', '_']) then
      raise Exception.Create('Malformed XML: invalid tag name.');
    K := 1;
    while (K <= Length(TagText)) and
          CharInSet(TagText[K], ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', '.', ':']) do
      Inc(K);
    TagName := Copy(TagText, 1, K - 1);
    ValidateXmlAttributes(Copy(TagText, K, MaxInt));
    if SelfClosing then
    begin
      if Depth = 0 then
      begin
        if RootSeen then
          raise Exception.Create('Malformed XML: multiple root elements.');
        RootSeen := True;
      end
      else
        StackHasChild[Depth - 1] := True;
      RecordElement(StackPath(TagName), '');
      Continue;
    end;
    if Depth = 0 then
    begin
      if RootSeen then
        raise Exception.Create('Malformed XML: multiple root elements.');
      RootSeen := True;
    end
    else
      StackHasChild[Depth - 1] := True;
    if Depth > High(StackTags) then
      raise Exception.Create('Malformed XML: nesting too deep.');
    StackTags[Depth] := TagName;
    StackText[Depth] := '';
    StackHasChild[Depth] := False;
    Inc(Depth);
  end;
  if Trim(Copy(Xml, LastPos, MaxInt)) <> '' then
    raise Exception.Create('Malformed XML: character data outside the root element.');
  if Depth <> 0 then
    raise Exception.Create('Malformed XML: unclosed element <' + StackTags[Depth - 1] + '>.');
  if not RootSeen then
    raise Exception.Create('Malformed XML: missing root element.');
  SetLength(Paths, Count);
  SetLength(Texts, Count);
end;

function XmlTextAtPath(const Paths, Texts: TArray<string>; const WantedPath: string): string;
var
  I, Matches: Integer;
begin
  Result := '';
  Matches := 0;
  for I := 0 to High(Paths) do
    if Paths[I] = WantedPath then
    begin
      Inc(Matches);
      Result := Texts[I];
    end;
  if Matches <> 1 then
    raise Exception.CreateFmt('Expected exactly one XML node at %s, found %d.', [WantedPath, Matches]);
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

procedure WriteZipEntry(const ZipPath, ArchivePath, Content: string);
var
  TempFile: string;
  Zip: TZipFile;
begin
  TempFile := TPath.ChangeExtension(TPath.GetTempFileName, '.txt');
  TFile.WriteAllText(TempFile, Content, TEncoding.UTF8);
  Zip := TZipFile.Create;
  try
    Zip.Open(ZipPath, zmWrite);
    Zip.Add(TempFile, ArchivePath);
    Zip.Close;
  finally
    Zip.Free;
    if TFile.Exists(TempFile) then
      TFile.Delete(TempFile);
  end;
end;

procedure PatchBytesInFile(const FileName, OldText, NewText: string);
var
  Bytes: TBytes;
  OldBytes: TBytes;
  NewBytes: TBytes;
  I: Integer;
  Match: Boolean;
begin
  if Length(OldText) <> Length(NewText) then
    raise Exception.Create('Patch text must be the same length.');
  Bytes := TFile.ReadAllBytes(FileName);
  OldBytes := TEncoding.ASCII.GetBytes(OldText);
  NewBytes := TEncoding.ASCII.GetBytes(NewText);
  for I := 0 to Length(Bytes) - Length(OldBytes) do
  begin
    Match := True;
    for var J := 0 to High(OldBytes) do
      if Bytes[I + J] <> OldBytes[J] then
      begin
        Match := False;
        Break;
      end;
    if Match then
      for var J := 0 to High(NewBytes) do
        Bytes[I + J] := NewBytes[J];
  end;
  TFile.WriteAllBytes(FileName, Bytes);
end;

procedure PatchZipCentralDirectoryUncompressedSize(const FileName: string; const NewSize: Cardinal);
var
  Bytes: TBytes;
  I: Integer;
begin
  Bytes := TFile.ReadAllBytes(FileName);
  for I := 0 to Length(Bytes) - 4 do
  begin
    if (Bytes[I] = $50) and (Bytes[I + 1] = $4B) and (Bytes[I + 2] = $01) and (Bytes[I + 3] = $02) then
    begin
      PCardinal(@Bytes[I + 24])^ := NewSize;
      TFile.WriteAllBytes(FileName, Bytes);
      Exit;
    end;
  end;
  raise Exception.Create('Central directory header not found.');
end;

procedure TSecurityTests.TestExtractZipSafelyRejectsTraversalEntry;
var
  RootDir: string;
  TargetDir: string;
  ZipPath: string;
  Zip: TZipFile;
  ErrorMessage: string;
  OutsideFile: string;
begin
  RootDir := CreateTempRoot('security-extract');
  try
    TargetDir := TPath.Combine(RootDir, 'target');
    ZipPath := TPath.Combine(RootDir, 'malicious.zip');
    OutsideFile := TPath.Combine(RootDir, 'escape.txt');

    WriteZipEntry(ZipPath, '..\escape.txt', 'boom');

    Zip := TZipFile.Create;
    try
      Zip.Open(ZipPath, zmRead);
      Assert.IsFalse(ExtractZipSafely(Zip, TargetDir, ErrorMessage), 'Traversal archive should be rejected.');
      Assert.IsTrue(ErrorMessage.Contains('traversal'), ErrorMessage);
    finally
      Zip.Free;
    end;

    Assert.IsFalse(TFile.Exists(OutsideFile), 'Traversal entry must not escape the extraction root.');
    Assert.IsTrue(TDirectory.Exists(TargetDir), 'The extraction target may be created before validation fails.');
    Assert.AreEqual(0, Length(TDirectory.GetFiles(TargetDir, '*', TSearchOption.soAllDirectories)),
      'Rejected archives should not write any files.');
  finally
    if TDirectory.Exists(RootDir) then
      TDirectory.Delete(RootDir, True);
  end;
end;

procedure TSecurityTests.TestValidateProfileNameAcceptsPlainNames;
var
  NormalizedValue: string;
  ErrorMessage: string;
begin
  Assert.IsTrue(ValidateProfileName('My Sync', NormalizedValue, ErrorMessage), ErrorMessage);
  Assert.AreEqual('My Sync', NormalizedValue);
  Assert.IsTrue(ValidateProfileName('  sync-01  ', NormalizedValue, ErrorMessage), ErrorMessage);
  Assert.AreEqual('sync-01', NormalizedValue);
end;

procedure TSecurityTests.TestValidateProfileNameRejectsTraversalAndMarkup;
var
  NormalizedValue: string;
  ErrorMessage: string;
begin
  Assert.IsFalse(ValidateProfileName('..\..\evil', NormalizedValue, ErrorMessage));
  Assert.IsFalse(ValidateProfileName('..', NormalizedValue, ErrorMessage));
  Assert.IsFalse(ValidateProfileName('.', NormalizedValue, ErrorMessage));
  Assert.IsFalse(ValidateProfileName('', NormalizedValue, ErrorMessage));
  Assert.IsFalse(ValidateProfileName('a<b>profile', NormalizedValue, ErrorMessage),
    'Markup characters must be rejected so profile names cannot inject XML.');
  Assert.IsFalse(ValidateProfileName('x:y', NormalizedValue, ErrorMessage));
  Assert.IsFalse(ValidateProfileName('site/../../etc', NormalizedValue, ErrorMessage));
end;

procedure TSecurityTests.TestValidateZipArchiveStructureRejectsTraversalEntry;
var
  RootDir: string;
  ZipPath: string;
  Zip: TZipFile;
  ErrorMessage: string;
begin
  RootDir := CreateTempRoot('security-validate');
  try
    ZipPath := TPath.Combine(RootDir, 'malicious.zip');
    WriteZipEntry(ZipPath, '..\escape.txt', 'boom');

    Zip := TZipFile.Create;
    try
      Zip.Open(ZipPath, zmRead);
      Assert.IsFalse(ValidateZipArchiveStructure(Zip, ErrorMessage), 'Traversal archive should be rejected.');
      Assert.IsTrue(ErrorMessage.Contains('traversal'), ErrorMessage);
    finally
      Zip.Free;
    end;
  finally
    if TDirectory.Exists(RootDir) then
      TDirectory.Delete(RootDir, True);
  end;
end;

procedure TSecurityTests.TestValidateZipArchiveStructureRejectsDuplicateEntry;
var
  RootDir: string;
  ZipPath: string;
  Zip: TZipFile;
  ErrorMessage: string;
  FileA: string;
  FileB: string;
begin
  RootDir := CreateTempRoot('security-duplicate');
  try
    ZipPath := TPath.Combine(RootDir, 'duplicate.zip');
    FileA := TPath.Combine(RootDir, 'payload-a.txt');
    FileB := TPath.Combine(RootDir, 'payload-b.txt');
    TFile.WriteAllText(FileA, 'alpha', TEncoding.UTF8);
    TFile.WriteAllText(FileB, 'beta', TEncoding.UTF8);
    Zip := TZipFile.Create;
    try
      Zip.Open(ZipPath, zmWrite);
      Zip.Add(FileA, 'payload-a.txt');
      Zip.Add(FileB, 'payload-b.txt');
      Zip.Close;
    finally
      Zip.Free;
    end;

    PatchBytesInFile(ZipPath, 'payload-b.txt', 'payload-a.txt');

    Zip := TZipFile.Create;
    try
      Zip.Open(ZipPath, zmRead);
      Assert.IsFalse(ValidateZipArchiveStructure(Zip, ErrorMessage), 'Duplicate archive entry should be rejected.');
      Assert.IsTrue(ErrorMessage.Contains('duplicate'), ErrorMessage);
    finally
      Zip.Free;
    end;
  finally
    if TDirectory.Exists(RootDir) then
      TDirectory.Delete(RootDir, True);
  end;
end;

procedure TSecurityTests.TestValidateZipArchiveStructureRejectsOversizedEntry;
var
  RootDir: string;
  ZipPath: string;
  Zip: TZipFile;
  ErrorMessage: string;
  FileA: string;
begin
  RootDir := CreateTempRoot('security-oversized');
  try
    ZipPath := TPath.Combine(RootDir, 'oversized.zip');
    FileA := TPath.Combine(RootDir, 'payload.txt');
    TFile.WriteAllText(FileA, 'alpha', TEncoding.UTF8);
    Zip := TZipFile.Create;
    try
      Zip.Open(ZipPath, zmWrite);
      Zip.Add(FileA, 'payload.txt');
      Zip.Close;
    finally
      Zip.Free;
    end;

    PatchZipCentralDirectoryUncompressedSize(ZipPath, 1024 * 1024 * 257);

    Zip := TZipFile.Create;
    try
      Zip.Open(ZipPath, zmRead);
      Assert.IsFalse(ValidateZipArchiveStructure(Zip, ErrorMessage), 'Oversized archive entry should be rejected.');
      Assert.IsTrue(ErrorMessage.Contains('too large'), ErrorMessage);
    finally
      Zip.Free;
    end;
  finally
    if TDirectory.Exists(RootDir) then
      TDirectory.Delete(RootDir, True);
  end;
end;

{ BR02: TRecordingFreeFileSyncService }

constructor TRecordingFreeFileSyncService.Create(const Paths: TAppPaths;
  Config: TUniWampConfig);
begin
  inherited Create(Paths, Config);
  LaunchShouldSucceed := True;
  LaunchOutput := '';
  SetLength(SeenBatchFiles, 0);
end;

function TRecordingFreeFileSyncService.LaunchSync(const FreeFileSyncExe,
  BatchFilePath: string; out Output: string): Boolean;
begin
  Inc(LaunchCalls);
  LastBatchFile := BatchFilePath;
  SetLength(SeenBatchFiles, Length(SeenBatchFiles) + 1);
  SeenBatchFiles[High(SeenBatchFiles)] := BatchFilePath;
  BatchExistedAtLaunch := TFile.Exists(BatchFilePath);
  if BatchExistedAtLaunch then
    BatchContentAtLaunch := TFile.ReadAllText(BatchFilePath);
  if LaunchRaises then
    raise Exception.Create('simulated launcher exception');
  if LaunchOutput <> '' then
    Output := LaunchOutput
  else
    Output := 'recording-launcher';
  Result := LaunchShouldSucceed;
end;

{ BR02: TFreeFileSyncSafetyTests }

procedure TFreeFileSyncSafetyTests.SetUp;
begin
  FIsolation := TTestIsolation.Create('FFS');
  FConfig := TUniWampConfig.Create;
  FPaths := TAppPaths.Detect;
  FPaths.AppRoot := FIsolation.RootDir;
  FPaths.TmpDir := FIsolation.ChildDir('tmp');
  FPaths.LogsDir := FIsolation.ChildDir('logs');
  FPaths.FreeFileSyncDir := FIsolation.ChildDir('ffsbin');
  FPaths.ConfigDir := FIsolation.ChildDir('config');
  FPaths.GeneratedConfigDir := TPath.Combine(FPaths.ConfigDir, 'generated');
  FPaths.AppConfigFile := TPath.Combine(FPaths.ConfigDir, 'uniwamp.json');
  FPaths.WwwDir := TPath.Combine(FPaths.AppRoot, 'www');
  FLocalDir := FIsolation.ChildDir('local');
  FRemoteDir := FIsolation.ChildDir('remote');
  TFile.WriteAllText(TPath.Combine(FPaths.FreeFileSyncDir, 'FreeFileSync.exe'),
    'fake FreeFileSync launcher for BR02 tests', TEncoding.UTF8);
end;

procedure TFreeFileSyncSafetyTests.TearDown;
begin
  FConfig.Free;
  FConfig := nil;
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

function TFreeFileSyncSafetyTests.FfsTmpDir: string;
begin
  Result := TPath.Combine(FPaths.TmpDir, 'ffs');
end;

function TFreeFileSyncSafetyTests.NewService: TRecordingFreeFileSyncService;
begin
  Result := TRecordingFreeFileSyncService.Create(FPaths, FConfig);
end;

function TFreeFileSyncSafetyTests.NewLocalProfile(
  const ProfileName: string): TSyncProfile;
begin
  Result := Default(TSyncProfile);
  Result.Name := ProfileName;
  Result.Protocol := 'local';
  Result.Direction := 'upload';
  Result.LocalPath := FLocalDir;
  Result.RemotePath := FRemoteDir;
  Result.SyncTool := 'freefilesync';
  Result.SyncVariant := 'update';
  Result.DeleteEnabled := True;
end;

function TFreeFileSyncSafetyTests.NewJobSpec(
  const Protocol: string): TFreeFileSyncJobSpec;
begin
  Result := Default(TFreeFileSyncJobSpec);
  Result.LocalPath := FLocalDir;
  Result.RemotePath := '/public_html';
  Result.Direction := 'upload';
  Result.SyncVariant := 'update';
  Result.DeleteEnabled := True;
  Result.Credentials := Default(TSyncCredentials);
  Result.Credentials.Protocol := Protocol;
  Result.Credentials.Host := 'ftp.example.test';
  Result.Credentials.Port := 21;
  Result.Credentials.Username := 'syncuser';
  Result.Credentials.Password := CANARY_TOKEN_A;
  Result.Credentials.KeyPassphrase := CANARY_TOKEN_B;
end;

function TFreeFileSyncSafetyTests.ListJobFiles: TArray<string>;
begin
  Result := nil;
  if TDirectory.Exists(FfsTmpDir) then
    Result := TDirectory.GetFiles(FfsTmpDir, '*.ffs_*');
end;

procedure TFreeFileSyncSafetyTests.TestDryRunExecuteRejectedWithoutLaunchOrFiles;
var
  Service: TRecordingFreeFileSyncService;
  Res: TRuntimeActionResult;
begin
  FConfig.AddOrUpdateSyncProfile(NewLocalProfile('LocalDemo'));
  Service := NewService;
  try
    Res := Service.ExecuteProfileForVHost('LocalDemo', '', True);
    Assert.IsFalse(Res.Success, 'dry run must be rejected');
    Assert.IsTrue(Pos(SYNC_DRY_RUN_DISABLED_MESSAGE, Res.Message) > 0,
      'rejection must return the dry-run-disabled message');
    Assert.AreEqual(0, Service.LaunchCalls, 'rejected dry run must not launch FreeFileSync');
    Assert.AreEqual(0, Length(ListJobFiles),
      'rejected dry run must not create any job file');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestDryRunVHostSyncRejected;
var
  Service: TRecordingFreeFileSyncService;
  Res: TRuntimeActionResult;
begin
  Service := NewService;
  try
    Res := Service.ExecuteVHostSync('any-project', 'upload', True);
    Assert.IsFalse(Res.Success, 'vHost dry run must be rejected');
    Assert.IsTrue(Pos(SYNC_DRY_RUN_DISABLED_MESSAGE, Res.Message) > 0,
      'rejection must return the dry-run-disabled message');
    Assert.AreEqual(0, Service.LaunchCalls, 'rejected vHost dry run must not launch FreeFileSync');
    Assert.AreEqual(0, Length(FConfig.SyncProfiles),
      'rejected vHost dry run must not add a temporary sync profile');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestDryRunPreviewDoesNotLaunchOrCreateBatch;
var
  Service: TRecordingFreeFileSyncService;
  Res: TRuntimeActionResult;
  CommandLine: string;
  Files: TArray<string>;
  I: Integer;
begin
  FConfig.AddOrUpdateSyncProfile(NewLocalProfile('LocalDemo'));
  Service := NewService;
  try
    Res := Service.BuildCommandPreview('LocalDemo', True, CommandLine);
    Assert.IsTrue(Res.Success, 'password-free GUI preview must remain available: ' + Res.Message);
    Assert.AreEqual(0, Service.LaunchCalls, 'preview must never launch FreeFileSync');
    Files := ListJobFiles;
    for I := 0 to High(Files) do
      Assert.IsTrue(LowerCase(ExtractFileExt(Files[I])) <> '.ffs_batch',
        'preview must not create an executable batch file');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestDryRunRejectionDoesNotMutateConfig;
var
  Service: TRecordingFreeFileSyncService;
  Profile: TSyncProfile;
  Res: TRuntimeActionResult;
begin
  Profile := NewLocalProfile('LocalDemo');
  Profile.DryRunByDefault := True;
  FConfig.AddOrUpdateSyncProfile(Profile);
  Service := NewService;
  try
    Res := Service.ExecuteProfileForVHost('LocalDemo', '', True);
    Assert.IsFalse(Res.Success);
    Assert.AreEqual(1, Length(FConfig.SyncProfiles));
    Assert.AreEqual('LocalDemo', FConfig.SyncProfiles[0].Name);
    Assert.IsTrue(FConfig.SyncProfiles[0].DryRunByDefault,
      'rejected dry run must not rewrite persisted profile state');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestDryRunMessageIsExplicit;
begin
  Assert.IsTrue(Pos('Dry run is disabled', SYNC_DRY_RUN_DISABLED_MESSAGE) > 0);
  Assert.IsTrue(Pos('confirmation', SYNC_DRY_RUN_DISABLED_MESSAGE) > 0,
    'message should tell the user how a real sync can be run');
end;

procedure TFreeFileSyncSafetyTests.TestConfirmedLocalSyncLaunchesFakeExactlyOnce;
var
  Service: TRecordingFreeFileSyncService;
  Res: TRuntimeActionResult;
begin
  FConfig.AddOrUpdateSyncProfile(NewLocalProfile('LocalDemo'));
  Service := NewService;
  try
    Res := Service.ExecuteProfileForVHost('LocalDemo', '', False);
    Assert.IsTrue(Res.Success, 'confirmed local sync should succeed: ' + Res.Message);
    Assert.AreEqual(1, Service.LaunchCalls, 'confirmed local sync must invoke the launcher once');
    Assert.IsTrue(Service.BatchExistedAtLaunch, 'batch file must exist when the launcher starts');
    Assert.IsTrue(Pos('XmlType="Batch"', Service.BatchContentAtLaunch) > 0,
      'launched file must be a real FreeFileSync batch file');
    Assert.IsFalse(TFile.Exists(Service.LastBatchFile),
      'batch file must be removed after the consumer exits');
    Assert.IsTrue(Pos('ftp://', LowerCase(Service.BatchContentAtLaunch)) = 0,
      'local sync batch must not contain a remote URL');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestDryRunByDefaultProfileRequiresExplicitRealRun;
var
  Service: TRecordingFreeFileSyncService;
  Profile: TSyncProfile;
  Res: TRuntimeActionResult;
begin
  Profile := NewLocalProfile('LegacyDryRun');
  Profile.DryRunByDefault := True;
  FConfig.AddOrUpdateSyncProfile(Profile);
  Service := NewService;
  try
    Res := Service.ExecuteProfileForVHost('LegacyDryRun', '', True);
    Assert.IsFalse(Res.Success, 'dry run must stay rejected even for DryRunByDefault profiles');
    Assert.AreEqual(0, Service.LaunchCalls);

    Res := Service.ExecuteProfileForVHost('LegacyDryRun', '', False);
    Assert.IsTrue(Res.Success, 'explicit real run should work: ' + Res.Message);
    Assert.AreEqual(1, Service.LaunchCalls,
      'real run must only happen after the explicit non-dry-run call');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestSavePreservesDryRunByDefaultTrue;
var
  Profile: TSyncProfile;
  Loaded: TUniWampConfig;
  Profiles: TArray<TSyncProfile>;
begin
  FConfig.SetDefaults(FPaths);
  Profile := NewLocalProfile('SavedProfile');
  Profile.DryRunByDefault := True;
  FConfig.AddOrUpdateSyncProfile(Profile);
  FConfig.Save(FPaths);
  Assert.IsTrue(TFile.Exists(FPaths.AppConfigFile), 'config file should be written');

  Loaded := TUniWampConfig.Create;
  try
    Loaded.LoadOrCreate(FPaths);
    Profiles := Loaded.SyncProfiles;
    Assert.AreEqual(1, Length(Profiles));
    Assert.AreEqual('SavedProfile', Profiles[0].Name);
    Assert.IsTrue(Profiles[0].DryRunByDefault,
      'saving must not silently normalize DryRunByDefault from True to False');
  finally
    Loaded.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestFtpsGuiSerializationRejected;
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  OutputFile: string;
  Raised: Boolean;
begin
  Spec := NewJobSpec('ftps');
  OutDir := FIsolation.ChildDir('out');
  OutputFile := TPath.Combine(OutDir, 'ftps.ffs_gui');
  Raised := False;
  try
    TFreeFileSyncBatchWriter.WriteGuiFile(Spec, OutputFile);
  except
    on E: EFreeFileSyncTransportError do
      Raised := Pos('FTPS', E.Message) > 0;
  end;
  Assert.IsTrue(Raised, 'FTPS GUI serialization must raise an explicit unsupported-transport error');
  Assert.IsFalse(TFile.Exists(OutputFile), 'rejected FTPS profile must not produce a GUI file');
end;

procedure TFreeFileSyncSafetyTests.TestFtpsBatchSerializationRejected;
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  OutputFile: string;
  Raised: Boolean;
begin
  Spec := NewJobSpec('ftps');
  OutDir := FIsolation.ChildDir('out');
  OutputFile := TPath.Combine(OutDir, 'ftps.ffs_batch');
  Raised := False;
  try
    TFreeFileSyncBatchWriter.WriteBatchFile(Spec, OutputFile);
  except
    on E: EFreeFileSyncTransportError do
      Raised := Pos('FTPS', E.Message) > 0;
  end;
  Assert.IsTrue(Raised, 'FTPS batch serialization must raise an explicit unsupported-transport error');
  Assert.IsFalse(TFile.Exists(OutputFile), 'rejected FTPS profile must not produce a batch file');
end;

procedure TFreeFileSyncSafetyTests.TestFtpsProfileRoundTripUnchanged;
var
  Profile: TSyncProfile;
  Loaded: TUniWampConfig;
  Profiles: TArray<TSyncProfile>;
begin
  FConfig.SetDefaults(FPaths);
  Profile := NewLocalProfile('FtpsProfile');
  Profile.Protocol := 'ftps';
  Profile.Host := 'secure.example.test';
  Profile.Username := 'secureuser';
  Profile.RemotePath := '/htdocs';
  Profile.ConnectionProfileName := '';
  FConfig.AddOrUpdateSyncProfile(Profile);
  FConfig.Save(FPaths);

  Loaded := TUniWampConfig.Create;
  try
    Loaded.LoadOrCreate(FPaths);
    Profiles := Loaded.SyncProfiles;
    Assert.AreEqual(1, Length(Profiles));
    Assert.AreEqual('ftps', LowerCase(Profiles[0].Protocol),
      'persisted FTPS profile must stay FTPS and never be rewritten as FTP');
  finally
    Loaded.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestFtpsErrorIsExplicitAndNoFallbackArtifact;
var
  Service: TRecordingFreeFileSyncService;
  Profile: TSyncProfile;
  Res: TRuntimeActionResult;
begin
  Profile := NewLocalProfile('FtpsRun');
  Profile.Protocol := 'ftps';
  Profile.Host := 'secure.example.test';
  Profile.Username := 'secureuser';
  Profile.RemotePath := '/htdocs';
  FConfig.AddOrUpdateSyncProfile(Profile);
  Service := NewService;
  try
    Res := Service.ExecuteProfileForVHost('FtpsRun', '', False);
    Assert.IsFalse(Res.Success, 'FTPS sync must be rejected');
    Assert.IsTrue(Pos('FTPS', Res.Message) > 0, 'error must name the unsupported transport: ' + Res.Message);
    Assert.IsTrue(Pos('downgrade', LowerCase(Res.Message)) > 0,
      'error should state that no FTPS-to-FTP downgrade occurs');
    Assert.AreEqual(0, Service.LaunchCalls, 'rejected FTPS sync must not launch FreeFileSync');
    Assert.AreEqual(0, Length(ListJobFiles), 'rejected FTPS sync must not leave job files');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestUnknownProtocolRejected;
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  OutputFile: string;
  Raised: Boolean;
begin
  Spec := NewJobSpec('gopher');
  OutDir := FIsolation.ChildDir('out');
  OutputFile := TPath.Combine(OutDir, 'unknown.ffs_batch');
  Raised := False;
  try
    TFreeFileSyncBatchWriter.WriteBatchFile(Spec, OutputFile);
  except
    on E: EFreeFileSyncTransportError do
      Raised := Pos('Unsupported sync transport', E.Message) > 0;
  end;
  Assert.IsTrue(Raised, 'unknown protocol must be rejected explicitly');
  Assert.IsFalse(TFile.Exists(OutputFile));
end;

procedure TFreeFileSyncSafetyTests.TestExplicitFtpSelectionRetainedWithoutCredentials;
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  OutputFile: string;
  Content: string;
begin
  Spec := NewJobSpec('ftp');
  OutDir := FIsolation.ChildDir('out');
  OutputFile := TPath.Combine(OutDir, 'ftp.ffs_gui');
  TFreeFileSyncBatchWriter.WriteGuiFile(Spec, OutputFile);
  Content := TFile.ReadAllText(OutputFile);
  Assert.IsTrue(Pos('ftp://syncuser@ftp.example.test:21/public_html', Content) > 0,
    'explicit FTP selection must produce an FTP URL');
  Assert.IsFalse(Pos(CANARY_TOKEN_A, Content) > 0, 'password must not appear in generated XML');
  Assert.IsFalse(Pos('pass64', LowerCase(Content)) > 0, 'pass64 must not appear in generated XML');
end;

procedure TFreeFileSyncSafetyTests.TestSftpRejectedWithHostKeyExplanation;
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  OutputFile: string;
  Raised: Boolean;
begin
  Spec := NewJobSpec('sftp');
  Spec.Credentials.Port := 22;
  Spec.Credentials.SshHostKeyFingerprint := 'ssh-ed25519 256 aa:bb';
  Spec.Credentials.PrivateKeyFile := 'C:\keys\id_ed25519';
  OutDir := FIsolation.ChildDir('out');
  OutputFile := TPath.Combine(OutDir, 'sftp.ffs_batch');
  Raised := False;
  try
    TFreeFileSyncBatchWriter.WriteBatchFile(Spec, OutputFile);
  except
    on E: EFreeFileSyncTransportError do
      Raised := (Pos('SFTP', E.Message) > 0) and (Pos('host-key', LowerCase(E.Message)) > 0);
  end;
  Assert.IsTrue(Raised, 'SFTP must be rejected explicitly instead of silently dropping verification settings');
  Assert.IsFalse(TFile.Exists(OutputFile));
end;

procedure TFreeFileSyncSafetyTests.TestEmptyFtpHostRejected;
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  OutputFile: string;
  Raised: Boolean;
begin
  Spec := NewJobSpec('ftp');
  Spec.Credentials.Host := '';
  OutDir := FIsolation.ChildDir('out');
  OutputFile := TPath.Combine(OutDir, 'nohost.ffs_gui');
  Raised := False;
  try
    TFreeFileSyncBatchWriter.WriteGuiFile(Spec, OutputFile);
  except
    on E: EFreeFileSyncTransportError do
      Raised := Pos('host is empty', LowerCase(E.Message)) > 0;
  end;
  Assert.IsTrue(Raised, 'empty FTP host must be rejected');
  Assert.IsFalse(TFile.Exists(OutputFile));
end;

procedure TFreeFileSyncSafetyTests.TestFtpUrlEncodingForUserAndPath;
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  OutputFile: string;
  Content: string;
begin
  Spec := NewJobSpec('ftp');
  Spec.Credentials.Username := 'user name@x';
  Spec.Credentials.Host := 'ftp.example.test';
  Spec.Credentials.Port := 21;
  Spec.RemotePath := '/my path/100% done/caf'#233;
  OutDir := FIsolation.ChildDir('out');
  OutputFile := TPath.Combine(OutDir, 'encoded.ffs_gui');
  TFreeFileSyncBatchWriter.WriteGuiFile(Spec, OutputFile);
  Content := TFile.ReadAllText(OutputFile);
  Assert.IsTrue(Pos('ftp://user%20name%40x@ftp.example.test:21/my%20path/100%25%20done/caf%C3%A9', Content) > 0,
    'FTP URL must percent-encode username and path (spaces, percent, non-ASCII)');
end;

procedure TFreeFileSyncSafetyTests.TestGeneratedFilesContainNoCredentialCanary;
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  GuiFile: string;
  BatchFile: string;
  GuiContent: string;
  BatchContent: string;
begin
  Spec := NewJobSpec('ftp');
  Spec.Excludes := TArray<string>.Create('*.log');
  OutDir := FIsolation.ChildDir('out');
  GuiFile := TPath.Combine(OutDir, 'canary.ffs_gui');
  BatchFile := TPath.Combine(OutDir, 'canary.ffs_batch');
  TFreeFileSyncBatchWriter.WriteGuiFile(Spec, GuiFile);
  TFreeFileSyncBatchWriter.WriteBatchFile(Spec, BatchFile);
  GuiContent := TFile.ReadAllText(GuiFile);
  BatchContent := TFile.ReadAllText(BatchFile);
  Assert.IsFalse(Pos(CANARY_TOKEN_A, GuiContent) > 0, 'GUI file must not contain the password canary');
  Assert.IsFalse(Pos(CANARY_TOKEN_A, BatchContent) > 0, 'batch file must not contain the password canary');
  Assert.IsFalse(Pos(CANARY_TOKEN_B, GuiContent) > 0, 'GUI file must not contain the key passphrase canary');
  Assert.IsFalse(Pos(CANARY_TOKEN_B, BatchContent) > 0, 'batch file must not contain the key passphrase canary');
  Assert.IsFalse(Pos('pass64', LowerCase(GuiContent)) > 0);
  Assert.IsFalse(Pos('pass64', LowerCase(BatchContent)) > 0);
end;

procedure TFreeFileSyncSafetyTests.TestExceptionMessagesContainNoCredentialCanary;
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  OutputFile: string;
  Msg: string;
  Raised: Boolean;
begin
  Spec := NewJobSpec('ftps');
  Spec.Credentials.Username := CANARY_TOKEN_A;
  Spec.Credentials.Host := 'secure.example.test';
  OutDir := FIsolation.ChildDir('out');
  OutputFile := TPath.Combine(OutDir, 'canary.ffs_batch');
  Raised := False;
  Msg := '';
  try
    TFreeFileSyncBatchWriter.WriteBatchFile(Spec, OutputFile);
  except
    on E: EFreeFileSyncTransportError do
    begin
      Raised := True;
      Msg := E.Message;
    end;
  end;
  Assert.IsTrue(Raised);
  Assert.IsFalse(Pos(CANARY_TOKEN_A, Msg) > 0, 'exception message must not echo credentials');
  Assert.IsFalse(Pos(CANARY_TOKEN_B, Msg) > 0, 'exception message must not echo key passphrases');
end;

procedure TFreeFileSyncSafetyTests.TestExclusiveCreationRefusesOverwrite;
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  OutputFile: string;
  Before: string;
  After: string;
  Raised: Boolean;
begin
  Spec := NewJobSpec('ftp');
  OutDir := FIsolation.ChildDir('out');
  OutputFile := TPath.Combine(OutDir, 'existing.ffs_batch');
  Before := 'preexisting content';
  TFile.WriteAllText(OutputFile, Before, TEncoding.UTF8);
  Raised := False;
  try
    TFreeFileSyncBatchWriter.WriteBatchFile(Spec, OutputFile);
  except
    on E: Exception do
      Raised := True;
  end;
  Assert.IsTrue(Raised, 'existing execution file must never be overwritten');
  After := TFile.ReadAllText(OutputFile);
  Assert.AreEqual(Before, After, 'existing file content must stay untouched');
end;

procedure TFreeFileSyncSafetyTests.TestLegacyArtifactCountAndWarning;
var
  LegacyFile: string;
  CurrentFile: string;
  Service: TRecordingFreeFileSyncService;
  Profile: TSyncProfile;
  Res: TRuntimeActionResult;
  CommandLine: string;
begin
  TDirectory.CreateDirectory(FfsTmpDir);
  LegacyFile := TPath.Combine(FfsTmpDir, 'oldprofile.ffs_batch');
  TFile.WriteAllText(LegacyFile, 'legacy ' + CANARY_TOKEN_A, TEncoding.UTF8);
  CurrentFile := TPath.Combine(FfsTmpDir, 'run-demo-' + TGuid.NewGuid.ToString + '.ffs_batch');
  TFile.WriteAllText(CurrentFile, 'current', TEncoding.UTF8);

  Assert.AreEqual(1, TFreeFileSyncBatchWriter.CountLegacyCredentialJobFiles(FfsTmpDir),
    'only pre-BR02 files must count as legacy artifacts');

  Profile := NewLocalProfile('LegacyWarn');
  FConfig.AddOrUpdateSyncProfile(Profile);
  Service := NewService;
  try
    Res := Service.BuildCommandPreview('LegacyWarn', False, CommandLine);
    Assert.IsTrue(Res.Success, Res.Message);
    Assert.IsTrue(Pos('legacy FreeFileSync job file', Res.Message) > 0,
      'service must surface a safe warning: ' + Res.Message);
    Assert.IsFalse(Pos(CANARY_TOKEN_A, Res.Message) > 0,
      'warning must never echo legacy file contents');
    Assert.IsTrue(TFile.Exists(LegacyFile), 'legacy artifact must not be silently deleted');
    Assert.AreEqual('legacy ' + CANARY_TOKEN_A, TFile.ReadAllText(LegacyFile),
      'legacy artifact must not be modified');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestCleanupRemovesOnlyOwnBatchFile;
var
  Service: TRecordingFreeFileSyncService;
  Profile: TSyncProfile;
  Res: TRuntimeActionResult;
  OtherFile: string;
begin
  TDirectory.CreateDirectory(FfsTmpDir);
  OtherFile := TPath.Combine(FfsTmpDir, 'run-other-' + TGuid.NewGuid.ToString + '.ffs_batch');
  TFile.WriteAllText(OtherFile, 'other execution', TEncoding.UTF8);

  Profile := NewLocalProfile('CleanupDemo');
  FConfig.AddOrUpdateSyncProfile(Profile);
  Service := NewService;
  try
    Res := Service.ExecuteProfileForVHost('CleanupDemo', '', False);
    Assert.IsTrue(Res.Success, Res.Message);
    Assert.AreEqual(1, Service.LaunchCalls);
    Assert.IsFalse(TFile.Exists(Service.LastBatchFile), 'own batch file must be cleaned up');
    Assert.IsTrue(TFile.Exists(OtherFile), 'another execution file must not be deleted');
    Assert.AreEqual('other execution', TFile.ReadAllText(OtherFile));
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestLaunchFailureStillCleansUpBatchFile;
var
  Service: TRecordingFreeFileSyncService;
  Profile: TSyncProfile;
  Res: TRuntimeActionResult;
begin
  Profile := NewLocalProfile('FailDemo');
  FConfig.AddOrUpdateSyncProfile(Profile);
  Service := NewService;
  try
    Service.LaunchShouldSucceed := False;
    Res := Service.ExecuteProfileForVHost('FailDemo', '', False);
    Assert.IsFalse(Res.Success, 'failed launch must be reported as failure');
    Assert.AreEqual(1, Service.LaunchCalls);
    Assert.IsFalse(TFile.Exists(Service.LastBatchFile),
      'batch file must be removed even when the consumer fails');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestXmlEscapingAndNoDoubleEscaping;
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  OutputFile: string;
  Content: string;
begin
  Spec := NewJobSpec('local');
  Spec.LocalPath := 'C:\Projects\Br02 & O''Brien\site';
  Spec.RemotePath := 'D:\Backups & More\site';
  Spec.Excludes := TArray<string>.Create('*.log', 'cache & tmp/<raw>', #$0917#$0941#$091C#$0930#$093E#$0924#$0940, #$0939#$093F#$0928#$094D#$0926#$0940);
  OutDir := FIsolation.ChildDir('out');
  OutputFile := TPath.Combine(OutDir, 'escape.ffs_gui');
  TFreeFileSyncBatchWriter.WriteGuiFile(Spec, OutputFile);
  Content := TFile.ReadAllText(OutputFile);
  Assert.IsTrue(Pos('C:\Projects\Br02 &amp; O&apos;Brien\site', Content) > 0,
    'ampersand and apostrophe must be XML-escaped');
  Assert.IsTrue(Pos('D:\Backups &amp; More\site', Content) > 0,
    'remote path ampersand must be XML-escaped');
  Assert.IsTrue(Pos('cache &amp; tmp\&lt;raw&gt;', Content) > 0,
    'exclude patterns must be XML-escaped with normalized separators');
  Assert.IsTrue(Pos(#$0917#$0941#$091C#$0930#$093E#$0924#$0940, Content) > 0,
    'Gujarati text must round-trip through XML');
  Assert.IsTrue(Pos(#$0939#$093F#$0928#$094D#$0926#$0940, Content) > 0,
    'Hindi text must round-trip through XML');
  Assert.IsFalse(Pos('&amp;amp;', Content) > 0, 'ampersands must not be double-escaped');
  Assert.IsFalse(Pos('&amp;lt;', Content) > 0, 'angle brackets must not be double-escaped');
end;

procedure TFreeFileSyncSafetyTests.TestTwoWayAndMirrorPolicyInGuiAndBatch;
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  GuiFile: string;
  BatchFile: string;
  GuiContent: string;
  BatchContent: string;
begin
  OutDir := FIsolation.ChildDir('out');
  Spec := NewJobSpec('local');
  Spec.SyncVariant := 'twoway';
  Spec.DeleteEnabled := True;
  GuiFile := TPath.Combine(OutDir, 'twoway.ffs_gui');
  BatchFile := TPath.Combine(OutDir, 'twoway.ffs_batch');
  TFreeFileSyncBatchWriter.WriteGuiFile(Spec, GuiFile);
  TFreeFileSyncBatchWriter.WriteBatchFile(Spec, BatchFile);
  GuiContent := TFile.ReadAllText(GuiFile);
  BatchContent := TFile.ReadAllText(BatchFile);
  Assert.IsTrue(Pos('<Right Create="left" Update="left" Delete="left"/>', GuiContent) > 0,
    'two-way GUI preview must keep two-way policy');
  Assert.IsTrue(Pos('<Right Create="left" Update="left" Delete="left"/>', BatchContent) > 0,
    'two-way batch must keep two-way policy');

  Spec.SyncVariant := 'mirror';
  GuiFile := TPath.Combine(OutDir, 'mirror.ffs_gui');
  BatchFile := TPath.Combine(OutDir, 'mirror.ffs_batch');
  TFreeFileSyncBatchWriter.WriteGuiFile(Spec, GuiFile);
  TFreeFileSyncBatchWriter.WriteBatchFile(Spec, BatchFile);
  GuiContent := TFile.ReadAllText(GuiFile);
  BatchContent := TFile.ReadAllText(BatchFile);
  Assert.IsTrue(Pos('<Right Create="none" Update="none" Delete="none"/>', GuiContent) > 0,
    'mirror policy must not delete on the right side');
  Assert.IsTrue(Pos('<Right Create="none" Update="none" Delete="none"/>', BatchContent) > 0,
    'mirror batch must not delete on the right side');
end;

procedure TFreeFileSyncSafetyTests.TestUnsupportedDirectionRejected;
var
  Service: TRecordingFreeFileSyncService;
  Profile: TSyncProfile;
  Res: TRuntimeActionResult;
begin
  Profile := NewLocalProfile('BadDirection');
  Profile.Direction := 'sideways';
  FConfig.AddOrUpdateSyncProfile(Profile);
  Service := NewService;
  try
    Res := Service.ExecuteProfileForVHost('BadDirection', '', False);
    Assert.IsFalse(Res.Success, 'malformed direction must be rejected');
    Assert.IsTrue(Pos('Unsupported sync direction', Res.Message) > 0, Res.Message);
    Assert.AreEqual(0, Service.LaunchCalls);
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestUniqueExecutionPathsAndTimeoutCleanup;
var
  Service: TRecordingFreeFileSyncService;
  Profile: TSyncProfile;
  Res: TRuntimeActionResult;
begin
  Profile := NewLocalProfile('UniqueDemo');
  FConfig.AddOrUpdateSyncProfile(Profile);
  Service := NewService;
  try
    Res := Service.ExecuteProfileForVHost('UniqueDemo', '', False);
    Assert.IsTrue(Res.Success, Res.Message);
    Res := Service.ExecuteProfileForVHost('UniqueDemo', '', False);
    Assert.IsTrue(Res.Success, Res.Message);
    Assert.AreEqual(2, Service.LaunchCalls);
    Assert.AreEqual(2, Length(Service.SeenBatchFiles));
    Assert.IsTrue(Service.SeenBatchFiles[0] <> Service.SeenBatchFiles[1],
      'each execution must use a unique batch path');
    Assert.IsFalse(Pos(CANARY_TOKEN_A, Service.SeenBatchFiles[0]) > 0,
      'process argument must not contain credentials');
    Assert.AreEqual(0, Length(ListJobFiles), 'job files must be removed after success');

    Service.LaunchShouldSucceed := False;
    Service.LaunchOutput := 'Timed out after 30000 ms waiting for FreeFileSync';
    Service.LaunchCalls := 0;
    Res := Service.ExecuteProfileForVHost('UniqueDemo', '', False);
    Assert.IsFalse(Res.Success, 'timeout must be reported as failure');
    Assert.IsTrue(Pos('timed out', LowerCase(Res.Message)) > 0, Res.Message);
    Assert.AreEqual(1, Service.LaunchCalls);
    Assert.AreEqual(0, Length(ListJobFiles), 'job file must be removed after timeout');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestFtpHostAndPortValidationRejectsInjectedValues;
const
  BadHosts: array[0..4] of string = (
    'evil.test/path', 'evil.test?x=1', 'user@evil.test', 'evil test', 'evil.test#frag');
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  OutputFile: string;
  Content: string;
  Msg: string;
  Raised: Boolean;
  I: Integer;
begin
  OutDir := FIsolation.ChildDir('out');
  for I := 0 to High(BadHosts) do
  begin
    Spec := NewJobSpec('ftp');
    Spec.Credentials.Host := BadHosts[I];
    OutputFile := TPath.Combine(OutDir, 'badhost-' + IntToStr(I) + '.ffs_gui');
    Raised := False;
    Msg := '';
    try
      TFreeFileSyncBatchWriter.WriteGuiFile(Spec, OutputFile);
    except
      on E: EFreeFileSyncTransportError do
      begin
        Raised := True;
        Msg := E.Message;
      end;
    end;
    Assert.IsTrue(Raised, 'host must be rejected: ' + BadHosts[I]);
    Assert.IsFalse(TFile.Exists(OutputFile), 'rejected host must not produce a GUI file');
    Assert.IsFalse(Pos(CANARY_TOKEN_A, Msg) > 0, 'host rejection must not echo credentials');
  end;

  for I := 0 to 1 do
  begin
    Spec := NewJobSpec('ftp');
    if I = 0 then
      Spec.Credentials.Port := -1
    else
      Spec.Credentials.Port := 70000;
    OutputFile := TPath.Combine(OutDir, 'badport-' + IntToStr(I) + '.ffs_batch');
    Raised := False;
    try
      TFreeFileSyncBatchWriter.WriteBatchFile(Spec, OutputFile);
    except
      on E: EFreeFileSyncTransportError do
        Raised := True;
    end;
    Assert.IsTrue(Raised, 'port outside 0-65535 must be rejected');
    Assert.IsFalse(TFile.Exists(OutputFile), 'rejected port must not produce a batch file');
  end;

  Spec := NewJobSpec('ftp');
  Spec.Credentials.Port := 0;
  OutputFile := TPath.Combine(OutDir, 'defaultport.ffs_gui');
  TFreeFileSyncBatchWriter.WriteGuiFile(Spec, OutputFile);
  Content := TFile.ReadAllText(OutputFile);
  Assert.IsTrue(Pos('ftp://syncuser@ftp.example.test/public_html', Content) > 0,
    'port 0 must produce the default-port FTP URL');
end;

procedure TFreeFileSyncSafetyTests.TestLegacyGuidSuffixDetectionRequiresHexGuid;
const
  GuidText = '21EC2020-3AEA-1069-A2DD-08002B30309D';
begin
  TDirectory.CreateDirectory(FfsTmpDir);
  TFile.WriteAllText(TPath.Combine(FfsTmpDir, 'oldprofile.ffs_gui'), 'legacy');
  TFile.WriteAllText(TPath.Combine(FfsTmpDir, 'run-demo-' + GuidText + '.ffs_gui'), 'current');
  TFile.WriteAllText(TPath.Combine(FfsTmpDir, 'run-demo-{' + GuidText + '}.ffs_batch'), 'current');
  TFile.WriteAllText(TPath.Combine(FfsTmpDir, 'preview-demo-' + GuidText + '.ffs_gui'), 'current');
  TFile.WriteAllText(TPath.Combine(FfsTmpDir,
    'run-demo-zzzzzzzz-zzzz-zzzz-zzzz-zzzzzzzzzzzz.ffs_batch'), 'legacy');
  TFile.WriteAllText(TPath.Combine(FfsTmpDir, 'run-demo-' + GuidText + '}.ffs_batch'), 'legacy');
  TFile.WriteAllText(TPath.Combine(FfsTmpDir, 'run-demo-' + GuidText + '-extra.ffs_batch'), 'legacy');
  TFile.WriteAllText(TPath.Combine(FfsTmpDir, 'notes.txt'), 'ignored');
  Assert.AreEqual(4, TFreeFileSyncBatchWriter.CountLegacyCredentialJobFiles(FfsTmpDir),
    'only non-GUID .ffs_* basenames may be classified as legacy');
end;

procedure TFreeFileSyncSafetyTests.TestProfileNameCannotEscapeJobDirectory;
const
  EvilName = '..\..\escape\evil';
var
  Service: TRecordingFreeFileSyncService;
  Profile: TSyncProfile;
  Res: TRuntimeActionResult;
  CommandLine: string;
  BatchFile: string;
  Files: TArray<string>;
begin
  Profile := NewLocalProfile(EvilName);
  FConfig.AddOrUpdateSyncProfile(Profile);
  Service := NewService;
  try
    Res := Service.ExecuteProfileForVHost(EvilName, '', False);
    Assert.IsTrue(Res.Success, Res.Message);
    BatchFile := Service.LastBatchFile;
    Assert.IsTrue(Service.BatchExistedAtLaunch, 'batch file must exist at launch');
    Assert.AreEqual(ExcludeTrailingPathDelimiter(FfsTmpDir),
      ExcludeTrailingPathDelimiter(ExtractFileDir(BatchFile)),
      'batch file must stay inside tmp\ffs: ' + BatchFile);
    Assert.IsFalse(Pos('\', ExtractFileName(BatchFile)) > 0, 'batch file name must not contain separators');
    Assert.IsFalse(Pos('/', ExtractFileName(BatchFile)) > 0, 'batch file name must not contain separators');
    Assert.IsFalse(TFile.Exists(BatchFile), 'own batch file must be removed after launch');
    Assert.AreEqual(0,
      Length(TDirectory.GetFiles(FPaths.TmpDir, '*.ffs_*', TSearchOption.soTopDirectoryOnly)),
      'no job file may be written directly into the tmp root');
    Res := Service.BuildCommandPreview(EvilName, False, CommandLine);
    Assert.IsTrue(Res.Success, Res.Message);
    Files := ListJobFiles;
    Assert.AreEqual(1, Length(Files), 'preview file must be created inside tmp\ffs');
    Assert.AreEqual(ExcludeTrailingPathDelimiter(FfsTmpDir),
      ExcludeTrailingPathDelimiter(ExtractFileDir(Files[0])), Files[0]);
    Assert.IsFalse(Pos('\', ExtractFileName(Files[0])) > 0, 'preview file name must not contain separators');
    Assert.IsFalse(Pos('/', ExtractFileName(Files[0])) > 0, 'preview file name must not contain separators');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestVHostSyncPreservesUserProfiles;
const
  ServerName = 'br02-vhost.test';
  ReservedProfileName = '__vhost_sync_br02-vhost.test';
var
  Service: TRecordingFreeFileSyncService;
  Entry: TVHostEntry;
  UserProfile: TSyncProfile;
  Res: TRuntimeActionResult;
  I: Integer;
  Found: Boolean;
begin
  Entry := Default(TVHostEntry);
  Entry.ServerName := ServerName;
  Entry.DocumentRoot := FLocalDir;
  Entry.SyncProtocol := 'local';
  Entry.SyncHost := 'local';
  Entry.SyncPort := 0;
  Entry.SyncRemotePath := FRemoteDir;
  Entry.SyncVariant := 'update';
  Entry.SyncDeleteEnabled := True;
  FConfig.AddOrUpdateVHost(Entry);

  UserProfile := NewLocalProfile(ReservedProfileName);
  UserProfile.Direction := 'download';
  UserProfile.RemotePath := '/keep-this-remote';
  UserProfile.LocalPath := FRemoteDir;
  FConfig.AddOrUpdateSyncProfile(UserProfile);

  Service := NewService;
  try
    Res := Service.ExecuteVHostSync(ServerName, 'upload', False);
    Assert.IsTrue(Res.Success, Res.Message);
    Assert.AreEqual(1, Service.LaunchCalls, 'confirmed vHost sync must launch the fake launcher once');
    Assert.IsTrue(Service.BatchExistedAtLaunch, 'vHost job file must exist at launch');
    Assert.IsFalse(TFile.Exists(Service.LastBatchFile), 'vHost job file must be removed after launch');
    Assert.AreEqual(1, Length(FConfig.SyncProfiles), 'vHost sync must not add or remove sync profiles');
    Found := False;
    for I := 0 to High(FConfig.SyncProfiles) do
      if SameText(FConfig.SyncProfiles[I].Name, ReservedProfileName) then
      begin
        Found := True;
        Assert.AreEqual('download', FConfig.SyncProfiles[I].Direction,
          'pre-existing profile must not be overwritten by vHost sync');
        Assert.AreEqual('/keep-this-remote', FConfig.SyncProfiles[I].RemotePath,
          'pre-existing profile must be preserved');
      end;
    Assert.IsTrue(Found, 'pre-existing user profile must survive vHost sync');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestCancelledConfirmationSequenceLeavesNoExecutableJobOrHistory;
var
  Service: TRecordingFreeFileSyncService;
  Res: TRuntimeActionResult;
  CommandLine: string;
  PreviewFiles: TArray<string>;
begin
  FConfig.AddOrUpdateSyncProfile(NewLocalProfile('CancelDemo'));
  Service := NewService;
  try
    // Mirrors TMainForm.ExecuteSyncProfile: a credential-free GUI preview is generated,
    // the user then cancels the confirmation dialog and no execution call is made.
    Res := Service.BuildCommandPreviewForVHost('CancelDemo', '', False, CommandLine);
    Assert.IsTrue(Res.Success, Res.Message);
    Assert.AreEqual(0, Service.LaunchCalls, 'cancelled confirmation must not launch FreeFileSync');
    Assert.AreEqual(0, Length(TDirectory.GetFiles(FfsTmpDir, '*.ffs_batch')),
      'cancelled confirmation must not create an executable job');
    Assert.IsFalse(TFile.Exists(TPath.Combine(FPaths.LogsDir, 'sync-history.log')),
      'cancelled confirmation must not record a history entry');
    PreviewFiles := TDirectory.GetFiles(FfsTmpDir, '*.ffs_gui');
    Assert.AreEqual(1, Length(PreviewFiles), 'only the credential-free GUI preview may exist');
    Assert.IsFalse(Pos(CANARY_TOKEN_A, Res.Message) > 0, 'preview message must not echo credentials');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestResultMessagesAndArtifactsContainNoCanaryRawOrBase64;
var
  Service: TRecordingFreeFileSyncService;
  Profile: TSyncProfile;
  Spec: TFreeFileSyncJobSpec;
  Res: TRuntimeActionResult;
  OutDir: string;
  GuiFile: string;
  BatchFile: string;
  Contents: TArray<string>;
  Files: TArray<string>;
  EncodedA: string;
  EncodedB: string;
  I: Integer;
  FileName: string;
begin
  EncodedA := TNetEncoding.Base64.Encode(CANARY_TOKEN_A);
  EncodedB := TNetEncoding.Base64.Encode(CANARY_TOKEN_B);
  OutDir := FIsolation.ChildDir('out');

  Spec := NewJobSpec('ftp');
  GuiFile := TPath.Combine(OutDir, 'history-gui.ffs_gui');
  BatchFile := TPath.Combine(OutDir, 'history-batch.ffs_batch');
  TFreeFileSyncBatchWriter.WriteGuiFile(Spec, GuiFile);
  TFreeFileSyncBatchWriter.WriteBatchFile(Spec, BatchFile);
  Contents := TArray<string>.Create(TFile.ReadAllText(GuiFile), TFile.ReadAllText(BatchFile));
  for I := 0 to High(Contents) do
  begin
    Assert.IsFalse(Pos(CANARY_TOKEN_A, Contents[I]) > 0, 'raw password canary must not appear');
    Assert.IsFalse(Pos(CANARY_TOKEN_B, Contents[I]) > 0, 'raw passphrase canary must not appear');
    Assert.IsFalse(Pos(EncodedA, Contents[I]) > 0, 'base64 password canary must not appear');
    Assert.IsFalse(Pos(EncodedB, Contents[I]) > 0, 'base64 passphrase canary must not appear');
    Assert.IsFalse(Pos('pass64', LowerCase(Contents[I])) > 0, 'pass64 must not appear');
  end;

  Profile := NewLocalProfile('HistoryDemo');
  FConfig.AddOrUpdateSyncProfile(Profile);
  Service := NewService;
  try
    Res := Service.ExecuteProfileForVHost('HistoryDemo', '', False);
    Assert.IsTrue(Res.Success, Res.Message);
    Assert.IsFalse(Pos(CANARY_TOKEN_A, Res.Message) > 0);
    Assert.IsFalse(Pos(CANARY_TOKEN_B, Res.Message) > 0);

    Service.LaunchShouldSucceed := False;
    Res := Service.ExecuteProfileForVHost('HistoryDemo', '', False);
    Assert.IsFalse(Res.Success);
    Assert.IsFalse(Pos(CANARY_TOKEN_A, Res.Message) > 0);
    Assert.IsFalse(Pos(EncodedA, Res.Message) > 0);

    Service.LaunchOutput := 'Timed out after 30000 ms waiting for FreeFileSync';
    Res := Service.ExecuteProfileForVHost('HistoryDemo', '', False);
    Assert.IsFalse(Res.Success);
    Assert.IsFalse(Pos(CANARY_TOKEN_B, Res.Message) > 0);
    Assert.IsFalse(Pos(EncodedB, Res.Message) > 0);

    Service.LaunchOutput := '';
    Service.LaunchRaises := True;
    Res := Service.ExecuteProfileForVHost('HistoryDemo', '', False);
    Assert.IsFalse(Res.Success);
    Assert.IsFalse(Pos(CANARY_TOKEN_A, Res.Message) > 0);
    Assert.IsFalse(Pos(EncodedA, Res.Message) > 0);
  finally
    Service.Free;
  end;

  Files := TDirectory.GetFiles(FIsolation.RootDir, '*', TSearchOption.soAllDirectories);
  for FileName in Files do
  begin
    if ExtractFileExt(FileName) = '.exe' then
      Continue;
    Contents := TArray<string>.Create(TFile.ReadAllText(FileName));
    Assert.IsFalse(Pos(CANARY_TOKEN_A, Contents[0]) > 0, 'canary leaked into ' + FileName);
    Assert.IsFalse(Pos(CANARY_TOKEN_B, Contents[0]) > 0, 'canary leaked into ' + FileName);
    Assert.IsFalse(Pos(EncodedA, Contents[0]) > 0, 'base64 canary leaked into ' + FileName);
    Assert.IsFalse(Pos(EncodedB, Contents[0]) > 0, 'base64 canary leaked into ' + FileName);
  end;
end;

procedure TFreeFileSyncSafetyTests.TestOverlappingJobsUseIndependentFilesAndCleanup;
var
  OuterService: TNestedLaunchService;
  InnerService: TRecordingFreeFileSyncService;
  Res: TRuntimeActionResult;
  OuterBatch: string;
  InnerBatch: string;
begin
  FConfig.AddOrUpdateSyncProfile(NewLocalProfile('OuterDemo'));
  FConfig.AddOrUpdateSyncProfile(NewLocalProfile('InnerDemo'));
  OuterService := TNestedLaunchService.Create(FPaths, FConfig);
  InnerService := NewService;
  try
    OuterService.InnerService := InnerService;
    OuterService.InnerProfileName := 'InnerDemo';
    Res := OuterService.ExecuteProfileForVHost('OuterDemo', '', False);
    Assert.IsTrue(Res.Success, Res.Message);
    Assert.AreEqual(1, OuterService.LaunchCalls);
    Assert.AreEqual(1, InnerService.LaunchCalls);
    Assert.IsTrue(OuterService.OuterExistedDuringInner, 'outer job must exist while inner job runs');
    Assert.IsTrue(OuterService.InnerExistedDuringInner, 'inner job must exist while launching');
    Assert.IsTrue(OuterService.InnerResultSuccess, OuterService.InnerResultMessage);
    Assert.IsTrue(OuterService.InnerDeletedAfterInner, 'inner job must be removed after inner launch');
    Assert.IsTrue(OuterService.OuterSurvivedInner, 'inner cleanup must not delete the outer job');
    OuterBatch := OuterService.LastBatchFile;
    InnerBatch := OuterService.InnerBatchPath;
    Assert.IsTrue(OuterBatch <> InnerBatch, 'overlapping jobs must use different batch paths');
    Assert.IsTrue(Pos('XmlType="Batch"', InnerService.BatchContentAtLaunch) > 0,
      'inner job file must be a valid batch document at launch');
    Assert.IsFalse(Pos(CANARY_TOKEN_A, InnerService.BatchContentAtLaunch) > 0);
    Assert.IsFalse(TFile.Exists(InnerBatch), 'inner job file must be removed');
    Assert.IsFalse(TFile.Exists(OuterBatch), 'outer job file must be removed after its launch finishes');
    Assert.AreEqual(0, Length(ListJobFiles), 'no job files may remain after overlapping runs');
  finally
    InnerService.Free;
    OuterService.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestLaunchExceptionStillCleansUpBatchFile;
var
  Service: TRecordingFreeFileSyncService;
  Profile: TSyncProfile;
  Res: TRuntimeActionResult;
begin
  Profile := NewLocalProfile('ExceptDemo');
  FConfig.AddOrUpdateSyncProfile(Profile);
  Service := NewService;
  try
    Service.LaunchRaises := True;
    Res := Service.ExecuteProfileForVHost('ExceptDemo', '', False);
    Assert.IsFalse(Res.Success, 'launcher exception must be reported as failure');
    Assert.AreEqual(1, Service.LaunchCalls);
    Assert.IsTrue(Pos('Sync launch failed', Res.Message) > 0, Res.Message);
    Assert.IsFalse(TFile.Exists(Service.LastBatchFile),
      'batch file must be removed when the launcher raises');
    Assert.AreEqual(0, Length(ListJobFiles), 'no job file may remain after a launcher exception');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestInterruptedExecutionOrphanIsPreservedAndNewRunRecovers;
const
  OrphanName = 'run-localdemo-21EC2020-3AEA-1069-A2DD-08002B30309D.ffs_batch';
  OrphanContent = 'orphaned batch from an interrupted execution';
var
  Service: TRecordingFreeFileSyncService;
  Profile: TSyncProfile;
  Res: TRuntimeActionResult;
  OrphanFile: string;
  LegacyFile: string;
begin
  TDirectory.CreateDirectory(FfsTmpDir);
  OrphanFile := TPath.Combine(FfsTmpDir, OrphanName);
  LegacyFile := TPath.Combine(FfsTmpDir, 'legacy-pre-br02.ffs_gui');
  TFile.WriteAllText(OrphanFile, OrphanContent);
  TFile.WriteAllText(LegacyFile, 'legacy credential-bearing job');

  Profile := NewLocalProfile('LocalDemo');
  FConfig.AddOrUpdateSyncProfile(Profile);
  Service := NewService;
  try
    Res := Service.ExecuteProfileForVHost('LocalDemo', '', False);
    Assert.IsTrue(Res.Success, Res.Message);
    Assert.IsTrue(Service.LastBatchFile <> OrphanFile, 'new run must not reuse the interrupted job path');
    Assert.IsTrue(TFile.Exists(OrphanFile), 'interrupted run artifact must be preserved');
    Assert.AreEqual(OrphanContent, TFile.ReadAllText(OrphanFile),
      'interrupted run artifact must not be modified');
    Assert.IsTrue(TFile.Exists(LegacyFile), 'legacy artifact must never be deleted automatically');
    Assert.IsFalse(TFile.Exists(Service.LastBatchFile), 'new run file must be removed');
    Assert.IsTrue(Pos('legacy FreeFileSync job file', Res.Message) > 0,
      'legacy artifact must be reported: ' + Res.Message);
    Assert.AreEqual(1, TFreeFileSyncBatchWriter.CountLegacyCredentialJobFiles(FfsTmpDir),
      'only the legacy file may be counted as legacy');
  finally
    Service.Free;
  end;
end;

procedure TFreeFileSyncSafetyTests.TestXmlWithQuotesAndApostrophesParsesSemantically;
const
  LeftValue = 'C:\Quotes & "Apostrophes" O''Brien\site';
  RightValue = 'D:\Target "D" & ''T''\folder';
  ExcludeValue = 'it''s "quoted" & <tag>';
var
  Spec: TFreeFileSyncJobSpec;
  OutDir: string;
  GuiFile: string;
  BatchFile: string;
  XmlText: string;
  LabelText: string;
  Paths: TArray<string>;
  Texts: TArray<string>;
  I: Integer;
begin
  Spec := NewJobSpec('local');
  Spec.LocalPath := LeftValue;
  Spec.RemotePath := RightValue;
  Spec.Excludes := TArray<string>.Create('*.tmp', ExcludeValue);
  OutDir := FIsolation.ChildDir('out');
  GuiFile := TPath.Combine(OutDir, 'quotes.ffs_gui');
  BatchFile := TPath.Combine(OutDir, 'quotes.ffs_batch');
  TFreeFileSyncBatchWriter.WriteGuiFile(Spec, GuiFile);
  TFreeFileSyncBatchWriter.WriteBatchFile(Spec, BatchFile);

  for I := 0 to 1 do
  begin
    if I = 0 then
    begin
      XmlText := TFile.ReadAllText(GuiFile);
      LabelText := 'GUI';
    end
    else
    begin
      XmlText := TFile.ReadAllText(BatchFile);
      LabelText := 'Batch';
    end;
    Paths := nil;
    Texts := nil;
    ParseXmlElements(XmlText, Paths, Texts);
    Assert.AreEqual(LeftValue,
      XmlTextAtPath(Paths, Texts, 'FreeFileSync/FolderPairs/Pair/Left'),
      LabelText + ': Left path must round-trip semantically');
    Assert.AreEqual(RightValue,
      XmlTextAtPath(Paths, Texts, 'FreeFileSync/FolderPairs/Pair/Right'),
      LabelText + ': Right path must round-trip semantically');
    Assert.AreEqual('*',
      XmlTextAtPath(Paths, Texts, 'FreeFileSync/Filter/Include/Item'),
      LabelText + ': include item must round-trip');
    Assert.AreEqual('*.tmp',
      XmlTextAtPath(Paths, Texts, 'FreeFileSync/Filter/Exclude/Item'),
      LabelText + ': first exclude pattern must round-trip');
    Assert.AreEqual(ExcludeValue,
      XmlTextAtPath(Paths, Texts, 'FreeFileSync/Filter/Exclude/Item[2]'),
      LabelText + ': quoted exclude pattern must round-trip semantically');
  end;
end;

procedure TSecurityTests.TestValidateServerNameRejectsTrailingAndDoubleDots;
var
  Normalized: string;
  ErrorMessage: string;
begin
  Assert.IsFalse(ValidateServerName('site.', Normalized, ErrorMessage), 'Trailing dot must be rejected.');
  Assert.IsFalse(ValidateServerName('.site', Normalized, ErrorMessage), 'Leading dot must be rejected.');
  Assert.IsFalse(ValidateServerName('a..b', Normalized, ErrorMessage), 'Double dot must be rejected.');
  Assert.IsTrue(ValidateServerName('site.local', Normalized, ErrorMessage), 'Valid hostname must pass.');
  Assert.IsTrue(ValidateServerName('localhost', Normalized, ErrorMessage), 'localhost must pass.');
  Assert.IsTrue(ValidateServerName('127.0.0.1', Normalized, ErrorMessage), 'IPv4 must pass.');
end;

procedure TSecurityTests.TestCanWriteHostsTarget;
var
  RootDir: string;
  WritableFile: string;
begin
  RootDir := CreateTempRoot('hosts-writable');
  try
    WritableFile := TPath.Combine(RootDir, 'hosts');
    TFile.WriteAllText(WritableFile, '127.0.0.1 localhost' + sLineBreak, TEncoding.ASCII);
    Assert.IsTrue(CanWriteHostsTarget(WritableFile),
      'CanWriteHostsTarget should return True for a writable temp file.');
    Assert.IsTrue(CanWriteHostsTarget(TPath.Combine(RootDir, 'hosts-missing')),
      'CanWriteHostsTarget should return True when parent directory is writable.');
  finally
    if TDirectory.Exists(RootDir) then
      TDirectory.Delete(RootDir, True);
  end;
end;

const
  HostsBegin = '# BEGIN UniWamp Managed Hosts';
  HostsEnd = '# END UniWamp Managed Hosts';

function ManagedBlockText(const Line: string): string;
begin
  Result := HostsBegin + #13#10 + Line + #13#10 + HostsEnd;
end;

function TemplatePaths(const Dir: string): TAppPaths;
begin
  Result := Default(TAppPaths);
  Result.ApacheTemplateFile := TPath.Combine(Dir, 'httpd.conf.tpl');
  Result.ApacheSslTemplateFile := TPath.Combine(Dir, 'httpd-ssl.conf.tpl');
  Result.ApacheVHostsTemplateFile := TPath.Combine(Dir, 'httpd-vhosts.conf.tpl');
  Result.VHostIndexTemplateFile := TPath.Combine(Dir, 'vhost-index.html.tpl');
  Result.PhpTemplateFile := TPath.Combine(Dir, 'php.ini.tpl');
  Result.MariaDbTemplateFile := TPath.Combine(Dir, 'mariadb.ini.tpl');
end;

procedure TElevatedHostsAndTemplateTests.Setup;
begin
  FDir := TPath.Combine(TPath.GetTempPath, 'uniwamp_elev_' + TPath.GetGUIDFileName);
  TDirectory.CreateDirectory(FDir);
  FTarget := TPath.Combine(FDir, 'hosts');
  FStaged := TPath.Combine(FDir, 'staged.tmp');
end;

procedure TElevatedHostsAndTemplateTests.TearDown;
begin
  TDirectory.Delete(FDir, True);
end;

function TElevatedHostsAndTemplateTests.Apply: Boolean;
var
  ErrorMessage: string;
begin
  Result := ApplyStagedHostsBlock(FStaged, FTarget, ErrorMessage);
end;

procedure TElevatedHostsAndTemplateTests.TestOnlyManagedBlockIsApplied;
var
  Original: string;
begin
  Original := '10.0.0.1 keep' + #13#10 + ManagedBlockText('127.0.0.1 old.test') + #13#10 + '10.0.0.2 tail' + #13#10;
  TFile.WriteAllText(FTarget, Original, TEncoding.ASCII);
  TFile.WriteAllText(FStaged, '6.6.6.6 injected' + #13#10 +
    ManagedBlockText('127.0.0.1 new.test alias.test') + #13#10, TEncoding.ASCII);
  Assert.IsTrue(Apply);
  Assert.AreEqual('10.0.0.1 keep' + #13#10 + ManagedBlockText('127.0.0.1 new.test alias.test') +
    #13#10 + '10.0.0.2 tail' + #13#10, TFile.ReadAllText(FTarget, TEncoding.ASCII));
  Assert.AreEqual(Original, TFile.ReadAllText(FTarget + '.uniwamp.bak', TEncoding.ASCII));
end;

procedure TElevatedHostsAndTemplateTests.TestBlockIsAppendedWhenTargetHasNone;
begin
  TFile.WriteAllText(FTarget, '10.0.0.1 keep', TEncoding.ASCII);
  TFile.WriteAllText(FStaged, ManagedBlockText('127.0.0.1 site.test'), TEncoding.ASCII);
  Assert.IsTrue(Apply);
  Assert.AreEqual('10.0.0.1 keep' + #13#10 + ManagedBlockText('127.0.0.1 site.test') + #13#10,
    TFile.ReadAllText(FTarget, TEncoding.ASCII));
end;

procedure TElevatedHostsAndTemplateTests.TestNonLoopbackLineIsRejected;
begin
  TFile.WriteAllText(FTarget, '10.0.0.1 keep', TEncoding.ASCII);
  TFile.WriteAllText(FStaged, ManagedBlockText('6.6.6.6 bank.example'), TEncoding.ASCII);
  Assert.IsFalse(Apply);
  Assert.AreEqual('10.0.0.1 keep', TFile.ReadAllText(FTarget, TEncoding.ASCII));
end;

procedure TElevatedHostsAndTemplateTests.TestStagedFileWithoutBlockIsRejected;
begin
  TFile.WriteAllText(FTarget, '10.0.0.1 keep', TEncoding.ASCII);
  TFile.WriteAllText(FStaged, '127.0.0.1 site.test', TEncoding.ASCII);
  Assert.IsFalse(Apply);
  Assert.AreEqual('10.0.0.1 keep', TFile.ReadAllText(FTarget, TEncoding.ASCII));
end;

procedure TElevatedHostsAndTemplateTests.TestFallbackTemplateUsesPhpModuleNamePlaceholder;
var
  Paths: TAppPaths;
begin
  Paths := TemplatePaths(FDir);
  TTemplateRenderer.EnsureDefaultTemplates(Paths);
  Assert.Contains(TFile.ReadAllText(Paths.ApacheTemplateFile),
    'LoadModule {{PHP_MODULE_NAME}} "{{PHP_MODULE}}"');
end;

procedure TElevatedHostsAndTemplateTests.TestHardcodedPhpModuleTemplateIsMigrated;
var
  Paths: TAppPaths;
  Text: string;
begin
  Paths := TemplatePaths(FDir);
  TFile.WriteAllText(Paths.ApacheTemplateFile, '# custom line' + #13#10 +
    'Listen 127.0.0.1:{{HTTP_PORT}}' + #13#10 + '{{APACHE_MODULE_LINES}}' + #13#10 +
    'LoadModule php_module "{{PHP_MODULE}}"', TEncoding.ASCII);
  TTemplateRenderer.EnsureDefaultTemplates(Paths);
  Text := TFile.ReadAllText(Paths.ApacheTemplateFile);
  Assert.Contains(Text, 'LoadModule {{PHP_MODULE_NAME}} "{{PHP_MODULE}}"');
  Assert.Contains(Text, '# custom line', 'User edits must be preserved.');
end;

initialization
  TDUnitX.RegisterTestFixture(TElevatedHostsAndTemplateTests);
  TDUnitX.RegisterTestFixture(TSecurityTests);
  TDUnitX.RegisterTestFixture(TFreeFileSyncSafetyTests);

end.
