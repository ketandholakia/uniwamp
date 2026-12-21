# BR06 Test Matrix

Fixtures live in `src/tests/Test.UniWamp.ScriptEngine.pas` (new test files could not be added
because the harness blocked the creation). 64 test procedures `BR06_T01`..`BR06_T64` cover
credential policy, structured arguments, redaction, admin handoff, backup policy/options and
catalog credential safety.

Note: fixture suffix numbers follow the order the fixtures were written and do not all match the
scenario numbers in the original BR06 test list; the scenario column below maps each fixture to
the behaviour it proves.

| Test | Scenario covered |
|---|---|
| BR06-T01 | Generated DB password absent from recipe arguments (`--dbpass=`, `--db-password=`) |
| BR06-T02 | Generated admin password token absent from catalog |
| BR06-T03 | Installed-app admin password not present in arguments |
| BR06-T04 | Credential argument step refused before launch |
| BR06-T05 | Registered secret redacted from streamed output |
| BR06-T06 | Empty credential cannot be revealed; masked text shown |
| BR06-T07 | Unsupported credential prompt channel refused |
| BR06-T08 | Supported stdin prompt channel accepted |
| BR06-T09 | Argument containing spaces quoted |
| BR06-T10 | Plain argument unchanged |
| BR06-T11 | Embedded quote escaped |
| BR06-T12 | Trailing backslashes doubled before closing quote |
| BR06-T13 | Empty argument quoted |
| BR06-T14 | Unterminated quote rejected |
| BR06-T15 | Control character rejected |
| BR06-T16 | Template splits into arguments honouring quotes |
| BR06-T17 | Build rejects unresolved placeholder |
| BR06-T18 | Build rejects credential placeholder |
| BR06-T19 | Credential placeholder detection (db, admin, token) |
| BR06-T20 | Build produces quoted command line |
| BR06-T21 | `password=` redacted |
| BR06-T22 | `pass=` / `passwd:` redacted |
| BR06-T23 | `pass64=` redacted |
| BR06-T24 | JSON password redacted |
| BR06-T25 | Authorization Bearer header redacted |
| BR06-T26 | Bare Bearer token redacted |
| BR06-T27 | API key redacted |
| BR06-T28 | Access token redacted |
| BR06-T29 | Secret / client secret redacted |
| BR06-T30 | Registered exact secret redacted in arbitrary text |
| BR06-T31 | URL user info password redacted |
| BR06-T32 | Connection-string `Pwd=` redacted |
| BR06-T33 | Non-sensitive diagnostics preserved |
| BR06-T34 | Secret split across stream chunks redacted |
| BR06-T35 | Flush redacts buffered tail |
| BR06-T36 | Large output bounded and complete |
| BR06-T37 | Log file line redacted on write |
| BR06-T38 | Exception message redacted |
| BR06-T39 | Sensitive key-name classification |
| BR06-T40 | Short values not registered |
| BR06-T41 | Admin credential initially masked |
| BR06-T42 | Explicit reveal and hide |
| BR06-T43 | Clear removes secret and prevents reveal |
| BR06-T44 | No clipboard population |
| BR06-T45 | Masked text contains no secret |
| BR06-T46 | Reveal fails with no credential |
| BR06-T47 | Replacing credential exposes only the new value |
| BR06-T48 | Secret registry count tracks register/forget |
| BR06-T49 | Private keys excluded from backup |
| BR06-T50 | `.env` files excluded |
| BR06-T51 | Database exports excluded |
| BR06-T52 | Auth token files excluded |
| BR06-T53 | SSH credentials excluded |
| BR06-T54 | Framework config files excluded |
| BR06-T55 | Project source included |
| BR06-T56 | Category names stable |
| BR06-T57 | Included/excluded category lists populated |
| BR06-T58 | Manifest version is 2 |
| BR06-T59 | Disabled recipes carry a reason |
| BR06-T60 | No recipe passes credential arguments |
| BR06-T61 | Private keys included only with explicit opt-in |
| BR06-T62 | Sensitive project configuration included only with explicit opt-in; DB exports/SSH still excluded |
| BR06-T63 | Disclosure warning and restore requirements reflect backup choices |
| BR06-T64 | Manifest JSON records version, choices, excluded categories and warnings |

## Execution status

- `cd src && ./test.bat`: exit 0 — 300 found, 300 passed, 0 failed, 0 errored
  (236 baseline + 64 BR06 fixtures).
- `cd src && ./tests/UniWampTests.exe --run:Test.UniWamp.ScriptEngine.TBR06`: exit 0 —
  64 found, 64 passed, 0 failed, 0 errored.
- Five repeated full-suite runs: exit 0 each, 300/300 passed.
- `cd src && ./build.bat`: exit 0 — 0 errors, 34 warnings/hints.
- Behaviour verified only at DUnitX level for the UI dialog/panel and full archive/restore path;
  live native qualification remains deferred (NQ-31..NQ-35).
