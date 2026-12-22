unit Test.UniWamp.ScriptEngine;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TScriptEngineTests = class
  public
    [Test]
    procedure TestFormatGeneratedAdminPasswordMessage_RedactsPassword;
  end;

  [TestFixture]
  TBR07DPhpConfigArgumentTests = class
  public
    [Test] procedure BR07D_T01_AbsoluteAsciiIniPathUnchanged;
    [Test] procedure BR07D_T02_UnicodeRootUsesRelativeIniFromAppRoot;
    [Test] procedure BR07D_T03_UnicodeRootUsesRelativeIniFromProjectDirectory;
    [Test] procedure BR07D_T04_UnicodeRootUsesRelativeExtensionDirectory;
    [Test] procedure BR07D_T05_NonAsciiRelativeIniPathRejected;
    [Test] procedure BR07D_T06_DifferentDriveRelativePathRejected;
    [Test] procedure BR07D_T07_RelativePathComparesCommonPrefixCaseInsensitively;
  end;

  [TestFixture]
  TBR06CredentialTests = class
  private
    function FindCatalogFile: string;
  public
    [TearDown] procedure TearDown;
    [Test] procedure BR06_T01_GeneratedDbPasswordNotInRecipeArguments;
    [Test] procedure BR06_T02_GeneratedAdminPasswordNotInRecipeArguments;
    [Test] procedure BR06_T03_InstalledAppCredentialsNotInArguments;
    [Test] procedure BR06_T04_CredentialArgumentStepRefusedBeforeLaunch;
    [Test] procedure BR06_T05_RegisteredSecretRedactedFromOutput;
    [Test] procedure BR06_T06_EmptyCredentialRevealFails;
    [Test] procedure BR06_T07_UnsupportedPromptChannelRefused;
    [Test] procedure BR06_T08_StdinPromptChannelAccepted;
  end;

  [TestFixture]
  TBR06StructuredArgumentTests = class
  public
    [TearDown] procedure TearDown;
    [Test] procedure BR06_T09_QuotesArgumentWithSpaces;
    [Test] procedure BR06_T10_PlainTokenUnchanged;
    [Test] procedure BR06_T11_EmbeddedQuoteEscaped;
    [Test] procedure BR06_T12_TrailingBackslashesDoubled;
    [Test] procedure BR06_T13_EmptyArgumentQuoted;
    [Test] procedure BR06_T14_UnterminatedQuoteRejected;
    [Test] procedure BR06_T15_ControlCharacterRejected;
    [Test] procedure BR06_T16_SplitTemplateProducesArguments;
    [Test] procedure BR06_T17_BuildRejectsUnresolvedPlaceholder;
    [Test] procedure BR06_T18_BuildRejectsCredentialToken;
    [Test] procedure BR06_T19_CredentialPlaceholderDetected;
    [Test] procedure BR06_T20_BuildProducesQuotedCommandLine;
  end;

  [TestFixture]
  TBR06RedactionTests = class
  public
    [TearDown] procedure TearDown;
    [Test] procedure BR06_T21_RedactsPasswordAssignment;
    [Test] procedure BR06_T22_RedactsPassAssignment;
    [Test] procedure BR06_T23_RedactsPass64;
    [Test] procedure BR06_T24_RedactsJsonPassword;
    [Test] procedure BR06_T25_RedactsAuthorizationBearer;
    [Test] procedure BR06_T26_RedactsBearerToken;
    [Test] procedure BR06_T27_RedactsApiKey;
    [Test] procedure BR06_T28_RedactsAccessToken;
    [Test] procedure BR06_T29_RedactsSecretAssignment;
    [Test] procedure BR06_T30_RedactsRegisteredSecretValue;
    [Test] procedure BR06_T31_RedactsUrlUserInfo;
    [Test] procedure BR06_T32_RedactsConnectionStringPassword;
    [Test] procedure BR06_T33_PreservesNonSensitiveDiagnostics;
    [Test] procedure BR06_T34_StreamingSplitSecretRedacted;
    [Test] procedure BR06_T35_StreamingFlushRedactsTail;
    [Test] procedure BR06_T36_LargeOutputBounded;
    [Test] procedure BR06_T37_RedactedLogLineWritten;
    [Test] procedure BR06_T38_ExceptionMessageRedacted;
    [Test] procedure BR06_T39_SensitiveKeyNameClassification;
    [Test] procedure BR06_T40_ShortSecretNotRegistered;
  end;

  [TestFixture]
  TBR06HandoffTests = class
  public
    [TearDown] procedure TearDown;
    [Test] procedure BR06_T41_InitialDisplayIsMasked;
    [Test] procedure BR06_T42_ExplicitRevealMasksAgainAfterHide;
    [Test] procedure BR06_T43_ClearRemovesSecret;
    [Test] procedure BR06_T44_NoClipboardPopulation;
    [Test] procedure BR06_T45_NoSecretInMaskedText;
    [Test] procedure BR06_T46_RevealRequiresCredential;
    [Test] procedure BR06_T47_ReplacedCredentialDropsOldSecret;
    [Test] procedure BR06_T48_RegistryCountTracksSecrets;
  end;

  [TestFixture]
  TBR06BackupPolicyTests = class
  public
    [Test] procedure BR06_T49_ExcludesPrivateKeys;
    [Test] procedure BR06_T50_ExcludesEnvironmentFiles;
    [Test] procedure BR06_T51_ExcludesDatabaseExports;
    [Test] procedure BR06_T52_ExcludesAuthTokens;
    [Test] procedure BR06_T53_ExcludesSshCredentials;
    [Test] procedure BR06_T54_ExcludesFrameworkConfig;
    [Test] procedure BR06_T55_IncludesProjectSource;
    [Test] procedure BR06_T56_CategoryNamesStable;
    [Test] procedure BR06_T57_ExcludedCategoriesListed;
    [Test] procedure BR06_T58_ManifestVersionIsTwo;
    [Test] procedure BR06_T59_DisabledRecipeHasReason;
    [Test] procedure BR06_T60_NoRecipePassesCredentialArgument;
    [Test] procedure BR06_T61_PrivateKeysOptInOnlyWhenEnabled;
    [Test] procedure BR06_T62_ConfigSecretsOptInOnlyWhenEnabled;
    [Test] procedure BR06_T63_DisclosureWarningReflectsChoices;
    [Test] procedure BR06_T64_ManifestJsonRecordsChoicesAndOmittedCategories;
  end;

