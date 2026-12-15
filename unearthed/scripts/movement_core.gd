class_name MovementCore
extends RefCounted
## Pure movement integrator: `PlayerController.cs` minus Unity. No nodes, no autoloads,
## no engine time — the caller passes `dt`, so this file is both the physics step and the
## unit-test surface. Every window is in seconds, never ticks, which is what makes the
## Unity (50 Hz) → Godot (60 Hz) port tick-rate invariant.
##
## `step()` order mirrors the original's load-bearing `// do not change order`:
## timers → ground/ceiling → wall stick → jump → horizontal → wall slide → gravity →
## dash/blast override. Horizontal is written before gravity so a jump impulse survives
## the tick it is set.

enum State { AIR, GROUNDED, STUCK }

## One tick's input, deadzoned and snapped by the caller.
class Frame:
	var move := Vector2.ZERO
	var jump_down := false
	var jump_held := false
	var dash_down := false
	var blast_down := false
	## Where verbs are pointed this tick: held input, or facing when nothing is held.
	var aim := Vector2.ZERO

## Ground/ceiling/wall reads for one tick. The prototype used CapsuleCasts; the port uses
## `test_move` sweeps (MOVEMENT.md §3): `is_on_floor()` alone is one tick late and cannot
## tell a left wall from a right one, and both the same-tick jump and the wall-jump
## direction depend on that.
class Probes:
	var ground := false
	var ceiling := false
	var left_wall := false
	var right_wall := false

var state := State.AIR
var vel := Vector2.ZERO
var facing := 1.0

## Blast/attack aim: a 4-way unit vector supplied by the caller by fixed priority over the
## keys held (down, then up, then left, then right; fallback: facing). Never a diagonal.
## Three predecessors were rejected by play-tests on 2026-12-13: the prototype's
## last-pressed-*axis* tracker froze aim onto stale axes, the combined held-vector turned
## every blast into a diagonal, and last-pressed *key* let a re-tapped run key steal a
## launched blast sideways. Dash is unaffected: it reads `last_h`, as the prototype's dash
## did (MOVEMENT.md §1 bug 3, dash clause).
var aim := Vector2(1.0, 0.0)
var last_h := 0.0

var coyote := 0.0
var buffer := 0.0
var ended_jump_early := false
## The current ascent belongs to a vertical launch — a blast or a pogo — rather than to the jump
## whose button was released, so the short-hop penalty must not be re-armed against it. Cleared
## once the rise is over.
var vertical_launch := false

var dash_ready := true
var dash_cd := 0.0
var dash_timer := 0.0
var dash_dir := Vector2.ZERO

var blast_ready := true
var blast_cd := 0.0
var blast_timer := 0.0
var blast_dir := Vector2.ZERO
var blast_mult := 1.0

## A pogo bounce the controller queued from a landed downward swing, in m/s; 0 = nothing
## pending. Queued rather than applied on the spot because the hit resolves mid-step (from
## inside `move_and_slide`), where a velocity written there is about to be overwritten.
var pogo_power := 0.0

var stamina := 0.0
var stuck_side := 0
var time_since_stuck := INF

## State changes since the last step; the controller turns these into signals and the
## debug rig turns them into log lines.
var events: Array[String] = []

func grounded() -> bool:
	return state == State.GROUNDED

func stuck() -> bool:
	return state == State.STUCK

## The prototype's `ApplyGravityCheck()` OR-chain, as one predicate: a dash or blast is
## replacing velocity outright right now, or the wall is holding us up.
func override_active() -> bool:
	return dash_timer > 0.0 or blast_timer > 0.0

func gravity_locked() -> bool:
	return override_active() or stuck()

func copy_from(o: MovementCore) -> void:
	state = o.state
	vel = o.vel
	facing = o.facing
	aim = o.aim
	last_h = o.last_h
	coyote = o.coyote
	buffer = o.buffer
	ended_jump_early = o.ended_jump_early
	vertical_launch = o.vertical_launch
	dash_ready = o.dash_ready
	dash_cd = o.dash_cd
	dash_timer = o.dash_timer
	dash_dir = o.dash_dir
	blast_ready = o.blast_ready
	blast_cd = o.blast_cd
	blast_timer = o.blast_timer
	blast_dir = o.blast_dir
	blast_mult = o.blast_mult
	pogo_power = o.pogo_power
	stamina = o.stamina
	stuck_side = o.stuck_side
	time_since_stuck = o.time_since_stuck

