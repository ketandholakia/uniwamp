# BR06 Redaction Policy

## Central rule set

`Core.UniWamp.Diagnostics.RedactSensitiveText` delegates to
`Core.UniWamp.ScriptSecurity.RedactSensitiveValue`. Every diagnostic path that previously used
the old four-key redaction now uses:

- **Key-based values**: keys matching sensitive names or fragments (password, passwd, pass64,
  pwd, secret, token, api key, access key, access/refresh/auth token, credential, private key,
  client secret, authorization) followed by `:`, `=` or whitespace and a value. Quotes around
  values are respected. Values stop at whitespace or delimiters (`; & , } ] " '`).
- **Authorization schemes**: `Bearer <token>` and `Basic <token>` values are replaced.
- **URL user information**: `scheme://user:password@host` becomes `scheme://user:[redacted]@host`.
- **Connection strings**: covered by the key rule (`Pwd=`, `Password=`, `User ID=`/`Uid=`
  untouched unless sensitive).
- **Registered exact values**: every generated/supplied secret registered with
  `TSecretRegistry` is replaced wherever it appears, longest first; values shorter than 4
  characters are not registered.
- **Non-sensitive text** is preserved verbatim.

## Streaming and bounds

- `TDiagnosticRedactor` buffers partial lines and redacts complete lines as they arrive, so
  secrets split across process-output chunks are still caught.
- The pending buffer is bounded: without a newline, at most 64 KiB is retained, with older
  content flushed through `RedactSensitiveValue`. Work per chunk is linear in chunk size.
- `Flush` redacts and returns any remaining tail.

## Call sites

- `AppendRotatedLogLine` / `AppendTextToLogFile` in `Core.UniWamp.Diagnostics`.
- `TScriptEngine.Execute` output sink and exception handler.
- `ScriptEngine.ValidateRequirements` error messages are catalog text only (no secrets).
- `TScriptManagerForm` no longer logs the raw admin password; the existing
  `FormatGeneratedAdminPasswordMessage` still outputs `[redacted]`.

## Known limits

- Very long single-line output without a newline is redacted in 64 KiB segments; a secret
  spanning a flush boundary with no newline and no registered value could theoretically be
  split. Registered secrets are matched across the boundary as long as they remain in the
  buffered segment.
- Redaction is pattern-based for unknown secrets; arbitrary unstructured secrets are only
  redacted if registered or contextually labelled.
