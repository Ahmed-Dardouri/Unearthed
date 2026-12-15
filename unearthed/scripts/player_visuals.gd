extends AnimatedSprite2D
## Placeholder player visuals: "Free Pixel Knight Animated Character" by lotus_garden
## (itch.io, free commercial use, no credit required; terms and provenance in
## `devnotes/ASSETS/player.md`). One atlas, one row per animation. Frames were re-anchored so
## the canvas centre line and the canvas bottom (the feet) meet at the sprite origin, which is
## the controller's own origin. Art faces right; facing flips it.
##
## Reads the controller's public `readout()` every frame instead of mirroring its movement
## signals: a missed transition self-corrects next frame and this layer holds no movement state.
## Only the one-shots (swing) are event-driven, because they are not inferable from state.
class_name PlayerVisuals

const CELL := 64.0

## anim -> [atlas row, frame count, fps, loop]. Rows match the packing of
## `assets/sprites/player/player.png`.
const ROWS := {
	&"idle": [0, 8, 8.0, true],
	&"run": [1, 9, 14.0, true],
	&"jump": [2, 7, 12.0, false],
	&"fall": [3, 7, 10.0, true],
	&"wall": [4, 1, 8.0, true],
	&"attack": [5, 8, 14.0, false],
	&"death": [6, 11, 14.0, false],
}

@export var atlas: Texture2D

var _player: PlayerController
## A one-shot (swing, death) owns the visual until it finishes; the state machine below
## resumes from whatever the controller reports next.
var _lock := false

func _ready() -> void:
	assert(atlas != null, "player.tscn needs the player.png atlas assigned to Visuals/atlas")
	_player = get_parent() as PlayerController
	assert(_player != null, "Visuals must be a child of the PlayerController")
	# Godot 4 renamed the old `frames` property; this is the node's real slot.
	var sf := SpriteFrames.new()  # ships with one empty "idle", which the loop below reuses
	for anim: StringName in ROWS:
		var spec: Array = ROWS[anim]
		if not sf.has_animation(anim):
			sf.add_animation(anim)
		sf.set_animation_speed(anim, spec[2])
		sf.set_animation_loop(anim, spec[3])
		for i in int(spec[1]):
			var region := AtlasTexture.new()
			region.atlas = atlas
			region.region = Rect2(float(i) * CELL, float(spec[0]) * CELL, CELL, CELL)
			sf.add_frame(anim, region)
	sprite_frames = sf
	animation_finished.connect(_on_animation_finished)
	_player.attacked.connect(_on_attacked)
	_player.died.connect(_on_died)
	play(&"idle")

func _process(_delta: float) -> void:
	var r: Dictionary = _player.readout()
	flip_h = _player.core().facing < 0.0
	if _lock or r.hp <= 0:
		return  # a swing or the corpse plays out; neither is state-inferable
	var next := &"idle"
	match r.state:
		"stick":
			next = &"wall"
		"ground":
			next = &"run" if absf(r.vel.x) > 0.5 else &"idle"
		_:
			next = &"jump" if r.vel.y < 0.0 else &"fall"
	if next != animation:
		play(next)

func _on_attacked(_dir: Vector2) -> void:
	_lock = true
	play(&"attack")

func _on_died() -> void:
	_lock = true
	play(&"death")

func _on_animation_finished() -> void:
	_lock = false
