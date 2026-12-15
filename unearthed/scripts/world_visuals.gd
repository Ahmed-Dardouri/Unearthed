class_name WorldVisuals
extends Node2D
## Painted geometry for the arena, built from the arena's own `pieces` list — the same list the
## colliders come from, so art and collision cannot disagree (the greybox rule, kept).
##
## Surfaces are drawn world-space-tiled: UVs come from world position, so one texture spans any
## piece at a constant px-per-metre rate and the joints line up across pieces. That is why surfaces
## are standalone seamless textures rather than atlas regions — `texture_repeat` wraps a whole
## texture and never a sub-rect, so a region cannot tile.
##
## Back to front: far plane (far wall → silhouette ridge → the depth a hole is made of) → depth
## plane (falloff and contact shadows) → stone → decor. The far plane parallaxes and the geometry
## does not, which is what makes it the backdrop; it is its own item so a lamp is not occluded by
## the wall it is standing in. The one-way platform is drawn from the flagstone atlas: a built
## structure should not read as the same stone as the cave.

const R := preload("res://scripts/asset_regions.gd")
## The painted surfaces' resolution, in texture px per world metre. The camera's zoom is its own
## choice, so this no longer lands 1 texture px on 1 screen px — at the arena's zoom 48 the stone
## is magnified 1.5x, which smooth painted masonry takes without complaint, and it keeps the
## block scale that was tuned against a 1.7 m player.
const PX_PER_M := 32.0
const CAP_M := 0.4       ## how much worn capstone a walkable top shows

## How tall each prop is allowed to be, in metres. The atlas is painted at a fixed resolution for
## crispness, so a region's pixel size says nothing about how big the thing is in the world: a
## mushroom drawn 192 px tall is 6 m unless it is told otherwise. These are the sizes that read
## against a 1.7 m player.
const PROP_METRES := {"shroom": 1.1, "crystal": 1.3, "rubble": 0.5, "vine": 4.0, "torch": 1.0,
	"pillar": 5.0, "dummy": 2.6, "spikes": 1.5, "spore": 0.3, "glow": 1.0, "glow_warm": 1.0}

@export var arena: NodePath = "^.."
## Metres of backdrop painted beyond the geometry's bounds, so the cave does not end at the pit lip.
@export var backdrop_margin := 26.0
## The level's walkable plane. The far wall is painted down to it and nothing but depth below it, so
## a hole in the floor is dark rather than more wall, and the split itself is a horizontal line the
## eye can use to tell floor from backdrop.
@export var floor_y := 0.0

var _tex := {}
var _pieces: Array[Dictionary]
var _bounds := Rect2()
var _glows: Array[PointLight2D] = []
var _sway: Array[Sprite2D] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	for name in ["wall", "backgr", "ledge", "void", "spires", "glow_teal", "glow_amber", "spore"]:
		_tex[name] = load("res://assets/textures/%s.png" % name)
	_tex["props"] = load("res://assets/atlas/props.png")
	_tex["tiles"] = load("res://assets/atlas/tiles.png")
	var host := get_node_or_null(arena)
	assert(host != null and host.get("pieces") != null,
		"WorldVisuals needs `arena` pointing at a node that exposes `pieces`")
	_pieces = host.pieces
	_bounds = _union(_pieces).grow(backdrop_margin)
	# Bit 0 = lit, bit 1 = casts. The lights ask for bit 1 when they trace shadows, so the painted
	# backdrop and every prop receive light without throwing a blob of it.
	light_mask = 3
	# `draw_texture_rect(…, tile = true)` samples the CanvasItem's own repeat mode.
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	# Everything this node draws is one CanvasItem, and a light casts shadows from the whole item.
	# The painted backdrop would then occlude its own light, so everything behind the geometry goes
	# to children that are invisible to shadow casting, and only real stone is left to block a beam.
	# A haze band *over* the ridge used to sit here and it flattened everything behind it, since
	# the ridge is already the thing you cannot reach.
	add_child(_far_plane())
	add_child(_depth_plane())
	for piece in _pieces:
		_decor(piece)
	_spores()
	queue_redraw()


## The far plane's depth cues that are not parallax: ceiling and deep floor fall off, and every
## piece of geometry throws a soft black halo, so a ledge reads as a body in front of the wall and
## not as a patch of it. Both sit under the geometry and under the props — a contact shadow belongs
## behind the thing casting it — and over the far plane, which is the only thing it can darken.
## The halo survives flat light, which is the case the texture contrast alone loses.
func _depth_plane() -> Node2D:
	var plane := DepthPlane.new()
	plane.bounds = _bounds
	plane.pieces = _pieces
	plane.z_index = -40
	return plane


