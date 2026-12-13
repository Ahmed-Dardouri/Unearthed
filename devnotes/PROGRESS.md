# Progress

Newest at the top. One entry per working session: what changed, what it proved, what it cost.

---

## 2026-12-13 (latest 2) — Frontal attack arc, arena pogo target

**Added.** Attack is now a visible **sector** instead of an invisible axis-aligned box: one
point list (`_arc_points`) feeds both the `ConvexPolygonShape2D` hitbox and the drawn swing, so
what you see is what hits. Tunables: `attack_reach` 1.7 m outer radius (was an 0.7 m offset on a
box), new `attack_arc_degrees` 110. The arena keeps **one** target, a 1.2×2.6 m dummy standing
on the flat run-up at x = -8, so there is something to hit above and below the player and it is
in range from a standing start; it is **indestructible** (a lethal hit refills it) so a combo or
pogo chain can be drilled without a reset. `dummy.gd` now draws its own collision box, so a
resized dummy cannot draw a different target than the one you hit.

**Pogo works** (D-008): a downward swing landing on something below the player replaces the
vertical axis with `-attack_pogo_power` (26 m/s) and leaves sideways velocity untouched, so a
bounce carries the run. Refused while grounded; queued and applied inside `step()` because the
hit resolves during the physics flush; clears live dash/blast timers so nothing can swallow it.

**Verified:** `run_tests.sh` **40/40**. Sector measured geometrically per aim: 110° wide, exactly
symmetric about the aim, tip at 1.70 m — all four directions (the box it replaced could not do
down). New tests: 3 unit (bounce keeps sideways speed, beats a live dash/blast, no-op grounded)
+ 1 scene (fall onto the post, down-swing, measured bounce up with sideways speed intact).
`test_attack_hits_the_dummy_through_its_mask` still passes on the new shape.

**Cost:** ~90 lines, net of the deleted box path. **Not verified:** arc width and pogo strength
by feel (110°/26 m/s are first guesses), and the swing VFX on screen — the arena is the place to
look at it.

---

## 2026-12-13 (latest) — Blast aim by priority, and a swallowed launch

**Changed, at the play-test's request.** Blast/attack aim is no longer press-ordered: it reads a
fixed priority over the keys held, **down > up > left > right**, fallback facing (`MOVE_ACTIONS`
reordered in `player_controller.gd`; `_held_moves` and its tracking loop deleted). Input *map* is
untouched — `dash` is still Shift+E.

**Blast upward momentum investigated, not guessed.** The impulse is consistent: `vel.y =
-blast_speed` exactly, whatever the prior vertical velocity (probe across -19…+19 m/s). Two real
causes of inconsistent *launches*, both measured:
- Last-pressed aim let a re-tapped run key re-aim a live blast sideways (fix: the priority rule).
- A blast pressed inside a live dash window fired, spent its cooldown and rose **0.000 m** — the
  dash branch of `_handle_override` rewrote the whole vector for the dash's remaining 5 ticks;
  5+ ticks after the dash it rose the expected 3.87 m. Fix: `_try_dash`/`_try_blast` now zero the
  other verb's timer, so the newer override wins instead of being erased.

**Cost:** ~20 lines changed, 12 deleted (the tracker it replaces). **Verified:** `run_tests.sh`
36/36 green; two new tests (`test_blast_cancels_a_live_dash`,
`test_repressed_run_key_does_not_steal_a_down_blast`). Pre-existing suite failure from the E
double-binding now an explicit `INTENTIONAL_OVERLAPS` entry. Full write-up in `QA.md`.

**Not verified:** feel of the priority order (P5), and whether an attack aim that outranks a
wanted side-blast while clinging is the right call.

---

## 2026-12-13 — Workspace created, engine confirmed

**State of the project:** `unearthed/` is a fresh Godot 4.4 Forward Plus scaffold. `project.godot`,
`icon.svg`, `.editorconfig`, `.gitattributes`, generated `.godot/`. Zero scenes, zero scripts, zero
input actions, no folders beyond the root.

