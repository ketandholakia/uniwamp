unit Core.UniWamp.TemplateRenderer;

interface

uses
  System.Generics.Collections,
  System.SysUtils,
  Core.UniWamp.Paths;

type
  TTemplateRenderer = class
  private
    class function DefaultApacheTemplate: string; static;
    class function DefaultApacheSslTemplate: string; static;
  public
    class function RenderTemplate(const TemplateText: string;
      const Values: TDictionary<string, string>): string; static;
    class procedure RenderToFile(const TemplateFile, OutputFile: string;
      const Values: TDictionary<string, string>); static;
    class procedure EnsureDefaultTemplates(const Paths: TAppPaths); static;
  end;

implementation

uses
  System.Classes,
  System.IOUtils,
  Core.UniWamp.AtomicFile,
  Core.UniWamp.PortableFiles;

class function TTemplateRenderer.RenderTemplate(const TemplateText: string;
  const Values: TDictionary<string, string>): string;
var
  Pair: TPair<string, string>;
begin
  Result := TemplateText;
  for Pair in Values do
    Result := Result.Replace('{{' + Pair.Key + '}}', Pair.Value, [rfReplaceAll, rfIgnoreCase]);
end;

class procedure TTemplateRenderer.RenderToFile(const TemplateFile, OutputFile: string;
  const Values: TDictionary<string, string>);
var
  TemplateText: string;
begin
  TemplateText := StripUtf8Bom(TFile.ReadAllText(TemplateFile, TEncoding.UTF8));
  AtomicWriteUtf8NoBomFile(OutputFile, RenderTemplate(TemplateText, Values));
end;

class function TTemplateRenderer.DefaultApacheTemplate: string;
begin
  Result :=
    'ServerRoot "{{APACHE_DIR}}"' + sLineBreak +
    'PidFile "{{LOGS_DIR}}\httpd.pid"' + sLineBreak +
    'Listen 127.0.0.1:{{HTTP_PORT}}' + sLineBreak +
    'ServerName {{HOST_NAME}}:{{HTTP_PORT}}' + sLineBreak +
    'DocumentRoot "{{DOCUMENT_ROOT}}"' + sLineBreak +
    '<Directory "{{DOCUMENT_ROOT}}">' + sLineBreak +
    '  AllowOverride All' + sLineBreak +
    '  Require all granted' + sLineBreak +
    '</Directory>' + sLineBreak +
    'Alias /dashboard "{{DASHBOARD_DIR}}"' + sLineBreak +
    '<Directory "{{DASHBOARD_DIR}}">' + sLineBreak +
    '  AllowOverride All' + sLineBreak +
    '  DirectoryIndex index.php index.html' + sLineBreak +
    '  Require ip 127.0.0.1 ::1' + sLineBreak +
    '</Directory>' + sLineBreak +
    'Alias /adminer "{{ADMINER_DIR}}"' + sLineBreak +
    '<Directory "{{ADMINER_DIR}}">' + sLineBreak +
    '  AllowOverride All' + sLineBreak +
    '  DirectoryIndex index.php index.html' + sLineBreak +
    '  Require ip 127.0.0.1 ::1' + sLineBreak +
    '</Directory>' + sLineBreak +
    '{{APACHE_MODULE_LINES}}' + sLineBreak +
    'LoadModule {{PHP_MODULE_NAME}} "{{PHP_MODULE}}"' + sLineBreak +
    'AddType application/x-httpd-php .php' + sLineBreak +
    'PHPIniDir "{{GENERATED_DIR}}"' + sLineBreak +
    'ErrorLog "{{LOGS_DIR}}\apache-error.log"' + sLineBreak +
    'CustomLog "{{LOGS_DIR}}\apache-access.log" common' + sLineBreak +
    'IncludeOptional "{{GENERATED_DIR}}\httpd-vhosts.conf"' + sLineBreak +
    '{{SSL_INCLUDE}}';
end;

class function TTemplateRenderer.DefaultApacheSslTemplate: string;
begin
  Result :=
    'Listen 127.0.0.1:{{HTTPS_PORT}}' + sLineBreak +
    '<VirtualHost _default_:{{HTTPS_PORT}}>' + sLineBreak +
    '  DocumentRoot "{{DOCUMENT_ROOT}}"' + sLineBreak +
    '  ServerName {{HOST_NAME}}:{{HTTPS_PORT}}' + sLineBreak +
    '  <Directory "{{DOCUMENT_ROOT}}">' + sLineBreak +
    '    AllowOverride All' + sLineBreak +
    '    DirectoryIndex index.php index.html' + sLineBreak +
    '    Require all granted' + sLineBreak +
    '  </Directory>' + sLineBreak +
    '  SSLEngine on' + sLineBreak +
    '  SSLCertificateFile "{{SSL_CERT_FILE}}"' + sLineBreak +
    '  SSLCertificateKeyFile "{{SSL_KEY_FILE}}"' + sLineBreak +
    '  ErrorLog "{{LOGS_DIR}}\apache-ssl-error.log"' + sLineBreak +
    '  CustomLog "{{LOGS_DIR}}\apache-ssl-access.log" common' + sLineBreak +
    '</VirtualHost>';
end;

class procedure TTemplateRenderer.EnsureDefaultTemplates(const Paths: TAppPaths);
var
  PhpTemplateText: string;
  ApacheTemplateText: string;
