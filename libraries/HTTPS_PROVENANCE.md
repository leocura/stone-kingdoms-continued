# Native `https` Module Provenance (`lua-https`)

This repository ships prebuilt native `lua-https` modules used optionally by `libraries/raven/senders/luasocket.lua` when Sentry error reporting (`config.general.enableSentry`) is explicitly enabled by the user (disabled by default).

## Tracked Binaries & SHA-256 Checksums

| Platform | Path | Format | SHA-256 |
| --- | --- | --- | --- |
| Windows x86-64 | `https.dll` | PE32+ DLL (x86-64) | `48a854cbd27262e0abc8b97f1dd646949aa759c72ffb76cec2c5bcf12cb8ea75` |
| Linux x86-64 | `libraries/linux/https.so` | ELF 64-bit shared object (x86-64) | `70a37bb91b10045afba843ca638d98c5d7790b5d53595738c09d601a2cb6d77d` |

Verify locally on Linux with:

```bash
sha256sum https.dll libraries/linux/https.so
```

## Upstream Source & Rebuild Guidance

- **Upstream project**: [love2d/lua-https](https://github.com/love2d/lua-https) (zlib license).
- **LÖVE 12+ note**: LÖVE 12 bundles `lua-https` natively; once the project migrates beyond LÖVE 11.4/11.5, these prebuilt binaries can be removed completely.
- **macOS & ARM64 status**: Prebuilt `https` binaries are currently not shipped for macOS or ARM64 Linux. `libraries/raven/senders/luasocket.lua` gracefully skips remote reporting on unsupported platforms, and `objects/Controllers/ErrorHandler.lua` writes local crash logs under `crashes/` regardless of platform or Sentry status.
- **TLS verification**: `libraries/raven/senders/luasocket.lua` defaults to `verify_ssl = true` and auto-detects standard Linux CA bundles (`/etc/ssl/certs/ca-certificates.crt`, `/etc/pki/tls/certs/ca-bundle.crt`, `/etc/ssl/ca-bundle.pem`, `/etc/ssl/cert.pem`) when `cafile` is not explicitly configured.
