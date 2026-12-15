extends GutTest
## M0 movement, unit tier (TESTING.md): the pure integrator driven tick by tick with fake
## probes, so windows, arcs and the state table are asserted without a scene, a renderer or
## a human. Asserts behaviour *around* the tunables, never the tuned values themselves, so
## retuning in the inspector cannot rot these.

const DT := 1.0 / 60.0

var _stats: PlayerStats

func before_each() -> void:
	_stats = load("res://resources/player_stats_default.tres").duplicate(true)

func _grounded_probes(ground := true, left := false, right := false, ceiling := false) -> MovementCore.Probes:
	var p := MovementCore.Probes.new()
	p.ground = ground
	p.left_wall = left
	p.right_wall = right
	p.ceiling = ceiling
	return p

func _idle_frame() -> MovementCore.Frame:
	var f := MovementCore.Frame.new()
	f.jump_held = true
	return f

## Runs `core` on flat ground until its state stops changing.
func _settle(core: MovementCore, seconds := 0.2) -> void:
	for i in int(seconds / DT):
		core.step(_idle_frame(), _grounded_probes(), _stats, DT)

func _make_grounded(core: MovementCore) -> void:
	core.state = MovementCore.State.GROUNDED
	core.vel = Vector2.ZERO
	_settle(core)

# ---------------------------------------------------------------- P1 locomotion

func test_running_clamps_to_max_speed() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	var f := _idle_frame()
	f.move = Vector2(1, 0)
	for i in 120:
		core.step(f, _grounded_probes(), _stats, DT)
	assert_eq(core.vel.x, _stats.max_speed, "held input converges on max speed")
	assert_lt(core.vel.x, _stats.max_speed + 0.001, "never exceeds the cap")

func test_braking_stops_within_one_frame_of_the_expected_time() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	core.vel.x = _stats.max_speed
	var elapsed := 0.0
	var f := _idle_frame()
	while core.vel.x > 0.0 and elapsed < 2.0:
		core.step(f, _grounded_probes(), _stats, DT)
		elapsed += DT
	var expected := _stats.max_speed / _stats.ground_deceleration
	assert_almost_eq(elapsed, expected, DT * 2.0, "stop time follows deceleration")

func test_air_control_uses_air_deceleration() -> void:
	var core := MovementCore.new()
	core.state = MovementCore.State.AIR
	core.vel = Vector2(_stats.max_speed, 0)
	var f := _idle_frame()
	core.step(f, _grounded_probes(false), _stats, DT)
	var expected := _stats.max_speed - _stats.air_deceleration * DT
	assert_almost_eq(core.vel.x, expected, 0.001, "air braking rate is air_deceleration")

# ---------------------------------------------------------------- P1 jump

func test_jump_ignores_gravity_on_the_tick_it_fires() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	var f := _idle_frame()
	f.jump_down = true
	core.step(f, _grounded_probes(), _stats, DT)
	assert_true("jumped" in core.events, "jump fires")
	assert_eq(core.vel.y, -_stats.jump_power, "impulse survives gravity on its own tick")

func test_apex_matches_the_ported_profile() -> void:
	var arc := _jump_arc(5.0)
	# The table says v^2 / 2g = 4.69 m. A left-Riemann sum overestimates that by half a
	# tick of travel (v0 * dt / 2 = 0.28 m, 6%), so the band is the discretisation error
	# plus a little: tight enough to catch a lost impulse or a wrong gravity multiplier.
	var expected := _stats.jump_power * _stats.jump_power / (2.0 * _stats.fall_acceleration)
	assert_almost_eq(arc.height, expected, expected * 0.10, "apex height is v^2 / 2g")
	assert_lt(arc.time, 0.5, "apex under half a second keeps the arc snappy")

func test_releasing_jump_early_shortens_the_arc() -> void:
	var held := _jump_arc(5.0)
	var tapped := _jump_arc(0.0)
	assert_gt(held.height, tapped.height, "a released jump must be lower")
	assert_lt(tapped.height / held.height, 0.75, "and meaningfully lower")

