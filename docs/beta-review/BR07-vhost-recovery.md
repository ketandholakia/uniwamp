# BR07 VHost Transactional Recovery

`Core.UniWamp.VHostTransaction` performs Add/Update/Delete through a staged pipeline that captures
prior state before mutation and rolls back with conflict detection when a later subsystem fails.

## Captured prior state

- `config/uniwamp.json` and its backup.
- Generated Apache vhost configuration.
- Managed hosts region.
- Managed certificate/key file ownership.
- Newly created document root.
- Apache service state (restarted/started through the BR04 lifecycle gate in `Runtime.pas`).

## Behaviour (verified by BR07-T36..T45c)

- Successful isolated vhost creation (`T36`), invalid input rejection (`T36b`), and user
  document-root survival (`T43`).
- Failed writes restore the prior configuration, Apache config, hosts region and certificate
  ownership in reverse order, with conflict checks for each subsystem (`T37`..`T42`, `T44`).
- Primary and secondary failures are both reported; a secondary rollback failure marks the
  outcome recovery-required and retains recovery artifacts under `config\recovery\vh-<timestamp>`
  (`T45`, `T45b`).
- Recovery artifact directories are created exclusively with a `-<n>` retry on collision instead
  of timestamp-only creation (`T45c`).
- Hosts external edits inside the managed block become an explicit conflict; external lines
  outside the block are preserved (`T43b`..`T43d`).
- Failed built-in certificate generation preserves prior certificate/key files; only managed SSL
  files are removed on commit.
- Existing secondary evidence files (`TestT39b`, `T41b`) remain covered.

## Deferred

Native vhost create/update/delete against a running Apache service, real certificate generation
and recovery-artifact inspection in the UI are deferred to a native host (`NQ-38`).
