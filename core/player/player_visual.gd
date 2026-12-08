class_name PlayerVisual
extends Node2D
## Placeholder player drawn in code: torso, head, tied hands, and two
## procedural legs solved with two-bone IK.
##
## It only reads the Player's state and never changes it, so replacing this with
## sprites later doesn't touch gameplay.
##
## Everything is in the Player's local space, origin at the feet, +y down.
## The game renders at 480x270, so these 1-2 px lines come out as real pixels.
##
## Footing is shown on the character itself, not in a HUD corner:
##   * pips above the head (filled = footing left), flashing when it refills
##   * legs turn red when you're in the air with no footing left
##   * stumble / faceplant / flail each have their own pose
##
## Milestone 5 adds:
##   * squash & stretch: squash(Vector2) sets this node's scale for an instant, and a
##     spring brings it back to 1 with a little wobble. This node sits at the
##     player's feet, so scaling it squashes toward the floor, as it should.
##   * afterimages: every body line and box drawn is also recorded, so
##     PlayerAfterimages can copy the exact silhouette of this frame.

const THIGH := 6.0
const SHIN := 6.0
const LEG_LENGTH := THIGH + SHIN

const COLOR_BODY := Color("e8e4dc")
const COLOR_HEAD := Color("f2efe9")
const COLOR_ROPE := Color("e0434d")
const COLOR_LEG_FRONT := Color("d8d2c6")
const COLOR_LEG_BACK := Color("8d8a96")
const COLOR_FOOT := Color("ffffff")
const COLOR_SMEAR := Color(1.0, 1.0, 1.0, 0.55)
const COLOR_PIP_FULL := Color("7fe8ff")
const COLOR_PIP_EMPTY := Color("3a3d55")
const COLOR_SPENT := Color("e0434d")

## How fast idle feet follow their targets (higher = snappier).
@export var foot_follow_speed: float = 30.0
## Stride length (px of movement per full run cycle).
@export var stride: float = 22.0
@export var step_height: float = 3.0
## The last part of a faceplant (0-1) spent getting back up.
@export_range(0.0, 1.0) var get_up_portion: float = 0.35
## Squash & stretch spring. Lower damping = more wobble.
@export var squash_stiffness: float = 900.0
@export var squash_damping: float = 20.0

@onready var player: Player = owner as Player

## Smoothed foot positions, relative to the hip.
var _feet: Array[Vector2] = [Vector2(-2, LEG_LENGTH - 1), Vector2(2, LEG_LENGTH - 1)]
var _run_phase: float = 0.0
var _pip_alpha: float = 0.0
var _pip_flash: float = 0.0
var _last_footing: int = -1
var _scale_vel: Vector2 = Vector2.ZERO
## What _draw drew this frame, for afterimages: [from, to, width] lines and Rect2 boxes.
var _ghost_lines: Array = []
var _ghost_boxes: Array[Rect2] = []


func _ready() -> void:
	if player:
		player.footing_changed.connect(_on_footing_changed)


func _on_footing_changed(footing: int, _max_footing: int) -> void:
	if _last_footing >= 0 and footing > _last_footing:
		_pip_flash = 1.0  # refilled: flash the pips
	_last_footing = footing


func _process(delta: float) -> void:
	if player == null:
		return
	_update_feet(delta)
	_update_pips(delta)
	_update_squash(delta)
	queue_redraw()


# --- Squash & stretch --------------------------------------------------------------------

## Squash or stretch right now, e.g. Vector2(1.3, 0.75) = flattened by a landing,
## Vector2(0.8, 1.25) = stretched by a jump. Springs back to normal by itself.
func squash(amount: Vector2) -> void:
	if not Juice.enabled:
		return
	scale = amount
	_scale_vel = Vector2.ZERO


func _update_squash(delta: float) -> void:
	if delta <= 0.0:
		return  # hitstop: hold the pose, which sells the impact
	var accel := (Vector2.ONE - scale) * squash_stiffness - _scale_vel * squash_damping
	_scale_vel += accel * delta
	scale += _scale_vel * delta
	if (scale - Vector2.ONE).length() < 0.005 and _scale_vel.length() < 0.05:
		scale = Vector2.ONE
		_scale_vel = Vector2.ZERO


## The silhouette drawn this frame, in global coordinates, for an afterimage:
## {"lines": [[from, to, width], ...], "boxes": [PackedVector2Array (4 corners), ...]}
func capture_silhouette() -> Dictionary:
	var xf := get_global_transform()
	var lines: Array = []
	for l in _ghost_lines:
		lines.append([xf * (l[0] as Vector2), xf * (l[1] as Vector2), l[2]])
	var boxes: Array = []
	for r in _ghost_boxes:
		boxes.append(PackedVector2Array([xf * r.position, xf * Vector2(r.end.x, r.position.y),
				xf * r.end, xf * Vector2(r.position.x, r.end.y)]))
	return {"lines": lines, "boxes": boxes}