class DepthPlane:
	extends Node2D
	const FALLOFF_M := 24.0
	const STEPS := 24
	## [grow in metres, alpha], outer then inner: two bands approximate a falloff for two draws.
	const HALO := [[0.30, 0.16], [0.13, 0.40]]
	var bounds := Rect2()
	var pieces: Array[Dictionary]

	func _draw() -> void:
		for i in STEPS:
			var t := float(i) / STEPS
			var band := Color(0.02, 0.02, 0.05, 0.028 * (1.0 - t))
			draw_rect(Rect2(bounds.position.x, bounds.position.y + FALLOFF_M * t, bounds.size.x,
					FALLOFF_M / STEPS), band)
			draw_rect(Rect2(bounds.position.x, bounds.end.y - FALLOFF_M * (t + 1.0 / STEPS),
					bounds.size.x, FALLOFF_M / STEPS), band)
		for halo in HALO:
			_draw_halo(halo[0], halo[1])

	## Pushed away from its own centroid, so any convex piece thickens outward. The arena's pieces
	## are convex quads and one triangle; the non-convex case would need a real offset, and none.
	func _draw_halo(grow: float, alpha: float) -> void:
		for piece in pieces:
			var points := PackedVector2Array(piece.points)
			var centre := Vector2.ZERO
			for p in points:
				centre += p
			centre /= points.size()
			var fat := PackedVector2Array()
			for p in points:
				fat.append(p + (p - centre).normalized() * grow)
			draw_colored_polygon(fat, Color(0.004, 0.005, 0.015, alpha))


## Everything behind the geometry: far wall, the ceiling silhouette hanging in front of it, then the
## depth a hole is made of. Three quads painted here rather than a `Parallax2D` per band, because
## that node derives its repeat lattice from a screen offset it owns outright, so the level never
## gets to say where the tiling lands. Its own item because a CanvasItem casts shadows as one shape,
## and a backdrop the size of the level would otherwise swallow the lamp standing in front of it.
func _far_plane() -> Node2D:
	var far := FarPlane.new()
	far.tex_wall = _tex["backgr"]
	far.tex_ceiling = _tex["spires"]
	far.tex_void = _tex["void"]
	far.bounds = _bounds
	far.floor_y = floor_y
	far.z_index = -50  # under DepthPlane, under the props, under the geometry
	return far


