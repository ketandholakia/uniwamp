# BR06 Script Execution

## Structured argument construction

`TScriptEngine.RunStep` no longer expands and concatenates the whole argument template:

1. `TStructuredArguments.SplitTemplate` splits the template on whitespace, honouring
   double-quoted sections. It rejects unterminated quotes and raw CR/LF/NUL control characters.
2. Each token is expanded with `ExpandTokens` (paths, project name, database tokens).
3. The expanded token is rejected if it still contains `${...}` or a credential placeholder,
   or contains NUL.
4. `TStructuredArguments.QuoteArgument` quotes the token using Windows command-line rules
   (spaces/tabs/quotes trigger quoting; embedded quotes are backslash-escaped; trailing
   backslashes before a closing quote are doubled; empty argument becomes `""`).
5. Tokens are joined with single spaces and passed as a single raw argument string to
   `TProcessManager.StartInteractive`, which does not invoke a shell.

## Credential delivery

- `credentialPrompt: "dbpass"` or `"adminpass"` causes the engine to send the matching
  in-memory secret over the child's stdin (`SendLine`), close stdin (`CloseInput`) and then
  wait. Failure to send terminates the child and fails the step.
- No recipe currently passes a generated password as an argument.

## Catalog validation and disabled recipes

- `TScriptCatalogItem` now carries `Disabled` / `DisabledReason` and `TScriptStep` carries
  `CredentialPrompt`.
- Disabled items fail `ValidateRequirements` and `Execute` with the reason, before any step runs.
- Akaunting and OpenCart are disabled (their installers only accept credentials as arguments);
  WordPress/WooCommerce use the stdin prompt channel.

## Output and failure handling

- All child output passed to `OnOutput` flows through a per-execution `TOutputRedactorSink`
  backed by `TDiagnosticRedactor`; a final `Flush` emits the buffered tail redacted.
- `RunStep` exceptions in `Execute` have their message and captured output redacted.
- Non-run step output (such as `write_file` acknowledgements) is also sent through the
  redacting sink.

## Verification status

- Code compiled with 0 errors (33 hints/warnings) before the test-unit replacement.
- Native installs (WP-CLI prompt, redacted streaming, stdin behaviour) were **not** executed.
