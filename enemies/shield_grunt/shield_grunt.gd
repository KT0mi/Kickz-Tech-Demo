class_name ShieldGrunt
extends Enemy
## A grunt with a shield. It waits for you to make the mistake.
##
##   IDLE    → hasn't seen you: stands still (its back is fully open)
##   GUARD   → shield up, facing you, shuffling to keep its distance. It's SLOW to
##             turn around (turn_delay), so you can get behind it: kick off a wall,
##             jump over it, or use a barrel
##   PUNISH  → you kicked the shield: you lost 2 footing and got knocked off your
##             feet. It waits for you to come down (faceplant, roll, or a landing),
##             then walks over to hit you
##   WINDUP  → shield lowered to swing: its front is OPEN. Kick it now
##   ATTACK  → lunges with a shield bash
##   RECOVER → shield back up, catching its breath
##   PUSH    → you walked into it: it shoves you back out the way you came, off
##             balance. You can't just walk past a shield; go over or around it
##   STUNNED → hit by a bottle from behind (a bottle from the front just smashes on
##             the shield): dazed, shield DOWN, so a kick from either side kills it
##
## It dies to one kick from behind, or to any kick during WINDUP or STUNNED.
## If you stand in its face without attacking for `patience` seconds, it attacks
## on its own, so it can't be stalled forever.

enum State { IDLE, GUARD, PUNISH, WINDUP, ATTACK, RECOVER, PUSH, STUNNED }

@export_group("Senses")
@export var sight_range: float = 240.0
@export var sight_height: float = 60.0
## Back to IDLE after not seeing you for this long (s).
@export var lose_interest_time: float = 2.5

@export_group("Guard")
## Distance it tries to keep from you while guarding (px).
@export var guard_distance: float = 51.0
@export var shuffle_speed: float = 33.0
## How long you must be behind it before it turns around (s). The key to beating it.
@export var turn_delay: float = 0.55
## Attacks on its own if you stay within attack range this long without attacking (s).
@export var patience: float = 1.6

@export_group("Punish")
@export var chase_speed: float = 127.5
## Gives up on the punish and goes back to guarding after this long (s).
@export var punish_timeout: float = 2.5

@export_group("Attack")
@export var attack_range: float = 39.0
## The opening: shield down, front vulnerable.
@export var windup_time: float = 0.5
@export var attack_time: float = 0.2
@export var lunge_speed: float = 300.0
@export var recover_time: float = 0.6

@export_group("Push")
## How long the shove animation holds before it goes back to what it was doing (s).
@export var push_time: float = 0.3

const COLOR_BODY := Color("5d6b8a")
const COLOR_HEAD := Color("c9b8a6")
const COLOR_DARK := Color("2e3447")
const COLOR_SHIELD := Color("a9b4c2")
const COLOR_SHIELD_EDGE := Color("e6ecf2")
const COLOR_WARN := Color("ffd166")

@onready var attack_hitbox: Hitbox = $AttackHitbox

var state: State = State.IDLE
var state_time: float = 0.0
var _turn_timer: float = 0.0
var _in_range_time: float = 0.0
var _unseen_time: float = 0.0
## 1 right after blocking, fades out. Visuals flash the shield.
var shield_flash: float = 0.0
## What to go back to after a PUSH.
var _state_after_push: State = State.GUARD


func _enter(new_state: State) -> void:
	state = new_state
	state_time = 0.0
	_in_range_time = 0.0
	_turn_timer = 0.0
	if new_state == State.WINDUP:
		Sfx.play(&"enemy_windup", global_position)
	if new_state == State.ATTACK:
		Sfx.play(&"enemy_attack", global_position)
		attack_hitbox.position.x = absf(attack_hitbox.position.x) * facing
		attack_hitbox.activate(Vector2(facing, -0.2))
		velocity.x = facing * lunge_speed
	elif attack_hitbox.is_active():
		attack_hitbox.deactivate()


## Shield is up in every state except the windup (lowered to swing) and stunned.
func is_shield_up() -> bool:
	return not dead and state != State.WINDUP and state != State.STUNNED


# --- Blocking -------------------------------------------------------------------------

func _blocks_hit(hit: HitInfo) -> bool:
	return is_shield_up() and hit_side(hit) == facing


