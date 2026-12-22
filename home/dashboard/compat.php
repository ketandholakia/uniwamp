<?php
declare(strict_types=1);

function dashboardClassifyService(array $facts): string
{
    if (!($facts['probeAvailable'] ?? true)) {
        return 'unavailable';
    }
    $markerPresent = !empty($facts['markerPresent']);
    $markerFresh = !empty($facts['markerFresh']);
    $processMatches = !empty($facts['processMatches']);
    $portOpen = !empty($facts['portOpen']);
    $listenerOwned = $facts['listenerOwned'] ?? null;

    if ($portOpen) {
        if ($listenerOwned === false) {
            return 'foreign-listener';
        }
        if ($markerPresent && $markerFresh && $processMatches) {
            return 'running-verified';
        }
        return 'reachable-unverified';
    }
    if ($markerPresent && $markerFresh && $processMatches) {
        return 'starting';
    }
    if ($markerPresent && $processMatches) {
        return 'degraded';
    }
    return 'stopped';
}

function dashboardServiceStateLabel(string $state): string
{
    switch ($state) {
        case 'running-verified':
            return 'Running (verified)';
        case 'reachable-unverified':
            return 'Reachable (unverified)';
        case 'starting':
            return 'Starting';
        case 'foreign-listener':
            return 'Foreign listener';
        case 'degraded':
            return 'Degraded';
        case 'unavailable':
            return 'Unavailable';
        case 'unknown':
            return 'Unknown';
        default:
            return 'Stopped';
    }
}

function dashboardPidMarkerFresh(string $pidFile): bool
{
    if (!is_file($pidFile)) {
        return false;
    }
    $modified = @filemtime($pidFile);
    return $modified !== false && (time() - $modified) <= DASHBOARD_PID_MARKER_FRESH_SECONDS;
}

function dashboardCoreListeningPids(int $port): ?array
{
    $result = dashboardRunCommand('netstat -ano -p tcp');
    if (!$result['success']) {
        return null;
    }
    $pids = [];
    foreach (preg_split('/\r\n|\r|\n/', $result['output']) ?: [] as $line) {
        $line = trim($line);
        if ($line === '' || stripos($line, 'LISTENING') === false) {
            continue;
        }
        $parts = preg_split('/\s+/', $line) ?: [];
        if (count($parts) < 5) {
            continue;
        }
        $local = $parts[1];
        $colon = strrpos($local, ':');
        if ($colon === false) {
            continue;
        }
        if ((int) substr($local, $colon + 1) !== $port) {
            continue;
        }
        $pid = (int) end($parts);
        if ($pid > 0 && !in_array($pid, $pids, true)) {
            $pids[] = $pid;
        }
    }
    return $pids;
}

function dashboardVerifiedServiceState(string $kind, array $config, array $paths, int $port): array
{
    $key = $kind === 'apache' ? 'apache' : 'mariaDb';
    $pidFile = $kind === 'apache'
        ? ($paths['apachePidFile'] ?? '')
        : ($paths['mariadbPidFile'] ?? ($paths['mariaDbPidFile'] ?? ''));
    $pid = (is_string($pidFile) && $pidFile !== '') ? dashboardReadPid($pidFile) : 0;
    $markerPresent = $pid > 0;
    $markerFresh = $markerPresent && dashboardPidMarkerFresh($pidFile);
    $processMatches = false;
    if ($markerPresent) {
        if ($kind === 'apache') {
            $processMatches = dashboardCoreProcessMatchesImage($pid, ['httpd.exe', 'apache.exe']);
        } else {
            $processMatches = dashboardCoreProcessMatchesImage($pid, ['mysqld.exe', 'mariadbd.exe']);
        }
    }
    $portOpen = false;
    if ($port > 0) {
        $socket = @fsockopen('127.0.0.1', $port, $errorCode, $errorMessage, 0.2);
        if (is_resource($socket)) {
            $portOpen = true;
            @fclose($socket);
        }
    }
    $listenerOwned = null;
    if ($portOpen && $markerPresent) {
        $listening = dashboardCoreListeningPids($port);
        if ($listening === null) {
            $listenerOwned = null;
        } else {
            $listenerOwned = in_array($pid, $listening, true)
                ? true
                : (count($listening) > 0 ? false : null);
        }
    }
    $state = dashboardClassifyService([
        'probeAvailable' => true,
        'markerPresent' => $markerPresent,
        'markerFresh' => $markerFresh,
        'processMatches' => $processMatches,
        'portOpen' => $portOpen,
        'listenerOwned' => $listenerOwned,
    ]);
    return [
        'state' => $state,
        'label' => dashboardServiceStateLabel($state),
        'running' => $state === 'running-verified',
        'portOpen' => $portOpen,
    ];
}

