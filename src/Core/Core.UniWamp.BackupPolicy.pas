unit Core.UniWamp.BackupPolicy;

interface

uses
  System.SysUtils;

const
  BackupManifestVersion = 2;

type
  TBackupCategory = (bcProjectSource, bcPrivateKey, bcProjectConfigSecret,
    bcDatabaseExport, bcAuthToken, bcSshCredential);

  TBackupOptions = record
    IncludePrivateKeys: Boolean;
    IncludeProjectConfigSecrets: Boolean;
  end;

function DefaultBackupOptions: TBackupOptions;
function BackupCategoryName(const Category: TBackupCategory): string;
function ClassifyBackupPath(const RelativePath: string): TBackupCategory;
function BackupPathIncluded(const RelativePath: string): Boolean;
function BackupPathIncludedWithOptions(const RelativePath: string;
  const Options: TBackupOptions): Boolean;
function BackupIncludedCategoriesText: string;
function BackupExcludedCategoriesText: string;
function BackupIncludedCategoriesTextFor(const Options: TBackupOptions): string;
function BackupExcludedCategoriesTextFor(const Options: TBackupOptions): string;
function BackupSensitiveContentIncluded(const Options: TBackupOptions): Boolean;
function BackupSensitiveContentWarning(const Options: TBackupOptions): string;
function BackupRestoreRequirementsText(const Options: TBackupOptions): string;

implementation

function BackupCategoryName(const Category: TBackupCategory): string;
begin
  case Category of
    bcProjectSource: Result := 'project-source';
    bcPrivateKey: Result := 'private-keys';
    bcProjectConfigSecret: Result := 'project-configuration-credentials';
    bcDatabaseExport: Result := 'database-exports';
    bcAuthToken: Result := 'authentication-tokens';
    bcSshCredential: Result := 'ssh-credentials';
  else
    Result := 'unknown';
  end;
end;

function StartsWithText(const Value, Prefix: string): Boolean;
begin
  Result := (Length(Value) >= Length(Prefix)) and
    SameText(Copy(Value, 1, Length(Prefix)), Prefix);
end;

function SameOrStarts(const Value, Prefix: string): Boolean;
begin
  Result := (Value = Prefix) or StartsWithText(Value, Prefix + '.');
end;

function EndsWithText(const Value, Suffix: string): Boolean;
begin
  Result := (Length(Value) >= Length(Suffix)) and
    SameText(Copy(Value, Length(Value) - Length(Suffix) + 1, Length(Suffix)), Suffix);
end;

function ContainsText(const Value, Fragment: string): Boolean;
begin
  Result := Pos(LowerCase(Fragment), LowerCase(Value)) > 0;
end;

function ClassifyBackupPath(const RelativePath: string): TBackupCategory;
var
  Normalized: string;
  FileName: string;
  LowerPath: string;
