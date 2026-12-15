class_name Enemy
extends CharacterBody2D
## Base class for everything the player fights.
##
## Handles what every enemy has in common:
##   * a Hurtbox child named "Hurtbox": one kick and it's dead (Katana Zero style),
##     unless `invulnerable` (training dummy)
##   * gravity
##   * death: the body is launched along the kick, spins, bounces off walls and
##     stays on the floor as a corpse
## Subclasses implement _think(delta) (AI, runs only while alive) and draw themselves.
##
## Collision: body on "enemies" (layer 4), colliding with world + one_way. The
## player's body doesn't collide with enemies, so you pass through them.
## Stun (a bottle): stun(hit) starts a timer here, and the subclass is told through
## _on_stunned(hit) / _on_stun_ended() so it can switch its own state machine into
## and out of a STUNNED state. While stunned, _think isn't called: it can't act,
## it just slides to a stop. A stunned enemy still dies to a kick.
##
## Shove (Katana Zero style): try_shove(delta) lets an enemy push the player away
## after they've stood inside its body for a moment. Opt-in per enemy.
##
## Collision: body on "enemies" (layer 4), colliding with world, one_way and props
## (crates). NOT physics_props (barrels) or bottles: enemies walk through those. The
## player's body doesn't collide with enemies, so you pass through them (and the
## shield grunt shoves you for it).


signal died(hit: HitInfo)
signal stunned(hit: HitInfo)

const TEAM := &"enemy"

@export var gravity: float = 1350.0
@export var max_fall_speed: float = 630.0
## Takes hits (flash, wobble) but never dies. For the training dummy.
@export var invulnerable: bool = false

@export_group("Stun")
## Knocked back this fast (px/s) when stunned.
@export var stun_knockback: float = 90.0
@export var stun_friction: float = 450.0

@export_group("Shove")
## How long (s) the player has to stay inside this enemy's body before it shoves.
## Short on purpose: running through still gets you shoved (crossing takes ~0.15 s).
@export var shove_delay: float = 0.08
## Overlap zone, measured between the two bodies' centres (px).
@export var shove_reach: Vector2 = Vector2(18.0, 30.0)

@onready var hurtbox: Hurtbox = $Hurtbox

var dead: bool = false
## +1 facing right, -1 facing left.
var facing: int = 1
## 1 right after being hit, fades to 0. Visuals use it for a white flash.
var hit_flash: float = 0.0
var hits_taken: int = 0
## Corpse spin (radians), for the visuals.
var corpse_angle: float = 0.0
var _corpse_spin_speed: float = 0.0

var _player: Player

## Time left stunned (s). Above 0 = stunned.
var stun_left: float = 0.0
## Time the player has been inside this enemy's body, and the side they came in from.
var _overlap_time: float = 0.0
var _overlap_side: int = 0

func _ready() -> void:
	hurtbox.team = TEAM
	hurtbox.hit_received.connect(_on_hit)


func _physics_process(delta: float) -> void:
	hit_flash = move_toward(hit_flash, 0.0, delta * 6.0)
	if dead:
		_corpse_physics(delta)
	elif stun_left > 0.0:
		stun_left -= delta
		velocity.x = move_toward(velocity.x, 0.0, stun_friction * delta)
		_apply_gravity(delta)
		move_and_slide()
		if stun_left <= 0.0:
			stun_left = 0.0
			_on_stun_ended()
	else:
		_think(delta)
		_apply_gravity(delta)
		move_and_slide()
	queue_redraw()


## Override in subclasses: set velocity.x, facing, state... Gravity is applied after.
func _think(_delta: float) -> void:
	pass

## Override to block some hits (a shield). A blocked hit does no damage, and the
## attacker is told through hit.blocked.
func _blocks_hit(_hit: HitInfo) -> bool:
	return false


## Override to react to a blocked hit.
func _on_blocked(_hit: HitInfo) -> void:
	pass


## Where a hit came from, as -1 (left of this enemy) or +1 (right).
## Uses the attacker's position, falling back to the hit direction.
func hit_side(hit: HitInfo) -> int:
	var src := hit.source as Node2D
	if src and absf(src.global_position.x - global_position.x) > 1.0:
		return 1 if src.global_position.x > global_position.x else -1
	return -1 if hit.direction.x > 0.0 else 1


## Override to react to a hit that didn't kill (only happens when invulnerable).
func _on_hit_survived(_hit: HitInfo) -> void:
	pass


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y = minf(velocity.y + gravity * delta, max_fall_speed)


func _on_hit(hit: HitInfo) -> void:
	if _blocks_hit(hit):
		hit.blocked = true
		_on_blocked(hit)
		return
	hits_taken += 1
	hit_flash = 1.0
	if hit.stun > 0.0:
		stun(hit)
		return
	if invulnerable:
		_on_hit_survived(hit)
		return
	die(hit)


func die(hit: HitInfo) -> void:
	if dead:
		return
	dead = true
	hurtbox.active = false
	# Kicked bodies fly: along the kick, with some lift so they arc.
	velocity = hit.direction * hit.force + Vector2(0.0, -180.0)
	_corpse_spin_speed = signf(hit.direction.x if hit.direction.x != 0.0 else 1.0) * 14.0
	_on_died(hit)
	died.emit(hit)
	Events.enemy_killed.emit(self, hit)


