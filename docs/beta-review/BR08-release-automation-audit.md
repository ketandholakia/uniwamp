# BR08 Release Automation Audit

Date: 2026-12-22. Static inspection only; no GitHub mutation, workflow dispatch, package installation, or
external script execution was performed.

## Installer build and CI workflows

- `installer/build-installer.bat` is the only installer compile entry point. It validates `rsvars.bat`,
  `ISCC.exe`, `src\tmpbuild\bin\UniWamp.exe` (builds it via `msbuild` when absent), and
  `installer\redist\vc_redist.x64.exe`; compiles `src\UniWampAssets.rc` only when `.res` is absent; regenerates
  the manifest; then invokes ISCC on Php82-85 and Full. It has no hash/signature step, no output cleanup or
  atomic output swap, and calls `exit /b` immediately on failure (`installer/build-installer.bat:8-63`).
- `.github/workflows/windows-build.yml` runs a self-hosted Windows job on `push` to `main` and
  `workflow_dispatch` only (no `pull_request` trigger). It runs `tests/run-all.ps1`; there is no installer
  build, no artifact upload, no checksum/signature step, and no release publishing.
- `tests/run-all.ps1` builds/tests the application and harnesses and runs smoke/regression checks, then invokes
  `GenerateDistributionManifest.ps1` and checks only `schemaVersion=1` and at least one component
  (`tests/run-all.ps1:63-78`). This means every CI run rewrites the tracked `installer/distribution-manifest.json`
  and can leave a dirty or changed file while passing; it verifies neither schema completeness nor Git
  cleanliness; no installer compile or clean-machine test is part of run-all.
- `.github/workflows/docs-site.yml` builds MkDocs on Ubuntu with Python 3.11, installs unpinned latest
  `mkdocs-material` (`python -m pip install --upgrade pip mkdocs-material`), runs `mkdocs build --strict`, and
  deploys Pages on pushes touching docs. It does not validate installer
  metadata or version consistency.
- No download/provisioning script for installer inputs exists. The build depends on an already populated ignored
  `runtime/` workspace, so reproducibility depends on local state and cache files.
- `installer/Output` is git-ignored; existing installers are historical local outputs; no release workflow
  consumes them.

## GitHub bootstrap/release scripts (static review)

All three scripts require `gh` and PowerShell (only `gh`/`Get-Command gh` is asserted; `jq` is neither used
nor asserted by these scripts); none is invoked by CI. None calls `gh release`, uploads artifacts, creates tags,
or publishes packages. Static line counts below are from the current tree.

| Script | Declared safety | Actual guarded behavior | Findings |
|---|---|---|---|
| `scripts/bootstrap-beta-release.ps1` (529 lines) | `[CmdletBinding(SupportsShouldProcess=$true)]`, `[switch]$DryRun`, param `-RepositoryFullName` | Checks `gh` (`Assert-GhAvailable`); ensures labels and milestones (`Get-OrCreate-*`) with custom `DryRun` checks; creates BETA issues in a loop with `if ($PSCmdlet.ShouldProcess(...))`; temporary files under `$env:TEMP` cleaned in `finally` | Labels/milestones ignore `ShouldProcess` and are created under `-WhatIf` when `DryRun` is false; only issue creation honors `ShouldProcess`; native `gh` exit codes are not checked after calls (PowerShell does not terminate on non-zero native exit under `ErrorActionPreference=Stop`), so partial failures can appear successful; labels/milestones use existence checks, issues have no duplicate-title check, so reruns duplicate issues; no transaction/checkpoint/rollback for partial runs; despite its name it does not publish a release or verify artifacts; `gh auth status --show-token` is invoked though output is suppressed |
| `scripts/bootstrap-beta-project.ps1` (183 lines) | `[CmdletBinding(SupportsShouldProcess=$true)]`, `[switch]$DryRun` | Ensures labels/project metadata and adds issues to a GitHub Project; checks project by title; uses hard-coded issue-number mapping `1..18` for BETA-001..018 and status/priority fields | `ShouldProcess` is declared but no `ShouldProcess` call is used; `-WhatIf` alone does not suppress mutations (only `DryRun` does); assumes fixed repository issue numbers 1..18, which is unsafe if issues were created in a different order/numbering; adding to project/labels is not guarded against all duplicates; no native exit-code checks; requires project scope/token; partial updates remain on failure |
| `scripts/create-beta-issues.ps1` (437 lines) | `[CmdletBinding(SupportsShouldProcess=$true)]`, `[switch]$DryRun`, milestone name/number inputs | Finds or requires an existing milestone; creates issues from BETA-001..022; checks `ShouldProcess` only around issue creation; cleans temp files in `finally` | Requires labels/milestone to pre-exist (it does not create labels/milestones); duplicates issue specs from `bootstrap-beta-release.ps1` with risk of drift; no duplicate issue prevention; no native exit-code checks; `-WhatIf` suppresses issue creation but DryRun/ShouldProcess coverage is not uniform for every future mutation; no artifact/release actions |

