# BR08-C3 — Exit review

Status date: 2026-12-23. Base HEAD: `f0a5e93c6480fddc369bedde86d4b067847e3c01`.

Verdict: **BR08-C2/C3 CHECKPOINT COMPLETE — PRODUCTION ELIGIBILITY BLOCKED AS EXPECTED**

## What C3 changed relative to the accepted C2 implementation

Code (all reviewed before staging):

- `scripts/UniWamp.Manifest.Common.ps1` — reserved-filename and trailing
  dot/space rejection in the safe-path check; machine-configuration policy class
  (file-typed certificates only, after the `ssl/`-directory rule was proven to
  exclude shipped PHP OpenSSL support); `Get-ManifestAuthoritativeRoot`,
  `Test-ManifestIsAuthoritativeRoot`, `Test-ManifestPathUnderRoot`,
  `Test-ManifestOutputOverlap`, `Test-ManifestRecordFreshness`; direct-iteration
  fix for the `@()`-on-List runtime trap.
- `scripts/New-UniWampPayloadManifest.ps1` — Release production anchoring
  (root + authoritative inventory), reparse-point directory rejection with
  subtree skip, input-output overlap guard, stray-return capture.
- `scripts/New-UniWampBuildInventory.ps1` — Release production anchoring.
- `scripts/New-UniWampDistributionManifest.ps1` — `Assert-ManifestReleaseAnchoring`
  (root, authoritative inventory, all upstream paths under the repository;
  Generate + VerifyChain paths), mandatory-binding enforcement, null-binding
  rejection, structural validation of record and bound payload, record↔payload
  identity cross-checks, build-inventory source resolution for artifact entries,
  stray-return capture.
- `scripts/verify-br08-manifests.ps1` — T14/T29/T30/T36/T37 updated to the
  hardened Release semantics (T14 via SyntheticTest; T29/T36/T37 assert the
  production-anchoring refusal; T30 exercises the filename check in
  SyntheticTest mode).
- `installer/integrity/payload-manifest.schema.json` — `machine-configuration`
  exclusion reason; `targetStage`/`sourceRelativePath` retained from C2; path
  patterns broadened to mirror the tool's real acceptance (real payload contains
  characters outside the original class, e.g. `!init.lua`).
- `.gitignore` — narrow `installer/integrity/staging/` rule (schemas and the
  dependency inventory stay tracked; verified via `git check-ignore`).

New files:

- `scripts/verify-br08-integrity-chain.ps1` (BR08C3-T01..T30, 30/30 exit 0).
- `scripts/Test-UniWampManifestSchema.ps1` (repository-owned structural
  validator; keyword coverage = exactly the keywords used by the three C2
  schemas; unsupported constructs exit 3 so the coverage gap cannot be silent).

## Defects found and fixed during C3 (summary)

1. `@()` on `List[object]` throws on this PowerShell build — overlap guard and
   any future collection handling must iterate directly.
2. Un-captured `Test-ManifestModeCompatibility` returns leaked `True` to stdout.
3. VerifyChain resolved build-artifact entries to wrong repository paths.
4. Structural validator reported present-but-null required properties as missing
   (null presence vs value conflation; PS 5.1 `ConvertFrom-Json` drops null
   properties entirely, which surfaced the issue).
5. Schema path patterns stricter than the tool's own acceptance — real payload
   (`!init.lua`) failed validation; patterns aligned to the documented character
   policy.
6. Machine-configuration rules initially excluded shipped PHP `extras/ssl`
   support files; narrowed to file-typed certificate rules.
7. C3 suite fixture generator mapped PHP components out of their own profiles
   (`php-8.2` → `php2` replace bug) — fixture-side, fixed and re-proven.

## Staging output safety (Task 8)

- `installer/integrity/staging/` is ignored by the new narrow rule; authoritative
  JSON documents remain tracked (verified with `git check-ignore` in both
  directions).
- Staging diagnostics contain no credentials and no absolute machine paths
  (records store repo/fixture-relative paths only; product identity carries the
  git revision, not a host path).
- `Test-ManifestRecordFreshness` classifies staged records fresh/stale/broken
  and is demonstrated by BR08C3-T10; the final battery regenerated the chain
  after the last code edit and VerifyChain reports it fresh (exit 0).
- Existing successful output preservation after failed generation: C2 T38 and
  BR08C3-T28. Pre-existing staging files were not deleted; the three C2-era
  records regenerated during C3 were produced by this work stream and are
  listed in the checkpoint contents.

## Remaining native qualification (recorded in NATIVE-QUALIFICATION.md)

- NQ-56: reparse-point containment is proven for NTFS junctions on this host
  (T15/T16); admin-gated symbolic-link creation and other reparse variants
  remain for the native qualification pass.
- NQ-57: compiled installer payload comparison (BR08-E).
- NQ-58: full production release generation once approvals land (BR08/23).
- NQ-46..NQ-55 unchanged (installer compilation, installation, upgrade,
  uninstall, wizard paths, compiled metadata).

## Local checkpoint

Combined BR08-C2/C3 commit created after source qualification:

- Staged: 3 schemas, shared library, 3 generators, 2 verifiers + 1 new suite,
  structural validator, `.gitignore` rule, 6 C3 documents, corrected C2
  documents, `register.md`, `NATIVE-QUALIFICATION.md`.
- Excluded: staging diagnostics (`installer/integrity/staging/`, now ignored),
  synthetic outputs, dependency binaries, personal paths, tracked-manifest
  changes (none exist).
- `git diff --cached --check` exit 0 before commit. Commit message:
  `feat: generate and verify staged distribution manifests with integrity bindings (BR08-C2/C3)`.
- Commit `2b8cf2ccc1a5563437f52ae7da1a749acb76cc3f` (parent
  `f0a5e93c6480fddc369bedde86d4b067847e3c01`, 25 files changed, 5592
  insertions), recorded in `register.md` by follow-up commit
  `docs(br08-c3): record local checkpoint SHA`. Not pushed, not tagged.

## BR08-D eligibility

Eligible from the C2/C3 side: the manifest pipeline, mode gates, integrity
bindings, negative controls and qualification evidence are in place and green.
BR08-D (release automation, WhatIf support, idempotency, CI safety) can proceed
without further C-phase work. Production release generation remains structurally
blocked until BR08/23 approvals, VC++ redistribution evidence and BR08-E
compilation exist.