## draw_line / draw_rect that also remember the shape for afterimages.
func _line(from: Vector2, to: Vector2, color: Color, width: float) -> void:
	draw_line(from, to, color, width)
	_ghost_lines.append([from, to, width])


func _box(rect: Rect2, color: Color) -> void:
	draw_rect(rect, color)
	_ghost_boxes.append(rect)


# --- Pose ---------------------------------------------------------------------------

## 0 = standing, 1 = flat on your face. Blends back to 0 while getting up.
func _lying_amount() -> float:
	if player.body_state == Player.Body.DEAD:
		return 1.0
	if player.body_state != Player.Body.FACEPLANT:
		return 0.0
	var t := player.get_body_state_progress()
	var get_up_start := 1.0 - get_up_portion
	return 1.0 - smoothstep(get_up_start, 1.0, t)


## Hip and shoulder positions for the current state.
func _pose() -> Array[Vector2]:
	var f := float(player.facing)
	var hip := player.hip.position
	var lean := clampf(player.velocity.x / 140.0, -1.0, 1.0) * 1.5
	var shoulder := hip + Vector2(lean, -8.0)

	if player.body_state == Player.Body.STUMBLE:
		# Knees buckle, upper body pitches forward.
		hip += Vector2(0.0, 2.0)
		shoulder = hip + Vector2(4.0 * f, -6.5)
	elif player.body_state == Player.Body.ROLL:
		# Tucked into a ball, tumbling forward: the spine spins once over the roll.
		var spin := player.get_body_state_progress() * TAU * f
		var center := Vector2(0.0, -6.0)
		hip = center + Vector2(0.0, 3.0).rotated(spin)
		shoulder = center + Vector2(0.0, -4.0).rotated(spin)

	var lying := _lying_amount()
	if lying > 0.0:
		var lie_hip := Vector2(-3.0 * f, -3.0)
		var lie_shoulder := Vector2(5.0 * f, -2.0)
		hip = hip.lerp(lie_hip, lying)
		shoulder = shoulder.lerp(lie_shoulder, lying)
	return [hip, shoulder]


func _update_feet(delta: float) -> void:
	var f := float(player.facing)
	var speed_x := absf(player.velocity.x)
	_run_phase = fmod(_run_phase + speed_x * delta / stride * TAU, TAU)
	var lying := _lying_amount()

	for i in 2:
		var target: Vector2
		if lying > 0.5:
			# Face down: legs trailing behind, one sticking up.
			target = Vector2(-9.0 * f, 2.0) if i == 0 else Vector2(-7.0 * f, -2.0)
		elif player.body_state == Player.Body.ROLL:
			# Knees pulled in tight against the chest.
			var spine_dir := (_pose()[1] - _pose()[0]).normalized()
			target = spine_dir * 4.0 + spine_dir.orthogonal() * (2.0 + i) * f
		elif player.body_state == Player.Body.STUMBLE:
			# Feet wide, knees bent, trying to catch your balance.
			target = Vector2((i * 2 - 1) * 4.0 * f, LEG_LENGTH - 3.0)
		elif player.is_on_floor():
			if speed_x > 10.0:
				# Run cycle: each foot traces a flat ellipse, the two half a cycle apart.
				var phase := _run_phase + PI * i
				target = Vector2(sin(phase) * stride * 0.3 * f, LEG_LENGTH - 1.0 - maxf(0.0, cos(phase)) * step_height)
			else:
				target = Vector2((i * 2 - 1) * 2.0 * f, LEG_LENGTH - 1.0)
		elif player.velocity.y < 0.0:
			# Rising: legs tucked up.
			target = Vector2((2.0 + i * 2.0) * f, 7.0 - i)
		else:
			# Falling: legs reach down for the floor, slightly apart.
			target = Vector2((i * 2 - 1) * 3.0 * f, LEG_LENGTH - 2.0)
		_feet[i] = _feet[i].lerp(target, 1.0 - exp(-foot_follow_speed * delta))


func _update_pips(delta: float) -> void:
	# Visible in the air or whenever footing isn't full; fades out once you're standing with all of it.
	var show := not player.is_on_floor() or player.footing < player.tuning.max_footing
	_pip_alpha = move_toward(_pip_alpha, 1.0 if show else 0.0, delta * (10.0 if show else 3.0))
	_pip_flash = move_toward(_pip_flash, 0.0, delta * 4.0)


# --- Drawing ---------------------------------------------------------------------------