## Jump height and time-to-apex, holding jump for `hold_time` seconds.
func _jump_arc(hold_time: float) -> Dictionary:
	var core := MovementCore.new()
	_make_grounded(core)
	var f := _idle_frame()
	f.jump_down = true
	core.step(f, _grounded_probes(), _stats, DT)
	var height := 0.0
	var elapsed := 0.0
	f.jump_down = false
	while core.vel.y < 0.0:
		f.jump_held = elapsed < hold_time
		height += -core.vel.y * DT
		elapsed += DT
		core.step(f, _grounded_probes(false), _stats, DT)
	return {"height": height, "time": elapsed}

func test_ceiling_clamp_does_not_cost_the_jump() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	var f := _idle_frame()
	f.jump_down = true
	core.step(f, _grounded_probes(), _stats, DT)
	f.jump_down = false  # one press; a held press must not re-jump the next tick
	core.step(f, _grounded_probes(false, false, false, true), _stats, DT)
	# Clamped to zero, then gravity has one tick to bite: the clamp is proven by the
	# velocity being near zero rather than near the full jump impulse.
	assert_lt(absf(core.vel.y), _stats.fall_acceleration * DT * 1.5, "the ceiling killed the rise")
	assert_gt(core.vel.y, 0.0, "and it is already falling again")
	assert_true(not core.ended_jump_early, "a clipped ceiling must not arm the fall penalty")

# ---------------------------------------------------------------- windows

func test_coyote_window_opens_then_closes() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	core.step(_idle_frame(), _grounded_probes(false), _stats, DT)  # walk off the edge
	assert_true("left_ground" in core.events, "leaving the ground is logged")
	var f := _idle_frame()
	f.jump_down = true
	for i in int((_stats.coyote_time - DT * 2.0) / DT):
		core.step(_idle_frame(), _grounded_probes(false), _stats, DT)
	core.step(f, _grounded_probes(false), _stats, DT)
	assert_true("jumped" in core.events, "a jump inside coyote time works")

func test_jump_outside_coyote_time_does_nothing() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	var air := _idle_frame()
	core.step(air, _grounded_probes(false), _stats, DT)
	for i in int((_stats.coyote_time + 0.02) / DT):
		core.step(_idle_frame(), _grounded_probes(false), _stats, DT)
	var f := _idle_frame()
	f.jump_down = true
	core.step(f, _grounded_probes(false), _stats, DT)
	assert_true("jumped" not in core.events, "coyote expired")

func test_buffered_jump_fires_the_tick_ground_returns() -> void:
	var core := MovementCore.new()
	core.state = MovementCore.State.AIR
	core.vel = Vector2(0, 5)
	var f := _idle_frame()
	f.jump_down = true
	core.step(f, _grounded_probes(false), _stats, DT)  # press mid-air, no ground
	assert_true("jumped" not in core.events, "no ground, no jump")
	var held := _idle_frame()
	core.step(held, _grounded_probes(), _stats, DT)  # land within the buffer
	assert_true("jumped" in core.events, "the buffered press fires on landing")

func test_buffer_expires_before_landing() -> void:
	var core := MovementCore.new()
	core.state = MovementCore.State.AIR
	core.vel = Vector2(0, 5)
	var f := _idle_frame()
	f.jump_down = true
	core.step(f, _grounded_probes(false), _stats, DT)
	for i in int((_stats.jump_buffer + 0.02) / DT):
		core.step(_idle_frame(), _grounded_probes(false), _stats, DT)
	core.step(_idle_frame(), _grounded_probes(), _stats, DT)
	assert_true("jumped" not in core.events, "a stale buffer is dropped")
	assert_true("landed" in core.events, "but the landing itself is still reported")

# ---------------------------------------------------------------- P2 wall stick

