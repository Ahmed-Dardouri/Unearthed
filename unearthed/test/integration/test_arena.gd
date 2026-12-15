extends GutTest
## M0 integration tier (TESTING.md): the real arena scene, real collision, real physics
## frames. This is what proves the scene wiring the unit tests cannot see — NodePaths,
## collision masks, exports, the debug overlay's control tree — and the golden path's first
## steps: the player falls to the floor and stands there, runs, jumps and lands, and its
## attack reaches a target through the real masks.

const ARENA := "res://scenes/test_arena.tscn"

var _arena: Node2D
var _player: PlayerController

func before_each() -> void:
	_arena = load(ARENA).instantiate()
	add_child_autofree(_arena)
	_player = _arena.get_node("Player")

## Holds an action for N physics frames. Input.action_press produces a real event, so the
## controller's just_pressed reads behave exactly as a key would.
func _hold(action: StringName, frames: int) -> void:
	Input.action_press(action)
	await wait_physics_frames(frames)
	Input.action_release(action)

func _capture(action: StringName) -> void:
	await _hold(action, 2)

func test_scene_loads_and_player_settles_on_the_floor() -> void:
	await wait_physics_frames(30)
	var r: Dictionary = _player.readout()
	assert_eq(r.state, "ground", "the player comes to rest on the ground")
	assert_lt(absf(r.vel.x), 0.01, "and is not drifting")
	assert_eq(r.hp, _player.max_health, "spawn is not inside the hazard")

func test_running_moves_the_player_at_the_ported_speed() -> void:
	var before := _player.global_position
	await _hold(&"move_left", 30)  # left: solid ground all the way; right of spawn is the pit
	assert_lt(_player.global_position.x, before.x - 1.0, "held input travels")
	assert_almost_eq(absf(_player.readout().vel.x), _player.stats.max_speed, 0.01,
		"and converges on the tunable, through the real probe path")

func test_jump_launches_and_lands_in_the_real_scene() -> void:
	await _capture(&"jump")
	assert_lt(_player.readout().vel.y, 0.0, "still rising two frames after the impulse")
	await wait_physics_frames(120)
	assert_eq(_player.readout().state, "ground", "the arc comes back down")
	# Reading the rig's log instead of counting signals proves the transition, the
	# overlay's signal wiring and the log's formatting in one check.
	var overlay: Node = _arena.get_node("DebugOverlay")
	assert_string_contains(overlay.log_text(), "jump", "the jump reached the rig")
	assert_string_contains(overlay.log_text(), "land", "and so did the landing")

func test_descending_beside_the_shaft_wall_clings_then_releases() -> void:
	# The shaft's wall face is at x = 6 and the body's half-width is 0.45, so a centre at
	# 6.4 embeds the body by 5 cm — enough for the left-wall probe to report the face
	# rather than graze it, and move_and_slide pushes it back to touching. y = 3 is well
	# clear of the shaft floor at y = 7, so this cannot be a landing read as a cling.
	_player.global_position = Vector2(6.4, 3.0)
	_player.core().vel = Vector2(0.0, 2.0)  # falling, so the `vel.y >= 0` gate passes
	await wait_physics_frames(3)
	assert_eq(_player.readout().state, "stick", "clinging to the real shaft wall")
	assert_eq(signf(_player.core().vel.x), 0.0, "clinging holds horizontal")
	assert_lt(_player.readout().stamina, _player.stats.wall_stamina, "the bar is draining")
	assert_gt(_player.readout().vel.y, 0.0, "and it slides at the fixed rate, not freefall")
	await wait_physics_frames(int(_player.stats.wall_stamina / 0.016667) + 8)
	assert_ne(_player.readout().state, "stick", "out of stamina, so it releases")

