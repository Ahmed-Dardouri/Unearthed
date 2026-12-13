# Testing strategy

Constraint that shapes everything: **feel cannot be automated.** Unit/integration tests prove
*mechanics* (did the state machine transition, did stacks decay at 4.0 s, did the third hit fire).
Only a human on the pad knows if the ramp *feels* rewarding. So the pyramid here is deliberately
small, and the human play-test is a formal step in every milestone, not a vibe at the end.

## Layers

| Layer | Tool | Scope | Runs | Cost |
| --- | --- | --- | --- | --- |
| Static | `godot --headless --check-only --script` | Types, parse errors per file | Every edit batch | ~1 s |
| Import | `godot --headless --import` | Broken assets/scenes, addon integrity | After any scene/asset change | ~3 s |
| Unit | GUT, `test/unit/` | Pure logic classes with no engine state: cooldown/stack timers, hit counters, damage math, combo state, grid/map queries, save-data round-trips | `run_tests.sh`, every session | seconds |
| Integration | GUT + `load_scene()` | Real nodes, real physics frames: player in a test scene, drive inputs, assert transitions ("spawn Player at ledge, simulate walk-off + jump at 0.12 s → must leave ground with vy>0"); weapon kits vs a dummy: cooldowns, stack decay, third-hit trigger, damage ledger | same command | seconds–minutes |
| Smoke / regression | Headless script that boots `Main`, runs N seconds with a scripted input tape, asserts no errors, health/damage ledger sane, then exits | Whole-game wiring: autoloads, scene flow, signals | Nightly / before merges | ~30 s |
| Screenshot | Offscreen render → PNG on fixed frames (per-state player pose, weapon frames, lighting modes) | Silent visual regressions — reviewed by me, diffed after asset swaps | With asset integration | seconds |
| Feel | Human play-test (you), against a written checklist | Everything the machine can't see | End of every milestone | your minutes |

## Layout

    unearthed/
      test/
        unit/            test_*.gd          # GUT, no scene
        integration/     test_player_*.gd   # load_scene(), input simulation
        fixtures/        arena_greybox.tscn  # deterministic mini-scenes, not the real map
        input_tape.gd                        # scripted inputs for smoke runs
      run_tests.sh                           # the whole automated stack, exit code = verdict

## Rules that keep this honest

- **Test logic, not scenes-of-code.** If a check needs a frame, a physics tick and a screenshot, it
  is an integration test or it is the human's job. We will not maintain 300 brittle frame-exact
  assertions on a prototype whose numbers change weekly.
- **Only deterministic physics.** Fixed timestep on (already the port's plan), no RNG in fixtures
  (seeded if unavoidable), test scenes separate from the real arena so level edits never break
  tests.
- **Numbers live in `PlayerStats`/`WeaponData` resources**; tests assert *behaviour around* the
  values ("stacks gone after decay_time + ε") not specific tuned values, so tuning never breaks
  tests and tests never freeze tuning.
- **The input tape doubles as a demo recorder.** The same tape that drives the smoke test can
  replay in the editor for you to watch. When a feel bug is reported ("jump feels dead after
  wall-blast"), I reproduce with the tape, fix, and that tape becomes a regression test.
- **Every bug fix lands with its failing test first.** The test is the bug's invoice.
- GUT config: `-gexit` so headless exits non-zero on failure; `run_tests.sh` runs static → import →
  GUT and prints one verdict line. CI later is just this script.

## What "unit tests are a must" means concretely for the next milestones

- **M0 movement:** jump-arc integrator (pure function: state in → state out, assert apex height
  matches the ported table), coyote/buffer window edges (0.099 s passes, 0.151 s fails), wall-stick
  state table, blast cooldown/refill matrix, tick-rate invariance (same result at 50 and 60 Hz —
  this directly guards the Unity→Godot port).
- **M2 weapons:** the stack machine (ramp curve, cap, decay-on-idle, decay-on-damage, whiff
  policy), third-hit counter including the open design questions (whiff advances? switch resets?),
  vampiric cost/absorb ledger incl. death-prevention floor, damage calc against a dummy.
- **Integration tier (M0+):** player scene driven through the golden path — run, jump, dash, blast,
  wall-stick, kill dummy, die — asserting state transitions and no leaked errors, not pixels.
- **M1 darkness is explicitly human-tested** (readability/tension are the questions), with
  screenshot pairs as supporting evidence.

## What we do NOT test yet

Frame-data feel (human), lighting aesthetics (human), shader looks (screenshot eyeball), audio
mixing (human), anything about the not-yet-designed ability layer. Adding a test layer ahead of
the feature it guards is how prototype test suites rot.

## Harness state — installed and verified on 2026-12-13

- **GUT 9.4.0** in `unearthed/addons/gut/`, enabled in `project.godot`.
  **Version trap:** GUT tracks Godot majors — 9.4.x = Godot 4.3–4.4, 9.5 = 4.5, 9.6 = 4.6.
  9.6.1 was installed first and failed on 4.4.1 (`error_tracker.gd` extends `Logger`, a class
  that only exists in newer Godot). Revisit GUT's version table **before any Godot engine
  upgrade** — it's the one addon whose version is pinned by the engine.
- `./run_tests.sh` (in `unearthed/`) = import check + GUT over `res://test` with subdirs; single
  verdict, exit code as the gate. Override the binary with `GODOT=/path`.
- Proven today: passing suite exits 0 (1.1 s); an intentionally failing assert exits 1. Harness
  tests live in `test/unit/test_harness.gd`.
- One-time manual step already done via text edit: enabling the addon. If the editor complains
  about the plugin on first open, say so — the `enabled` line can instead be ticked once in
  Project Settings → Plugins.
