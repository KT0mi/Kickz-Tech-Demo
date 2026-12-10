class_name Soldier
extends Enemy
## An enemy with a pistol. Every shot is telegraphed by a laser sight.
##
##   PATROL   → walks back and forth, like the grunt
##   ALERT    → spotted you: "!" (a beat to react)
##   AIM      → a thin red laser from the gun to you. For `aim_time` it TRACKS you.
##              Then it LOCKS for `lock_time`: the laser stops following you and
##              blinks bright. That's the moment to dodge or kick (deflect)
##   FIRE     → one shot along the locked line
##   COOLDOWN → lowers the gun; backs away if you're too close. Then aims again
##   STUNNED  → bottle: dazed, aim cancelled
##
## Like everyone else it dies to one kick. Its danger is range: it shoots you while
## you deal with the others. The counters are cover (crates and barrels stop
## bullets), breaking line of sight, getting close, and deflecting the bullet: kick
## along the line you want the bullet to go (see Bullet).

enum State { PATROL, ALERT, AIM, FIRE, COOLDOWN, STUNNED }

@export_group("Movement")
@export var walk_speed: float = 30.0
@export var patrol_distance: float = 48.0
## Backs off at this speed when you're closer than keep_distance (px/s).
@export var retreat_speed: float = 45.0
@export var keep_distance: float = 44.0

@export_group("Senses")
@export var sight_range: float = 220.0
## Sees further up and down than a grunt: it can shoot at you on other floors.
@export var sight_height: float = 100.0
@export var lose_interest_time: float = 2.5

@export_group("Shooting")
@export var alert_time: float = 0.3
## Laser tracks you this long...
@export var aim_time: float = 0.55
## ...then holds still this long before the shot. Your reaction window.
@export var lock_time: float = 0.2
@export var cooldown_time: float = 0.9
@export var bullet_speed: float = 450.0
## Max angle it can aim up or down from horizontal (degrees).
@export_range(0.0, 90.0) var max_aim_angle: float = 70.0

const COLOR_BODY := Color("6b7a4a")
const COLOR_HEAD := Color("d8b48c")
const COLOR_DARK := Color("33381f")
const COLOR_GUN := Color("1d1d22")
const COLOR_LASER := Color("ff3b3b")
const COLOR_WARN := Color("ffd166")
const SHOULDER := Vector2(0.0, -17.0)
const GUN_LENGTH := 9.0

var state: State = State.PATROL
var state_time: float = 0.0
## Where the gun points (unit vector). Tracks you during AIM, then locked.
var aim_dir: Vector2 = Vector2.RIGHT
## How far the laser reaches (to the first wall), recomputed each frame while aiming.
var _laser_length: float = 0.0
var _home_x: float
var _unseen_time: float = 0.0
var _muzzle_flash: float = 0.0


func _ready() -> void:
	super._ready()
	_home_x = global_position.x
	aim_dir = Vector2(facing, 0.0)


func _enter(new_state: State) -> void:
	state = new_state
	state_time = 0.0
	match new_state:
		State.AIM:
			Sfx.play(&"gun_aim", global_position)
		State.FIRE:
			_shoot()


func muzzle_position() -> Vector2:
	return global_position + SHOULDER + aim_dir * GUN_LENGTH


func is_locked() -> bool:
	return state == State.AIM and state_time >= aim_time


func _think(delta: float) -> void:
	state_time += delta
	_muzzle_flash = move_toward(_muzzle_flash, 0.0, delta * 12.0)
	var p := get_player()
	var sees := can_see_player(sight_range, sight_height)

	match state:
		State.PATROL:
			velocity.x = facing * walk_speed
			var too_far := (global_position.x - _home_x) * facing > patrol_distance
			if is_on_wall() or not has_floor_ahead() or too_far:
				facing = -facing
			aim_dir = Vector2(facing, 0.0)
			if sees:
				_enter(State.ALERT)

		State.ALERT:
			velocity.x = 0.0
			_face(p)
			if state_time >= alert_time:
				_enter(State.AIM)

		State.AIM:
			velocity.x = 0.0
			if p == null or p.is_dead():
				_enter(State.PATROL)
				return
			if not is_locked():
				# Tracking: lose you and it gives up the shot.
				if not sees:
					_unseen_time += delta
					if _unseen_time > 0.25:
						_enter(State.ALERT if _unseen_time < lose_interest_time else State.PATROL)
					return
				_unseen_time = 0.0
				_face(p)
				aim_dir = _aim_at(p.global_position + Vector2(0.0, -12.0))
			_update_laser()
			if state_time >= aim_time + lock_time:
				_enter(State.FIRE)

		State.FIRE:
			_enter(State.COOLDOWN)

		State.COOLDOWN:
			velocity.x = move_toward(velocity.x, 0.0, 300.0 * delta)
			# Too close: step back (if there's floor behind).
			if p and not p.is_dead() and absf(p.global_position.x - global_position.x) < keep_distance:
				var away := -signf(p.global_position.x - global_position.x)
				var behind := global_position + Vector2(away * 8.0, -4.0)
				var q := PhysicsRayQueryParameters2D.create(behind, behind + Vector2(0.0, 14.0), 3)
				if not get_world_2d().direct_space_state.intersect_ray(q).is_empty():
					velocity.x = away * retreat_speed
			if state_time >= cooldown_time:
				if sees:
					_enter(State.AIM)
				else:
					_home_x = global_position.x
					_enter(State.PATROL)

		State.STUNNED:
			pass  # never runs: the Enemy base skips _think while stunned


