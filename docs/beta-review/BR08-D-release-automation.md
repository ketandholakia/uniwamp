# BR08-D — Release automation reference

Tool: `scripts/Invoke-UniWampRelease.ps1` (repository-owned; dot-sources `UniWamp.Manifest.Common.ps1`).

## Invocation

```powershell
powershell -ExecutionPolicy Bypass -File scripts/Invoke-UniWampRelease.ps1 -Mode Development  -Profile PHP82 [-RootPath <dir>] [-OutputDirectory <dir>]
powershell -ExecutionPolicy Bypass -File scripts/Invoke-UniWampRelease.ps1 -Mode SyntheticTest -Profile PHP82 -RootPath <fixture>   # -FixtureRoot also accepted
powershell -ExecutionPolicy Bypass -File scripts/Invoke-UniWampRelease.ps1 -Mode Release      -Profile Full
powershell -ExecutionPolicy Bypass -File scripts/Invoke-UniWampRelease.ps1 -Mode Release      -Profile PHP82 -WhatIf   # dry-run, zero writes
```

`-Profile All` expands to PHP82, PHP83, PHP84, PHP85, Full. Outputs go to
`installer/integrity/staging/` unless `-OutputDirectory` is given.

## Step order and gating

1. **Preflight** (read-only, always executed, including `-WhatIf`): runtime ≥
   PowerShell 5, mode/profile resolution (exit 3 on unknown), SyntheticTest
   fixture requirement, root existence, authoritative inventory + release
   identity presence (exit 2 when missing), Release root-anchoring (exit 3 for
   non-authoritative roots).
2. **Dependency verification** (read-only child: `Test-UniWampDependencies.ps1
   -Mode Eligibility`): Release gates here — non-zero stops with the child's
   code (today: exit 2, approvals pending). Development/SyntheticTest run it
   for diagnostics and tolerate exit 2 only.
3. **Workspace state** (read-only): recorded as `workspaceState` metadata in
   every generated record; Release gates here only **after** approvals pass —
   tracked modifications or untracked payload-root files stop Release with
   exit 1 and a diagnostic list. Untracked non-payload files and ignored
   diagnostics never block.
4. **Build artifact inventory** (mutating; ShouldProcess-guarded).
5. **Payload manifest** per profile (mutating; guarded).
6. **Compiler boundary**: BR08-E gated; the orchestrator records the boundary
   and deliberately never invokes ISCC.exe. The distribution record's
   `finalArtifact.present` reflects reality (absent).
7. **Distribution manifest** per profile (mutating; guarded).
8. **VerifyChain** per profile (read-only; runs even under `-WhatIf` when a
   record exists; any non-zero stops the orchestrator).

Stop semantics: exit 1/3 from any step stops immediately with that code. Exit 2
stops in Release; in Development/SyntheticTest it is recorded (diagnostic
pendings) and the run continues; the final orchestrator exit is the highest
severity seen.

## WhatIf contract

- Read-only steps (preflight, dependency eligibility, workspace classification,
  VerifyChain) always execute — `-WhatIf` callers see the real blockers
  (verified: production `-WhatIf` Release exits 2 on pending approvals).
- Mutating steps are skipped with PowerShell's deterministic
  `What if: Performing the operation ... on target` messages; the pre/post file
  snapshot proof shows zero writes (suite T01/T02).
- `-Force` is accepted but inert: `-WhatIf` always wins because no code path
  bypasses `$PSCmdlet.ShouldProcess`.
- `ConfirmImpact='Medium'` keeps unattended/CI runs prompt-free; the High-impact
  release actions are gated by mode (Release blocked) rather than interactive
  confirmation.

## Never-do guarantees

The orchestrator contains no Git write operations, no compiler invocation, no
signing, no publishing, no network calls. Production release generation stays
disabled while BR08/23 approvals are pending.
