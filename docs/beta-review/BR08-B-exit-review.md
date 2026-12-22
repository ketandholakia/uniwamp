# BR08-B Exit Review

Date: 2026-12-22. Branch: `main`.
Parent checkpoint: `5965732d4fc5e74c3c69b689c9235986870b9dae`
(`docs(br08-a): checkpoint approved installer audit and decisions`, not pushed).
BR08-B changes form a separate local checkpoint commit on `main`; nothing was pushed, tagged,
signed, or published.

**Verdict: BR08-B CHECKPOINT COMPLETE — INSTALLER COMPILATION DEFERRED.**

The installer standardization, payload correctness, upgrade-safety source changes, automated
checks, documentation and native-qualification records are complete for review. Inno Setup
(`ISCC.exe`) is not installed on this host, so no installer was compiled, no compiled payload was
inspected, and no native installation, upgrade, or uninstall was executed. Actual installer
compilation is **not** reported as passed.

## Implementation inventory

| Area | Change | Files |
| --- | --- | --- |
| Active profile wrappers | Five wrappers define only `InstallerProfileName` (`PHP82`, `PHP83`, `PHP84`, `PHP85`, `Full`) and include `UniWamp.Common.issinc`. | `installer/UniWamp.Php82.iss`, `UniWamp.Php83.iss`, `UniWamp.Php84.iss`, `UniWamp.Php85.iss`, `UniWamp.Full.iss` |
| Legacy wrapper disposition | `UniWamp.iss`, `UniWamp.Minimum.iss`, `UniWamp.Standard.iss` fail with an explicit retirement `#error` listing the active wrappers; no payload or include remains. Legacy selector macros are rejected. | `installer/UniWamp.iss`, `UniWamp.Minimum.iss`, `UniWamp.Standard.iss`, `UniWamp.Common.issinc:10-40` |
| Version identity | Single source `0.2.0-beta` / `v0.2.0-beta` / `0.2.0.0`; Setup metadata, output names, and manifest generator read it. Legacy selectors retained for old names, plus `PHP85` and `Full`. | `installer/UniWamp.Version.issinc`, `UniWamp.Common.issinc:2-8,85`, `GenerateDistributionManifest.ps1` |
| Installation identity | Shared `AppId`, `DefaultDirName={userdocs}\UniWamp`, `UsePreviousAppDir=yes`, `UsePreviousGroup=yes`, `AppMutex` matching `src/UniWamp.dpr`, `PrivilegesRequired=admin`. No side-by-side installations. | `installer/UniWamp.Common.issinc:88-99`, `src/UniWamp.dpr` |
| Windows architecture policy | `ArchitecturesAllowed=x64compatible`, `ArchitecturesInstallIn64BitMode=x64compatible`, no `x86compatible`; app remains Win32. | `installer/UniWamp.Common.issinc:91-92`, `src/UniWamp.dproj` |
| Required PHP payload | Each single-PHP profile stages only its own `runtime\php\phpXX`; `Full` stages PHP 8.2, 8.3, 8.4, and 8.5; common tools and Node.js once; Full-only tools only in Full; PHP 7.4 is not a profile. | wrappers, `UniWamp.Common.issinc:123-192` |
| User-data preservation | Mutable config excluded, templates `onlyifdoesntexist`, user/data directories `uninsneveruninstall`, no `[InstallDelete]`/`[UninstallDelete]`, no deletion primitives, no forced process termination, `CloseApplications=no`. | `installer/UniWamp.Common.issinc` |
| Upgrade/path guards | Path syntax/length, local fixed drive, ancestor exists/writable, profile transition (Full to single blocked; unknown fails closed), recovery journal, owned-service identity markers, locked runtime files. | `installer/UniWamp.Common.issinc:278-650` |
| Build wrapper | Explicit profile argument (`PHP82|PHP83|PHP84|PHP85|Full|all|validate`), usage/unsupported exit 2, `validate` runs verifier without ISCC/Delphi/redist, `UNIWAMP_ISCC`/Program Files/PATH discovery, missing compiler exit 1, compiler exit-code propagation, optional app rebuild (`UNIWAMP_SKIP_APP_BUILD=1`), no manifest regeneration, no signing/publishing. | `installer/build-installer.bat` |
| Verification tooling | New verifier: ISPP-subset simulator, static checks `BR08B-T01`..`T30`, build-wrapper fixtures, manifest-unchanged check, `-NegativeControls` (12 synthetic mutations). | `scripts/verify-br08-installer-profiles.ps1` |

