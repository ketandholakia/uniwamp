# BR08-D — Release automation, PowerShell WhatIf, idempotency and CI safety

Status date: 2026-12-23. Base HEAD: `0afd83cc9f115260bc072331e95404a42621631a` (branch `main`, verified; parent `2b8cf2ccc1a5563437f52ae7da1a749acb76cc3f` = BR08-C2/C3 checkpoint). All BR08-D changes are **uncommitted for operator review**.

Verdict: **BR08-D SOURCE COMPLETE — PRODUCTION RELEASE GENERATION BLOCKED AS EXPECTED**

## Delivered

| Area | Result |
|---|---|
| Release orchestrator | `scripts/Invoke-UniWampRelease.ps1`: Development / SyntheticTest / Release modes; profiles PHP82/PHP83/PHP84/PHP85/Full/All; strict step order (preflight → BR08-C1 dependency verification → workspace state → build inventory → payload manifests → BR08-E compilation boundary (recorded, never invoked) → distribution manifests → VerifyChain per profile) |
| ShouldProcess | Native `[CmdletBinding(SupportsShouldProcess, ConfirmImpact='Medium')]`; every mutating step guarded by `$PSCmdlet.ShouldProcess`; read-only checks always run (also under `-WhatIf`); `-WhatIf` wins over `-Force` (an inert, documented `-Force` switch exists; no code path bypasses ShouldProcess); ConfirmImpact Medium keeps CI unattended (High-impact actions are gated by mode instead of prompts) |
| Idempotency & atomic output | Canonical outputs are byte-identical across repeats (T04); `Write-ManifestJsonFile` is now write-to-temp → `File.Replace`/`Move` (atomic write-then-replace; a failed write never corrupts or removes a prior valid record — T05) |
| Runtime determinism | **Option A chosen**: `ConvertTo-ManifestJson` replaced by a repository-owned canonical JSON writer (2-space indent, LF, insertion-ordered properties, invariant integers, explicit nulls, deterministic escaping) — PS 5.1 and pwsh 7 now produce byte-identical records and digests (T09, proven on both runtimes) |
| Clean-tree enforcement | `Get-ManifestWorkspaceViolations`: tracked modifications + untracked files inside declared payload roots are violations; non-payload untracked files (`.agents/`, `AGENTS.md`, …) and ignored diagnostics are not; Release gates on workspace state **after** the approval prerequisite (T06–T08); Development/SyntheticTest record `workspaceState` in every record (optional schema field added to all three schemas) |
| CI safety | `.github/workflows/windows-build.yml` gained a `manifest-integrity` job: validation-only suites (C2/C3/D/C1/BR08-B + negative controls + `build-installer.bat validate`), `shell: powershell` (5.1 pinned), `permissions: contents: read`, `persist-credentials: false`, explicit `$LASTEXITCODE` propagation, no compilation/signing/tagging/publishing/approval-bypass. Existing `docs-site.yml` untouched (scoped Pages deploy) |
| C3 sanity checks | (1) Validator required-presence semantics proven: omitted required nullable field → exit 1; explicit null (type allows) → exit 0 — via a new null-preserving JSON loader (pwsh7 `-AsHashtable`; PS 5.1 `JavaScriptSerializer`, since 5.1's `ConvertFrom-Json` drops null properties). (2) **CA-bundle over-exclusion found and fixed**: Git for Windows ships its CA trust store (`etc/pki/ca-trust/.../*.pem|.crt`) inside the mapped payload; blanket `*.pem`→private-key / `*.crt`→machine-configuration rules would have broken runtime TLS. Rules are now content-classified (PEM headers: `PRIVATE KEY` → excluded; `CERTIFICATE REQUEST` → excluded; certificates/bundles → included); binary keystores (`.key|.p12|.pfx|.jks`) stay extension-excluded. Real payload count rose 3115 → 3117 with zero new exclusions |

## Consolidated verification (final working tree, exact exit codes)

| Check | Exit | Result |
|---|---|---|
| PowerShell syntax, 7 scripts | 0 | 0 errors each |
| BR08-D suite `verify-br08-release-automation.ps1` | 0 | 13/13 |
| BR08-C3 suite | 0 | 30/30 |
| BR08-C2 suite | 0 | 40/40 |
| BR08-C1 dependency suite | 0 | 43/43 |
| BR08-B installer verifier | 0 | 30/30 |
| BR08-B negative controls | 0 | 43/43 |
| `build-installer.bat validate` | 0 | 30/30 |
| Release `-WhatIf` (production dry-run) | 2 | real blockers surfaced (dependency eligibility exit 2); staging directory byte-identical before/after (zero writes) |
| Release non-WhatIf eligibility | 2 | STOP `release prerequisite: dependency approvals/evidence incomplete (BR08/23)`; no release artifacts written |
| Development orchestrator chain | 2 | build ✓, payload (34 pendings, staged diagnostic) ✓, distribution ✓, VerifyChain exit 0; staged records structurally valid (validator exit 0 ×3) |
| `git diff --check` | 0 | clean |
| Tracked manifest SHA-256 | — | `f0261925cd3f7091df1478d4dc9a7f931aa041005c2bdc59a7687c892e90c16d` unchanged; dependencies inventory/schema unmodified |

DUnitX 361/361 baseline retained (no Delphi or application build input touched).

## Remaining production blockers

1. BR08/23 approvals (23 active components PENDING) — operator action.
2. VC++ redistributable redistribution evidence — operator action.
3. Installer compilation (BR08-E, NQ-57) — the orchestrator's compilation boundary opens there.
4. Native qualification register NQ-46..NQ-58 unchanged (plus NQ-56 symlinks residual).

See `BR08-D-release-automation.md`, `BR08-D-ci-safety.md`, `BR08-D-test-matrix.md`, `BR08-D-exit-review.md`.
