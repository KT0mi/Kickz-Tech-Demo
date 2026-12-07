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

## How fast idle feet follow their targets (higher = snappier).
@export var foot_follow_speed: float = 30.0
## Stride length (px of movement per full run cycle).
@export var stride: float = 22.0
@export var step_height: float = 3.0

@onready var player: Player = owner as Player

## Smoothed foot positions, relative to the hip.
var _feet: Array[Vector2] = [Vector2(-2, LEG_LENGTH - 1), Vector2(2, LEG_LENGTH - 1)]
var _run_phase: float = 0.0


func _process(delta: float) -> void:
	if player == null:
		return
	_update_feet(delta)
	queue_redraw()


func _update_feet(delta: float) -> void:
	var f := float(player.facing)
	var speed_x := absf(player.velocity.x)
	_run_phase = fmod(_run_phase + speed_x * delta / stride * TAU, TAU)

	for i in 2:
		var target: Vector2
		if player.is_on_floor():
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


func _draw() -> void:
	if player == null:
		return
	var hip := player.hip.position
	var f := float(player.facing)

	# Back leg first so the front leg draws over it.
	var back := 1 - player.kick_leg
	_draw_leg(hip, _foot_target(back), COLOR_LEG_BACK, f)

	# Torso + head (slight lean into the movement).
	var lean := clampf(player.velocity.x / 140.0, -1.0, 1.0) * 1.5
	var shoulder := hip + Vector2(lean, -8.0)
	draw_line(hip, shoulder, COLOR_BODY, 4.0)
	draw_rect(Rect2(shoulder + Vector2(-2.5, -6.0), Vector2(5.0, 5.0)), COLOR_HEAD)

	# Hands tied behind the back: a short arm stub and a red rope knot at the lower back.
	var knot := hip + Vector2(-3.0 * f, -2.0)
	draw_line(shoulder + Vector2(-1.0 * f, 1.0), knot, COLOR_LEG_BACK, 1.0)
	draw_rect(Rect2(knot - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), COLOR_ROPE)

	var front := player.kick_leg
	var front_foot := _foot_target(front)
	_draw_leg(hip, front_foot, COLOR_LEG_FRONT, f)

	# Smear: during the active frames, a streak from the foot to the end of the kick's reach.
	# Action games often have hitboxes larger than the drawn limb. The smear makes up the difference.
	if player.legs_state == Player.Legs.ACTIVE and player.kick_result != Player.KickKind.FLOOR:
		var reach_end := hip + player.kick_aim * (player.tuning.kick_reach + player.surface_cast.shape.get_rect().size.x * 0.5)
		draw_line(hip + front_foot, reach_end, COLOR_SMEAR, 2.0)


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
	return _feet[leg]


## Two-bone IK: given hip and foot, find the knee with the law of cosines,
## bending the knee toward the facing direction.
func _draw_leg(hip: Vector2, foot_rel: Vector2, color: Color, f: float) -> void:
	var dist := clampf(foot_rel.length(), 0.5, LEG_LENGTH - 0.01)
	var dir := foot_rel.normalized() if foot_rel.length_squared() > 0.0001 else Vector2.DOWN
	var cos_a := (THIGH * THIGH + dist * dist - SHIN * SHIN) / (2.0 * THIGH * dist)
	var a := acos(clampf(cos_a, -1.0, 1.0))
	var knee := hip + dir.rotated(-a * f) * THIGH
	var foot := hip + dir * dist
	draw_line(hip, knee, color, 2.0)
	draw_line(knee, foot, color, 2.0)
	draw_rect(Rect2(foot - Vector2(1.0, 1.0), Vector2(2.0 + absf(f), 2.0)), COLOR_FOOT if color == COLOR_LEG_FRONT else color)
