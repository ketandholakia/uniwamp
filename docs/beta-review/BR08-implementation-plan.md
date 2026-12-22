# BR08 Implementation Plan

Date: 2026-12-22. Planning only. BR08-A does not start BR08-B and does not modify production/installer files.
Entry condition: operator approves D01-D12 (or records amendments) in `BR08-operator-decisions.md`.

## Bounded checkpoints and stop points

| Checkpoint | Goal and bounded scope | Deliverables / files likely affected | Required verification and exit criteria | Stop / rollback |
|---|---|---|---|---|
| BR08-B0 — Decisions & clean baseline | Operator approval of D01-D12, clean workspace staging policy, toolchain availability confirmation | Approved decision record (docs only); clean baseline commit of BR08-A docs by operator; toolchain report (ISCC/Delphi/signing status) | All D01-D12 have approved/amended decisions; no unresolved high-risk blocker; ISCC availability or explicit deferral acknowledged | Stop and wait if any decision unapproved; no code edits before sign-off |
| BR08-B — Installer source, profiles, ownership safety | Fix active profile declarations and retire legacy wrappers; enforce clean payload staging/exclusions; add ownership-safe overwrite/cleanup rules; path validation; running-stack guard; VC++ hardening | `installer/UniWamp.Common.issinc`, active `.iss` wrappers, legacy wrapper removal, `installer/build-installer.bat`, docs under `docs/` for profile/path policy; tests/fixtures for installer static validation (no production Delphi source unless required and explicitly approved) | Static checks confirm five profiles select intended payload; no local cache/config/data in staged payload; source tests/build pass; installer compiles in controlled builder when ISCC is available; no installer published | Revert checkpoint branch/commit; prior installer source restored; no automatic cleanup of user data |
| BR08-C — Manifest, integrity and signing-ready pipeline | Implement approved-input lock, complete payload/coverage manifest schema, read-only manifest validation, fix CI mutation, implement signing-compatible order definition and artifact hash verification | `installer/GenerateDistributionManifest.ps1`, `installer/distribution-manifest.json` schema/migration, `tests/run-all.ps1` or replacement read-only check, release/signing scripts later, integrity docs | Manifest includes VC++ redist, templates/dashboard/scripts/icon, all staged files/dirs; approved input hashes recorded; no primary-only gap; CI gate fails on drift/tamper/missing component without rewriting tracked manifest; unsigned/signed artifact checks behave as specified | Schema migration keeps v1 historical read-only; rollback scripts/version; never delete user files; no publishing |
| BR08-D — Release automation, version identity, CI docs | Align version single-source (`v0.2.0-beta` per D01), docs/nav/release notes, fix or quarantine GitHub bootstrap scripts, separate verification from packaging workflow, toolchain pinning | `README.md`, `docs/releases/*`, `mkdocs.yml`, `scripts/bootstrap-*.ps1`/`create-beta-issues.ps1` (if approved), `.github/workflows/*`, `docs/RELEASE_PROCESS.md`, toolchain docs | Version-consistency validation passes across all surfaces; bootstrap scripts honor dry-run/ShouldProcess/exit codes/idempotency or are clearly quarantined; CI checks docs/build/manifest without GitHub mutation; no automatic publishing/tags | Revert individual docs/scripts/workflow changes; manual publication remains disabled; toolchain pin documented |
| BR08-E — Compile, inspect, sign (if approved) and qualify | Install/verify approved toolchain on release builder; compile all five installers from clean staging; inspect declared vs compiled contents; execute native qualification NQ items on disposable host; produce release candidate only | Release artifacts under controlled output; packaging workflow; native qualification evidence + `NATIVE-QUALIFICATION.md` updates (later phase); signing/checksum outputs if cert approved; docs for release candidate | Five installers compile; extracted/inspected payload matches approved profile inventories and hashes; clean-machine NQ-46..NQ-55 and applicable NQ-36..45 executed with recorded pass/fail; signatures verified if signed; unsigned artifacts explicitly labelled if not; operator release sign-off; final artifact hashes recorded | Withhold publication; remove/quarantine failed build outputs; revert candidate without touching user data; re-run qualification after fix |
| BR08-F (release, later) — Controlled publication | Manual operator-approved publication of signed/approved release candidate according to D11; tag/release only after explicit approval | Release notes/tag/upload per operator channel | All gates green; operator approval recorded; published artifact hashes match approved final hashes; no auto-publish | Withdraw/republish per operator; tag immutable policy defined by operator |

