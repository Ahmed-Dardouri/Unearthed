extends Area2D
## Bottom-of-pit hazard, so the damage/hurt/death/respawn loop is testable before combat
## exists (TASKS M0: "damage + hurt/die feedback"). Damages on an interval rather than once
## per overlap: a hazard you can stand in unharmed after the first touch reads as broken,
## and an interval is also what makes the death path reachable without leaving and
## re-entering. The player's own i-frames still cap the incoming rate.

@export var damage := 1
@export var interval := 0.5
@export var label := "hazard"

var _cool := 0.0

func _ready() -> void:
	# Mask 1 = the player's layer; the hazard reports hits and collides with nothing else.
	collision_layer = 8
	collision_mask = 1

## Spikes in a cracked socket, stretched across the hazard's own collision shape: the art is what
## you fell into, and the box is still the thing that decides whether you did.
func _draw() -> void:
	var shape := get_node_or_null("HazardShape") as CollisionShape2D
	if shape == null:
		return
	var box := Rect2(shape.position - shape.shape.get_rect().size * 0.5, shape.shape.get_rect().size)
	var region: Rect2i = AssetRegions.PROPS.spikes
	var at := AtlasTexture.new()
	at.atlas = load("res://assets/atlas/props.png")
	at.region = Rect2(region.position, region.size)
	var cols := int(maxf(1.0, roundf(box.size.x * 32.0 / region.size.x)))
	for i in cols:  # repeats across the pit floor rather than one stretched sheet of spikes
		var col := Rect2(box.position.x + box.size.x * i / cols, box.position.y,
			box.size.x / cols, box.size.y)
		draw_texture_rect_region(at, col, Rect2(at.region.position, region.size))


func _physics_process(delta: float) -> void:
	_cool = maxf(0.0, _cool - delta)
	if _cool > 0.0:
		return
	_cool = interval
	for target in get_overlapping_bodies() + get_overlapping_areas():
		if target.has_method("take_damage"):
			target.take_damage(damage, self)
