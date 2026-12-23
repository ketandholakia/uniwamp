# BR08-E — Test matrix (T01–T15)

Suite: `scripts/verify-br08-installer-compile.ps1`. Final run:
**15 found / 15 passed / 0 failed, exit 0** (includes the live ISCC
compilation; runtime ≈ 7 minutes due to lzma2/ultra64 solid compression).
T15 was added by the BR08-E operator spot-check on comparator path matching.

| Id | Case | Result | Evidence |
|---|---|---|---|
| T01 | Missing ISCC returns exit 2 cleanly, zero writes | PASS | explicit `-IsccPath` is authoritative; non-existent path → exit 2 with diagnostic; fixture snapshot byte-identical |
| T02 | `-WhatIf` resolves ISCC + command line, zero writes; `-WhatIf` beats `-Force` | PASS | ISCC resolved, planned command line printed, `-Force -WhatIf` zero writes |
| T03 | Orchestrator Release blocked before compiler invocation | PASS | `-CompileInstallers` Release dry-run exits 2 on BR08-C1 eligibility; staging untouched |
| T04 | Static: installed-version detection present | PASS | `GetInstalledDisplayVersion` + AppId key + parser present in the real `.issinc` |
| T05 | Static: downgrade protection present; removal detected | PASS | real source clean; mutated copy (safeguard stripped) flagged by the same scanner |
| T06 | Static: uninstall preservation present; no unsafe deletes | PASS | templates `onlyifdoesntexist uninsneveruninstall`; no `[InstallDelete]`/`[UninstallDelete]`; mutated copy flagged |
| T07 | Comparator: exact match → exit 0 | PASS | synthetic manifest pair, `exactly matches` |
| T08 | Comparator: missing compiled file → exit 1 | PASS | `MISSING FROM COMPILED PAYLOAD` |
| T09 | Comparator: unexpected extra file → exit 1 | PASS | `UNEXPECTED COMPILED FILE` |
| T10 | Comparator: altered digest → exit 1 | PASS | `DIGEST MISMATCH` |
| T11 | Comparator: retired/sensitive leak → exit 1 | PASS | memcached path + `.env` both flagged `SENSITIVE/RETIRED LEAK` |
| T12 | Wrapper atomic safety: failed compile preserves prior staged artifact | PASS | broken-`.iss` fixture → wrapper exit 1, prior staged `.exe` SHA unchanged, no partial `.exe` |
| T13 | Live ISCC compilation + NQ-57 comparison | PASS | real compile (ISCC 6.7.3) → staged `UniWamp-staged-0.2.0-beta-PHP82-x64.exe`; comparator (exact anchored matching, `-RootPath` + `-BuildInventoryPath`) against the staged expected manifest → exit 0 (`exactly matches`) |
| T14 | Tracked distribution manifest unchanged | PASS | SHA pin + `git status --porcelain` clean |
| T15 | Comparator: same filename compiled into the wrong directory fails | PASS | operator spot-check: `runtime/php/php83/php.exe` compiled row vs expected `runtime/php/php82/php.exe` → both `MISSING FROM COMPILED PAYLOAD` and `UNEXPECTED COMPILED FILE`, exit 1 (exact anchored matching rejects loose suffix matches) |

## Comparator matching contract (tightened per BR08-E operator spot-check 1)

Matching is **exact normalized path comparison only** — no tail-suffix
fallback. Manifest mode anchors the compiler's absolute `SourceFilename` paths
to `-RootPath` (or the last `/uniwamp/` segment when omitted), then compares
against each expected entry's `sourceRelativePath` (build-inventory entries are
resolved through `-BuildInventoryPath`, which is required for manifests
containing app/icon entries; unresolved entries are an exit-1 finding, not a
silent skip). Extracted mode compares `{app}`-relative extraction paths exactly
against app-stage `relativePath` entries (`{tmp}`-stage files are not extracted
and are skipped). A file compiled into the wrong directory can therefore never
match (T15).

## Native prerequisites recorded

- T13 executes natively because ISCC.exe 6.7.3 is present on this host.
- innounp.exe / innoextract.exe are absent (installation prohibited): the
  comparator's raw-extraction input mode is implemented and covered by the
  synthetic fixtures but the raw-exe extraction step itself remains an open
  native prerequisite — recorded in `NATIVE-QUALIFICATION.md` (NQ-57 note).
- Actual native installation/upgrade/uninstall execution remains NQ-46..NQ-55
  (BR09 native qualification pass).
