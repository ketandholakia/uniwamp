# Beta Review Baseline (BR00)

Phase: BR00 — read-only baseline and register seed. Date: 2026-12-20.
Owner: Delphi VCL / Windows release engineer. Mode: read-only source review plus these two documents.

## 1. Scope verification

| Item | Expected (scope) | Resolved | Result |
| --- | --- | --- | --- |
| Repository root | `U:\ketan\github\uniwamp` | `U:/ketan/github/uniwamp` | Match |
| HEAD | `cfdcbda91324f49671c89560a38b372b9aa4a8cf` | `cfdcbda91324f49671c89560a38b372b9aa4a8cf` | Match |
| Branch | — | `main` | — |

Git commands were run with a per-command `-c safe.directory=U:/ketan/github/uniwamp` because the
checkout on drive U: is owned by `BUILTIN/Administrators`; no git config was modified.

## 2. Tree state at review time

`git status --short` shows **no modified tracked files**. The reviewed tree is HEAD `cfdcbda`
("chore: portability remediation and generated-config cleanup") exactly as committed.

Untracked files present in the working tree (not part of HEAD, not used as review evidence):

- `AGENTS.md`, `HEARTBEAT.md`, `IDENTITY.md`, `SOUL.md`, `TOOLS.md`, `USER.md` (workspace persona files)
- `MARIADB_RECOVERY_PLAN.md`, `PORTABILITY_AUDIT.md`, `PORTABILITY_RC_VALIDATION.md`,
  `PORTABILITY_REMEDIATION_ITEM_AB_REPORT.md`, `PORTABILITY_REMEDIATION_VERIFICATION.md`
- `.agents/`, `.commandcode/`, `.openclaw/`, `.openclaw-attachments/`
- `config/uniwamp.json.bak-cssfix`, `src/src.zip`, `src/tmpbuild/`

Those untracked files were left untouched. If a later phase starts from a dirty tree, re-check this
list first: untracked reports are notes from earlier work, not code in the reviewed tree.

## 3. Existing hardening work

- No `UW-00-R2` document, branch, commit message, or reference exists in the repository or docs.
- The untracked portability reports describe HEAD `0da1604`, the parent of the reviewed commit, and
  are outside the reviewed tree. `cfdcbda` is the remediation commit that followed them and is what
  this review traces.
- `docs/beta-review/` did not exist before BR00; `docs/beta-review/register.md` and this file are its
  first contents. Neither page is in the `mkdocs.yml` navigation yet (the docs site uses an explicit
  `nav:`); adding them is a docs follow-up, not part of BR00.

## 4. Findings

25 findings were traced against the current symbols; all 25 are **Confirmed** by source review.
Details, evidence, missing test and status per finding are in `docs/beta-review/register.md`.

| Owner phase | Finding IDs | Count |
| --- | --- | --- |
| BR01 — Test isolation and CI safety | 04, 05, 08, 12 | 4 |
| BR02 — Sync credential handling | 01, 02, 03 | 3 |
| BR03 — Config migration and secrets | 06, 07 | 2 |
| BR04 — Service stop and ownership | 09, 10 | 2 |
| BR05 — Rollback safety | 11, 16 | 2 |
| BR06 — Script engine, backups, redaction | 14, 15, 17, 20, 21 | 5 |
| BR07 — Generated files and dashboard runtime | 13, 18, 19 | 3 |
| BR08 — Packaging, manifest, release docs | 22, 23, 24, 25 | 4 |
| **Total** | | **25** |

## 5. Test and verification inventory (as committed)

Nothing in this inventory was executed in BR00; the commands and counts are read from the build
scripts and test sources.

### Entry point

