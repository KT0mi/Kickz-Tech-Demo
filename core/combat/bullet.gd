class_name Bullet
extends Node2D
## A fast, tiny projectile. Spawned by Bullet.fire(); a soldier's pistol uses it.
##
## Movement: no physics body. A bullet at 675 px/s moves ~11 px per frame, more than
## a thin wall or a hurtbox edge, so a moving collider could pass straight through
## things ("tunnelling"). Instead, every frame it casts a ray along the stretch it's
## about to travel and stops at the first thing on it.
##
## What it hits:
##   * walls and solid props (crates, barrels): stops. Props are cover; it doesn't
##     break or launch them.
##   * hurtboxes of another team: the hit goes through Hurtbox.take_hit() like a kick,
##     so the player dies, enemies die, and a shield blocks it (the bullet sparks off)
##   * one-way platforms: flies through them
##
## Deflecting: while the player's kick is ACTIVE, a bullet that passes within
## `deflect_radius` of the kicking leg is deflected. It goes off ALONG THE KICK'S AIM,
## not back the way it came (unlike Katana Zero), so hitting the shooter means aiming
## your kick at him. Deflecting doesn't use up the kick: it can still hit a wall or an
## enemy on the same frames. A deflected bullet joins the player's team.
##
## Drawing: a 1 px head and a short trail. The trail length comes from the bullet's
## velocity, not from how far it moved this frame, so it stays visible in slow motion.

const MASK_SOLID := 1 | 16       # world, props (crates, barrels). Not one_way (2).
const MASK_HURTBOX := 64
const COLOR_ENEMY := Color("ffe9a8")
const COLOR_ENEMY_TRAIL := Color("ff8a3d")
const COLOR_PLAYER := Color("ffffff")
const COLOR_PLAYER_TRAIL := Color("7fe8ff")

## Speed multiplier when deflected: deflected bullets come back faster.
@export var deflect_speed_mult: float = 1.3
## How close (px) to the kicking leg a bullet must pass to be deflected. Generous on
## purpose: the leg is only a line, and the bullet moves ~8 px a frame.
@export var deflect_radius: float = 9.0
## Trail length, as seconds of travel (0.025 s at 675 px/s = 17 px).
@export var trail_time: float = 0.025
## Freed after this long, wherever it is (s).
@export var max_lifetime: float = 3.0

var velocity: Vector2 = Vector2.ZERO
var team: StringName = &"enemy"
## Who fired it (or who deflected it): HitInfo.source of its hit.
var source: Node
var force: float = 240.0
var deflected: bool = false

var _age: float = 0.0
var _done: bool = false


## Spawn a bullet into the current scene.
static func fire(parent: Node, from: Vector2, direction: Vector2, speed: float,
		p_team: StringName, p_source: Node) -> Bullet:
	var b := Bullet.new()
	b.velocity = direction.normalized() * speed
	b.team = p_team
	b.source = p_source
	b.z_index = 20
	parent.add_child(b)
	b.global_position = from
	return b


func _physics_process(delta: float) -> void:
	if _done:
		return
	_age += delta
	if _age > max_lifetime:
		queue_free()
		return
	var from := global_position
	var to := from + velocity * delta

	if _try_deflect(from, to):
		return
	if _try_hit(from, to):
		return
	global_position = to
	queue_redraw()


# --- Deflection --------------------------------------------------------------------------

func _try_deflect(from: Vector2, to: Vector2) -> bool:
	if team == Player.TEAM:
		return false
	var p := get_tree().get_first_node_in_group("player") as Player
	if p == null or not p.is_kick_active():
		return false
	var leg := p.get_kick_segment()
	var pts := Geometry2D.get_closest_points_between_segments(from, to, leg[0], leg[1])
	if pts[0].distance_to(pts[1]) > deflect_radius:
		return false
	deflect(p, pts[0], p.kick_aim)
	return true


## Send the bullet off along `direction` on the player's team.
func deflect(by: Node, at: Vector2, direction: Vector2) -> void:
	var speed := velocity.length() * deflect_speed_mult
	velocity = direction.normalized() * speed
	team = Player.TEAM
	source = by
	deflected = true
	_age = 0.0
	global_position = at
	queue_redraw()
	Events.bullet_deflected.emit(self, by)


# --- Hitting -----------------------------------------------------------------------------

## Cast along this frame's travel. Returns true if the bullet ended.
func _try_hit(from: Vector2, to: Vector2) -> bool:
	var space := get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(from, to, MASK_SOLID | MASK_HURTBOX)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.hit_from_inside = true  # point-blank: the muzzle can start inside a hurtbox
	var exclude: Array[RID] = []
	for i in 6:  # skip past things it doesn't interact with, up to a few
		query.exclude = exclude
		var r := space.intersect_ray(query)
		if r.is_empty():
			return false
		var hurtbox := r.collider as Hurtbox
		if hurtbox == null:
			_end(r.position, r.normal)  # a wall or a solid prop
			return true
		if hurtbox.team == &"prop" or not hurtbox.can_be_hit_by(team):
			exclude.append(r.rid)  # own team, props (their bodies stop it instead), dead things
			continue
		var hit := HitInfo.create(source, team, velocity.normalized(), force)
		if hurtbox.take_hit(hit):
			_end(r.position, -velocity.normalized() if hit.blocked else Vector2.ZERO, hit.blocked)
			return true
		exclude.append(r.rid)
	return false


func _end(at: Vector2, normal: Vector2, blocked: bool = false) -> void:
	_done = true
	Events.bullet_impact.emit(self, at, normal, blocked)
	queue_free()


# --- Drawing -----------------------------------------------------------------------------

func _draw() -> void:
	var trail := -velocity * trail_time
	var head_color := COLOR_PLAYER if deflected else COLOR_ENEMY
	var trail_color := COLOR_PLAYER_TRAIL if deflected else COLOR_ENEMY_TRAIL
	draw_line(trail, trail * 0.3, Color(trail_color, 0.35), 1.0)
	draw_line(trail * 0.3, Vector2.ZERO, trail_color, 1.0)
	draw_rect(Rect2(-0.5, -0.5, 1.0, 1.0), head_color)
