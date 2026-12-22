# BR08-B Test Matrix

Date: 2026-12-22. Branch: `main`. BR08-A parent checkpoint: `5965732d4fc5e74c3c69b689c9235986870b9dae`.
Verifier: `scripts/verify-br08-installer-profiles.ps1` (static text assertions, a fixture-profile
simulator over the wrapper/Common inputs, and `build-installer.bat` copies executed in temporary
fixtures).

Evidence classifications used in this document:

- **Static source assertion** — reads installer wrappers, `UniWamp.Common.issinc`,
  `UniWamp.Version.issinc`, `build-installer.bat`, `GenerateDistributionManifest.ps1`,
  `src/UniWamp.dpr`, `src/UniWamp.dproj`, application source references, payload directories on
  disk, or the tracked distribution manifest.
- **Fixture simulation assertion** — runs the verifier's profile simulator (wrapper defines +
  `UniWamp.Common.issinc` conditions) or a temporary `build-installer.bat` fixture.
- **Build-wrapper execution** — invokes a copy of `installer/build-installer.bat` in a temporary
  fixture with stub compiler/no compiler and checks diagnostics and exit codes.
- **Synthetic negative control** — `-NegativeControls` mutates a temporary fixture copy and
  checks the corresponding verifier check fails.
- **Actual Inno Setup compilation** — not performed on this host (`ISCC.exe` absent).
- **Actual installer runtime execution** — not performed (no installer compiled or run).

## Commands run on this tree

| Command | Result | Exit code |
| --- | --- | --- |
| `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify-br08-installer-profiles.ps1 -RepoRoot .` | 30 found, 30 passed, 0 failed | 0 |
| `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify-br08-installer-profiles.ps1 -RepoRoot . -NegativeControls` | 42 found, 42 passed, 0 failed | 0 |
| `installer/build-installer.bat validate` | 30 found, 30 passed, 0 failed | 0 |
| `./src/tests/UniWampTests.exe` | 361 found, 361 passed, 0 failed, 0 errored | 0 |
| `git diff --check` | no output | 0 |
| `git diff --quiet -- installer/distribution-manifest.json` | no output | 0 |

The two verifier invocations are the same 30 checks (the negative-control mode adds 12 synthetic
mutations); they are not 60 independent tests. The 361 DUnitX tests cover unchanged application
and test sources; installer edits do not change their inputs. The distribution manifest remains
at BR08-A content (`releaseVersion='v0.2.0-alpha'` unchanged); manifest identity alignment with
`0.2.0-beta` belongs to BR08-C and was not performed here.

## Checks

