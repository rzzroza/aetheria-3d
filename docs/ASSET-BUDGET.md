# Asset Budget (HD realistic / semi-realistic "Witcher-like" target)

Status: **plan + measured vault snapshot** (not a claim the game already ships 10 GB of HD assets).
Hard cap: **<= 10 GB total** (shipped install / packaged game + assets). Keep headroom; never fill to 10.0.

## Measured current usage (2026-05-22 snapshot)

Source: `.vault` (Poly Haven CC0, gitignored) — measured, not estimated.

| Category (vault dir) | Files | Size (du / manifest) | Notes |
|---|---:|---:|---|
| `textures/` | 547 files, 183 texture sets | 5.1G (`du -sh`), 5.03 GiB (MANIFEST sum) | 4k PBR JPG sets: Diffuse 181 files / 1.80 GB, nor_gl 183 / 2.13 GB, Rough 183 / 1.10 GB |
| `hdri/` | 0 | 0 | none downloaded |
| `models/` | 0 | 0 | none downloaded |
| `audio/` | 0 | 0 | none |
| `ui/` | 0 | 0 | none |
| loose root (`MANIFEST.tsv`) | 1 | 38 KB | manifest only |
| **TOTAL** | **548** | **5.1G** | textures only |

Tooling: `tools/fill_vault.py` (Poly Haven API, CC0) targets `TARGET = 5 * 1024**3` (5 GiB); downloads 4k PBR textures (Diffuse + nor_gl + Rough JPG), 4k HDRIs (<200 MB each), 1k glTF models (<150 MB each). `tools/asset_report.py --check` enforces vault budgets.

Not present (inspected): `docs/EXPORT.md`, `godot/README.md`.

## Category budget (shipped / packaged, sums <= 10 GB)

"Source vault" is raw download material; "shipped" is what ends up in the build/pck/apk. Budget the shipped footprint; keep raw vault as source only.

| Category | Budget (shipped) | What counts | Notes |
|---|---:|---|---|
| Environment textures (terrain, foliage, props, architecture) | 3.50 GiB | imported/compressed textures used in-game | largest pool; VRAM-compressed, mipmapped |
| HDRIs / sky / cubemaps | 0.50 GiB | sky HDRIs, baked env probes | 1-3 hero skies; prefer 2k shipped, keep 4k in vault only |
| Models (env props, structures, weapons, clutter) | 2.00 GiB | meshes + imported materials | glTF/GLB; LODs; share materials/atlases |
| Characters / creatures / animations | 1.50 GiB | bodies, armor, hair cards, rigs, anim clips | reuse rigs; bake anims; cap texture res |
| Audio (music, SFX, ambience, VO) | 0.80 GiB | streamed music + SFX banks | Ogg Vorbis; mono SFX; stream long tracks |
| UI / fonts / VFX textures / decals | 0.20 GiB | UI atlases, fonts, particle sprites, decals | atlas; small fonts subset |
| APK / export overhead (binary, engine, scripts, shaders, misc) | 0.70 GiB | Godot export template/runtime, .pck overhead, compiled shaders, loose data | measure per platform build |
| **Headroom (reserve, unallocated)** | **0.80 GiB** | — | do not plan to spend |
| **TOTAL** | **10.00 GiB** | | **hard cap** |

Rule: any category that grows borrows from headroom first, then triggers a cut (below). Never exceed 10.00 GiB total.

## Compression / import guidance (Godot 4)

Apply on import (not by hand-editing source vault files):

- **Textures (general):** enable mipmaps; use VRAM compressed modes (`VRAM Compressed` / S3TC on desktop, ETC2/ASTC on mobile as needed). Do not ship raw 4k JPGs as-is.
- **Texture size caps:** default 2k max for props/terrain; 4k only for hero assets (player/hero weapon/key vista); 1k for small clutter/decals. Downscale on import.
- **Normal maps:** import as normal map (linear, RG/BC5-style where supported); never sRGB.
- **HDRIs/sky:** keep 4k source in vault; ship 2k (or 1k) radiance/cubemap; use Godot sky import / panorama compression.
- **KTX2/BasisU:** prefer GPU-transcodable compressed textures (BasisU/KTX2 pipeline) for shipped builds where the Godot import/toolchain supports it; verify visual quality on normals/roughness.
- **Meshes:** glTF/GLB; enable mesh LOD generation where useful; remove unused vertex attributes; merge small static props.
- **Shared materials:** one material per surface type; reuse PBR sets across meshes; avoid per-mesh unique 4k maps.
- **Audio:** Ogg Vorbis; music 96-128 kbps stereo (streamed), SFX 64-96 kbps mono, short one-shots; trim silence; no WAV/FLAC in shipped build.
- **Fonts:** subset glyphs to used ranges; one family + few weights.
- **UI:** atlas sprites; 9-slice; avoid full-screen uncompressed overlays.
- **Build hygiene:** export only used resources; exclude `.vault/`, raw sources, tests from export; review `.pck` contents; measure actual APK/pck size per release.

## What to cut first if over budget

Cut in this order (largest/lowest-player-impact first), re-measure after each step:

1. **Downscale textures 4k -> 2k** for non-hero assets (biggest win; normals/roughness first to 2k).
2. **Drop texture channels not used** (e.g. separate roughness -> packed ORM/AO-rough-metal channel; drop unused maps).
3. **Reduce texture set count** — dedupe similar materials; reuse one ground/rock/wood set across scenes.
4. **HDRIs:** ship 1-2 skies at 2k/1k instead of multiple 4k.
5. **Models:** remove high-poly variants; keep 1 LOD set; decimate background props; share materials.
6. **Audio:** lower music bitrate to 96 kbps; mono ambience; shorten/cull unused SFX/VO takes.
7. **Characters/creatures:** cap non-hero to 2k body/1k props; reduce animation clip count (cull unused takes).
8. **UI/VFX:** atlas/halve particle sprite sizes.
9. **Last resort:** cut content (fewer unique material families / props) — only after compression/dedup exhausted.

## Importing from the vault

Tool: `tools/import_vault.py` — copies a selected texture set (by name) or a category
from `.vault/textures/...` into `godot/assets/textures/hd/`.

Command example (dry-run, preview only):

```sh
python3 tools/import_vault.py \
    --set bark_brown_01 \
    --maps diff,nor_gl,rough \
    --res 1k \
    --dry-run
```

Command example (real import, copies files):

```sh
python3 tools/import_vault.py \
    --set bark_brown_01 \
    --maps diff,nor_gl,rough \
    --res 1k
```

Per-batch cap: `--max-mb 200` (default). No single import batch may exceed 200 MB
of source textures. This keeps individual updates small and avoids inflating the
git repository; large binaries are pulled on demand from the vault, never committed.

Why the vault itself is not committed: the `.vault` directory holds 5.1 GiB of CC0
Poly Haven PBR textures (183 sets). Committing raw 4k source files would bloat the
repository and make clones impractical. The vault is gitignored; only the imported,
compressed, Godot-ready textures in `godot/assets/textures/hd/` are tracked.
Import tooling reads `.vault/MANIFEST.tsv` to know which files to copy and ensures
the per-batch size limit is respected.

## Verification

```sh
python3 tools/asset_report.py            # table
python3 tools/asset_report.py --check    # non-zero if over budget
```

Update this doc and `BUDGET_BYTES` in `tools/asset_report.py` together when budgets change.
