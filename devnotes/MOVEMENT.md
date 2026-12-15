# Movement port plan — Unity prototype → Godot 4.4

Status: **planned, not implemented.** Source of the port is the Unity prototype, not a rewrite.
Findings that change design (not just code) are listed in §7 and need a GDD answer before they land.

---

## 1. Source of the port

`~/Desktop/GameDev/unity_projects/cave_prototype` — Unity 6000.0.37f1, Tarodev 2D Controller base,
heavily extended. Two things worth knowing before porting: it is not a stock asset (blast, dash,
attack, wall-stick, movement-tracker and the particle set are all custom additions on top of the
Tarodev core), and its collision model is hand-written capsule casts, not engine character motion.
That makes the port mechanical, not interpretive.

### Files that matter

| Unity file | Lines | What it holds |
| --- | --- | --- |
| `_Scripts/PlayerController.cs` | 640 | All movement, collision, dash, blast, attack, wall-stick, jump |
| `_Scripts/ScriptableStats.cs` | 62 | Every tunable, as a `ScriptableObject` |
| `Assets/Stat_presets/Player Controller.asset` | — | **The live preset** (referenced by the player prefab) |
| `Assets/Stat_presets/New Scriptable Stats.asset` | — | Unused preset, stale values, do not port |
| `_Scripts/SmoothCamera2D.cs` | 25 | Velocity-biased camera follow |
| `_Scripts/PlayerAnimator.cs` | 142 | Animator params: `Grounded` (trigger), `Jump` (trigger), `IdleSpeed` (float, lerped 1→max by input strength) |

### The live numbers (from `Player Controller.asset`, not the C# defaults)

The C# field defaults and the serialized preset disagree, and the preset is what the prototype
actually ran with. These are the numbers to port.

| Parameter | Live value | Default in code | Notes |
| --- | --- | --- | --- |
| `MaxSpeed` | 8 u/s | 8 | Same. **Ported preset re-tuned to 10** (play-test 2026-12-15: the port read slow at a closer camera) |
| `Acceleration` | 120 | 120 | Same |
| `GroundDeceleration` | 150 | 150 | Stops in 53 ms — snappy |
| `AirDeceleration` | 150 | 150 | Full air braking, no drift |
| `JumpPower` | 33.5 | 36 | Instant impulse |
| `JumpFromWallPower` | 16.4 | 10 | Wall jump push-off |
| `MaxFallSpeed` | 19.02 | 40 | Well below jump impulse → slow, readable descent |
| `FallAcceleration` | 119.8 | 110 | |
| `JumpEndEarlyGravityModifier` | 3 | 3 | Variable height by gravity ×3 on release |
| `CoyoteTime` | 0.1 s | 0.15 | |
| `JumpBuffer` | 0.1 s | 0.2 | |
| `GroundingForce` | −1.51 | −1.5 | Constant ground press, for slopes |
| `GrounderDistance` / `WallerDistance` | 0.05 u | 0.05 | Probe lengths. **Ported at 0.1**
in Godot: the 2D contact safe margin (measured 0.074 m) parks a resting body clear of the
floor, so a 0.05 m probe cannot see the surface you stand on. D-007, `QA.md` 2026-12-13 |
| Dead zones H / V | 0.101 / 0.183 | 0.1 / 0.3 | Gamepad; input snapped to ±1 |

Sub-100 ms windows are counted in ticks below, since the two engines tick at different rates (§3).

### Motion profile these numbers produce

Derived, not measured — arithmetic on the values above.

| Quantity | Value |
| --- | --- |
| Jump apex height | 4.68 u = **3.3× player height** (very high, Ori-like) |
| Time to apex / total airtime | 0.28 s / ≈0.56 s |
| Horizontal distance of a full jump | 5.6 u at the ported preset's 10 u/s (4.5 u at the prototype's 8) |
| Dash travel (28 u/s × 0.1 s) | 2.8 u = 2 player heights, cooldown 0.4 s |
| Blast impulse travel (26 u/s × 0.05 s) | 1.3 u, cooldown 0.4 s |

### Mechanics in the prototype that the GDD doesn't mention yet

