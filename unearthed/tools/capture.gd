extends SceneTree
## Throwaway: renders the arena like the game does and writes PNGs, so the art can be judged
## without a window manager. Run: godot --path . -s res://tools/capture.gd. Delete after use.

var _frames := 0
var _shots := 0


func _initialize() -> void:
	root.size = Vector2i(1280, 720)
	var arena := (load("res://scenes/test_arena.tscn") as PackedScene).instantiate()
	root.add_child(arena)
	process_frame.connect(_tick)


func _tick() -> void:
	_frames += 1
	if _frames < 40:
		return
	if _shots == 0:
		_shots = 1
		_save("spawn")
		var arena := root.get_child(0)
		arena.get_node("Player").global_position = Vector2(-24.0, 0.0)  # where the crawler patrols
		arena.get_node("Camera").global_position = Vector2(-24.0, -2.0)
		_frames = 0
		return
	if _shots == 1 and _frames > 45:
		_shots = 2
		_save("crawler")
		arena_pit()
		return
	if _shots == 2 and _frames > 45:
		_shots = 3
		_save("pit")
		quit()


func arena_pit() -> void:
	var arena := root.get_child(0)
	arena.get_node("Player").global_position = Vector2(-2.0, 2.0)  # above the spikes
	arena.get_node("Camera").global_position = Vector2(-2.0, 1.0)


func _save(name: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png("/tmp/game_%s.png" % name)
	print("SAVED ", name, " ", img.get_size())