## Active profiles and legacy wrappers

- Active: `UniWamp.Php82.iss` (PHP82), `UniWamp.Php83.iss` (PHP83), `UniWamp.Php84.iss` (PHP84),
  `UniWamp.Php85.iss` (PHP85), `UniWamp.Full.iss` (Full). See `BR08-B-profile-matrix.md`.
- Retired: `UniWamp.iss`, `UniWamp.Minimum.iss`, `UniWamp.Standard.iss` — explicit `#error`.
- Version identity source: `installer/UniWamp.Version.issinc`.
- Architecture policy: x64 Windows (`x64compatible`), app compiled Win32.

## Upgrade policy and ownership

`BR08-B-upgrade-policy.md` records the ownership matrix (application executable, bundled
runtimes, default templates, existing user configuration, user project directories, database
data, certificates and private keys, backup archives, custom runtimes, recovery artifacts,
external document roots), the eight pre-installation gates, the profile-transition matrix, and
twelve upgrade scenarios with expected behavior, implemented protection, source location,
remaining risks, and native qualification requirement. One acknowledged gap is recorded: there is
no installed-version comparison, so running an older same-profile installer over a newer install
is structurally allowed (Full to single-PHP downgrade remains blocked). Static checks prove the
declarations, not actual upgrade/uninstall behavior.

## Validation results on this tree

| Check | Result | Exit code |
| --- | --- | --- |
| `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify-br08-installer-profiles.ps1 -RepoRoot .` | 30 found, 30 passed, 0 failed | 0 |
| Same with `-NegativeControls` | 42 found (30 checks + 12 synthetic controls), 42 passed, 0 failed | 0 |
| `installer/build-installer.bat validate` | 30 found, 30 passed, 0 failed | 0 |
| `./src/tests/UniWampTests.exe` | 361 found, 361 passed, 0 failed, 0 errored | 0 |
| `git diff --check` | clean (no whitespace errors) | 0 |
| `git diff --quiet -- installer/distribution-manifest.json` | manifest unchanged from BR08-A | 0 |

Details and evidence classifications: `BR08-B-test-matrix.md`. The two verifier invocations are
the same 30 checks with/without 12 synthetic negative controls, not 60 independent tests.

## Missing compiler and deferred native qualification

- `ISCC.exe` (Inno Setup 6) is not installed on this machine and was not installed. No installer
  compilation was attempted or claimed.
- Native installer execution (install, upgrade, reinstall, uninstall, wizard guards, prerequisite
  exit codes, Unicode root) was not performed.
- The distribution manifest remains byte-identical to BR08-A (`releaseVersion='v0.2.0-alpha'`);
  regeneration and identity alignment belong to BR08-C and were not performed.
- `NQ-46`..`NQ-55` are recorded as open/deferred in `NATIVE-QUALIFICATION.md`; no existing
  `NQ-01`..`NQ-45` entry was changed or removed.

## Documentation and status updates

- BR08-B documents: `BR08-B.md`, `BR08-B-profile-matrix.md`, `BR08-B-upgrade-policy.md`,
  `BR08-B-test-matrix.md`, this exit review.
- Updated: `docs/beta-review/register.md`, `docs/beta-review/NATIVE-QUALIFICATION.md`.
- Installer documentation aligned with implemented behavior: `README.md`, `docs/installation.md`,
  `docs/RELEASE_PROCESS.md`.
- BR08-A audit documents remain the BR08-A record; BR08-B completion status is recorded in the
  register and this review.

## BR08-C eligibility

BR08-C (independent approved input inventory, complete hashes, manifest identity alignment and
release metadata) may proceed from this checkpoint only after the operator reviews the BR08-B
changes. BR08-C was not started, the manifest was not regenerated, no dependencies were
downloaded, no Inno Setup installation was attempted, and no approved release decision was
changed.

## Checkpoint

- Branch: `main`; parent: `5965732d4fc5e74c3c69b689c9235986870b9dae`. The BR08-B checkpoint commit
  is `5496f8dfa989ee52e927320c7f19e186742130b2` (local only, not pushed or tagged); this SHA is
  also recorded in `register.md`.
- Working tree scope: installer sources, verifier script, BR08-B/BR08-A-linked docs, register and
  native qualification; `installer/distribution-manifest.json` unchanged; no production Delphi
  source changed.