### Common automation findings

- **SupportsShouldProcess / WhatIf / DryRun**: support is declared in all three scripts, but honor is partial.
  `bootstrap-beta-release.ps1` guards only issue creation (not label/milestone creation);
  `bootstrap-beta-project.ps1` has no `ShouldProcess` use at all; `create-beta-issues.ps1` only guards issue
  creation. `DryRun` is the practical dry-run path; users must not assume `-WhatIf` is safe for these scripts.
- **Native process exit-code handling**: none of the scripts asserts `$LASTEXITCODE` after `& gh ...` calls, and
  `$ErrorActionPreference='Stop'` does not turn native non-zero exits into terminating errors in Windows
  PowerShell/PowerShell 7 without `$PSNativeCommandUseErrorActionPreference`. Failures can continue silently.
- **Idempotent reruns / duplicate issues**: labels and milestones have get-or-create guards; issues have none in
  either issue script, so rerunning creates duplicate issues. `bootstrap-beta-project.ps1` can partially update
  fields on rerun; duplicate item/project behavior is not fully guarded.
- **Issue-number assumptions**: `bootstrap-beta-project.ps1` maps fixed numbers (1..18) to BETA issue specs,
  assuming a fresh repository whose issue numbers align; no lookup by title/body identifier.
- **Partial failure recovery**: no checkpoints or rollback. Because native failures are not checked and issue
  creation loops continue, a run may leave labels/milestones/issues/project fields partially created; temp dirs
  are cleaned up in `finally`, but GitHub state is not restored.
- **Publishing boundaries**: scripts only mutate labels, milestones, issues, and a GitHub Project. They do not
  create releases, tags, branches, packages, or upload installer artifacts; no publishing credential is used
  beyond `gh` auth.
- **Artifact verification**: absent in bootstrap scripts, workflows, and installer build script. No SHA-256
  verification, Authenticode check, transcript, or unsigned-artifact label exists.
- Duplication: `bootstrap-beta-release.ps1` and `create-beta-issues.ps1` each embed the beta issue catalog;
  drift risk. `scripts/README.md` documents only verification/helper scripts and not these bootstrap commands.
- `scripts/catalog.json` is application script-catalog metadata, not a release artifact inventory.
- `tests/run-all.ps1` can dirty the tracked manifest whenever the app or payload changes; CI does not assert a
  clean tree after tests. Release packaging must not run `run-all.ps1` as part of an authorised-release gate
  without handling this mutation.

## Signing and release instructions

README describes external signing/publishing and says the standard build script does not sign; no signing
command or certificate selection is documented. `docs/RELEASE_PROCESS.md` documents manifest regeneration and
GitHub beta issue creation, not a controlled release pipeline. `BETA_RELEASE_CHECKLIST.md` provides manual
criteria (`BETA-021`, `BETA-022`, clean-machine expectations) without an automated enforcement script. Signing
tools exist in the Windows SDK on this machine but no trusted signing certificate is available in either
current-user or local-machine code-signing store (metadata check only; see `BR08-toolchain.md`).

## Recommended remediation direction (proposed, not implemented)

1. Separate verification from packaging: `run-all.ps1` should never silently modify tracked manifest; manifest
   validation should run read-only against an expected approved inventory.
2. Add an explicit installer packaging/CI job (not triggered by ordinary test runs) that compiles with pinned
   tools, produces final artifacts, signs them in the required order, records final hashes, and fails on any
   unsigned/unexpected artifact; publication stays manual approval only (D11).
3. Repair bootstrap scripts later only if they remain in scope: guard every mutation with `ShouldProcess` or
   remove misleading declaration, check native exit codes, add issue deduplication and ID-based lookup, and
   deduplicate issue catalogs; do not run any GitHub mutation in BR08-A.