- **Wall stick + blast launch.** Blasting *into* the wall you are clinging to launches you away from
  it at **1.3×**; blasting up or down while stuck gives **0×**, so the only escape from a cling is
  horizontal. This *is* GDD §3.2.5's "Wall Stick + Blast" row — it already works, in a form. Preserve
  it exactly rather than re-invent it.
- Wall stick holds you at a fixed −1 u/s slide and **disables gravity entirely**: unlimited cling, no
  stamina, and it only engages while descending or stationary (`v.y ≤ 0`), never while rising.
- Blast and dash both **refill on wall-stick, not just on ground**. Wall is a reset surface.
- Attack lunge is `direction = lastMove * −1`, i.e. it pushes you **backwards** when a direction is
  held, and forward only when no direction is held. Likely a sign error, but it may be intentional
  recoil. Port decision needed (§8).

### Bugs to fix during the port, not after

1. `CheckBlastTask` spawns the VFX from `lastMove.normalized()` *before* the zero-direction fallback,
   so a blast pressed while standing still spawns a mis-rotated effect. Resolve direction first.
2. Coroutines (`StopBlast`, `StopDash`, `StopAttack`) hold cooldowns. They are not cancellable and
   they outlive the state that started them. Port to plain timers in `_physics_process`.
3. `lastMove` is overwritten by whichever axis was pressed last, so holding up+right makes every
   4-directional action vertical. Dash reads a separate `lastHorizontalMove` and is unaffected.
   Ported as an explicit rule, then replaced three times by play-tests on 2026-12-13 (it survived
   about an hour): (a) a stale vertical press hijacked a later blast downward; (b) aiming at the
   *combined* held vector turned every blast into a diagonal and zeroed sideways momentum, so
   blasting down mid-run meant stopping first; (c) *last key pressed* still let a re-tapped run
   key steal a launched blast sideways, which read as the blast losing its upward kick. The live
   rule: a fixed **priority over the keys held — down, then up, then left, then right** aims the
   blast (4-way, never a diagonal; fallback facing), and a blast replaces velocity only along its
   launch axis, so perpendicular momentum survives. The ordering lives in `MOVE_ACTIONS`
   (`player_controller.gd`), so retuning priority is a reordering of that dictionary. Dash still
   reads last-horizontal, exactly as the prototype's dash did.
4. `Double Jump Particles` exists in the prefab but there is **no double jump in the code**. The VFX
   is aspirational. Do not port the particle as if the mechanic exists.

---

## 2. Architecture for the port

One script, one data resource, no framework. The prototype's structure is already right: a single
controller, an external parameter block, and one function per verb.

```
unearthed/
  scenes/
    test_arena.tscn          # flat ground, one shaft, one pit, a slope, a ceiling
    player.tscn
  scripts/
    player_controller.gd     # everything, sections matching the Unity file
    player_stats.gd          # @tool Resource — the ported ScriptableStats
    debug_overlay.gd         # trail + state log + arc prediction
    test_camera.gd           # velocity-biased follow
  assets/
```

Three deliberate departures from the Unity code:

- **`PlayerStats` as a `Resource` with `@export`**, same role as `ScriptableStats`: tunable in the
  inspector, multiple presets as `.tres` files, no code recompile. This is the direct equivalent of
  the thing that made the prototype pleasant to tune, so it is the one piece of structure worth
  keeping. The unused second preset is the precedent — presets are how tuning history gets kept.
- **Sub-states as a state enum**, not the Unity bool soup. The prototype tracks dash, blast, attack
  and wall-stick as four independent structs with `isDashing`/`canDash`/`cooldownPassed` each, which
  is why gravity suppression is a separate `ApplyGravityCheck()` that ORs four conditions together.
  A small enum plus one `gravity_locked: bool` and one `override_velocity: Vector2` makes the same
  thing total. Order of operations is preserved verbatim (`collisions → jump → horizontal →
  vertical → gravity → move`) because the prototype's comment `// do not change order` is load-
  bearing: horizontal is written before gravity so a jump impulse survives the tick it is set.