begin
  Normalized := StringReplace(Trim(RelativePath), '/', '\', [rfReplaceAll]);
  while (Normalized <> '') and (Normalized[1] = '\') do
    Delete(Normalized, 1, 1);
  FileName := ExtractFileName(Normalized);
  LowerPath := LowerCase(Normalized);
  if StartsWithText(LowerPath, '.ssh\') or (Pos('\.ssh\', LowerPath) > 0) or
     (Pos('ssh', LowerCase(ExtractFileName(Normalized))) > 0) and
     (EndsWithText(FileName, '.ppk') or EndsWithText(FileName, '.pem') or
      LowerPath.StartsWith('id_') or ContainsText(FileName, 'id_rsa')) then
    Exit(bcSshCredential);
  if (EndsWithText(FileName, '.pem') or EndsWithText(FileName, '.key') or
      EndsWithText(FileName, '.pfx') or EndsWithText(FileName, '.p12') or
      EndsWithText(FileName, '.ppk') or EndsWithText(FileName, '.jks') or
      StartsWithText(LowerCase(FileName), 'id_rsa') or
      StartsWithText(LowerCase(FileName), 'id_ed25519') or
      StartsWithText(LowerCase(FileName), 'id_ecdsa')) then
    Exit(bcPrivateKey);
  if (FileName = '.git-credentials') or (LowerCase(FileName) = 'auth.json') or
     (LowerCase(FileName) = 'credentials.json') or EndsWithText(FileName, '.token') or
     (LowerCase(FileName) = '.netrc') then
    Exit(bcAuthToken);
  if (EndsWithText(FileName, '.sql') or EndsWithText(FileName, '.sql.gz') or
      EndsWithText(FileName, '.dump') or EndsWithText(FileName, '.sqlite') or
      EndsWithText(FileName, '.sqlite3') or EndsWithText(FileName, '.db')) then
    Exit(bcDatabaseExport);
  if (LowerCase(FileName) = '.env') or SameOrStarts(LowerCase(FileName), '.env') or
     (LowerCase(FileName) = 'wp-config.php') or
     (LowerCase(FileName) = 'configuration.php') or
     (LowerCase(FileName) = 'settings.php') or
     (LowerCase(FileName) = 'uniwamp.json') or
     (LowerCase(FileName) = '.htpasswd') or EndsWithText(FileName, '.pem') or
     StartsWithText(LowerCase(FileName), 'secrets.') then
    Exit(bcProjectConfigSecret);
  Result := bcProjectSource;
end;

function DefaultBackupOptions: TBackupOptions;
begin
  Result.IncludePrivateKeys := False;
  Result.IncludeProjectConfigSecrets := False;
end;

function BackupPathIncluded(const RelativePath: string): Boolean;
begin
  // Default policy: only non-secret project source is included. Sensitive
  // project configuration, exports, keys, tokens and SSH material are
  // excluded and listed in the manifest so the operator knows what is absent.
  Result := BackupPathIncludedWithOptions(RelativePath, DefaultBackupOptions);
end;

function BackupPathIncludedWithOptions(const RelativePath: string;
  const Options: TBackupOptions): Boolean;
var
  Category: TBackupCategory;
begin
  Category := ClassifyBackupPath(RelativePath);
  case Category of
    bcProjectSource: Result := True;
    bcPrivateKey: Result := Options.IncludePrivateKeys;
    bcProjectConfigSecret: Result := Options.IncludeProjectConfigSecrets;
  else
    Result := False;
  end;
end;

function BackupIncludedCategoriesText: string;
begin
  Result := BackupIncludedCategoriesTextFor(DefaultBackupOptions);
end;

function BackupExcludedCategoriesText: string;
begin
  Result := BackupExcludedCategoriesTextFor(DefaultBackupOptions);
end;

function BackupIncludedCategoriesTextFor(const Options: TBackupOptions): string;
begin
  Result := BackupCategoryName(bcProjectSource);
  if Options.IncludePrivateKeys then
    Result := Result + ', ' + BackupCategoryName(bcPrivateKey);
  if Options.IncludeProjectConfigSecrets then
    Result := Result + ', ' + BackupCategoryName(bcProjectConfigSecret);
end;

function BackupExcludedCategoriesTextFor(const Options: TBackupOptions): string;
begin
  Result := '';
  if not Options.IncludePrivateKeys then
    Result := BackupCategoryName(bcPrivateKey);
  if not Options.IncludeProjectConfigSecrets then
  begin
    if Result <> '' then
      Result := Result + ', ';
    Result := Result + BackupCategoryName(bcProjectConfigSecret);
  end;
  if Result <> '' then
    Result := Result + ', ';
  Result := Result + BackupCategoryName(bcDatabaseExport) + ', ' +
    BackupCategoryName(bcAuthToken) + ', ' +
    BackupCategoryName(bcSshCredential);
end;

function BackupSensitiveContentIncluded(const Options: TBackupOptions): Boolean;
begin
  Result := Options.IncludePrivateKeys or Options.IncludeProjectConfigSecrets;
end;

function BackupSensitiveContentWarning(const Options: TBackupOptions): string;
var
  Included: string;
begin
  if BackupSensitiveContentIncluded(Options) then
  begin
    Included := '';
    if Options.IncludePrivateKeys then
      Included := BackupCategoryName(bcPrivateKey);
    if Options.IncludeProjectConfigSecrets then
    begin
      if Included <> '' then
        Included := Included + ', ';
      Included := Included + BackupCategoryName(bcProjectConfigSecret);
    end;
    Result := 'WARNING: this backup includes sensitive content (' + Included +
      ') in unencrypted form. Store the backup securely.';
  end
  else
    Result := 'Sensitive files are excluded from this backup; nothing in this archive is encrypted.';
end;

function BackupRestoreRequirementsText(const Options: TBackupOptions): string;
var
  Omitted: string;
begin
  Omitted := BackupExcludedCategoriesTextFor(Options);
  Result := 'Database exports are not included; restore databases separately.';
  if not Options.IncludePrivateKeys then
    Result := Result + ' Private keys were intentionally omitted and must be reprovisioned after restore.';
  if not Options.IncludeProjectConfigSecrets then
    Result := Result + ' Project configuration credentials were intentionally omitted; restore them from a secure source.';
  Result := Result + ' Omitted sensitive categories: ' + Omitted + '.';
end;

end.