func test_stick_engages_only_while_descending() -> void:
	var core := MovementCore.new()
	core.state = MovementCore.State.AIR
	core.stamina = _stats.wall_stamina
	core.vel = Vector2(0, -5)  # rising
	core.step(_idle_frame(), _grounded_probes(false, false, true), _stats, DT)
	assert_true(not core.stuck(), "never sticks while rising")
	core.vel = Vector2(0, 2)  # falling
	core.step(_idle_frame(), _grounded_probes(false, false, true), _stats, DT)
	assert_true(core.stuck(), "sticks once descending")
	assert_eq(core.stuck_side, 1, "right wall is side +1")
	assert_eq(core.vel.y, _stats.wall_slide_speed, "cling holds a fixed slide, gravity off")
	assert_true(core.gravity_locked(), "cling suppresses gravity")

func test_stamina_runs_out_and_refills_on_landing() -> void:
	var core := MovementCore.new()
	core.state = MovementCore.State.AIR
	core.stamina = _stats.wall_stamina
	core.vel = Vector2(0, 1)
	var wall := _grounded_probes(false, false, true)
	var ticks := int(_stats.wall_stamina / DT) + 2
	for i in ticks:
		core.step(_idle_frame(), wall, _stats, DT)
	assert_true(not core.stuck(), "out of stamina, so you slide off")
	core.state = MovementCore.State.AIR
	core.vel = Vector2(0, 1)
	core.step(_idle_frame(), _grounded_probes(), _stats, DT)
	assert_eq(core.stamina, _stats.wall_stamina, "landing refills the bar")

func test_wall_jump_pushes_away_from_the_wall() -> void:
	for side in [-1, 1]:
		var core := MovementCore.new()
		core.state = MovementCore.State.STUCK
		core.stuck_side = side
		core.stamina = _stats.wall_stamina
		core.vel = Vector2(0, _stats.wall_slide_speed)
		var f := _idle_frame()
		f.jump_down = true
		core.step(f, _grounded_probes(false, side == -1, side == 1), _stats, DT)
		assert_eq(signf(core.vel.x), -signf(float(side)), "pushed away from the wall")
		# A wall jump leaves the wall, so gravity and air drag already bite on its own tick —
		# as they do in the prototype, where a wall jump likewise loses one tick of both. A
		# grounded jump keeps the full impulse because its gravity branch only clamps
		# downward velocity. Asserting the deduction is the point: losing more means the
		# impulse is being written in the wrong place.
		assert_almost_eq(core.vel.y, -(_stats.jump_power - _stats.fall_acceleration * DT), 0.001,
			"wall jump height is the full impulse less one tick of gravity")
		assert_almost_eq(absf(core.vel.x), _stats.jump_from_wall_power - _stats.air_deceleration * DT, 0.001,
			"push-off speed is the ported value less one tick of air drag")

# ---------------------------------------------------------------- P3 dash and blast

func test_dash_replaces_velocity_and_cooldowns() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	core.last_h = -1.0
	var f := _idle_frame()
	f.dash_down = true
	core.step(f, _grounded_probes(), _stats, DT)
	assert_true("dash" in core.events, "dash starts")
	assert_eq(core.vel.x, -_stats.dash_speed, "dash sets velocity outright, ignoring gravity")
	# Two extra ticks: the cooldown is not an exact multiple of the timestep.
	for i in int((_stats.dash_duration + _stats.dash_cooldown) / DT) + 2:
		core.step(_idle_frame(), _grounded_probes(), _stats, DT)
	assert_true(core.dash_ready and core.dash_cd <= 0.0, "ready again after duration + cooldown")

func test_dash_ignores_vertical_input() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	core.last_h = 1.0
	var f := _idle_frame()
	f.aim = Vector2(0, -1)  # vertical held while dashing
	f.dash_down = true
	core.step(f, _grounded_probes(), _stats, DT)
	assert_eq(core.vel, Vector2(_stats.dash_speed, 0), "dash reads horizontal only")

func test_blast_launches_opposite_and_refills_on_ground() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	var f := _idle_frame()
	f.aim = Vector2(0, 1)  # holding down: blasting the floor
	f.blast_down = true
	core.step(f, _grounded_probes(), _stats, DT)
	assert_eq(core.vel.y, -_stats.blast_speed, "blasting down launches you up")
	for i in int((_stats.blast_duration + _stats.blast_cooldown) / DT) + 2:
		core.step(_idle_frame(), _grounded_probes(), _stats, DT)
	assert_true(core.blast_ready, "blast ready after cooldown")

