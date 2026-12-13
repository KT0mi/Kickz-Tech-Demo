class_name PlayerVisual
extends Node2D
## The player, drawn as a "hybrid puppet":
##   * head and shoes are hand-drawn sprites (assets/img/player)
##   * torso and legs are drawn in code, in the sprites' 4-colour palette, with a
##     two-bone IK leg (thigh + shin), so a kick can point at any angle
##
## It only reads the Player's state and never changes it, so the art can change
## without touching gameplay.
##
## Everything is in the Player's local space, origin at the feet, +y down. The game
## renders at 480x270, so every line and sprite here lands on real pixels.
##
## Sprite rules (see the asset notes in the project):
##   * shoe sheet: 9 cells of 32x32 in a strip, ankle at the cell centre (16, 16).
##     Cell 0 = leg pointing straight down ... 4 = horizontal ... 8 = straight up, in
##     22.5° steps, drawn facing right. Facing left is a horizontal flip.
##   * head: 32x32, neck point at (16, 24) (the bottom-centre of the drawn head).
##     The squash/stretch variants keep the neck point in the same place.
##   * sprites are never scaled. Squash & stretch swaps head frames and shortens or
##     lengthens the torso by whole pixels, so the pixels stay crisp.
##
## Footing is shown on the character itself, not in a HUD corner:
##   * pips above the head (filled = footing left), flashing when it refills
##   * legs turn red when you're in the air with no footing left
##   * stumble / faceplant / flail each have their own pose
##
## Afterimages: every line and sprite drawn is also recorded, so PlayerAfterimages
## can copy the exact silhouette of this frame.

const THIGH := 6.0
const SHIN := 6.0
const LEG_LENGTH := THIGH + SHIN
## Hip to neck (px), before squash & stretch.
const TORSO := 5.0

## The 4-colour palette the sprites use.
const COLOR_OUTLINE := Color8(0, 0, 0)
const COLOR_DARK := Color8(123, 121, 123)
const COLOR_LIGHT := Color8(172, 170, 172)
const COLOR_WHITE := Color8(255, 255, 255)
## Back leg and back shoe: the sprite's colours multiplied by this. White becomes the
## light grey and the light grey becomes about the dark grey; the outline stays black.
const BACK_TINT := Color(0.675, 0.667, 0.675)

const COLOR_SMEAR := Color(1.0, 1.0, 1.0, 0.55)
const COLOR_PIP_FULL := Color("7fe8ff")
const COLOR_PIP_EMPTY := Color("3a3d55")
const COLOR_SPENT := Color("e0434d")

const SHOE_CELL := Vector2(32.0, 32.0)
const SHOE_PIVOT := Vector2(16.0, 16.0)
const SHOE_ANGLES := 9
const HEAD_CELL := Vector2(32.0, 32.0)
const HEAD_PIVOT := Vector2(16.0, 24.0)
## Height of the drawn head above the neck point (for placing the footing pips).
const HEAD_HEIGHT := 13.0

@export_group("Sprites")
@export var shoe_sheet: Texture2D = preload("res://assets/img/player/player_shoe.png")
@export var head: Texture2D = preload("res://assets/img/player/player_head.png")
## Most squashed last.
@export var head_squash: Array[Texture2D] = [
	preload("res://assets/img/player/player_head_squash_1.png"),
	preload("res://assets/img/player/player_head_squash_2.png"),
]
## Most stretched last.
@export var head_stretch: Array[Texture2D] = [
	preload("res://assets/img/player/player_head_stretch_1.png"),
	preload("res://assets/img/player/player_head_stretch_2.png"),
]
## How far the squash spring must be from 1 to show each head frame (first, second).
@export var squash_thresholds: Vector2 = Vector2(0.07, 0.18)

@export_group("Motion")
## How fast idle feet follow their targets (higher = snappier).
@export var foot_follow_speed: float = 30.0
## Stride length (px of movement per full run cycle).
@export var stride: float = 22.0
@export var step_height: float = 3.0
## Squash & stretch spring. Lower damping = more wobble.
@export var squash_stiffness: float = 900.0
@export var squash_damping: float = 20.0
## The last part of a faceplant (0-1) spent getting back up.
@export_range(0.0, 1.0) var get_up_portion: float = 0.35

@onready var player: Player = owner as Player

## Smoothed foot (ankle) positions, relative to the hip.
var _feet: Array[Vector2] = [Vector2(-2, LEG_LENGTH - 1), Vector2(2, LEG_LENGTH - 1)]
var _run_phase: float = 0.0
var _pip_alpha: float = 0.0
var _pip_flash: float = 0.0
var _last_footing: int = -1
## Squash & stretch spring: (1, 1) = normal. Not applied as a node scale (that would
## blur the pixel art); _draw turns it into head frames and torso length instead.
var _squash: Vector2 = Vector2.ONE
var _squash_vel: Vector2 = Vector2.ZERO
## What _draw drew this frame, for afterimages.
var _ghost_lines: Array = []    # [from, to, width]
var _ghost_sprites: Array = []  # [texture, source rect, transform, size]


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
	_squash = amount
	_squash_vel = Vector2.ZERO


