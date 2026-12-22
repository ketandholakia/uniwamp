# BR08-C1 — Profile Coverage and Eligibility

## Profiles

`installer/integrity/dependencies.json` supports five installer profiles: `PHP82`, `PHP83`,
`PHP84`, `PHP85` and `Full` (`All` is the validator aggregate over all five). Profile membership is
declared per component in `applicableProfiles` and mirrored in `payloadMapping.profiles`.

## Membership matrix

Common required components (16 in every profile): Adminer, Apache HTTP Server, Cmder, Composer,
Dashboard, Lite XL, MariaDB Server, Node.js 22.23.1, PuTTY, scripts, templates, UniWamp application,
UniWamp application icon, VC++ redistributable, WinSCP and WP-CLI — plus exactly one PHP runtime
matching the profile (`php-8.2`, `php-8.3`, `php-8.4` or `php-8.5`), for 17 required components per
PHP profile.

| Component | PHP82 | PHP83 | PHP84 | PHP85 | Full | Required |
| --- | --- | --- | --- | --- | --- | --- |
| `php-8.2` | yes | — | — | — | yes | required |
| `php-8.3` | — | yes | — | — | yes | required |
| `php-8.4` | — | — | yes | — | yes | required |
| `php-8.5` | — | — | — | yes | yes | required |
| `git-for-windows` | — | — | — | — | yes | optional |
| `mailpit` | — | — | — | — | yes | optional |
| `redis` | — | — | — | — | yes | optional |
| `memcached` | — | — | — | — | — | retired |
| All other 16 components | yes | yes | yes | yes | yes | required |

`memcached` remains in the inventory as a **RETIRED** record with no active profiles; it is excluded
from every profile and from release eligibility. The installer payload declaration and directory
entry were removed from `installer/UniWamp.Common.issinc` (operator decision: initial beta excludes
Memcached).

Counts (active components only):

| Profile | Applicable components | Required | Optional |
| --- | --- | --- | --- |
| PHP82 | 17 | 17 | 0 |
| PHP83 | 17 | 17 | 0 |
| PHP84 | 17 | 17 | 0 |
| PHP85 | 17 | 17 | 0 |
| Full | 23 | 20 | 3 |
| All | 23 | 20 | 3 |

## Eligibility behaviour

- An optional component that is included in a profile is checked like a required one. A pending
  Full-only optional component blocks `Full` (T13) but does not block `PHP82` (T14).
- Profile filtering applies to both direct component selection and the command-line modes (T28).
  In T28, a missing `beta` component fails `PHP82` (exit 2) while `PHP83` ignores it (exit 0).
- Local availability does not override approval state. Retired `memcached` is not observed as a
  release input; a present retired component in the observation is an integrity error (exit 1).
- `All` is an aggregate over the five profiles; a single shared component appears in every profile
  that includes it, so pending counts are profile-specific findings and are not unique components.

## Pending accounting (R1 reconciliation)

| Measure | Count |
| --- | --- |
| Unique active components | 23 |
| Unique retired components | 1 |
| Unique components with pending technical approval | 23 |
| Unique components with pending redistribution approval | 23 |
| Unique components with missing approved `expectedSha256` | 23 |
| Unique components with missing independent provenance evidence | 23 |
| Unique components with missing verified redistribution evidence | 23 |
| Unique components with `UNKNOWN` version (retired Memcached only) | 1 |

Per-profile pending counts repeat the same unique component in each profile that includes it:
16 shared common components appear in 5 profiles, each PHP runtime in 2 profiles, and the 3
Full-only optionals in 1 profile. Eligibility checks 2 policies per applicable component
(technical approval, redistribution approval); Compare adds the missing approved hash check for
present components.

## Production result per profile

Commands:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/Test-UniWampDependencies.ps1 -Mode Eligibility -Profile <profile>
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/Test-UniWampDependencies.ps1 -Mode Compare -Profile <profile> -ObservationPath <temp>/br08c1-prod-obs.json
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/Test-UniWampDependencies.ps1 -Mode Eligibility -Profile <profile> -ObservationPath <temp>/br08c1-prod-obs.json
```

| Profile | Eligibility (no observation) | Compare (with observation) | Eligibility (with observation) | Release state |
| --- | --- | --- | --- | --- |
| PHP82 | exit 2 — 0 errors, 34 pending | exit 2 — 0 errors, 51 pending | exit 2 — 0 errors, 34 pending | BLOCKED pending approvals |
| PHP83 | exit 2 — 0 errors, 34 pending | exit 2 — 0 errors, 51 pending | exit 2 — 0 errors, 34 pending | BLOCKED pending approvals |
| PHP84 | exit 2 — 0 errors, 34 pending | exit 2 — 0 errors, 51 pending | exit 2 — 0 errors, 34 pending | BLOCKED pending approvals |
| PHP85 | exit 2 — 0 errors, 34 pending | exit 2 — 0 errors, 51 pending | exit 2 — 0 errors, 34 pending | BLOCKED pending approvals |
| Full | exit 2 — 0 errors, 46 pending | exit 2 — 0 errors, 69 pending | exit 2 — 0 errors, 46 pending | BLOCKED pending approvals |
| All | exit 2 — 0 errors, 182 pending | exit 2 — 0 errors, 69 pending | exit 2 — 0 errors, 182 pending | BLOCKED pending approvals |

Explanation: after the Memcached retirement, 17 × 2 = 34 pending checks per PHP profile,
23 × 2 = 46 in `Full`, and `All` sums `34 × 4 + 46 = 182`. Comparison adds the missing approved
`expectedSha256` check for present components (23 × 3 = 69 in `All`/`Full`; 17 × 3 = 51 in each PHP
profile). Because retired Memcached is no longer applicable, observation mode now reports 0
warnings (previously one warning for the absent optional). Every result has 0 errors and exit 2,
confirming the validator works and the release is correctly blocked by pending approvals.

## Gaps affecting coverage approval

- All 17 required components per PHP profile and all 23 active Full components still need independent
  provenance, approved size/SHA-256, technical approval and verified redistribution evidence.
- Memcached is retired from the initial beta payload; its historical record carries no approval.
- The VC++ redistributable's version (`14.44.35211.0`) is identified but its publisher evidence and
  Microsoft redistribution terms still need operator-approved evidence before
  `vcpp-redistributable-x64` can be approved.
- Until then no profile is eligible for release and BR08/23 remains open.
