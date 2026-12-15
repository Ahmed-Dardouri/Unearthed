extends CharacterBody2D
## The cave crawler: the arena's one enemy. Walks a patrol, rests at each end (breathing, antennae
## moving), turns around, walks back. Killable by the player's swing, and it bites on contact.
##
## Layer 4 rather than 1, for the reason the dummy already has: the player's movement probes query
## the world layer only, so a body in the room must not read as a wall to cling to. Layer 4 is what
## the attack hitbox (`world_mask << 2`) looks for, so it is still hittable, and `collision_mask`
## keeps it standing on real geometry and blocked by the player.
class_name EnemyCrawler

signal died

const CELL := 128.0
const ANIMS := {&"rest": [0, 8, 6.0, true], &"walk": [8, 8, 12.0, true],
	&"death": [16, 6, 12.0, false]}

@export var patrol := Vector2(-30.0, -22.0)   ## x range it walks back and forth across
@export var speed := 2.2
@export var rest_time := 1.1                  ## idle at each end of the run before turning
@export var contact_damage := 1
@export var max_health := 20

var _hp := 0
var _dir := 1.0
var _rest := 0.0
var _dying := false
var _hurt := 0.0
var _sprite: AnimatedSprite2D


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1
	_hp = max_health
	var atlas := AtlasTexture.new()
	atlas.atlas = load("res://assets/atlas/crawler.png")
	var sf := SpriteFrames.new()
	for anim: StringName in ANIMS:
		var spec: Array = ANIMS[anim]
		if not sf.has_animation(anim):
			sf.add_animation(anim)
		sf.set_animation_speed(anim, spec[2])
		sf.set_animation_loop(anim, spec[3])
		for i in int(spec[1]):
			var cell := AtlasTexture.new()
			cell.atlas = atlas.atlas
			var n := int(spec[0]) + i
			cell.region = Rect2(n % 8 * CELL, n / 8 * CELL, CELL, CELL)
			sf.add_frame(anim, cell)
	_sprite = AnimatedSprite2D.new()
	_sprite.name = "Visuals"  # so a debug overlay or a test can find it by path
	_sprite.sprite_frames = sf
	# Same contract as the player's atlas: feet on the cell bottom, body on the centre line. The
	# cell is 4 m across at the arena's px-per-metre rate, so half a cell of lift puts the feet on
	# the body's own origin.
	_sprite.scale = Vector2.ONE / 32.0
	_sprite.offset = Vector2(0, -CELL * 0.5)
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_sprite)
	_sprite.play(&"rest")
	position.x = clampf(position.x, patrol.x, patrol.y)
	_dir = 1.0 if position.x < (patrol.x + patrol.y) * 0.5 else -1.0
	add_to_group("enemies")


func _physics_process(delta: float) -> void:
	if _dying:
		return
	_hurt = maxf(0.0, _hurt - delta)
	_sprite.modulate = Color(1.7, 0.8, 0.8) if _hurt > 0.0 else Color(1, 1, 1)
	if _rest > 0.0:
		_rest -= delta
		velocity.x = move_toward(velocity.x, 0.0, 30.0 * delta)
		if _rest <= 0.0:
			_dir = -_dir
	elif velocity.x * _dir < speed:
		velocity.x = move_toward(velocity.x, _dir * speed, 24.0 * delta)
		if is_on_floor():  # the walk cycle only owns the feet when the feet are on stone
			if _sprite.animation != &"walk" or not _sprite.is_playing():
				_sprite.play(&"walk")
	velocity.y += 60.0 * delta
	velocity.y = minf(velocity.y, 24.0)
	_sprite.flip_h = _dir < 0.0
	var next_x := global_position.x + velocity.x * delta
	if next_x > patrol.y and _dir > 0.0 or next_x < patrol.x and _dir < 0.0:
		velocity.x = 0.0
		_rest = rest_time
		_sprite.play(&"rest")
		# Pinned to the bound, not merely stopped at it: gravity is still integrated below, and a
		# body left a centimetre outside its run re-enters this branch every tick — re-arming the
		# rest forever, so `_dir` never flips and the slope underneath slides it off the level.
		position.x = clampf(global_position.x, patrol.x, patrol.y)
	move_and_slide()
	for i in get_slide_collision_count():
		var other := get_slide_collision(i).get_collider()
		if other is PlayerController:
			other.take_damage(contact_damage, self)  # its own i-frames cap the rate


func take_damage(amount: int, _source: Node = null) -> void:
	if _dying:
		return
	_hp -= amount
	_hurt = 0.12
	# Knockback, so a landed swing is felt rather than just counted. The swing's own direction is
	# not passed in, so it reads off the attacker: whoever hit us gets shoved away from them.
	var away := signf(global_position.x - _source.global_position.x) if _source else _dir
	velocity.x = (1.0 if away == 0.0 else away) * 4.0
	if _hp <= 0:
		die()


func die() -> void:
	_dying = true
	set_physics_process(false)
	velocity = Vector2.ZERO
	collision_layer = 0
	_sprite.stop()
	_sprite.play(&"death")
	died.emit()
	# The death sheet is 6 frames at 12 fps; free the body just after it lands.
	get_tree().create_timer(0.6).timeout.connect(queue_free)
