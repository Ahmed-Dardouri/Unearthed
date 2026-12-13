extends CharacterBody2D
## Node shell around MovementCore — the port of `PlayerController.cs` (MOVEMENT.md).
## Owns what the pure core cannot touch: input, collision probes, move_and_slide, the
## attack hitbox, blast VFX, and damage/death/respawn.
##
## Decisions baked in (MOVEMENT.md §8, answered 2026-12-13): no attack lunge, no
## air-recovery verb, cling costs stamina, blast is mobility-only, full air control kept.

class_name PlayerController

signal jumped
signal landed(impact_speed: float)
signal left_ground
signal stuck_started
signal stuck_ended
signal dash_started
signal blast_started(direction: Vector2, multiplier: float)
signal attacked(direction: Vector2)
signal pogoed
signal hp_changed(hp: int, hp_max: int)
signal died
signal restored

@export var stats: PlayerStats
@export var max_health := 3
@export var i_frames := 0.5
## The layer the arena's solid geometry lives on; probes query only these two.
@export_flags_2d_physics var world_mask := 1
## One-way platforms (the arena puts them here). The ground probe sees them so standing on
## one grants grounded verbs; wall and ceiling probes do not, so the platform's 0.25 m lip
## cannot read as a wall while you pass through it rising.
@export_flags_2d_physics var one_way_mask := 2

@onready var _shape: CollisionShape2D = $Collision

const Frame := MovementCore.Frame
const Probes := MovementCore.Probes
const State := MovementCore.State

## Movement actions, listed in blast/attack **aim priority**: down, then up, then left, then
## right. Godot dictionaries iterate in insertion order, so the aim rule below reads this
## order directly. Dash ignores it and reads `last_h`, as the prototype's dash did.
const MOVE_ACTIONS := {
	&"move_down": Vector2(0, 1),
	&"move_up": Vector2(0, -1),
	&"move_left": Vector2(-1, 0),
	&"move_right": Vector2(1, 0),
}

var _core := MovementCore.new()
var _hp := 0
var _attack_cd := 0.0
var _iframe := 0.0
var _hurt_tween: Tween
var _spawn := Vector2.ZERO
var _respawning := false
var _query: PhysicsShapeQueryParameters2D

func _ready() -> void:
	assert(stats != null, "player.tscn needs a PlayerStats resource assigned")
	_spawn = global_position
	_core.facing = 1.0
	_core.stamina = stats.wall_stamina
	_hp = max_health
	add_to_group("player")
	_query = PhysicsShapeQueryParameters2D.new()
	_query.shape = _shape.shape
	_query.collision_mask = world_mask
	_query.exclude = [get_rid()]  # queries exclude bodies/areas, not shapes
	_query.collide_with_bodies = true
	_query.collide_with_areas = false
	hp_changed.emit(_hp, max_health)

func _physics_process(delta: float) -> void:
	_attack_cd = maxf(0.0, _attack_cd - delta)
	_iframe = maxf(0.0, _iframe - delta)

	var input := _gather_input()
	_core.step(input, _probe_at(global_position), stats, delta)
	for event in _core.events:
		_on_event(event)

	velocity = _core.vel
	move_and_slide()

## Greybox body: a box on the collision shape, plus an eye on the facing side so the
## direction of the last input is readable while play-testing. `modulate` tints it for
## hurt feedback, which is why the colour is written here rather than in the scene.
func _draw() -> void:
	var half := _shape.shape.get_rect().size * 0.5
	var box := Rect2(_shape.position - half, half * 2.0)
	draw_rect(box, Color(0.85, 0.85, 0.9), true)
	draw_rect(box, Color(0, 0, 0, 0.5), false, 0.04)
	var eye := Vector2(_core.facing * 0.22, _shape.position.y - 0.25)
	draw_circle(eye, 0.09, Color(0.1, 0.1, 0.12))

func _on_event(event: String) -> void:
	match event:
		"landed":
			landed.emit(absf(_core.vel.y))
		"left_ground":
			left_ground.emit()
		"jumped":
			jumped.emit()
		"stuck":
			stuck_started.emit()
		"unstuck":
			stuck_ended.emit()
		"dash":
			dash_started.emit()
		"pogo":
			pogoed.emit()
		"blast":
			blast_started.emit(_core.blast_dir, _core.blast_mult)
			_spawn_blast_marker()

# ------------------------------------------------------------------ input