## BR08-B detailed work items

1. Decide and apply D03 wrapper retirement: reference scan first, fix the active five to declare explicit
   profile macros, add a compile-time guard/preprocessor check preventing no-PHP profile builds. Remove
   Standard/Minimum/legacy `UniWamp.iss` only with operator approval.
2. Introduce a clean payload staging boundary in the installer build (approved inputs + allowlisted local app
   output). At minimum exclude `runtime/mariadb/data_backup` (and any local `data*` not explicitly approved),
   `runtime/mariadb/my.ini`, `runtime/apache/httpd.conf`, `runtime/tools/winscp/WinSCP.ini`, Composer
   `cache/`, `auth.json`, `config.json`, empty/undeclared tools. Never inspect/copy credentials.
3. Reconcile `[Files]`/`[Dirs]` with the five profiles: remove duplicate Source entries in Full; remove empty
   directory creation for components not shipped in a profile (or document deliberate placeholder); include
   VC++ redistributable only if D07 retains it.
4. Implement install-time path validation matching `ValidatePortableWindowsPath` plus writability check, with
   clear error before copying; reject unsupported roots per D05/D08.
5. Add running-stack guard and explicit owned-file cleanup rules: preserve user roots, detect stale owned
   files, confirm with user / block downgrade where needed, avoid silent overwrite of customized config-like
   files under wildcard paths. These are installer-runner changes, not production Delphi changes.
6. Harden VC++ detection per D07: version comparison, silent-safe failure, restart code handling, testable
   logic. Add license/provenance metadata when approved.
7. Validate statically: wrapper/profile simulation, payload allowlist test fixtures, file/exclusion assertions,
   no secrets/data_backup/composer cache in hashes/staging; run existing DUnitX suite only if production source
   is touched (avoid build if docs-only). Compile with ISCC only when available in authorized builder.
8. Exit gate: approved D01-D08 values applied; no installer binary published; all changed files reviewed.

## BR08-C detailed work items

1. Freeze schema design per D09: distinguish approved upstream inputs, locally built app outputs, effective
   payload by profile, and final distributable artifacts. Add schema version bump/read compatibility.
2. Update generator to include complete coverage (VC++ redistributable if retained, dashboard/templates/scripts/
   icon, memcached status, every tool leaf/directory) with explicit optional handling that fails instead of
   silently dropping required components; record architecture and license/provenance data; validate input
   schema and required fields.
3. Replace trust-on-first-use with an operator-approved expected-hash/source lock for upstream inputs;
   document approval/update procedure.
4. Make `tests/run-all.ps1` manifest verification read-only; never overwrite tracked manifest in test runs;
   add generator `-VerifyOnly`/staging-output mode if approved.
5. Define signing-compatible order per D10; add artifact signing/hash steps only when operator provides
   certificate and approves (not in BR08-A). Ensure any unsigned build output is explicitly marked and not
   publishable.
6. Validate with unit/static checks: schema validation, missing-component failure, hash tamper/drift detection,
   optional-component visibility, architecture/omission assertions, read-only CI check; no real keys accessed.

## BR08-D detailed work items

1. Implement one version source and consistency check across installer constants, manifest generator/app,
   README, releases docs, `mkdocs.yml`, script/artifact names per D01.
2. Repair or quarantine GitHub bootstrap scripts per D11: add `ShouldProcess` coverage or remove misleading
   promise, assert native exit codes, deduplicate issues, avoid fixed issue-number assumptions, deduplicate
   catalogs; static validation only, no GitHub mutation without separate approval.
