# BR08-E — Compilation pipeline reference

## Compiler wrapper (`scripts/Invoke-UniWampInstallerCompile.ps1`)

```powershell
powershell -File scripts/Invoke-UniWampInstallerCompile.ps1 -Mode Development -Profile PHP82 [-RootPath <dir>] [-OutputDirectory <dir>] [-IsccPath <path>] [-WhatIf]
```

- **ISCC discovery**: explicit `-IsccPath` is authoritative (missing → exit 2,
  no silent fallback); otherwise `UNIWAMP_ISCC_PATH` → per-user Program Files
  (`%LOCALAPPDATA%\Programs\Inno Setup 6`) → machine Program Files → Program
  Files (x86) → PATH. Discovered on this host: Inno Setup **6.7.3**.
- **Atomic staging**: ISCC compiles into an isolated `.compile-<guid>` temp
  directory; only on compiler exit 0 are the executable and the compiler-issued
  `compile-manifest.txt` moved to the staged output
  (`installer/Output/staged/UniWamp-staged-0.2.0-beta-<Profile>-x64.exe`,
  git-ignored). A failed compile removes the temp dir and leaves any prior
  staged artifact untouched (suite T12).
- **ShouldProcess**: `-WhatIf` resolves ISCC, validates the profile/inputs,
  prints the exact planned ISCC command line and performs zero writes and zero
  invocations; `-Force` is inert (T02).
- **Mode separation**: Release refused exit 2 (independent of the orchestrator
  gate); Development/SyntheticTest produce clearly staged, non-release-named
  output.

## Orchestrator integration

`Invoke-UniWampRelease.ps1 -CompileInstallers` (Development/SyntheticTest)
invokes the wrapper at the former boundary step: exit 2 (ISCC absent) is
tolerated and recorded as `installer compilation unavailable`; exit 1/3 stops
the run; exit 0 records the staged installer. Release mode never compiles and
remains blocked exit 2 on BR08/23 before reaching the boundary.

## NQ-57 expected-vs-compiled comparison (`scripts/Compare-UniWampInstallerPayload.ps1`)

```powershell
powershell -File scripts/Compare-UniWampInstallerPayload.ps1 -ExpectedManifestPath <payload-manifest.json> -CompileManifestPath <compile-manifest.txt>
# or, once an extraction tool is approved: -ExtractedDir <extracted payload dir>
```

- Expected side: the staged BR08-C2/C3 payload manifest (per-file SHA-256,
  size, `sourceRelativePath`, `relativePath`, component ids, exclusions).
- Compiled side (either input): the ISCC `OutputManifestFile` TSV
  (per-file SHA256Sum + OriginalSize — compiler-issued from the actual compiled
  payload, no unpacker required) or a directory tree of extracted installer
  files.
- Matching: exact repo-relative key, then longest-suffix match against
  `sourceRelativePath` (or `relativePath` for build-inventory entries) —
  independent of where the repo/fixture root sits.
- Findings classes: MISSING FROM COMPILED PAYLOAD, UNEXPECTED COMPILED FILE,
  SIZE MISMATCH, DIGEST MISMATCH, SENSITIVE/RETIRED LEAK (memcached, private
  keys, conf/config certificates, `.env`, credentials, database data, recovery
  artifacts, test binaries). Exit 0 only with zero findings.

## Real result on this host (ISCC 6.7.3 present)

1. First comparison: 7 findings — genuine `.iss`-vs-manifest drift
   (cmder vendored `.git*` files compiled in; cmder `Excludes` extended with
   `.git*,.git\*,.github\*`) plus a stale expected manifest (regenerated).
2. Recompiled: **exit 0 — matched=3118/3118, zero findings**. The compiled
   PHP82 installer payload exactly equals the staged expected manifest
   (per-file SHA-256 + size), with the `{tmp}`-stage VC++ redist included and
   all mapping/policy exclusions absent as expected.

NQ-57 status: comparison qualified via the **compiler-issued manifest** on a
real ISCC 6.7.3 compilation. Raw-exe extraction comparison (innounp/
innoextract) remains unavailable on this host and prohibited to install; it is
recorded in `NATIVE-QUALIFICATION.md` as an optional re-verification layer, not
as a gap in the exact-match evidence.