## The play-test bug of 2026-12-13, kept as the regression: the prototype aimed blasts with
## a last-pressed-axis tracker, so a jump press earlier in the flight froze the aim
## vertical and a later blast launched the player down instead of backwards. Aim must be
## what is held *when the blast fires*, nothing else.
func test_blast_aims_against_held_input_not_earlier_presses() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	var rise := _idle_frame()
	rise.move = Vector2(1, 0)
	rise.aim = Vector2(1, 0)
	rise.jump_down = true
	core.step(rise, _grounded_probes(), _stats, DT)  # jump while holding right
	var air := _idle_frame()
	air.move = Vector2(1, 0)
	air.aim = Vector2(1, 0)  # jump released, right still held
	for i in 10:
		core.step(air, _grounded_probes(false), _stats, DT)
	var rise_before_blast: float = core.vel.y  # mid-flight, still rising
	air.blast_down = true
	core.step(air, _grounded_probes(false), _stats, DT)
	assert_eq(core.blast_dir, Vector2(1, 0), "aimed at the held direction")
	assert_eq(core.vel.x, -_stats.blast_speed, "propelled left, opposite the right held")
	# The blast replaces only its launch axis: the jump's vertical velocity survives
	# untouched — exactly, not approximately (play-test 2026-12-13: the old rule zeroed it).
	assert_eq(core.vel.y, rise_before_blast, "a horizontal blast never touches vertical")

## The other half of the same play-test: blast-down at full sprint must launch straight up
## *keeping the sprint*. The old rule wrote the whole velocity vector, so blasting while
## running dragged sideways speed toward zero and forced players to stop running to blast.
func test_down_blast_keeps_horizontal_momentum() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	var run := _idle_frame()
	run.move = Vector2(1, 0)
	for i in 60:
		core.step(run, _grounded_probes(), _stats, DT)  # reach max speed on the ground
	assert_almost_eq(core.vel.x, _stats.max_speed, 0.01, "sprinting first")
	var aim_down := _idle_frame()
	aim_down.move = Vector2(1, 0)
	aim_down.aim = Vector2(0, 1)  # right still held, but down was the last key pressed
	aim_down.blast_down = true
	core.step(aim_down, _grounded_probes(), _stats, DT)
	assert_eq(core.vel.y, -_stats.blast_speed, "launched straight up")
	assert_eq(core.vel.x, _stats.max_speed, "the sprint is untouched by a vertical blast")

func test_blast_direction_is_resolved_before_use() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	core.facing = -1.0
	var f := _idle_frame()
	f.blast_down = true  # nothing held
	core.step(f, _grounded_probes(), _stats, DT)
	assert_eq(core.blast_dir, Vector2(-1, 0), "no input falls back to facing")
	assert_eq(core.blast_mult, 1.0, "and never a zero multiplier (prototype bug 1.1)")

## The other half of the 2026-12-13 "blast upward momentum is inconsistent" report: a blast
## pressed while the dash window is still open fired, spent its 0.4 s cooldown, and produced
## **zero** rise — `_handle_override`'s dash branch rewrote the whole vector every tick for
## the dash's remaining 5 ticks. Measured before the fix: 0.000 m of rise for a blast 0-4
## ticks after a dash, 3.87 m from 5 ticks. A newer verb now takes the tick over.
func test_blast_cancels_a_live_dash() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	core.last_h = 1.0
	var dash := _idle_frame()
	dash.dash_down = true
	core.step(dash, _grounded_probes(), _stats, DT)
	var blast := _idle_frame()
	blast.aim = Vector2(0, 1)
	blast.blast_down = true
	core.step(blast, _grounded_probes(), _stats, DT)
	assert_true("blast" in core.events, "the blast fires inside the dash window")
	assert_eq(core.vel.y, -_stats.blast_speed, "and its launch owns the tick")
	assert_eq(core.dash_timer, 0.0, "the dash hands over instead of overwriting it")

