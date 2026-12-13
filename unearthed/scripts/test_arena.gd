extends Node2D
## Greybox test arena (MOVEMENT.md §4). Every piece of geometry exists to exercise one
## clause of a phase's done-when list. Colliders and visuals come from the same list, so
## they cannot disagree. Units are metres, y-down; the camera zoom (32 px per metre) is
## the only thing tying this world to pixels.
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

@export var collision_layer := 1
## One-way platforms get their own layer. They must not appear in the ground probe, or a
## body still overlapping one after a jump re-triggers the grounded check and hands out a
## free second jump. The prototype's one-layer setup worked only because its casts started
## just outside the collider; here the probe is an overlap, so it needs the split.
@export var one_way_layer := 2

var pieces: Array[Dictionary] = [
	# Run-up: long enough to reach `max_speed` (8 m/s takes 0.07 s at 120 m/s^2) and to
	# test braking (53 ms), with a 32-degree ramp at the far end for the grounding force.
	{"name": "ground west", "points": [Vector2(-40, 0), Vector2(-4, 0), Vector2(-4, 2), Vector2(-40, 2)],
		"tint": Color(0.34, 0.33, 0.36)},
	{"name": "ramp", "points": [Vector2(-40, 0), Vector2(-40, -5), Vector2(-32, 0)],
		"tint": Color(0.38, 0.37, 0.40)},
	# Pit: 4 m wide, one full jump (4.5 m) clears it, so it punishes a short hop rather
	# than blocking progress. The one-way platform above it is the alternate route.
	{"name": "pit floor", "points": [Vector2(-4, 7), Vector2(0, 7), Vector2(0, 9), Vector2(-4, 9)],
		"tint": Color(0.30, 0.28, 0.32)},
	{"name": "one-way platform", "points": [Vector2(-2, -3), Vector2(0, -3), Vector2(0, -2.75), Vector2(-2, -2.75)],
		"tint": Color(0.60, 0.55, 0.22), "one_way": true},
	# The east block doubles as the shaft's near wall: its right face (x = 6, eight metres
	# of it) is the surface you cling to, so the shaft needs no extra geometry.
	{"name": "ground east / shaft near wall", "points": [Vector2(0, 0), Vector2(6, 0), Vector2(6, 8), Vector2(0, 8)],
		"tint": Color(0.34, 0.33, 0.36)},
	{"name": "low ceiling", "points": [Vector2(2, -3.8), Vector2(4, -3.8), Vector2(4, -2.8), Vector2(2, -2.8)],
		"tint": Color(0.26, 0.27, 0.32)},
	{"name": "shaft far wall", "points": [Vector2(13, -12), Vector2(14, -12), Vector2(14, 8), Vector2(13, 8)],
		"tint": Color(0.30, 0.31, 0.36)},
	{"name": "shaft floor", "points": [Vector2(6, 7), Vector2(13, 7), Vector2(13, 9), Vector2(6, 9)],
		"tint": Color(0.34, 0.33, 0.36)},
]

func _ready() -> void:
	for piece in pieces:
		var body := StaticBody2D.new()
		body.name = piece.name
		body.collision_layer = one_way_layer if piece.get("one_way", false) else collision_layer
		body.collision_mask = 0
		var shape := CollisionPolygon2D.new()
		shape.polygon = PackedVector2Array(piece.points)
		shape.one_way_collision = piece.get("one_way", false)
		body.add_child(shape)
		add_child(body)

## Visuals only; collision is already built, and `_draw` works in world units.
func _draw() -> void:
	for piece in pieces:
		var points := PackedVector2Array(piece.points)
		draw_colored_polygon(points, piece.tint)
		points.append(points[0])
		draw_polyline(points, Color(0, 0, 0, 0.4), 0.04)
