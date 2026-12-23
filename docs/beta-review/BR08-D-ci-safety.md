# BR08-D — CI safety review

## Existing state (audited)

- `.github/workflows/windows-build.yml` — self-hosted Windows runner;
  `permissions: contents: read`; `persist-credentials: false`;
  `shell: powershell` (Windows PowerShell 5.1 = pinned authoritative runtime);
  `Set-ExecutionPolicy Bypass -Scope Process -Force` (non-interactive);
  explicit `$LASTEXITCODE` propagation after every child; `CI: 'true'`.
- `tests/run-all.ps1` — Delphi build/tests, harnesses, legacy manifest
  regeneration **inside the CI workspace only** (CI never commits). This script
  was NOT run locally during BR08-D and is untouched.
- `.github/workflows/docs-site.yml` — scoped GitHub Pages deploy
  (`pages: write`, `id-token: write`, docs-path trigger); unrelated to release
  artifacts; untouched.

## BR08-D change (minimal, auditable)

Added one job, `manifest-integrity`, to `windows-build.yml`:

- Same runner/pinning/hardening as the existing `verify` job.
- Runs, with explicit exit propagation, the validation-only suites:
  1. `scripts/verify-br08-manifests.ps1` (40 synthetic cases)
  2. `scripts/verify-br08-integrity-chain.ps1` (30 cases)
  3. `scripts/verify-br08-release-automation.ps1` (13 cases; its only
     production touchpoints are read-only — Release `-WhatIf` preflight and the
     tracked-manifest hash check)
  4. `scripts/verify-br08-dependencies.ps1` (43)
  5. `scripts/verify-br08-installer-profiles.ps1` (30) + `-NegativeControls` (43)
  6. `installer\build-installer.bat validate` (30, validation-only)
- **No compilation, signing, tagging, publishing, or approval bypass** — stated
  in the job step itself and enforced by the suite contents.

## Runtime contract

Option A (canonical JSON writer in `UniWamp.Manifest.Common.ps1`) removes the
5.1/pwsh7 formatting divergence; CI therefore pins `shell: powershell`
(Windows PowerShell 5.1) for consistency while records remain consumable on any
PowerShell ≥ 5.1. Cross-runtime byte-identity is proven by BR08-D suite T09.

## Leak review

- No secrets or tokens are referenced by any workflow.
- `persist-credentials: false` on all checkouts.
- Generated records contain repository-relative paths, git revisions and
  digests only — no machine paths, credentials, or user content (payload
  content is digested, never inlined).
- Staging diagnostics are git-ignored (BR08-C3 rule) and never uploaded by any
  workflow step.
