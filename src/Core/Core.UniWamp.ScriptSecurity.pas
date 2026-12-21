unit Core.UniWamp.ScriptSecurity;

interface

uses
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  System.SysUtils;

type
  TSecretRegistry = class
  public
    class procedure RegisterSecret(const Secret: string); static;
    class procedure ForgetSecret(const Secret: string); static;
    class procedure ClearSecrets; static;
    class function SecretCount: Integer; static;
  end;

  TDiagnosticRedactor = class
  private
    FPending: string;
  public
    procedure Reset;
    function Push(const Chunk: string): string;
    function Flush: string;
  end;

  TCredentialChannel = (ccNone, ccStdinPrompt, ccUnsupported);

  TScriptArgumentError = (saeNone, saeUnresolvedPlaceholder, saeCredentialInArguments,
    saeUnterminatedQuote, saeControlCharacter, saeEmptyProgram);

  TStructuredArguments = class
  public
    class function QuoteArgument(const Value: string): string; static;
    class function SplitTemplate(const Template: string; out Items: TArray<string>;
      out Error: string): Boolean; static;
    class function ContainsCredentialPlaceholder(const Template: string): Boolean; static;
    class function Build(const Template: string; out CommandLine: string;
      out Error: string): Boolean; static;
  end;

  TAdminCredentialHandoff = class
  private
    FSecret: string;
    FRevealed: Boolean;
    FCleared: Boolean;
  public
    procedure SetCredential(const Value: string);
    function MaskedText: string;
    function Reveal(out Value: string): Boolean;
    procedure Hide;
    procedure Clear;
    procedure CopyToClipboardDisabled;
    property IsSet: Boolean read FCleared;
    property IsRevealed: Boolean read FRevealed;
  end;

function RedactSensitiveValue(const Text: string): string;
function IsSensitiveKeyName(const Name: string): Boolean;
function ContainsCredentialToken(const Text: string): Boolean;

implementation

uses
  Winapi.Windows;

const
  MaxPendingChars = 65536;
  PlaceholderRedacted = '[redacted]';

var
  GSecretsLock: TCriticalSection;
  GSecrets: TStringList;

procedure EnsureSecretRegistry;
begin
  if not Assigned(GSecretsLock) then
  begin
    GSecretsLock := TCriticalSection.Create;
    GSecrets := TStringList.Create;
    GSecrets.CaseSensitive := True;
    GSecrets.Sorted := False;
    GSecrets.Duplicates := dupIgnore;
  end;
end;

class procedure TSecretRegistry.RegisterSecret(const Secret: string);
begin
  if Length(Secret) < 4 then
    Exit;
  EnsureSecretRegistry;
  GSecretsLock.Acquire;
  try
    if GSecrets.IndexOf(Secret) < 0 then
      GSecrets.Add(Secret);
  finally
    GSecretsLock.Release;
  end;
end;

class procedure TSecretRegistry.ForgetSecret(const Secret: string);
begin
  EnsureSecretRegistry;
  GSecretsLock.Acquire;
  try
    if GSecrets.IndexOf(Secret) >= 0 then
      GSecrets.Delete(GSecrets.IndexOf(Secret));
  finally
    GSecretsLock.Release;
  end;
end;

class procedure TSecretRegistry.ClearSecrets;
begin
  EnsureSecretRegistry;
  GSecretsLock.Acquire;
  try
    GSecrets.Clear;
  finally
    GSecretsLock.Release;
  end;
end;

class function TSecretRegistry.SecretCount: Integer;
begin
  EnsureSecretRegistry;
  GSecretsLock.Acquire;
  try
    Result := GSecrets.Count;
  finally
    GSecretsLock.Release;
  end;
end;

