# BR08 Toolchain Prerequisites

Date: 2026-12-22. Read-only discovery only; no tool was installed, no elevation requested, no private key
material accessed. Inno Setup absence does not block BR08-A.

## Discovery results

| Tool / prerequisite | Found version | Executable path / location | Required for checkpoint | Missing prerequisite / notes |
|---|---|---|---|---|
| Inno Setup 6 compiler / `ISCC.exe` | Not installed | Absent at `C:\Program Files (x86)\Inno Setup 6\ISCC.exe`, `C:\Program Files\Inno Setup 6\ISCC.exe`, `PATH` (`where ISCC.exe` no result); no Inno registry Uninstall entry; no App Paths entries | Installer compile (`BR08-E`) and native installer qualification | **Missing.** Recommended later: install official Inno Setup 6 (6.x, compiler `ISCC.exe`) and pin exact version in the release builder image; operator review required. `installer/build-installer.bat` exits at its `missing_iscc` check line |
| Delphi / RAD Studio | Installed: Embarcadero RAD Studio 12, version `29.0.55362.2017` (registry); `dcc32.exe` file version `29.0.55362.2017`; Delphi project format `20.2` | `C:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat` and `brcc32.exe` present; `BDS` env var unset; `msbuild.exe` not on `PATH` in shell; build script falls back to the Studio 23.0 path | Application build in `build-installer.bat` and native qualification | Present but documented requirement says Delphi 12.4 in `docs/installation.md`/support docs; reconcile exact qualified RAD Studio version/path (`Studio\23.0` vs display 12/compiler 29.0.55362.2017) before BR08-E; build script must be run from an initialized Delphi/rsvars environment |
| PowerShell | `pwsh` 7.7.1; Windows PowerShell `5.1.26100.6584` | On `PATH` | Harness, release, and verification scripts | Present |
| Git | `2.56.1.windows.2` (shell); bundled runtime Git 2.55.0.windows.2 | On `PATH` | Repo operations/audit | Present; do not confuse bundled payload Git with host Git |
| GitHub CLI (`gh`) | `2.108.0` (2026-12-16) | On `PATH` | Bootstrap scripts only (not BR08-A) | Present; no auth mutation attempted. No auth check needed. `jq` is not installed but the bootstrap scripts do not use it |
| Windows SDK signing tools (`signtool.exe`) | Windows SDK Signing Tools installed (`10.1.26100.9457`, `10.1.22621.5040`); `signtool.exe` exists under `C:\Program Files (x86)\Windows Kits\10\bin\...` | Not on `PATH`; use full path under Windows Kits | Signing in BR08-C/E | SDK present; exact architecture path must be selected; no signing certificate exists |
| Existing code-signing certificate metadata | No code-signing certs found in `Cert:\CurrentUser\My` or `Cert:\LocalMachine\My` (`-CodeSigningCert`) | Certificate store metadata only | Signing readiness | **Missing trusted signing identity.** Private key material was not accessed; operator must provision certificate/HSM/timestamp process and certificate policy |
| MkDocs | Not installed locally | `mkdocs` not on `PATH`; `python -m mkdocs` unavailable | Docs site build (`docs-site.yml` handles in CI) | Local docs site rebuild unavailable; CI workflow uses Python 3.11, installs unpinned latest `mkdocs-material`, and passes `--strict`; do not install tools during BR08-A |
| Python | `py` launcher for Python 3.15.3; pip 26.2.2; `python3.exe` is a Windows Store app alias that fails with error 0x2331 when invoked | `C:\Users\ketan\AppData\Local\Programs\Python\Launcher\py.exe`; `python3` alias not usable | Scripts/CI helpers only | Use `py`/actual Python path if needed; local MkDocs not present; no ML/installer dependency |
| Package/artifact inspection tools | `tar` and `unzip` available; `7z` resolves to a WindowsApps alias (not functionally proven here) | PATH | Binary inspection in BR08-E | `innounp`, `sigcheck` not found; a read-only Inno extractor (e.g. `innounp`) or 7-Zip with Inno support will be needed to inspect compiled installers in BR08-E; choose and pin later |
| VC++ redistributable input | `installer/redist/vc_redist.x64.exe`, 25,635,768 bytes | Repository workspace ignored payload | Installer compile | Present but unversioned/unhashed/unlisted in manifest; verify approved upstream hash/license before release |
| MSBuild | Not confirmed on `PATH` or directly checked in Studio `bin`; `rsvars.bat` is the supported environment setup | Embarcadero Studio 23.0 | App build during installer build | Verify `msbuild` resolves after `call rsvars.bat` in BR08-E; no network/tool change made |
| Environment | Windows x64 developer machine (12 CPUs, 16 GB RAM) | `U:\ketan\github\uniwamp` | — | This is not a disposable clean machine; installer install/uninstall tests require disposable VM/test account in BR08-E |

## Missing prerequisites and impact

- **ISCC.exe / Inno Setup 6** is the blocking missing tool for compiling installers. Per instructions, absence
  does not block this architecture checkpoint. Recommended later installation method for operator review:
  official Inno Setup 6 installer, pinned version, on the dedicated release builder (do not install in BR08-A).
- **Code-signing identity** is absent. Signing-compatible build order can be designed without it (D10), but
  BR08-E cannot produce signed artifacts until operator supplies a certificate and approves its use. Existing
  `installer/Output/*.exe` and current `src\tmpbuild\bin\UniWamp.exe` are `NotSigned`.
- **Documentation site build** (`MkDocs`) is unavailable locally because the local toolchain has no MkDocs; CI
  docs-site workflow already provisions it. BR08-A docs are source-only and not site-built (recorded as a
  documentation-only gap, not a source defect).

## Required checkpoint mapping

| Checkpoint | Tool requirement |
|---|---|
| BR08-B (wrapper/identity/payload design and source changes) | Delphi not strictly required for docs/source edits; PowerShell and Node/Git for validation; no ISCC required until compilation |
| BR08-C (manifest/signing pipeline) | PowerShell, Hash tooling, `signtool.exe` and signing cert for real signing; ISCC not required for pure manifest scripting tests |
| BR08-D (release automation/CI safety) | PowerShell, Git, optional `gh` for static checks; no GitHub mutation in this phase without approval |
| BR08-E (compile/inspect/native qualification) | **Inno Setup 6 `ISCC.exe` required**, Delphi/RAD Studio with `msbuild`, Windows SDK signing tools + trusted certificate for signed artifact, disposable Windows x64 clean-machine test host and limited-standard-user account, artifact inspection tool |

## Recommended installation method for later operator review

1. Install a pinned Inno Setup 6.x release from the official Inno Setup source on the release builder; verify
   `ISCC.exe` version and record it in the release toolchain document; do not install globally during BR08-A.
2. Confirm RAD Studio/Delphi version and command environment (`rsvars.bat` path); reconcile support-document
   claims with the installed version. Use a reproducible build script; do not rely on PATH alone.
3. Provision an approved code-signing certificate through operator-controlled secure storage; never commit or
   expose private keys; document timestamp server and signing order.
4. Provide a disposable Windows x64 VM/clean-machine account for installer qualification; local developer
   machine is not sufficient for clean-machine/standard-user/Program Files tests.