implementation

uses
  System.SysUtils,
  System.IOUtils,
  System.JSON,
  Core.UniWamp.ScriptCatalog,
  Core.UniWamp.ScriptEngine,
  Core.UniWamp.ScriptSecurity,
  Core.UniWamp.BackupPolicy,
  Core.UniWamp.BackupTypes,
  Core.UniWamp.Diagnostics;

function FindCatalogFileFromCwd: string;
const
  Candidates: array[0..3] of string = ('..\scripts\catalog.json', 'scripts\catalog.json',
    '..\..\scripts\catalog.json', '..\..\..\scripts\catalog.json');
var
  Candidate: string;
begin
  for Candidate in Candidates do
    if FileExists(Candidate) then
      Exit(Candidate);
  Result := '';
end;

procedure TScriptEngineTests.TestFormatGeneratedAdminPasswordMessage_RedactsPassword;
var
  MessageText: string;
begin
  MessageText := FormatGeneratedAdminPasswordMessage('db1', 'admin1');
  Assert.AreEqual(
    'Created database "db1" and user "admin1". Generated admin password: [redacted] (save it now).',
    MessageText);
end;

function TBR06CredentialTests.FindCatalogFile: string;
begin
  Result := FindCatalogFileFromCwd;
end;

procedure TBR06CredentialTests.TearDown;
begin
  TSecretRegistry.ClearSecrets;
end;

procedure TBR06CredentialTests.BR06_T01_GeneratedDbPasswordNotInRecipeArguments;
var
  CatalogFile, Text: string;
begin
  CatalogFile := FindCatalogFile;
  Assert.IsTrue(CatalogFile <> '', 'catalog.json not found from test working directory');
  Text := TFile.ReadAllText(CatalogFile);
  Assert.IsFalse(Text.Contains('--dbpass=${dbPassword}'));
  Assert.IsFalse(Text.Contains('--db-password=${dbPassword}'));
end;

procedure TBR06CredentialTests.BR06_T02_GeneratedAdminPasswordNotInRecipeArguments;
var
  CatalogFile, Text: string;
begin
  CatalogFile := FindCatalogFile;
  Assert.IsTrue(CatalogFile <> '', 'catalog.json not found');
  Text := TFile.ReadAllText(CatalogFile);
  Assert.IsFalse(Text.Contains('${adminPassword}'));
end;

procedure TBR06CredentialTests.BR06_T03_InstalledAppCredentialsNotInArguments;
var
  CatalogFile, Text: string;
begin
  CatalogFile := FindCatalogFile;
  Assert.IsTrue(CatalogFile <> '', 'catalog.json not found');
  Text := TFile.ReadAllText(CatalogFile);
  Assert.IsFalse(Text.Contains('--admin-password='));
  Assert.IsFalse(Text.Contains('--password ${adminPassword}'));
end;

procedure TBR06CredentialTests.BR06_T04_CredentialArgumentStepRefusedBeforeLaunch;
var
  Step: TScriptStep;
begin
  Step.StepType := 'run';
  Step.Arguments := 'install --db-password=${dbPassword}';
  Step.CredentialPrompt := '';
  Assert.IsTrue(TScriptEngine.ValidateStepCredentialPolicy(Step) <> '');
end;

procedure TBR06CredentialTests.BR06_T05_RegisteredSecretRedactedFromOutput;
var
  Redactor: TDiagnosticRedactor;
  Output: string;
