# Implementation strategy

Answers: how do we build this when the human is code-only, art and music must be bought/free
(no AI), and the agent writes the code. Newest decisions at the top of each section.

## The one-line answer

Build a **greybox vertical slice first** (already planned: M0 movement → M1 darkness → M2 weapon
layer → M3 passives → M4 settlement), and buy the art **once, late, in one small commission** —
because a dark game lit by the player's helmet is the cheapest art direction in 2D: darkness hides
everything the helmet light doesn't touch, and the game's own design (bioluminescence, fog of war)
makes simple assets read as atmosphere.

## Why late art is safe here, not a gamble

- The GDD's identity is carried by **light, silhouette, and sound**, not tile detail (§6: contrast
  of darkness vs bioluminescence; §7: per-region audio identity). All three scale down gracefully.
- Godot 2D lighting gives the look for free-ish: dark ambient + `PointLight2D`/`OccluderPolygon2D`
  + normal-mapped tiles + `CanvasModulate`. A 16×16 free pack with normal maps beats one painterly
  pack without lighting, in *this* game.
- Placeholder tiles are the actual test surface for M1: comparing cone-vs-sphere lighting only
  needs one wall/floor material set, which M1 produces anyway.
- Risk this creates (stated honestly): a greybox never looks as good as its demo potential, so
  motivation-wise, pull the art commission **forward as soon as the slice is fun** (end of M3),
  not at the end.

## Art strategy — three priced options

| Option | What | Cost / effort | When |
| --- | --- | --- | --- |
| **A. Free packs + rebranding** (start here anyway) | itch.io free/CC0 cave tilesets: Foozle "Cave & Desert" (CC0), GrafxKid "Cave Tileset" (CC0, 16×16), Open Pixel Project OPP2017 cave (CC0, 32×32), plus the prototype's own Cave Rocks set — **verify its license before shipping**, it was free, not necessarily commercial-clear. Re-color per biome with shaders/palette swap, add glow sprites + particles on top. | $0, ~0.5 day to wire up | Now, for M0–M3 |
| **B. One small commission** (recommended at slice-complete) | One artist, one order: (1) player character 8-direction run/jump/attack/dash set, (2) one full biome tileset + props matching the chosen look, (3) the sword/gauntlets VFX sheet, (4) the settlement's ancient tree as the one hero prop. Sources: itch.io For Hire board, /r/PixelArtJobs, X. Scope is small on purpose — one biome is a metroidvania slice, not the game. | Roughly $300–800 for that scope at junior–mid pixel artists; more for senior | After M3, before content production |
| **C. Buy a premium pack** (fallback if B stalls) | A $15–40 polished cave/dungeon pack (dozens on itch). Zero consistency risk, zero scheduling risk, but it defines the look *for* you and mixing two packs looks wrong. | $15–40, immediate | Anytime |

Re-coloring rule for biomes: keep one tileset, change `CanvasModulate` + tint shader + glow layer
per region (green-blue fungi forest, amber crystal cavern, pale ice/lichen deep zones). This is
where the "regions feel distinct" budget goes instead of into more tiles.

What the player must do personally for art: nothing except pick. Workflow = I shortlist 3 options
with screenshots, you choose, I integrate.

## Music and sound — buy/library, never compose

- **SFX**: Freesound (CC0 filters), Kenney audio packs (CC0), or one $5–10 fantasy/creature pack.
  A dark game needs few sounds, repeated constantly: drips, distant rumbles, footsteps on two
  materials, weapon hits (3 per weapon feel), UI ticks. That's under 60 files.
- **Music**: start with one ambient exploration track + one combat layer + one settlement track.
  Kevin MacLeod (incompetech, CC-BY credit) and itch music packs cover this for $0–20. Dynamic
  layering (§7.2) is an AudioStreamPlayer crossfade in code — that part is my job, not the asset's.
- **Acoustics for free**: one `Reverb` bus FX with two presets (tight tunnel / big cavern) is a
  third of the "caverns sound different" goal, set once.

## Practical steps, in order

Steps 0–3 are already the milestone plan; the asset track runs beside them.

| # | Step | Who | Depends on |
| --- | --- | --- | --- |
| 0 | Answer MOVEMENT.md §8 (five design questions) | You | — |
| 1 | **M0** movement port, greybox arena, debug rig | Me code, you feel-test | Step 0 |
| 2 | **M1** darkness rig: cone/sphere/biolum/sonar on placeholder walls | Me | Free pack (A) for one material set |
| 3 | **M2** weapon layer: sword → gauntlets, dummy target with HP | Me, you tune | M0 |
| 4 | **M3** glaive + hammer as pure data; hit-stop/shake vocabulary | Me | M2 |
| 5 | **Slice decision point**: is it fun with nothing but feel + light? | You | M1–M3 |
| 6 | **Commission order placed** (option B): shortlist by me → pick by you | You pay | Step 5 yes |
| 7 | **M4** settlement slice: rest point, 2 NPCs, 1 quest, detector readout | Me | M2 |
| 8 | **Real assets land**: swap greybox → pack/commission art, real audio, reverb buses | Me integrate | Step 6 delivery |
| 9 | First real map: one region, ~15 rooms, fog-of-war map, save system | Me; layout from you | Step 8 |
| 10 | Enemies (3 archetypes first), then bosses, then content loop | Me | Step 9 |