func _update_squash(delta: float) -> void:
	if delta <= 0.0:
		return  # hitstop: hold the pose, which sells the impact
	var accel := (Vector2.ONE - _squash) * squash_stiffness - _squash_vel * squash_damping
	_squash_vel += accel * delta
	_squash += _squash_vel * delta
	if (_squash - Vector2.ONE).length() < 0.005 and _squash_vel.length() < 0.05:
		_squash = Vector2.ONE
		_squash_vel = Vector2.ZERO


## The head frame for the current squash: < 1 tall = squashed, > 1 = stretched.
func _head_texture() -> Texture2D:
	var amount := _squash.y - 1.0
	var frames := head_stretch if amount > 0.0 else head_squash
	var level := 0
	if absf(amount) >= squash_thresholds.y:
		level = 2
	elif absf(amount) >= squash_thresholds.x:
		level = 1
	if level == 0 or frames.is_empty():
		return head
	return frames[mini(level, frames.size()) - 1]


# --- Afterimages -------------------------------------------------------------------------

## The silhouette drawn this frame, in global coordinates, for an afterimage:
## {"lines": [[from, to, width], ...], "sprites": [[texture, src, xform, size], ...]}
func capture_silhouette() -> Dictionary:
	var xf := get_global_transform()
	var lines: Array = []
	for l in _ghost_lines:
		lines.append([xf * (l[0] as Vector2), xf * (l[1] as Vector2), l[2]])
	var sprites: Array = []
	for sp in _ghost_sprites:
		sprites.append([sp[0], sp[1], xf * (sp[2] as Transform2D), sp[3]])
	return {"lines": lines, "sprites": sprites}


## draw_line that also remembers the shape for afterimages.
func _line(from: Vector2, to: Vector2, color: Color, width: float, ghost: bool = true) -> void:
	draw_line(from, to, color, width)
	if ghost:
		_ghost_lines.append([from, to, width])


## Draws a cell of a sprite so that `pivot` (in the cell) lands on `at`, flipped by
## facing and turned by `angle`. Also remembered for afterimages.
func _sprite(tex: Texture2D, src: Rect2, pivot: Vector2, at: Vector2, f: float,
		modulate_color: Color = Color.WHITE, angle: float = 0.0) -> void:
	var xf := Transform2D(angle, Vector2(f, 1.0), 0.0, at.round())
	draw_set_transform_matrix(xf)
	draw_texture_rect_region(tex, Rect2(-pivot, src.size), src, modulate_color)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	_ghost_sprites.append([tex, src, xf, pivot])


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


## Hip and neck positions for the current state.
func _pose() -> Array[Vector2]:
	var f := float(player.facing)
	var hip := player.hip.position
	var lean := clampf(player.velocity.x / 140.0, -1.0, 1.0) * 1.5
	var torso := clampf(roundf(TORSO * _squash.y), TORSO - 2.0, TORSO + 2.0)
	var neck := hip + Vector2(lean, -torso)

	if player.body_state == Player.Body.STUMBLE:
		# Knees buckle, upper body pitches forward.
		hip += Vector2(0.0, 3.0)
		neck = hip + Vector2(3.0 * f, -4.0)
	elif player.body_state == Player.Body.ROLL:
		# Tucked into a ball, tumbling forward: the spine spins once over the roll.
		var spin := player.get_body_state_progress() * TAU * f
		var center := Vector2(0.0, -10.0)
		hip = center + Vector2(0.0, 3.0).rotated(spin)
		neck = center + Vector2(0.0, -2.0).rotated(spin)

	var lying := _lying_amount()
	if lying > 0.0:
		var lie_hip := Vector2(-4.0 * f, -4.0)
		var lie_neck := Vector2(1.0 * f, -4.0)
		hip = hip.lerp(lie_hip, lying)
		neck = neck.lerp(lie_neck, lying)
	return [hip, neck]


