# BR08-C3 — Pending-count reconciliation (C1 vs C2/C3)

C1 remains authoritative for dependency approvals. C2/C3 impose additional
artifact-evidence requirements. The counts are NOT equalized; every difference is
explained below at reason level, measured against the production tree.

## Measured release-gate findings (production tree, current tooling)

| Stage / profile | Total | tech | redist | hash | version | license | provenance | mode |
|---|---|---|---|---|---|---|---|---|
| Release payload PHP82 | 52 | 17 | 17 | 17 | 0 | 0 | 0 | 0 |
| Release payload PHP83 | 52 | 17 | 17 | 17 | 0 | 0 | 0 | 0 |
| Release payload PHP84 | 52 | 17 | 17 | 17 | 0 | 0 | 0 | 0 |
| Release payload PHP85 | 52 | 17 | 17 | 17 | 0 | 0 | 0 | 0 |
| Release payload Full | 70 | 23 | 23 | 23 | 0 | 0 | 0 | 0 |
| Release distribution PHP82 | 54 | 17 | 17 | 17 | 0 | 0 | 0 | 2 |

`tech` = technical approval PENDING; `redist` = redistribution approval PENDING;
`hash` = missing expectedSha256 evidence; `mode` = upstream generation-mode
mismatch (Development-labeled staging upstreams presented to Release).

## Reconciliation

- **Applicable components**: PHP82–85 each have 17 applicable active components;
  Full has 23 (the four single-profile PHP runtimes plus the shared set). These
  match C1's component coverage exactly.
- **C1 eligibility counts (34 per single-PHP profile, 46 for Full, 182 across
  All) = technical + redistribution findings** (2 per applicable component:
  17×2=34, 23×2=46, 34×4+46=182). C1 records missing expected hashes in its
  inventory/compare modes; its eligibility total is the two approval classes.
- **C2/C3 Release payload = C1 + expected-hash evidence**: 52 = 34 + 17
  (PHP82–85); 70 = 46 + 23 (Full). The additional findings are the C2 release
  gate requiring `expectedSha256` for every applicable component — C1 tracks the
  same condition but does not include it in the eligibility total.
- **C2/C3 Release distribution = payload + upstream mode consistency**: 54 =
  52 + 2. The 2 extra findings are the Development-labeled staging upstream
  records currently present for PHP82; they disappear once upstreams are
  regenerated in a mode-consistent way (and are a deliberate release gate).
- **Zero-contribution reasons**: missing version (no UNKNOWN versions in the
  production inventory), missing license evidence and missing provenance
  evidence (the production inventory carries `licenseIdentifier`,
  `licenseEvidence` and `provenanceEvidence` for every component). These rules
  stay enforced; they simply have nothing to report today.
- **No duplicate reporting within a stage**: each finding is a distinct
  (component, reason) pair; a component with two missing classes produces two
  findings that describe different conditions (approval state vs evidence
  presence). A pending technical approval does not suppress the redistribution
  or evidence findings for the same component — deliberate, so approvers see
  the complete evidence checklist per component.
- **Development-mode diagnostics** remain at C1 parity (34 pendings for PHP82)
  because the release-only evidence classes are not applied outside Release
  mode; this preserves the C1-comparable observation channel.

## Conclusion

C1 34/46 and C2/C3 52/70/54 are consistent: the deltas are exactly the
release-grade artifact-evidence classes (expected hashes) and the distribution
stage's upstream mode-consistency requirement. No condition is counted twice
within a stage, and no approval status was modified to produce these numbers.