begin
  // Default templates are UTF-8 without a BOM. Legacy templates that still carry
  // a UTF-8 BOM are stripped by RenderToFile before rendering.
  if not FileExists(Paths.ApacheTemplateFile) then
    AtomicWriteUtf8NoBomFile(Paths.ApacheTemplateFile, DefaultApacheTemplate);

  // Migrate any existing template - including ones from before this fix - that is
  // missing the module-line marker or is still bound to every network interface.
  if FileExists(Paths.ApacheTemplateFile) then
  begin
    ApacheTemplateText := TFile.ReadAllText(Paths.ApacheTemplateFile, TEncoding.UTF8);
    if (Pos('{{APACHE_MODULE_LINES}}', ApacheTemplateText) = 0) or
       (Pos('Listen 127.0.0.1:{{HTTP_PORT}}', ApacheTemplateText) = 0) then
      AtomicWriteUtf8NoBomFile(Paths.ApacheTemplateFile, DefaultApacheTemplate)
    // Earlier fallback templates hardcoded the PHP 8 module name.
    else if Pos('LoadModule php_module "{{PHP_MODULE}}"', ApacheTemplateText) > 0 then
      AtomicWriteUtf8NoBomFile(Paths.ApacheTemplateFile,
        StringReplace(StripUtf8Bom(ApacheTemplateText), 'LoadModule php_module "{{PHP_MODULE}}"',
          'LoadModule {{PHP_MODULE_NAME}} "{{PHP_MODULE}}"', [rfReplaceAll]));
  end;

  if not FileExists(Paths.ApacheSslTemplateFile) then
    AtomicWriteUtf8NoBomFile(Paths.ApacheSslTemplateFile, DefaultApacheSslTemplate)
  else if Pos('Listen 127.0.0.1:{{HTTPS_PORT}}',
    TFile.ReadAllText(Paths.ApacheSslTemplateFile, TEncoding.UTF8)) = 0 then
    AtomicWriteUtf8NoBomFile(Paths.ApacheSslTemplateFile, DefaultApacheSslTemplate);

  if not FileExists(Paths.ApacheVHostsTemplateFile) then
    AtomicWriteUtf8NoBomFile(Paths.ApacheVHostsTemplateFile,
      '# Managed by UniWamp' + sLineBreak +
      '{{VHOSTS}}');

  if not FileExists(Paths.VHostIndexTemplateFile) then
    AtomicWriteUtf8NoBomFile(Paths.VHostIndexTemplateFile,
      '<!doctype html>' + sLineBreak +
      '<html><head><meta charset="utf-8"><title>{{ServerName}}</title></head>' + sLineBreak +
      '<body><h1>{{ServerName}} is ready</h1><p>Document root: {{DocumentRoot}}</p><p>Created: {{Timestamp}}</p></body></html>');

  if not FileExists(Paths.MariaDbTemplateFile) then
    AtomicWriteUtf8NoBomFile(Paths.MariaDbTemplateFile,
      '[mysqld]' + sLineBreak +
      'port={{DB_PORT}}' + sLineBreak +
      'basedir={{MARIADB_DIR}}' + sLineBreak +
      'datadir={{MARIADB_DATA_DIR}}' + sLineBreak +
      'socket={{MARIADB_SOCKET_FILE}}' + sLineBreak +
      'pid-file={{MARIADB_PID_FILE}}' + sLineBreak +
      'log-error={{MARIADB_LOG_ERROR_FILE}}' + sLineBreak +
      'tmpdir={{TMP_DIR}}');

  if FileExists(Paths.PhpTemplateFile) then
    PhpTemplateText := TFile.ReadAllText(Paths.PhpTemplateFile, TEncoding.UTF8)
  else
    PhpTemplateText := '';

  if (PhpTemplateText = '') or
     (Pos('{{PHP_EXTENSION_LINES}}', PhpTemplateText) = 0) or
     (Pos('{{ERROR_REPORTING}}', PhpTemplateText) = 0) or
     (Pos('session.save_path=', PhpTemplateText) = 0) then
    AtomicWriteUtf8NoBomFile(Paths.PhpTemplateFile,
      '[PHP]' + sLineBreak +
      'display_errors={{DISPLAY_ERRORS}}' + sLineBreak +
      'error_reporting={{ERROR_REPORTING}}' + sLineBreak +
      'log_errors={{LOG_ERRORS}}' + sLineBreak +
      'short_open_tag={{SHORT_OPEN_TAG}}' + sLineBreak +
      'expose_php={{EXPOSE_PHP}}' + sLineBreak +
      'memory_limit={{MEMORY_LIMIT}}' + sLineBreak +
      'upload_max_filesize={{UPLOAD_MAX_FILESIZE}}' + sLineBreak +
      'post_max_size={{POST_MAX_SIZE}}' + sLineBreak +
      'max_execution_time={{MAX_EXECUTION_TIME}}' + sLineBreak +
      'max_input_vars={{MAX_INPUT_VARS}}' + sLineBreak +
      'extension_dir="{{PHP_EXT_DIR}}"' + sLineBreak +
      '{{PHP_EXTENSION_LINES}}' + sLineBreak +
      'upload_tmp_dir="{{TMP_DIR}}"' + sLineBreak +
      'sys_temp_dir="{{TMP_DIR}}"' + sLineBreak +
      'session.save_path="{{TMP_DIR}}/sessions"' + sLineBreak +
      'error_log="{{LOGS_DIR}}\php-error.log"');
end;

end.
