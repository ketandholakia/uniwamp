# Conventions

## Guards (added after a mistake repeated)
- Report a test, build or fix as passing only after running it in the same task; quote the command and its result, and write "Not verified:" otherwise.
- Report verification against the exact source revision tested. Record commands, exit codes and results. Clearly distinguish current execution, previously verified unchanged source, and unverified changes. Documentation-only edits do not invalidate existing source verification unless they affect the build or test inputs.
