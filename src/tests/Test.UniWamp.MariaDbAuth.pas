unit Test.UniWamp.MariaDbAuth;

interface

uses
  System.Generics.Collections,
  Winapi.Windows,
  DUnitX.TestFramework,
  Core.UniWamp.Paths,
  Core.UniWamp.ServiceLifecycle,
  UniWamp.TestIsolation;

type
  [TestFixture]
  TMariaDbAuthTests = class
  private
    FPaths: TAppPaths;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure TestCreateMariaDbDefaultsExtraFile_WritesPasswordAndDeletesCleanly;
    [Test]
    procedure TestPrependDefaultsExtraFileArg_PrefixesArguments;
    [Test]
    procedure TestBuildAlterRootPasswordSqlQuotesAndEscapes;
    [Test]
    procedure TestBuildMariaDbShutdownArgsUsesDefaultsFile;
    [Test]
    procedure TestCleanupStaleMariaDbCredentialFiles;
  end;

implementation

uses
  System.SysUtils,
  System.IOUtils,
  Core.UniWamp.MariaDbAuth;

procedure TMariaDbAuthTests.Setup;
var
  TempDir: string;
begin
  TempDir := TPath.Combine(TPath.GetTempPath,
    'UniWampMariaDbAuthTests-' + Copy(StringReplace(TGuid.NewGuid.ToString, '-', '', [rfReplaceAll]), 2, 16));
  if TDirectory.Exists(TempDir) then
    TDirectory.Delete(TempDir, True);
  TDirectory.CreateDirectory(TempDir);
  FPaths.AppRoot := TempDir;
  FPaths.TmpDir := TPath.Combine(TempDir, 'tmp');
end;

procedure TMariaDbAuthTests.TearDown;
begin
  if (FPaths.AppRoot <> '') and TDirectory.Exists(FPaths.AppRoot) then
    TDirectory.Delete(FPaths.AppRoot, True);
end;

procedure TMariaDbAuthTests.TestCreateMariaDbDefaultsExtraFile_WritesPasswordAndDeletesCleanly;
var
  FileName: string;
  ErrorMessage: string;
  Contents: string;
begin
  Assert.IsTrue(CreateMariaDbDefaultsExtraFile(FPaths, 'p@ss"word', FileName, ErrorMessage),
    ErrorMessage);
  Assert.IsTrue(FileExists(FileName), 'Defaults file should be created.');
  Contents := TFile.ReadAllText(FileName, TEncoding.ASCII);
  Assert.Contains(Contents, '[client]', 'Defaults file should contain a client section.');
  Assert.Contains(Contents, 'password="p@ss\"word"', 'Password should be quoted and escaped.');

  DeleteMariaDbDefaultsExtraFile(FileName);
  Assert.IsFalse(FileExists(FileName), 'Defaults file should be deleted after cleanup.');
end;

procedure TMariaDbAuthTests.TestPrependDefaultsExtraFileArg_PrefixesArguments;
var
  Arguments: string;
begin
  Arguments := PrependDefaultsExtraFileArg('C:\temp\client.cnf', '--protocol=tcp -uroot');
  Assert.Contains(Arguments, '--defaults-extra-file="C:\temp\client.cnf"',
    'Defaults file argument should be inserted.');
  Assert.Contains(Arguments, '--protocol=tcp -uroot',
    'Original arguments should be preserved.');
end;

procedure TMariaDbAuthTests.TestCleanupStaleMariaDbCredentialFiles;
var
  OldFile, FreshFile, UnrelatedFile: string;
  OldTime: TDateTime;
begin
  TDirectory.CreateDirectory(FPaths.TmpDir);
  OldFile := TPath.Combine(FPaths.TmpDir, 'mariadb-auth-old.cnf');
  FreshFile := TPath.Combine(FPaths.TmpDir, 'mariadb-auth-fresh.cnf');
  UnrelatedFile := TPath.Combine(FPaths.TmpDir, 'other-old.cnf');
  TFile.WriteAllText(OldFile, '[client]' + sLineBreak + 'password="old"', TEncoding.ASCII);
  TFile.WriteAllText(FreshFile, '[client]' + sLineBreak + 'password="fresh"', TEncoding.ASCII);
  TFile.WriteAllText(UnrelatedFile, '[client]', TEncoding.ASCII);
  OldTime := Now - 2;
  TFile.SetLastWriteTime(OldFile, OldTime);
  TFile.SetLastWriteTime(UnrelatedFile, OldTime);

  Assert.AreEqual(1, CleanupStaleMariaDbCredentialFiles(FPaths.TmpDir, 24 * 60 * 60),
    'Only stale credential files should be removed.');
  Assert.IsFalse(TFile.Exists(OldFile), 'Stale credential file should be removed.');
  Assert.IsTrue(TFile.Exists(FreshFile), 'Fresh credential file must be kept.');
  Assert.IsTrue(TFile.Exists(UnrelatedFile), 'Unrelated files must be kept.');
  Assert.AreEqual(0, CleanupStaleMariaDbCredentialFiles('', 0),
    'Empty temp directory must be a no-op.');
end;

procedure TMariaDbAuthTests.TestBuildAlterRootPasswordSqlQuotesAndEscapes;
var
  Sql: string;
begin
  Sql := BuildAlterRootPasswordSql('secret');
  Assert.AreEqual('ALTER USER ''root''@''localhost'' IDENTIFIED BY ''secret'';', Sql);
  Assert.AreEqual(0, Pos('PASSWORD(', Sql),
    'Deprecated PASSWORD() function must not be used.');

  // A single quote in the password must be doubled for SQL.
  Assert.Contains(BuildAlterRootPasswordSql('o''brien'), '''o''''brien'';',
    'Single quotes in the password must be escaped.');

  // Backslash is an escape character in MariaDB's default SQL mode and must be doubled.
  Assert.AreEqual('ALTER USER ''root''@''localhost'' IDENTIFIED BY ''a\\b'';',
    BuildAlterRootPasswordSql('a\b'),
    'Backslashes in the password must be escaped.');
end;

procedure TMariaDbAuthTests.TestBuildMariaDbShutdownArgsUsesDefaultsFile;
var
  Arguments: string;
begin
  Arguments := BuildMariaDbShutdownArgs('C:\temp\client.cnf', 3307);
  Assert.Contains(Arguments, '--defaults-extra-file="C:\temp\client.cnf"',
    'Stored credentials must be passed for the graceful shutdown.');
  Assert.Contains(Arguments, '--user=root shutdown',
    'Shutdown arguments must request a server shutdown.');

  Arguments := BuildMariaDbShutdownArgs('', 3307);
  Assert.AreEqual(0, Pos('--defaults-extra-file', Arguments),
    'No credentials file argument when no defaults file is available.');
  Assert.Contains(Arguments, '--port=3307', 'Database port must be included.');
end;

initialization
  TDUnitX.RegisterTestFixture(TMariaDbAuthTests);

end.