```mermaid
stateDiagram-v2
  Grounded --> Air: walk off edge
  Air --> Grounded: land
  Air --> Coyote: coyote_timer armed
  Coyote --> Air: coyote_timer expired
  Coyote --> Grounded: land
  Grounded --> Dash: dash, 0.1s, gravity off
  Air --> Dash
  Dash --> Air: duration end, keep velocity
  note right of Dash: Dash and Blast are velocity-override timers, not enum states (§3, implemented form)
  Air --> Stuck: wall probe + v.y <= 0
  Stuck --> Air: input away / jump
  Stuck --> Dash: dash refilled by wall
  Stuck --> Grounded: land
```

- **No asset-store plugin, no addon.** Engine built-ins only: `CharacterBody2D`, `test_move`,
  `cast_motion`, `Line2D`, `Camera2D`, `CPUParticles2D`. The prototype already hand-rolled its
  character motion, so a movement plugin would replace exactly the part we are porting.

## 3. Two engine differences that change the numbers

**Fixed timestep.** The prototype runs physics at 50 Hz (`Fixed Timestep: 0.02` in
`TimeManager.asset`); Godot's default is 60 Hz. Accelerations are per-second² and delta-scaled, so
they transfer untouched. Anything the prototype counted in *ticks* does not: a 3-tick grace is 60 ms
there and 50 ms here. Every window in the port is written in seconds, and the port keeps Godot's
60 Hz default rather than matching 50 — the re-tune is a handful of feel tests, and 60 Hz is where
input latency is lower.

**Grounded detection.** The prototype probes the ground itself, every tick, with a capsule cast 0.05 u
down, so it knows it is grounded *before* moving and can grant a jump the same tick.
`CharacterBody2D.is_on_floor()` is only valid *after* `move_and_slide()` and only reports the
collision that just happened, which is one tick late and cannot distinguish a wall on the left from a
wall on the right. Both of those break specific things: the same-tick jump, and the left/right
distinction the wall-stick state and wall-jump direction depend on.

So the port keeps the prototype's own approach: explicit probes in all four directions, which are
the direct equivalent of the `CapsuleCast` calls, plus `move_and_slide()` for the actual motion and
`floor_snap_length` for slope/edge sticking. This is the one place where a naive Godot rewrite (drop
the casts, trust `is_on_floor`) would quietly change the feel and then be re-tuned for a week to
recover what the prototype already had.

**What was actually built (implemented 2026-12-13, D-007).** Probes are `intersect_shape` overlap
queries of the player's own box, offset per direction — not `test_move()`, because the arc predictor
must be able to query a hypothetical position, which only the shape-query API allows. Both plan
details below turned out wrong against 4.4.1 and are replaced by measurement:

- probe lengths are **0.1 m, not 0.05**: Godot's 2D contact safe margin (measured 0.074 m) parks a
  resting body clear of the floor, so the ported reach cannot see the surface you stand on;
- **no `is_on_floor()` at all**, not even as a secondary read: its flag describes the previous
  tick's `move_and_slide`, so after a teleport or wall launch it reports a contact that is gone
  (it read the player grounded 3 m above the shaft floor).

One probe function serves the live step and the prediction, so the drawn arc cannot disagree
with the step. The state machine ended up smaller than the diagram above: dash and blast are
timers that override velocity, not states; coyote and buffer are timers too, as in the
prototype. `State` is three values (`AIR / GROUNDED / STUCK`), and `gravity_locked()` is one
predicate instead of the OR-chain. The verb order from `FixedUpdate` is kept verbatim, with two
measured corrections — dash/blast triggers moved after the stick check (the 1.3× multiplier needs
this tick's wall state), and the wall-slide assignment moved after gravity (it sat where gravity
overwrote it).

## 4. Phases

Each phase runs in the editor; each ends with a `QA.md` entry. Nothing here is a rewrite of the
prototype — except where §1 flags a bug.

**P1 — Locomotion.** `PlayerStats` with the table in §1 as defaults; run, accelerate, brake, gravity,
terminal velocity, `move_and_slide`, ground probe, coyote, jump buffer, jump-cut via gravity ×3,
ceiling clamp, one-way platforms (`floor_max_angle`, `platform_on_leave` for moving platforms).
*Done when:* jump height and run speed match §1's profile by eye against the prototype running
side-by-side, and every value in §1 is editable in the inspector without touching code.

