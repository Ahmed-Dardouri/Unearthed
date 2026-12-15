# Tasks

Read this first each session. `[ ]` open · `[~]` in progress · `[x]` done · `[B]` blocked on design.

Ordering rule: nothing past M0 until the player controls well. Every later milestone (dual-wield,
darkness, combat feel, settlement) is judged by feel, and feel cannot be judged on a bad controller.

## M0 — Movement port (Unity prototype → Godot)

Plan, source numbers, and the engine differences that affect them: **`MOVEMENT.md`**. Phases are
P1→P5 there. Built 2026-12-13: see `PROGRESS.md` (M0 entry) and the automated report in `QA.md`.

- [x] §8 answered as one form → **D-006** (no lunge, no air verb in M0, cling stamina 4 s,
      mobility-only blast, air control preserved)
- [x] Prototype located and read: `~/Desktop/GameDev/unity_projects/cave_prototype` — the live preset,
      the 640-line controller, the camera. Read-only reference, do not edit.
- [x] P1 locomotion — `movement_core.gd` + `player_stats.gd`/`.tres`; every §1 number inspector-editable
- [x] P2 wall stick — probes, `v.y ≥ 0` gate (Godot y-down), gravity lock, wall-jump impulse, and the
      new `wall_stamina` from D-006
- [x] P3 dash + blast — timers not coroutines, wall refill, blast-down, 1.3× and 0× wall-blast multipliers
- [x] P4 debug rig — trail, state readout, arc prediction, transition log; F1 toggles
- [ ] **P5 feel pass (the human step — this is what M0 was waiting on).** F5 in the editor, run the
      checklist in `QA.md`, report feelings in words; record finals as `M0-final` in `QA.md`
- [x] Input map: 10 named actions in `project.godot`, no key literals in scripts, still remappable
- [x] Test arena: ground, ramp, shaft, pit, low ceiling, one-way platform (`scenes/test_arena.tscn`)
- [x] Damage + hurt/die feedback: pit hazard + i-frames + respawn; dummy target for the attack
- [~] Golden path: run ✓ jump ✓ wall-stick ✓ die ✓ restart ✓ — automated in
      `test/integration/test_arena.gd`; **dash, blast-down and wall-blast are un-judged by a
      human**, and killing the dummy is only tested point-blank

## M1 — Darkness is a mechanic (GDD §9.2)

The GDD's central unanswered question. Cheap to test, decides the visual identity of the whole game.

- [ ] Dark test room; four lighting modes on a toggle key: helmet cone light, spherical light,
      bioluminescence-only, sonar-reveal
      — *preconditions landed 2026-12-15: the arena is a lit cave with glow, bio-lights and a
      parallax backdrop, and the lamp is currently a point light. `assets/textures/cone.png` is
      generated and unused, waiting for this spike. See `ASSETS/biome_caverns.md` and the
      `unearthed/tools/capture.gd` render harness, which M1 needs either way.*
- [ ] 2D lights + normal maps on one wall/floor set, so cone-vs-sphere is judged on real shading
- [ ] Sonar reveal prototype: expand-on-reveal, is it readable, does it cause discomfort
- [ ] Report in `QA.md` comparing the four on: readability, tension, navigation-without-fear,
      performance. Pick one primary + one supplement.

## M2 — Weapon layer (GDD §3.2.2–§3.2.4, §9.3)

Dual-wield is dead; the system is one equipped weapon with a data-driven kit (D-005). Two weapons
in this milestone, chosen to validate the data model: the sword proves the shape, the gauntlets
prove it can hold state.

- [ ] Weapon data model: a Resource per weapon (cooldown, range, arc/AOE shape, damage, passive id)
      + one shared "attack landed" event. The prototype's attack prefab spawn + dash-state pattern
      is the starting point, timers not coroutines
- [ ] Basic Sword: directional short-range AOE, moderate cooldown, hit feedback (hit-stop, knock,
      flash — see `MOVEMENT.md` §7 feedback layers)
      — *partly landed ahead of M2: the directional sector hitbox and the pogo exist as one
      hardcoded attack (D-008). Folding it under a weapon Resource is this box's remaining work.*
- [ ] Pulse Gauntlets: slow base cooldown; landed hits ramp cooldown down to a stack cap; decay
      after 4–5 s without a landed hit; taking damage drops stacks; visible stack state
- [ ] Equipping: one weapon, changed only at resting spots (placeholder UI: keybind on a rest point)
- [ ] Model check: adding the gauntlets must not change the sword's code. A third weapon (glaive or
      hammer) later must be data only — if it needs code, redesign the model then, not now
- [ ] Open values to test, not guess: does a whiff advance a counter; is decay-on-damage a hard
      reset; does the ramp read as reward (§12.2)

## M3 — Third-hit passives + mobility-weapon independence (after M2)

- [ ] Flame Glaive: slightly longer reach, slightly less damage, third hit = directional flame wave
- [ ] War Hammer: sword AOE, much slower/harder, third hit = radial medium-range shockwave
- [ ] Both on the existing counter — verify zero new engine code (the model check from M2)
- [ ] Mobility interactions (§GDD 3.2.5) re-verified with two different weapons equipped: traversal
      must not depend on the weapon
- [ ] Vampiric Blade only after the health system exists (needs player HP with real consequences;
      currently nothing can die)

## M4 — Settlement slice (GDD §4.3, §9.3)

Vertical slice of the hub: a few NPCs, one quest, one resting spot, and the feeling of unsafe safety.

- [ ] Resting spot = weapon change point + checkpoint (§3.3 commitment rule)
- [ ] Dialogue/quest data format; branching kept shallow until the factions in §12.2 are decided
- [ ] Electromagnetic detector as a readable UI for cell density

## Backlog (not scheduled, do not start early)

- Movement upgrades with reasons and prior art, split into now/needs-design/not-now:
      `MOVEMENT.md` §7. Highest value-per-hour: ceiling-clip coyote guard, corner correction, landing
      buffer, apex half-gravity, sustained-lift jump
- Vampiric Blade (health cost + third-hit absorb); blocked on player HP being a real system
- Ability layer (frost, lightning, wind, gravity, mines, orbs, grapple, ranged): blocked on how
      abilities are equipped — §12.2's biggest open question since the dual-wield removal
- Channelled piercing shot + Grapple-Rend; needs the grapple, the stack model, and the ability layer
- Monster wiki / journal restoration UI
- Enemy sensory systems (vibration, heat, bio-electric)
- Map with fog of war and fast travel
- Save system — deliberately late; every milestone so far is throwaway prototype

## [B] Blocked on design

Each item is a `§12.2` open question; the GDD owns the answer, this is only the queue.

- How abilities get equipped (relic slots? separate system?) → blocks everything ability-related
- Roster question: does a ranged weapon belong in (crossbow/spear candidates) → blocks post-M3 scope
- Settlement factions, key NPCs, outcomes → blocks M4 content (not the M4 slice mechanics)
- Map layout and region order → blocks anything past M4
- Child's curse specifics, endings → late, no effect before then

## Resolved

- The prior prototype was found: `~/Desktop/GameDev/unity_projects/cave_prototype`. Port, do not
  rewrite (`MOVEMENT.md`, D-004). Its Unity project is read-only reference — do not edit it.
