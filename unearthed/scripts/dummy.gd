extends Area2D
## Training dummy: stands still, takes hits, reports them. Layer 4 so the player's attack
## hitbox (mask `world_mask << 2`) finds it and the player's movement probes ignore it.
## An Area2D rather than a body: it is a target, not an obstacle.
##
## Indestructible: it refills the moment a hit would finish it, so a combo or a pogo chain can
## be drilled without the target vanishing mid-run. The flash is the feedback that matters.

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
	modulate = Color(1.6, 0.6, 0.6)
	create_tween().tween_property(self, "modulate", Color(1, 1, 1), 0.15)
	if _hp <= 0:
		_hp = max_health  # refilled, not killed: the bar refills rather than the target respawning
	hp_changed.emit(_hp, max_health)

func hp() -> int:
	return _hp

## Draws its own art into its own collision box, so a scene that resizes the dummy (the arena's
## pogo post is taller) cannot end up drawing a different target than the one you hit. The art is
## stretched to the box rather than placed beside it, which is what keeps that true.
func _draw() -> void:
	var shape := get_node_or_null("DummyShape") as CollisionShape2D
	var size := shape.shape.get_rect().size if shape != null else Vector2(0.9, 1.4)
	var offset: Vector2 = shape.position if shape != null else Vector2(0, -0.7)
	var box := Rect2(offset - size * 0.5, size)
	var region: Rect2i = AssetRegions.PROPS.dummy
	var at := AtlasTexture.new()
	at.atlas = load("res://assets/atlas/props.png")
	at.region = Rect2(region.position, region.size)
	draw_texture_rect_region(at, box, Rect2(at.region.position, region.size))
	draw_rect(box, Color(0, 0, 0, 0.25), false, 0.04)  # the box it really is, faintly
