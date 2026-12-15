class_name Grunt
extends Enemy
## The basic melee enemy.
##
##   PATROL  → walks back and forth around its start point, turning at walls and ledges
##   ALERt  → spotted you: stops, "!" pops up (a beat to react)
##   CHASE   → walks toward you
##   WINDUP  → in range: stops, leans back and flashes. This is the telegraph:
##             the window where you kick first, jump over, or get out of the way
##   ATTACK  → lunges forward with its hitbox on
##   RECOVER → stands there, vulnerable: your punish window
##   STUNNED → hit by a bottle: dazed, can't act (the Enemy base runs the timer).
##             Comes out of it chasing you if it can see you
##
## It dies to one kick at any point. Recover is the "safe" time, windup is the
## risky-but-fast one.

enum State { PATROL, ALERT, CHASE, WINDUP, ATTACK, RECOVER, STUNNED }

@export_group("Movement")
@export var walk_speed: float = 52.5
@export var chase_speed: float = 112.5
## How far it wanders from its start point while patrolling (px).
@export var patrol_distance: float = 72.0

@export_group("Senses")
@export var sight_range: float = 240.0
@export var sight_height: float = 60.0
## Gives up chasing after not seeing you for this long (s).
@export var lose_interest_time: float = 2.0

@export_group("Attack")
## Starts the windup when you're this close horizontally (px).
@export var attack_range: float = 42.0
@export var alert_time: float = 0.35
## The telegraph. Shorter = harder enemy.
@export var windup_time: float = 0.45
@export var attack_time: float = 0.18
@export var lunge_speed: float = 345.0
@export var recover_time: float = 0.55

const COLOR_BODY := Color("c8553d")
const COLOR_HEAD := Color("e8a58e")
const COLOR_DARK := Color("6e2a22")
const COLOR_WARN := Color("ffd166")

@onready var attack_hitbox: Hitbox = $AttackHitbox

var state: State = State.PATROL
var state_time: float = 0.0
var _home_x: float
var _unseen_time: float = 0.0


func _ready() -> void:
	super._ready()
	_home_x = global_position.x


func _enter(new_state: State) -> void:
	state = new_state
	state_time = 0.0
	match new_state:
		State.WINDUP:
			Sfx.play(&"enemy_windup", global_position)  # the telegraph you hear
		State.ATTACK:
			Sfx.play(&"enemy_attack", global_position)
			attack_hitbox.position.x = absf(attack_hitbox.position.x) * facing
			attack_hitbox.activate(Vector2(facing, -0.2))
			velocity.x = facing * lunge_speed
		_:
			if attack_hitbox.is_active():
				attack_hitbox.deactivate()


func _think(delta: float) -> void:
	state_time += delta
	var sees := can_see_player(sight_range, sight_height)
	var p := get_player()

	match state:
		State.PATROL:
			velocity.x = facing * walk_speed
			var too_far := (global_position.x - _home_x) * facing > patrol_distance
			if is_on_wall() or not has_floor_ahead() or too_far:
				facing = -facing
			if sees:
				_enter(State.ALERT)

		State.ALERT:
			velocity.x = 0.0
			_face_player(p)
			if state_time >= alert_time:
				_enter(State.CHASE)

		State.CHASE:
			_face_player(p)
			_unseen_time = 0.0 if sees else _unseen_time + delta
			if _unseen_time > lose_interest_time or p == null or p.is_dead():
				_home_x = global_position.x
				_enter(State.PATROL)
				return
			var dx := p.global_position.x - global_position.x
			var dy := p.global_position.y - global_position.y
			if absf(dx) <= attack_range and absf(dy) < 36.0:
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
				velocity.x = 0.0  # don't lunge off a ledge
			if state_time >= attack_time:
				_enter(State.RECOVER)

		State.RECOVER:
			velocity.x = move_toward(velocity.x, 0.0, 1200.0 * delta)
			if state_time >= recover_time:
				_enter(State.CHASE)
		
		State.STUNNED:
			pass  # never runs: the Enemy base skips _think while stunned


func _on_stunned(_hit: HitInfo) -> void:
	_enter(State.STUNNED)  # also switches the attack hitbox off


func _on_stun_ended() -> void:
	if can_see_player(sight_range, sight_height, sight_range):
		_face_player(get_player())
		_enter(State.CHASE)
	else:
		_home_x = global_position.x
		_enter(State.PATROL)



func _face_player(p: Player) -> void:
	if p and absf(p.global_position.x - global_position.x) > 3.0:
		facing = 1 if p.global_position.x > global_position.x else -1


func _on_died(_hit: HitInfo) -> void:
	collision_layer = 0
	collision_mask = 3
	attack_hitbox.deactivate()


# --- Placeholder visuals ---------------------------------------------------------------

func _draw() -> void:
	var f := float(facing)
	var body := COLOR_BODY.lerp(Color.WHITE, hit_flash)
	var head := COLOR_HEAD.lerp(Color.WHITE, hit_flash)

	if dead:
		draw_body_rect(Rect2(-7, -30, 14, 21), COLOR_DARK)
		draw_body_rect(Rect2(-5, -39, 10, 9), COLOR_DARK.lightened(0.2))
		return

	var lean := 0.0
	match state:
		State.WINDUP:
			lean = -3.0 * f  # rearing back
			# Telegraph: flash between body colour and warning colour.
			if int(state_time * 16.0) % 2 == 0:
				body = body.lerp(COLOR_WARN, 0.7)
		State.ATTACK:
			lean = 3.0 * f
		State.STUNNED:
			lean = sin(Time.get_ticks_msec() * 0.012) * 2.0  # wobbling on its feet

	# Legs.
	var step := sin(Time.get_ticks_msec() * 0.02) * 3.0 if absf(velocity.x) > 7.5 else 0.0
	draw_line(Vector2(-3, -12), Vector2(-3 + step, 0), COLOR_DARK, 3.0)
	draw_line(Vector2(3, -12), Vector2(3 - step, 0), COLOR_DARK, 3.0)
	# Body and head.
	draw_rect(Rect2(-7 + lean, -30, 14, 20), body)
	draw_rect(Rect2(-5 + lean * 1.3, -39, 10, 9), head)
	# Arm with a baton: pulled back in windup, thrust out in attack.
	var shoulder := Vector2(lean + 3.0 * f, -26)
	var hand := shoulder + Vector2(6.0 * f, 8.0)
	match state:
		State.WINDUP:
			hand = shoulder + Vector2(-9.0 * f, -6.0)
		State.ATTACK:
			hand = shoulder + Vector2(18.0 * f, 2.0)
	draw_line(shoulder, hand, head, 3.0)
	draw_line(hand, hand + Vector2(8.0 * f, -2.0), COLOR_DARK, 3.0)
	
	if state == State.STUNNED:
		draw_stun_stars(Vector2(lean * 1.3, -42))
	
	# "!" over the head when alerted / winding up.
	if state == State.ALERT or state == State.WINDUP:
		var top := Vector2(lean, -51)
		draw_rect(Rect2(top.x - 1, top.y, 3, 6), COLOR_WARN)
		draw_rect(Rect2(top.x - 1, top.y + 8, 3, 3), COLOR_WARN)
