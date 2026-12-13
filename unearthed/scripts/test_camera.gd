extends Camera2D
## Port of `SmoothCamera2D.cs`: constant vertical offset + a velocity bias, eased by
## Unity's SmoothDamp. The bias is why a jump feels like the world moves instead of the
## camera chasing you, and it is the reason for not using `position_smoothing_speed`
## (MOVEMENT.md §6). Lives in the level, not under the player, so death does not take the
## view with it; `process_callback` is physics so both share one clock (set in the scene).

@export var target: NodePath = "^Player"
## Metres the camera sits above the player (Godot Y is down, so up is negative).
@export var height_offset := -2.0
## How much vertical velocity biases the aim. Positive bias = look further along the jump.
@export var velocity_bias := 0.16
@export var damp_time := 0.2

var _target: Node2D
var _body: CharacterBody2D
var _velocity := Vector2.ZERO

func _ready() -> void:
	_target = get_node_or_null(target)
	if _target:
		_body = _target as CharacterBody2D

func _physics_process(delta: float) -> void:
	if _target == null:
		return
	var destination := _target.global_position + Vector2(0.0, height_offset)
	if _body:
		destination += Vector2(0.0, _body.velocity.y * velocity_bias)
	global_position = _smooth_damp(global_position, destination, delta)
	offset = Vector2.ZERO  # one writer for offset; shake/look-ahead sum here later

## Unity's SmoothDamp, per axis. `damp_time` is the time constant, not a speed.
func _smooth_damp(current: Vector2, target_pos: Vector2, dt: float) -> Vector2:
	if damp_time <= 0.0 or dt <= 0.0:
		return target_pos
	var omega := 2.0 / damp_time
	var x := omega * dt
	var e := 1.0 / (1.0 + x + 0.485 * x * x + 0.45 * x * x * x + 0.175 * x * x * x * x)
	var change := current - target_pos
	var temp := (_velocity + omega * change) * dt
	_velocity = (_velocity - omega * temp) * e
	return target_pos + (change + temp) * e