function IsSensitiveKeyName(const Name: string): Boolean;
const
  ExactNames: array[0..16] of string = (
    'password', 'passwd', 'pwd', 'pass', 'pass64', 'secret', 'token',
    'apikey', 'accesskey', 'accesstoken', 'refreshtoken', 'authtoken',
    'credential', 'credentials', 'privatekey', 'clientsecret', 'authorization');
  Fragments: array[0..10] of string = (
    'password', 'passwd', 'pass64', 'secret', 'token', 'apikey',
    'accesskey', 'credential', 'privatekey', 'authkey', 'bearer');
var
  Normalized: string;
  I: Integer;
begin
  Normalized := LowerCase(Trim(Name));
  Normalized := StringReplace(Normalized, '_', '', [rfReplaceAll]);
  Normalized := StringReplace(Normalized, '-', '', [rfReplaceAll]);
  Normalized := StringReplace(Normalized, ' ', '', [rfReplaceAll]);
  if Normalized = '' then
    Exit(False);
  for I := Low(ExactNames) to High(ExactNames) do
    if Normalized = ExactNames[I] then
      Exit(True);
  for I := Low(Fragments) to High(Fragments) do
    if Pos(Fragments[I], Normalized) > 0 then
      Exit(True);
  if (Pos('key', Normalized) > 0) and (Normalized <> 'keyboard') and
     ((Normalized = 'key') or (Pos('api', Normalized) > 0) or
      (Pos('secret', Normalized) > 0) or (Pos('private', Normalized) > 0) or
      (Pos('access', Normalized) > 0)) then
    Exit(True);
  Result := False;
end;

function ContainsCredentialToken(const Text: string): Boolean;
const
  Tokens: array[0..7] of string = (
    'dbpassword', 'adminpassword', 'rootpassword', 'password',
    'pass64', 'secret', 'token', 'apikey');
var
  I: Integer;
begin
  for I := Low(Tokens) to High(Tokens) do
    if Pos('${' + Tokens[I] + '}', LowerCase(Text)) > 0 then
      Exit(True);
  Result := False;
end;

procedure ReplaceTokenAfterScheme(var Text: string; const Scheme: string);
var
  Haystack: string;
  AtPos, EndPos: Integer;
