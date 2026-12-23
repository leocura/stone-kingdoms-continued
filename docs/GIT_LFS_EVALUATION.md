# Git LFS Evaluation (`OPS-04`)

## Current Disk Footprint (Shallow `--depth=20` Checkout)

| Directory | Size | Primary Asset Types |
| --- | --- | --- |
| `.git/` | ~324 MB | Packed git history (binary media & saves) |
| `sounds/` | ~213 MB | `.ogg`, `.mp3`, `.wav` SFX, speech, and OST |
| `assets/` | ~114 MB | `.png` sprite atlases, terrain textures, UI |
| `saves/` | ~17 MB | `.bin` serialized maps (`map_fernhaven.bin`, etc.) |
| `objects/` | ~8.6 MB | Lua entity & quad data |
| `terrain/` | ~3.6 MB | Lua terrain modules & maps |
| `libraries/` | ~2.3 MB | Vendored Lua libs & native `https` modules |

## Trade-Offs

- **Benefits of migrating `sounds/`, `assets/`, and `saves/*.bin` to Git LFS**:
  - Cuts clone size for code-only contributors and CI runs (where audio/high-res textures are often unchanged across commits).
  - Prevents future texture atlas or `.bin` map re-bakes from bloating `.git/` history.
- **Costs / Risks**:
  - **GitHub LFS quotas**: Free GitHub accounts include 1 GB storage and 1 GB/month bandwidth; a single full checkout (~344 MB of media) consumes ~34% of the monthly free bandwidth quota, and every uncached GitHub Actions `actions/checkout` with `lfs: true` counts against it.
  - **History rewrite required for existing bloat**: Tracking new files in LFS does not shrink `.git/` unless `git lfs migrate import` rewrites history (which invalidates existing commit SHAs and forks).

## Recommendation

1. **Short term (current setup)**: Keep `.gitattributes` binary declarations complete (prevents accidental CRLF corruption and futile text diffs) without rewriting git history. Keep GitHub Actions CI lightweight by using shallow clones (`actions/checkout@v4` defaults to `fetch-depth: 1`).
2. **If/when migrating to LFS**: Only migrate if a paid GitHub LFS data pack (or self-hosted LFS endpoint) is provisioned. Recommended patterns if enabled:

```gitattributes
sounds/**/*.mp3 filter=lfs diff=lfs merge=lfs -text
sounds/**/*.ogg filter=lfs diff=lfs merge=lfs -text
sounds/**/*.wav filter=lfs diff=lfs merge=lfs -text
assets/**/*.png filter=lfs diff=lfs merge=lfs -text
saves/**/*.bin filter=lfs diff=lfs merge=lfs -text
```
