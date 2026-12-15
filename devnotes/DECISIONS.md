# Decisions

Append-only. Newest at the bottom. Rewrite an entry only to record a reversal, and keep the old
verdict visible.

Format: `## D-NNN — title`, then `Date`, `Context`, `Decision`, `Consequences`.

---

## D-001 — Engine is Godot 4.4, not Unity

- **Date:** 2026-12-13
- **Context:** GDD `§8.1` specified Unity 2D, but the repo contains a Godot 4.4 (Forward Plus)
  project at `unearthed/project.godot`, created and opened in the editor.
- **Decision:** Godot 4.4 is the engine. `§8.1` updated. GDScript is the scripting language; C#
  only if a system provably needs it.
- **Consequences:** Every "plugin/package" decision in the GDD becomes a GDScript/Godot-Built-in
  vs. GDExtension decision. Lighting, particles and tilemaps are all in-engine, so no third-party
  dependency is assumed by default.

## D-002 — Dev notes live outside the Godot project

- **Date:** 2026-12-13
- **Context:** Notes inside `unearthed/` would be scanned by the editor, need a `.gdignore`, and
  end up in exports.
- **Decision:** `devnotes/` sits next to `unearthed/`, inside the git repo.
- **Consequences:** Nothing imports or exports the notes. Godot's filesystem watcher never sees
  them, so editing markdown never triggers a rescan.

## D-003 — GDD `§9.1` "current progress" is not in this repo

- **Date:** 2026-12-13
- **Context:** `§9.1` lists movement, dash, blast and simple attack/damage as already prototyped.
  `unearthed/` contains `project.godot`, `icon.svg`, `.editorconfig`, `.gitattributes` and nothing
  else — no scenes, no scripts.
- **Decision:** Treat those prototypes as prior work in a project that is not this repo. Do not
  assume any of it exists here; the player controller is built from scratch and then re-tested
  against the feel described in `§9.2`.
- **Consequences:** M0 (below) re-covers ground the GDD considers done. If the old prototype project
  is found, salvage it rather than duplicating — see `TASKS.md` Blocked-on-design.

## D-004 — Port the cave_prototype controller instead of rewriting movement

- **Date:** 2026-12-13
- **Context:** The prior prototype is `~/Desktop/GameDev/unity_projects/cave_prototype` (Unity
  6000.0.37f1, Tarodev 2D Controller base plus custom blast / dash / attack / wall-stick / movement
  tracker). It is tuned: a serialized live preset drives every number, and its collision model is
  hand-written capsule casts rather than engine character motion.
- **Decision:** Port it. Keep the structure (one controller, one external stats block, one function
  per verb, and the existing call order). Do not adopt a movement plugin, and do not swap the ground
  probes for a bare `is_on_floor()`. Full plan in `MOVEMENT.md`.
- **Consequences:** Feel carries over instead of being re-derived. Three costs: windows the prototype
  counted in ticks must be restated in seconds (Unity 50 Hz vs Godot 60 Hz), its cooldown coroutines
  must become plain timers, and `is_on_floor()` alone cannot replace the probes because it is one
  tick late and cannot tell a left wall from a right one. Ported numbers are provisional until the
  P5 feel pass records `M0-final`.

## D-005 — Single weapon equipped; dual-wield dropped

- **Date:** 2026-12-13
- **Context:** The dual-wield design (two hand inputs, order-independent combos, interaction and
  precision windows) made every weapon a fragment that only fully worked paired: N weapons meant
  N×(N−1)/2 combo states to tune, and every "weapon useful alone?" question stayed answerable only
  twice per pair. The actual goal is variety of gameplay choice.
- **Decision:** One equipped weapon, changed at resting spots. Each weapon is a complete kit:
  reliable basic attack + one defining mechanic + an upgrade path that deepens that identity.
  Roster: Basic Sword (start), Pulse Gauntlets (attack-speed stacks, decay on 4–5 s idle or damage),
  Flame Glaive (3rd hit = flame wave), War Hammer (3rd hit = radial shockwave), Vampiric Blade
  (costs health; 3rd hit absorbs). Mobility interactions moved to the movement layer, where they
  work with every weapon. Elemental/utility abilities became an unresolved ability layer. Full
  rework in GDD §3.2, changelog §12.5.
- **Consequences:** Combos like Grapple+Blast survive as mobility interactions; Grapple-Rend and
  Frost consumption survive but now need the ability layer, which needs an equipment model (§12.2).
  The whole melee roster has no ranged option, flagged open. M2 validates the model with the sword
  (shape) then the gauntlets (state); the test: glaive/hammer later must be pure data.

## D-006 — MOVEMENT.md §8 answered: no lunge, no air verb, cling stamina, mobility-only blast

- **Date:** 2026-12-13
- **Context:** P1–P3 were blocked on five design calls (§8). Answered together as one form,
  since they interact (the lunge and the air verb both change the jump/attack code shape).
- **Decision:** (1) Attack has **no lunge** — attack is the damage verb only until M2 owns
  it; the sign error resolves by deletion. (2) **No air-recovery verb** in M0 — pits and
  shafts are the gate; whichever ability becomes the air gate (grapple, orb, boots) arrives
  with the ability layer, and the jump code takes it as one added condition. (3) Wall cling
  **costs stamina** (`wall_stamina`, default 4 s, refills on landing) — walls stop being
  floors. (4) Blast stays **mobility-only**; pogo/damage is an M2+ call. (5) Prototype's
  full air control is **preserved deliberately**.
