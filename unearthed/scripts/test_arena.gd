extends Node2D
## Painted test arena (MOVEMENT.md §4). Every piece of geometry exists to exercise one clause of a
## phase's done-when list, and colliders, art and decor all come from the same lists, so they
## cannot disagree. Units are metres, y-down; the camera zoom (48 px per metre) is the only thing
## tying this world to pixels.
##
##   flat ground   run, accelerate, brake (P1)
##   ramp          32 degrees — under `floor_max_angle`, so `floor_snap_length` holds (P1)
##   pit + hazard  fall, damage, i-frames, death, respawn (golden path)
##   one-way       jump up through it, land on it (P1). Its top is at 3 m and the jump apex
##                 is 4.68 m, so the body clears it by 1.68 m at the peak: the ground probe
##                 can never fire while the body still overlaps the platform, which is the
##                 one way a one-way platform could hand out a free jump and break the
##                 same-tick landing rule.
##   low ceiling   head clamp mid-jump; the clamp must not cost the jump (P1)
##   shaft         9 m deep — wall stick, stamina drain, wall-jump chain, wall blast (P2/P3)
##
## The crawler patrol is not geometry: it is a walking enemy on the west run-up, and it is there to
## answer "what does hitting a *thing* feel like" now that the dummy can also be walked into.

@export var collision_layer := 1
## One-way platforms get their own layer. They must not appear in the ground probe, or a
## body still overlapping one after a jump re-triggers the grounded check and hands out a
## free second jump. The prototype's one-layer setup worked only because its casts started
## just outside the collider; here the probe is an overlap, so it needs the split.
@export var one_way_layer := 2

## Solid geometry. `mat` picks the surface texture — "wall" is the climbed stone everything you can
## touch is made of, "void" what a hole is made of — and `cap: false` suppresses the worn top edge.
## The backdrop's far stone is not a `mat`: it is a parallax plane, never a surface.
var pieces: Array[Dictionary] = [
	# Run-up: long enough to reach `max_speed` (10 m/s takes 0.083 s at 120 m/s^2) and to
	# test braking (67 ms), with a 32-degree ramp at the far end for the grounding force.
	{"name": "ground west", "points": [Vector2(-40, 0), Vector2(-4, 0), Vector2(-4, 2), Vector2(-40, 2)],
		"mat": "wall"},
	{"name": "ramp", "points": [Vector2(-40, 0), Vector2(-40, -5), Vector2(-32, 0)],
		"mat": "wall", "cap": false},
	# Pit: 4 m wide, one full jump at full sprint (5.6 m across a 0.56 s arc) clears it, so it
	# punishes a short hop rather than blocking progress. The one-way platform is the alt route.
	# The pit floor is painted as void, not stone: the spikes drawn on top of it are the whole
	# reason the hole is there, and a lit stone floor under them reads as a room, not a drop.
	{"name": "pit floor", "points": [Vector2(-4, 7), Vector2(0, 7), Vector2(0, 9), Vector2(-4, 9)],
		"mat": "void", "decor": false},
	{"name": "one-way platform", "points": [Vector2(-2, -3), Vector2(0, -3), Vector2(0, -2.75), Vector2(-2, -2.75)],
		"mat": "wall", "one_way": true},
	# The east block doubles as the shaft's near wall: its right face (x = 6, eight metres
	# of it) is the surface you cling to, so the shaft needs no extra geometry.
	{"name": "ground east / shaft near wall", "points": [Vector2(0, 0), Vector2(6, 0), Vector2(6, 8), Vector2(0, 8)],
		"mat": "wall"},
	{"name": "low ceiling", "points": [Vector2(2, -3.8), Vector2(4, -3.8), Vector2(4, -2.8), Vector2(2, -2.8)],
		"mat": "wall", "cap": false},
	{"name": "shaft far wall", "points": [Vector2(13, -12), Vector2(14, -12), Vector2(14, 8), Vector2(13, 8)],
		"mat": "wall", "cap": false},
	{"name": "shaft floor", "points": [Vector2(6, 7), Vector2(13, 7), Vector2(13, 9), Vector2(6, 9)],
		"mat": "wall"},
]

## Authored props: the automatic scatter puts weeds and mushrooms on any flat top, but these are
## the ones that compose the shot — a torch to read the shaft by, a column to give it scale.
## `at` is the bottom-centre anchor in metres.
var props: Array[Dictionary] = [
	{"kind": "torch", "at": Vector2(5.2, -1.2), "flip": false},
	{"kind": "pillar", "at": Vector2(-37.5, 0.0)},
	{"kind": "torch", "at": Vector2(12.2, 7.0)},
]

## One walking enemy, patrolling the west run-up. Layer 4, so the player's movement probes never
## read it as a wall; hittable, and it bites on contact.
var crawler_scene := preload("res://scenes/enemy_crawler.tscn")
var crawler_count := 1
var patrol := Vector2(-30.0, -22.0)


## World bounds of the geometry, unrounded.
func _bounds() -> Rect2:
	var b := Rect2(pieces[0].points[0], Vector2.ZERO)
	for piece in pieces:
		for p: Vector2 in piece.points:
			b = b.expand(p)
	return b.grow(18.0)


func _ready() -> void:
	for piece in pieces:
		var body := StaticBody2D.new()
		body.name = String(piece.name)
		body.collision_layer = one_way_layer if piece.get("one_way", false) else collision_layer
		body.collision_mask = 0
		var shape := CollisionPolygon2D.new()
		shape.polygon = PackedVector2Array(piece.points)
		shape.one_way_collision = piece.get("one_way", false)
		body.add_child(shape)
		add_child(body)
	var cam := get_node_or_null("Camera") as Camera2D
	if cam:  # keep the view inside the painted backdrop, so no edge of the world is ever visible
		var b := _bounds()
		cam.limit_left = int(b.position.x)
		cam.limit_top = int(b.position.y)
		cam.limit_right = int(b.end.x)
		cam.limit_bottom = int(b.end.y)
	for spec in props:
		add_child(_prop(spec))
	for i in crawler_count:
		var enemy := crawler_scene.instantiate() as EnemyCrawler
		enemy.patrol = patrol
		add_child(enemy)


## Authored props go through the same atlas painter the decor uses, so there is one place where a
## prop becomes a node. `at` is the bottom-centre anchor, in metres.
func _prop(spec: Dictionary) -> Sprite2D:
	var visual := get_node("Visuals") as WorldVisuals
	return visual.prop(String(spec.kind), spec.at, spec.get("flip", false))