func _gather_input() -> RefCounted:
	var raw := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var move := raw
	if stats.snap_input:
		move.x = 0.0 if absf(raw.x) < stats.deadzone_h else signf(raw.x)
		move.y = 0.0 if absf(raw.y) < stats.deadzone_v else signf(raw.y)

	var i := Frame.new()
	i.move = move
	i.jump_down = Input.is_action_just_pressed("jump")
	i.jump_held = Input.is_action_pressed("jump")
	i.dash_down = Input.is_action_just_pressed("dash")
	i.blast_down = Input.is_action_just_pressed("blast")
	i.aim = _update_aim()
	if move.x != 0.0:
		_core.last_h = signf(move.x)
		_core.facing = signf(move.x)

	if Input.is_action_just_pressed("attack"):
		_try_attack(i.aim)
	return i

## Blast/attack aim, 4-way by fixed priority rather than press order: one key held aims at
## it, several aim at whichever ranks first in `MOVE_ACTIONS` — down beats up beats left
## beats right. Never a diagonal, so a down-blast goes straight up however many other
## directions are held. Play-test 2026-12-13 rejected the two earlier rules (the prototype's
## last-pressed-*axis* tracker, then last-pressed key): re-tapping the run key mid-flight
## stole the launch sideways, which read as the blast losing its upward momentum.
func _update_aim() -> Vector2:
	for action: StringName in MOVE_ACTIONS:
		if Input.is_action_pressed(action):
			return MOVE_ACTIONS[action]
	return Vector2.ZERO  # the core falls back to facing

# ------------------------------------------------------------------ probes

## Overlap queries against the body's own shape, offset per direction: the direct
## equivalent of the prototype's CapsuleCasts.
##
## Deliberately no `is_on_floor()` here, even though MOVEMENT.md §3 mentions keeping it as
## a secondary read: its flag describes the *previous* tick's move_and_slide, so after a
## teleport, a respawn or a wall launch it reports a contact that no longer exists, and it
## read the player as grounded 3 m above the shaft floor. The probe lengths on PlayerStats
## are what make the probe alone reliable (measured against the engine's contact margin).
func _probe_at(at: Vector2) -> RefCounted:
	var p := Probes.new()
	var centre := at + _shape.position
	var space := get_world_2d().direct_space_state
	var d := stats.grounder_distance
	var w := stats.waller_distance
	_query.collision_mask = world_mask | one_way_mask
	_query.transform = Transform2D(0.0, centre + Vector2(0.0, d))
	p.ground = not space.intersect_shape(_query, 1).is_empty()
	_query.collision_mask = world_mask
	_query.transform = Transform2D(0.0, centre - Vector2(0.0, d))
	p.ceiling = not space.intersect_shape(_query, 1).is_empty()
	_query.transform = Transform2D(0.0, centre - Vector2(w, 0.0))
	p.left_wall = not space.intersect_shape(_query, 1).is_empty()
	_query.transform = Transform2D(0.0, centre + Vector2(w, 0.0))
	p.right_wall = not space.intersect_shape(_query, 1).is_empty()
	return p

# ------------------------------------------------------------------ attack

func _try_attack(held_aim: Vector2) -> void:
	if _attack_cd > 0.0:
		return
	_attack_cd = stats.attack_cooldown
	var dir := held_aim if held_aim != Vector2.ZERO else Vector2(_core.facing, 0.0)
	_spawn_hitbox(dir)
	attacked.emit(dir)