**P2 — Wall stick.** Left/right probes, `v.y ≤ 0` gate, fixed slide velocity, gravity lock, wall-jump
impulse 16.4 u. *Done when:* cling is infinite, wall jumps go the correct direction from either side,
and releasing into a wall does not stick you to it.

**P3 — Dash + blast.** Directional 8-way from the movement tracker, gravity lock, 0.4 s cooldowns,
timers instead of coroutines, wall-stick refill, blast-downward, and the 1.3×/0× wall-stick blast
multiplier. *Done when:* the GDD §3.2.5 traversal rows (blast-down high jump, wall-stick blast long
dash) work with the same cooldowns as the prototype.

**P4 — Debug rig.** §5. This is what makes P1–P3 tunable instead of guessable.

**P5 — Feel pass.** Record final numbers as `M0-final` in `QA.md`, replacing the ported values as the
reference. These become the project's canonical numbers.

## 5. Test rig

The prototype's trail is a `TrailRenderer` (1.0 s, 0.1 u min vertex spacing) plus 7 particle systems
(dash, dash ring, jump, land, launch, move, double jump). Port the diagnostic value, not the particles.

- **Trail** — a `Line2D` fed by a fixed-length ring buffer of past positions. Toggleable. It answers
  the one question tuning needs: *what path did I actually take*, which is the reason the prototype
  had one.
- **State readout** — text overlay: grounded / coyote remaining / buffer remaining / current state /
  velocity vector / how long since the last wall-stick. Windows under 100 ms are invisible without it.
- **Arc prediction** — draw the next jump's trajectory by running the same integrator forward, and
  mark the landing point. Makes a jump-height change readable before you press anything.
- **Transition log** — one line per state change and per consumed window, so a mistimed input can be
  read back as text rather than watched for.

## 6. Camera

Port `SmoothCamera2D` rather than using `Camera2D.position_smoothing`: the prototype's feel comes from
a specific formula — target + constant 2 u vertical offset + `v.y * 0.16` bias, smoothed with
`SmoothDamp(0.2)` — and velocity-biasing is why a jump feels like it moves the world instead of the
camera. Godot's built-in smoothing is a speed, not a curve, and cannot express that bias.

- Camera lives in the level, not as a child of the player, so freeing the player on death does not
  take the view with it.
- `process_callback = CAMERA2D_PROCESS_PHYSICS`, so the camera and the player share a clock. On a
  high-Hz display, mismatched clocks are what makes smoothing shimmer.
- One writer for `offset`: look-ahead, shake and any later effect each own a variable that is summed
  into `offset` in one place. Two systems writing `offset` directly is the standard source of camera
  bugs — shake silently dies while running, and the camera stops crooked.
- Look-ahead is a good fit for this game specifically (§7): it shows what the helmet light has not
  reached yet.

## 7. Candidate mechanics from the research

Prior art, why it fits Unearthed, and cost. Sorted by value-per-hour against the prototype we are
already porting. **None of these are in P1–P5** unless marked; they are a queue with reasons.

### Already in hand

| Mechanic | Status |
| --- | --- |
| Coyote time, jump buffer, variable height | In the port (P1). Values in §1 |
| Wall stick + blast launch (1.3×) | In the port (P2, P3) — already the GDD's mobility row |
| Dash/blast refill on wall | In the port (P3) |

### High value, low cost — candidates for the pass right after P5

