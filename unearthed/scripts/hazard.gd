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

func _physics_process(delta: float) -> void:
	_cool = maxf(0.0, _cool - delta)
	if _cool > 0.0:
		return
	_cool = interval
	for target in get_overlapping_bodies() + get_overlapping_areas():
		if target.has_method("take_damage"):
			target.take_damage(damage, self)