## Play-test 2026-12-15, the "blast height is variable" half: a down-blast pressed after the jump
## button was released rose much less than one pressed while it was still held, because the
## short-hop penalty stayed armed and fought the launch. A blast is a fresh vertical verb, so it
## sheds that penalty, and its own rise is then a constant — as much a property of the launch as the
## dash's length is. One of these delays is pressed past the apex, so falling speed is present and
## the blast cannot be the thing merely cancelling it.
func test_down_blast_rises_the_same_whenever_it_is_pressed() -> void:
	var rises: Array[float] = []
	for delay in [0.0, 0.12, 0.24, 0.4]:
		rises.append(_blast_rise(delay))
	assert_almost_eq(rises.max(), rises.min(), 0.05,
			"the same blast rises the same height at any point in the arc")
	# Not merely self-consistent: the rise must clear the arc the launch alone implies, which is
	# what the carried-over penalty used to deny it. (The held launch window puts the real rise
	# above that floor; only the floor matters here, since it is what the bug fell short of.)
	var arc := _stats.blast_speed * _stats.blast_speed / (2.0 * _stats.fall_acceleration)
	assert_gt(rises.min(), arc, "the blast climbs at least its own v^2/2g, penalty or no penalty")

## Apex height above the blast point, for a down-blast `delay` seconds into a *tapped* jump.
func _blast_rise(delay: float) -> float:
	var core := MovementCore.new()
	_make_grounded(core)
	var f := _idle_frame()
	f.jump_down = true
	core.step(f, _grounded_probes(), _stats, DT)
	f.jump_down = false
	f.jump_held = false  # a tap: from here the short-hop penalty is armed
	var height := 0.0
	var apex := 0.0
	var at_blast := 0.0
	var fired := false
	var t := 0.0
	for i in 60:
		if not fired and t >= delay:  # one press, and the baseline is the height it fired from
			f.blast_down = true
			f.aim = Vector2(0, 1)
			at_blast = height
		core.step(f, _grounded_probes(false), _stats, DT)
		height += -core.vel.y * DT
		if f.blast_down:
			f.blast_down = false
			f.aim = Vector2.ZERO
			fired = true
		if fired:
			apex = maxf(apex, height - at_blast)
		t += DT
	return apex

## Pogo: a queued bounce replaces the vertical axis only, so the sideways speed the player
## arrived with survives verbatim — the same rule the blast launch follows.
func test_pogo_bounces_up_and_keeps_sideways_speed() -> void:
	var core := MovementCore.new()
	core.state = MovementCore.State.AIR
	core.vel = Vector2(_stats.max_speed, 6.0)  # airborne, falling, at full run speed
	core.pogo_power = _stats.attack_pogo_power
	core.step(_idle_frame(), _grounded_probes(false), _stats, DT)
	assert_true("pogo" in core.events, "the bounce is reported")
	assert_eq(core.vel.y, -_stats.attack_pogo_power, "vertical is replaced outright")
	# Nothing above-cap was written to x: the tick's only horizontal change is the air drag
	# every airborne tick pays, so the bounce demonstrably touched the vertical axis alone.
	assert_almost_eq(core.vel.x, _stats.max_speed - _stats.air_deceleration * DT, 0.001,
		"sideways is untouched by the bounce")
	assert_eq(core.pogo_power, 0.0, "and the request is consumed")

## The bounce is the newest override, so it must win against a dash or blast still in flight.
## Both verbs used to be swallowed exactly this way (the dash branch of `_handle_override`
## rewrote the whole vector), which is why the pogo clears their timers rather than racing them.
func test_pogo_overrides_a_live_dash_and_blast() -> void:
	for prior in ["dash", "blast"]:
		var core := MovementCore.new()
		_make_grounded(core)
		core.last_h = 1.0
		var trigger := _idle_frame()
		trigger.aim = Vector2(1, 0)
		if prior == "dash":
			trigger.dash_down = true
		else:
			trigger.blast_down = true
		core.step(trigger, _grounded_probes(), _stats, DT)
		assert_true(core.dash_timer > 0.0 or core.blast_timer > 0.0, "%s is live" % prior)
		core.state = MovementCore.State.AIR
		core.vel = Vector2(0, 6.0)
		core.pogo_power = _stats.attack_pogo_power
		core.step(_idle_frame(), _grounded_probes(false), _stats, DT)
		assert_eq(core.vel.y, -_stats.attack_pogo_power, "pogo wins over a live %s" % prior)