function dashboardApplyVerifiedStates(array $state, string $root): array
{
    $config = $state['config'] ?? [];
    $paths = $state['paths'] ?? [];
    if (!is_array($config) || !is_array($paths) || !isset($paths['apachePidFile'], $paths['mariaDbPidFile'])) {
        return $state;
    }
    $apache = dashboardVerifiedServiceState('apache', $config, $paths, (int) ($config['httpPort'] ?? 8080));
    $mariaDb = dashboardVerifiedServiceState('mariaDb', $config, $paths, (int) ($config['databasePort'] ?? 3307));
    $config['apacheState'] = $apache['state'];
    $config['mariaDbState'] = $mariaDb['state'];
    $config['apacheStatus'] = $apache['label'];
    $config['mariaDbStatus'] = $mariaDb['label'];
    $config['apacheRunning'] = $apache['running'];
    $config['mariaDbRunning'] = $mariaDb['running'];
    $config['apachePid'] = $apache['running'] ? (int) ($config['apachePid'] ?? 0) : 0;
    $config['mariaDbPid'] = $mariaDb['running'] ? (int) ($config['mariaDbPid'] ?? 0) : 0;
    $config['lastApacheError'] = dashboardRedactMessage((string) ($config['lastApacheError'] ?? ''), $root);
    $config['lastMariaDbError'] = dashboardRedactMessage((string) ($config['lastMariaDbError'] ?? ''), $root);
    $state['config'] = $config;
    return $state;
}

function dashboardIsPermittedLogSource(string $source): bool
{
    return in_array($source, ['activity'], true);
}

function dashboardUtf8Clean(string $value): string
{
    if ($value === '') {
        return '';
    }
    if (function_exists('mb_check_encoding') && mb_check_encoding($value, 'UTF-8')) {
        return $value;
    }
    if (preg_match('//u', $value) === 1) {
        return $value;
    }
    if (function_exists('iconv')) {
        $converted = @iconv('UTF-8', 'UTF-8//IGNORE', $value);
        if ($converted !== false && preg_match('//u', $converted) === 1) {
            return $converted;
        }
    }
    $result = '';
    $length = strlen($value);
    $index = 0;
    while ($index < $length) {
        $byte = ord($value[$index]);
        if ($byte < 0x80) {
            $result .= $value[$index];
            $index++;
            continue;
        }
        $extra = 0;
        if ($byte >= 0xC2 && $byte <= 0xDF) {
            $extra = 1;
        } elseif ($byte >= 0xE0 && $byte <= 0xEF) {
            $extra = 2;
        } elseif ($byte >= 0xF0 && $byte <= 0xF4) {
            $extra = 3;
        }
        if ($extra === 0) {
            $index++;
            continue;
        }
        $candidate = substr($value, $index, $extra + 1);
        if (strlen($candidate) === $extra + 1 && preg_match('//u', $candidate) === 1) {
            $result .= $candidate;
            $index += $extra + 1;
        } else {
            $index++;
        }
    }
    return $result;
}

function dashboardReadBoundedTail(string $file, int $maxLines = 20, int $maxBytes = DASHBOARD_LOG_TAIL_BYTES): array
{
    $maxLines = max(1, min($maxLines, DASHBOARD_LOG_MAX_LINES));
    $maxBytes = max(1, min($maxBytes, DASHBOARD_LOG_TAIL_BYTES));
    if ($file === '' || !is_file($file) || is_link($file) || !is_readable($file)) {
        return [];
    }
    $handle = @fopen($file, 'rb');
    if ($handle === false) {
        return [];
    }
    try {
        $size = @filesize($file);
        $offset = ($size !== false && $size > $maxBytes) ? $size - $maxBytes : 0;
        if ($offset > 0 && fseek($handle, $offset) !== 0) {
            return [];
        }
        $chunk = '';
        while (!feof($handle) && strlen($chunk) <= $maxBytes) {
            $part = fread($handle, $maxBytes + 1 - strlen($chunk));
            if ($part === false || $part === '') {
                break;
            }
            $chunk .= $part;
        }
    } finally {
        fclose($handle);
    }
    if ($offset > 0) {
        $firstNewline = strpos($chunk, "\n");
        if ($firstNewline !== false) {
            $chunk = substr($chunk, $firstNewline + 1);
        } else {
            $chunk = substr($chunk, -DASHBOARD_LOG_MAX_LINE_CHARS);
        }
    }
    $chunk = dashboardUtf8Clean($chunk);
    $lines = preg_split('/\r\n|\r|\n/', $chunk) ?: [];
    $result = [];
    foreach ($lines as $line) {
        if (strlen($line) > DASHBOARD_LOG_MAX_LINE_CHARS) {
            $line = substr($line, -DASHBOARD_LOG_MAX_LINE_CHARS);
            $line = dashboardUtf8Clean($line);
        }
        if (trim($line) === '') {
            continue;
        }
        $result[] = $line;
    }
    if (count($result) > $maxLines) {
        $result = array_slice($result, -$maxLines);
    }
    return $result;
}

function dashboardReadPermittedLog(string $root, string $source, int $maxLines = 20): array
{
    if (!dashboardIsPermittedLogSource($source)) {
        return [];
    }
    $logsDir = realpath($root . DIRECTORY_SEPARATOR . 'logs');
    if ($logsDir === false) {
        return [];
    }
    $allowed = ['activity' => $logsDir . DIRECTORY_SEPARATOR . 'activity.log'];
    $file = $allowed[$source] ?? null;
    if ($file === null) {
        return [];
    }
    $realFile = realpath($file);
    if ($realFile === false || strpos($realFile, $logsDir . DIRECTORY_SEPARATOR) !== 0) {
        return [];
    }
    return dashboardReadBoundedTail($realFile, $maxLines, DASHBOARD_LOG_TAIL_BYTES);
}