**Done:**
- `devnotes/` created outside the Godot project (D-002).
- Engine recorded as Godot 4.4 / GDScript; GDD `§8.1` corrected from Unity (D-001).
- GDD `§9.1` corrected: the listed movement/dash/blast prototypes are not in this project (D-003).
- Milestone plan written in `TASKS.md` (M0 player → M1 darkness → M2 dual-wield → M3 combos → M4
  settlement).

**No code yet**, so nothing to verify. First real work is M0.

**Risk carried into M0:** the GDD assumes a tuned controller already exists and that feel has been
evaluated (`§9.2`). Neither is true here. Expect the first feel pass to change every number, and do
not design combat on top of an unvalidated controller.

## 2026-12-13 (later) — Prototype located, movement port planned, feel research

**Found the prior work** at `~/Desktop/GameDev/unity_projects/cave_prototype` (Unity 6000.0.37f1).
Read `PlayerController.cs` (640 lines), `ScriptableStats.cs`, the live serialized preset,
`SmoothCamera2D.cs` and `PlayerAnimator.cs`. Recorded in `DECISIONS.md` D-004: port it, don't rewrite.

**Wrote `MOVEMENT.md`** — port plan, the live tunables, the derived jump arc (apex 3.3 player
heights; a full jump covers 4.5 u horizontally), the Unity↔Godot differences that change numbers,
phases P1–P5, the debug rig, and a researched upgrade queue. No code written; P1 is blocked on five
design questions in `MOVEMENT.md` §8.

**Non-obvious findings worth carrying forward:**
- The live preset overrides the C# defaults, and the two disagree hard (`MaxFallSpeed` 19.02 vs 40,
  `JumpPower` 33.5 vs 36, coyote 0.1 vs 0.15). A port from the code alone would have been wrong.
- The prototype's wall-stick + blast launch already *is* GDD §3.2.5's combo row, with a 1.3× bonus
  for blasting into the wall and 0× for up/down. Preserved rather than re-invented.
- Prototype physics ran at 50 Hz (`Fixed Timestep: 0.02`); Godot defaults to 60. Delta-scaled
  accelerations transfer; tick-counted grace windows do not.
- "Double Jump Particles" exists in the prefab with no code and no animator param behind it. No
  double jump exists, and the GDD names no air-recovery verb at all. That is the biggest hole the
  map will run into — see `MOVEMENT.md` §8.
- Bug carried forward as a port fix, not a mystery: blast VFX spawns from an unresolved direction
  when pressed standing still; and the attack lunge pushes *backwards* while a direction is held.

**Research** (Celeste, Hollow Knight, Dead Cells, Ori, Godot 4 camera/write-ups) landed in
`MOVEMENT.md` §7 with prior art, fit rationale, and cost per item. Checked against the 4.4.1 API
rather than assumed: `Engine.time_scale` is the only freeze knob (no `physics_ticks_frozen`),
`intersect_with_shape_2d` is the Godot 3 name (`intersect_shape` in 4.x), and 4.4's camera props are
`drag_*`/`position_smoothing_*`, not `drag_margin_*`/`smoothing_enabled`.

**Not verified:** the derived motion profile is arithmetic on ported constants, not measurement — it
gets checked against the prototype side-by-side in P1/P5. Nothing has run yet beyond the headless
parse/import checks from earlier today.

## 2026-12-13 (even later) — Dual-wield dropped; single-weapon combat rework

User decision: variety comes from **which weapon is held**, not from hand pairings. GDD reworked
end-to-end (§1.3, §1.1, §3.2.1–3.2.8, §3.3, §8.4, §9.3–9.4, §12.2, §12.4 + new §12.5 changelog):

- §3.2.2 single-weapon system; §3.2.3 the five-weapon roster (your spec, with the gloves named
  **Pulse Gauntlets** — alternatives listed); §3.2.4 weapon structure rules; §3.2.5 the old
  combo table reborn as mobility-layer interactions; §3.2.6/3.2.7 the ability layer, now explicitly
  blocked on "how do abilities get equipped" — the biggest new open question.