Repository verification is `tests/run-all.ps1` (also the only step of
`.github/workflows/windows-build.yml`, run on `[self-hosted, windows]`). From the repo root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\run-all.ps1
```

It runs, in order, and stops at the first non-zero exit code:

| Step | Working directory | Command | What it is |
| --- | --- | --- | --- |
| 1 | `src` | `cmd.exe /c build.bat` | Builds `UniWamp.exe` |
| 2 | `src` | `cmd.exe /c test.bat` | Compiles and runs `tests\UniWampTests.exe` (DUnitX) |
| 3 | `tests` | `cmd.exe /c build-config-harness.bat` | Builds `ConfigHarness.exe` with `dcc32` |
| 4 | `tests` | `cmd.exe /c build-process-harness.bat` | Builds `ProcessHarness.exe` with `dcc32` |
| 5 | `tests` | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File smoke.ps1 -Root <root>` | Layout smoke check |
| 6 | `tests` | `.\ConfigHarness.exe` | Config and migration harness |
| 7 | `tests` | `.\ProcessHarness.exe` | Process, service and UI-helper harness |
| 8 | `installer` | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File GenerateDistributionManifest.ps1` | Regenerates `distribution-manifest.json` |
| 9 | `installer` | inline check | `schemaVersion -eq 1` and `components.Count -ge 1` |

### Test sources

- DUnitX (`src/tests/UniWampTests.dpr`): 11 fixtures, 25 `[Test]` methods —
  `Test.UniWamp.ConfigGenerator` (1), `Test.UniWamp.DatabaseBackupService` (1),
  `Test.UniWamp.Diagnostics` (2), `Test.UniWamp.MariaDbAuth` (2), `Test.UniWamp.PackageManager` (4),
  `Test.UniWamp.PhpVersionChange` (2), `Test.UniWamp.ProcessManager` (3),
  `Test.UniWamp.ScriptEngine` (1), `Test.UniWamp.Secrets` (2), `Test.UniWamp.Security` (4),
  `Test.UniWamp.VHostManager` (3).
- `tests/ConfigHarness.dpr`: 21 top-level `procedure Test*` cases (lines 234-1128), including
  legacy-root migration T1-T6 and legacy MariaDB password migration.
- `tests/ProcessHarness.dpr`: 90 top-level `procedure Test*` cases (lines 172-1774), including
  managed hosts sync, Apache/MariaDB start and stop, PHP/Node sync, log redaction and diagnostics.
- `tests/RegTest.dpr`: a separate program, not called by `run-all.ps1`; no `procedure Test*` cases.
- `installer/build-installer.bat`: builds only `UniWamp.Php82..Php85.iss` and `UniWamp.Full.iss`.

### Toolchain on this machine

| Tool | Needed for | Found |
| --- | --- | --- |
| Delphi `dcc32.exe` (Studio 23.0) | app, tests, harnesses | Yes — `C:/Program Files (x86)/Embarcadero/Studio/23.0/bin/rsvars.bat` present |
| Inno Setup 6 `ISCC.exe` | installer builds (BR08/22, BR08/23) | Not found on this machine |
| PowerShell | `run-all.ps1`, manifest and bootstrap scripts | Yes |
| `gh` CLI with repo access | release scripts (BR08/24) | not probed in BR00 |

BR00 ran no build, no test, no installer and no release script, so there are no exit codes,
pass/fail/skip counts or produced artifacts to report for this phase. Each later phase reports its
own command lines, exit codes and counts.

## 6. Verification plan per phase

A phase is complete when its code change, its regression test from `register.md`, and the existing
suite all pass in one `run-all.ps1` run, and the phase report records the command, exit code and
counts. Suggested focus checks:

| Phase | Must exercise | Extra check |
| --- | --- | --- |
| BR01 | `run-all.ps1`; system hosts file unchanged and `%LOCALAPPDATA%\UniWamp` untouched after a run; `UniWampTests.exe` exits non-zero on forced runner exception | workflow YAML parses and triggers only on the agreed branches |
| BR02 | `Test.UniWamp.Security`, `ProcessHarness` sync cases, `Test.UniWamp.ScriptEngine`; no credential-bearing `.ffs_*` remains under `tmp\ffs` | FTPS profile keeps `ftps://` or is rejected |
| BR03 | `ConfigHarness` T1-T6 and legacy password cases incl. injected secret-store failure | re-load retries protection and reports failure |
| BR04 | `ProcessHarness` start/stop cases, port conflict owners, stale-PID case | wrong-owner PID is never force-killed |
| BR05 | `Test.UniWamp.PhpVersionChange`, `Test.UniWamp.PackageManager`, `ConfigHarness` PHP switch | injected save/generate/restore failures roll back |
| BR06 | `Test.UniWamp.ScriptEngine`, `Test.UniWamp.Diagnostics`, backup tests | stub-child command line and output contain no generated passwords |
| BR07 | `ConfigHarness` generation cases with non-ASCII path; PHP 7.4 lint/smoke of dashboard pages | generated files have no BOM; no PHP 8-only functions in `home/dashboard` |
| BR08 | installer preprocessor/ISCC build for each wrapper; manifest regeneration diff; Pester dry-run of beta scripts | README, release notes, installer version and manifest agree on one label |

## 7. Outstanding risks and owner decisions

- **Release label (BR08/25):** README and `docs/releases/v0.2.0-beta.md` say `v0.2.0-beta`; the
  installer and manifest generator say `v0.2.0-alpha`; only alpha tags exist. The owner must decide
  which label the next release carries before BR08 edits docs.
- **Installer profile set (BR08/22):** the owner must confirm which wrapper files are supported
  (generic, Minimum, Standard, Php82..Php85, Full) before wrappers are rewritten.
- **Inno Setup and `gh` absent or unprobed on this machine:** installer build verification in BR08
  and any live release-script check need `ISCC.exe` (Inno Setup 6) and an authenticated `gh`; without
  them those phases verify by preprocessor checks, Pester shims and manifest diffs only.
- **Test fixture collision and hosts-file side effect (BR01/04, BR01/05):** until BR01 lands, running the test suites can leave files
  under the real `%LOCALAPPDATA%\UniWamp` and touch the real hosts file in one harness case.
  Do not run `run-all.ps1` on a developer machine with production hosts entries you care about.

## 8. Recovery

BR00 changed no source, build script, installer file, config or manifest. To undo BR00, delete
`docs/beta-review/baseline.md` and `docs/beta-review/register.md` (and the `docs/beta-review/`
folder). Untracked files listed in section 2 were not created by BR00 and must be left in place.

## 9. Next eligible phase

**BR01 — Test isolation and CI safety** (findings BR01/04, BR01/05, BR01/08, BR01/12).
