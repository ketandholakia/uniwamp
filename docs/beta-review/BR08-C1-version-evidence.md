# BR08-C1-R1 — Version Evidence for Previously UNKNOWN Components

Date: 2026-12-23. Base HEAD: `dcfce4431972e273a42a1b34d2efa11e94d5a3e2`.
Observed version identity is evidence of what the workspace contains; it is **not** technical approval, redistribution approval or release eligibility.

## Evidence method

- Windows PE version resources and Authenticode status for executables: `Get-Item` version properties and `Get-AuthenticodeSignature` on local files.
- Repository release identity: `installer/UniWamp.Version.issinc` (`UniWampSemanticVersion "0.2.0-beta"`).
- Upstream release references, publisher URLs and independent checksums were not captured locally. The register records them as not recorded rather than inventing them.

## Results

| Component | Previous | Observed | Evidence source | Confidence | Remaining uncertainty |
| --- | --- | --- | --- | --- | --- |
| `vcpp-redistributable-x64` | UNKNOWN | `14.44.35211.0` | Local PE resource of `installer/redist/vc_redist.x64.exe`: FileVersion `14.44.35211.0`, ProductVersion `14.44.35211.0`, ProductName `Microsoft Visual C++ 2015-2022 Redistributable (x64) - 14.44.35211`, CompanyName `Microsoft Corporation`; Authenticode status Valid, signer `CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US` | High for local binary identity | Official release reference, independent checksum and redistribution evidence not recorded; file is an x86 PE bootstrapper stub carrying the x64 runtime |
| `dashboard` | UNKNOWN | `0.2.0-beta` | Repository release identity from `installer/UniWamp.Version.issinc`; repository-owned content in `home/dashboard` | High as release identity; no independent component version exists | Release-level identity only; no independent upstream version; notices not audited |
| `scripts` | UNKNOWN | `0.2.0-beta` | Repository release identity from `installer/UniWamp.Version.issinc`; repository-owned content in `scripts` | High as release identity; no independent component version exists | Release-level identity only; bundled script licenses not individually audited |
| `templates` | UNKNOWN | `0.2.0-beta` | Repository release identity from `installer/UniWamp.Version.issinc`; repository-owned content in `templates` | High as release identity; no independent component version exists | Release-level identity only |
| `uniwamp-application-icon` | UNKNOWN | `0.2.0-beta` | Repository release identity from `installer/UniWamp.Version.issinc`; `src/UniWamp_Icon.ico` is a 9608-byte ICO type 1 with one image and no version resource | High as release identity; no independent component version exists | Release-level identity only |
| `memcached` | UNKNOWN | UNKNOWN (retired) | No binary in workspace; `runtime/tools/memcached` contains only `.gitkeep`; no publisher, version or license evidence | Not identifiable | Retired from initial beta by operator decision 2026-12-23; history retained for future optional integration. No download performed |

## Resulting counts

- Inventory records: 24 (23 active, 1 retired).
- Active components with `componentVersion` `UNKNOWN`: 0.
- Retired components with `componentVersion` `UNKNOWN`: 1 (`memcached`).

## What this does not approve

Observed versions and signatures are provenance evidence only. All 23 active components remain `PENDING` for technical approval and `PENDING` for redistribution approval, and all `expectedSize`/`expectedSha256` values remain `null`. Real release eligibility therefore remains correctly blocked with exit 2.
