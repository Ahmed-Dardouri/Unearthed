extends Node2D
## The player's lamp: a warm point light at chest height. Here to prove the painted geometry reads
## under a moving light source, not to settle the lighting design — the cone-vs-sphere-vs-sonar
## comparison is M1's own spike (TASKS M1), and a cone's shadow map is a large share of this build's
## artefacts. `assets/textures/cone.png` is already generated for when that spike runs.
##
## The lamp is bound to `facing` only so it swings with the player; the flicker is a filament, not
## a flame, so it stays quiet.

@export var pivot_offset := Vector2(0.0, -0.85)   ## metres above the feet: chest height
@export var reach := 7.0                          ## metres of throw across the light's halo
@export var energy := 1.15
@export var flicker := 0.06

var _light: PointLight2D


func _ready() -> void:
	position = pivot_offset
	_light = PointLight2D.new()
	_light.texture = load("res://assets/textures/glow_amber.png")
	_light.color = Color(1.0, 0.8, 0.6)
	_light.energy = energy
	_light.shadow_enabled = false
	# A PointLight2D's world size is its texture's pixel size times `scale`.
	_light.scale = Vector2.ONE * reach / float(_light.texture.get_width())
	add_child(_light)


func _process(_delta: float) -> void:
	var body := get_parent() as CharacterBody2D
	if body == null:
		return
	# The halo is round, so it cannot show a direction — but it can lean. Shifting it ahead of the
	# player is a third of the cost of a cone and reads as the same intent.
	var lead := 0.0
	var core: RefCounted = body.call("core")
	if core:
		lead = core.facing * reach * 0.18
	_light.position.x = lerpf(_light.position.x, lead, 0.08)
	_light.energy = energy * (1.0 - flicker * 0.5 + flicker * sin(Time.get_ticks_msec() * 0.011))
