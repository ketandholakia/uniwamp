# BR08-C1 — Exit Review

> Historical: superseded by `BR08-C1-R1-exit-review.md` (2026-12-23), which reconciles schema 1.1,
> the Memcached retirement, resolved version identities and the 43-scenario suite.

Date: 2026-12-22. Branch: `main`. Base HEAD: `dcfce4431972e273a42a1b34d2efa11e94d5a3e2`.
BR08-C1 changes are uncommitted for operator review; no commit, push or tag was performed.

Verdict: **BR08-C1 SOURCE COMPLETE — DEPENDENCY APPROVALS PENDING**

## Final report

1. **Component inventory count:** 24 components declared in `installer/integrity/dependencies.json`.
2. **Required and optional counts:** 20 required, 4 optional (Full-only: `git-for-windows`,
   `mailpit`, `redis`, `memcached`).
3. **Independently approved dependencies:** 0 technical approvals and 0 redistribution approvals.
4. **Local-observation-only dependencies:** 23 present in the local workspace (unapproved,
   observation only); 1 missing (`memcached`, placeholder `.gitkeep` only). Total 24 not approved.
5. **Missing provenance:** 24 of 24 components lack an `independent:` provenance evidence entry.
6. **Missing redistribution evidence:** 24 of 24 components lack verified redistribution evidence.
7. **Eligibility for each installer profile:** every profile is **BLOCKED pending approvals**
   (exit 2, 0 validation errors):
   - `PHP82`: 17 components; 34 pending (eligibility), 51 pending in comparison.
   - `PHP83`: 17 components; 34 pending, 51 pending in comparison.
   - `PHP84`: 17 components; 34 pending, 51 pending in comparison.
   - `PHP85`: 17 components; 34 pending, 51 pending in comparison.
   - `Full`: 24 components (20 required + 4 optional); 48 pending, 69 pending + 1 warning in
     comparison (optional Memcached absent).
   - `All`: 184 pending aggregate, 69 pending + 1 warning in comparison.
   No profile is release-eligible. Correct blocking is expected; validator correctness is
   demonstrated separately by 0 errors and 30/30 regression scenarios.
8. **Regression test results:** `scripts/verify-br08-dependencies.ps1 -RepoRoot .` → 30 found,
   30 passed, 0 failed (exit 0), covering T01–T30. Detailed results are in
   `BR08-C1-test-matrix.md`.
9. **Existing manifest integrity:** `installer/distribution-manifest.json` is unchanged, SHA-256
   `f0261925cd3f7091df1478d4dc9a7f931aa041005c2bdc59a7687c892e90c16d`; `git diff --quiet` and
   `git diff --check` exit 0; no dependency binaries were modified or downloaded.
10. **BR08-C2 eligibility:** **Not eligible / not started.** BR08-C1 boundaries prohibit starting
    BR08-C2; the dependency approval pipeline is not yet qualified (BR08/23 remains open) and
    release is blocked for every profile until independent provenance, technical approvals and
    redistribution approvals are recorded. Any BR08-C2 work requires operator decision after this
    checkpoint is reviewed.

## Checks executed on the final tree

| Check | Result |
| --- | --- |
| PowerShell parser syntax check on the 3 new scripts | syntax OK (3/3) |
| `scripts/verify-br08-dependencies.ps1 -RepoRoot .` | 30 found, 30 passed, 0 failed; exit 0 |
| `scripts/Test-UniWampDependencies.ps1 -Mode Inventory` | exit 0 (24 components; 20 required, 4 optional; 0 approved) |
| `scripts/Get-UniWampDependencyInventory.ps1 -InputRoot . -OutputPath <temp>` | exit 0 (24 components; 23 present, Memcached missing) |
| Compare per profile (`All`, `PHP82`–`PHP85`, `Full`) against observation | exit 2 (pending); 0 errors; pending 69/51/51/51/51/69, warnings 1 for `All`/`Full` |
| Eligibility per profile without and with observation | exit 2 (pending); 0 errors; 184/34/34/34/34/48 pending |
| `scripts/verify-br08-installer-profiles.ps1 -RepoRoot .` | 30 found, 30 passed, 0 failed; exit 0 |
| `installer/build-installer.bat validate` | 30 found, 30 passed, 0 failed; exit 0 |
| `src/tests/UniWampTests.exe` | 361 executed, 361 passed, 0 failed, 0 errored; exit 0 |
| `git diff --check`; manifest hash/`git diff --quiet` | exit 0; manifest unchanged (`f0261925…16d`) |

## Files delivered (uncommitted)

- `installer/integrity/dependencies.schema.json`
- `installer/integrity/dependencies.json`
- `scripts/Get-UniWampDependencyInventory.ps1`
- `scripts/Test-UniWampDependencies.ps1`
- `scripts/verify-br08-dependencies.ps1`
- `docs/beta-review/BR08-C1.md`
- `docs/beta-review/BR08-C1-dependency-model.md`
- `docs/beta-review/BR08-C1-provenance-policy.md`
- `docs/beta-review/BR08-C1-profile-coverage.md`
- `docs/beta-review/BR08-C1-test-matrix.md`
- `docs/beta-review/BR08-C1-exit-review.md`
- `docs/beta-review/inventory/BR08-dependency-approvals.csv`
- `docs/beta-review/register.md` (BR08/23 status update; remains open)

## Corrections made during implementation

- Single-profile selection in `Test-UniWampDependencies.ps1` was array-collapsed so `[0]` picked
  the first character; profile name resolution is now wrapped in `@(...)` (fixed T23/T28).
- Verification wrapper argument passing was simplified to named parameters so empty optional
  arguments are omitted (fixed T30); all 30 scenarios pass.

## Remaining work / open items

- BR08/23 stays **OPEN** until the complete integrity pipeline is qualified: independent evidence
  and operator approval for all 24 components (technical + redistribution), including Memcached
  artifact/retirement decision, VC++ redistribution terms evidence, and version identification for
  six `UNKNOWN`-version components.
- No installer payload selection, dependency binary, schema of `distribution-manifest.json`, or
  Inno Setup script was changed.
- Inno Setup compilation was not run (`ISCC.exe` absent); native installer qualification deferred.
- BR08-C2 has not been started.