| ID | Verifier assertion (as implemented) | Source files examined | Expected | Observed | Evidence class | Remaining native verification |
| --- | --- | --- | --- | --- | --- | --- |
| BR08B-T01 | Exactly the five active wrappers exist; each contains one `InstallerProfileName` define (`PHP82`..`Full`), includes `UniWamp.Common.issinc`, simulates with the resolved profile and no errors; no unexpected installer wrapper files. | `installer/UniWamp.Php82.iss`..`Full.iss`, directory inventory, `UniWamp.Common.issinc` | PASS | PASS | Static source assertion + fixture simulation | Compiled output (`NQ-46`); payload inventory (`NQ-47`) |
| BR08B-T02 | PHP82 simulation selects only `runtime\php\php82` as PHP source/target, includes bundled tools and Node.js exactly once, and no Full-only tools; no duplicate `Source` entries. | `UniWamp.Php82.iss`, `UniWamp.Common.issinc` | PASS | PASS | Fixture simulation assertion | `NQ-47` |
| BR08B-T03 | Same selection assertions for PHP83 (`runtime\php\php83`, no other PHP runtime, no Full-only tools). | `UniWamp.Php83.iss`, `UniWamp.Common.issinc` | PASS | PASS | Fixture simulation assertion | `NQ-47` |
| BR08B-T04 | Same selection assertions for PHP84 (`runtime\php\php84`). | `UniWamp.Php84.iss`, `UniWamp.Common.issinc` | PASS | PASS | Fixture simulation assertion | `NQ-47` |
| BR08B-T05 | Same selection assertions for PHP85 (`runtime\php\php85`). | `UniWamp.Php85.iss`, `UniWamp.Common.issinc` | PASS | PASS | Fixture simulation assertion | `NQ-47` |
| BR08B-T06 | Full simulation selects exactly four PHP runtimes (82/83/84/85) with expected sources/targets, each once, all required tools once, Node.js once, and no duplicate Source. | `UniWamp.Full.iss`, `UniWamp.Common.issinc` | PASS | PASS | Fixture simulation assertion | `NQ-47` |
| BR08B-T07 | Common guards missing `InstallerProfileName` with `#ifndef`; simulating the Common file without a selection fails with the explicit missing-profile diagnostic. | `UniWamp.Common.issinc:10-13` | PASS | PASS | Static source assertion + fixture simulation (negative define) | `NQ-46` |
| BR08B-T08 | Duplicate `InstallerProfileName` defines and combination with retired selectors (`InstallerProfileGeneric`, `Standard`, `Minimum`) are rejected; Common carries a retired-selector guard for each. | `UniWamp.Common.issinc:15-40` | PASS | PASS | Static source assertion + fixture simulation | `NQ-46` |
| BR08B-T09 | Unknown profile `PHP81` and empty profile value are rejected by the simulator; `build-installer.bat PHP81` exits 2 with an unsupported-profile diagnostic; no-argument run exits 2 with usage. | `UniWamp.Common.issinc`, `installer/build-installer.bat` | PASS | PASS | Fixture simulation + build-wrapper execution | `NQ-46` |
| BR08B-T10 | Retired wrappers `UniWamp.iss`, `UniWamp.Minimum.iss`, `UniWamp.Standard.iss` exist, declare `#error ... retired`, do not include the active core, contain no payload/setup sections, fail simulation with a retirement diagnostic; `build-installer.bat` does not reference them. | the three retired wrappers, `build-installer.bat` | PASS | PASS | Static source assertion + fixture simulation | `NQ-46` |
| BR08B-T11 | Each wrapper's `OutputBaseFilename` is `UniWamp-0.2.0-beta-<Profile>-x64`, unique across the five profiles, and includes semantic version and profile tokens. | `UniWamp.Common.issinc:85`, wrappers | PASS | PASS | Static source assertion + fixture simulation | `NQ-55` |
| BR08B-T12 | `UniWamp.Version.issinc` defines semantic `0.2.0-beta`, display `v0.2.0-beta` (= `v` + semantic), four-part numeric `0.2.0.0`; Setup metadata and output names match; `GenerateDistributionManifest.ps1` reads `UniWamp.Version.issinc` via `Get-UniWampReleaseIdentity` and no longer hard-codes `v0.2.0-alpha`/`0.2.0.0`; `src/UniWamp.dproj` FileVersion/ProductVersion match `0.2.0.0`. | `installer/UniWamp.Version.issinc`, wrappers, `GenerateDistributionManifest.ps1`, `src/UniWamp.dproj` | PASS | PASS | Static source assertion | `NQ-55` |
| BR08B-T13 | `src/UniWamp.dpr` declares the shared mutex `UniWamp_SingleInstance_Mutex` (`:51`); Setup keeps the shared `AppId` (`:72`), `DefaultDirName={userdocs}\UniWamp` (`:78`), `PrivilegesRequired=admin` (`:83`), `UsePreviousAppDir=yes`, `UsePreviousGroup=yes` (`:96-97`), and `AppMutex` matching the app mutex (`:93`). | `src/UniWamp.dpr:51`, `UniWamp.Common.issinc:71-99` | PASS | PASS | Static source assertion | `NQ-46`, `NQ-49` |
| BR08B-T14 | All five profiles declare `ArchitecturesAllowed=x64compatible` and `ArchitecturesInstallIn64BitMode=x64compatible`; no `x86compatible` in Common; `src/UniWamp.dproj` still declares the Win32 platform. | wrappers, `UniWamp.Common.issinc:91-92`, `src/UniWamp.dproj` | PASS | PASS | Static source assertion | `NQ-46` |
| BR08B-T15 | Every profile simulation has common `Source` entries once, no duplicate Source, no Source outside payload roots, no mutable config staging, required common files exist on disk (including `redist\vc_redist.x64.exe`, `src\tmpbuild\bin\UniWamp.exe`), and `[Languages]` present. | `UniWamp.Common.issinc`, helpers on disk | PASS | PASS | Fixture simulation + disk existence | `NQ-46`, `NQ-47` |
| BR08B-T16 | Each profile stages exactly its expected count of PHP runtimes; `runtime/php/<ver>/php.exe` exists on disk; expected target staged exactly once. | profile simulation, `runtime/php/*` on disk | PASS | PASS | Fixture simulation + disk existence | `NQ-47` |
| BR08B-T17 | Single-PHP profiles include required bundled tools and Node.js once and exclude Full-only tools; optional tool payload directories exist on disk; Full includes each optional tool once. | profile simulation, `runtime/tools/*`, `runtime/nodejs` on disk | PASS | PASS | Fixture simulation + disk existence | `NQ-47` |
| BR08B-T18 | Templates staged exactly once with `onlyifdoesntexist` (`:141`); cmder payload excludes `config\*` (`:143`); no `Source` installs into user configuration directories (`config`, generated config). | `UniWamp.Common.issinc:135-180` | PASS | PASS | Fixture simulation assertion | `NQ-48`, `NQ-49` |
| BR08B-T19 | No profile installs payload into project directories `{app}\www` or `{app}\vhosts`; both declared `uninsneveruninstall` (`:117-118`). | `UniWamp.Common.issinc:107-134,135-180` | PASS | PASS | Fixture simulation assertion | `NQ-48`, `NQ-53` |
| BR08B-T20 | MariaDB staged exactly once with exclusions for `data\*`, `data.bak-*`, `data_backup\*`, `my.ini`, `my.ini.bak*` (`:140`); nothing installs into the MariaDB data directory. | `UniWamp.Common.issinc:140` | PASS | PASS | Fixture simulation assertion | `NQ-48` |
| BR08B-T21 | No profile installs payload into the certificate directory `{app}\ssl`. | `UniWamp.Common.issinc:115,123-176` | PASS | PASS | Fixture simulation assertion | `NQ-48`, `NQ-53` |
| BR08B-T22 | Recovery preservation: `src/Core/Core.UniWamp.Recovery.pas` exists (journal file name `active-operation.json`, recovery directory `config\recovery`); Apache and MariaDB managers reference `apache.identity` / `mariadb.identity`; Common protects `{app}\config\recovery`, checks the recovery journal and identity markers before installing, and has no uninstall-delete section. | `src/Core/Core.UniWamp.Recovery.pas`, `src/Core/Core.UniWamp.ApacheManager.pas`, `src/Core/Core.UniWamp.MariaDbManager.pas`, `UniWamp.Common.issinc` | PASS | PASS | Static source assertion | `NQ-52` |
| BR08B-T23 | Missing-compiler path: `build-installer.bat PHP82` invoked with `UNIWAMP_ISCC` set to a fixture path where `ISCC.exe` does not exist (and `UNIWAMP_SKIP_APP_BUILD=1`) exits 1, prints a diagnostic matching `Inno Setup compiler (ISCC.exe) not found`, mentions `UNIWAMP_ISCC` and the configured path, and does not attempt `Compiling PHP82`. | `installer/build-installer.bat` (fixture invocation, temporary env and path) | PASS | PASS | Build-wrapper execution | — (and actual `ISCC.exe` absence confirmed on this host) |
| BR08B-T24 | Compiler-failure path: `build-installer.bat PHP82` invoked with a fixture `fake-iscc.cmd` (`exit /b 42`) exits 42, invokes the stub exactly once with `UniWamp.Php82.iss`, prints `compilation failed for profile PHP82 with exit code 42`, and does not run `GenerateDistributionManifest`. | `installer/build-installer.bat` (fixture invocation with stub compiler) | PASS | PASS | Build-wrapper execution | — |
| BR08B-T25 | Path policy tokens present in `[Code]`: UNC/network, fixed drive, length 240, invalid characters, trailing space/period, protected roots; `PrepareToInstall` calls `IsValidInstallPath(ExpandConstant('{app}'), ErrorMessage)` and `IsLocalFixedDrive(ExpandConstant('{app}'), ErrorMessage)` with writability check. | `UniWamp.Common.issinc:307-383,420-433,577-610` | PASS | PASS | Static source assertion | `NQ-54` |
| BR08B-T26 | `IsAllowedProfileTransition` exists and rejects Full to single-PHP; unknown previous profile fails closed (false); installer reads previous profile from `HKLM64\Software\UniWamp`; unsupported-transition diagnostic includes a recovery recommendation. | `UniWamp.Common.issinc:278-305,612-630` | PASS | PASS | Static source assertion | `NQ-51` |
| BR08B-T27 | `[Dirs]` has no `uninsalwaysuninstall`; Common `[Code]` has no deletion primitive or recursive deletion; build script has no recursive deletion. | `UniWamp.Common.issinc`, `build-installer.bat` | PASS | PASS | Static source assertion | `NQ-53` |
| BR08B-T28 | Common and build script contain no forced process-termination pattern (`taskkill`/kill); `CloseApplications=no`; runtime lock detection uses a read/write share-none probe rather than terminating processes. | `UniWamp.Common.issinc`, `build-installer.bat` | PASS | PASS | Static source assertion | `NQ-52` |
| BR08B-T29 | Build script contains no publication or network side-effect pattern; installer core contains no external URL and does not reference the distribution manifest generator. | `installer/build-installer.bat`, `UniWamp.Common.issinc` | PASS | PASS | Static source assertion | — |
| BR08B-T30 | `installer/distribution-manifest.json` exists, is valid JSON, is not modified or untracked, and matches HEAD (BR08-A state). | `installer/distribution-manifest.json` vs git HEAD | PASS | PASS | Static source assertion (git comparison) | `NQ-55` (manifest `0.2.0-beta` alignment is BR08-C) |