Anti-goals (things that look like next steps but are traps at this stage):
inventory UI, dialogue framework beyond one-line text, more than 2 lighting modes before M1
concludes, more than 2 weapons before M2's model check, save/autosave before M4.

## Working split

- **Me**: all GDScript, scenes, shaders, particles, audio wiring, CI via headless `--check-only`,
  asset integration, docs in this folder.
- **You**: play-test every milestone and describe the *feel* in words (that's the tuning input no
  test can replace), answer design questions, pick the three asset choices (look / music / one
  commission yes-or-no), and eventually design room layouts on graph paper or a text list —
  metroidvania layout is design, not art.
- Session loop I can work in: I ship a runnable step → you run it in the editor (F5) and report
  what feels wrong in plain words → I tune. Every step lands runnable; nothing waits for a batch.

## Asset workflow — the coordination loop

Principle: **code never waits for assets.** Every system runs on placeholders first (rectangles for
the player, generated flat tiles, silent named sound slots — all code-produced, no AI involved).
An asset is a *swap-in*, and the interface between you, the artist, and me is a written **manifest**
that I generate when a feature wants real art or audio.

The loop:

1. **You: "build X."** ("start M0", "add the sword", "make the hammer"). I build it greybox:
   runnable, testable, deliberately ugly. No asset question ever blocks this step.
2. **A feature needs a real asset** → I write it into `devnotes/ASSETS/<area>.md`: exact file name
   and folder, pixel size or grid, frame counts + fps, pivot point, format (PNG/OGG), license
   requirement, and a timing reference taken from the running game ("slash: 24 fps, 0.35 s total =
   3 anticipation / 2 active / 3 recovery; active frames are where the hitbox is live"). You forward
   only the entries you decide to buy or commission.
3. **You source it**: buy the itch pack, or hand the manifest section to the artist with reference
   screenshots, or pick from a 3-option shortlist I prepared. Deliverables go in `../art_drops/`
   (repo root, outside `unearthed/`) exactly as received — originals untouched.
4. **You: "drop landed."** I integrate: move files to their manifest paths, wire sheet slicing and
   audio banks, run headless import checks, and log anything that deviates from the manifest as a
   data adjustment (slice map, fps, retiming) — deviations are routine, never a redesign. Licenses
   go into an `ASSET_LICENSES.md` ledger as they enter, so credit screens and commercial checks are
   never archaeology later.
5. **You: F5.** The swap must change how the game *looks*, never how it *feels*. If it feels
   different, report it like a feel bug ("sword hit reads late now") and I retime the data.

What code assumes per asset type — this is the whole contract:

| Type | Interface | If the delivered asset deviates |
| --- | --- | --- |
| Tiles | Fixed grid `assets/tiles/<biome>.png`, autotile rules in data, optional `<biome>_normal.png` for lighting | Re-slice the sheet; autotile mapping is data |
| Character / boss | Grid sheet per named state: `idle`, `run`, `jump_rise/fall/fall`, `land`, `attack_<name>`… at declared fps, feet-center pivot | Frame counts read from manifest; animations retime, the state machine never changes |
| Attack hitboxes | Code-owned: polygons keyed to animation tracks, never drawn by the artist | Nothing — art follows the coded timing |
| VFX | `assets/vfx/<name>.png`; additive material, loop-vs-one-shot declared in manifest | Particle params are already tunable numbers |
| SFX | Name-based bank: code emits `play_sfx("sword_hit")`, the bank plays a random file matching `assets/audio/sfx/sword_hit*.ogg` with pitch/volume variance | Missing file = console warning, game runs; extra variants are picked up automatically |
| Music | Named loops with declared bar length; combat intensity = layered stems of the same track | Crossfade wiring is per-name, unchanged |

Boss example, because animations-per-attack is the scariest case: the boss code is a phase
machine where each attack is (name, wind-up, active, recover, damage, movement). The greybox
version plays colored flashboxes at exactly those times, and *that run is the animation brief* —
the manifest exports the real numbers ("claw: 0.4 s telegraph, 0.15 s active, 0.6 s recovery;
telegraph must be readable at 3× distance because this game is dark"). The artist animates to the
machine, hitboxes stay in code, and if the artist delivers 6 active frames instead of 4, I adjust
one number. Same pattern for terrain: layout comes from you as a sketch or text list, I tile it
greybox, and the biome swap later is a path change.

What your prompts look like, concretely: **"start M0"** (→ code + greybox, zero assets needed);
**"what do I need to buy for M1?"** (→ a shopping list, not a spec); **"artist sent the player
sheet, it's in art_drops"** (→ integration + a one-line report of any spec deviations); **"the
gauntlet ramp feels unrewarding"** (→ a tuning pass, no assets involved at all). You never write
specs — you route files and report feelings.

## Cost summary (realistic, all-in until "first real region")

| Item | Cost |
| --- | --- |
| Godot, libraries, engine | $0 |
| Greybox + M0–M4 art (free packs, verified licenses) | $0 |
| One artist commission (char + 1 biome + VFX) | ~$300–800 |
| Audio pack + one music track purchase | $0–30 |
| **Total** | **~$300–830**, everything else is time |