func _on_blocked(_hit: HitInfo) -> void:
	shield_flash = 1.0
	velocity.x = -facing * 60.0  # the impact pushes it back a little
	if state != State.ATTACK:
		_enter(State.PUNISH)


# --- AI -------------------------------------------------------------------------------

func _think(delta: float) -> void:
	state_time += delta
	shield_flash = move_toward(shield_flash, 0.0, delta * 5.0)
	var p := get_player()
	var sees := can_see_player(sight_range, sight_height, sight_range)  # notices you behind it too
	_unseen_time = 0.0 if sees else _unseen_time + delta
	var player_gone := p == null or p.is_dead()
	
	# Walked into it? Shove you back out. Not while it's mid-attack.
	if state in [State.IDLE, State.GUARD, State.PUNISH, State.RECOVER]:
		var dir := try_shove(delta)
		if dir != 0:
			_push(dir)
			return

	match state:
		State.IDLE:
			velocity.x = move_toward(velocity.x, 0.0, 600.0 * delta)
			if sees:
				_enter(State.GUARD)

		State.GUARD:
			if player_gone or _unseen_time > lose_interest_time:
				_enter(State.IDLE)
				return
			_guard(p, delta)

		State.PUNISH:
			if player_gone or state_time > punish_timeout:
				_enter(State.GUARD)
				return
			_face(p)
			# Wait for you to come down: any state but "in the air" (landed, faceplanted, rolling).
			if p.body_state == Player.Body.AIRBORNE:
				velocity.x = move_toward(velocity.x, 0.0, 600.0 * delta)
				return
			var dx := absf(p.global_position.x - global_position.x)
			if dx <= attack_range:
				_enter(State.WINDUP)
				return
			velocity.x = facing * chase_speed if has_floor_ahead() else 0.0

		State.WINDUP:
			velocity.x = 0.0
			if state_time >= windup_time:
				_enter(State.ATTACK)

		State.ATTACK:
			velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
			if not has_floor_ahead(6.0):
				velocity.x = 0.0
			if state_time >= attack_time:
				_enter(State.RECOVER)

		State.RECOVER:
			velocity.x = move_toward(velocity.x, 0.0, 1200.0 * delta)
			if state_time >= recover_time:
				_enter(State.GUARD)
		
		State.PUSH:
			velocity.x = move_toward(velocity.x, 0.0, 1200.0 * delta)
			if state_time >= push_time:
				_enter(_state_after_push)

		State.STUNNED:
			pass  # never runs: the Enemy base skips _think while stunned


## The shove itself (Enemy.try_shove already pushed the player): turn to face where
## you went, and play the shield thrust.
func _push(dir: int) -> void:
	_state_after_push = State.PUNISH if state == State.PUNISH else State.GUARD
	facing = dir
	shield_flash = 0.6
	Sfx.play(&"shove", global_position)
	_enter(State.PUSH)


func _on_stunned(_hit: HitInfo) -> void:
	shield_flash = 0.0
	_enter(State.STUNNED)  # also switches the attack hitbox off


func _on_stun_ended() -> void:
	_enter(State.GUARD)  # shield back up, still facing the same way (slow to turn)


func _guard(p: Player, delta: float) -> void:
	var dx := p.global_position.x - global_position.x
	var desired := 1 if dx > 0.0 else -1

	# Slow to turn around: you have to stay behind it for turn_delay.
	if desired != facing and absf(dx) > 3.0:
		_turn_timer += delta
		velocity.x = 0.0
		if _turn_timer >= turn_delay:
			facing = desired
			_turn_timer = 0.0
		return
	_turn_timer = 0.0

	# Keep about guard_distance away: step in if you're far, hold if you're close.
	var dist := absf(dx)
	if dist > guard_distance + 9.0 and has_floor_ahead():
		velocity.x = facing * shuffle_speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, 600.0 * delta)

	# Don't let the player stand in its face forever.
	if dist <= attack_range and absf(p.global_position.y - global_position.y) < 36.0:
		_in_range_time += delta
		if _in_range_time >= patience:
			_enter(State.WINDUP)
	else:
		_in_range_time = 0.0