- §3.3 got per-weapon upgrade directions (upgrade, never replace).
- New open questions worth your eyes (§12.2): ranged weapon in roster or not (all five are melee);
  does a whiff advance a third-hit counter; gauntlet decay hard- or partial-reset; ability equipment.
- Caught and restored six roster entries my first pass dropped: grapple, crossbow, spear/launcher,
  arcane orb, ground rupture, blast — all now parked in §3.2.7 pending the ability-layer decision.

Devnotes synced: D-005 logged; TASKS M2/M3 rewritten (sword validates the data model, gauntlets
validate state; glaive/hammer must be data-only); QA questions replaced; MOVEMENT.md's combo-era
references retargeted. Dev start order unchanged: M0 movement port, then sword → gauntlets.

## 2026-12-13 (M0) — Movement port built: P1–P4 run in the arena, 29 tests green

**§8 answered as one form (D-006):** no attack lunge · no air-recovery verb in M0 · cling
costs stamina (4 s, refills on landing) · blast stays mobility-only · full air control kept.
The first line of TASKS M0 is gone; nothing past P1 is blocked anymore.

**Built** (`unearthed/scenes/`, `scripts/`, `resources/`, `test/`):
- `movement_core.gd` — the whole ported integrator as one pure-logic file: no nodes, no
  `Time`, caller passes `dt`. Step order kept verbatim from the Unity `FixedUpdate`, with two
  measured corrections: dash/blast trigger after the stick check (the 1.3× multiplier reads
  this tick's wall state), and the wall-slide assignment after gravity (it sat where gravity
  overwrote it — caught by reading, not by a test failure).
- `player_controller.gd` — node shell: input, probes, `move_and_slide`, hitbox Area2D,
  blast marker, damage/death/respawn (0.9 s), arc prediction through the same integrator.
- `player_stats.gd` + `player_stats_default.tres` — §1's live preset as one inspector-editable
  Resource; §1's bug list all handled at the port site (VFX-direction fix, timers not
  coroutines, lastMove rule written down, no double-jump ported).
- `test_arena.gd/.tscn` — greybox arena from one geometry list (colliders and visuals
  generated from it): run ground, ramp, one-way platform, low ceiling, pit + hazard,
  7 m shaft. `test_camera.gd` (SmoothDamp port with the velocity bias), `debug_overlay.gd`
  (trail, readout, arc prediction, transition log — F1 toggles), `dummy.gd`, `hazard.gd`.
- Input map: 10 named actions in `project.godot` (WASD/arrows, Space, Shift, J, K, E, F1).
  No key literals in scripts.

**Verified:** `run_tests.sh` = import + check-only + GUT → **29/29 pass** (21 unit on the pure
core: jump arc vs `v²/2g` to 10%, coyote/buffer edges, stick gate, wall-jump direction,
dash/blast cooldowns and multipliers, 50↔60 Hz invariance; 6 integration on the real scene:
settle, run, jump-land, cling in the real shaft + stamina release, pit death → respawn,
attack hits the dummy through its masks; 2 harness). Headless boot of the main scene: zero
errors. Measured apex 5.04 m vs table 4.68 m — inside the discretisation band, recorded below.

**Two port facts that changed the plan (D-007):** probe reach must beat Godot's 2D contact
safe margin (measured 0.074 m), so probes run at 0.1, not 0.05; and `is_on_floor()` is used
nowhere — its flag is last tick's contact, read "grounded" 3 m above the shaft floor after a
teleport. All four probes are shape queries; one function serves step and prediction.

**Not verified / open:** feel (P5 is the human pass — F5 in the editor is the next step);
blast-down launch and wall-blast only proven at integrator level, not yet scene-level;
scene-level dash untested (the real key, not the integrator);
`floor_snap_length` slopes and the camera feel un-judged by a human.
(One-way platforms: probe-side support shipped with a test — the ground probe also masks
layer 2, so standing on one grants verbs; landing *on* one from a jump is the human pass.)
