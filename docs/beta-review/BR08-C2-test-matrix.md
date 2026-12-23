# BR08-C2 — Test matrix (T01–T40)

Suite: `scripts/verify-br08-manifests.ps1`. All cases run against disposable
synthetic fixture roots under a per-run temp directory (removed in `finally`);
production inventories, approval states, the tracked distribution manifest and
real dependencies are never modified by a test case. Generators run as child
`powershell.exe -File` processes so exit codes are observed, not assumed.

Final run against the C2 working tree: **40 found / 40 passed / 0 failed, exit 0**.

| Id | Case | Expected | Result |
|---|---|---|---|
| T01 | Valid synthetic build inventory | exit 0, `build-artifacts` record, `testOnly=true`, `releaseEligible=false` | PASS |
| T02 | Valid synthetic PHP82 payload | exit 0, `payload` record, fileCount > 0 | PASS |
| T03 | Successful synthetic distribution | exit 0, `finalArtifact.present=true`, `testOnly=true`, never release-eligible | PASS |
| T04 | Deterministic repeated generation | two runs byte-identical | PASS |
| T05 | Stable ordinal entry ordering | entries ordinal-sorted regardless of filesystem creation order | PASS |
| T06 | Working-directory independence | different CWD produces byte-identical record | PASS |
| T07 | Missing application artifact | exit 2, no record written | PASS |
| T08 | Unexpected application artifact in build output | exit 1 | PASS |
| T09 | Altered executable after build inventory | payload detects drift, exit 1 | PASS |
| T10 | Incorrect application version (identity mismatch) | exit 1 | PASS |
| T11 | Unsupported architecture (`-Architecture x86`) | exit 3 | PASS |
| T12 | Missing required dependency source | exit 2 | PASS |
| T13 | Pending dependency approval | exit 2, component named, no record | PASS |
| T14 | Pending redistribution approval in Release | exit 2, no record | PASS |
| T15 | Altered dependency content after chain | VerifyChain exit 1 | PASS |
| T16 | Retired Memcached exclusion | no memcached entries; `retired-component` exclusion recorded | PASS |
| T17 | PHP82 profile isolation | php-8.2 present, php-8.3/8.4/8.5 absent | PASS |
| T18 | Full profile runtime selection | all four php components present | PASS |
| T19 | Duplicate destination rejection | exit 1 | PASS |
| T20 | Case-insensitive collision rejection | exit 1 | PASS |
| T21 | Traversal source path (`home/../runtime`) | exit 1 | PASS |
| T22 | Absolute source path (`C:/Windows/System32`) | exit 1 | PASS |
| T23 | Unexpected staging file (`-StagingRoot`) | exit 1, offending file named | PASS |
| T24 | Private key exclusion | no `*.key` entries; `private-key` exclusion recorded | PASS |
| T25 | Credential file exclusion (`auth.json`) | no leak; `credential-file` recorded | PASS |
| T26 | User project data exclusion (`www/`) | no leak; `user-data` recorded | PASS |
| T27 | Recovery artifact exclusion (`recovery/`, `*.journal`) | no leak; `recovery-artifact` recorded | PASS |
| T28 | Invalid dependency schemaVersion `9.9` | exit 3 | PASS |
| T29 | Missing final installer in Release | exit 2 | PASS |
| T30 | Incorrect installer file name | exit 1 | PASS |
| T31 | Altered final artifact | VerifyChain exit 1 | PASS |
| T32 | Modified payload inventory | VerifyChain exit 1 (binding drift) | PASS |
| T33 | Modified dependency inventory | VerifyChain exit 1 (binding drift) | PASS |
| T34 | Modified build inventory | VerifyChain exit 1 (binding drift) | PASS |
| T35 | Post-signing digest invalidation | appended signature bytes → VerifyChain exit 1 | PASS |
| T36 | Development evidence rejected for Release | exit 2, no record written | PASS |
| T37 | Synthetic evidence rejected for Release | exit 2, no record written | PASS |
| T38 | Interrupted generation preserves prior output | failed run exits 2, prior record byte-identical | PASS |
| T39 | Existing tracked manifest preservation | SHA `f0261925…90c16d` unchanged + generators refuse protected path (exit 3) | PASS |
| T40 | Exit-code propagation | wrapper child propagates 3 / 2 / 1 | PASS |

## Classification (corrected in BR08-C3)

The original C2 report described "24 negative cases" while citing ranges that
contain 31 identifiers — inaccurate. Recount from the implementations: the suite
is 40 unique executed checks: 5 positive functional (T01–T03, T17, T18),
3 determinism (T04–T06), 16 negative controls (T07–T14, T19–T23, T28–T30),
5 policy exclusion proofs (T16, T24–T27), 8 integrity preservation
(T15, T31–T35, T38, T39), 2 release-evidence refusals (T36, T37), 1 exit-code
propagation (T40). Full table: `BR08-C3-test-matrix.md`.
Note (BR08-C3 amendment): T29/T36/T37 now exercise the production-anchoring
refusal of Release mode on non-authoritative roots (exit 3) and T14/T30 run via
SyntheticTest mode; see `BR08-C3-integrity-review.md`.

## Coverage notes

- "Use actual production generation functions": every case invokes the real
  tools as child processes; no test double replaces generator logic.
- "Do not alter real dependencies for negative tests": all negative inputs are
  synthetic fixture mutations; production files are untouched.
- Exit-code classes follow the shared semantics (0/1/2/3); pending-approval
  outcomes are asserted as exit 2, never as failures of the suite itself.
- Suite-level failures exit 1; zero failures exit 0 (T40 separately proves
  child exit codes propagate through wrappers).

## Real-repo development observation (manual, not part of T01–T40)

Development-mode generation over the actual working tree produced staged
diagnostics under `installer/integrity/staging/` (build 2 artifacts; payload
PHP82: 3113 files / ~472 MB / 1575 exclusions / 34 pendings; distribution with
bindings to all three upstream documents, `finalArtifact.present=false`,
expected name `UniWamp-0.2.0-beta-PHP82-x64.exe`). Recorded as observed
evidence, not as a release qualification.
