# BR08-C1 — Provenance and Approval Policy

## Separation of concerns

The inventory separates two independent decisions for every component:

1. **Technical integrity approval** (`approvalStatus`) — the artifact is the approved one and its
   expected size, SHA-256 and independent provenance are recorded.
2. **Redistribution approval** (`redistributionStatus`) — the project has verified the licence and
   the right to redistribute the component.

Both must be `APPROVED` for release eligibility. They are never combined, and local observations
never grant either.

## States

| State | Meaning | Release effect |
| --- | --- | --- |
| `PENDING` | Approval or evidence not yet complete | Blocks eligibility (exit 2) |
| `APPROVED` | Required evidence recorded and verified | Permitted if evidence is complete |
| `REJECTED` | Explicitly refused | Hard validation/eligibility failure (exit 1) |
| `RETIRED` | Withdrawn from the release payload | Hard validation/eligibility failure (exit 1) |

All 23 active production components are `PENDING` for both technical and redistribution approval.
The retired `memcached` record (`lifecycleStatus: RETIRED`, schema 1.1) preserves its history and
remains unapproved; it is excluded from active profiles, eligibility and observations. Its
retirement reason is recorded in the inventory. A component with `lifecycleStatus: RETIRED` must not
declare active profiles, must not be `required: true`, and must not be `APPROVED` (T32); schema 1.0
rejects the lifecycle fields (T35).

## Evidence requirements

- **Technical approval (`APPROVED`)** requires all of:
  - non-null `expectedSize`;
  - valid, non-placeholder 64-hex-character `expectedSha256`;
  - at least one `provenanceEvidence` entry prefixed `independent:` (for example an independently
    retained upstream digest or signed release reference). Local manifest/inventory observations are
    labelled `local-*` (or `missing:`/`version-source:` records) and do not qualify.
- **Redistribution approval (`APPROVED`)** requires non-empty `licenseIdentifier` and
  `licenseEvidence` describing the verified licence text/redistribution grant.
- **Rejected values** fail validation immediately regardless of approval state:
  - invalid or placeholder `expectedSha256` (for example 64 zeros or 64 identical hex characters,
    or the known `deadbeef…` placeholder);
  - unsupported `verificationMethod`, architecture, category, artifact type or state;
  - `REJECTED`/`RETIRED` in either approval field;
  - duplicate component identifiers or duplicate profile/target payload mappings;
  - unsafe repository paths, `{app}`/`{tmp}` target violations, `..` traversal, absolute paths or
    drive-qualified paths.
- **While `PENDING`**, `expectedSize` and `expectedSha256` may be `null`, which is how the production
  inventory records unapproved components. Null is not a substitute for approval once an
  `APPROVED` state or release eligibility is requested.

## Verification methods and mismatch detection

Supported methods are `single-file-sha256`, `directory-tree-sha256` and `archive-sha256`.
Comparison reports an integrity error (exit 1) when the inventory's `verificationMethod` differs
from the observation's method — for example an inventory expected `archive-sha256` compared against
an extracted-file `directory-tree-sha256` observation, even if the two hash strings happen to match.

## Observation comparison rules

`scripts/Test-UniWampDependencies.ps1 -Mode Compare -Profile <profile|All> -ObservationPath <file>`
first validates the inventory, then compares only active components applicable to the selected
profile:

- Unexpected components in the observation that do not exist in the inventory → integrity error (1).
- A retired component reported as present in the observation → integrity error (1) (T34).
- Required component absent or `present: false` → pending (2).
- Optional component absent or `present: false` → warning only; exit code unchanged.
- `PENDING` technical or redistribution approval → pending (2).
- Missing `expectedSha256` (or observation hash/size) → pending (2).
- SHA-256 mismatch, size mismatch, verification-method mismatch, version mismatch (when expected
  version is known and observed version is present, after numeric dotted-prefix normalization) →
  integrity error (1).
- Architecture mismatch when expected is `x64`/`x86` and observed is `x64`/`x86`/`arm64` differs →
  error (1); unknown observed architecture → warning only.
- Components not applicable to the selected profile are ignored even if present in the observation.
- An integrity failure is never masked by a pending-approval result (T41, T43).

Observation files carry no approval data; modifying or rerunning observation cannot change the
inventory (verified by T22). The inventory hash must stay identical before and after observation.
Retired components are excluded from observations and counted in `retiredComponentCount` (T33).

## Release eligibility rules

`-Mode Eligibility -Profile <profile|All> [-ObservationPath <file>]` checks every applicable
active component for every selected profile (`All` covers all five profiles):

- Any applicable `PENDING` technical or redistribution status → pending (2).
- `APPROVED` without complete evidence, or `REJECTED`/`RETIRED` → error (1).
- Optional components included in the profile are evaluated exactly like required components:
  pending approval blocks that profile.
- Optional components excluded from a profile (the Full-only optionals for `PHP82`–`PHP85`) do not
  block that profile (verified by T13/T14).
- With an observation, a missing required component → pending (2); a missing optional component →
  warning only.
- Retired components are excluded from eligibility (T33).

A release is eligible only when the mode returns exit 0. The current production inventory is
correctly blocked (exit 2) for every profile because approvals are pending; there are 0 validation
errors.

## Release eligibility accounting

`-Mode Accounting` / verifier T36–T37 report unique components separately from policy findings and
per-profile repeats: 23 unique active components, 23 unique pending technical approvals, 23 unique
pending redistribution approvals, 23 unique missing approved hashes, 1 retired record; per-profile
pending counts repeat shared components in every profile that includes them (`34 × 4 + 46 = 182`
across `All`). `All` counts a shared component once per policy check.

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | Valid, compared cleanly, or eligible |
| 1 | Integrity, structural or validation failure |
| 2 | Required approval or prerequisite missing/pending |
| 3 | Invocation error or unsupported schema/profile/mode |

Failures propagate to callers as script exit codes; the tool returns these codes from child
processes and wrapper scripts (verified by T30, T38, T42, T43). When integrity failures and pending
approvals coexist, the integrity failure (exit 1) wins over pending (exit 2).
