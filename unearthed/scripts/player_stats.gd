@tool
class_name PlayerStats
extends Resource
## Every movement tunable, ported from the cave_prototype live preset
## (`Assets/Stat_presets/Player Controller.asset`), not from the C# field defaults.
## Units: metres, m/s, m/s^2, seconds. The arena runs at 32 px = 1 m.
## Duplicate this .tres to keep a tuning snapshot (see MOVEMENT.md §2).

@export_group("Input")
## Snaps analog/stick input to ±1 so a gamepad cannot walk slowly.
@export var snap_input := true
@export_range(0.0, 0.99) var deadzone_h := 0.101
@export_range(0.0, 0.99) var deadzone_v := 0.183

@export_group("Locomotion")
@export var max_speed := 8.0
@export var acceleration := 120.0
@export var ground_deceleration := 150.0
## Full air braking, no air-acceleration penalty: deliberate, see MOVEMENT.md §8.5.
@export var air_deceleration := 150.0
## Constant downward press while grounded; keeps you on slopes. Positive because +y is
## down here; the Unity preset stores the same magnitude as -1.51.
@export var grounding_force := 1.51
## Probe lengths. The Unity preset used 0.05; these are 0.1 because Godot's 2D contact
## safe margin (measured 0.074 m here) keeps a resting body visibly clear of the surface it
## rests on, so a probe shorter than the margin cannot report the floor you are standing
## on. Effective reach is this value; keep it above the margin.
@export_range(0.0, 0.5) var grounder_distance := 0.1
@export_range(0.0, 0.5) var waller_distance := 0.1

@export_group("Jump")
@export var jump_power := 33.5
@export var jump_from_wall_power := 16.4
## Well below the jump impulse, so the descent is slow and readable.
@export var max_fall_speed := 19.02
@export var fall_acceleration := 119.8
@export var jump_end_early_gravity_modifier := 3.0
@export var coyote_time := 0.1
@export var jump_buffer := 0.1

@export_group("Dash")
@export var dash_speed := 28.0
@export var dash_duration := 0.1
@export var dash_cooldown := 0.4

@export_group("Blast")
@export var blast_speed := 26.0
@export var blast_duration := 0.05
@export var blast_cooldown := 0.4
## Blasting into the wall you are stuck to. Up/down while stuck gives 0 (MOVEMENT.md §1).
@export var blast_wall_multiplier := 1.3
## Where the blast VFX appears, measured from the body centre.
@export var blast_reach := 0.6

@export_group("Wall stick")
## Seconds of cling before you slide off; refills on landing. The prototype had
## unlimited cling — this is the change decided in MOVEMENT.md §8.3.
@export var wall_stamina := 4.0
@export var wall_slide_speed := 1.0

@export_group("Attack")
## No lunge (MOVEMENT.md §8.1): attack is the damage verb only until M2 owns it.
@export var attack_damage := 10
@export var attack_cooldown := 0.4
## Hitbox lifetime. The prototype's `duration`, kept as the VFX/hitbox window.
@export var attack_duration := 0.05
## Outer radius of the swing arc, measured from the body centre. (Was the offset of a box
## whose half-length added 0.6 m; 1.3 keeps the same effective range.)
@export var attack_reach := 1.3
## Total opening of the swing arc, centred on the aim. Under 180 keeps the sector convex,
## which is what lets one CollisionShape2D be the whole hitbox.
@export var attack_arc_degrees := 110.0
## Upward speed a landed downward swing hands back — the pogo (D-008). Replaces vertical
## velocity outright, so it is the blast's launch rule with a different verb; matched to
## `blast_speed` so the two vertical launches feel like one move.
@export var attack_pogo_power := 26.0