func _face(p: Player) -> void:
	if p and absf(p.global_position.x - global_position.x) > 3.0:
		facing = 1 if p.global_position.x > global_position.x else -1


func _on_died(_hit: HitInfo) -> void:
	attack_hitbox.deactivate()


# --- Placeholder visuals ---------------------------------------------------------------

func _draw() -> void:
	var f := float(facing)
	var body := COLOR_BODY.lerp(Color.WHITE, hit_flash)

	if dead:
		draw_body_rect(Rect2(-7, -30, 14, 21), COLOR_DARK)
		draw_body_rect(Rect2(-5, -39, 10, 9), COLOR_DARK.lightened(0.2))
		return

	var lean := 0.0
	if state == State.WINDUP:
		lean = -3.0 * f
		if int(state_time * 16.0) % 2 == 0:
			body = body.lerp(COLOR_WARN, 0.7)
	elif state == State.ATTACK:
		lean = 4.0 * f
	elif state == State.PUSH:
		lean = (3.0 if state_time < push_time * 0.5 else 1.0) * f
	elif state == State.STUNNED:
		lean = sin(Time.get_ticks_msec() * 0.012) * 2.0

	# Legs, body, head.
	var step := sin(Time.get_ticks_msec() * 0.02) * 3.0 if absf(velocity.x) > 7.5 else 0.0
	draw_line(Vector2(-3, -12), Vector2(-3 + step, 0), COLOR_DARK, 3.0)
	draw_line(Vector2(3, -12), Vector2(3 - step, 0), COLOR_DARK, 3.0)
	draw_rect(Rect2(-7 + lean, -30, 14, 20), body)
	draw_rect(Rect2(-5 + lean * 1.3, -39, 10, 9), COLOR_HEAD.lerp(Color.WHITE, hit_flash))
	# Helmet visor line, facing forward.
	draw_rect(Rect2(lean * 1.3 + (1.0 if f > 0 else -4.0), -36, 3, 2), COLOR_DARK)

	# The shield: raised in front, or lowered and swung back during the windup.
	var shield_color := COLOR_SHIELD.lerp(Color.WHITE, shield_flash)
	var shield_rect: Rect2
	match state:
		State.WINDUP:
			shield_rect = Rect2(-14.0 * f - 2.0 + lean, -21, 4, 18)  # pulled back and down: front open
		State.ATTACK:
			shield_rect = Rect2(14.0 * f - 2.0 + lean, -32, 4, 24)   # bashing fowardr
		State.PUSH:
			var thrust := 4.0 if state_time < push_time * 0.5 else 1.5
			shield_rect = Rect2((10.0 + thrust) * f - 2.0 + lean, -33, 4, 26)
		State.STUNNED:
			shield_rect = Rect2(6.0 * f - 2.0 + lean, -17, 4, 17)  # hanging low: guard down
		_:
			shield_rect = Rect2(10.0 * f - 2.0 + lean, -33, 4, 26)
	draw_rect(shield_rect, shield_color)
	var edge_x := shield_rect.position.x + (shield_rect.size.x - 1.0 if f > 0 else 0.0)
	draw_rect(Rect2(edge_x, shield_rect.position.y, 1, shield_rect.size.y), COLOR_SHIELD_EDGE.lerp(Color.WHITE, shield_flash))

	# Turning around: a small "?" tells you its back is about to close.
	if state == State.GUARD and _turn_timer > 0.0:
		var top := Vector2(lean, -51)
		draw_rect(Rect2(top.x - 2, top.y, 5, 2), COLOR_SHIELD_EDGE)
		draw_rect(Rect2(top.x + 1, top.y + 2, 2, 3), COLOR_SHIELD_EDGE)
		draw_rect(Rect2(top.x, top.y + 7, 2, 2), COLOR_SHIELD_EDGE)
	if state == State.STUNNED:
		draw_stun_stars(Vector2(lean * 1.3, -42))
	# "!" during the windup: the opening.
	if state == State.WINDUP:
		var top := Vector2(lean, -51)
		draw_rect(Rect2(top.x - 1, top.y, 3, 6), COLOR_WARN)
		draw_rect(Rect2(top.x - 1, top.y + 8, 3, 3), COLOR_WARN)
