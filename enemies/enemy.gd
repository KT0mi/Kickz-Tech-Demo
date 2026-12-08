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

signal died(hit: HitInfo)

const TEAM := &"enemy"

@export var gravity: float = 900.0
@export var max_fall_speed: float = 420.0
## Takes hits (flash, wobble) but never dies. For the training dummy.
@export var invulnerable: bool = false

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


func _ready() -> void:
	hurtbox.team = TEAM
	hurtbox.hit_received.connect(_on_hit)


func _physics_process(delta: float) -> void:
	hit_flash = move_toward(hit_flash, 0.0, delta * 6.0)
	if dead:
		_corpse_physics(delta)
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
	velocity = hit.direction * hit.force + Vector2(0.0, -120.0)
	_corpse_spin_speed = signf(hit.direction.x if hit.direction.x != 0.0 else 1.0) * 14.0
	_on_died(hit)
	died.emit(hit)
	Events.enemy_killed.emit(self, hit)


## Override for enemy-specific cleanup (switch off attack hitboxes...).
func _on_died(_hit: HitInfo) -> void:
	pass


func _corpse_physics(delta: float) -> void:
	_apply_gravity(delta)
	var vx_before := velocity.x
	move_and_slide()
	if is_on_wall():
		velocity.x = -vx_before * 0.4  # bounce off walls
		_corpse_spin_speed *= -0.6
	if is_on_floor():
		velocity.x = move_toward(velocity.x, 0.0, 500.0 * delta)
		_corpse_spin_speed = move_toward(_corpse_spin_speed, 0.0, 60.0 * delta)
		# Settle lying flat (±90°).
		var flat := PI * 0.5 * signf(corpse_angle if corpse_angle != 0.0 else 1.0)
		corpse_angle = lerp_angle(corpse_angle, flat, 1.0 - exp(-12.0 * delta))
	else:
		corpse_angle += _corpse_spin_speed * delta


# --- Helpers for subclasses -----------------------------------------------------------

func get_player() -> Player:
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Player
	return _player


## Can this enemy see the player? In range, roughly at its height, in front of it
## (or very close behind), and no wall in between.
func can_see_player(sight_range: float, sight_height: float, back_range: float = 20.0) -> bool:
	var p := get_player()
	if p == null or p.is_dead():
		return false
	var to := p.global_position - global_position
	if absf(to.y) > sight_height or absf(to.x) > sight_range:
		return false
	var in_front := signf(to.x) == float(facing) or to.x == 0.0
	if not in_front and absf(to.x) > back_range:
		return false
	var eye := global_position + Vector2(0.0, -18.0)
	var query := PhysicsRayQueryParameters2D.create(eye, p.global_position + Vector2(0.0, -12.0), 1)
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()


## Is there floor just ahead of this enemy's feet? (Don't walk off ledges.)
func has_floor_ahead(distance: float = 8.0) -> bool:
	var from := global_position + Vector2(facing * distance, -4.0)
	var query := PhysicsRayQueryParameters2D.create(from, from + Vector2(0.0, 14.0), 3)
	return not get_world_2d().direct_space_state.intersect_ray(query).is_empty()


## Draw a rectangle rotated around the feet: lets corpses tumble without rotating the node
## (rotating the CharacterBody2D itself would mess with floor detection).
func draw_body_rect(rect: Rect2, color: Color) -> void:
	if corpse_angle == 0.0:
		draw_rect(rect, color)
		return
	var pivot := Vector2(0.0, -6.0)
	draw_set_transform(pivot, corpse_angle)
	draw_rect(Rect2(rect.position - pivot, rect.size), color)
	draw_set_transform(Vector2.ZERO, 0.0)
