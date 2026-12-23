# BR08-C3 — Test matrix (BR08C3-T01..T30) and corrected C2 classification

Suite: `scripts/verify-br08-integrity-chain.ps1`. Fresh disposable fixtures per
case (removed in `finally`); generators and the validator run as real child
processes. Final run: **30 found / 30 passed / 0 failed, exit 0**.

| Id | Case | Result | Notes |
|---|---|---|---|
| T01 | Missing required binding rejected | PASS | distribution record with `build-artifact-inventory` binding removed → VerifyChain exit 1 |
| T02 | Null binding rejected | PASS | null entry injected into the bindings array → exit 1 |
| T03 | Empty binding collection rejected | PASS | `upstreamBindings: []` → exit 1 |
| T04 | Profile substitution detected | PASS | record claims PHP83 vs bound payload PHP82 → identity cross-check exit 1 |
| T05 | Version substitution detected | PASS | record semanticVersion 2.0.0 → exit 1 |
| T06 | Source revision mismatch detected | PASS | record sourceRevision altered → exit 1 |
| T07 | Architecture mismatch rejected | PASS | record architecture x86 → structural schema rejection → exit 1 |
| T08 | Stale build inventory detected | PASS | VerifyChain exit 1 (mechanism shared with C2 T34) |
| T09 | Stale payload inventory detected | PASS | VerifyChain exit 1 (mechanism shared with C2 T32) |
| T10 | Stale diagnostic output detected | PASS | `Test-ManifestRecordFreshness`: fresh before, stale after upstream mutation |
| T11 | Synthetic evidence rejected for release | PASS | Release on fixture root refused, exit 3, nothing written |
| T12 | Authoritative inventory substitution rejected | PASS | Release with fixture inventory path → exit 3 `substitution rejected` |
| T13 | Missing required dependency evidence blocks release | PASS | production Release payload PHP82: exit 2, output names `missing expectedSha256 evidence` (read-only production touchpoint) |
| T14 | Integrity error not masked by pending approval | PASS | pending composer + duplicate destination → exit 1 (error dominates) |
| T15 | Directory junction containment | PASS | real junction created unprivileged inside a mapped source → `reparse-point directory rejected`, exit 1 |
| T16 | Files under reparse-point parent excluded | PASS | junction-as-parent child files absent from entries |
| T17 | Path normalization collision rejected | PASS | `home/adminer/../adminer` source → exit 1 |
| T18 | Legitimate MariaDB schema SQL included | PASS | `share/init.sql` in payload entries |
| T19 | Customer database export excluded | PASS | `data/export.sql` mapping-excluded; no entry |
| T20 | Legitimate authentication plugin included | PASS | `caching_sha2_password.dll` in entries |
| T21 | Credential-bearing configuration excluded | PASS | `auth.json` + `.env` → `credential-file` exclusions, no entries |
| T22 | Lite XL packaged resources included | PASS | `data/colors/monokai.lua` in entries |
| T23 | Staging diagnostics cannot enter payload sources | PASS | `-OutputPath` inside a mapped source → overlap guard exit 3 |
| T24 | VC++ temporary payload stage preserved | PASS | `{tmp}/vc_redist.x64.exe` entry with `targetStage: "tmp"` |
| T25 | Retired component remains excluded | PASS | mechanism shared with C2 T16 |
| T26 | Deterministic repeated output | PASS | repeated + cross-directory byte-identical; pwsh 7 run recorded (cross-runtime bytes differ — serializer formatting; documents the per-runtime determinism scope) |
| T27 | Invalid schema property type rejected | PASS | valid record validates (exit 0); `sizeBytes: "not-a-number"` → exit 1 |
| T28 | Interrupted generation preserves prior output | PASS | mechanism shared with C2 T38 |
| T29 | Existing tracked manifest unchanged | PASS | SHA + `git status --porcelain` clean |
| T30 | Child-process failure propagation | PASS | 3 / 2 / 1 propagated through wrapper |

## Corrected BR08-C2 classification (Task 10)

The C2 report described "24 negative cases" while citing identifier ranges
containing 31 IDs. Recount from the actual test implementations — the C2 suite is
40 unique executed checks, classified as:

| Class | Count | Identifiers |
|---|---|---|
| Positive functional | 5 | T01, T02, T03, T17, T18 |
| Determinism | 3 | T04, T05, T06 |
| Negative controls (generation rejects input) | 16 | T07, T08, T09, T10, T11, T12, T13, T14, T19, T20, T21, T22, T23, T28, T29, T30 |
| Policy exclusion proofs | 5 | T16, T24, T25, T26, T27 |
| Integrity preservation | 8 | T15, T31, T32, T33, T34, T35, T38, T39 |
| Release-evidence refusal | 2 | T36, T37 |
| Exit-code propagation | 1 | T40 |

No identifier is counted twice; every check is a distinct executed case. The C2
documentation has been corrected accordingly. The combined BR08-C2/C3 evidence
base is therefore **70 unique executed checks** (40 + 30), of which the
negative/policy/integrity/refusal families dominate — the correct basis for
judging the pipeline's negative-control depth.
