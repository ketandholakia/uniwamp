# BR03 — Interruption and Migration Recovery

This document defines the recovery contract for interrupted configuration migrations and the
evidence that backs it. All deterministic tests inject `IConfigPersistence` and
`IMariaDbSecretStore`; production keeps the real atomic writer and DPAPI store.

## Migration sequence and interruption points

A legacy credential migration executes in this order:

1. Validate original configuration (JSON parse, object root, strict version, ports/fields).
2. Resolve existing protected credential state (`secret.read`).
3. Persist the intended credential when required (`secret.write`).
4. Verify protected readback (`secret.read`).
5. Persist the sanitized configuration without plaintext password (`config.write`).
6. Complete migration (`clsLegacyMigrated`, `Writable = True`, `LoadOrCreate` returns True).

Interruption behaviour by point:

| Interruption point | On-disk state after failure | In-memory / reported state | Recovery |
| --- | --- | --- | --- |
| Before secure-store persistence (store write fails) | Original config bytes untouched, no `.bak` | `clsLegacyMigrationRequired`, `LastMigrationFailed`, read-only, error exposed | Retry with a fresh config instance migrates once the store works |
| After secure-store persistence, before config replacement | Protected credential stored; original config still contains plaintext | `clsLegacyMigrationRequired` or `clsLoadFailed` (persistence failure), read-only, error exposed | Retry reuses the matching protected credential (no second write if it matches) and persists the sanitized config |
| After readback verification, before configuration replacement | Credential stored and verified; config unchanged | `clsLoadFailed` on persistence failure; read-only | Fresh instance retries deterministically; protected credential preserved |
| After configuration replacement | Sanitized config on disk with current version; protected credential stored | `clsLegacyMigrated` / success | Next load reports no migration (`clsCurrent`); idempotent |
| During cleanup / rejected paths | Rejected file bytes unchanged; `.invalid` copy for malformed/non-object; no `.bak` | Rejected state, read-only | Explicit operator action; automatic retry does not overwrite |

Recovery guarantees pinned by tests:

- **Deterministic retry** — `TestFailedMigrationCanBeRetriedDeterministically`,
  `TestCredentialMigrationThenPersistenceFailureRecovers`: a fresh `TUniWampConfig` completes the
  interrupted migration on retry and reports `clsLegacyMigrated`.
- **Idempotent migration** — `TestLegacyVersionMigrationReportsSuccess` reloads the persisted result;
  `TestCurrentConfigLoadsWithoutMigration` asserts zero writes for current files.
- **No credential loss** — failed store write/read/readback leaves the original plaintext file
  untouched; after store success the matching stored credential is not rewritten on retry.
- **No destructive automatic retry** — rejected loads never call the persistence or secret-store
  writer; `Save` is refused while read-only and `SetDefaults` cannot restore writability over an
  existing file; retry is a new explicit `LoadOrCreate` attempt.
- **No newly created plaintext backups** — migration and failure paths never create `.bak`
  (`BackupFileName` is empty when the on-disk config contains a legacy credential, and failed saves
  stop before replacement). The original plaintext file remains as the recoverable source until a
  successful sanitized replacement.

## Operator recovery procedure (native)

If a migration fails on a real machine (for example protected-store failure or `ReplaceFile`
access denied):

1. Do not hand-edit or delete the original `uniwamp.json`; it remains the recoverable copy.
2. Resolve the environment problem (DPAPI/profile access, file permissions/locks).
3. Restart UniWamp: the next load retries the migration. If a protected credential was already
   stored, it is reused; if not, the legacy value is stored and then the sanitized config is
   written.
4. If the protected value differs from the legacy value, the message reports the conflict;
   resolve which password is authoritative explicitly. UniWamp never overwrites the existing
   protected credential automatically.

## Portability

- `ResolveConfiguredPath` normalizes separators and resolves relative paths (document root, vHost
  docroot/SSL files, sync local/working paths) against the current `AppRoot`, so a moved installation
  root is rewritten to the new root on migration.
- Legacy absolute installation-root prefixes are replaced with the current `AppRoot`.
- External project directories (paths outside the old/new application root) are preserved
  untouched (covered with `D:\ExternalProject\site` in `TestLegacyInstallRootPathsMigrate`).
- Unicode and space-containing directories, ambiguous external `www` paths, and unavailable
  machine-bound DPAPI credentials after moving to another machine are covered by the path helper's
  string handling and by the conflict/read-failure logic, but have no dedicated dedicated-fixture
  case; they remain native qualification (NQ-18). The secret-portability hint tells the operator to
  re-enter credentials after moving installations or machines.
