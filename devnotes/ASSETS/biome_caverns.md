# Cavern world art

Everything except the player is generated, not sourced. `../tools/gen_textures.py` paints it with
NumPy + Pillow and is the source of truth: the PNGs and `scripts/asset_regions.gd` are build output,
regenerate with `python3 tools/gen_textures.py` (add `--only surfaces,props,tiles,crawler` to
rebuild a subset). Rationale for the approach is `DECISIONS.md` D-009.

No third-party packs. Nothing here needs a license line, an attribution screen, or an inbox drop.

## Surfaces — `unearthed/assets/textures/`

Tileable by construction: every block width divides the canvas and every course offset is a
multiple of the block height, so joints line up across the seam. Sampled at 32 px per world metre
(`WorldVisuals.PX_PER_M`), which matches the arena camera's zoom, so a 1024 px canvas covers 32 m.

| File | Size | Use |
| --- | --- | --- |
| `wall.png` | 1024×1024 | Climbed stone. Courses of blocks, one tone each, lit on top, shaded below, sunk in dark mortar. 64 px courses. |
| `backgr.png` | 1024×1024 | The far wall. Same masonry at 128 px courses, dimmer, bluer: reads as unreachable without a second material. The backdrop samples it coarser still (48 m per tile against the walked stone's 32 m), so the two are never one material. |
| `ledge.png` | 1024×256 | Walkable top. Worn capstone lip, moss in the joints, broken underside so a ledge end is not a clean rectangle. Deliberately not y-tileable — it is only ever drawn as a 0.4 m (0.2 m on one-ways) cap strip. |
| `void.png` | 64×256 | What a hole is made of. Near-black with a faint vertical drop, so a pit reads as depth instead of a missing texture. Painted over the whole region below the walkable plane, which is what clips the ceiling silhouette at the floor line. |
| `spires.png` | 1024×512 | The cave ceiling, painted as a silhouetted ridge with stalactites and transparent above the crest. `WorldVisuals` draws it **hung** (negative v) across the top of the level, so it reads as a roof and never as a platform. The ridge is a sum of integer harmonics of 2π/w, so it is periodic and cannot seam. |
| `glow_teal.png`, `glow_amber.png` | 128×128 | `PointLight2D` masks. Standalone files, not atlas regions: `PointLight2D` refuses an `AtlasTexture`. |
| `spore.png` | 64×64 | Particle sprite for the drifting spores. |
| `cone.png` | 256×256 | Helmet lamp cone, **unused** — kept for M1's cone-vs-sphere-vs-sonar spike. |
| `vignette.png` | 512×512 | HUD overlay: clear centre, inked corners. |

## Depth — what is behind the geometry

`WorldVisuals.FarPlane` paints everything behind the playable geometry as three quads, each sliding
at a share of the camera's motion, and it is the parallax itself rather than a `Parallax2D` per band:
that node derives its repeat lattice from a screen offset it owns outright, so the level never gets
to say where the tiling lands. Back to front — far wall (`backgr`, depth 0.62), ceiling silhouette
(`spires`, 0.38, hung), then the depth below the walkable plane (`void`, no parallax at all: a pit is
not a surface). Depth 0 is welded to the world, 1 is pinned to the view.

That slide is the cue the geometry cannot fake, and it is backed by two more, because motion is
invisible when you are standing still: every layer is dimmed and blue-shifted, and the far wall's
courses are sampled a third larger than the walked stone's. Below the floor line the backdrop stops
dead, so the level's one long horizontal seam — far stone at ~26 luma over depth at ~11 — says
"behind you" against "under you" even in flat light. `WorldVisuals.DepthPlane` adds the rest:
ceiling and deep-floor falloff, and a two-band contact halo around every piece, so a ledge reads as a
body in front of the wall rather than as a patch of it.

Measured with `tools/capture.gd` (spawn, zoom 48): walked stone 30-40 luma (σ 7-15), far wall 26
(σ 7), ceiling 28, depth below the floor line 11 — a 2.5:1 step at the floor seam. Two frames
18 m apart: the geometry slides the full 576 px, the far wall 259 px.

## Atlases — `unearthed/assets/atlas/`

Regions are addressed by name through `scripts/asset_regions.gd`, which the generator writes; the
atlas can be repacked in any order and the game code still reads `R.PROPS.shroom`.

- **`props.png`** 1680×256, 11 regions — `shroom`, `crystal`, `rubble`, `vine`, `torch`, `pillar`,
  `dummy`, `spikes`, `spore`, `glow`, `glow_warm`. Painted high-resolution, so props only ever
  shrink on screen. A region's pixel size says nothing about its world size: `WorldVisuals.PROP_METRES`
  fixes each prop's height in metres against a 1.7 m player (a mushroom is 1.1 m, a column 5 m).
- **`tiles.png`** 384×144, 24 regions — 3 rows × 8 flagstones, 48 px each, one row per platform
  width class. The only place an atlas region grounds anything: flagstones are laid one at a time and
  never tiled, so there is no seam to hide.
- **`crawler.png`** 1024×384, 22 regions — 8 × 3 grid of 128 px cells. Row 0 `rest` (8 frames, 6 fps,
  loop: breathing, antennae moving), row 1 `walk` (8 frames, 12 fps, loop), row 2 `death` (6 frames,
  12 fps, one-shot). Faces right; `flip_h` mirrors it. Feet on the cell bottom, body on the centre
  line, same contract as `player.png`.

## Import settings

`project.godot` sets `[importer_defaults] texture = {mipmaps/generate: true}`. The world samples
with `TEXTURE_FILTER_LINEAR_WITH_MIPMAPS` and props shrink ~5× from their painted size, so without
mips the decoration shimmers when the camera moves. Every prop and flagstone `AtlasTexture` sets
`filter_clip = true`: without it a prop that is mostly empty alpha samples its dark atlas
neighbours and arrives in an opaque box.

## Verification harness

`unearthed/tools/capture.gd` renders the arena through the real renderer and writes PNGs, so the art
can be judged without a window manager:

```
godot --path . -s res://tools/capture.gd     # -> /tmp/game_{spawn,crawler,pit}.png
```
