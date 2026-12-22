# BR07 Dashboard Compatibility

## PHP 7.4 compatibility

- `dashboardStrStartsWith`, `dashboardStrContains`, `dashboardStrEndsWith` live in
  `home/dashboard/shared.php` and replace PHP 8-only `str_starts_with`/`str_contains`/`str_ends_with`.
  They are case-sensitive and return true for an empty needle, matching PHP 8 semantics.
- All `home/dashboard/*.php` files pass `php -l` on the repository runtimes 7.4.33, 8.2.32, 8.3.32,
  8.4.23 and 8.5.8. No installer profile was added; the bundled profile set is unchanged.
- `scripts/verify-br07-dashboard.php` discovers runtimes under `runtime/php/php*/php.exe` dynamically,
  lints every dashboard PHP file with each runtime, and runs behavioural checks against a disposable
  fixture root using a loopback-only PHP 7.4 built-in server. It reports a qualification gap if no
  PHP 7.4 runtime is present.

## Verified service status

`home/dashboard/compat.php` classifies each service from observable facts: PID marker present/fresh
(300 s), process image match, loopback port reachability, and Windows `netstat -ano` listener PID
ownership when a marker exists. States: `running-verified`, `reachable-unverified`, `starting`,
`stopped`, `foreign-listener`, `degraded`, `unavailable`, `unknown`. Only `running-verified` sets
`apacheRunning`/`mariaDbRunning`; an unrelated listener on the configured port is never reported as a
healthy UniWamp instance. State and labels are exposed in dashboard state/status JSON; PIDs are cleared
unless verified and are not added to public JSON. `lastApacheError`/`lastMariaDbError` are redacted
for credentials (`password=`, `token=`, URL userinfo) and installation root before output.

## Bounded log reading

- Fixed limits: 65536 bytes per read, maximum 200 displayed lines, 4000 characters per line (constants in `shared.php`).
- Only the `activity` log source is permitted; `logs.php?source=...` with any other value returns HTTP 400.
  File access resolves through `realpath` under `logs/` and rejects symlinks/paths outside the logs directory.
- Missing or unreadable files return an empty list without error. CRLF and LF are handled.
- Multibyte text is preserved; a pure-PHP UTF-8 scrubber handles the absence of mbstring in the bundled
  runtimes. A huge single line without newline is truncated to the last 4000 characters.
- Dashboard errors are rendered through the existing escaping; POST and other write methods remain rejected.

## Check results (this tree, 2026-12-22, BR07-D)

Command: `runtime/php/php74/php.exe scripts/verify-br07-dashboard.php` — exit 0,
`BR07 dashboard checks: 15/15 passed, 0 failed, 0 deferred`; the script discovered and ran the
matrix on all five bundled runtimes in one invocation (`BR07 dashboard runtimes: php74=7.4.33,
php82=8.2.32, php83=8.3.32, php84=8.4.23, php85=8.5.8`).

Available runtimes (all bundled under `runtime/php/`; nothing downloaded or installed):

| Runtime | Executable path | Version | Exit code | Checks | Passed | Failed |
|---|---|---|---|---|---|---|
| php74 | `runtime/php/php74/php.exe` | 7.4.33 | 0 | 15 | 15 | 0 |
| php82 | `runtime/php/php82/php.exe` | 8.2.32 | 0 | 15 | 15 | 0 |
| php83 | `runtime/php/php83/php.exe` | 8.3.32 | 0 | 15 | 15 | 0 |
| php84 | `runtime/php/php84/php.exe` | 8.4.23 | 0 | 15 | 15 | 0 |
| php85 | `runtime/php/php85/php.exe` | 8.5.8 | 0 | 15 | 15 | 0 |

Each runtime executed the syntax lint (`T46`, 11 dashboard files) plus 13 functional checks against a
disposable fixture root using that runtime's loopback-only PHP built-in server; every runtime also
passed the PHP 7.4 and PHP 8.x cross-runtime summary rows (`T49`). The aggregate summary line
reports 15 checks:
`T47` modules page, `T48` filtered projects page, `T49` same functional suite on PHP 8.2–8.5,
`T50` string helper edge cases, `T51` status JSON, `T52` POST rejection, `T53` HTML escaping,
`T54` foreign listener, `T55` stale marker/labels, `T56` missing and empty `activity.log` plus missing
runtime tree reported safely, `T57` bounded 8,100,191-byte log tail (200 lines, peak memory delta
0 bytes), `T58` multibyte (Gujarati, Hindi, Japanese), CRLF/LF, invalid-byte scrub, 4000-character
line cap and boundary tail valid UTF-8, `T59` unauthorized log source rejection (direct and HTTP 400),
`T60` 7 credential canaries absent from state and 8 HTTP responses, errors redacted with `<root>`.

Live service integration was not exercised: no real Apache or MariaDB service was started, and
syntax/consumer parsing is reported separately from live readiness.