## The pit's hazard is the only damage source in the greybox, so it is what the death and
## respawn path is exercised through.
func test_falling_into_the_pit_costs_health_then_respawns() -> void:
	watch_signals(_player)
	_player.global_position = Vector2(-2.0, 5.0)  # above the hazard, over the pit
	# Driven entirely by the hazard: it touches the body resting on the pit floor, so each
	# expiry of the i-frame window is another hit. The i-frames are the point — three hits
	# spread over 1.5 s is also proof that one overlap cannot drain all the health at once.
	await wait_physics_frames(40)
	assert_eq(_player.readout().hp, _player.max_health - 1, "one hit, not a burst")
	await wait_physics_frames(40)
	assert_eq(_player.readout().hp, _player.max_health - 2, "i-frames expired, so it hits again")
	await wait_physics_frames(40)
	assert_signal_emitted(_player, "died", "and the third hit kills")
	await wait_physics_frames(90)  # respawn delay is 0.9 s
	var r: Dictionary = _player.readout()
	assert_eq(r.hp, _player.max_health, "respawn restores health")
	assert_eq(r.state, "ground", "respawn puts the player back on the ground")
	assert_signal_emitted(_player, "restored", "and says so")

## The platform top is at y = -3. Placed just above it, the player must come to rest on it
## and report grounded (the ground probe's mask includes the one-way layer); the polygon
## winding is part of this too, since `one_way_collision` blocks from the face its edges
## point out of, so a flipped winding would show up here as falling straight through.
func test_one_way_platform_catches_the_player_from_above() -> void:
	_player.global_position = Vector2(-1.0, -2.6)
	await wait_physics_frames(30)
	var r: Dictionary = _player.readout()
	assert_eq(r.state, "ground", "supported from above")
	assert_almost_eq(_player.global_position.y, -3.0, 0.12, "resting on the platform, not the pit floor")

## Both halves of play-test 3 in one scene check, run west where the ground is solid:
## aiming comes from the **priority rule** (left held, then down → straight-up launch, never
## a diagonal, and it stays up however the keys were ordered), and the launch keeps the
## sideways momentum of the run it interrupted.
func test_down_blast_while_running_launches_up_keeping_speed() -> void:
	Input.action_press(&"move_left")  # held the whole time: releasing first would let
	await wait_physics_frames(30)     # ground braking eat the sprint before the blast
	var sprint: float = absf(_player.readout().vel.x)
	Input.action_press("move_down")  # pressed *after* left, and still held
	await wait_physics_frames(2)
	Input.action_press(&"blast")
	await wait_physics_frames(2)  # within the 0.05 s blast lock, so the override is live
	var r: Dictionary = _player.readout()
	assert_lt(r.vel.y, -_player.stats.blast_speed * 0.5, "launched straight up")
	assert_gt(absf(r.vel.x), sprint * 0.9, "the run's momentum survived the blast")
	Input.action_release("move_down")
	Input.action_release("move_left")
	Input.action_release("blast")

## The priority rule in the scene, in the order that the old last-pressed rule got wrong:
## `down` first, then `move_left` re-pressed. Press order would aim left (a sideways launch,
## no height); priority must still read the held `down` and launch straight up.
func test_repressed_run_key_does_not_steal_a_down_blast() -> void:
	Input.action_press("move_down")
	await wait_physics_frames(6)
	Input.action_press(&"move_left")
	await wait_physics_frames(2)
	Input.action_press(&"blast")
	await wait_physics_frames(2)
	var r: Dictionary = _player.readout()
	assert_eq(_player.core().blast_dir, Vector2(0, 1), "down still owns the aim")
	assert_lt(r.vel.y, -_player.stats.blast_speed * 0.5, "so the launch is the full upward one")
	# Aiming left instead would launch at +blast_speed; this is only the run's own input
	# acceleration (4 ticks at 120 m/s^2), so the cap rules the sideways launch out.
	assert_lt(absf(r.vel.x), _player.stats.blast_speed * 0.5, "no sideways launch was stolen into it")
	Input.action_release("move_down")
	Input.action_release("move_left")
	Input.action_release("blast")

const INTENTIONAL_OVERLAPS := [["dash", "interact"]]

## Config-level regression, from the play-test where the blast was bound to W *and* J
## while W was also move_up: pressing it cancelled the held down-direction (up+down =
## zero aim) and every down-blast silently degraded to the facing fallback. Bindings are
## project wiring, and nothing else in the suite touches them — the tests press actions.
func test_no_two_actions_share_a_physical_key() -> void:
	var owners := {}
	for action: StringName in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			continue  # engine UI actions share Enter/Escape by design
		for event in InputMap.action_get_events(action):
			var key: int = event.physical_keycode
			if key == 0:
				continue
			var clash: Array = owners.get(key, [])
			clash.append(action)
			owners[key] = clash
	for key in owners:
		var pair: Array = owners[key]
		var names := []
		for action: StringName in pair:
			names.append(String(action))
		names.sort()  # overlap pairs are declared alphabetically
		if names in INTENTIONAL_OVERLAPS:
			continue  # E is dash *and* interact on purpose; nothing reads interact yet
		assert_eq(pair.size(), 1, "physical key %d double-bound to %s" % [key, pair])

