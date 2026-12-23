# BR08-E — Upgrade, downgrade and uninstall safeguards

Implemented in `installer/UniWamp.Common.issinc` ([Code] + `[Setup]` + template
`[Files]` line). Profile definitions, the shared AppId, and all BR08-B verifier
results (30/30 + negative controls 43/43 + `build-installer.bat validate`
30/30) are preserved with the modified source.

## 1. Installed-version detection

`GetInstalledDisplayVersion` reads the Inno Setup uninstall registry key for the
shared AppId — `HKLM64\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{B1E4A0B5-4D8E-4D2A-8D1B-9D7D2A77F3C1}_is1\DisplayVersion`
(HKCU64 fallback) — written by every previous UniWamp installer regardless of
profile. Access is read-only; no user files are read or modified. DisplayVersion
carries the semantic version including pre-release suffix (`0.2.0-beta`).

## 2. Version comparison with pre-release handling

`ParseUniWampVersion` (strict digit parser via `TryParseInteger` — Inno Pascal
Script lacks `PosEx`/`TryStrToInt`/`Val`, solved with a manual second-dot loop
and digit-by-digit parse) reduces `X.Y.Z[-pre]` to a numeric triple plus
pre-release text. `CompareUniWampVersions`:

| Installed | Candidate | Relation |
|---|---|---|
| 0.2.0 | 0.3.0 | upgrade |
| 0.2.0-beta | 0.2.0 | upgrade (stable beats equal-numbered prerelease) |
| 0.2.0 | 0.2.0-beta | downgrade (prerelease is older than stable) |
| 0.2.0-beta | 0.2.0-beta | repair/reinstall |
| 0.2.0-alpha | 0.2.0-beta | upgrade (lexical prerelease order) |
| **0.2.0-rc.1 (installed)** | **0.2.0-beta (candidate)** | **downgrade blocked** (`beta` < `rc.1` lexically — the operator's spot-check example) |
| **0.2.0-beta (installed)** | **0.2.0-rc.1 (candidate)** | **upgrade allowed** (`rc.1` > `beta`) |
| 0.3.0 | 0.2.0-beta | downgrade |
| unparsable/absent | any | never blocks (first install / legacy install) |

**Pre-release ordering contract (explicit, per BR08-E operator spot-check 2):**
when the numeric triple is equal and BOTH versions carry a pre-release
suffix, the comparison is a deterministic, case-insensitive **lexical
comparison of the entire pre-release string** (implemented in
`CompareUniWampVersions` in `installer/UniWamp.Common.issinc`; stable always
beats an equal-numbered pre-release). Consequently `0.2.0-rc.1` upgrades
`0.2.0-beta` (correct semver direction), and numeric pre-release increments
within the same family compare lexically (e.g. `beta.10` sorts before
`beta.2`). **Release process rule**: numeric pre-release increments (beta.2 →
beta.10) must bump the numeric version (0.2.0 → 0.2.1) or use an
alphabetically increasing suffix, because the installer deliberately does not
implement full dot-separated semver prerelease ordering in Inno Pascal Script.
This behavior is deterministic and documented; the downgrade gate treats any
lexically-older equal-numbered candidate as a blocked downgrade.

## 3. Downgrade protection gate

`IsDowngradeOverExistingInstall` is invoked from `PrepareToInstall` **after**
the profile-transition gate and **before** any payload file is written. A
detected downgrade aborts with an actionable message (recovery guidance; user
state explicitly declared untouched). In `/SILENT` and `/VERYSILENT` modes the
aborted setup exits non-zero. Same-version repair and forward upgrades proceed
unchanged.

## 4. Template and user-data uninstall preservation

- Default templates `[Files]` line now carries `onlyifdoesntexist
  uninsneveruninstall`: upgrades never overwrite existing (possibly
  user-modified) template files, and uninstall never removes them (BR08-B's
  NQ-53 note resolved in source).
- User-state `[Dirs]` entries keep `uninsneveruninstall` (config, generated
  config, recovery, logs, backups, ssl, tmp, vhosts, www, MariaDB data, cmder
  config).
- **No `[InstallDelete]` or `[UninstallDelete]` sections exist** in the
  installer source — uninstall removes only installer-owned files recorded in
  the automatic uninstall log; user projects, databases, local configuration,
  virtual hosts, SSL certificates, backups and modified templates are never
  delete targets.
- The payload `.iss` exclusions (httpd.conf, my.ini, data dirs, cmder config,
  WinSCP state, composer auth/cache) continue to prevent user-modified local
  configuration from being overwritten during upgrade; BR08-D added git-meta
  and conf/config certificate content classification so user-installed
  certificates never enter the payload at all.

## 5. Static-proof suite (cannot be silently removed)

`verify-br08-installer-compile.ps1` T04–T06 scan the REAL `.issinc` on every
run for: version-detection functions and the shared-AppId key, the downgrade
gate + its user-facing message, the template preservation flags, and the
absence of `[InstallDelete]`/`[UninstallDelete]`. Each check is proven
non-vacuous by an in-suite mutation test: a copy of the source with the
safeguard stripped is scanned and MUST produce findings (T05 downgrade tokens,
T06 `uninsneveruninstall`) — removing a safeguard from the real source fails
the next suite run.