## The swing: one convex sector centred on the aim, whose `CollisionPolygon2D` fan is both the
## hitbox and the polygon drawn for the VFX, so the two cannot disagree about what was swung.
## (The old hitbox was an axis-aligned box offset along the aim, so a down-swing actually
## reached sideways, and its drawn box was never drawn at all.) Parented to the player and
## pivoting on the body centre, which is also the VFX pivot. `attack_arc_degrees` under 180
## keeps the fan convex, which is what a single 2D collision shape requires.
func _spawn_hitbox(dir: Vector2) -> void:
	var pivot := Vector2(0.0, _shape.position.y)
	var arc := _arc_points()
	var area := Area2D.new()
	var shape := CollisionShape2D.new()
	var poly := ConvexPolygonShape2D.new()
	poly.points = arc
	shape.shape = poly
	area.add_child(shape)
	area.collision_layer = 0
	area.collision_mask = world_mask << 2  # the targets' layer; movement probes ignore areas
	area.monitorable = false
	area.position = pivot
	area.rotation = dir.angle()
	add_child(area)
	var hit: Array[Node] = []
	var on_hit := func(target: Node) -> void:
		# area_entered for targets like the dummy, body_entered for enemies that are bodies.
		if target in hit or not target.has_method("take_damage"):
			return
		hit.append(target)
		target.take_damage(stats.attack_damage, self)
		# The pogo: a downward swing that connects on something *below* the player earns the
		# bounce. Queued rather than applied here — the hit lands during the physics flush,
		# after this tick's integrator step, so a velocity written now would be a tick stale.
		if dir.y > 0.0 and target.global_position.y > global_position.y:
			_core.pogo_power = stats.attack_pogo_power
	area.area_entered.connect(on_hit)
	area.body_entered.connect(on_hit)
	get_tree().create_timer(stats.attack_duration).timeout.connect(area.queue_free)

	# The drawn swing outlives the hitbox so a 3-tick window reads as a swing, not a flicker.
	var visual := Polygon2D.new()
	visual.polygon = arc
	visual.color = Color(0.95, 0.97, 1.0, 0.85)
	visual.z_index = 40
	visual.position = pivot
	visual.rotation = dir.angle()
	add_child(visual)
	var tween := create_tween()
	tween.tween_property(visual, "modulate:a", 0.0, 0.15)
	tween.tween_callback(visual.queue_free)

## The swing sector in local space, centred on +x (each swing is rotated onto the aim): the
## pivot, then one point per slice of the arc at `attack_reach`. A pie slice is convex, which is
## what lets one `ConvexPolygonShape2D` be the whole hitbox.
func _arc_points() -> PackedVector2Array:
	var span := deg_to_rad(stats.attack_arc_degrees)
	var points := PackedVector2Array([Vector2.ZERO])
	for i in 9:
		points.append(Vector2(stats.attack_reach, 0.0).rotated(-span * 0.5 + span * (float(i) / 8.0)))
	return points

func _spawn_blast_marker() -> void:
	var marker := Polygon2D.new()
	var r := 0.16
	marker.polygon = PackedVector2Array([-r, -r, r, -r, r, r, -r, r])
	marker.color = Color(1.0, 0.55, 0.15, 0.9)
	marker.z_index = 40
	marker.position = position + Vector2(0.0, _shape.position.y) + _core.blast_dir * stats.blast_reach
	get_parent().add_child(marker)
	get_tree().create_timer(0.12).timeout.connect(marker.queue_free)

# ------------------------------------------------------------------ damage / death

func take_damage(amount: int, _source: Node = null) -> void:
	if _iframe > 0.0 or _respawning or _hp <= 0:
		return
	_hp -= amount
	_iframe = i_frames
	hp_changed.emit(_hp, max_health)
	if _hp <= 0:
		_die()
		return
	if _hurt_tween:
		_hurt_tween.kill()
	_hurt_tween = create_tween()
	modulate = Color(1.0, 0.35, 0.35)
	_hurt_tween.tween_property(self, "modulate", Color(1.0, 1.0, 1.0), i_frames)

func _die() -> void:
	died.emit()
	_respawning = true
	visible = false
	set_physics_process(false)
	get_tree().create_timer(0.9).timeout.connect(_respawn)

func _respawn() -> void:
	global_position = _spawn
	velocity = Vector2.ZERO
	_core = MovementCore.new()
	_core.state = State.GROUNDED
	_core.stamina = stats.wall_stamina
	_hp = max_health
	_iframe = i_frames
	_respawning = false
	modulate = Color(1.0, 1.0, 1.0)
	visible = true
	set_physics_process(true)
	restored.emit()
	hp_changed.emit(_hp, max_health)

# ------------------------------------------------------------------ debug rig support

func core() -> MovementCore:
	return _core

## Body box in metres — the debug rig sizes itself against the player with this.
func body_size() -> Vector2:
	return _shape.shape.get_rect().size

## Snapshot for the overlay, so it never reaches into internals.
func readout() -> Dictionary:
	return {
		"state": ["air", "ground", "stick"][_core.state],
		"vel": _core.vel,
		"coyote": _core.coyote,
		"buffer": _core.buffer,
		"stamina": _core.stamina,
		"dash_ready": _core.dash_ready and _core.dash_cd <= 0.0,
		"blast_ready": _core.blast_ready and _core.blast_cd <= 0.0,
		"since_stick": _core.time_since_stuck,
		"aim": _core.aim,
		"hp": _hp,
		"hp_max": max_health,
	}
