# BR08-D — Exit review

Status date: 2026-12-23. Base HEAD: `0afd83cc9f115260bc072331e95404a42621631a`.

Verdict: **BR08-D SOURCE COMPLETE — PRODUCTION RELEASE GENERATION BLOCKED AS EXPECTED**

## C3 sanity-check results (Task 1)

1. **Nullable required-field semantics**: confirmed and hardened. The required
   check is presence-based (`ContainsKey`/`PSObject.Properties`), not a
   value-null shortcut: an omitted required nullable property fails (exit 1)
   and an explicit `null` passes when the schema type includes `null`. The
   fix that made the PASS side true on Windows PowerShell 5.1: `ConvertFrom-Json`
   silently drops null-valued properties, so the validator now uses a
   null-preserving loader (pwsh7 `ConvertFrom-Json -AsHashtable`; PS 5.1
   `JavaScriptSerializer` → `Dictionary<string,object>`). Negative + positive
   proof: BR08-D T12.
2. **Shipped CA-bundle exclusion**: real finding. Git for Windows ships its
   TLS trust store (`etc/pki/ca-trust/extracted/{openssl,pem}/*.pem|.crt`) and
   PHP ships `extras/ssl` support inside mapped payload roots; the C3-era
   blanket `*.pem` (private-key) and `*.crt` (machine-configuration) rules
   stripped them — runtime TLS would have broken for every profile containing
   git/PHP. Fix: PEM-family files are content-classified (headers `PRIVATE
   KEY` → excluded `private-key`; `CERTIFICATE REQUEST` → excluded
   `machine-configuration`; certificates/bundles → included), binary keystores
   stay extension-excluded, MariaDB's per-install data-dir keys remain
   mapping-excluded. Verified: real Development payload 3115 → 3117 files
   (shipped CA material restored), zero cert/key exclusions in the profile,
   fixture proof in T12.

## Release automation & WhatIf (Task 2/3)

Orchestrator delivered with strict step order, mode separation and native
ShouldProcess (details: `BR08-D-release-automation.md`). WhatIf verified:
zero-write proof T01/T02; real-blocker visibility T03 (production exit 2 with
staging untouched); WhatIf-beats-Force guaranteed structurally (inert `-Force`,
no ShouldProcess bypass) and asserted by T02.

## Idempotency & atomic output (Task 4)

Repeat runs byte-identical with VerifyChain green on both (T04). All record
writes now go through temp-file + `File.Replace`/`Move`; failures leave prior
records intact (T05; pre-existing C2 T38 behavior retained). Cleanup is limited
to temp files created by the current write attempt.

## Runtime determinism (Task 5)

**Option A implemented**: repository-owned canonical JSON writer replaces
`ConvertTo-Json` for all records — PS 5.1 and pwsh 7 emit byte-identical
documents and digests (T09). Contract documented here and in
`BR08-D-release-automation.md`; CI pins `shell: powershell` for consistency
while any PowerShell ≥ 5.1 remains interoperable.

## Clean-tree enforcement (Task 6)

Workspace classifier with payload-root containment semantics (T06–T08);
Release gates on it after the approval prerequisite (documented order: today
Release exits 2 on approvals; once approvals land, a dirty tree or untracked
payload-root file exits 1 with a diagnostic list); Development/SyntheticTest
record `workspaceState` in every record (schema addition, optional field).

## CI safety (Task 7)

Audited and minimally extended: new validation-only `manifest-integrity` job
(pinned 5.1, read-only suites, explicit exit propagation, no
compile/sign/tag/publish, no approval bypass, no secrets). `docs-site.yml`
untouched. Non-interactivity verified by T11 (fast, prompt-free failure).

## Defects found and fixed during BR08-D

1. `Get-ManifestWorkspaceViolations` missing from the library after a failed
   edit (every orchestrator run exited 1) — restored; a second latent bug in
   the same area treated git failure as "clean" on pwsh 7 while 5.1 classified
   it dirty — unified to conservative `dirty` on both runtimes.
2. Canonical serializer serialized `List[object]` through the PSCustomObject
   branch (this PowerShell build matches `-is [pscustomobject]` for every
   object) and crashed on `SyncRoot` — branch order fixed (IDictionary →
   enumerable → PSCustomObject).
3. Validator used `.Contains` on JS-serializer dictionaries (no overload on
   PS 5.1) and iterated Dictionary schemas via `PSObject.Properties`
   (adapted collection members) in three places — all replaced with
   shape-aware lookups (`ContainsKey` / key iteration).
4. D-suite fixture lacked C1's required `independent:` provenance prefix —
   fixture corrected (C1's model is authoritative).
5. Orchestrator initially ignored `-RootPath` for SyntheticTest; T03's
   blocking order chosen deliberately: approval gate (exit 2) precedes the
   workspace gate (exit 1) so the meaningful release prerequisite is reported
   first; hygiene becomes blocking once prerequisites exist.

## Limitations / remaining work

- The orchestrator's compiler boundary is a documented stub: BR08-E decides
  when `ISCC.exe` (if rediscovered) is invoked.
- `-WhatIf` for the *payload-heavy* Release path reports the dependency
  blocker before any payload hashing would start — by design (fast dry-runs).
- Native qualification register unchanged except recorded residuals (NQ-56
  symlinks; NQ-57 compiled-payload comparison; NQ-58 release generation with
  approvals).

## Final Git state (verification moment)

- `main` at `0afd83c`. BR08-D touches, for operator review:
  - **new untracked files**: `scripts/Invoke-UniWampRelease.ps1`,
    `scripts/verify-br08-release-automation.ps1`, and the five
    `docs/beta-review/BR08-D*.md` documents;
  - **modified tracked files** (all introduced by the BR08-C2/C3 checkpoint):
    `scripts/UniWamp.Manifest.Common.ps1`, `scripts/New-UniWampBuildInventory.ps1`,
    `scripts/New-UniWampPayloadManifest.ps1`, `scripts/New-UniWampDistributionManifest.ps1`,
    `scripts/Test-UniWampManifestSchema.ps1`, `scripts/verify-br08-manifests.ps1`,
    `scripts/verify-br08-integrity-chain.ps1`,
    `installer/integrity/{build-artifacts,payload-manifest,distribution-manifest}.schema.json`,
    `.github/workflows/windows-build.yml`,
    `docs/beta-review/register.md`, `docs/beta-review/NATIVE-QUALIFICATION.md`.
- `installer/distribution-manifest.json` byte-identical
  (`f0261925…90c16d`); dependencies inventory and schema unmodified;
  `git diff --check` exit 0.
- Checkpoint commit `465f7d5783bba34c598e784fcfe4c8f1dfdc6c17` (parent
  `0afd83cc9f115260bc072331e95404a42621631a`, 18 files changed, 1416
  insertions, 50 deletions), recorded in `register.md` by follow-up commit
  `docs(br08-d): record local checkpoint SHA`. Not pushed, not tagged.