## Direction from the shoulder to `target`, clamped to the gun's angle limits and to
## the side it's facing (it doesn't shoot behind itself).
func _aim_at(target: Vector2) -> Vector2:
	var to := (target - (global_position + SHOULDER)).normalized()
	var limit := deg_to_rad(max_aim_angle)
	var angle := clampf(atan2(to.y, absf(to.x)), -limit, limit)
	return Vector2(cos(angle) * facing, sin(angle))


func _update_laser() -> void:
	var from := muzzle_position()
	var to := from + aim_dir * sight_range * 1.5
	var q := PhysicsRayQueryParameters2D.create(from, to, Bullet.MASK_SOLID)
	var r := get_world_2d().direct_space_state.intersect_ray(q)
	_laser_length = from.distance_to(r.position) if not r.is_empty() else from.distance_to(to)


func _shoot() -> void:
	var parent: Node = get_tree().current_scene if get_tree().current_scene else get_parent()
	Bullet.fire(parent, muzzle_position(), aim_dir, bullet_speed, TEAM, self)
	_muzzle_flash = 1.0
	velocity.x = -facing * 25.0  # recoil
	Sfx.play(&"gun_shot", muzzle_position())
	Events.enemy_fired.emit(self, muzzle_position(), aim_dir)


func _face(p: Player) -> void:
	if p and absf(p.global_position.x - global_position.x) > 2.0:
		facing = 1 if p.global_position.x > global_position.x else -1


func _on_stunned(_hit: HitInfo) -> void:
	_enter(State.STUNNED)


func _on_stun_ended() -> void:
	_enter(State.ALERT)


# --- Placeholder visuals ---------------------------------------------------------------

func _draw() -> void:
	var f := float(facing)
	var body := COLOR_BODY.lerp(Color.WHITE, hit_flash)
	var head := COLOR_HEAD.lerp(Color.WHITE, hit_flash)

	if dead:
		draw_body_rect(Rect2(-5, -20, 10, 14), COLOR_DARK)
		draw_body_rect(Rect2(-3, -26, 6, 6), COLOR_DARK.lightened(0.2))
		return

	var lean := 0.0
	if state == State.STUNNED:
		lean = sin(Time.get_ticks_msec() * 0.012) * 1.5
	elif state == State.COOLDOWN and state_time < 0.1:
		lean = -1.5 * f  # recoil

	# Legs, body, head (with a cap brim).
	var step := sin(Time.get_ticks_msec() * 0.02) * 2.0 if absf(velocity.x) > 5.0 else 0.0
	draw_line(Vector2(-2, -8), Vector2(-2 + step, 0), COLOR_DARK, 2.0)
	draw_line(Vector2(2, -8), Vector2(2 - step, 0), COLOR_DARK, 2.0)
	draw_rect(Rect2(-5 + lean, -20, 10, 13), body)
	draw_rect(Rect2(-3 + lean, -26, 6, 6), head)
	draw_rect(Rect2(-3 + lean, -27, 6, 2), COLOR_DARK)
	draw_rect(Rect2(lean + (2.0 if f > 0 else -5.0), -26, 3, 1), COLOR_DARK)

	# Arm and pistol: raised along aim_dir while aiming/firing, lowered otherwise.
	var shoulder := SHOULDER + Vector2(lean, 0.0)
	var raised := state in [State.AIM, State.FIRE] or (state == State.COOLDOWN and state_time < 0.25)
	var dir := aim_dir if raised else Vector2(0.45 * f, 0.9).normalized()
	var hand := shoulder + dir * 6.0
	draw_line(shoulder, hand, head, 2.0)
	draw_line(hand, hand + dir * 4.0, COLOR_GUN, 2.0)

	# The telegraph. Tracking: thin, faint laser. Locked: brighter and blinking.
	if state == State.AIM and _laser_length > 0.0:
		var from := shoulder + aim_dir * GUN_LENGTH
		var to := from + aim_dir * _laser_length
		if is_locked():
			var blink := int((state_time - aim_time) * 30.0) % 2 == 0
			draw_line(from, to, COLOR_LASER if blink else Color.WHITE, 1.0)
		else:
			draw_line(from, to, Color(COLOR_LASER, 0.45), 1.0)
		draw_rect(Rect2(to - Vector2(0.5, 0.5), Vector2(1, 1)), COLOR_LASER)

	if _muzzle_flash > 0.0:
		var m := shoulder + aim_dir * (GUN_LENGTH + 1.0)
		draw_circle(m, 2.0 * _muzzle_flash + 0.5, Color(COLOR_WARN, _muzzle_flash))

	if state == State.STUNNED:
		draw_stun_stars(Vector2(lean, -29))
	if state == State.ALERT or is_locked():
		var top := Vector2(lean, -36)
		draw_rect(Rect2(top.x - 1, top.y, 2, 4), COLOR_WARN)
		draw_rect(Rect2(top.x - 1, top.y + 5, 2, 2), COLOR_WARN)
