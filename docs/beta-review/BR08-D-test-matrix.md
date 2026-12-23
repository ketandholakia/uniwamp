# BR08-D — Test matrix (T01–T13)

Suite: `scripts/verify-br08-release-automation.ps1`. Final run:
**13 found / 13 passed / 0 failed, exit 0**.

| Id | Case | Result | Evidence |
|---|---|---|---|
| T01 | `-WhatIf` Development performs zero filesystem writes | PASS | pre/post recursive snapshot of the fixture root byte-identical |
| T02 | `-WhatIf` wins over `-Force` | PASS | `-Force -WhatIf` → zero writes + `What if:` messages emitted |
| T03 | Release `-WhatIf` surfaces real blockers, zero writes | PASS | production dry-run exit 2 (dependency eligibility exit 2), staging directory byte-identical |
| T04 | Idempotent repeated SyntheticTest execution | PASS | orchestrator run1=run2=exit 0; payload + distribution records byte-identical; VerifyChain exit 0 both runs |
| T05 | Failed second run preserves prior valid output | PASS | deleted dependency source → non-zero exit (VerifyChain catches the drift → 1; payload pendings alone → 2); prior record byte-identical |
| T06 | Dirty tracked file classified | PASS | fixture git repo; tampered tracked file → state `dirty`, file listed |
| T07 | Untracked payload-root file classified | PASS | `runtime/php/php82/stowaway.exe` → state `untracked-payload-files`, file listed |
| T08 | Non-payload untracked files not violations | PASS | `AGENTS.md`, `.agents/notes.md` → state `clean`, empty lists |
| T09 | Canonical cross-runtime determinism | PASS | PS 5.1 and pwsh 7 payload records byte-identical (same SHA-256) |
| T10 | Synthetic evidence rejected for Release | PASS | Release on fixture root → exit 3 `authoritative`, nothing written |
| T11 | Non-interactive failure is fast and exact | PASS | `-Mode Bogus` → exit 3 in <15 s, no prompt text |
| T12 | Omitted required nullable field fails; explicit null passes; CA bundle preserved | PASS | validator exit 1 (omitted `fileName`) vs exit 0 (explicit `null`, null-preserving loader); `cacert.pem` (certificate content) included, `secret.pem` (PRIVATE KEY content) excluded as `private-key` |
| T13 | Tracked distribution manifest unchanged | PASS | SHA-256 pin + `git status --porcelain` clean |

## Reuse notes (no inflated counts)

- T10 reuses the BR08-C3 production-anchoring mechanism (fresh fixture, new
  assertion context). T25/C2-T16-style retired-component coverage is NOT
  duplicated here. Exit-code propagation detail (3/2/1 through wrappers) is
  covered by C2 T40 and C3 T30; T11 adds the orchestrator-specific
  fail-fast/no-prompt assertion rather than repeating it.
- Combined unique executed checks across the four manifest-pipeline suites:
  40 (C2) + 30 (C3) + 13 (D) = **83**, plus the unchanged C1 (43) and BR08-B
  (30 + 43 controls) suites.