3. Add/pin packaging workflow separate from test workflow; keep docs workflow unaffected; avoid publishing.
4. Update release process docs to match actual approved behavior; include signing/checksum steps only as
   templates until cert/signing work is complete.

## BR08-E detailed work items

1. Provision/verify toolchain on approved release builder: Inno Setup 6 `ISCC.exe` version pin, Delphi/RAD
   Studio qualified version, Windows SDK signing tools, optional approved certificate; confirm clean-machine
   test VM and standard-user account.
2. Compile five installers from clean staging; extract/inspect actual contents (requires approved Inno
   inspection tool such as pinned 7-Zip with Inno support or innounp; choose explicitly) and compare against
   profile/component inventories and hashes.
3. Execute proposed native qualification items below on disposable Windows x64 host(s); record evidence and
   update qualification register in a later approved phase; do not mark pass without execution.
4. Execute signing sequence only after operator approval; sign, timestamp, verify, compute final artifact
   hashes; keep unsigned interim outputs out of publication channels.
5. Prepare operator release decision packet; stop before tag/publish.

## Proposed native qualification items (proposal for register in BR08-E; not added in BR08-A)

Existing `NQ-36`..`NQ-45` remain deferred/open (`BR08-prerequisites.md`, `NATIVE-QUALIFICATION.md`). Proposed
new items (IDs provisional pending register update):

| Proposed ID | Qualification |
|---|---|
| BR08-NQ-01 | Clean Windows x64 install of each Php82/Php83/Php84/Php85 profile; launch and first-run configuration; no missing PHP/runtime |
| BR08-NQ-02 | Clean install of Full profile; all four PHP runtimes and Git/Mailpit/Redis/WinSCP/Node/Composer present; memcached absent/empty behavior documented |
| BR08-NQ-03 | Upgrade same profile over prior install preserves `config`, `www`, `vhosts`, `projects`, `backups`, `ssl` certificates, MariaDB `data`, recovery artifacts; replaces only owned files |
| BR08-NQ-04 | Profile switch (Php82↔Php85, single↔Full) handling: no leftover unowned/stale files, no user-data deletion, clear downgrade behavior |
| BR08-NQ-05 | Uninstall from each profile with populated user data: user files/certs/databases preserved; owned files removed; no recursive delete of user roots |
| BR08-NQ-06 | Installer run while UniWamp/Apache/MariaDB/PHP processes active: detection/block/graceful restart behavior and locked-file outcome |
| BR08-NQ-07 | VC++ 2015-2022 x64 runtime missing/current/old: install, failure, exit codes 3010/1641, silent and interactive paths |
| BR08-NQ-08 | Install to supported unicode/space/parenthesis/ampersand path, then start/stop Apache/MariaDB/PHP and dashboard; verify relative `-c`/env.bat; record percent/exclamation/long/UNC as unsupported/unverified |
| BR08-NQ-09 | Standard-user launch from default user-writable root and Program Files rejection/behavior; UAC/elevation matrix per D08 |
| BR08-NQ-10 | Compiled installer actual payload inventory and SHA-256 matches approved manifest/profile; installed version identity matches D01; Authenticode signature/status matches D10; unsigned labels verified |
| BR08-NQ-11 | Installer inspection/extraction result vs declarations; installer exit codes and rollback/partial-failure state on failed install |

No NQ item may be marked passed without captured execution evidence on a disposable machine.

## Risk and rollback summary

- Highest compatibility risk: D04 shared identity/profile transitions and D12 ownership cleanup can affect
  user data; implement with backups/test fixtures first, never recursive deletes.
- Highest integrity risk: D09/D10 manifest/signing order; never publish before final hashes and signature
  verification; keep v1 historical manifests readable.
- Toolchain blocker: ISCC absent here and no signing certificate; BR08-E cannot begin until supplied through
  operator-approved procedure.
- All checkpoints must avoid production Delphi changes unless a separately approved need arises; documentation
  and installer-source edits only in their approved phase.