## The backdrop, three quads deep, each sliding at its own rate as the camera moves. That slide *is*
## the parallax, and it is the one depth cue the geometry can never fake: the stone in front always
## moves at the full rate. On top of it every layer is dimmed and blue-shifted and the far wall's
## courses are sampled coarser than the climbed stone's, so the backdrop is behind on motion,
## brightness and scale at once, and cannot read as a surface to land on or to cling to.
class FarPlane:
	extends Node2D
	## A layer is painted at `camera * depth`, so on screen it lags by `1 - depth` of what the geometry
	## does: 0 is welded to the world, 1 is pinned to the view and reads as infinitely far. Y runs well
	## below X — the play is horizontal, and a layer that lags vertically has to be painted far past
	## the level to keep its edges out of the view.
	const DEPTH_WALL := Vector2(0.62, 0.25)
	const DEPTH_CEILING := Vector2(0.38, 0.15)
	## Metres per painted tile. 48 against the climbed stone's 32 puts the far wall's courses a third
	## larger, and `backgr` is already half the contrast with no lit edges, so the two are never
	## mistaken for one material.
	const TILE_WALL := Vector2(48, 48)
	const TILE_VOID := Vector2(32, 32)
	## Lit like everything else, then faded: the atmospheric distance the geometry cannot have.
	## Held clearly under the climbed stone's own brightness — the backdrop is the one thing on
	## screen you can never reach, and brightness is the cue that says so when nothing is moving.
	const TINT_WALL := Color(0.52, 0.56, 0.7)
	const TINT_CEILING := Color(0.4, 0.42, 0.54)
	var tex_wall: Texture2D
	var tex_ceiling: Texture2D
	var tex_void: Texture2D
	var bounds := Rect2()
	var floor_y := 0.0
	var _cam := Vector2.ZERO

	func _ready() -> void:
		_cam = _seen_cam()  # so the first frame paints the backdrop slid, not slid-and-then-snapped
		queue_redraw()

	func _process(_delta: float) -> void:
		# Every layer's slide is measured against the camera, so a settled camera means there is
		# nothing to repaint: three level-sized quads are cheap per draw, not per frame.
		var cam := _seen_cam()
		if cam == _cam:
			return
		_cam = cam
		queue_redraw()

	## The camera's own centre, not its position: the zoom's own offset is part of what the backdrop
	## has to keep up with.
	func _seen_cam() -> Vector2:
		var view := get_viewport().get_camera_2d()
		return Vector2.ZERO if view == null else view.get_screen_center_position()

	func _draw() -> void:
		texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_layer(tex_wall, bounds, DEPTH_WALL, TILE_WALL, TINT_WALL, _cam)
		# The ceiling: rock across the top of the level, its silhouette and stalactites hanging into
		# the open space above the player's head. A roof is the one silhouette in a cavern that cannot
		# be mistaken for something you land on, which is the confusion this plane exists to kill.
		var roof := Rect2(bounds.position.x, bounds.position.y, bounds.size.x,
				floor_y - 4.0 - bounds.position.y)
		_layer(tex_ceiling, roof, DEPTH_CEILING, Vector2(48, roof.size.y), TINT_CEILING, _cam, true)
		# Below the walkable plane there is no surface at all, so nothing parallaxes: a pit is depth,
		# and the seam at the floor line is the one long horizontal cue that says so.
		_layer(tex_void, Rect2(bounds.position.x, floor_y, bounds.size.x,
				bounds.end.y - floor_y), Vector2.ZERO, TILE_VOID, Color.WHITE, _cam)

	## `area` is where the layer belongs, grown by everything it can slide over so no edge of the
	## backdrop is ever exposed, then slid by the camera. UVs run off the unslid corners, so the stone
	## travels with its layer instead of sliding across it. A `band` clamps its y UVs to its own area,
	## so the padding above stretches solid rock and the padding below stretches open sky instead of
	## tiling a second ridge into the middle of the level, and its v runs negative — hung, not stood,
	## which is what makes a painted ridge into a painted roof.
	func _layer(tex: Texture2D, area: Rect2, depth: Vector2, tile: Vector2, tint: Color,
			cam: Vector2, band := false) -> void:
		var pad := bounds.size * depth
		var big := Rect2(area.position - pad, area.size + pad + pad)
		var shift := cam * depth
		var uvs := PackedVector2Array()
		for p: Vector2 in [big.position, Vector2(big.end.x, big.position.y), big.end,
				Vector2(big.position.x, big.end.y)]:
			var uv: Vector2 = (Vector2(p.x, clampf(p.y, area.position.y, area.end.y))
					if band else p) / tile
			uvs.append(Vector2(uv.x, -uv.y) if band else uv)
		draw_polygon(PackedVector2Array([big.position + shift,
				Vector2(big.end.x, big.position.y) + shift, big.end + shift,
				Vector2(big.position.x, big.end.y) + shift]), PackedColorArray([tint]), uvs, tex)


func _union(pieces: Array[Dictionary]) -> Rect2:
	var b := Rect2(pieces[0].points[0], Vector2.ZERO)
	for piece in pieces:
		for p: Vector2 in piece.points:
			b = b.expand(p)
	return b


func _draw() -> void:
	# The geometry itself.
	for piece in _pieces:
		var points := PackedVector2Array(piece.points)
		var top := _top_edge(points)
		if piece.get("one_way", false):
			_flagstones(points, 1)
			continue
		var mat: String = piece.get("mat", "wall")
		_tiled(points, _tex[mat])
		if top.size() == 2 and piece.get("cap", true):
			var h := CAP_M if mat == "wall" else CAP_M * 0.5
			_tiled(PackedVector2Array([top[0], top[1], Vector2(top[1].x, top[1].y + h),
				Vector2(top[0].x, top[0].y + h)]), _tex["ledge"])
	# Joints. The mortar is already dark and every block edge is drawn, so all this needs to do
	#    is keep one piece's silhouette off the next one's.
	for piece in _pieces:
		var points := PackedVector2Array(piece.points)
		points.append(points[0])
		draw_polyline(points, Color(0.02, 0.02, 0.04, 0.9), 0.06)


## One piece, painted with UVs derived from world position so the tiling rate is `PX_PER_M`
## everywhere and the courses line up between neighbouring pieces.
func _tiled(points: PackedVector2Array, tex: Texture2D) -> void:
	var uv := Vector2(PX_PER_M / tex.get_width(), PX_PER_M / tex.get_height())
	var uvs := PackedVector2Array()
	for p in points:
		uvs.append(p * uv)
	draw_polygon(points, PackedColorArray([Color.WHITE]), uvs, tex)