| Mechanic | Prior art | Why it fits | Cost |
| --- | --- | --- | --- |
| **Ceiling-clipped jump keeps coyote** (`HEAD_BUMP_STEPS`) | Hollow Knight: 3 ticks of ceiling contact suppress the ledge buffer, deliberately | In a cave game you clip ceilings constantly. Without the guard, a clipped ceiling hands you a free second jump; with a naive version it takes the jump *and* the coyote away and feels broken | 1 counter |
| **Corner correction** (4 px nudge up, and on dashes) | Celeste: 4 px up-correction on a rising corner hit, and dash corner correction pops you onto the ledge | This prototype's jump arc is 3.3 player heights in tight caves — corner bonks will be the most common unfair-feeling failure. `cast_motion` gives the collision fraction for free | ~30 lines, needs the probes from §3 |
| **Landing coyote / landing buffer** (60–100 ms) | Hollow Knight: `LANDING_BUFFER_STEPS = 5` (100 ms) | Kills "pressed jump on the frame I landed and got nothing", which the 0.1 s buffer only partly covers because it is measured from the press, not from landing | 1 timer |
| **Apex half-gravity** while jump is held | Celeste: gravity halves within ±40 px/s of the apex | Buys hang time exactly where the player is choosing where to land. In a dark game, hang time is reading time. Cheapest big feel win in the list | 1 branch |
| **Sustained-lift variable jump** (0.2 s of held lift) | Celeste: holding jump sustains lift for 12 ticks; the sustained part is worth about as much height as the impulse itself | The prototype only has the gravity-×3 penalty for *releasing* early, so height is decided entirely by the impulse. A lift window makes short hops cheap without shrinking the max jump | ~10 lines |
| **Camera look-ahead** | Platformer standard | See §6; here it doubles as the helmet light's extension | ~15 lines |

### Fits the game's identity, needs a design decision first