begin
  AtPos := Pos(Scheme, LowerCase(Text));
  while AtPos > 0 do
  begin
    EndPos := AtPos + Length(Scheme);
    while (EndPos <= Length(Text)) and not (Text[EndPos] in [' ', #9, #13, #10, '"', '''', ',', ';', '}']) do
      Inc(EndPos);
    if EndPos > AtPos + Length(Scheme) then
    begin
      Delete(Text, AtPos + Length(Scheme), EndPos - AtPos - Length(Scheme));
      Insert(PlaceholderRedacted, Text, AtPos + Length(Scheme));
      AtPos := Pos(Scheme, LowerCase(Text), AtPos + Length(Scheme) + Length(PlaceholderRedacted));
    end
    else
      AtPos := Pos(Scheme, LowerCase(Text), AtPos + Length(Scheme));
  end;
end;

procedure ReplaceAllSensitiveValues(var Text: string; const Key: string);
var
  Haystack, Needle: string;
  SearchFrom, StartPos, EndPos, KeyEnd: Integer;
  PrefixChar: Char;
  RequireAssign: Boolean;
begin
  Needle := LowerCase(Key);
  RequireAssign := SameText(Key, 'pass');
  SearchFrom := 1;
  while True do
  begin
    Haystack := LowerCase(Text);
    StartPos := Pos(Needle, Haystack, SearchFrom);
    if StartPos = 0 then
      Break;
    // Key must begin at a token boundary.
    if (StartPos > 1) and (Text[StartPos - 1] in ['A'..'Z', 'a'..'z', '0'..'9', '_']) then
    begin
      SearchFrom := StartPos + 1;
      Continue;
    end;
    KeyEnd := StartPos + Length(Key);
    if (KeyEnd <= Length(Text)) and (Text[KeyEnd] in ['A'..'Z', 'a'..'z', '0'..'9', '_']) then
    begin
      SearchFrom := StartPos + 1;
      Continue;
    end;
    EndPos := KeyEnd;
    PrefixChar := #0;
    if (EndPos <= Length(Text)) and (Text[EndPos] = '"') then
      Inc(EndPos);
    if (EndPos <= Length(Text)) and (Text[EndPos] in [':', '=', ' ', #9]) then
    begin
      while (EndPos <= Length(Text)) and (Text[EndPos] in [' ', #9]) do
        Inc(EndPos);
      if (EndPos <= Length(Text)) and (Text[EndPos] in [':', '=']) then
      begin
        Inc(EndPos);
        while (EndPos <= Length(Text)) and (Text[EndPos] in [' ', #9]) do
          Inc(EndPos);
      end
      else if RequireAssign then
      begin
        SearchFrom := KeyEnd;
        Continue;
      end;
    end
    else
    begin
      SearchFrom := KeyEnd;
      Continue;
    end;
    if (EndPos <= Length(Text)) and (Text[EndPos] in ['"', '''']) then
    begin
      PrefixChar := Text[EndPos];
      Inc(EndPos);
    end;
    StartPos := EndPos;
    while (EndPos <= Length(Text)) do
    begin
      if PrefixChar <> #0 then
      begin
        if Text[EndPos] = PrefixChar then
          Break;
        if not (Text[EndPos] in [#13, #10]) then
          Inc(EndPos)
        else
          Break;
      end
      else
      begin
        if Text[EndPos] in [' ', #9, #13, #10, ';', '&', ',', '}', ']', '"', ''''] then
          Break;
        Inc(EndPos);
      end;
    end;
    if EndPos > StartPos then
    begin
      Delete(Text, StartPos, EndPos - StartPos);
      Insert(PlaceholderRedacted, Text, StartPos);
      SearchFrom := StartPos + Length(PlaceholderRedacted);
    end
    else
      SearchFrom := EndPos + 1;
  end;
end;

function RedactUrlUserInfo(const Text: string): string;
var
  I, SchemeStart, SlashPos, AtPos, ColonPos: Integer;
begin
  Result := Text;
  I := 1;
  while I <= Length(Result) - 3 do
  begin
    if (Result[I] = ':') and (Result[I + 1] = '/') and (Result[I + 2] = '/') then
    begin
      SchemeStart := I - 1;
      while (SchemeStart >= 1) and (Result[SchemeStart] in ['A'..'Z', 'a'..'z',
        '0'..'9', '+', '-', '.']) do
        Dec(SchemeStart);
      if SchemeStart >= I - 12 then
      begin
        SlashPos := I + 3;
        AtPos := SlashPos;
        while (AtPos <= Length(Result)) and not (Result[AtPos] in ['/', '?', '#', ' ',
          #9, #13, #10, '"', '''', '}', ']', ')']) do
        begin
          if Result[AtPos] = '@' then
            Break;
          Inc(AtPos);
        end;
        if (AtPos <= Length(Result)) and (Result[AtPos] = '@') then
        begin
          ColonPos := SlashPos;
          while (ColonPos < AtPos) and (Result[ColonPos] <> ':') do
            Inc(ColonPos);
          if ColonPos < AtPos then
          begin
            Delete(Result, ColonPos + 1, AtPos - ColonPos - 1);
            Insert(PlaceholderRedacted, Result, ColonPos + 1);
            I := ColonPos + Length(PlaceholderRedacted) + 1;
            Continue;
          end;
        end;
      end;
    end;
    Inc(I);
  end;
end;

function RedactSensitiveValue(const Text: string): string;
const
  Keys: array[0..14] of string = (
    'db_password', 'dbpassword', 'admin_password', 'adminpassword',
    'root_password', 'rootpassword', 'password', 'passwd', 'pass64',
    'access_token', 'refresh_token', 'api_key', 'apikey', 'authorization',
    'client_secret');
  ExtraKeys: array[0..3] of string = ('pass', 'secret', 'token', 'pwd');
var
  I: Integer;
  LocalSecrets: TArray<string>;
  J: Integer;
  TmpSecret: string;
begin
  Result := Text;
  if Result = '' then
    Exit;
  // Replace scheme tokens before redacting the Authorization key so the
  // credential following Bearer/Basic does not survive as an orphaned token.
  ReplaceTokenAfterScheme(Result, 'bearer ');
  ReplaceTokenAfterScheme(Result, 'basic ');
  ReplaceAllSensitiveValues(Result, 'authorization');
  for I := Low(Keys) to High(Keys) do
    ReplaceAllSensitiveValues(Result, Keys[I]);
  for I := Low(ExtraKeys) to High(ExtraKeys) do
    ReplaceAllSensitiveValues(Result, ExtraKeys[I]);
  Result := RedactUrlUserInfo(Result);
  // Exact registered secret values (longest first to avoid partial leakage).
  EnsureSecretRegistry;
  GSecretsLock.Acquire;
  try
    LocalSecrets := GSecrets.ToStringArray;
  finally
    GSecretsLock.Release;
  end;
  // Sort longest first (simple insertion sort on the small registry).
  for I := 0 to High(LocalSecrets) - 1 do
    for J := I + 1 to High(LocalSecrets) do
      if Length(LocalSecrets[J]) > Length(LocalSecrets[I]) then
      begin
        TmpSecret := LocalSecrets[I];
        LocalSecrets[I] := LocalSecrets[J];
        LocalSecrets[J] := TmpSecret;
      end;
  for I := 0 to High(LocalSecrets) do
    if Length(LocalSecrets[I]) >= 4 then
      Result := StringReplace(Result, LocalSecrets[I], PlaceholderRedacted, [rfReplaceAll]);
end;

procedure TDiagnosticRedactor.Reset;
begin
  FPending := '';
end;

function TDiagnosticRedactor.Push(const Chunk: string): string;
var
  CompleteEnd, LineEnd: Integer;
  Piece: string;
begin
  if Chunk = '' then
    Exit('');
  FPending := FPending + Chunk;
  Result := '';
  CompleteEnd := 0;
  // Emit complete lines only; keeps redaction bounded per line.
  for LineEnd := Length(FPending) downto 1 do
    if FPending[LineEnd] = #10 then
    begin
      CompleteEnd := LineEnd;
      Break;
    end;
  if CompleteEnd > 0 then
  begin
    Piece := Copy(FPending, 1, CompleteEnd);
    Delete(FPending, 1, CompleteEnd);
    Result := RedactSensitiveValue(Piece);
  end;
  if Length(FPending) > MaxPendingChars then
  begin
    Piece := Copy(FPending, 1, Length(FPending) - 1024);
    Delete(FPending, 1, Length(FPending) - 1024);
    Result := Result + RedactSensitiveValue(Piece);
  end;
end;

function TDiagnosticRedactor.Flush: string;
begin
  Result := RedactSensitiveValue(FPending);
  FPending := '';
end;

class function TStructuredArguments.QuoteArgument(const Value: string): string;
var
  I, Backslashes: Integer;
  NeedsQuotes: Boolean;
begin
  if Value = '' then
    Exit('""');
  NeedsQuotes := False;
  for I := 1 to Length(Value) do
    if Value[I] in [' ', #9, '"', #10, #13] then
    begin
      NeedsQuotes := True;
      Break;
    end;
  if (not NeedsQuotes) and (Value[Length(Value)] = '\') then
    NeedsQuotes := True;
  if not NeedsQuotes then
    Exit(Value);
  Result := '"';
  Backslashes := 0;
  for I := 1 to Length(Value) do
  begin
    if Value[I] = '\' then
      Inc(Backslashes)
    else if Value[I] = '"' then
    begin
      Result := Result + StringOfChar('\', Backslashes * 2 + 1) + '"';
      Backslashes := 0;
    end
    else
    begin
      if Backslashes > 0 then
      begin
        Result := Result + StringOfChar('\', Backslashes);
        Backslashes := 0;
      end;
      Result := Result + Value[I];
    end;
  end;
  if Backslashes > 0 then
    Result := Result + StringOfChar('\', Backslashes * 2);
  Result := Result + '"';
end;

class function TStructuredArguments.SplitTemplate(const Template: string;
  out Items: TArray<string>; out Error: string): Boolean;
var
  Current: string;
  I: Integer;
  InQuote: Boolean;
  Count: Integer;
  Ch: Char;
begin
  Result := False;
  Error := '';
  SetLength(Items, 0);
  Current := '';
  InQuote := False;
  Count := 0;
  for I := 1 to Length(Template) do
  begin
    Ch := Template[I];
    if Ch in [#0, #10, #13] then
    begin
      Error := 'Argument template contains a control character.';
      Exit;
    end;
    if Ch = '"' then
    begin
      InQuote := not InQuote;
      Continue;
    end;
    if InQuote then
    begin
      Current := Current + Ch;
      Continue;
    end;
    if Ch in [' ', #9] then
    begin
      if (Current <> '') or (Count > 0) and (Length(Current) > 0) then
      begin
        if Current <> '' then
        begin
          Inc(Count);
          SetLength(Items, Count);
          Items[Count - 1] := Current;
          Current := '';
        end;
      end;
      Continue;
    end;
    Current := Current + Ch;
  end;
  if InQuote then
  begin
    Error := 'Argument template contains an unterminated quote.';
    Exit;
  end;
  if Current <> '' then
  begin
    SetLength(Items, Length(Items) + 1);
    Items[High(Items)] := Current;
  end;
  Result := True;
end;

class function TStructuredArguments.ContainsCredentialPlaceholder(const Template: string): Boolean;
begin
  Result := ContainsCredentialToken(Template);
end;

class function TStructuredArguments.Build(const Template: string;
  out CommandLine: string; out Error: string): Boolean;
var
  Parts: TArray<string>;
  I: Integer;
  Index: Integer;
begin
  CommandLine := '';
  Error := '';
  if Trim(Template) = '' then
    Exit(True);
  if not SplitTemplate(Template, Parts, Error) then
    Exit(False);
  for I := Low(Parts) to High(Parts) do
  begin
    Index := Pos('${', Parts[I]);
    if Index > 0 then
    begin
      Error := Format('Unresolved placeholder in argument %d.', [I + 1]);
      Exit(False);
    end;
    if ContainsCredentialToken(Parts[I]) then
    begin
      Error := Format('Credential placeholder refused in child-process argument %d.', [I + 1]);
      Exit(False);
    end;
    CommandLine := Trim(CommandLine + ' ' + QuoteArgument(Parts[I]));
  end;
  Result := True;
end;

procedure TAdminCredentialHandoff.SetCredential(const Value: string);
begin
  FSecret := Value;
  FRevealed := False;
  FCleared := Value <> '';
  if Value <> '' then
    TSecretRegistry.RegisterSecret(Value);
end;

function TAdminCredentialHandoff.MaskedText: string;
begin
  if FCleared then
    Result := '******** (hidden)'
  else
    Result := '(no credential)';
end;

function TAdminCredentialHandoff.Reveal(out Value: string): Boolean;
begin
  Value := FSecret;
  FRevealed := FCleared and (FSecret <> '');
  Result := FRevealed;
end;

procedure TAdminCredentialHandoff.Hide;
begin
  FRevealed := False;
end;

procedure TAdminCredentialHandoff.Clear;
begin
  if FSecret <> '' then
    TSecretRegistry.ForgetSecret(FSecret);
  FSecret := '';
  FRevealed := False;
  FCleared := False;
end;

procedure TAdminCredentialHandoff.CopyToClipboardDisabled;
begin
  // Deliberately does nothing: the handoff never populates the clipboard or
  // persists the secret to disk.
end;

initialization
  EnsureSecretRegistry;

finalization
  GSecrets.Free;
  GSecretsLock.Free;

end.
