<?php
declare(strict_types=1);

/**
 * BR07 dashboard verification script.
 *
 * Usage: <php> scripts/verify-br07-dashboard.php
 *
 * Discovers every PHP runtime under runtime/php/php*\php.exe, determines the installed
 * versions with the executables themselves, lints every dashboard PHP file in each
 * runtime and executes the functional suite in an isolated subprocess per runtime.
 * Every runtime worker uses a unique disposable fixture root under the system temp
 * directory and loopback-only PHP built-in servers. No user project configuration,
 * database data directory or production service is used or modified.
 *
 * Canonical checks (reported once):
 *   BR07-T46 PHP 7.4 syntax
 *   BR07-T47 PHP 7.4 modules page
 *   BR07-T48 PHP 7.4 filtered projects page
 *   BR07-T49 Available PHP 8.x compatibility
 *   BR07-T50 String helper edge cases
 *   BR07-T51 Valid dashboard JSON response
 *   BR07-T52 Read-only endpoint enforcement
 *   BR07-T53 HTML escaping
 *   BR07-T54 Foreign listener classification
 *   BR07-T55 Stale runtime marker handling
 *   BR07-T56 Missing log handling
 *   BR07-T57 Bounded large log reading
 *   BR07-T58 Multibyte log handling
 *   BR07-T59 Unauthorized log source rejection
 *   BR07-T60 Credential-free diagnostics
 *
 * Worker mode: --worker (started once per discovered runtime by the main process).
 *
 * Exit codes: 0 = all mandatory checks passed (DEFERRED runtime gaps are reported),
 *             1 = at least one functional failure,
 *             2 = qualification gap (no PHP runtime could be executed).
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit(2);
}

error_reporting(E_ALL);
ini_set('display_errors', '0');

$br07RepoRoot = dirname(__DIR__);
$br07DashboardDir = $br07RepoRoot . DIRECTORY_SEPARATOR . 'home' . DIRECTORY_SEPARATOR . 'dashboard';
$br07WorkerIds = [
    'BR07-T47', 'BR07-T48', 'BR07-T50', 'BR07-T51', 'BR07-T52', 'BR07-T53',
    'BR07-T54', 'BR07-T55', 'BR07-T56', 'BR07-T57', 'BR07-T58', 'BR07-T59',
    'BR07-T60',
];

if (isset($argv[1]) && $argv[1] === '--worker') {
    exit(br07WorkerMain($br07RepoRoot, $br07DashboardDir, $br07WorkerIds));
}

exit(br07Main($br07RepoRoot, $br07DashboardDir, $br07WorkerIds));

// ---------------------------------------------------------------------------
// Shared helpers
// ---------------------------------------------------------------------------

function br07SingleLine(string $value): string
{
    return trim((string) preg_replace('/\s+/', ' ', $value));
}

function br07Slot(string $exe): string
{
    return basename(dirname($exe));
}

function br07DiscoverRuntimes(string $repoRoot): array
{
    $paths = glob($repoRoot . DIRECTORY_SEPARATOR . 'runtime' . DIRECTORY_SEPARATOR . 'php' . DIRECTORY_SEPARATOR . 'php*' . DIRECTORY_SEPARATOR . 'php.exe') ?: [];
    sort($paths);
    return array_values($paths);
}

function br07RunProcess(array $command, string $cwd, int $timeoutSeconds): array
{
    $result = [
        'exitCode' => 1,
        'stdout' => '',
        'stderr' => '',
        'timedOut' => false,
        'launchError' => '',
    ];
    $descriptors = [
        0 => ['pipe', 'r'],
        1 => ['pipe', 'w'],
        2 => ['pipe', 'w'],
    ];
    $pipes = [];
    $process = @proc_open($command, $descriptors, $pipes, $cwd, null, ['bypass_shell' => true]);
    if (!is_resource($process)) {
        $error = error_get_last();
        $result['launchError'] = is_array($error) ? (string) $error['message'] : 'proc_open failed';
        return $result;
    }
    fclose($pipes[0]);
    stream_set_blocking($pipes[1], false);
    stream_set_blocking($pipes[2], false);
    $deadline = microtime(true) + max(1, $timeoutSeconds);
    $exitCode = null;
    while (true) {
        $result['stdout'] .= (string) @stream_get_contents($pipes[1]);
        $result['stderr'] .= (string) @stream_get_contents($pipes[2]);
        $status = proc_get_status($process);
        if (!$status['running']) {
            $exitCode = (int) $status['exitcode'];
            break;
        }
        if (microtime(true) >= $deadline) {
            $result['timedOut'] = true;
            @proc_terminate($process);
            $killDeadline = microtime(true) + 2.0;
            while (microtime(true) < $killDeadline) {
                $result['stdout'] .= (string) @stream_get_contents($pipes[1]);
                $result['stderr'] .= (string) @stream_get_contents($pipes[2]);
                $after = proc_get_status($process);
                if (!$after['running']) {
                    $exitCode = (int) $after['exitcode'];
                    break;
                }
                usleep(50000);
            }
            if ($exitCode === null) {
                $exitCode = 124;
            }
            break;
        }
        usleep(20000);
    }
    $result['stdout'] .= (string) @stream_get_contents($pipes[1]);
    $result['stderr'] .= (string) @stream_get_contents($pipes[2]);
    fclose($pipes[1]);
    fclose($pipes[2]);
    $closeCode = proc_close($process);
    if ($exitCode === null || $exitCode < 0) {
        $exitCode = (int) $closeCode;
    }
    $result['exitCode'] = (int) $exitCode;
    return $result;
}

function br07FindFreePort(): int
{
    $socket = @stream_socket_server('tcp://127.0.0.1:0', $errorCode, $errorMessage);
    if (is_resource($socket)) {
        $name = stream_socket_get_name($socket, false);
        fclose($socket);
        if (is_string($name) && preg_match('/:(\d+)$/', $name, $matches) === 1) {
            $port = (int) $matches[1];
            if ($port > 1024 && $port < 65535) {
                return $port;
            }
        }
    }
    for ($attempt = 0; $attempt < 100; $attempt++) {
        $port = random_int(20000, 45000);
        $probe = @stream_socket_server('tcp://127.0.0.1:' . $port, $errorCode, $errorMessage);
        if (is_resource($probe)) {
            fclose($probe);
            return $port;
        }
    }
    throw new RuntimeException('Unable to allocate a free loopback port.');
}

function br07CreateDir(string $dir): bool
{
    if (is_dir($dir)) {
        return true;
    }
    return @mkdir($dir, 0777, true) || is_dir($dir);
}

function br07WriteFile(string $file, string $content): bool
{
    return br07CreateDir(dirname($file)) && @file_put_contents($file, $content) !== false;
}

function br07CreateFixtureRoot(string $slot): string
{
    $base = rtrim(sys_get_temp_dir(), "\\/");
    for ($attempt = 0; $attempt < 20; $attempt++) {
        $candidate = $base . DIRECTORY_SEPARATOR . 'uniwamp-br07c-' . $slot . '-' . bin2hex(random_bytes(4));
        if (@mkdir($candidate, 0777, false)) {
            return $candidate;
        }
    }
    throw new RuntimeException('Unable to create a unique fixture root.');
}

function br07RemoveTree(string $path): void
{
    if ($path === '' || !file_exists($path)) {
        return;
    }
    if (is_file($path) || is_link($path)) {
        @unlink($path);
        return;
    }
    $entries = @scandir($path) ?: [];
    foreach ($entries as $entry) {
        if ($entry === '.' || $entry === '..') {
            continue;
        }
        br07RemoveTree($path . DIRECTORY_SEPARATOR . $entry);
    }
    @rmdir($path);
}

function br07StartServer(string $runtimeExe, string $dashboardDir, string $root, int $port, string $logPrefix): array
{
    $outFile = $logPrefix . '-' . $port . '.out';
    $errFile = $logPrefix . '-' . $port . '.err';
    br07CreateDir(dirname($outFile));
    $env = ['UNIWAMP_DASHBOARD_ROOT' => $root];
    foreach (['SystemRoot', 'WINDIR', 'PATH', 'PATHEXT', 'TEMP', 'TMP', 'SystemDrive', 'ComSpec', 'COMSPEC', 'USERPROFILE', 'HOMEDRIVE', 'HOMEPATH'] as $name) {
        $value = getenv($name);
        if (is_string($value) && $value !== '') {
            $env[$name] = $value;
        }
    }
    $command = [
        $runtimeExe,
        '-d', 'display_errors=1',
        '-d', 'error_reporting=-1',
        '-d', 'log_errors=0',
        '-S', '127.0.0.1:' . $port,
        '-t', $dashboardDir,
    ];
    $descriptors = [
        0 => ['pipe', 'r'],
        1 => ['file', $outFile, 'a'],
        2 => ['file', $errFile, 'a'],
    ];
    $pipes = [];
    $process = @proc_open($command, $descriptors, $pipes, $dashboardDir, $env, ['bypass_shell' => true]);
    if (!is_resource($process)) {
        return ['ok' => false, 'error' => 'proc_open failed for the fixture server', 'server' => null];
    }
    @fclose($pipes[0]);
    $status = proc_get_status($process);
    $pid = (int) $status['pid'];
    $deadline = microtime(true) + 12.0;
    $ready = false;
    while (microtime(true) < $deadline) {
        $status = proc_get_status($process);
        if (!$status['running']) {
            break;
        }
        $probe = @fsockopen('127.0.0.1', $port, $errorCode, $errorMessage, 0.2);
        if (is_resource($probe)) {
            fclose($probe);
            $ready = true;
            break;
        }
        usleep(50000);
    }
    if (!$ready) {
        $errorText = trim((string) @file_get_contents($errFile));
        $server = ['proc' => $process, 'pid' => $pid, 'port' => $port];
        br07StopServer($server);
        return ['ok' => false, 'error' => 'fixture server did not become ready' . ($errorText !== '' ? ': ' . br07SingleLine($errorText) : ''), 'server' => null];
    }
    return [
        'ok' => true,
        'error' => '',
        'server' => ['proc' => $process, 'pid' => $pid, 'port' => $port, 'outFile' => $outFile, 'errFile' => $errFile],
    ];
}

function br07StopServer(array &$server): void
{
    if (!isset($server['proc']) || !is_resource($server['proc'])) {
        return;
    }
    $status = @proc_get_status($server['proc']);
    if ($status['running']) {
        @proc_terminate($server['proc']);
        $deadline = microtime(true) + 3.0;
        while (microtime(true) < $deadline) {
            $status = @proc_get_status($server['proc']);
            if (!$status['running']) {
                break;
            }
            usleep(50000);
        }
        if ($status['running']) {
            @proc_terminate($server['proc'], 9);
        }
    }
    @proc_close($server['proc']);
    $server['proc'] = null;
}

function br07CleanupRuntime(): void
{
    if (!empty($GLOBALS['br07Servers']) && is_array($GLOBALS['br07Servers'])) {
        foreach ($GLOBALS['br07Servers'] as $index => $server) {
            br07StopServer($GLOBALS['br07Servers'][$index]);
        }
        $GLOBALS['br07Servers'] = [];
    }
    if (!empty($GLOBALS['br07FixtureRoots']) && is_array($GLOBALS['br07FixtureRoots'])) {
        foreach ($GLOBALS['br07FixtureRoots'] as $root) {
            br07RemoveTree((string) $root);
        }
        $GLOBALS['br07FixtureRoots'] = [];
    }
}

function br07Http(string $url, string $method = 'GET'): array
{
    $headers = [];
    $options = [
        'http' => [
            'method' => $method,
            'ignore_errors' => true,
            'timeout' => 20,
            'protocol_version' => 1.1,
            'header' => "Connection: close\r\nContent-Length: 0\r\n",
        ],
    ];
    $context = stream_context_create($options);
    $body = @file_get_contents($url, false, $context);
    $rawHeaders = function_exists('http_get_last_response_headers')
        ? ((http_get_last_response_headers() ?? []) ?: [])
        : ($http_response_header ?? []);
    $status = 0;
    foreach ($rawHeaders as $line) {
        if (preg_match('#^HTTP/\S+\s+(\d{3})#', $line, $matches) === 1) {
            $status = (int) $matches[1];
            $headers = [];
            continue;
        }
        $colon = strpos($line, ':');
        if ($colon !== false) {
            $headers[strtolower(trim(substr($line, 0, $colon)))] = trim(substr($line, $colon + 1));
        }
    }
    return [
        'status' => $status,
        'body' => $body === false ? '' : (string) $body,
        'headers' => $headers,
    ];
}

function br07PageHasPhpDiagnostics(string $body): bool
{
    if (preg_match('/(?:^|\n|<br\s*\/?>)\s*(?:<b>)?(?:Warning|Fatal error|Parse error|Notice|Deprecated)(?:<\/b>)?:/i', $body) === 1) {
        return true;
    }
    foreach (['Fatal error', 'Parse error', 'Uncaught Error', 'Uncaught TypeError', 'Uncaught Exception'] as $needle) {
        if (stripos($body, $needle) !== false) {
            return true;
        }
    }
    return false;
}

// ---------------------------------------------------------------------------
// Workers
// ---------------------------------------------------------------------------

function br07Check(string $id, callable $fn): void
{
    $GLOBALS['br07CapturedWarnings'] = [];
    $GLOBALS['br07WorkerRunning'] = true;
    try {
        $outcome = $fn();
        if (is_array($outcome)) {
            $passed = (bool) ($outcome[0] ?? false);
            $detail = (string) ($outcome[1] ?? '');
        } else {
            $passed = (bool) $outcome;
            $detail = '';
        }
    } catch (Throwable $exception) {
        $passed = false;
        $detail = 'exception: ' . $exception->getMessage();
    }
    $warnings = $GLOBALS['br07CapturedWarnings'];
    $GLOBALS['br07WorkerRunning'] = false;
    if ($warnings !== []) {
        $passed = false;
        $detail = trim(($detail !== '' ? $detail . '; ' : '') . 'PHP diagnostics: ' . implode(' | ', array_slice($warnings, 0, 5)));
    }
    $GLOBALS['br07WorkerResults'][$id] = ['passed' => $passed, 'detail' => br07SingleLine($detail)];
    $GLOBALS['br07WorkerOrder'][] = $id;
}

function br07BuildMainFixture(string $fixture, int $httpPort, int $dbPort): void
{
    foreach ([
        'config',
        'logs',
        'www' . DIRECTORY_SEPARATOR . 'plainapp',
        'www' . DIRECTORY_SEPARATOR . 'demo&co',
        'www' . DIRECTORY_SEPARATOR . "quote's-app",
        'runtime' . DIRECTORY_SEPARATOR . 'apache' . DIRECTORY_SEPARATOR . 'modules',
        'runtime' . DIRECTORY_SEPARATOR . 'php' . DIRECTORY_SEPARATOR . 'php85' . DIRECTORY_SEPARATOR . 'ext',
    ] as $dir) {
        br07CreateDir($fixture . DIRECTORY_SEPARATOR . $dir);
    }
    foreach (['plainapp', 'demo&co', "quote's-app"] as $project) {
        br07WriteFile($fixture . DIRECTORY_SEPARATOR . 'www' . DIRECTORY_SEPARATOR . $project . DIRECTORY_SEPARATOR . 'index.php', "<?php echo 'fixture project';\n");
    }
    foreach (['mod_rewrite.so', 'mod_alias.so', 'mod_headers.so'] as $module) {
        br07WriteFile($fixture . DIRECTORY_SEPARATOR . 'runtime' . DIRECTORY_SEPARATOR . 'apache' . DIRECTORY_SEPARATOR . 'modules' . DIRECTORY_SEPARATOR . $module, 'fixture module');
    }
    foreach (['php_mysqli.dll', 'php_curl.dll', 'php_openssl.dll'] as $extension) {
        br07WriteFile($fixture . DIRECTORY_SEPARATOR . 'runtime' . DIRECTORY_SEPARATOR . 'php' . DIRECTORY_SEPARATOR . 'php85' . DIRECTORY_SEPARATOR . 'ext' . DIRECTORY_SEPARATOR . $extension, 'fixture extension');
    }

    $config = [
        'hostName' => 'localhost',
        'httpPort' => $httpPort,
        'httpsPort' => 8443,
        'dbPort' => $dbPort,
        'databasePort' => $dbPort,
        'selectedPhpVersion' => 'php85',
        'selectedNodeVersion' => '',
        'phpProfile' => 'development',
        'apacheEnabledModules' => ['mod_rewrite.so', 'mod_alias.so'],
        'phpEnabledExtensions' => ['php_mysqli.dll', 'php_curl.dll'],
        'vhosts' => [
            ['serverName' => 'plainapp', 'documentRoot' => 'www/plainapp', 'serverAliases' => '', 'enableSsl' => false],
            ['serverName' => 'demo&co', 'documentRoot' => 'www/demo&co', 'serverAliases' => '', 'enableSsl' => false],
        ],
        'lastApacheError' => 'startup failed: password=hunter2 url=https://root:s3cr3t@example.test/path file=' . $fixture . '\\logs\\apache-error.log',
        'lastMariaDbError' => 'startup failed: secret=topsecret token=tok_9f8e7d file=' . $fixture . '\\logs\\mariadb-error.log',
        'databaseRootPassword' => 'root-canary-5f4d3c',
        'mariaDbPassword' => 'maria-canary-2b1a09',
        'apiToken' => 'api-canary-7e6d5c',
        'lastHostsSyncStatus' => 'Synced <ok> & done',
    ];
    br07WriteFile(
        $fixture . DIRECTORY_SEPARATOR . 'config' . DIRECTORY_SEPARATOR . 'uniwamp.json',
        (string) json_encode($config, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES)
    );

    $logFile = $fixture . DIRECTORY_SEPARATOR . 'logs' . DIRECTORY_SEPARATOR . 'activity.log';
    $handle = @fopen($logFile, 'wb');
    if ($handle === false) {
        throw new RuntimeException('Unable to create the fixture activity log.');
    }
    fwrite($handle, "FIRST_BIG_LINE marker\n");
    $padding = str_repeat('padding-', 12);
    for ($index = 1; $index <= 60000; $index++) {
        fwrite($handle, sprintf("2026-12-22 00:00:%02d filler line %05d %s\n", $index % 60, $index, $padding));
    }
    fwrite($handle, "2026-12-22 00:01:00 Apache start <script>alert(\"br07\")</script> & demo\n");
    fwrite($handle, "2026-12-22 00:01:01 Multibyte activity: ગુજરાતી 日本語 😀\n");
    fwrite($handle, "LAST_BIG_LINE marker\n");
    fclose($handle);
}

function br07BuildMissingLogFixture(string $fixture, int $httpPort, int $dbPort): void
{
    foreach ([
        'config',
        'www' . DIRECTORY_SEPARATOR . 'onlyproject',
    ] as $dir) {
        br07CreateDir($fixture . DIRECTORY_SEPARATOR . $dir);
    }
    br07WriteFile($fixture . DIRECTORY_SEPARATOR . 'www' . DIRECTORY_SEPARATOR . 'onlyproject' . DIRECTORY_SEPARATOR . 'index.php', "<?php echo 'only';\n");
    $config = [
        'hostName' => 'localhost',
        'httpPort' => $httpPort,
        'httpsPort' => 8443,
        'dbPort' => $dbPort,
        'databasePort' => $dbPort,
        'selectedPhpVersion' => 'php85',
        'selectedNodeVersion' => '',
        'phpProfile' => 'development',
        'vhosts' => [],
    ];
    br07WriteFile(
        $fixture . DIRECTORY_SEPARATOR . 'config' . DIRECTORY_SEPARATOR . 'uniwamp.json',
        (string) json_encode($config, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES)
    );
}

function br07WorkerMain(string $repoRoot, string $dashboardDir, array $expectedIds): int
{
    $slot = br07Slot(PHP_BINARY);
    $GLOBALS['br07WorkerRunning'] = false;
    $GLOBALS['br07CapturedWarnings'] = [];
    $GLOBALS['br07SetupWarnings'] = [];
    $GLOBALS['br07WorkerResults'] = [];
    $GLOBALS['br07WorkerOrder'] = [];
    $GLOBALS['br07Servers'] = [];
    $GLOBALS['br07FixtureRoots'] = [];

    putenv('UNIWAMP_DASHBOARD_ROOT=');

    set_error_handler(static function (int $severity, string $message, string $file = '', int $line = 0): bool {
        if (!(error_reporting() & $severity)) {
            return false;
        }
        $entry = $message . ' @ ' . basename((string) $file) . ':' . $line;
        if (!empty($GLOBALS['br07WorkerRunning'])) {
            $GLOBALS['br07CapturedWarnings'][] = $entry;
        } else {
            $GLOBALS['br07SetupWarnings'][] = $entry;
        }
        return true;
    });
    register_shutdown_function(static function (): void {
        br07CleanupRuntime();
    });

    try {
        require_once $dashboardDir . DIRECTORY_SEPARATOR . 'shared.php';

        $httpPort = br07FindFreePort();
        do {
            $dbPort = br07FindFreePort();
        } while ($dbPort === $httpPort);
        do {
            $missingPort = br07FindFreePort();
        } while ($missingPort === $httpPort || $missingPort === $dbPort);

        $baseRoot = br07CreateFixtureRoot($slot);
        $GLOBALS['br07FixtureRoots'][] = $baseRoot;
        $mainRoot = $baseRoot . DIRECTORY_SEPARATOR . 'main';
        $missingRoot = $baseRoot . DIRECTORY_SEPARATOR . 'missing';
        $serverLogDir = $baseRoot . DIRECTORY_SEPARATOR . 'serverlogs';
        $workerPid = (int) getmypid();

        br07BuildMainFixture($mainRoot, $httpPort, $dbPort);
        br07BuildMissingLogFixture($missingRoot, $missingPort, $dbPort);

        $serverA = br07StartServer(PHP_BINARY, $dashboardDir, $mainRoot, $httpPort, $serverLogDir . DIRECTORY_SEPARATOR . 'main');
        if ($serverA['ok']) {
            $GLOBALS['br07Servers'][] = $serverA['server'];
        }
        $baseUrl = 'http://127.0.0.1:' . $httpPort;
        $logFile = $mainRoot . DIRECTORY_SEPARATOR . 'logs' . DIRECTORY_SEPARATOR . 'activity.log';

        br07Check('BR07-T47', static function () use ($serverA, $baseUrl): array {
            if (!$serverA['ok']) {
                return [false, 'fixture server unavailable: ' . $serverA['error']];
            }
            $response = br07Http($baseUrl . '/apache-modules.php');
            if ($response['status'] !== 200) {
                return [false, 'HTTP ' . $response['status']];
            }
            if (br07PageHasPhpDiagnostics($response['body'])) {
                return [false, 'PHP diagnostics rendered in response'];
            }
            foreach (['mod_rewrite.so', 'mod_alias.so', 'Apache modules'] as $needle) {
                if (strpos($response['body'], $needle) === false) {
                    return [false, 'expected content missing: ' . $needle];
                }
            }
            return [true, 'GET /apache-modules.php HTTP 200, fixture modules listed, no diagnostics'];
        });

        br07Check('BR07-T48', static function () use ($serverA, $baseUrl): array {
            if (!$serverA['ok']) {
                return [false, 'fixture server unavailable: ' . $serverA['error']];
            }
            $filtered = br07Http($baseUrl . '/projects.php?q=plain');
            if ($filtered['status'] !== 200) {
                return [false, 'filtered HTTP ' . $filtered['status']];
            }
            if (br07PageHasPhpDiagnostics($filtered['body'])) {
                return [false, 'PHP diagnostics rendered in filtered response'];
            }
            if (strpos($filtered['body'], 'plainapp') === false) {
                return [false, 'filtered page missing plainapp'];
            }
            if (strpos($filtered['body'], 'demo&amp;co') !== false || strpos($filtered['body'], "quote&#039;s-app") !== false) {
                return [false, 'filtered page includes non-matching projects'];
            }
            $all = br07Http($baseUrl . '/projects.php');
            if ($all['status'] !== 200 || br07PageHasPhpDiagnostics($all['body'])) {
                return [false, 'unfiltered projects page failed'];
            }
            if (strpos($all['body'], 'plainapp') === false || strpos($all['body'], 'demo&amp;co') === false || strpos($all['body'], "quote&#039;s-app") === false) {
                return [false, 'unfiltered page missing expected escaped project names'];
            }
            return [true, 'GET /projects.php?q=plain returned only plainapp (HTTP 200, no diagnostics)'];
        });

        br07Check('BR07-T50', static function (): array {
            $cases = [
                ['dashboardStrStartsWith', ['abc', ''], true],
                ['dashboardStrStartsWith', ['abc', 'a'], true],
                ['dashboardStrStartsWith', ['abc', 'abc'], true],
                ['dashboardStrStartsWith', ['abc', 'abcd'], false],
                ['dashboardStrStartsWith', ['', 'a'], false],
                ['dashboardStrStartsWith', ['abc', 'A'], false],
                ['dashboardStrContains', ['abc', ''], true],
                ['dashboardStrContains', ['abc', 'b'], true],
                ['dashboardStrContains', ['abc', 'd'], false],
                ['dashboardStrContains', ['', ''], true],
                ['dashboardStrContains', ['abc', 'B'], false],
                ['dashboardStrEndsWith', ['abc', ''], true],
                ['dashboardStrEndsWith', ['abc', 'c'], true],
                ['dashboardStrEndsWith', ['abc', 'bc'], true],
                ['dashboardStrEndsWith', ['abc', 'abcd'], false],
                ['dashboardStrEndsWith', ['', 'a'], false],
                ['dashboardStrEndsWith', ['abc', 'C'], false],
                ['dashboardStrStartsWith', ['ગુજરાતી', 'ગુ'], true],
                ['dashboardStrEndsWith', ['ગુજરાતી', 'તી'], true],
                ['dashboardStrContains', ['ગુજરાતી 日本語', '日本語'], true],
                ['dashboardStrEndsWith', ['abc', 'abc'], true],
            ];
            foreach ($cases as $case) {
                $actual = call_user_func($case[0], $case[1][0], $case[1][1]);
                if ($actual !== $case[2]) {
                    return [false, $case[0] . '(' . json_encode($case[1]) . ') returned ' . var_export($actual, true)];
                }
            }
            return [true, count($cases) . ' string helper edge cases matched'];
        });

        $statusResponse = null;
        br07Check('BR07-T51', static function () use ($serverA, $baseUrl, $httpPort, &$statusResponse): array {
            if (!$serverA['ok']) {
                return [false, 'fixture server unavailable: ' . $serverA['error']];
            }
            $response = br07Http($baseUrl . '/status.php');
            $statusResponse = $response;
            if ($response['status'] !== 200) {
                return [false, 'HTTP ' . $response['status']];
            }
            if (br07PageHasPhpDiagnostics($response['body'])) {
                return [false, 'PHP diagnostics rendered in JSON response'];
            }
            $decoded = json_decode($response['body'], true);
            if (!is_array($decoded)) {
                return [false, 'invalid JSON: ' . json_last_error_msg()];
            }
            if (!isset($decoded['generatedAtUtc'], $decoded['dashboard']) || !is_array($decoded['dashboard'])) {
                return [false, 'missing generatedAtUtc/dashboard keys'];
            }
            $dashboard = $decoded['dashboard'];
            foreach (['root', 'config', 'httpPort', 'apacheState', 'mariaDbState', 'apacheStatus', 'mariaStatus', 'apacheRunning', 'mariaDbRunning', 'projects', 'activityLines', 'availableApacheModules', 'availablePhpExtensions', 'overviewUrl'] as $key) {
                if (!array_key_exists($key, $dashboard)) {
                    return [false, 'missing dashboard key: ' . $key];
                }
            }
            if ((int) $dashboard['httpPort'] !== $httpPort || (int) $dashboard['config']['httpPort'] !== $httpPort) {
                return [false, 'reported httpPort does not match fixture port'];
            }
            if (count($dashboard['projects']) !== 3) {
                return [false, 'expected 3 fixture projects, got ' . count($dashboard['projects'])];
            }
            if (array_search('mod_rewrite.so', $dashboard['availableApacheModules'], true) === false) {
                return [false, 'availableApacheModules missing mod_rewrite.so'];
            }
            if (!empty($dashboard['apacheRunning']) || $dashboard['apacheState'] !== 'reachable-unverified') {
                return [false, 'unmarked loopback listener reported as ' . $dashboard['apacheState']];
            }
            if ($dashboard['mariaDbState'] !== 'stopped') {
                return [false, 'closed MariaDB port reported as ' . $dashboard['mariaDbState']];
            }
            return [true, 'GET /status.php HTTP 200 valid JSON with ' . $httpPort . ' and 3 fixture projects'];
        });

        br07Check('BR07-T52', static function () use ($serverA, $baseUrl, $dashboardDir): array {
            if (!$serverA['ok']) {
                return [false, 'fixture server unavailable: ' . $serverA['error']];
            }
            $pages = [];
            foreach (glob($dashboardDir . DIRECTORY_SEPARATOR . '*.php') ?: [] as $file) {
                $name = basename($file);
                if ($name === 'shared.php' || $name === 'compat.php') {
                    continue;
                }
                $pages[] = $name;
            }
            sort($pages);
            if ($pages === []) {
                return [false, 'no dashboard pages discovered'];
            }
            foreach ($pages as $page) {
                $response = br07Http($baseUrl . '/' . $page, 'POST');
                if ($response['status'] !== 405) {
                    return [false, 'POST /' . $page . ' returned HTTP ' . $response['status']];
                }
                if (stripos($response['body'], 'read-only') === false) {
                    return [false, 'POST /' . $page . ' body missing read-only message'];
                }
                $allow = strtoupper((string) ($response['headers']['allow'] ?? ''));
                if (strpos($allow, 'GET') === false || strpos($allow, 'HEAD') === false) {
                    return [false, 'POST /' . $page . ' missing Allow: GET, HEAD'];
                }
            }
            return [true, 'POST rejected with HTTP 405 on ' . count($pages) . ' pages (' . implode(', ', $pages) . ')'];
        });

        br07Check('BR07-T53', static function () use ($serverA, $baseUrl): array {
            if (!$serverA['ok']) {
                return [false, 'fixture server unavailable: ' . $serverA['error']];
            }
            $logs = br07Http($baseUrl . '/logs.php');
            if ($logs['status'] !== 200 || br07PageHasPhpDiagnostics($logs['body'])) {
                return [false, 'logs page HTTP ' . $logs['status'] . ' or has diagnostics'];
            }
            if (strpos($logs['body'], '<script>alert("br07")</script>') !== false) {
                return [false, 'raw script tag rendered in logs page'];
            }
            if (strpos($logs['body'], '&lt;script&gt;alert(&quot;br07&quot;)&lt;/script&gt;') === false) {
                return [false, 'escaped script text missing from logs page'];
            }
            if (strpos($logs['body'], '&amp; demo') === false) {
                return [false, 'ampersand not escaped in logs page'];
            }
            $probe = '<script>alert("probe")</script>';
            $projects = br07Http($baseUrl . '/projects.php?q=' . rawurlencode($probe));
            if ($projects['status'] !== 200 || br07PageHasPhpDiagnostics($projects['body'])) {
                return [false, 'filtered probe page failed'];
            }
            if (strpos($projects['body'], $probe) !== false) {
                return [false, 'raw query echoed in projects page'];
            }
            if (strpos($projects['body'], '&lt;script&gt;alert(&quot;probe&quot;)&lt;/script&gt;') === false) {
                return [false, 'escaped query missing from projects page'];
            }
            $overview = br07Http($baseUrl . '/overview.php');
            if ($overview['status'] !== 200 || br07PageHasPhpDiagnostics($overview['body'])) {
                return [false, 'overview page failed'];
            }
            if (dashboardH('<x "y" \'z\' &>') !== '&lt;x &quot;y&quot; &#039;z&#039; &amp;&gt;' || dashboardH('plain') !== 'plain') {
                return [false, 'dashboardH escaping contract mismatch'];
            }
            return [true, 'logs, projects query and outputs escaped; raw script/probe absent'];
        });

        br07Check('BR07-T54', static function () use ($serverA, $baseUrl, $mainRoot, $workerPid): array {
            if (!$serverA['ok']) {
                return [false, 'fixture server unavailable: ' . $serverA['error']];
            }
            $pidFile = $mainRoot . DIRECTORY_SEPARATOR . 'logs' . DIRECTORY_SEPARATOR . 'httpd.pid';
            if (br07WriteFile($pidFile, (string) $workerPid) === false) {
                return [false, 'unable to write fixture pid marker'];
            }
            @touch($pidFile);
            try {
                $response = br07Http($baseUrl . '/status.php');
                $decoded = json_decode($response['body'], true);
                if ($response['status'] !== 200 || !is_array($decoded) || !isset($decoded['dashboard'])) {
                    return [false, 'status JSON failed with marker present'];
                }
                $dashboard = $decoded['dashboard'];
                if ($dashboard['apacheState'] !== 'foreign-listener') {
                    return [false, 'expected foreign-listener, got ' . (string) $dashboard['apacheState']];
                }
                if ($dashboard['apacheStatus'] !== 'Foreign listener' || !empty($dashboard['apacheRunning'])) {
                    return [false, 'foreign listener reported as ' . $dashboard['apacheStatus'] . ' running=' . var_export($dashboard['apacheRunning'], true)];
                }
                $services = br07Http($baseUrl . '/services.php');
                if ($services['status'] !== 200 || br07PageHasPhpDiagnostics($services['body'])) {
                    return [false, 'services page failed'];
                }
                if (strpos($services['body'], 'Current status: Foreign listener') === false) {
                    return [false, 'services page did not render Foreign listener label'];
                }
                if (stripos($services['body'], 'Current status: Running') !== false) {
                    return [false, 'services page reported Running for an unrelated listener'];
                }
                $facts = [
                    ['markerPresent' => false, 'markerFresh' => false, 'processMatches' => false, 'portOpen' => true, 'listenerOwned' => null],
                    ['markerPresent' => true, 'markerFresh' => true, 'processMatches' => false, 'portOpen' => true, 'listenerOwned' => false],
                ];
                if (dashboardClassifyService($facts[1]) !== 'foreign-listener' || dashboardClassifyService($facts[0]) !== 'reachable-unverified') {
                    return [false, 'dashboardClassifyService foreign-listener contract mismatch'];
                }
                return [true, 'loopback php.exe listener with unrelated pid marker classified foreign-listener, not running-verified'];
            } finally {
                @unlink($pidFile);
            }
        });

        br07Check('BR07-T55', static function () use ($serverA, $mainRoot, $httpPort, $dbPort, $workerPid): array {
            if (!$serverA['ok']) {
                return [false, 'fixture server unavailable: ' . $serverA['error']];
            }
            $classifierCases = [
                [['markerPresent' => true, 'markerFresh' => false, 'processMatches' => true, 'portOpen' => true, 'listenerOwned' => true], 'reachable-unverified'],
                [['markerPresent' => true, 'markerFresh' => false, 'processMatches' => true, 'portOpen' => false, 'listenerOwned' => null], 'degraded'],
                [['markerPresent' => true, 'markerFresh' => false, 'processMatches' => false, 'portOpen' => false, 'listenerOwned' => null], 'stopped'],
                [['markerPresent' => true, 'markerFresh' => true, 'processMatches' => true, 'portOpen' => true, 'listenerOwned' => true], 'running-verified'],
                [['probeAvailable' => false], 'unavailable'],
            ];
            foreach ($classifierCases as $case) {
                if (dashboardClassifyService($case[0]) !== $case[1]) {
                    return [false, 'classifier expected ' . $case[1] . ', got ' . dashboardClassifyService($case[0])];
                }
            }
            $pidFile = $mainRoot . DIRECTORY_SEPARATOR . 'logs' . DIRECTORY_SEPARATOR . 'httpd.pid';
            $paths = ['apachePidFile' => $pidFile, 'mariaDbPidFile' => $mainRoot . DIRECTORY_SEPARATOR . 'logs' . DIRECTORY_SEPARATOR . 'mariadb.pid'];
            $config = ['httpPort' => $httpPort, 'databasePort' => $dbPort];
            try {
                if (br07WriteFile($pidFile, (string) $workerPid) === false) {
                    return [false, 'unable to write stale pid marker'];
                }
                @touch($pidFile, time() - 3600);
                clearstatcache(true, $pidFile);
                if (dashboardPidMarkerFresh($pidFile)) {
                    return [false, 'hour-old pid marker reported fresh'];
                }
                $staleOpen = dashboardVerifiedServiceState('apache', $config, $paths, $httpPort);
                if ($staleOpen['state'] === 'running-verified' || $staleOpen['running']) {
                    return [false, 'stale marker + open port reported running-verified'];
                }
                $staleClosed = dashboardVerifiedServiceState('apache', $config, $paths, $dbPort);
                if ($staleClosed['state'] !== 'stopped' || $staleClosed['running']) {
                    return [false, 'stale marker + closed port reported ' . $staleClosed['state']];
                }
                @touch($pidFile);
                clearstatcache(true, $pidFile);
                if (!dashboardPidMarkerFresh($pidFile)) {
                    return [false, 'fresh pid marker reported stale'];
                }
                $freshClosed = dashboardVerifiedServiceState('apache', $config, $paths, $dbPort);
                if ($freshClosed['state'] !== 'stopped' || $freshClosed['running']) {
                    return [false, 'fresh non-matching marker + closed port reported ' . $freshClosed['state']];
                }
                if (br07WriteFile($pidFile, "not-a-pid\n") === false || dashboardReadPid($pidFile) !== 0) {
                    return [false, 'invalid pid marker was not rejected'];
                }
                return [true, 'stale marker never verified; classifier cases and fresh/stale/invalid markers handled'];
            } finally {
                @unlink($pidFile);
            }
        });

        br07Check('BR07-T56', static function () use ($dashboardDir, $missingRoot, $missingPort, $serverLogDir): array {
            if (dashboardReadPermittedLog($missingRoot, 'activity', 200) !== []) {
                return [false, 'missing activity.log returned entries'];
            }
            $missingFile = $missingRoot . DIRECTORY_SEPARATOR . 'logs' . DIRECTORY_SEPARATOR . 'activity.log';
            if (dashboardReadBoundedTail($missingFile, 200) !== [] || dashboardReadTail($missingFile, 200) !== []) {
                return [false, 'missing log file did not return an empty list'];
            }
            $started = br07StartServer(PHP_BINARY, $dashboardDir, $missingRoot, $missingPort, $serverLogDir . DIRECTORY_SEPARATOR . 'missing');
            if (!$started['ok']) {
                return [false, 'missing-log fixture server unavailable: ' . $started['error']];
            }
            $GLOBALS['br07Servers'][] = $started['server'];
            $server = $started['server'];
            try {
                $response = br07Http('http://127.0.0.1:' . $missingPort . '/logs.php');
                if ($response['status'] !== 200) {
                    return [false, 'logs page HTTP ' . $response['status']];
                }
                if (br07PageHasPhpDiagnostics($response['body'])) {
                    return [false, 'logs page rendered PHP diagnostics'];
                }
                if (strpos($response['body'], 'No activity log entries yet.') === false) {
                    return [false, 'empty-state message missing'];
                }
                $status = br07Http('http://127.0.0.1:' . $missingPort . '/status.php');
                $decoded = json_decode($status['body'], true);
                if ($status['status'] !== 200 || !is_array($decoded) || !isset($decoded['dashboard']['activityLines']) || $decoded['dashboard']['activityLines'] !== []) {
                    return [false, 'status JSON without activity log failed'];
                }
                br07CreateDir($missingRoot . DIRECTORY_SEPARATOR . 'logs');
                if (br07WriteFile($missingFile, '') === false) {
                    return [false, 'unable to write empty activity log fixture'];
                }
                if (dashboardReadPermittedLog($missingRoot, 'activity', 200) !== []
                    || dashboardReadBoundedTail($missingFile, 200) !== []
                    || dashboardReadTail($missingFile, 200) !== []) {
                    return [false, 'empty activity.log did not return an empty list'];
                }
                $emptyResponse = br07Http('http://127.0.0.1:' . $missingPort . '/logs.php');
                if ($emptyResponse['status'] !== 200 || br07PageHasPhpDiagnostics($emptyResponse['body'])) {
                    return [false, 'empty activity.log logs page failed: HTTP ' . $emptyResponse['status']];
                }
                if (strpos($emptyResponse['body'], 'No activity log entries yet.') === false) {
                    return [false, 'empty activity.log empty-state message missing'];
                }
                $servicesResponse = br07Http('http://127.0.0.1:' . $missingPort . '/services.php');
                if ($servicesResponse['status'] !== 200 || br07PageHasPhpDiagnostics($servicesResponse['body'])) {
                    return [false, 'missing-runtime services page failed: HTTP ' . $servicesResponse['status']];
                }
                $emptyStatus = br07Http('http://127.0.0.1:' . $missingPort . '/status.php');
                $emptyDecoded = json_decode($emptyStatus['body'], true);
                $dashboardState = is_array($emptyDecoded) && isset($emptyDecoded['dashboard']) && is_array($emptyDecoded['dashboard'])
                    ? $emptyDecoded['dashboard']
                    : null;
                if ($emptyStatus['status'] !== 200 || $dashboardState === null
                    || ($dashboardState['activityLines'] ?? null) !== []
                    || ($dashboardState['apacheRunning'] ?? null) !== false
                    || ($dashboardState['mariaDbRunning'] ?? null) !== false
                    || ($dashboardState['availablePhpExtensions'] ?? null) !== []
                    || ($dashboardState['availableApacheModules'] ?? null) !== []) {
                    return [false, 'status JSON with empty log and missing runtime tree failed'];
                }
                return [true, 'missing and empty activity.log returned []; logs page HTTP 200; missing runtime tree reported safely'];
            } finally {
                br07StopServer($server);
                $GLOBALS['br07Servers'] = array_values(array_filter(
                    $GLOBALS['br07Servers'],
                    static function (array $candidate) use ($server): bool {
                        return !isset($candidate['port']) || (int) $candidate['port'] !== (int) $server['port'];
                    }
                ));
            }
        });

        br07Check('BR07-T57', static function () use ($logFile, $mainRoot, $serverA, $baseUrl): array {
            $size = @filesize($logFile);
            if ($size === false || $size <= DASHBOARD_LOG_TAIL_BYTES) {
                return [false, 'fixture log is not larger than the tail window'];
            }
            gc_collect_cycles();
            $before = memory_get_peak_usage(true);
            $tail = dashboardReadBoundedTail($logFile, 200);
            $after = memory_get_peak_usage(true);
            $delta = $after - $before;
            if (count($tail) > 200 || count($tail) === 0) {
                return [false, 'bounded tail returned ' . count($tail) . ' lines'];
            }
            if (end($tail) !== 'LAST_BIG_LINE marker') {
                return [false, 'bounded tail did not end at the last line: ' . (string) end($tail)];
            }
            if (in_array('FIRST_BIG_LINE marker', $tail, true)) {
                return [false, 'bounded tail included the first line of a ' . $size . '-byte log'];
            }
            foreach ($tail as $line) {
                if (strlen($line) > DASHBOARD_LOG_MAX_LINE_CHARS) {
                    return [false, 'tail line exceeds ' . DASHBOARD_LOG_MAX_LINE_CHARS . ' bytes'];
                }
            }
            if ($delta > 3 * 1024 * 1024) {
                return [false, 'bounded tail grew peak memory by ' . $delta . ' bytes for a ' . $size . '-byte log'];
            }
            $permitted = dashboardReadPermittedLog($mainRoot, 'activity', 200);
            if (count($permitted) > 200 || end($permitted) !== 'LAST_BIG_LINE marker') {
                return [false, 'permitted log read not bounded or missing last line'];
            }
            $legacy = dashboardReadTail($logFile, 200);
            if (count($legacy) > 200 || end($legacy) !== 'LAST_BIG_LINE marker') {
                return [false, 'dashboardReadTail not bounded through the shared reader'];
            }
            if (!$serverA['ok']) {
                return [false, 'fixture server unavailable: ' . $serverA['error']];
            }
            $response = br07Http($baseUrl . '/logs.php');
            if ($response['status'] !== 200 || br07PageHasPhpDiagnostics($response['body'])) {
                return [false, 'logs page HTTP ' . $response['status'] . ' or diagnostics'];
            }
            if (strpos($response['body'], 'LAST_BIG_LINE marker') === false) {
                return [false, 'logs page missing last line'];
            }
            if (strpos($response['body'], 'FIRST_BIG_LINE marker') !== false) {
                return [false, 'logs page included first line from a huge log'];
            }
            if (strlen($response['body']) > 2500000) {
                return [false, 'logs page output not bounded: ' . strlen($response['body']) . ' bytes'];
            }
            return [true, 'size=' . $size . ' tail=' . count($tail) . ' lines peak-delta=' . $delta . ' bytes; first line omitted, last rendered'];
        });

        br07Check('BR07-T58', static function () use ($baseRoot, $serverA, $baseUrl): array {
            $utf8Dir = $baseRoot . DIRECTORY_SEPARATOR . 'utf8';
            br07CreateDir($utf8Dir);
            $multibyteFile = $utf8Dir . DIRECTORY_SEPARATOR . 'multibyte.log';
            $longLine = str_repeat('A', 9000);
            $content = "CRLF first\r\n"
                . "ગુજરાતી 日本語 emoji 😀\n"
                . "हिन्दी log line\n"
                . "invalid \xFF\xFE bytes \xC3\x28 here\n"
                . $longLine . "\n"
                . "last multibyte: સ્વાગત છે\n";
            if (br07WriteFile($multibyteFile, $content) === false) {
                return [false, 'unable to write multibyte fixture log'];
            }
            $lines = dashboardReadBoundedTail($multibyteFile, 200);
            if ($lines === []) {
                return [false, 'multibyte log returned no lines'];
            }
            foreach ($lines as $line) {
                if (preg_match('//u', $line) !== 1) {
                    return [false, 'tail returned invalid UTF-8 line'];
                }
                if (strpos($line, "\xEF\xBF\xBD") !== false) {
                    return [false, 'tail returned U+FFFD replacement character'];
                }
            }
            if (!in_array('CRLF first', $lines, true)) {
                return [false, 'CRLF line ending not handled'];
            }
            if (!in_array('ગુજરાતી 日本語 emoji 😀', $lines, true)) {
                return [false, 'multibyte line not preserved'];
            }
            if (!in_array('हिन्दी log line', $lines, true)) {
                return [false, 'Hindi line not preserved'];
            }
            if (end($lines) !== 'last multibyte: સ્વાગત છે') {
                return [false, 'last multibyte line missing'];
            }
            $invalidLine = null;
            foreach ($lines as $line) {
                if (strpos($line, 'invalid') === 0) {
                    $invalidLine = $line;
                }
            }
            if ($invalidLine === null || $invalidLine !== 'invalid  bytes ( here') {
                return [false, 'invalid byte sequence not cleaned predictably: ' . ($invalidLine ?? 'missing')];
            }
            $sawLong = false;
            foreach ($lines as $line) {
                if ($line === str_repeat('A', 4000)) {
                    $sawLong = true;
                }
                if (strlen($line) > 4000) {
                    return [false, 'long line exceeded 4000 chars: ' . strlen($line)];
                }
            }
            if (!$sawLong) {
                return [false, 'long line was not truncated to 4000 chars at the tail'];
            }
            $capped = dashboardReadBoundedTail($multibyteFile, 2);
            if (count($capped) !== 2 || end($capped) !== 'last multibyte: સ્વાગત છે') {
                return [false, 'line count cap not applied'];
            }
            $boundaryFile = $utf8Dir . DIRECTORY_SEPARATOR . 'boundary.log';
            br07WriteFile($boundaryFile, str_repeat("ગુજરાતી line padding padding padding\n", 200) . "FINAL UTF8 LINE\n");
            $boundaryTail = dashboardReadBoundedTail($boundaryFile, 200, 1000);
            if ($boundaryTail === [] || end($boundaryTail) !== 'FINAL UTF8 LINE') {
                return [false, 'multibyte boundary tail missing final line'];
            }
            foreach ($boundaryTail as $line) {
                if (preg_match('//u', $line) !== 1) {
                    return [false, 'multibyte boundary cut produced invalid UTF-8'];
                }
            }
            if (!$serverA['ok']) {
                return [false, 'fixture server unavailable: ' . $serverA['error']];
            }
            $response = br07Http($baseUrl . '/logs.php');
            if ($response['status'] !== 200 || br07PageHasPhpDiagnostics($response['body'])) {
                return [false, 'logs page HTTP ' . $response['status'] . ' or diagnostics'];
            }
            if (preg_match('//u', $response['body']) !== 1) {
                return [false, 'logs page response is not valid UTF-8'];
            }
            if (strpos($response['body'], 'ગુજરાતી 日本語 😀') === false) {
                return [false, 'multibyte activity entry missing from logs page'];
            }
            return [true, 'multibyte retained, invalid bytes removed, long lines capped at 4000, boundary tail valid UTF-8'];
        });

        br07Check('BR07-T59', static function () use ($serverA, $baseUrl, $mainRoot): array {
            $unauthorized = [
                '../config/uniwamp.json',
                '../../config/uniwamp.json',
                'C:\\Windows\\win.ini',
                'apache',
                'php',
                'activity/../apache-error',
                '',
                "../logs/activity.log",
                "activity\n",
            ];
            foreach ($unauthorized as $source) {
                if (dashboardIsPermittedLogSource($source)) {
                    return [false, 'source unexpectedly permitted: ' . json_encode($source)];
                }
                if (dashboardReadPermittedLog($mainRoot, $source, 20) !== []) {
                    return [false, 'unauthorized source returned lines: ' . json_encode($source)];
                }
            }
            if (!dashboardIsPermittedLogSource('activity')) {
                return [false, 'activity source not permitted'];
            }
            if (!$serverA['ok']) {
                return [false, 'fixture server unavailable: ' . $serverA['error']];
            }
            foreach (['../../config/uniwamp.json', 'apache', 'C:\\Windows\\win.ini', ''] as $source) {
                $response = br07Http($baseUrl . '/logs.php?source=' . rawurlencode($source));
                if ($response['status'] !== 400) {
                    return [false, 'GET source=' . json_encode($source) . ' returned HTTP ' . $response['status']];
                }
                if (strpos($response['body'], 'Unsupported log source') === false) {
                    return [false, '400 response missing unsupported source message'];
                }
                foreach (['root-canary-5f4d3c', 'hunter2', 'topsecret'] as $canary) {
                    if (strpos($response['body'], $canary) !== false) {
                        return [false, 'unauthorized source leaked ' . $canary];
                    }
                }
            }
            return [true, 'traversal/absolute/non-whitelisted sources rejected directly ([]/false) and over HTTP (400)'];
        });

        br07Check('BR07-T60', static function () use ($serverA, $baseUrl, $mainRoot, $statusResponse): array {
            $state = dashboardLoadState($mainRoot);
            $canaries = ['hunter2', 's3cr3t', 'topsecret', 'tok_9f8e7d', 'root-canary-5f4d3c', 'maria-canary-2b1a09', 'api-canary-7e6d5c'];
            foreach (['databaseRootPassword', 'mariaDbPassword', 'apiToken'] as $secretKey) {
                if (array_key_exists($secretKey, $state['config'])) {
                    return [false, 'public state config exposes ' . $secretKey];
                }
            }
            $apacheError = (string) ($state['lastApacheError'] ?? '');
            $mariaError = (string) ($state['lastMariaDbError'] ?? '');
            if (strpos($apacheError, 'password=[redacted]') === false || strpos($apacheError, 'https://[redacted]@') === false || strpos($apacheError, '<root>') === false) {
                return [false, 'apache error redaction incomplete: ' . $apacheError];
            }
            if (strpos($mariaError, 'secret=[redacted]') === false || strpos($mariaError, 'token=[redacted]') === false || strpos($mariaError, '<root>') === false) {
                return [false, 'mariadb error redaction incomplete: ' . $mariaError];
            }
            foreach ($canaries as $canary) {
                if (strpos($apacheError, $canary) !== false || strpos($mariaError, $canary) !== false) {
                    return [false, 'redacted error still contains ' . $canary];
                }
            }
            if (strpos($apacheError, $mainRoot) !== false || strpos($mariaError, $mainRoot) !== false) {
                return [false, 'redacted error still contains the fixture root path'];
            }
            $direct = dashboardRedactMessage('password=p1 secret: s2 token=t3 https://user:pass@host/x ' . $mainRoot, $mainRoot);
            foreach (['p1', 's2', 't3', 'user:pass', $mainRoot] as $leak) {
                if (strpos($direct, $leak) !== false) {
                    return [false, 'dashboardRedactMessage leaked ' . $leak];
                }
            }
            if (!$serverA['ok']) {
                return [false, 'fixture server unavailable: ' . $serverA['error']];
            }
            $bodies = [];
            if (is_array($statusResponse)) {
                $bodies['status'] = (string) $statusResponse['body'];
            } else {
                $bodies['status'] = br07Http($baseUrl . '/status.php')['body'];
            }
            foreach (['/overview.php', '/services.php', '/logs.php', '/vhosts.php', '/php-extensions.php', '/projects.php', '/apache-modules.php'] as $path) {
                $response = br07Http($baseUrl . $path);
                if ($response['status'] !== 200 || br07PageHasPhpDiagnostics($response['body'])) {
                    return [false, 'GET ' . $path . ' HTTP ' . $response['status'] . ' or diagnostics'];
                }
                $bodies[$path] = $response['body'];
            }
            foreach ($bodies as $label => $body) {
                foreach ($canaries as $canary) {
                    if (strpos($body, $canary) !== false) {
                        return [false, $label . ' response contains credential canary ' . $canary];
                    }
                }
                if (strpos($body, 'password=hunter2') !== false || stripos($body, 'root:s3cr3t@') !== false) {
                    return [false, $label . ' response contains unredacted credential'];
                }
            }
            $encoded = json_decode($bodies['status'], true);
            if (!is_array($encoded) || !isset($encoded['dashboard']['lastApacheError'])) {
                return [false, 'status JSON missing redacted lastApacheError'];
            }
            if (strpos((string) $encoded['dashboard']['lastApacheError'], 'password=[redacted]') === false) {
                return [false, 'status JSON lastApacheError not redacted'];
            }
            return [true, '7 credential canaries absent from state and 8 HTTP responses; errors redacted with <root> placeholder'];
        });
    } catch (Throwable $exception) {
        echo 'BR07_WORKER_ERROR|' . $slot . '|' . br07SingleLine($exception->getMessage()) . "\n";
    }

    br07CleanupRuntime();

    $failedCount = 0;
    foreach ($expectedIds as $expectedId) {
        if (!isset($GLOBALS['br07WorkerResults'][$expectedId])) {
            $GLOBALS['br07WorkerResults'][$expectedId] = ['passed' => false, 'detail' => 'check did not run'];
            $GLOBALS['br07WorkerOrder'][] = $expectedId;
        }
    }
    foreach ($GLOBALS['br07WorkerOrder'] as $id) {
        $entry = $GLOBALS['br07WorkerResults'][$id];
        if (!$entry['passed']) {
            $failedCount++;
        }
        echo 'BR07_CHECK|' . $slot . '|' . $id . '|' . ($entry['passed'] ? 'PASS' : 'FAIL') . '|' . br07SingleLine((string) $entry['detail']) . "\n";
    }
    $setupWarnings = $GLOBALS['br07SetupWarnings'];
    foreach ($setupWarnings as $warning) {
        echo 'BR07_SETUP_WARNING|' . $slot . '|' . br07SingleLine((string) $warning) . "\n";
    }
    echo 'BR07_WORKER_SUMMARY|' . $slot . '|' . count($GLOBALS['br07WorkerOrder']) . '|' . $failedCount . '|' . count($setupWarnings) . "\n";
    return ($failedCount === 0 && $setupWarnings === []) ? 0 : 1;
}

// ---------------------------------------------------------------------------
// Main process
// ---------------------------------------------------------------------------

function br07Main(string $repoRoot, string $dashboardDir, array $expectedWorkerIds): int
{
    $runtimeExes = br07DiscoverRuntimes($repoRoot);
    $runtimes = [];
    $unavailable = [];
    foreach ($runtimeExes as $exe) {
        $slot = br07Slot($exe);
        $probe = br07RunProcess([$exe, '-r', 'echo PHP_VERSION;'], $repoRoot, 15);
        $version = trim($probe['stdout']);
        if ($probe['launchError'] !== '' || $probe['timedOut'] || $probe['exitCode'] !== 0 || preg_match('/^\d+\.\d+\.\d+$/', $version) !== 1) {
            $reason = $probe['launchError'] !== '' ? $probe['launchError'] : ($probe['timedOut'] ? 'timed out' : 'exit ' . $probe['exitCode'] . ' output ' . br07SingleLine($version . ' ' . $probe['stderr']));
            $unavailable[] = $slot . ' (' . $reason . ')';
            continue;
        }
        $runtimes[$slot] = [
            'exe' => $exe,
            'slot' => $slot,
            'version' => $version,
            'major' => (int) strtok($version, '.'),
        ];
    }

    $versionList = [];
    foreach ($runtimes as $slot => $runtime) {
        $versionList[] = $slot . '=' . $runtime['version'];
    }
    echo 'BR07 dashboard runtimes: ' . ($versionList === [] ? 'none' : implode(', ', $versionList)) . PHP_EOL;
    if ($unavailable !== []) {
        echo 'BR07 unavailable runtimes: ' . implode('; ', $unavailable) . PHP_EOL;
    }
    if ($runtimes === []) {
        echo 'Qualification gap: PHP runtimes are unavailable.' . PHP_EOL;
        return 2;
    }

    $phpFiles = glob($dashboardDir . DIRECTORY_SEPARATOR . '*.php') ?: [];
    sort($phpFiles);

    $lint = [];
    foreach ($runtimes as $slot => $runtime) {
        $failures = [];
        foreach ($phpFiles as $file) {
            $run = br07RunProcess([$runtime['exe'], '-l', $file], $repoRoot, 20);
            $output = trim($run['stdout'] . ' ' . $run['stderr']);
            if ($run['launchError'] !== '' || $run['timedOut'] || $run['exitCode'] !== 0 || stripos($output, 'No syntax errors') === false) {
                $failures[] = basename($file) . ': ' . br07SingleLine($output);
            }
        }
        $lint[$slot] = [
            'ok' => $failures === [],
            'detail' => 'php -l on ' . count($phpFiles) . ' dashboard files @ ' . $runtime['version']
                . ($failures !== [] ? '; failures: ' . implode(' | ', $failures) : ''),
        ];
    }

    $workers = [];
    foreach ($runtimes as $slot => $runtime) {
        $run = br07RunProcess([$runtime['exe'], __FILE__, '--worker'], $repoRoot, 120);
        $checks = [];
        $protocolErrors = [];
        $setupWarnings = [];
        $summarySeen = false;
        foreach (preg_split('/\r\n|\r|\n/', $run['stdout']) ?: [] as $line) {
            $line = trim($line);
            if ($line === '') {
                continue;
            }
            if (strpos($line, 'BR07_CHECK|') === 0) {
                $parts = explode('|', $line, 5);
                if (count($parts) < 5 || $parts[1] !== $slot) {
                    $protocolErrors[] = 'malformed check line: ' . br07SingleLine($line);
                    continue;
                }
                $id = $parts[2];
                if (isset($checks[$id])) {
                    $protocolErrors[] = 'duplicate check result: ' . $id;
                    continue;
                }
                $checks[$id] = ['passed' => $parts[3] === 'PASS', 'detail' => $parts[4]];
                continue;
            }
            if (strpos($line, 'BR07_WORKER_SUMMARY|') === 0) {
                $summarySeen = true;
                continue;
            }
            if (strpos($line, 'BR07_SETUP_WARNING|') === 0) {
                $parts = explode('|', $line, 3);
                $setupWarnings[] = $parts[2] ?? br07SingleLine($line);
                continue;
            }
            if (strpos($line, 'BR07_WORKER_ERROR|') === 0) {
                $parts = explode('|', $line, 3);
                $protocolErrors[] = 'worker error: ' . ($parts[2] ?? br07SingleLine($line));
                continue;
            }
            $protocolErrors[] = 'unexpected output: ' . br07SingleLine($line);
        }
        $errorParts = [];
        if ($run['launchError'] !== '') {
            $errorParts[] = 'launch failed: ' . $run['launchError'];
        }
        if ($run['timedOut']) {
            $errorParts[] = 'worker timed out after 120s';
        }
        if (trim($run['stderr']) !== '') {
            $errorParts[] = 'stderr: ' . br07SingleLine($run['stderr']);
        }
        if (!$summarySeen) {
            $errorParts[] = 'missing worker summary';
        }
        if ($run['exitCode'] !== 0) {
            $errorParts[] = 'exit code ' . $run['exitCode'];
        }
        foreach ($setupWarnings as $warning) {
            $errorParts[] = 'setup warning: ' . $warning;
        }
        $errorParts = array_merge($errorParts, $protocolErrors);
        $missing = [];
        foreach ($expectedWorkerIds as $id) {
            if (!isset($checks[$id])) {
                $missing[] = $id;
                $checks[$id] = ['passed' => false, 'detail' => 'worker did not report this check'];
            }
        }
        if ($missing !== []) {
            $errorParts[] = 'missing checks: ' . implode(', ', $missing);
        }
        $extra = array_diff(array_keys($checks), $expectedWorkerIds);
        if ($extra !== []) {
            $errorParts[] = 'unexpected checks: ' . implode(', ', $extra);
        }
        $workers[$slot] = [
            'checks' => $checks,
            'error' => implode('; ', $errorParts),
        ];
        foreach ($checks as $id => $check) {
            if (in_array($id, $expectedWorkerIds, true)) {
                echo $id . '[' . $slot . '] ' . ($check['passed'] ? 'PASS' : 'FAIL') . ' - ' . $check['detail'] . PHP_EOL;
            }
        }
        if ($workers[$slot]['error'] !== '') {
            echo 'BR07 worker diagnostics [' . $slot . ']: ' . $workers[$slot]['error'] . PHP_EOL;
        }
    }

    $canonical = [];
    $record = static function (string $id, string $status, string $detail) use (&$canonical): void {
        $canonical[$id] = ['status' => $status, 'detail' => $detail];
    };

    $php74 = $runtimes['php74'] ?? null;
    if ($php74 === null) {
        $record('BR07-T46', 'DEFERRED', 'PHP 7.4 runtime unavailable');
        $record('BR07-T47', 'DEFERRED', 'PHP 7.4 runtime unavailable');
        $record('BR07-T48', 'DEFERRED', 'PHP 7.4 runtime unavailable');
    } else {
        $record('BR07-T46', $lint['php74']['ok'] ? 'PASS' : 'FAIL', $lint['php74']['detail']);
        foreach (['BR07-T47', 'BR07-T48'] as $id) {
            $check = $workers['php74']['checks'][$id] ?? ['passed' => false, 'detail' => 'missing'];
            $passed = $check['passed'] && $workers['php74']['error'] === '';
            $detail = $check['detail'] . ($workers['php74']['error'] !== '' ? '; worker: ' . $workers['php74']['error'] : '');
            $record($id, $passed ? 'PASS' : 'FAIL', $detail);
        }
    }

    $eightRuntimes = array_filter($runtimes, static function (array $runtime): bool {
        return $runtime['major'] >= 8;
    });
    if ($eightRuntimes === []) {
        $record('BR07-T49', 'DEFERRED', 'no PHP 8.x runtime available');
    } else {
        $failures = [];
        $versions = [];
        foreach ($eightRuntimes as $slot => $runtime) {
            $versions[] = $slot . '=' . $runtime['version'];
            if (!$lint[$slot]['ok']) {
                $failures[] = $slot . ' lint: ' . $lint[$slot]['detail'];
            }
            if ($workers[$slot]['error'] !== '') {
                $failures[] = $slot . ' worker: ' . $workers[$slot]['error'];
            }
            foreach ($expectedWorkerIds as $id) {
                $check = $workers[$slot]['checks'][$id];
                if (!$check['passed']) {
                    $failures[] = $slot . ' ' . $id . ': ' . $check['detail'];
                }
            }
        }
        $record(
            'BR07-T49',
            $failures === [] ? 'PASS' : 'FAIL',
            $failures === []
                ? 'same functional suite passed in ' . implode(', ', $versions) . ' (lint + ' . count($expectedWorkerIds) . ' checks each)'
                : implode(' | ', $failures)
        );
    }

    $functionalIds = [
        'BR07-T50', 'BR07-T51', 'BR07-T52', 'BR07-T53', 'BR07-T54', 'BR07-T55',
        'BR07-T56', 'BR07-T57', 'BR07-T58', 'BR07-T59', 'BR07-T60',
    ];
    foreach ($functionalIds as $id) {
        $failures = [];
        $slots = [];
        foreach ($runtimes as $slot => $runtime) {
            $slots[] = $slot;
            $check = $workers[$slot]['checks'][$id] ?? ['passed' => false, 'detail' => 'worker did not report this check'];
            if (!$check['passed']) {
                $failures[] = $slot . ': ' . $check['detail'];
            }
            if ($workers[$slot]['error'] !== '') {
                $failures[] = $slot . ' worker: ' . $workers[$slot]['error'];
            }
        }
        if ($failures === []) {
            $record($id, 'PASS', implode(', ', $slots) . ' passed');
        } else {
            $record($id, 'FAIL', implode(' | ', array_values(array_unique($failures))));
        }
    }

    foreach ($canonical as $id => $entry) {
        echo $id . ' ' . $entry['status'] . ' - ' . $entry['detail'] . PHP_EOL;
    }

    $passed = 0;
    $failed = 0;
    $deferred = 0;
    foreach ($canonical as $entry) {
        if ($entry['status'] === 'PASS') {
            $passed++;
        } elseif ($entry['status'] === 'FAIL') {
            $failed++;
        } else {
            $deferred++;
        }
    }
    echo 'BR07 dashboard checks: ' . $passed . '/' . count($canonical) . ' passed, ' . $failed . ' failed, ' . $deferred . ' deferred' . PHP_EOL;
    return $failed === 0 ? 0 : 1;
}