## A thin built platform, laid out as real flagstones from the atlas — the only place an atlas
## region can be used for ground, since the cells are drawn one at a time and never tiled.
func _flagstones(points: PackedVector2Array, row: int) -> void:
	var box := Rect2(points[0], points[2] - points[0])
	var cell := 1.5  # metres of ground per 48 px flagstone
	var x := box.position.x
	var i := 0
	while x < box.end.x - 0.01:
		var w := minf(cell, box.end.x - x)
		var region: Rect2i = R.TILES["t%d_%d" % [row, i % R.TILES.cols]]
		var at := AtlasTexture.new()
		at.atlas = _tex["tiles"]
		at.region = Rect2(region.position, region.size)
		at.filter_clip = true
		draw_polygon(PackedVector2Array([Vector2(x, box.position.y), Vector2(x + w, box.position.y),
			Vector2(x + w, box.end.y), Vector2(x, box.end.y)]), PackedColorArray([Color.WHITE]),
			PackedVector2Array([Vector2.ZERO, Vector2(region.size.x, 0), region.size,
				Vector2(0, region.size.y)]), at)
		x += cell
		i += 1


func _top_edge(points: PackedVector2Array) -> PackedVector2Array:
	var y := INF
	for p in points:
		y = minf(y, p.y)
	var flat: Array[Vector2] = []
	for p in points:
		if absf(p.y - y) < 0.001:
			flat.append(p)
	flat.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	return PackedVector2Array(flat)


## Decor for one piece of geometry, placed from that piece rather than a typed list, so moving a
## platform takes its growth with it. Seeded from the piece's name, so the same level decorates the
## same way every run and a designer's edit lands where they left it.
func _decor(piece: Dictionary) -> void:
	if piece.get("decor", true) == false:
		return
	var top := _top_edge(PackedVector2Array(piece.points))
	if top.size() != 2 or piece.get("one_way", false):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = piece.name.hash()
	var width := absf(top[1].x - top[0].x)
	var left := minf(top[0].x, top[1].x)
	# One cluster at one end, one lamp near the other: enough to read as a place that grows things
	# without ringing the surface the player lands on.
	var cluster := Vector2(lerpf(left + 1.0, left + width * 0.35, rng.randf()), top[0].y - 0.02)
	for i in rng.randi_range(2, 3):
		prop("shroom", cluster + Vector2(rng.randf_range(-0.6, 0.6), 0), rng.randf() < 0.5,
				rng.randf_range(0.7, 1.25))
	prop("crystal" if rng.randf() < 0.5 else "torch",
			Vector2(lerpf(left + width * 0.65, left + width - 1.0, rng.randf()), top[0].y - 0.02),
			rng.randf() < 0.5, rng.randf_range(0.8, 1.15))
	var placed: Array[Vector2] = [cluster]
	for i in 1 + int(width / 5.0):
		var at := Vector2(left + rng.randf() * width, top[0].y - 0.02)
		if _near_any(placed, at, 1.2):
			continue
		placed.append(at)
		prop("rubble", at, rng.randf() < 0.5, rng.randf_range(0.6, 1.1))
	# Vines hang from the roof, and they are wide, so they go up at the piece's own ceiling height
	# rather than across the corridor the player runs through.
	if rng.randf() < 0.6:
		var v := prop("vine", Vector2(lerpf(left + 1.0, left + width - 1.0, rng.randf()),
				_bounds.position.y + 0.1), rng.randf() < 0.5, 1.2)
		v.offset += Vector2(0, R.PROPS.vine.size.y)  # `prop()` anchors at the feet; vines hang
		v.set_meta("sway", rng.randf_range(0.015, 0.04))
		_sway.append(v)


func _near_any(list: Array[Vector2], at: Vector2, dist: float) -> bool:
	for p in list:
		if p.distance_to(at) < dist:
			return true
	return false


