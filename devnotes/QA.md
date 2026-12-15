# QA & prototype reports

One entry per prototype or measurement. Empty until M0/M1 produce numbers.

Each report: **Setup** (scene, build, input), **Observations** (what happened, with numbers),
**Verdict** (keep / change / kill), **Follow-up** (task line it changes).

Negative results are recorded with the same weight as positive ones — a lighting mode or weapon
combination rejected for a stated reason is worth more than an untested idea kept in the GDD.

## Open questions these reports must answer

| Question | Report needed | Milestone |
| --- | --- | --- |
| Cone vs. spherical vs. bioluminescence-only vs. sonar — which is primary? | dark-room comparison | M1 |
| Does the player navigate darkness without fear-of-the-unknown frustration? | same report, `§10.2` | M1 |
| Does adding the gauntlets require any change to the sword's code? | data-model check | M2 |
| Does the attack-speed ramp read as a reward, or go unnoticed? | gauntlets feel test | M2 |
| Does losing stacks on damage read as fair or as double punishment? | gauntlets feel test | M2 |
| Is a third-hit counter legible mid-fight? | glaive/hammer test | M3 |
| Does any single weapon dominate? | weapon comparison | M3 |
| Does traversal stay identical across weapons? | mobility independence test | M3 |
| Does a headless/CI check exist at all? | `--headless --check-only`, verified working | M0 |


## 2026-12-13 — M0 movement port, P1–P4 (automated tier)

- **Setup:** Godot 4.4.1 headless, `unearthed/` at commit after M0-P4. `./run_tests.sh`
  (import → `--check-only` per file → GUT). Scene: greybox `scenes/test_arena.tscn`.