- **Consequences:** Ported numbers stay except cling timing. The `.tres` preset exposes
  `wall_stamina`, so the unlimited-cling feel is one value away (drain nothing → set
  `wall_stamina` high). No air-recovery means the golden path has no air escape: a mistimed
  blast over the pit is death, which is exactly the risk the map will ask for. When the air
  verb lands, it slots into `_handle_jump`'s gate (`grounded or coyote or stuck` becomes a
  four-term test) — that is the whole retrofit cost the plan predicted.

## D-007 — Probes are overlap queries; `is_on_floor()` is not trusted at all

- **Date:** 2026-12-13
- **Context:** MOVEMENT.md §3 planned `test_move` probes at the prototype's 0.05 m reach,
  with `is_on_floor()` kept as a cheap secondary read. Both parts failed against Godot
  4.4.1, measured in the arena: the 2D contact safe margin parks a resting body ≈0.074 m
  clear of the floor, so a 0.05 m probe cannot see the surface you are standing on; and
  `is_on_floor()`'s flag describes the *previous* tick's `move_and_slide`, so after a
  teleport it reported the player grounded 3 m above the shaft floor.
- **Decision:** All four probes (ground, ceiling, left, right) are
  `intersect_shape` overlap queries of the player's own box, offset by the probe distance,
  which is now **0.1 m** in the preset and must stay above the contact margin. No
  `is_on_floor()` anywhere in the ground decision. One probe function serves both the live
  step and arc prediction, so the drawn arc cannot disagree with the step.
- **Consequences:** Probe reach is a tunable, visible in the inspector. Unity's 0.05 numbers
  did not transfer for this one value, and it is the only ported number that did not.

## D-008 — Attack is a sector; a landed down-swing is a pogo

- **Date:** 2026-12-13
- **Context:** M0 shipped the attack as a short-lived *axis-aligned box* offset along the aim,
  with an `attack_box` size that was never drawn — so swinging down reached sideways, and the
  VFX the field promised did not exist. Separately, `§8`/D-006 parked the pogo as "M2+, needs
  blast to damage". A target to swing at existed only at ground level, so nothing above the
  player could be hit at all.
- **Decision:** (1) The hitbox is one convex **sector** centred on the aim: `attack_reach`
  (1.7 m) and `attack_arc_degrees` (110°) generate a `ConvexPolygonShape2D` fan that is
  simultaneously the collision shape and the drawn swing, parented to the player and pivoting
  on the body centre. Same point list for both, so the arc shown cannot disagree with the arc
  that hit. (2) The **pogo belongs to the attack, not the blast**: a downward swing that hits
  something *below* the player replaces the vertical axis with `-attack_pogo_power` (26,
  matched to `blast_speed` so both vertical launches feel like one move). Sideways velocity
  survives verbatim, the same rule a blast launch follows. Refused while grounded. The bounce
  is queued (`MovementCore.pogo_power`) and applied inside `step()`, because the hit resolves
  during the physics flush — after the tick's integrator step.
- **Consequences:** Blast stays mobility-only (D-006 holds; nothing about the blast changed).
  `attack_box` is gone and `attack_reach` changed meaning (offset → outer radius), so any
  tuning snapshot carrying the old fields needs re-reading. The bounce clears the dash and
  blast timers as the newest override — the lesson from this session's swallowed-launch bug,
  so a pogo can never be eaten by a verb already in flight. Air control is unchanged, so a
  pogo chain is steerable mid-bounce. The arena's single dummy is tall (2.6 m) for exactly this
  reason, and indestructible — it is a drill target, so it refills on a lethal hit instead of
  disappearing mid-combo.

## D-009 — World art is generated by a script, not sourced; and it is not pixel art

- **Date:** 2026-12-15
- **Context:** The player is a sourced pixel pack (`ASSETS/player.md`), chosen under an art strategy
  that assumed free pixel tilesets for everything else (`IMPLEMENTATION.md` §Art strategy, option A).
  The instruction for world art was the opposite: cover walls, platforms, backgrounds, decor, tiles
  and enemies, "avoid pixel art, try to use non pixel art assets as much as possible". Sourcing that
  means either a premium pack — which picks the look for us, and mixes badly with the knight already
  in the build — or a commission, which is M3-and-later money. It also means a license ledger for
  every pack, and a look none of the options actually matches.
- **Decision:** `tools/gen_textures.py` paints every world asset with NumPy + Pillow: laid masonry,
  silhouetted parallax, props, flagstones, the crawler's two animation rows. It is a build step, not
  runtime code — the PNGs are committed and the region table (`scripts/asset_regions.gd`) is
  generated with them. Smooth gradients, soft falloffs, no grid: high-resolution raster with
  anti-aliasing, sampled with mipmaps. Pixel art stays only where it was already paid for: the
  player.
- **Consequences:** Zero third-party world assets, so no license terms, no attribution, no inbox
  drop, and every asset is re-generable and re-tunable in one file. The cost is that consistency is
  now an algorithm we own: a bad constant reads as a bad game, and the generator needs the render
  harness (`unearthed/tools/capture.gd`) to be reviewable at all. Art direction stops being a
  purchasing decision until the commission window, so if a hand-made look is still wanted it has to
  displace this, not sit next to it. Biome recoloring stays as designed — one surface set, re-tinted
  per region — and the generator makes that a palette change instead of a shader.
