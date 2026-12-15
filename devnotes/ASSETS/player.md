# player — integrated placeholder (2026-12-14)

Not a manifest for new art: this is the ledger entry for art already wired in. Greybox rectangles
are gone; the player is a placeholder knight until the commission order (IMPLEMENTATION.md option B).

## Source

- Pack: **Free Pixel Knight Animated Character** — lotus_garden, itch.io
  `https://lotus-garden.itch.io/pixel-knight-animated-character`
- Original archive: `pixel_knight_source.zip` (this folder, 183 kB, as downloaded)
- **License** (from the pack page, 2026-12-14): personal + commercial use; may be edited/modified;
  may **not** be resold or redistributed; credit not required. No AI used (page-tagged).
- Author also sells an expanded paid version of the same knight — one candidate for the option-B
  order if "knight-ish" survives the look review.

## Integrated state

`unearthed/assets/sprites/player/player.png` — one re-packed atlas, **rebuilt by
`../../tools/pack_player.py`** from the zip above (`python3 tools/pack_player.py`; the PNG is
derived data, and deleting it costs one command)., 704×448, 64 px cells, 7 rows
(feet re-anchored to cell bottom, body on cell centre-x; source frames had per-canvas drift and
baked vertical arcs on the jump sheet). Frames were re-anchored, not redrawn; no pixels recoloured.

| row | anim | frames | fps | loop | played by |
| --- | --- | --- | --- | --- | --- |
| 0 | idle | 8 | 8 | yes | grounded, |vx| ≤ 0.5 |
| 1 | run | 9 | 14 | yes | grounded, |vx| > 0.5 |
| 2 | jump | 7 | 12 | no | airborne, rising |
| 3 | fall | 7 | 10 | yes | airborne, falling |
| 4 | wall | 1 | — | yes | stick state (single cling frame) |
| 5 | attack | 8 | 14 | no | `attacked` signal; second strike (12 f) unused, no combo system yet |
| 6 | death | 11 | 14 | no | `died`, fits inside the 0.9 s respawn window |

Unused from the source zip: `hit/` (hurt feedback is the modulate tint + i-frames, which still
reads through a sprite), the `idle/war-idle-*` variant set (the `war-idle2-*` set is in the atlas),
attack second-strike frames, `war-run4e` (9 of 10 run frames kept).

Code: `scripts/player_visuals.gd` (atlas → SpriteFrames at runtime, state read from
`PlayerController.readout()`), node `Visuals` in `scenes/player.tscn`.

## When real art lands

Swap `player.png` + `ROWS`; every frame stays 64×64 with feet at the cell bottom and the body on
the centre line, facing right — the one interface the controller depends on. Commission brief
should ask for: idle, run, jump→fall arc (airborne ~0.6 s, 8+ frames worth), attack + recovery,
wall cling, hurt, death, and leave room for dash/blast later. Keep 32 px art height ≈ the current
2 m read (≈1 px/cm at final framing), underground-horror palette, small torch-lit silhouettes.
