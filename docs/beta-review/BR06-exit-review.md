# BR06 Exit Review

Verdict: **BR06 SOURCE ACCEPTED — NATIVE QUALIFICATION DEFERRED**.

## Checkout and baseline

- Repository: `U:/ketan/github/uniwamp`, branch `main`.
- BR05-R1 checkpoint commit: `11666940da02eda6796db511920ceaef3e514335`
  (`fix: make PHP switching and package restoration recoverable (BR05)`).
- Baseline before BR06 edits (working tree unchanged from BR05-R1):
  - `src/test.bat`: 236 found, 236 passed, 0 failed, 0 errored.
  - `src/build.bat`: 0 errors, 17 compiler hints.
  - `git diff --check`: clean; manifest unchanged.

## Commands run on the final BR06 source

| Command | Result |
|---|---|
| `cd src && ./build.bat` | Exit 0: 0 errors, 34 warnings/hints |
| `cd src && ./test.bat` | Exit 0: 300 found, 300 passed, 0 failed, 0 errored |
| `cd src && ./tests/UniWampTests.exe --run:Test.UniWamp.ScriptEngine.TBR06` | Exit 0: 64 found, 64 passed, 0 failed, 0 errored |
| `UniWampTests.exe` repeated 5 times | Exit 0 each: 300/300 passed |
| Runner self-tests (`--self-test-failed-assertion`, `--self-test-test-exception`, `--self-test-runner-exception`, `--self-test-zero-tests`, zero-tests with `--allow-zero-tests`) | Exits 1, 1, 2, 3, 0 as expected |
| `tests/build-config-harness.bat`, `build-process-harness.bat`, `build-regtest.bat` | Exit 0 each |
| `powershell -File tests/smoke.ps1 -Root U:\ketan\github\uniwamp` | Exit 0: "UniWamp layout smoke test passed." |
| Catalog validation (`scripts/catalog.json`) | Valid JSON, 41 unique items, 2 disabled with reasons, known step types/tokens, no credential values in run arguments |
| `git diff --check` | Exit 0 |
| `git diff --stat -- installer/distribution-manifest.json` | Empty (manifest unchanged) |

Failures found and fixed during verification:

- `Test.UniWamp.ScriptEngine.pas` failed to compile (`TScriptStep` undeclared) — added
  `Core.UniWamp.ScriptCatalog` to the unit uses.
- Seven tests failed on the first run and were fixed in source, not in tests:
  - `pass=` not redacted — added `pass` with a required `:`/`=` delimiter.
  - `Authorization: Bearer <token>` left the token orphaned — scheme tokens are now replaced
    before the `authorization` key.
  - URL user-info redaction started on the second slash — now starts after `://`.
  - `.ssh\config` at the path root not excluded — added the leading `.ssh\` prefix match.
  - `QuoteArgument` did not quote arguments ending in a backslash — now quotes and doubles them.

Open implementation gaps from the previous partial state were closed before verification:

- UI explicit reveal/copy control added to `Ui.UniWamp.ScriptManagerForm.pas`.
- Backup opt-in disclosure and restore-side manifest validation/reporting added to
  `Core.UniWamp.BackupPolicy.pas`, `BackupTypes.pas`, `ProjectBackupService.pas`,
  `Interfaces.pas` and `Ui.UniWamp.MainForm.pas`; fixtures T61–T64 added.
- Test runner now parses `--run:` filters for normal runs; self-test switches remain handled
  before parsing.

## Implemented

- Central redaction, secret registry, streaming redactor, structured argument builder,
  credential policy validation, admin credential handoff class.
- Script engine: redacted streaming output, redacted exception messages, quoted structured
  arguments, refusal of credential placeholders, stdin credential prompt channel, generated
  secret registration/cleanup, disabled-recipe enforcement.
- Catalog: WordPress/WooCommerce stdin prompt; Akaunting and OpenCart disabled with reasons.
- Backup policy, explicit opt-in options, manifest v2 fields, SSL key gating, restore-side
  manifest version validation and omitted-sensitive reporting.
- Script manager form masked credential field with explicit Reveal/Hide/Copy and save-before-closing
  guidance, cleared on destroy.
- Project backup options dialog with private-key/config checkboxes off by default and live
  disclosure warning.
- Documentation: `BR06.md`, `BR06-credential-flow.md`, `BR06-script-execution.md`,
  `BR06-redaction-policy.md`, `BR06-backup-confidentiality.md`, this review and the test matrix.

## Open items

1. **Native qualification**: WordPress/WooCommerce stdin prompt, live redacted streaming, UI
   reveal/copy panel exercise, and real project backup/restore remain deferred to a native
   Windows host (NQ-31..NQ-35 in `NATIVE-QUALIFICATION.md`).
2. **Checkpoint commit**: BR06 was reviewed and committed locally as
   `29de07044e32e18f4bd5178945712f7dbaa27020`. The earlier statement that no check ran after the
   last edit was superseded by a rerun on the committed tree: build exit 0 (0 errors, 34
   warnings), `test.bat` 300/300, focused filter 64/64, zero-match filter exit 3, self-tests
   1/1/2/3/0, five repeats 300/300, harness builds and smoke exit 0.
3. Residual audit note: log/exception redaction paths are centralized and tested, but every
   diagnostics call site was not exhaustively re-audited.