begin
  TSecretRegistry.RegisterSecret('SuperSecret-12345');
  Redactor := TDiagnosticRedactor.Create;
  try
    Output := Redactor.Push('login failed for SuperSecret-12345' + sLineBreak);
    Output := Output + Redactor.Flush;
    Assert.IsFalse(Output.Contains('SuperSecret-12345'));
    Assert.IsTrue(Output.Contains('[redacted]'));
  finally
    Redactor.Free;
  end;
end;

procedure TBR06CredentialTests.BR06_T06_EmptyCredentialRevealFails;
var
  Handoff: TAdminCredentialHandoff;
  Value: string;
begin
  Handoff := TAdminCredentialHandoff.Create;
  try
    Assert.IsFalse(Handoff.Reveal(Value));
    Assert.AreEqual('(no credential)', Handoff.MaskedText);
  finally
    Handoff.Free;
  end;
end;

procedure TBR06CredentialTests.BR06_T07_UnsupportedPromptChannelRefused;
var
  Step: TScriptStep;
begin
  Step.StepType := 'run';
  Step.Arguments := 'install';
  Step.CredentialPrompt := 'shell';
  Assert.IsTrue(TScriptEngine.ValidateStepCredentialPolicy(Step) <> '');
end;

procedure TBR06CredentialTests.BR06_T08_StdinPromptChannelAccepted;
var
  Step: TScriptStep;
begin
  Step.StepType := 'run';
  Step.Arguments := 'config create --dbpass --prompt=dbpass';
  Step.CredentialPrompt := 'dbpass';
  Assert.AreEqual('', TScriptEngine.ValidateStepCredentialPolicy(Step));
end;

procedure TBR06StructuredArgumentTests.TearDown;
begin
  TSecretRegistry.ClearSecrets;
end;

procedure TBR06StructuredArgumentTests.BR06_T09_QuotesArgumentWithSpaces;
begin
  Assert.AreEqual('"C:\Program Files\UniWamp"', TStructuredArguments.QuoteArgument('C:\Program Files\UniWamp'));
end;

procedure TBR06StructuredArgumentTests.BR06_T10_PlainTokenUnchanged;
begin
  Assert.AreEqual('install', TStructuredArguments.QuoteArgument('install'));
end;

procedure TBR06StructuredArgumentTests.BR06_T11_EmbeddedQuoteEscaped;
begin
  Assert.AreEqual('"say \"hi\""', TStructuredArguments.QuoteArgument('say "hi"'));
end;