## No bounce while grounded: the floor owns the vertical axis, and a bounce the player cannot
## feel must not be spent either.
func test_pogo_does_nothing_while_grounded() -> void:
	var core := MovementCore.new()
	_make_grounded(core)
	core.pogo_power = _stats.attack_pogo_power
	core.step(_idle_frame(), _grounded_probes(), _stats, DT)
	assert_almost_eq(core.vel.y, _stats.grounding_force, 0.001, "still just pressed to the floor")
	assert_true("pogo" not in core.events, "and the request is dropped, not queued")

func test_wall_blast_multipliers() -> void:
	# Into the clinging wall: boosted.
	var into := _stuck_core()
	var f := _idle_frame()
	f.blast_down = true
	f.aim = Vector2(1, 0)  # holding into the clinging wall
	into.step(f, _grounded_probes(false, false, true), _stats, DT)
	assert_eq(into.blast_mult, _stats.blast_wall_multiplier, "blasting into the wall boosts")

	# Up or down while clinging: nothing.
	var vertical := _stuck_core()
	var vf := _idle_frame()
	vf.blast_down = true
	vf.aim = Vector2(0, -1)
	vertical.step(vf, _grounded_probes(false, false, true), _stats, DT)
	assert_eq(vertical.blast_mult, 0.0, "vertical blast while stuck is a no-op")

func _stuck_core() -> MovementCore:
	var core := MovementCore.new()
	core.state = MovementCore.State.STUCK
	core.stuck_side = 1
	core.stamina = _stats.wall_stamina
	core.vel = Vector2(0, _stats.wall_slide_speed)
	core.blast_ready = true
	return core

# ---------------------------------------------------------------- port invariants

func test_windows_are_tick_rate_invariant() -> void:
	# The Unity prototype counted grace in ticks at 50 Hz; the port counts seconds.
	# The same coyote window must therefore open at 60 Hz and at 50 Hz.
	for dt in [1.0 / 60.0, 1.0 / 50.0]:
		var core := MovementCore.new()
		core.state = MovementCore.State.GROUNDED
		core.vel = Vector2.ZERO
		core.step(_idle_frame(), _grounded_probes(false), _stats, dt)  # leave the ground
		var f := _idle_frame()
		f.jump_down = true
		core.step(f, _grounded_probes(false), _stats, dt)
		assert_true("jumped" in core.events, "coyote jump at %d Hz" % int(1.0 / dt))

func test_state_table_is_total() -> void:
	# Every transition the plan lists, driven in order, with the log proving it.
	var core := MovementCore.new()
	_make_grounded(core)
	core.step(_idle_frame(), _grounded_probes(false), _stats, DT)
	assert_eq(core.state, MovementCore.State.AIR, "ground -> air on walking off a ledge")
	core.step(_idle_frame(), _grounded_probes(), _stats, DT)
	assert_eq(core.state, MovementCore.State.GROUNDED, "air -> ground on landing")
	# A wall cannot be clung to from a grounded state, so leave the ground first.
	core.step(_idle_frame(), _grounded_probes(false), _stats, DT)
	core.stamina = _stats.wall_stamina
	core.step(_idle_frame(), _grounded_probes(false, true, false), _stats, DT)
	assert_eq(core.state, MovementCore.State.STUCK, "air -> stick")
	var f := _idle_frame()
	f.jump_down = true
	core.step(f, _grounded_probes(false, true, false), _stats, DT)
	assert_eq(core.state, MovementCore.State.AIR, "stick -> air on wall jump")