## One point sprite from the props atlas, bottom edge on `at`, plus a light where the prop glows.
## Public: the arena places its authored torches and columns through here, so every prop in the
## level is built the same way. The atlas is painted high-resolution, so these only shrink.
func prop(kind: String, at: Vector2, flipped: bool = false, scale_: float = 1.0) -> Sprite2D:
	assert(R.PROPS.has(kind), "no such prop region: " + kind)
	var region: Rect2i = R.PROPS[kind]
	var atlas := AtlasTexture.new()
	atlas.atlas = _tex["props"]
	atlas.region = Rect2(region.position, region.size)
	atlas.filter_clip = true
	# `fit` is the px-to-metre rate that makes this region exactly PROP_METRES[kind] tall, and
	# `offset` puts the region's bottom edge on `at` with its centre on `at.x`.
	var fit: float = float(PROP_METRES.get(kind, 1.0)) * scale_ / float(region.size.y)
	var sprite := Sprite2D.new()
	sprite.texture = atlas
	sprite.centered = false
	sprite.scale = Vector2.ONE * fit
	# Props are lit like everything else, which leaves a silhouette in a dark cave; self-modulate
	# keeps them just inside legibility so a mushroom is a mushroom before the lamp reaches it.
	sprite.self_modulate = Color(0.7, 0.74, 0.8)
	sprite.offset = Vector2(-region.size.x, -region.size.y) * 0.5
	sprite.position = at
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sprite.flip_h = flipped
	sprite.z_index = -6 if kind == "vine" else -4
	var glow: float = float({"shroom": 0.5, "crystal": 0.5, "torch": 0.85}.get(kind, 0.0))
	if glow > 0.0:
		var light := PointLight2D.new()
		# PointLight2D takes a whole texture, not a region, and the glow is a soft radial anyway —
		# so lamps read from their own files, cut from the same falloff the atlas glows use.
		light.texture = _tex["glow_amber" if kind == "torch" else "glow_teal"]
		light.position = Vector2(0.0, -region.size.y * 0.5) * fit
		# A PointLight2D's world size is its texture's pixel size times `scale`, so the same
		# px-to-metre conversion the sprites use applies here — otherwise a mushroom lights a room.
		light.scale = Vector2.ONE * (0.9 * scale_ / 128.0)  # a 128 px halo becomes 0.9 m of throw
		light.energy = glow
		light.shadow_enabled = false
		light.set_meta("base", light.energy)
		add_child(light)
		_glows.append(light)
	return sprite


## The drifting orbs. They are born and they die rather than popping: the size curve takes each orb
## from a point to full and back to a point, and the opacity ramp does the same, so an orb worth
## noticing is one that was already growing at the edge of your view. Both sample over normalised
## life and *multiply* the values below, so those are the peak, not the only size an orb reaches.
func _spores() -> void:
	# Point, full, hold, point. Zero tangents at every point (`TANGENT_FREE` is the default), so the
	# curve leaves and reaches each one flat: the orb eases in and out instead of kinking at full size.
	var grow := Curve.new()
	for pt in [Vector2(0.0, 0.0), Vector2(0.16, 1.0), Vector2(0.78, 1.0), Vector2(1.0, 0.0)]:
		grow.add_point(pt)
	# Opacity rises faster than it falls: an orb arriving is an event, one leaving should not
	# announce itself. The colour is white throughout so only its alpha touches the particle, and
	# points are placed one at a time because `set_colors` re-spaces the offsets it is handed.
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.set_color(1, Color.WHITE)
	fade.set_offset(1, 0.1)  # fast in
	fade.add_point(0.7, Color.WHITE)
	fade.add_point(1.0, Color(1, 1, 1, 0))  # slow out
	var p := CPUParticles2D.new()
	p.amount = 80
	p.lifetime = 9.0
	p.lifetime_randomness = 0.7
	p.preprocess = 9.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = _bounds.size * 0.5
	p.position = _bounds.get_center()
	p.direction = Vector2(0, -1)
	p.spread = 150.0
	p.gravity = Vector2(0, -0.04)
	p.initial_velocity_min = 0.04
	p.initial_velocity_max = 0.3
	p.damping_min = 0.04
	p.damping_max = 0.2
	# Random per particle, so no two orbs grow to the same width.
	p.scale_amount_min = 0.03
	p.scale_amount_max = 0.09
	p.scale_amount_curve = grow
	p.color = Color(0.6, 1.0, 0.9, 0.3)
	p.color_ramp = fade
	p.texture = _tex["spore"]
	p.local_coords = false
	p.z_index = 12
	add_child(p)


## Every bio-glow breathes on one shared clock, out of phase: cheaper and calmer than a timer per
## prop, and it is the difference between a lit cave and a photographed one.
func _process(elapsed: float) -> void:
	for i in _sway.size():
		var v := _sway[i]
		v.rotation = sin(elapsed * 0.6 + float(i)) * v.get_meta("sway")
	for i in _glows.size():
		var light := _glows[i]
		var w := sin(elapsed * (1.3 + fposmod(i * 0.71, 0.9)) + i * 2.1)
		light.energy = light.get_meta("base") * (0.82 + 0.18 * w)
