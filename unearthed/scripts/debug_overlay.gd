extends Node2D
## Debug rig (MOVEMENT.md §5), three diagnostics: trail — what path did I actually take;
## readout — what the machine is thinking, including windows under 100 ms that are
## invisible to the eye; transition log — a mistimed input readable as text. Toggle F1.
## Arc prediction was built and removed on 2026-12-13 at the play-test's request: a second
## drawn path competes with the trail for the one reading the trail exists to give.

@export var player_path: NodePath = "^Player"

var _player: PlayerController
var _trail: Line2D
var _label: RichTextLabel
var _log: RichTextLabel
var _panels: Array[Control] = []
var _shown := true
var _history: PackedVector2Array = PackedVector2Array()
var _lines: Array[String] = []

const TRAIL_SECONDS := 1.5  # matches the prototype's 1.0 s TrailRenderer, rounded up
const LOG_LINES := 9

func _ready() -> void:
	_player = get_node_or_null(player_path)
	assert(_player != null, "debug_overlay needs a PlayerController")

	# Line2D width is world units, not pixels: at 32 px/m a 3.0 line is wider than the
	# player. Ten percent of body height keeps the trail readable without hiding the path.
	_trail = Line2D.new()
	_trail.width = _player.body_size().y * 0.1
	_trail.default_color = Color(0.4, 1.0, 0.8, 0.7)
	add_child(_trail)

	var canvas := CanvasLayer.new()
	canvas.layer = 60
	add_child(canvas)
	_label = _make_readout(canvas, Vector2(8, 8), 340.0)
	_log = _make_readout(canvas, Vector2(-272, 8), 264.0)

	# Lambdas, not bind(): bind() appends after the emitted args, so a signal with no
	# arguments would land its tag in the wrong parameter. Each line also carries the
	# payload worth reading back later.
	_player.jumped.connect(func() -> void: _log_line("jump"))
	_player.landed.connect(func(speed: float) -> void: _log_line("land  v %.1f" % speed))
	_player.left_ground.connect(func() -> void: _log_line("leave ground"))
	_player.stuck_started.connect(func() -> void: _log_line("stick"))
	_player.stuck_ended.connect(func() -> void: _log_line("release wall"))
	_player.dash_started.connect(func() -> void: _log_line("dash"))
	_player.blast_started.connect(func(dir: Vector2, mult: float) -> void:
		_log_line("blast %s x%.2f" % [dir, mult]))
	_player.attacked.connect(func(dir: Vector2) -> void: _log_line("swing %s" % dir))
	_player.pogoed.connect(func() -> void: _log_line("pogo"))
	_player.died.connect(func() -> void: _log_line("death"))
	_redraw_log()

func _make_readout(canvas: CanvasLayer, at: Vector2, width: float) -> RichTextLabel:
	var panel := PanelContainer.new()
	panel.position = at
	var label := RichTextLabel.new()
	label.fit_content = true
	label.scroll_active = false
	label.custom_minimum_size = Vector2(width, 0)
	panel.add_child(label)
	canvas.add_child(panel)
	_panels.append(panel)
	return label

## The transition log as text, for tests and for anything that wants the session trace.
func log_text() -> String:
	return "\n".join(_lines)

func _log_line(tag: String) -> void:
	_lines.append("m%06.1f  %s" % [Time.get_ticks_msec() / 1000.0, tag])
	if _lines.size() > LOG_LINES:
		_lines.pop_front()
	_redraw_log()

func _redraw_log() -> void:
	if _log != null:
		_log.text = "\n".join(_lines)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_debug"):
		_shown = not _shown
		for panel in _panels:
			panel.visible = _shown
		_trail.visible = _shown
		get_viewport().set_input_as_handled()

func _physics_process(delta: float) -> void:
	if _player == null:
		return
	var pos := _player.global_position
	_history.append(pos)
	if _history.size() > int(TRAIL_SECONDS * 60.0):
		_history.remove_at(0)

	var readout: Dictionary = _player.readout()
	if not _shown:
		return
	_trail.points = _history
	_label.text = _readout_text(readout)

func _readout_text(r: Dictionary) -> String:
	var bar := "".rpad(int(clampf(r.stamina / _player.stats.wall_stamina, 0.0, 1.0) * 20.0), "|")
	var since := "—" if r.since_stick > 1e6 else "%.2f s ago" % r.since_stick
	return "\n".join([
		"[b]%s[/b]   v = (%.1f, %.1f)" % [String(r.state).to_upper(), r.vel.x, r.vel.y],
		"coyote %.3fs   buffer %.3fs" % [r.coyote, r.buffer],
		"cling  %s  %.2fs   last stick %s" % [bar.lpad(20, "."), r.stamina, since],
		"dash %s   blast %s   aim %s" % ["rdy" if r.dash_ready else "CD ", "rdy" if r.blast_ready else "CD ", str(r.aim)],
		"HP %d/%d" % [r.hp, r.hp_max],
	])

