# BR08-A Baseline and Repository Safety

Date: 2026-12-22. Mode: read-only audit; no source, installer, manifest, Git, or binary changes were made.

## Repository identity

| Item | Observed |
|---|---|
| Working directory | `U:/ketan/github/uniwamp` |
| Branch | `main` |
| HEAD | `52cda2170afc3d9a2458205e8462f5695846ba26` |
| HEAD parent | `29de07044e32e18f4bd5178945712f7dbaa27020` (BR06 checkpoint) |
| Tracked working tree | Clean (`git status --short --untracked-files=no` produced no output) |
| Local tags | `v0.1.0-alpha` -> `d9ec19917c26c8105f8c002e33a79b0c3537f4b1` (2026-07-18); `v0.2.0-alpha` -> `bcbc0f9bbb9e70fb48041c2f5f62740ecc33e9be` (2026-07-26); both are ancestors of HEAD; no `v0.2.0-beta` tag |
| Recorded BR07-D commit | HEAD is the local BR07-D checkpoint described in `docs/beta-review/BR07-D-checkpoint.md`; not pushed |

`BR08-prerequisites.md` carried the earlier short SHA `136421d...`; the current HEAD is the amended checkpoint
`52cda2170afc3d9a2458205e8462f5695846ba26` with the same BR06 parent. This audit uses the current value.

## Recorded BR07 baseline

These figures are the recorded BR07-D results in `docs/beta-review/BR07-D-checkpoint.md`. They were not
rerun by BR08-A because this checkpoint is documentation-only and must not rebuild the application. Only the
catalog count was independently recounted (`node` over `scripts/catalog.json`: `catalog=41 disabled=2`).

| Baseline item | Recorded value | Source |
|---|---|---|
| DUnitX suite | 361 tests found, 361 passed, 0 failed, 0 errored | `BR07-D-checkpoint.md` |
| Portability checks | 140/140 passed (7 roots x 5 PHP runtimes x 4 consumers), exit 0 | `BR07-D-checkpoint.md`, `BR07-encoding-contract.md` |
| Negative controls | 7/7 verifier controls passed (`-SelfTest` exit 0) | `BR07-D-checkpoint.md` |
| PHP dashboard functional checks | 75 total = 15 checks x 5 runtimes (php74=7.4.33, php82=8.2.32, php83=8.3.32, php84=8.4.23, php85=8.5.8), 75 passed, 0 failed | `BR07-D-checkpoint.md`, `BR07-dashboard-compatibility.md` |
| Catalog entries | 41 total, 41 unique IDs, 2 disabled, disabled reasons present | `BR07-D-checkpoint.md`; independently recounted as 41/2 |
| Application build | exit 0, 0 errors, 36 warnings | `BR07-D-checkpoint.md` |
| Distribution manifest | unchanged at BR07 exit (`git diff -- 0`); see BR08-A integrity findings for current hash drift | `BR07-D-checkpoint.md` |

BR07-D verdict: `BR07-D SOURCE QUALIFIED — NATIVE QUALIFICATION DEFERRED` (`BR07-exit-review.md`).

## Working-tree inventory (pre-existing, untouched)

`git status --short --untracked-files=all` reports 27 untracked files. They are grouped as follows and were not
modified or removed by BR08-A:

- Local assistant/workspace metadata: `.agents/skills/fc-nginx-website/.bundled-hash`,
  `.agents/skills/fc-nginx-website/SKILL.md`, `.commandcode/taste/taste.md`,
  `.openclaw/workspace-state.json`, eight files under `.openclaw-attachments/`, and the root files
  `AGENTS.md`, `HEARTBEAT.md`, `IDENTITY.md`, `SOUL.md`, `TOOLS.md`, `USER.md`.
- Local planning/report notes: `MARIADB_RECOVERY_PLAN.md`, `PORTABILITY_AUDIT.md`,
  `PORTABILITY_RC_VALIDATION.md`, `PORTABILITY_REMEDIATION_ITEM_AB_REPORT.md`,
  `PORTABILITY_REMEDIATION_VERIFICATION.md`.
- Local build/config artifacts: `config/uniwamp.json.bak-cssfix`, `src/src.zip`,
  `src/tmpbuild/remove_winscp.ps1`, `src/tmpbuild/remove_winscp.py`.
- Ignored build/runtime state (not in the `??` list because matched by `.gitignore`): `installer/Output/`,
  `src/tmpbuild/bin/`, `config/generated/`, `config/uniwamp.json`, `backups/`, `logs/*`, runtime payload and
  data directories, and `tmp/`.

Existing payload directories (`runtime/`, `home/`, `bin/`) are largely ignored by Git except tracked
exceptions such as `runtime/tools/putty/psftp.exe` and `runtime/certs/cacert.pem`; the installer nevertheless
packages them through wildcard `Source:` entries (see `BR08-installer-inventory.md`).

## Reported deletion of `tmp/br07-d-verify/php84.log` and `tmp/br07-d-verify`

Findings from Git metadata and record evidence:

1. The path is absent now (`test -e tmp/br07-d-verify` returned non-zero); `tmp/` contains many older scratch
   directories under the same ignored build area.
2. `git log --all --oneline -- tmp/br07-d-verify` returns no commits; no Git object tracks the directory or
   file. `git status` does not list it because the temporary tree is ignored by the repository ignore rules
   (`.gitignore` excludes `/tmp/*`; `git check-ignore` matches the path).
3. The prior BR07-D verification run in this chat created `tmp/br07-d-verify/` for scratch logs
   (`build.log`, `test.log`, runtime `*.log`, portability logs) and removed it during cleanup after extracting
   results. The earlier final message for that turn reported removal of temporary verification logs. That is
   the recorded provenance; no installer or payload input was stored there.
4. No Git-tracked file, installer input, distribution-manifest component, or documented payload was affected.
   The files were disposable verification output, not repository assets. They are not restored by BR08-A
   (restoring scratch output is outside scope and the request forbids deletion/restoration here).

Ownership concern: none unresolved. The only residual fact is that the directory was owned by the previous
assistant verification run and was deleted by that run's cleanup, not by BR08-A. No content from it was used as
audit evidence except the recorded BR07-D results above.

## Read-only checks performed in BR08-A

- `git rev-parse HEAD HEAD^`, `git branch --show-current`, `git status --short`, `git log`, `git tag -l`,
  `git check-ignore`, `git merge-base --is-ancestor`, `git ls-files`.
- Static reads of installer sources, manifest generator/manifest, release scripts, workflows, documentation,
  payload directory listings/sizes, and read-only toolchain discovery.
- SHA-256 comparison of the tracked manifest's primary artifacts against current workspace files, and
  Authenticode status reads (`Get-AuthenticodeSignature`: all existing installers and current app binary are
  `NotSigned`).
- No installer was compiled, no installer was run, no downloaded dependency was accessed, no private database
  or credential file content was read, and no GitHub mutation or remote change was attempted.
