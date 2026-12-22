# Release Process

UniWamp keeps a `distribution-manifest.json` in `installer/` as a release-side
inventory for the bundled application binary and runtime payloads.

## Regenerate the manifest

The current manifest records the BR08-A inventory (`v0.2.0-alpha`); aligning it with the `0.2.0-beta` release identity in `installer/UniWamp.Version.issinc` is deferred to BR08-C. `installer/build-installer.bat` does not regenerate or modify `installer/distribution-manifest.json`; it reads the version identity from `installer/UniWamp.Version.issinc` when a manifest is generated explicitly with `installer/GenerateDistributionManifest.ps1`.

## What the manifest records

- `name`
- `version`
- `sourceUrl`
- `license`
- `sourcePath`
- `targetPath`
- `primaryArtifact`
- `sha256`

The `sha256` value is computed from the component's primary artifact so it
changes when the release payload file changes.

## When to update it

- When a bundled runtime changes
- When the UniWamp executable version changes
- When a bundled tool is added or removed
- When a payload path changes in the installer profile

## Signing

UniWamp does not currently sign release artifacts in the build script. The
expected external release flow is:

1. Build the app and installers with `installer\build-installer.bat all` (or one profile such as `PHP82`).
2. Verify `installer\distribution-manifest.json` and the installer outputs.
3. Sign the generated `UniWamp-<version>-<Profile>-x64.exe` installers and any standalone
   executable payloads with an Authenticode certificate.
4. Publish the signed artifacts together with the release notes and manifest.

The signing step should use the same certificate and timestamping service for
all published binaries in a release batch.