func _update_feet(delta: float) -> void:
	var f := float(player.facing)
	var speed_x := absf(player.velocity.x)
	_run_phase = fmod(_run_phase + speed_x * delta / stride * TAU, TAU)
	var lying := _lying_amount()

	for i in 2:
		var target: Vector2
		if lying > 0.5:
			# Face down: legs trailing behind, one sticking up.
			target = Vector2(-11.0 * f, 0.0) if i == 0 else Vector2(-9.0 * f, -5.0)
		elif player.body_state == Player.Body.ROLL:
			# Knees pulled in tight against the chest.
			var pose := _pose()
			var spine_dir := (pose[1] - pose[0]).normalized()
			target = spine_dir * 4.0 + spine_dir.orthogonal() * (2.0 + i) * f
		elif player.body_state == Player.Body.STUMBLE:
			# Feet wide, knees bent, trying to catch your balance.
			target = Vector2((i * 2 - 1) * 5.0 * f, LEG_LENGTH - 4.0)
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
	_ghost_sprites.clear()
	if player == null:
		return
	var f := float(player.facing)
	var pose := _pose()
	var hip := pose[0].round()
	var neck := pose[1].round()

	# No footing left in the air: legs tint red, a warning that the landing will be bad.
	var spent := player.footing <= 0 and not player.is_on_floor()
	var fill_front := COLOR_WHITE.lerp(COLOR_SPENT, 0.6) if spent else COLOR_WHITE
	var fill_back := COLOR_LIGHT.lerp(COLOR_SPENT, 0.5) if spent else COLOR_LIGHT

	# Back to front: back leg, torso, front leg, head.
	var back_leg := 1 - player.kick_leg
	_draw_leg(hip, _foot_target(back_leg), fill_back, BACK_TINT, f)
	_draw_torso(hip, neck)
	var front := player.kick_leg
	var front_foot := _foot_target(front)
	_draw_leg(hip, front_foot, fill_front, Color.WHITE, f)

	# Smear: during the active frames, a streak from the foot to the end of the kick's reach.
	# Action games often have hitboxes larger than the drawn limb. The smear makes up the difference.
	if player.legs_state == Player.Legs.ACTIVE and player.kick_result != Player.KickKind.FLOOR:
		var reach_end := hip + player.kick_aim * (player.tuning.kick_reach + player.surface_cast.shape.get_rect().size.x * 0.5)
		draw_line(hip + front_foot, reach_end, COLOR_SMEAR, 2.0)

	# Head: upright normally. Lying down or rolling, it turns with the spine, in 90°
	# steps so the pixels stay clean (a placeholder until those poses get their own frames).
	var angle := 0.0
	var spine := neck - hip
	if (_lying_amount() > 0.5 or player.body_state == Player.Body.ROLL) and spine.length_squared() > 0.0:
		angle = snappedf(spine.angle() + PI * 0.5, PI * 0.5)
	_sprite(_head_texture(), Rect2(Vector2.ZERO, HEAD_CELL), HEAD_PIVOT, neck, f, Color.WHITE, angle)

	_draw_pips(neck + Vector2(0.0, -HEAD_HEIGHT - 5.0))


## Torso: a short, thick outlined stick from the hip to the neck (the head covers its top).
func _draw_torso(hip: Vector2, neck: Vector2) -> void:
	var dir := (neck - hip).normalized() if hip != neck else Vector2.UP
	_line(hip - dir, neck, COLOR_OUTLINE, 9.0)
	_line(hip, neck, COLOR_WHITE, 7.0, false)
	# A strip of shade on the back side, like the sprites' shading.
	var back := dir.orthogonal() * -float(player.facing)
	_line(hip + back * 3.0, neck + back * 3.0, COLOR_LIGHT, 1.0, false)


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


## Two-bone IK: given hip and foot, find the knee with the law of cosines, bending
## the knee toward the facing direction. Drawn as an outlined 2 px leg, then the shoe.
func _draw_leg(hip: Vector2, foot_rel: Vector2, fill: Color, shoe_tint: Color, f: float) -> void:
	var dist := clampf(foot_rel.length(), 0.5, LEG_LENGTH - 0.01)
	var dir := foot_rel.normalized() if foot_rel.length_squared() > 0.0001 else Vector2.DOWN
	var cos_a := (THIGH * THIGH + dist * dist - SHIN * SHIN) / (2.0 * THIGH * dist)
	var a := acos(clampf(cos_a, -1.0, 1.0))
	var knee := (hip + dir.rotated(-a * f) * THIGH).round()
	var ankle := (hip + dir * dist).round()

	# Outline first (both segments), then the fill, so the knee has no seam.
	_line(hip, knee, COLOR_OUTLINE, 4.0)
	_line(knee, ankle, COLOR_OUTLINE, 4.0)
	draw_rect(Rect2(knee - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), COLOR_OUTLINE)
	_line(hip, knee, fill, 2.0, false)
	_line(knee, ankle, fill, 2.0, false)
	draw_rect(Rect2(knee - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), fill)

	_sprite(shoe_sheet, _shoe_cell(knee, ankle, f), SHOE_PIVOT, ankle, f, shoe_tint)


## Which shoe cell to show: picked from the shin's direction, in facing-right terms.
## A foot planted on the floor always shows the flat shoe (cell 0).
func _shoe_cell(knee: Vector2, ankle: Vector2, f: float) -> Rect2:
	var index := 0
	var planted := player.is_on_floor() and ankle.y - player.hip.position.y >= LEG_LENGTH - 2.0
	var shin := ankle - knee
	if not planted and shin.length_squared() > 0.01:
		# 0° = toward facing, +90° = down. Behind you it clamps to straight down/up.
		var deg := rad_to_deg(atan2(shin.y, shin.x * f))
		index = clampi(roundi((90.0 - clampf(deg, -90.0, 90.0)) / 22.5), 0, SHOE_ANGLES - 1)
	return Rect2(Vector2(index * SHOE_CELL.x, 0.0), SHOE_CELL)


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