func _to_state(next: State) -> void:
	if state == next:
		return
	if next == State.GROUNDED:
		events.append("landed")
	elif state == State.GROUNDED:
		events.append("left_ground")
	if state == State.STUCK and next != State.STUCK:
		events.append("unstuck")  # includes landing while clinging
	if next == State.STUCK:
		events.append("stuck")
	state = next

func step(input: Frame, probes: Probes, s: PlayerStats, dt: float) -> void:
	events.clear()
	dash_cd = maxf(0.0, dash_cd - dt)
	blast_cd = maxf(0.0, blast_cd - dt)
	coyote = maxf(0.0, coyote - dt)
	buffer = maxf(0.0, buffer - dt)
	dash_timer = maxf(0.0, dash_timer - dt)
	blast_timer = maxf(0.0, blast_timer - dt)
	time_since_stuck += dt
	aim = input.aim if input.aim != Vector2.ZERO else Vector2(facing, 0.0)
	if input.jump_down:
		buffer = s.jump_buffer

	_check_ground(probes, s)
	_check_ceiling(probes)
	_check_stick(probes, s, dt)
	# After the stick check, so a blast reads this tick's wall state for its multiplier.
	if input.dash_down:
		_try_dash(s)
	if input.blast_down:
		_try_blast(s)
	_handle_jump(input, s)
	_handle_horizontal(input, s, dt)
	_handle_wall_slide(s)
	_handle_gravity(s, dt)
	if pogo_power > 0.0:
		_try_pogo(s)
	_handle_override(s)

	# Wall is a reset surface, as in the prototype — but not while an override is still
	# running, or clinging refills the verb every tick and the cooldown means nothing.
	# The prototype gets this right by refilling only in its not-dashing branch.
	if not override_active() and (grounded() or stuck()):
		dash_ready = true
		blast_ready = true
		if grounded():
			stamina = s.wall_stamina
	# Once the body is no longer rising there is no ascent left to tax, and the next one will
	# begin with its own verb's claim on it.
	if vel.y >= 0.0:
		vertical_launch = false

## Entry is gated on not rising, so a jump impulse is never cancelled by the floor probe
## on the frame it fires. Landing clears the early-release penalty. Vertical signs are
## Godot's: +y is down, so rising is negative. The ported tunables stay positive and are
## applied with whichever sign this convention needs.
func _check_ground(probes: Probes, s: PlayerStats) -> void:
	if state == State.GROUNDED:
		if not probes.ground:
			_to_state(State.AIR)
			coyote = s.coyote_time
	elif probes.ground and vel.y >= 0.0:
		_to_state(State.GROUNDED)
		ended_jump_early = false

func _check_ceiling(probes: Probes) -> void:
	if probes.ceiling:
		vel.y = maxf(0.0, vel.y)

## Wall stick: engages only while airborne, not rising (`vel.y >= 0`) and with stamina
## left (§8.3). Auto-engages without a direction held, as in the prototype. An active
## dash or blast does not re-engage it, which is what lets a wall blast be an escape.
func _check_stick(probes: Probes, s: PlayerStats, dt: float) -> void:
	var side := 0
	if state != State.GROUNDED and vel.y >= 0.0 and stamina > 0.0 and not override_active():
		if probes.left_wall:
			side = -1
		elif probes.right_wall:
			side = 1
	if side != 0:
		if not stuck():
			time_since_stuck = 0.0
		_to_state(State.STUCK)
		stuck_side = side
		stamina = maxf(0.0, stamina - dt)
	else:
		stuck_side = 0
		if stuck():
			_to_state(State.AIR)

## A released jump in ascent is a short hop: the fall penalty is armed, and clearing it
## on landing is what stops the penalty sticking to the next jump.
func _handle_jump(input: Frame, s: PlayerStats) -> void:
	if not stuck() and not grounded() and not input.jump_held and vel.y < 0.0 \
			and not vertical_launch:
		ended_jump_early = true
	if buffer <= 0.0:
		return
	if not (grounded() or coyote > 0.0 or stuck()):
		return
	vel.y = -s.jump_power
	if stuck():
		# Wall on the left (side -1) pushes right (+).
		vel.x = -float(stuck_side) * s.jump_from_wall_power
		stuck_side = 0
		_to_state(State.AIR)
	buffer = 0.0
	coyote = 0.0
	ended_jump_early = false
	events.append("jumped")

func _handle_horizontal(input: Frame, s: PlayerStats, dt: float) -> void:
	if input.move.x == 0.0:
		var decel := s.air_deceleration if not grounded() else s.ground_deceleration
		vel.x = move_toward(vel.x, 0.0, decel * dt)
	else:
		vel.x = move_toward(vel.x, input.move.x * s.max_speed, s.acceleration * dt)