- **Observations:**
  - 30/30 tests pass, ~17 s: 21 unit on the pure integrator (fake probes, fixed `dt`),
    7 integration on the real scene (settle, run to `max_speed`, jump→land via the rig's
    log, cling in the real shaft with stamina release, pit damage×i-frames→death→respawn,
    one-way platform support from above, attack hits the dummy through its masks),
    2 harness.
  - Real-scene jump apex with held jump: **5.04 m** vs the table's 4.68 m (+7.6%) — the
    expected left-Riemann discretisation of `v²/2g` at 60 Hz; the unit test pins it to
    ±10%, so an impulse or gravity regression would fail, retuning cannot rot it.
  - Engine facts that changed the port (full text D-007): Godot's 2D contact safe margin
    measures **0.074 m** here (resting body's gap to the wall probe read), so the ported
    0.05 m probe reach is blind to the floor you stand on — probes run at 0.1 m. And
    `is_on_floor()` is a previous-tick flag: it reported the player grounded 3 m above the
    shaft floor after a teleport. Neither probe decision was guessable from docs alone.
  - Headless boot of the main scene: clean, zero errors; every script passes `--check-only`
    (it caught one 4.5-only API, `get_node_or_none`, before runtime).
- **Verdict:** keep; hand to the human for P5. The automated tier now guards the ported
  numbers, the state table and the scene wiring; it cannot speak to feel.
- **Follow-up:** P5 feel pass below; TASKS M0 unchecked boxes updated accordingly.

## Feel checklist for P5 (human pass — fill in when played)

Run/brake snappiness vs the Unity build · jump apex read at 32 px/m (is 3.3 body-heights
too floaty on screen?) · short-hop vs full-jump control · dash stop feel · blast-down
launch (expected real value ≈ 0.73 m extra + carry, integrator-exact, feel unjudged) ·
cling-in-a-shaft: does the 4 s bar panic or feel fair · wall-jump chain up the shaft ·
wall-blast escape · camera bias at 0.16 · one-way platform drop-through (down+jump? —
there is no drop-through verb yet, flag if wanted).

## P5 / M0-final — placeholder

Record final numbers here after the feel pass; these replace §1's ported values as the
project reference (MOVEMENT.md §4).

## 2026-12-13 — play-test 1 (first human pass over the arena) — changes made

- **Setup:** editor run, ported values, 32 px/m, greybox arena.
- **Observed, and what changed:**
  - Trail thicker than the player. Cause: `Line2D.width` is world units, and it was set to
    a pixel-era 3.0 (= 96 px at zoom). Now sized from the body: 10% of height.
  - The prediction line was noise next to the trail → arc prediction removed from the rig
    (`predict_arc` deleted too — the rig is trail + readout + log now).
  - Blast launched *down* when fired mid-jump while holding right. Root cause: the
    ported last-pressed-axis tracker (MOVEMENT.md §1 bug 3) froze aim on the earlier
    vertical press. Replaced by play-test call: aim = held input at fire time, fallback
    facing. Regression test pins the exact reported scenario
    (`test_blast_aims_against_held_input_not_earlier_presses`).
  - Player reads small: body 0.9×1.4 → **1.1×1.7 m** (spawn/feet math unchanged; the
    arena's contact-margin numbers are body-relative and still hold).
- **Follow-up:** re-run the P5 checklist on the new feel; note the blast change makes
  up-blast = blast-the-ceiling-adjacent-air, and down-blast while holding down still the
  high jump — the wall-multiplier rows of §1 are untouched.

## 2026-12-13 — play-test 2: "down-blast launches sideways" → input-map conflict, fixed

- **Repro:** headless, real key events through the real scene. Root cause was *not* the
  aim logic: the editor's Input Map UI had appended **W as a second `blast` key** (and E
  as a second `dash` key) — both kept `unicode:` values the editor writes. W is also
  `move_up`, so pressing blast-with-W while holding S cancelled the vertical (up+down =
  zero aim) and the facing fallback aimed the blast purely horizontally — left or right by
  facing, exactly as reported. The J binding always behaved correctly.
- **Fix:** removed the duplicate keys from `project.godot` (blast = J, dash = Shift,
  interact = E). Re-verified: airborne down-blast now launches up-and-back (diagonal aim
  gives both components); standing down-blast gains ~1.8 m of height in the arena.
  Added `test_no_two_actions_share_a_physical_key` — the suite presses actions and had no
  coverage of the binding layer; this now catches any future double-binding at the config
  level. 32/32 green, headless boot clean.
- **Note for rebinding later:** the editor UI appends an event to an action rather than
  replacing it. When remapping, delete the old binding first or the two fire together.

## 2026-12-13 — play-test 3: blast diagonal-aim + momentum theft → both rules replaced

- **User changes first:** movement rebinding to arrows only (W-as-blast no longer conflicts —
  fine as-is); the binding-conflict test now guards any reintroduction.
- **Observed:** (a) blast with two directions held went diagonal (aim was the combined held
  vector); (b) blast-down while running killed sideways speed, forcing a release-to-blast
  pattern that felt dead (the old rule wrote the whole velocity vector).
- **New rules (both play-test calls):** aim = **last movement key pressed among those held**,
  4-way, fallback facing — "down is down, however many keys are held"; and the blast
  **replaces only its launch axis** — a down-blast keeps horizontal velocity verbatim, a
  side-blast keeps vertical. Dash unchanged.
- **Verified:** 34/34 (`test_down_blast_keeps_horizontal_momentum` asserts the sprint survives
  a vertical blast byte-exact; `test_blast_aims_against_held_input_not_earlier_presses`
  asserts the jump's rise survives a horizontal blast exactly; scene-level
  `test_down_blast_while_running_launches_up_keeping_speed` runs the whole reported
  sequence with real action presses). Headless key-event trace: sprint→down→J launches
  (8.0, −26.0) — full sprint kept, straight up; pressing right *after* down aims right and
  launches left. check-only clean, boot clean.
- **Follow-up:** none open; P5 checklist stands.

## 2026-12-13 — play-test 4: "blast aim should be priority, and the upward launch feels random"

- **Setup:** editor run, real key events, arrows + J; `run_tests.sh` before and after.
- **Observed, and what changed:**
  - Aim = last key pressed made the launch depend on *typing order*: holding `down` for a
    floor-blast and re-tapping the run key mid-flight re-aimed the blast sideways, so the
    same move produced a 3.9 m launch or none at all. Replaced by a fixed priority over the
    keys held: **down > up > left > right** (`MOVE_ACTIONS` ordering). One key held still
    aims at it; no key held falls back to facing. Dash unchanged (`last_h`).
  - The *other* half of the inconsistent launch, found by measurement rather than by feel: a
    blast pressed while the dash window is still open (0.1 s = 6 ticks) fired, spent its
    0.4 s cooldown and gave **0.000 m** of rise, because `_handle_override`'s dash branch
    rewrites the whole velocity vector every tick. From 5 ticks after the dash it was the
    expected 3.87 m. So the launch depended on how the two verbs were timed against each
    other. Fix: starting an override now zeroes the other's timer, so the newer verb owns
    its own launch instead of being erased by the older one's remaining ticks.
  - Verified the *impulse itself* was never the problem: a down-blast writes exactly
    `vel.y = -blast_speed` (26.0) whatever the prior vertical velocity was, from hard fall to
    hard rise, and the ceiling clamp does not eat it. What varied was which rule got to
    write velocity after the launch.
- **Verified:** 36/36 green, headless boot clean. New: `test_blast_cancels_a_live_dash`
  (unit, pins the swallowed launch) and `test_repressed_run_key_does_not_steal_a_down_blast`
  (scene, drives the exact key order priority must get right). `test_no_two_actions_share_a_physical_key`
  now lists `dash`+`interact` as an intentional overlap (E is both, on purpose, and no code
  reads `interact` yet) instead of failing the suite for it.
- **Follow-up:** feel of the priority rule is the human call — specifically whether `up`
  beating `left/right` is right for side-blasts while descending a shaft.

## 2026-12-13 — play-test 5 (same session): frontal attack arc + pogo

- **Setup:** headless geometry probe of the swing polygon, plus `run_tests.sh` on the real
  scene; `attack_arc_degrees` 110, `attack_reach` 1.3, `attack_pogo_power` 26 (all first guesses).
- **Measured, before any feel judgement:**
  - The sector is exactly 110° wide, **symmetric about the aim** (−55.0°/+55.0°) and reaching
    exactly 1.30 m on all four aims (re-measured after the range raise: 1.70 m, same symmetry).
    The box it replaced was axis-aligned regardless of aim, so
    a down-swing reached sideways; that is why "attack the dummy from above" had no shape to it.
  - The bounce replaces the vertical axis outright (`vel.y = -26`) and touches nothing else;
    sideways speed after the bounce equals the tick's ordinary air drag, i.e. untouched.
  - The swing renders: frozen-world screenshot diff shows a 1645-px region 41 px wide at zoom
    32 = **1.28 m**, spanning ±33 px = ±1.03 m about the pivot — the measured 110° sector at
    1.3 m reach, drawn pointing along the aim. (Hitbox and VFX share one point list, so this
    also confirms the drawn shape is the shape that hits.)
  - Read `vel.y` without holding `jump` and a bounce reads as ~2 m/s after four frames: the
    short-hop penalty (`jump_end_early_gravity_modifier` ×3) eats a pogo the same way it eats a
    tapped jump. Deliberate for now — no pogo-specific gravity — but it is the first thing to
    measure if pogo chains feel dead.
- **Verdict:** keep the shape, retune the numbers on the feel pass.
- **Follow-up:** fold the sector + pogo under a weapon Resource (TASKS M2 "Basic Sword" now
  partly landed); decide whether a pogo should get its own gravity multiplier.

## 2026-12-13 — same session, follow-up tuning (no new mechanism)

- **Range up:** `attack_reach` 1.3 → **1.7 m**. Re-measured the spawned sector per aim: still
  exactly ±55.0° about the aim, farthest point 1.70 m on all four directions.
- **Target:** the arena now has **one** dummy, moved to x = -8 on the flat run-up (was at -1,
  hanging in the pit under the one-way platform, which is why it doubled as the pogo post).
  It is 1.2x2.6 m, feet on the floor, and the gap from spawn to its near face is 0.85 m — in
  range from a standing start. It is **indestructible**: a lethal hit refills it instead of
  hiding it, so combos and pogo chains can be drilled without a reset. The pogo test therefore
  asserts the `hit` signal rather than a health drop (health can now legitimately return to
  full mid-test), plus `test_the_dummy_survives_a_lethal_hit`.
- **Verified:** 41/41 green, including the user's new `attack` = R binding (no key clash).

## 2026-12-15 — play-test 3: backdrop reads flat, blast height varies → fixed + retunes

- **Reported:** background needs to parallax; backdrop indistinguishable from the platforms and
  walls; bioluminescent orbs pop in and out; camera wants closer, run wants faster; a down-blast
  after a jump climbs high early in the arc and much lower late in it.
- **Diagnosed from rendered frames (`tools/capture.gd`) and tick-level traces, not from feel:**
  - The only parallax layer (`spires`) was a ~4 m tile parked above the visible frame: the backdrop
    was one static world-space quad. Its luma (24, σ 5) sat under the walked stone's (31, σ 9) —
    the same material, at the same distance.
  - **Blast height:** the launch already overwrites `vel.y`, so leftover downward momentum could
    not be the cause — measured. The cause is `ended_jump_early`: a tapped jump arms the ×3
    short-hop penalty, the penalty stayed armed (and was re-armed each tick while rising), so the
    blast climbed it. Rise above the blast point: 4.34 m while jump was held, 2.47 m after release
    — exactly the "first half high, second half low" report. Fix: a vertical blast or pogo sets
    `vertical_launch`, which suppresses the penalty's re-arm for the ascent it owns. Rise is now
    **4.34 m at every press time** (0–0.4 s into a tapped jump, past the apex included). The
    user's suggested fix — cancel downward momentum — was already the behaviour; naming it here
    so the wrong theory is not retried.
- **Built:** `WorldVisuals.FarPlane` — far wall / hung ceiling silhouette / below-floor depth as
  three hand-painted quads, each sliding at its own share of the camera (the `Parallax2D` repeat
  lattice is phase-locked to an internal `screen_offset`, so tiling landed 585 m off-view). Far
  plane then dimmed again after the first pass read too bright. `DepthPlane` adds falloff plus a
  two-band contact halo per piece. Orbs now grow from a point to full and shrink back to one
  (`scale_amount_curve`, flat-tangent points) and fade on a `Gradient` alpha ramp, fast in / slow
  out. Zoom 32 → 48 (the next integer multiple of the
  knight's 1/16 sprite scale, so its pixels stay an exact 3x upscale), `max_speed` 8 → 10 (a look decision taken with the numbers, to be re-judged
  on the feel pass; MOVEMENT.md §1 updated to say so).
- **Measured after:** walked stone 30–40 luma (σ 7–15) · far wall 26 (σ 7) · depth below the floor
  line 11 — the floor line is now a 2.5:1 step, the ceiling reads as a roof. Two frames 18 m apart:
  geometry slides the full 576 px, the far wall 259 px — the parallax is real. Orbs render at
  several sizes and brightnesses in one frame (blobs from ~10 px to ~100 px, peak green 36–136),
  i.e. the curves catch particles mid-birth and mid-death.
- **Verified:** 43/43 (`test_down_blast_rises_the_same_whenever_it_is_pressed` is the regression),
  capture renders clean at all three framings.