| Mechanic | Prior art | Why it fits | Blocked on |
| --- | --- | --- | --- |
| **Down-strike pogo** | Hollow Knight: down-slash bounce also refills dash and double jump, and the whole vertical language of the game is built on it | The blast is already an impulse with a 0.4 s cooldown that refills on ground and wall. Refill-on-enemy makes the blast an *attack*, and GDD §3.2.5 now lists the bounce explicitly | Design: blast is currently mobility-only in the GDD (§3.2.7); giving it a damage role needs that reversed |
| **Momentum preservation above the run cap** | Celeste: dash exits at 160 px/s against a 90 px/s run cap, and above-cap speed decays 35% slower in the air than on the ground, which is what makes chains possible | Currently a blast ends by falling back into normal acceleration, so every blast erases your speed. Preserving over-cap speed is what makes a tether-blast launch (§3.2.5) feel like one motion instead of two | Design only, if the answer is yes it is ~10 lines |
| **Double jump** | Hollow Knight's Monarch Wings, Ori's Soul Flip: a second, air-only gate that is also a map key | The prototype has the VFX and no code. It is the single most likely mobility gate the map will need, and cheap to retrofit in P1 while the jump path is being written — expensive after | Design: the GDD never names an air-recovery verb, though three of its candidates could grow into one — the grapple (§3.2.7), the shadow orb teleport, or the wall-stick boots (§3.3). Pick which one is the air gate; it is also the ability the first big shaft will be gated behind |
| **Cling stamina** | Celeste: 110 points, 45.45/s climbing, 10/s holding, free descending, no on-screen meter, sweat sprite as the tell | The prototype's cling is infinite and gravity-free, which makes walls into floors and quietly deletes tension from every shaft. A budget turns climbing into a decision, and a dense-cell "wall that burns" becomes a level mechanic for free | Design: does the abyss punish resting on a wall? |
| **Mantle / ledge grab** | Dead Cells' wall *run* rather than wall jump — generous timing, and waiting before the second input is faster than rushing it | Right answer for a game where the camera is close and the light is narrow, because it forgives the misjudged jump rather than killing it. The prototype has none — no ledge pop at all | Design: is mantling earned or free |
| **Fast fall / dive** | Dead Cells: the fall-drop turns a descent into an action, lands with a thunk that also damages | Reads well underground, and the landing attack doubles as the GDD's ground-rupture verb (§3.2.3) | Design: same verb as ground rupture or separate |
| **Dash-cancel-everything** | Dead Cells: everything cancels into everything, no animation lockout; Hollow Knight: dash interrupts jump | The prototype is nearly there already (dash, blast and attack all interrupt each other's gravity), so this is mostly about giving the *attack* a cancel window, which the 0.4 s cooldown currently blocks | P3 measurement: how bad does the 0.4 s lockout actually feel |

### Feedback layers, for the combat milestone (not movement)

Hollow Knight fires nine layers off one nail hit: buffer, animation event, hit resolution, 52 ms
white flash, 110 ms hit-stop with asymmetric ramps (10 ms in, 100 ms out — lands hard, resumes soft),
knockback, camera cue, audio, economy. Six of the nine are a coroutine or a shader property. The two
that matter most, the flash and the freeze, together cost under a sixth of a second. Note the
implementation trap: a freeze that targets time-scale 0 exactly stalls the coroutine that restores
it, and `Engine.time_scale` is the only freeze knob in 4.4 (`physics_ticks_frozen` does not exist) —
so freeze must be paired with a timer created with `ignore_time_scale = true`.

Also: **shake is a named vocabulary**, not a parameter (Small/Med/Big/Huge crossed with
impulse-Shake vs sustained-Rumble, plus per-system cues for heal and hard landing). Naming cues rather
than passing amplitudes is what keeps shake consistent across a whole game. Worth copying before there
is enough shake to need it. And **independent X/Y camera damping** (Hollow Knight damps vertical far
harder than horizontal, which is why pogo chains don't cause nausea) — a direct extension of §6's
follow, and a good idea for a game with heavy vertical motion.

Accessibility, which GDD §10.3 asks for and which is nearly free if done early: the GDD's
darkness-plus-audio design leans on exactly the two channels accessibility options exist for.
Screen-shake toggle, flash reduction, and a trail/ghost option that survives past the debug rig.

### Deliberately not now

| Skipped | Reason |
| --- | --- |
| Animation-driven feel (squash/stretch, anticipation, animation-event hitboxes) | Needs art. Blocking P1 on it means tuning feel against a placeholder |
| ik2/rrs-style modular movement plugins, any movement addon | Would replace exactly the hand-written motion we are porting |
| Celeste-class momentum tech (hyperdash, overshoot, super bumpers) | These emerge from an *exceptional* forgiveness layer plus speed. Adding tech before the forgiveness layer above means it feels broken, not deep |
| Stamina as a UI meter | Celeste runs it with no meter at all, told by a sprite. A meter is a design decision about tension, not an implementation detail |
| Moving-platform momentum storage | Celeste stores platform momentum for a few frames after the platform stops. Needs moving platforms, which the test arena can have but the map does not yet |
| Parallax, ambient particles, audio-of-movement | Presentation, not feel. And GDD §7 wants region-specific audio identities, so wiring sound per-verb now means rewiring it per-region later |

## 8. Needs an answer before P3 — ANSWERED 2026-12-13, see D-006

Verdicts: (1) **no lunge** — the attack is the damage verb only until M2; the sign
question resolves by deletion. (2) **no air-recovery verb** in M0; the air gate arrives
with the ability layer and slots into `_handle_jump`'s gate as one added term.
(3) **cling costs stamina** (`wall_stamina`, 4 s, refills on landing). (4) blast stays
**mobility-only**; pogo is an M2+ call — landed early on the **attack** instead, so the pogo is a
swing property (D-008) and the blast is still untouched by it. (5) prototype's **full air control preserved**
on purpose. All five are live in `scripts/movement_core.gd`.

1. Attack lunge direction: currently *opposite* the held direction. Sign error or intentional recoil?
2. Which ability is the air-recovery verb: double jump, a second dash, the grapple, or the shadow orb?
   The blast already refills on ground and wall, so it is a partial answer, but it cannot be the only
   one — a player out of blast cooldown over a pit has no out. This decides P1's jump code shape, and
   retrofitting it later costs more than deciding it now.
3. Is unlimited wall cling intended? It removes every cost from vertical traversal.
4. Blast as combat verb, movement verb, or both. GDD §3.2.5 treats it as mobility and §3.2.7 lists it
   as an ability with no damage role; a pogo needs it to damage or stagger.
5. Should `MaxSpeed` differ from `AirDeceleration`-era air control at all? The prototype has full air
   braking and no air acceleration penalty, which is unusual and may be why it feels tight rather
   than floaty. Worth preserving on purpose rather than by accident.