procedure TBR06StructuredArgumentTests.BR06_T12_TrailingBackslashesDoubled;
begin
  Assert.AreEqual('"C:\dir\\"', TStructuredArguments.QuoteArgument('C:\dir\'));
end;

procedure TBR06StructuredArgumentTests.BR06_T13_EmptyArgumentQuoted;
begin
  Assert.AreEqual('""', TStructuredArguments.QuoteArgument(''));
end;

procedure TBR06StructuredArgumentTests.BR06_T14_UnterminatedQuoteRejected;
var
  Items: TArray<string>;
  Error: string;
begin
  Assert.IsFalse(TStructuredArguments.SplitTemplate('install "--dbpass', Items, Error));
  Assert.IsTrue(Error <> '');
end;

procedure TBR06StructuredArgumentTests.BR06_T15_ControlCharacterRejected;
var
  Items: TArray<string>;
  Error: string;
begin
  Assert.IsFalse(TStructuredArguments.SplitTemplate('install' + #10 + 'next', Items, Error));
end;

procedure TBR06StructuredArgumentTests.BR06_T16_SplitTemplateProducesArguments;
var
  Items: TArray<string>;
  Error: string;
begin
  Assert.IsTrue(TStructuredArguments.SplitTemplate('clone --depth 1 "https://example.test/a b"', Items, Error));
  Assert.AreEqual(4, Length(Items));
  Assert.AreEqual('https://example.test/a b', Items[3]);
end;

procedure TBR06StructuredArgumentTests.BR06_T17_BuildRejectsUnresolvedPlaceholder;
var
  Cmd, Error: string;
begin
  Assert.IsFalse(TStructuredArguments.Build('install ${www}/app', Cmd, Error));
  Assert.IsTrue(Error <> '');
end;

procedure TBR06StructuredArgumentTests.BR06_T18_BuildRejectsCredentialToken;
var
  Cmd, Error: string;
begin
  Assert.IsFalse(TStructuredArguments.Build('install ${dbPassword}', Cmd, Error));
  Assert.IsTrue(Error <> '');
end;

procedure TBR06StructuredArgumentTests.BR06_T19_CredentialPlaceholderDetected;
begin
  Assert.IsTrue(TStructuredArguments.ContainsCredentialPlaceholder('--admin-password=${adminPassword}'));
  Assert.IsTrue(TStructuredArguments.ContainsCredentialPlaceholder('--token=${token}'));
  Assert.IsFalse(TStructuredArguments.ContainsCredentialPlaceholder('clone --depth 1'));
end;

procedure TBR06StructuredArgumentTests.BR06_T20_BuildProducesQuotedCommandLine;
var
  Cmd, Error: string;
begin
  Assert.IsTrue(TStructuredArguments.Build('clone "a b" c', Cmd, Error));
  Assert.AreEqual('clone "a b" c', Cmd);
end;

procedure TBR06RedactionTests.TearDown;
begin
  TSecretRegistry.ClearSecrets;
end;

procedure TBR06RedactionTests.BR06_T21_RedactsPasswordAssignment;
begin
  Assert.IsFalse(RedactSensitiveValue('password=Hunter2!').Contains('Hunter2!'));
end;

procedure TBR06RedactionTests.BR06_T22_RedactsPassAssignment;
begin
  Assert.IsFalse(RedactSensitiveValue('pass=abc123').Contains('abc123'));
  Assert.IsFalse(RedactSensitiveValue('passwd: abc123').Contains('abc123'));
end;

procedure TBR06RedactionTests.BR06_T23_RedactsPass64;
begin
  Assert.IsFalse(RedactSensitiveValue('pass64=QUJDREVGRw==').Contains('QUJDREVGRw=='));
end;

procedure TBR06RedactionTests.BR06_T24_RedactsJsonPassword;
var
  Redacted: string;
begin
  Redacted := RedactSensitiveValue('{"db_password": "s3cr3t"}');
  Assert.IsFalse(Redacted.Contains('s3cr3t'));
  Assert.IsTrue(Redacted.Contains('[redacted]'));
end;

procedure TBR06RedactionTests.BR06_T25_RedactsAuthorizationBearer;
begin
  Assert.IsFalse(RedactSensitiveValue('Authorization: Bearer abcdef123456').Contains('abcdef123456'));
end;

procedure TBR06RedactionTests.BR06_T26_RedactsBearerToken;
begin
  Assert.IsFalse(RedactSensitiveValue('Bearer eyJhbGciOiJIUzI1NiJ9').Contains('eyJhbGciOiJIUzI1NiJ9'));
end;

procedure TBR06RedactionTests.BR06_T27_RedactsApiKey;
begin
  Assert.IsFalse(RedactSensitiveValue('api_key=klj123abc').Contains('klj123abc'));
  Assert.IsFalse(RedactSensitiveValue('apikey: klj123abc').Contains('klj123abc'));
end;

procedure TBR06RedactionTests.BR06_T28_RedactsAccessToken;
begin
  Assert.IsFalse(RedactSensitiveValue('access_token=zzzyyyxxx').Contains('zzzyyyxxx'));
end;

procedure TBR06RedactionTests.BR06_T29_RedactsSecretAssignment;
begin
  Assert.IsFalse(RedactSensitiveValue('client_secret=verysecret').Contains('verysecret'));
  Assert.IsFalse(RedactSensitiveValue('secret: verysecret').Contains('verysecret'));
end;

procedure TBR06RedactionTests.BR06_T30_RedactsRegisteredSecretValue;
begin
  TSecretRegistry.RegisterSecret('UnlistedValue99');
  Assert.IsFalse(RedactSensitiveValue('output UnlistedValue99 end').Contains('UnlistedValue99'));
end;

procedure TBR06RedactionTests.BR06_T31_RedactsUrlUserInfo;
begin
  Assert.IsFalse(RedactSensitiveValue('https://admin:topsecret@example.test/x').Contains('topsecret'));
end;

procedure TBR06RedactionTests.BR06_T32_RedactsConnectionStringPassword;
begin
  Assert.IsFalse(RedactSensitiveValue('Server=db;Uid=app;Pwd=connpass;Database=x').Contains('connpass'));
end;

procedure TBR06RedactionTests.BR06_T33_PreservesNonSensitiveDiagnostics;
var
  Text: string;
begin
  Text := 'Step 2 failed: file not found (code 5)';
  Assert.AreEqual(Text, RedactSensitiveValue(Text));
end;

procedure TBR06RedactionTests.BR06_T34_StreamingSplitSecretRedacted;
var
  Redactor: TDiagnosticRedactor;
  Output: string;
begin
  TSecretRegistry.RegisterSecret('SplitBoundarySecret-42');
  Redactor := TDiagnosticRedactor.Create;
  try
    Output := Redactor.Push('value SplitBoundary');
    Output := Output + Redactor.Push('Secret-42 tail' + sLineBreak);
    Output := Output + Redactor.Flush;
    Assert.IsFalse(Output.Contains('SplitBoundarySecret-42'));
  finally
    Redactor.Free;
  end;
end;

procedure TBR06RedactionTests.BR06_T35_StreamingFlushRedactsTail;
var
  Redactor: TDiagnosticRedactor;
  Output: string;
begin
  Redactor := TDiagnosticRedactor.Create;
  try
    Output := Redactor.Push('password=tailsecret');
    Assert.AreEqual('', Output);
    Assert.IsFalse(Redactor.Flush.Contains('tailsecret'));
  finally
    Redactor.Free;
  end;
end;

procedure TBR06RedactionTests.BR06_T36_LargeOutputBounded;
var
  Redactor: TDiagnosticRedactor;
  I: Integer;
  Output, Chunk: string;
begin
  Redactor := TDiagnosticRedactor.Create;
  try
    Chunk := StringOfChar('a', 1000);
    Output := '';
    for I := 1 to 200 do
      Output := Output + Redactor.Push(Chunk);
    Output := Output + Redactor.Flush;
    Assert.AreEqual(200000, Length(Output));
  finally
    Redactor.Free;
  end;
end;

procedure TBR06RedactionTests.BR06_T37_RedactedLogLineWritten;
var
  TempFile, Content: string;
begin
  TempFile := TPath.GetTempFileName;
  try
    AppendRotatedLogLine(TempFile, 'Authorization: Bearer leakedtoken123');
    Content := TFile.ReadAllText(TempFile);
    Assert.IsFalse(Content.Contains('leakedtoken123'));
  finally
    if FileExists(TempFile) then
      DeleteFile(TempFile);
  end;
end;

procedure TBR06RedactionTests.BR06_T38_ExceptionMessageRedacted;
var
  E: Exception;
begin
  E := Exception.Create('connect failed password=expass123');
  try
    Assert.IsFalse(RedactSensitiveValue(E.Message).Contains('expass123'));
  finally
    E.Free;
  end;
end;

procedure TBR06RedactionTests.BR06_T39_SensitiveKeyNameClassification;
begin
  Assert.IsTrue(IsSensitiveKeyName('db_password'));
  Assert.IsTrue(IsSensitiveKeyName('Authorization'));
  Assert.IsTrue(IsSensitiveKeyName('apiKey'));
  Assert.IsFalse(IsSensitiveKeyName('username'));
end;

procedure TBR06RedactionTests.BR06_T40_ShortSecretNotRegistered;
begin
  TSecretRegistry.RegisterSecret('abc');
  Assert.AreEqual(0, TSecretRegistry.SecretCount);
end;

procedure TBR06HandoffTests.TearDown;
begin
  TSecretRegistry.ClearSecrets;
end;

procedure TBR06HandoffTests.BR06_T41_InitialDisplayIsMasked;
var
  Handoff: TAdminCredentialHandoff;
begin
  Handoff := TAdminCredentialHandoff.Create;
  try
    Handoff.SetCredential('AdminPass-7788');
    Assert.IsTrue(Handoff.IsSet);
    Assert.IsFalse(Handoff.IsRevealed);
    Assert.IsFalse(Handoff.MaskedText.Contains('AdminPass-7788'));
  finally
    Handoff.Free;
  end;
end;

procedure TBR06HandoffTests.BR06_T42_ExplicitRevealMasksAgainAfterHide;
var
  Handoff: TAdminCredentialHandoff;
  Value: string;
begin
  Handoff := TAdminCredentialHandoff.Create;
  try
    Handoff.SetCredential('AdminPass-7788');
    Assert.IsTrue(Handoff.Reveal(Value));
    Assert.AreEqual('AdminPass-7788', Value);
    Assert.IsTrue(Handoff.IsRevealed);
    Handoff.Hide;
    Assert.IsFalse(Handoff.IsRevealed);
  finally
    Handoff.Free;
  end;
end;

procedure TBR06HandoffTests.BR06_T43_ClearRemovesSecret;
var
  Handoff: TAdminCredentialHandoff;
  Value: string;
begin
  Handoff := TAdminCredentialHandoff.Create;
  try
    Handoff.SetCredential('AdminPass-7788');
    Handoff.Clear;
    Assert.IsFalse(Handoff.IsSet);
    Assert.IsFalse(Handoff.Reveal(Value));
    Assert.IsTrue(Value = '');
  finally
    Handoff.Free;
  end;
end;

procedure TBR06HandoffTests.BR06_T44_NoClipboardPopulation;
var
  Handoff: TAdminCredentialHandoff;
begin
  Handoff := TAdminCredentialHandoff.Create;
  try
    Handoff.SetCredential('AdminPass-7788');
    Handoff.CopyToClipboardDisabled;
    Assert.IsTrue(Handoff.IsSet);
  finally
    Handoff.Free;
  end;
end;

procedure TBR06HandoffTests.BR06_T45_NoSecretInMaskedText;
var
  Handoff: TAdminCredentialHandoff;
begin
  Handoff := TAdminCredentialHandoff.Create;
  try
    Handoff.SetCredential('UniqueAdminSecret-55');
    Assert.IsFalse(Handoff.MaskedText.Contains('UniqueAdminSecret'));
  finally
    Handoff.Free;
  end;
end;

procedure TBR06HandoffTests.BR06_T46_RevealRequiresCredential;
var
  Handoff: TAdminCredentialHandoff;
  Value: string;
begin
  Handoff := TAdminCredentialHandoff.Create;
  try
    Assert.IsFalse(Handoff.Reveal(Value));
    Assert.IsFalse(Handoff.IsRevealed);
  finally
    Handoff.Free;
  end;
end;

procedure TBR06HandoffTests.BR06_T47_ReplacedCredentialDropsOldSecret;
var
  Handoff: TAdminCredentialHandoff;
  Value: string;
begin
  Handoff := TAdminCredentialHandoff.Create;
  try
    Handoff.SetCredential('FirstAdmin-1111');
    Handoff.SetCredential('SecondAdmin-2222');
    Assert.IsTrue(Handoff.Reveal(Value));
    Assert.AreEqual('SecondAdmin-2222', Value);
  finally
    Handoff.Free;
  end;
end;

procedure TBR06HandoffTests.BR06_T48_RegistryCountTracksSecrets;
begin
  TSecretRegistry.ClearSecrets;
  TSecretRegistry.RegisterSecret('secret-one');
  TSecretRegistry.RegisterSecret('secret-two');
  Assert.AreEqual(2, TSecretRegistry.SecretCount);
  TSecretRegistry.ForgetSecret('secret-one');
  Assert.AreEqual(1, TSecretRegistry.SecretCount);
end;

procedure TBR06BackupPolicyTests.BR06_T49_ExcludesPrivateKeys;
begin
  Assert.IsFalse(BackupPathIncluded('certs\site.key'));
  Assert.IsFalse(BackupPathIncluded('certs\site.pem'));
  Assert.IsFalse(BackupPathIncluded('certs\site.pfx'));
  Assert.IsFalse(BackupPathIncluded('ssh\id_rsa'));
end;

procedure TBR06BackupPolicyTests.BR06_T50_ExcludesEnvironmentFiles;
begin
  Assert.IsFalse(BackupPathIncluded('.env'));
  Assert.IsFalse(BackupPathIncluded('.env.production'));
  Assert.IsFalse(BackupPathIncluded('app\.env.local'));
end;

procedure TBR06BackupPolicyTests.BR06_T51_ExcludesDatabaseExports;
begin
  Assert.IsFalse(BackupPathIncluded('backup.sql'));
  Assert.IsFalse(BackupPathIncluded('dumps\db.sql.gz'));
  Assert.IsFalse(BackupPathIncluded('data.sqlite'));
end;

procedure TBR06BackupPolicyTests.BR06_T52_ExcludesAuthTokens;
begin
  Assert.IsFalse(BackupPathIncluded('.git-credentials'));
  Assert.IsFalse(BackupPathIncluded('auth.json'));
  Assert.IsFalse(BackupPathIncluded('.netrc'));
end;

procedure TBR06BackupPolicyTests.BR06_T53_ExcludesSshCredentials;
begin
  Assert.IsFalse(BackupPathIncluded('.ssh\config'));
  Assert.IsFalse(BackupPathIncluded('keys\deploy.ppk'));
end;

procedure TBR06BackupPolicyTests.BR06_T54_ExcludesFrameworkConfig;
begin
  Assert.IsFalse(BackupPathIncluded('wp-config.php'));
  Assert.IsFalse(BackupPathIncluded('configuration.php'));
  Assert.IsFalse(BackupPathIncluded('config\uniwamp.json'));
end;

procedure TBR06BackupPolicyTests.BR06_T55_IncludesProjectSource;
begin
  Assert.IsTrue(BackupPathIncluded('index.php'));
  Assert.IsTrue(BackupPathIncluded('assets\app.js'));
  Assert.IsTrue(BackupPathIncluded('src\controllers\HomeController.php'));
end;

procedure TBR06BackupPolicyTests.BR06_T56_CategoryNamesStable;
begin
  Assert.AreEqual('project-source', BackupCategoryName(bcProjectSource));
  Assert.AreEqual('private-keys', BackupCategoryName(bcPrivateKey));
  Assert.AreEqual('project-configuration-credentials', BackupCategoryName(bcProjectConfigSecret));
  Assert.AreEqual('database-exports', BackupCategoryName(bcDatabaseExport));
  Assert.AreEqual('authentication-tokens', BackupCategoryName(bcAuthToken));
  Assert.AreEqual('ssh-credentials', BackupCategoryName(bcSshCredential));
end;

procedure TBR06BackupPolicyTests.BR06_T57_ExcludedCategoriesListed;
begin
  Assert.IsTrue(BackupExcludedCategoriesText.Contains('private-keys'));
  Assert.IsTrue(BackupExcludedCategoriesText.Contains('project-configuration-credentials'));
  Assert.IsTrue(BackupIncludedCategoriesText.Contains('project-source'));
end;

procedure TBR06BackupPolicyTests.BR06_T58_ManifestVersionIsTwo;
begin
  Assert.AreEqual(2, BackupManifestVersion);
end;

procedure TBR06BackupPolicyTests.BR06_T59_DisabledRecipeHasReason;
var
  CatalogFile, Text: string;
begin
  CatalogFile := FindCatalogFileFromCwd;
  Assert.IsTrue(CatalogFile <> '', 'catalog.json not found');
  Text := TFile.ReadAllText(CatalogFile);
  Assert.IsTrue(Text.Contains('"disabled": true'));
  Assert.IsTrue(Text.Contains('"disabledReason"'));
end;

procedure TBR06BackupPolicyTests.BR06_T60_NoRecipePassesCredentialArgument;
var
  CatalogFile, Text: string;
begin
  CatalogFile := FindCatalogFileFromCwd;
  Assert.IsTrue(CatalogFile <> '', 'catalog.json not found');
  Text := TFile.ReadAllText(CatalogFile);
  Assert.IsFalse(Text.Contains('--dbpass=${dbPassword}'));
  Assert.IsFalse(Text.Contains('--db-password=${dbPassword}'));
  Assert.IsFalse(Text.Contains('${adminPassword}'));
  Assert.IsFalse(Text.Contains('${rootPassword}'));
  Assert.IsFalse(Text.Contains('--password ${'));
end;

procedure TBR06BackupPolicyTests.BR06_T61_PrivateKeysOptInOnlyWhenEnabled;
var
  Options: TBackupOptions;
begin
  Options := DefaultBackupOptions;
  Assert.IsFalse(Options.IncludePrivateKeys);
  Assert.IsFalse(BackupPathIncludedWithOptions('certs\server.key', Options));
  Assert.IsFalse(BackupPathIncludedWithOptions('certs\server.key', Options));
  Options.IncludePrivateKeys := True;
  Assert.IsTrue(BackupPathIncludedWithOptions('certs\server.key', Options));
  Assert.IsTrue(BackupIncludedCategoriesTextFor(Options).Contains('private-keys'));
  Assert.IsFalse(BackupExcludedCategoriesTextFor(Options).Contains('private-keys'));
end;

procedure TBR06BackupPolicyTests.BR06_T62_ConfigSecretsOptInOnlyWhenEnabled;
var
  Options: TBackupOptions;
begin
  Options := DefaultBackupOptions;
  Assert.IsFalse(Options.IncludeProjectConfigSecrets);
  Assert.IsFalse(BackupPathIncludedWithOptions('wp-config.php', Options));
  Options.IncludeProjectConfigSecrets := True;
  Assert.IsTrue(BackupPathIncludedWithOptions('wp-config.php', Options));
  Assert.IsTrue(BackupIncludedCategoriesTextFor(Options).Contains('project-configuration-credentials'));
  Assert.IsFalse(BackupPathIncludedWithOptions('backup.sql', Options));
  Assert.IsFalse(BackupPathIncludedWithOptions('.ssh\config', Options));
end;

procedure TBR06BackupPolicyTests.BR06_T63_DisclosureWarningReflectsChoices;
var
  Options: TBackupOptions;
begin
  Options := DefaultBackupOptions;
  Assert.IsFalse(BackupSensitiveContentIncluded(Options));
  Assert.IsFalse(BackupSensitiveContentWarning(Options).Contains('WARNING'));
  Assert.IsTrue(BackupRestoreRequirementsText(Options).Contains('intentionally omitted'));
  Options.IncludeProjectConfigSecrets := True;
  Assert.IsTrue(BackupSensitiveContentIncluded(Options));
  Assert.IsTrue(BackupSensitiveContentWarning(Options).Contains('WARNING'));
  Assert.IsTrue(BackupSensitiveContentWarning(Options).Contains('unencrypted'));
  Assert.IsTrue(BackupSensitiveContentWarning(Options).Contains('project-configuration-credentials'));
end;

procedure TBR06BackupPolicyTests.BR06_T64_ManifestJsonRecordsChoicesAndOmittedCategories;
var
  Manifest: TProjectBackupManifest;
  Json: TJSONObject;
  Options: TBackupOptions;
begin
  Options := DefaultBackupOptions;
  Manifest := Default(TProjectBackupManifest);
  Manifest.ManifestVersion := BackupManifestVersion;
  Manifest.IncludedCategories := BackupIncludedCategoriesTextFor(Options);
  Manifest.ExcludedCategories := BackupExcludedCategoriesTextFor(Options);
  Manifest.PrivateKeyIncluded := Options.IncludePrivateKeys;
  Manifest.SensitiveContentIncluded := BackupSensitiveContentIncluded(Options);
  Manifest.SensitiveContentWarning := BackupSensitiveContentWarning(Options);
  Manifest.RestoreRequirements := BackupRestoreRequirementsText(Options);
  Json := ProjectBackupManifestToJson(Manifest);
  try
    Assert.AreEqual(BackupManifestVersion, Json.GetValue<Integer>('manifestVersion'));
    Assert.IsFalse(Json.GetValue<Boolean>('privateKeyIncluded'));
    Assert.IsFalse(Json.GetValue<Boolean>('sensitiveContentIncluded'));
    Assert.IsTrue(Json.GetValue<string>('excludedCategories').Contains('private-keys'));
    Assert.IsTrue(Json.GetValue<string>('excludedCategories').Contains('project-configuration-credentials'));
    Assert.IsTrue(Json.GetValue<string>('restoreRequirements').Contains('intentionally omitted'));
    Assert.IsTrue(Json.GetValue<string>('sensitiveContentWarning') <> '');
  finally
    Json.Free;
  end;
end;

function UnicodeRootPath: string;
begin
  Result := 'C:\' + Chr($0A97) + Chr($0AC1) + Chr($0A9C) + Chr($0AB0) + Chr($0ABE) + Chr($0AA4) +
    Chr($0020) + Chr($0AAA) + Chr($0ACD) + Chr($0AB0) + Chr($0ACB) + Chr($0A9C) + Chr($0AC7) +
    Chr($0A95) + Chr($0ACD) + Chr($0A9F);
end;

procedure TBR07DPhpConfigArgumentTests.BR07D_T01_AbsoluteAsciiIniPathUnchanged;
var
  Argument: string;
begin
  Assert.IsTrue(TScriptEngine.BuildPhpConfigArgument('C:\UniWamp\config\generated\php.ini', '',
    'C:\UniWamp\www\app', Argument));
  Assert.AreEqual('-c "C:\UniWamp\config\generated\php.ini"', Argument);
end;

procedure TBR07DPhpConfigArgumentTests.BR07D_T02_UnicodeRootUsesRelativeIniFromAppRoot;
var
  Root: string;
  Argument: string;
begin
  Root := UnicodeRootPath + '\uniwamp';
  Assert.IsTrue(TScriptEngine.BuildPhpConfigArgument(Root + '\config\generated\php.ini', '',
    Root, Argument));
  Assert.AreEqual('-c "config\generated\php.ini"', Argument);
end;

procedure TBR07DPhpConfigArgumentTests.BR07D_T03_UnicodeRootUsesRelativeIniFromProjectDirectory;
var
  Root: string;
  Argument: string;
begin
  Root := UnicodeRootPath + '\uniwamp';
  Assert.IsTrue(TScriptEngine.BuildPhpConfigArgument(Root + '\config\generated\php.ini', '',
    Root + '\www\demo', Argument));
  Assert.AreEqual('-c "..\..\config\generated\php.ini"', Argument);
end;

procedure TBR07DPhpConfigArgumentTests.BR07D_T04_UnicodeRootUsesRelativeExtensionDirectory;
var
  Root: string;
  Argument: string;
begin
  Root := UnicodeRootPath + '\uniwamp';
  Assert.IsTrue(TScriptEngine.BuildPhpConfigArgument('', Root + '\runtime\php\php82\ext',
    Root, Argument));
  Assert.AreEqual('-d extension_dir="runtime\php\php82\ext" -d extension=php_openssl.dll', Argument);
end;

procedure TBR07DPhpConfigArgumentTests.BR07D_T05_NonAsciiRelativeIniPathRejected;
var
  Argument: string;
begin
  Assert.IsFalse(TScriptEngine.BuildPhpConfigArgument(
    'C:\UniWamp\config\' + Chr($0A97) + Chr($0AC1) + Chr($0A9C) + Chr($0AB0) + Chr($0ABE) +
    Chr($0AA4) + '\php.ini', '', 'C:\UniWamp\www\app', Argument));
  Assert.AreEqual('', Argument);
end;

procedure TBR07DPhpConfigArgumentTests.BR07D_T06_DifferentDriveRelativePathRejected;
var
  Argument: string;
begin
  Assert.IsFalse(TScriptEngine.BuildPhpConfigArgument(UnicodeRootPath + '\uniwamp\config\generated\php.ini',
    '', 'D:\work\app', Argument));
  Assert.AreEqual('', Argument);
end;

procedure TBR07DPhpConfigArgumentTests.BR07D_T07_RelativePathComparesCommonPrefixCaseInsensitively;
begin
  Assert.AreEqual('..\..\config\generated\php.ini',
    TScriptEngine.RelativePathBetween('c:\uniwamp\www\app', 'C:\uniwamp\config\generated\php.ini'));
end;

initialization
  TDUnitX.RegisterTestFixture(TScriptEngineTests);
  TDUnitX.RegisterTestFixture(TBR07DPhpConfigArgumentTests);
  TDUnitX.RegisterTestFixture(TBR06CredentialTests);
  TDUnitX.RegisterTestFixture(TBR06StructuredArgumentTests);
  TDUnitX.RegisterTestFixture(TBR06RedactionTests);
  TDUnitX.RegisterTestFixture(TBR06HandoffTests);
  TDUnitX.RegisterTestFixture(TBR06BackupPolicyTests);

end.
