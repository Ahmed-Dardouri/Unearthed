# Unearthed — dev workspace

Working notes for the Godot project in `../unearthed/`. Not part of the build; nothing here is
`res://`-visible.

## Authority

| Source | Owns |
| --- | --- |
| `../Updated_Game_Design_Document.md` | Design intent, lore, mechanics, open questions. **Canonical.** |
| this folder | Status, decisions, task breakdown, test reports, implementation detail |
| `../unearthed/` | Code and assets — the only thing that actually ships |

When code and the GDD disagree, the GDD wins unless a decision is logged in `DECISIONS.md`.
When this folder and the GDD disagree about *status* (what exists, what works), the code wins.

## Files

- `DECISIONS.md` — append-only log. Why an engine/architecture/roster choice was made.
- `TASKS.md` — milestone checklist, the thing to read at the start of a session.
- `MOVEMENT.md` — one deep plan per subsystem, named for the subsystem. Currently only movement:
  port plan, tunables, researched upgrades. More files here as later milestones get planned.
- `IMPLEMENTATION.md` — how the game gets built with a code-only human: art/music strategy (no AI),
  step order, working split, costs.
- `PROGRESS.md` — dated log of what was built and what it proved.
- `QA.md` — test and prototype reports: what was measured, the number, the verdict.

## Conventions

- One line per item. Reference GDD sections (`§3.2.2`) instead of restating design prose.
- Every prototype gets a `QA.md` entry when it ends, even a negative one. Negative results are the
  point of prototyping.
- Design questions get answered in the GDD, not here. Here they go in `TASKS.md` under
  **Blocked on design** so the GDD's `§12.2` list stays the single queue.
- New ideas: lore/mechanic ideas go to the GDD (`§11` or `§12.2`); implementation ideas that are not
  scheduled go to `TASKS.md` Backlog. No separate ideas file, so nothing waits there unread.
- Dates are absolute (`2026-12-13`).

## Checking code without the editor

Binary: `~/Desktop/GameDev/Godot_v4.4.1-stable_linux.x86_64` (4.4.1-stable, not on `PATH`). This is
the editor that opened the project (`unearthed/.godot/` exists), and `~/.local/share/godot/
app_userdata/Unearthed/` confirms it has been run. `~/Downloads/godot-git-plugin-v3.2.1/` is an
uninstalled git plugin for it — not enabled in `project.godot`, so no GDExtensions to load.

    G=~/Desktop/GameDev/Godot_v4.4.1-stable_linux.x86_64
    cd unearthed
    $G --headless --path . --import                 # regenerate imports, catch broken assets
    $G --headless --path . --check-only --script res://path/to/file.gd   # type/parse check, exit 1 on error

Verified 2026-12-13: both run clean; a deliberate type error fails with exit 1. This is the only
automated check available until a test scene exists — feel still needs the editor.

## Engine

Godot 4.4, Forward Plus, `../unearthed/project.godot`. The GDD still says Unity in `§8.1`; corrected
there, see `DECISIONS.md` D-001.