## Synthetic negative controls

`-NegativeControls` reruns the verifier with mutated temporary fixtures; each control verifies the
matching check rejects the mutation. Observed summary: 42 found (30 checks + 12 controls),
42 passed, 0 failed.

| ID | Mutation applied to scenario | Rejected by check |
| --- | --- | --- |
| BR08B-NC01 | T07 missing-profile guard removed | T07 |
| BR08B-NC02 | T02 duplicate PHP82 source entry | T02 |
| BR08B-NC03 | T02 PHP82 profile omits its PHP payload | T02 |
| BR08B-NC04 | T11 output filename omits profile token | T11 |
| BR08B-NC05 | T12 version identity mismatch | T12 |
| BR08B-NC06 | T13 shared AppId changed | T13 |
| BR08B-NC07 | T18 `uninsneveruninstall` removed from `www` | T18 |
| BR08B-NC08 | T18 templates `onlyifdoesntexist` removed | T18 |
| BR08B-NC09 | T20 MariaDB data excludes weakened | T20 |
| BR08B-NC10 | T25 long-path rule weakened | T25 |
| BR08B-NC11 | T27 recursive `[UninstallDelete]` wildcard introduced | T27 |
| BR08B-NC12 | T28 forced process termination introduced | T28 |

## Deferred verification (not passed, not claimed)

- **Actual Inno Setup compilation** of all five active profiles (`ISCC.exe` absent on this host):
  `NQ-46`. `build-installer.bat validate` runs the 30 static/simulation checks only and never
  invokes a compiler.
- **Actual installer runtime execution** — clean install, payload inventory, reinstall/upgrade
  preservation, blocked transitions, guards, prerequisite exit codes, uninstall preservation,
  wizard path policy and Unicode root: `NQ-47`..`NQ-55`.
- The BR08-B source changes are installer scripts, version definitions and verification tooling;
  application and test sources are unchanged. The 361/361 DUnitX result was run on this tree.