func _handle_wall_slide(s: PlayerStats) -> void:
	if stuck():
		vel.y = s.wall_slide_speed

func _handle_gravity(s: PlayerStats, dt: float) -> void:
	if gravity_locked():
		return
	if grounded():
		if vel.y >= 0.0:
			vel.y = s.grounding_force  # downward press, for slopes
		return
	var gravity := s.fall_acceleration
	if ended_jump_early and vel.y < 0.0:
		gravity *= s.jump_end_early_gravity_modifier
	vel.y = move_toward(vel.y, s.max_fall_speed, gravity * dt)

## The two overrides are mutually exclusive by construction: starting one zeroes the other's
## timer, so the newer verb always owns velocity on its own axis instead of being rewritten
## out of existence by a dash window that has already spent the blast's cooldown.
##
## Dash replaces velocity outright. Blast replaces only its **launch axis**; the
## perpendicular component survives, so a down-blast at full sprint keeps the sprint
## (play-test 2026-12-13: writing the whole vector stole sideways momentum, which forced
## players to stop running to blast). Blast launches *opposite* the direction blasted, so
## blasting the floor or the wall is the launch; into a clinging wall gets
## `blast_wall_multiplier`, up/down while clinging gets 0 (MOVEMENT.md §1).
func _handle_override(s: PlayerStats) -> void:
	if dash_timer > 0.0:
		vel = dash_dir.normalized() * s.dash_speed
	elif blast_timer > 0.0:
		var launch := -blast_dir * s.blast_speed * blast_mult
		if absf(blast_dir.x) > absf(blast_dir.y):
			vel.x = launch.x
		else:
			vel.y = launch.y

## Pogo: a downward swing that landed on something below the player hands the vertical axis
## back. Vertical only — sideways velocity survives verbatim, exactly as in a blast launch, so
## a pogo chain carries the run with it. It clears the other override timers because it is the
## newer verb: without that, a dash or blast still in flight rewrites the whole vector next
## tick and the bounce disappears (the bug that made blast launches inconsistent). Refused
## while grounded: the floor owns the vertical axis there, and a bounce that cannot be felt
## would still have armed the state.
func _try_pogo(s: PlayerStats) -> void:
	if grounded():
		pogo_power = 0.0
		return
	dash_timer = 0.0
	blast_timer = 0.0
	vel.y = -pogo_power
	ended_jump_early = false
	vertical_launch = true
	pogo_power = 0.0
	events.append("pogo")

func _try_dash(s: PlayerStats) -> void:
	if not dash_ready or dash_cd > 0.0:
		return
	blast_timer = 0.0  # a newer override replaces the live one (see `_handle_override`)
	dash_dir = Vector2(last_h, 0.0)
	if dash_dir == Vector2.ZERO:
		dash_dir = Vector2(facing, 0.0)
	dash_timer = s.dash_duration
	dash_cd = s.dash_duration + s.dash_cooldown
	dash_ready = false
	events.append("dash")

func _try_blast(s: PlayerStats) -> void:
	if not blast_ready or blast_cd > 0.0:
		return
	dash_timer = 0.0  # a newer override replaces the live one (see `_handle_override`)
	# A blast is a fresh vertical verb, so it sheds the short-hop penalty the way a pogo does.
	# Without this, releasing jump a tenth of a second early leaves the penalty armed and the
	# launch is fought by gravity ×3 the moment the 0.05 s blast window closes: a blast pressed
	# on the way up rose full height, one at the apex rose far less, which players read as the
	# blast "losing momentum". The launch already overwrites `vel.y`, so downward motion was
	# never the cause — the leftover penalty was.
	ended_jump_early = false
	blast_dir = aim.normalized()  # `aim` already falls back to facing; never zero
	if (blast_dir.x > 0.0 and stuck_side == 1) or (blast_dir.x < 0.0 and stuck_side == -1):
		blast_mult = s.blast_wall_multiplier
	elif stuck() and blast_dir.y != 0.0:
		blast_mult = 0.0
	else:
		blast_mult = 1.0
	blast_timer = s.blast_duration
	blast_cd = s.blast_duration + s.blast_cooldown
	blast_ready = false
	# A launch up or down owns the vertical axis, so the ascent from here on is the blast's and
	# the jump's early-release penalty stops applying to it (see `vertical_launch`).
	if absf(blast_dir.y) >= absf(blast_dir.x):
		vertical_launch = true
	events.append("blast")
