# Asset manifests

One file per area (`player.md`, `biome_caverns.md`, `audio_core.md`), written by the agent when a
greybox feature wants its real asset. Sections are self-contained so one can be forwarded to an
artist alone. Each entry: path in `unearthed/`, size/grid, frames + fps, pivot, format, license
requirement, timing reference from the running build.

One area breaks the rule: `biome_caverns.md` documents art that is **generated**, not delivered —
`../tools/gen_textures.py` is its source of truth and no license line applies to it.

Inbox for deliveries: `../../art_drops/` (repo root). Drop originals as received; say
"drop landed" and integration + license ledger happen from there.