## Override for enemy-specific cleanup (switch off attack hitboxes...).
func _on_died(_hit: HitInfo) -> void:
	pass

## Stunned for hit.stun seconds (doesn't stack: the longer of the two wins).
func stun(hit: HitInfo) -> void:
	if dead:
		return
	stun_left = maxf(stun_left, hit.stun)
	_overlap_time = 0.0
	var push := signf(hit.direction.x) if absf(hit.direction.x) > 0.1 else -float(facing)
	velocity.x = push * stun_knockback
	_on_stunned(hit)
	stunned.emit(hit)
	Events.enemy_stunned.emit(self, hit)


func is_stunned() -> bool:
	return stun_left > 0.0


## Override: enter your STUNNED state (switch off attack hitboxes, lower shields...).
func _on_stunned(_hit: HitInfo) -> void:
	pass


## Override: leave your STUNNED state.
func _on_stun_ended() -> void:
	pass


func _corpse_physics(delta: float) -> void:
	_apply_gravity(delta)
	var vx_before := velocity.x
	move_and_slide()
	if is_on_wall():
		velocity.x = -vx_before * 0.4  # bounce off walls
		_corpse_spin_speed *= -0.6
	if is_on_floor():
		velocity.x = move_toward(velocity.x, 0.0, 750.0 * delta)
		_corpse_spin_speed = move_toward(_corpse_spin_speed, 0.0, 60.0 * delta)
		# Settle lying flat (±90°).
		var flat := PI * 0.5 * signf(corpse_angle if corpse_angle != 0.0 else 1.0)
		corpse_angle = lerp_angle(corpse_angle, flat, 1.0 - exp(-12.0 * delta))
	else:
		corpse_angle += _corpse_spin_speed * delta


# --- Helpers for subclasses -----------------------------------------------------------

## Call every frame from the states where this enemy may shove. Returns the direction
## to shove the player (+1 / -1) once they've been inside its body for shove_delay,
## otherwise 0. The direction is the side they walked in from, so walking *through*
## an enemy sends you back where you came from.
func try_shove(delta: float) -> int:
	var p := get_player()
	if p == null or not p.can_act() or not p.is_on_floor():
		_overlap_time = 0.0
		return 0
	var d := p.global_position - global_position
	if absf(d.x) > shove_reach.x or absf(d.y) > shove_reach.y:
		_overlap_time = 0.0
		return 0
	if _overlap_time == 0.0:
		_overlap_side = 1 if d.x > 0.0 else -1
		if absf(d.x) < 1.0:
			_overlap_side = facing
	_overlap_time += delta
	if _overlap_time < shove_delay:
		return 0
	_overlap_time = 0.0
	p.shove(_overlap_side)
	return _overlap_side


## Little stars circling over the head while stunned.
func draw_stun_stars(head_top: Vector2, color: Color = Color("ffd166")) -> void:
	var t := Time.get_ticks_msec() * 0.008
	for i in 3:
		var a := t + TAU * i / 3.0
		var pos := head_top + Vector2(cos(a) * 7.5, sin(a) * 2.0 - 3.0)
		draw_rect(Rect2(pos.round() - Vector2(0.5, 0.5), Vector2(1, 1)), color)


func get_player() -> Player:
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Player
	return _player


## Can this enemy see the player? In range, roughly at its height, in front of it
## (or very close behind), and no wall in between.
func can_see_player(sight_range: float, sight_height: float, back_range: float = 30.0) -> bool:
	var p := get_player()
	if p == null or p.is_dead():
		return false
	var to := p.global_position - global_position
	if absf(to.y) > sight_height or absf(to.x) > sight_range:
		return false
	var in_front := signf(to.x) == float(facing) or to.x == 0.0
	if not in_front and absf(to.x) > back_range:
		return false
	var eye := global_position + Vector2(0.0, -27.0)
	var query := PhysicsRayQueryParameters2D.create(eye, p.global_position + Vector2(0.0, -18.0), 1)
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()


## Is there floor just ahead of this enemy's feet? (Don't walk off ledges.)
func has_floor_ahead(distance: float = 12.0) -> bool:
	var from := global_position + Vector2(facing * distance, -6.0)
	var query := PhysicsRayQueryParameters2D.create(from, from + Vector2(0.0, 21.0), 3)
	return not get_world_2d().direct_space_state.intersect_ray(query).is_empty()


## Draw a rectangle rotated around the feet: lets corpses tumble without rotating the node
## (rotating the CharacterBody2D itself would mess with floor detection).
func draw_body_rect(rect: Rect2, color: Color) -> void:
	if corpse_angle == 0.0:
		draw_rect(rect, color)
		return
	var pivot := Vector2(0.0, -9.0)
	draw_set_transform(pivot, corpse_angle)
	draw_rect(Rect2(rect.position - pivot, rect.size), color)
	draw_set_transform(Vector2.ZERO, 0.0)