func _draw() -> void:
	_ghost_lines.clear()
	_ghost_boxes.clear()
	if player == null:
		return
	var f := float(player.facing)
	var pose := _pose()
	var hip := pose[0]
	var shoulder := pose[1]
	var spine := (shoulder - hip).normalized()
	var back := spine.rotated(-PI * 0.5 * f)  # perpendicular pointing at your back

	# No footing left in the air: legs tint red, a warning that the landing will be bad.
	var spent := player.footing <= 0 and not player.is_on_floor()
	var leg_front := COLOR_LEG_FRONT.lerp(COLOR_SPENT, 0.6) if spent else COLOR_LEG_FRONT
	var leg_back := COLOR_LEG_BACK.lerp(COLOR_SPENT, 0.5) if spent else COLOR_LEG_BACK

	# Back leg first so the front leg draws over it.
	var back_leg := 1 - player.kick_leg
	_draw_leg(hip, _foot_target(back_leg), leg_back, COLOR_LEG_BACK, f)

	# Torso + head.
	_line(hip, shoulder, COLOR_BODY, 4.0)
	var head_center := shoulder + spine * 3.5
	_box(Rect2(head_center - Vector2(2.5, 2.5), Vector2(5.0, 5.0)), COLOR_HEAD)

	# Hands tied behind the back: a short arm stub and a red rope knot at the lower back.
	var knot := hip.lerp(shoulder, 0.25) + back * 3.0
	draw_line(shoulder + back * 1.0, knot, COLOR_LEG_BACK, 1.0)
	draw_rect(Rect2(knot - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), COLOR_ROPE)

	var front := player.kick_leg
	var front_foot := _foot_target(front)
	_draw_leg(hip, front_foot, leg_front, COLOR_FOOT, f)

	# Smear: during the active frames, a streak from the foot to the end of the kick's reach.
	# Action games often have hitboxes larger than the drawn limb. The smear makes up the difference.
	if player.legs_state == Player.Legs.ACTIVE and player.kick_result != Player.KickKind.FLOOR:
		var reach_end := hip + player.kick_aim * (player.tuning.kick_reach + player.surface_cast.shape.get_rect().size.x * 0.5)
		draw_line(hip + front_foot, reach_end, COLOR_SMEAR, 2.0)

	_draw_pips(head_center + Vector2(0.0, -7.0))


## Where a foot should be (relative to the hip). The kicking leg follows the kick, the other is idle.
func _foot_target(leg: int) -> Vector2:
	if leg != player.kick_leg or player.legs_state == Player.Legs.READY:
		return _feet[leg]

	var aim := player.kick_aim
	var t := player.get_legs_phase_progress()
	match player.legs_state:
		Player.Legs.STARTUP:
			# Chamber: pull the foot in toward the hip, ready to snap out.
			return _feet[leg].lerp(aim * LEG_LENGTH * 0.35, t)
		Player.Legs.ACTIVE:
			return aim * LEG_LENGTH  # fully extended
		Player.Legs.RECOVERY:
			# Ease back to the idle pose.
			return (aim * LEG_LENGTH).lerp(_feet[leg], t * t)
		Player.Legs.FLAIL:
			# Legs scrabble at nothing: the kick never comes out.
			var wobble := sin(t * TAU * 3.0) * 0.9
			return (aim * LEG_LENGTH * 0.6).rotated(wobble)
	return _feet[leg]


## Two-bone IK: given hip and foot, find the knee with the law of cosines,
## bending the knee toward the facing direction.
func _draw_leg(hip: Vector2, foot_rel: Vector2, color: Color, foot_color: Color, f: float) -> void:
	var dist := clampf(foot_rel.length(), 0.5, LEG_LENGTH - 0.01)
	var dir := foot_rel.normalized() if foot_rel.length_squared() > 0.0001 else Vector2.DOWN
	var cos_a := (THIGH * THIGH + dist * dist - SHIN * SHIN) / (2.0 * THIGH * dist)
	var a := acos(clampf(cos_a, -1.0, 1.0))
	var knee := hip + dir.rotated(-a * f) * THIGH
	var foot := hip + dir * dist
	_line(hip, knee, color, 2.0)
	_line(knee, foot, color, 2.0)
	_box(Rect2(foot - Vector2(1.0, 1.0), Vector2(2.0 + absf(f), 2.0)), foot_color)


## One small square per footing charge, centred above the head.
func _draw_pips(center: Vector2) -> void:
	if _pip_alpha <= 0.01:
		return
	var max_footing := player.tuning.max_footing
	var spacing := 4.0
	var start_x := center.x - (max_footing - 1) * spacing * 0.5
	for i in max_footing:
		var pos := Vector2(roundf(start_x + i * spacing), roundf(center.y))
		var color := COLOR_PIP_FULL if i < player.footing else COLOR_PIP_EMPTY
		color = color.lerp(Color.WHITE, _pip_flash)
		color.a *= _pip_alpha
		draw_rect(Rect2(pos - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), color)
