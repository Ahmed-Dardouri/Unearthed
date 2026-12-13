extends Area2D
## Training dummy: stands still, takes hits, reports them. Layer 4 so the player's attack
## hitbox (mask `world_mask << 2`) finds it and the player's movement probes ignore it.
## An Area2D rather than a body: it is a target, not an obstacle.

signal hp_changed(hp: int, hp_max: int)
signal hit(damage: int, source: Node)

@export var max_health := 30

var _hp := 0

func _ready() -> void:
	collision_layer = 4
	collision_mask = 0
	monitoring = false
	_hp = max_health
	hp_changed.emit(_hp, max_health)

func take_damage(amount: int, source: Node = null) -> void:
	_hp = maxi(0, _hp - amount)
	hit.emit(amount, source)
	hp_changed.emit(_hp, max_health)
	modulate = Color(1.6, 0.6, 0.6)
	create_tween().tween_property(self, "modulate", Color(1, 1, 1), 0.15)
	if _hp <= 0:
		visible = false

func hp() -> int:
	return _hp

func _draw() -> void:
	draw_rect(Rect2(-0.45, -1.4, 0.9, 1.4), Color(0.55, 0.3, 0.3), true)
	draw_rect(Rect2(-0.45, -1.4, 0.9, 1.4), Color(0, 0, 0, 0.4), false, 0.04)