## The pogo through the real scene: fall onto the tall dummy, swing down (`move_down` held aims
## the arc down by the priority rule, `move_right` keeps sideways speed fed) and the landed hit
## must replace the fall outright while the sideways speed survives. The target is an Area2D, so
## there is nothing to stand on: the bounce is earned on the swing or not at all.
func test_down_swing_on_the_dummy_bounces_up_keeping_sideways_speed() -> void:
	# The dummy's box spans y -2.6..0, so feet at -2.4 put the player over its top face; the
	# pivot sits 0.85 above the feet, and the down-swing reaches `attack_reach` from there.
	_player.global_position = Vector2(-8.0, -2.4)
	_player.core().vel = Vector2(6.0, 8.0)  # mid-run and mid-fall, airborne
	var dummy: Node = _arena.get_node("Dummy")
	watch_signals(dummy)
	Input.action_press("jump")        # held, so the bounce is not read mid short-hop penalty:
	Input.action_press("move_right")  # sideways speed kept fed, so its survival is visible
	Input.action_press("move_down")   # and the priority rule aims the arc down
	Input.action_press(&"attack")
	await wait_physics_frames(6)  # the area goes live on the next flush, the bounce on the one after
	Input.action_release("attack")
	var r: Dictionary = _player.readout()
	assert_signal_emitted(dummy, "hit", "the sector found the dummy")
	assert_lt(r.vel.y, -_player.stats.attack_pogo_power * 0.5, "bounced up, not still falling")
	assert_gt(r.vel.x, 6.0, "sideways speed survived the bounce")
	Input.action_release("jump")
	Input.action_release("move_right")
	Input.action_release("move_down")
	await wait_physics_frames(30)

func test_attack_hits_the_dummy_through_its_mask() -> void:
	var dummy: Node = _arena.get_node("Dummy")
	assert_eq(dummy.hp(), dummy.max_health, "the dummy starts untouched")
	watch_signals(dummy)
	Input.action_press("move_left")  # the target lies west of spawn, so aim explicitly
	await _capture(&"attack")
	await wait_physics_frames(4)
	assert_signal_emitted(dummy, "hit", "the sector found the dummy through its mask")

## The target is a drill dummy: it flashes and refills instead of dying, so a combo or a pogo
## chain can be repeated without the arena needing a reset. Nothing else may make it vanish.
func test_the_dummy_survives_a_lethal_hit() -> void:
	var dummy: Node = _arena.get_node("Dummy")
	dummy.take_damage(dummy.max_health * 2)
	assert_eq(dummy.hp(), dummy.max_health, "a lethal hit refills it rather than killing it")
	assert_true(dummy.visible, "and it stays on screen to be hit again")

## The crawler is the arena's one moving target, and its patrol is the only thing in the build that
## is neither movement nor damage, so it is checked here rather than in a unit: it has to stand on
## real stone, walk a full leg of its run, stop at the end of it, and come back. The frame budget is
## generous because the leg is 8 m at 2.2 m/s and the physics tick is the engine's, not this test's.
func test_crawler_walks_its_patrol_and_turns_at_the_end() -> void:
	await wait_physics_frames(30)
	var crawler: EnemyCrawler = _arena.get_node("Crawler")
	var visual: AnimatedSprite2D = crawler.get_node("Visuals")
	var start := crawler.global_position.x
	var rest_at := INF
	for i in 420:
		await wait_physics_frames(1)
		if visual.animation == &"rest":
			rest_at = crawler.global_position.x
			break
	assert_lt(crawler.global_position.x, start - 3.0, "it walked a leg of the patrol, not a twitch")
	assert_lt(absf(rest_at - crawler.patrol.x), 1.0,
			"and it rests at the end of the run, not mid-stride")
	await wait_physics_frames(int(crawler.rest_time * 60.0) + 30)
	assert_gt(crawler.global_position.x, rest_at + 0.5, "after the rest it walks back")
	assert_false(visual.flip_h, "facing the other way when it comes back")
