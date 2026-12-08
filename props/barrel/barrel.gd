@tool
class_name Barrel
extends RigidBody2D
## A physics prop: an upright barrel. Kick it and it launches along your kick,
## spinning end over end: way too hard for a normal person (superhuman legs).
## While it moves fast after a kick it's "armed": anything it touches with a
## Hurtbox of another team takes a hit (enemies die, crates break, shields bounce it).
##
## Unlike a crate it never breaks, so you can keep kicking it around. That's also
## why it gives no footing (Hurtbox.gives_footing = false): otherwise you could
## juggle it to stay in the air forever.
##
## Godot details:
##   * A RigidBody2D is moved by the physics engine. To set its velocity yourself
##     reliably you do it inside _integrate_forces(), where the engine hands you
##     its state. Setting linear_velocity from anywhere else can be overwritten
##     by the solver that frame. So a kick only *stores* the new velocity, and
##     _integrate_forces applies it.
##   * The node rotates as it spins, and _draw() is in local space, so the drawing
##     rotate with it for free.
##
## Collision: body on "physics_props" (layer 8), colliding with world, one_way,
## props (crates) and other barrels. The player collides with it (stands on it), but
## enemies don't: they walk through barrels, and a kicked barrel passes through
## enemies, its hitbox doing the hitting. If enemy and barrel bodies collide, a
## barrel blocks a chase, and a corpse launched into a barrel overlaps it, so the
## physics engine shoves them apart with a huge push that can fling the barrel out
## of the level.

const COLOR_BODY := Color("32652fff")
const COLOR_BAND := Color("042a1dff")
const COLOR_ARMED := Color("8a591aff")

## Speed given by a kick (px/s), along the kick direction.
@export var kick_speed: float = 250.0
## Extra lift on every kick, so ground kicks arc instead of skidding (px/s).
@export var kick_lift: float = 110.0
## Spin a kick gives (rad/s), in the direction of the kick. ~25 is about four
## turns per second
@export var kick_spin: float = 25.0
## Armed while faster than this (px/s).
@export var lethal_speed: float = 120.0
## Stays armed this long after dropping below lethal_speed (s). Needed because the
## barrel's body bumps into a target (and bounces, losing speed) on the same frame
## its hitbox starts overlapping the target's hurtbox, which only registers a
## physics frame later.
@export var disarm_delay: float = 0.1
## Knockback the barrel's hit gives, as a fraction of its speed.
@export var impact_force_ratio: float = 0.9
## Speed kept after hitting something (0-1).
@export var speed_kept_on_hit: float = 0.55

@onready var hurtbox: Hurtbox = $Hurtbox
@onready var impact: Hitbox = $ImpactHitbox

var _pending_velocity: Variant = null  # Vector2 to apply in _integrate_forces, or null
var _pending_spin: float = 0.0
var _armed_team: StringName = &""
var _slow_time: float = 0.0
## Velocity the last time it was fast: the direction and force of its hit, even
## if the body has already bounced off the target.
var _travel_velocity: Vector2 = Vector2.ZERO
## Half the size of the body: set from the collision shape.
var _half: Vector2 = Vector2(6.0, 8.0)
## Speed last physics frame: a bump's sound is as loud as the speed *before* it.
var _prev_speed: float = 0.0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	hurtbox.team = &"prop"
	hurtbox.gives_footing = false
	hurtbox.hit_received.connect(_on_kicked)
	impact.hit_landed.connect(_on_impact)
	var rect := ($CollisionShape2D as CollisionShape2D).shape as RectangleShape2D
	if rect:
		_half = rect.size * 0.5
	# Report touches, for the bump sound (off by default on rigid bodies).
	contact_monitor = true
	max_contacts_reported = 2
	body_entered.connect(_on_body_entered)


## Thud when it lands or bumps into something, louder the faster it was going.
func _on_body_entered(_body: Node) -> void:
	if _prev_speed < 60.0:
		return
	var loudness := clampf(inverse_lerp(60.0, 300.0, _prev_speed), 0.0, 1.0)
	Sfx.play(&"barrel_bounce", global_position, lerpf(-14.0, 0.0, loudness))
	if _prev_speed > 150.0:
		Juice.dust(global_position + Vector2(0.0, _half.y), Vector2.UP, 3, 0.8)


func is_armed() -> bool:
	return _armed_team != &""


func _on_kicked(hit: HitInfo) -> void:
	_pending_velocity = hit.direction * kick_speed + Vector2(0.0, -kick_lift)
	# Tumble forward: top of the barrel goes the way you kicked.
	var side := signf(hit.direction.x) if absf(hit.direction.x) > 0.1 else signf(angular_velocity + 0.001)
	_pending_spin = side * kick_spin
	_armed_team = hit.team
	impact.team = hit.team
	_slow_time = 0.0
	_travel_velocity = _pending_velocity
	sleeping = false


func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	if _pending_velocity != null:
		var v: Vector2 = _pending_velocity
		# Lift it off the floor first: a spinning box resting on the floor would
		# catch a corner on it and lose a third of its speed on the first frame.
		if v.y < 0.0:
			state.transform.origin.y -= 2.0
		state.linear_velocity = v
		state.angular_velocity = _pending_spin
		_pending_velocity = null


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_prev_speed = linear_velocity.length()
	if is_armed() and _pending_velocity == null:
		if linear_velocity.length() >= lethal_speed:
			_slow_time = 0.0
			_travel_velocity = linear_velocity
		else:
			_slow_time += delta
			if _slow_time > disarm_delay:
				_armed_team = &""
	# The impact hitbox is on while armed, aimed along the last fast motion.
	if is_armed():
		var dir := _travel_velocity.normalized() if _travel_velocity != Vector2.ZERO else Vector2.RIGHT
		impact.force = _travel_velocity.length() * impact_force_ratio
		if not impact.is_active():
			impact.activate(dir)
		else:
			impact.direction = dir
	elif impact.is_active():
		impact.deactivate()
	queue_redraw()


## Hit something: lose speed. It carries on through what it killed or broke,
## and a shield sends it back the way it came.
## (Uses the velocity from before any physical bounce off the target's body.)
func _on_impact(_target: Hurtbox, hit: HitInfo) -> void:
	var v := _travel_velocity * speed_kept_on_hit
	if hit.blocked:
		v.x = -v.x
	_pending_velocity = v
	_pending_spin = angular_velocity * speed_kept_on_hit


func _draw() -> void:
	var body := COLOR_BODY
	if not Engine.is_editor_hint() and is_armed():
		body = body.lerp(COLOR_ARMED, 0.35)
	var w := _half.x
	var h := _half.y
	# Staves bulge out a little in the middle, narrower at the rims.
	draw_rect(Rect2(-w + 1, -h, w * 2 - 2, h * 2), body)
	draw_rect(Rect2(-w, -h + 3, w * 2, h * 2 - 6), body)
	# Rims and two hoops, so you can see it spin.
	draw_rect(Rect2(-w + 1, -h, w * 2 - 2, 1), COLOR_BAND)
	draw_rect(Rect2(-w + 1, h - 1, w * 2 - 2, 1), COLOR_BAND)
	draw_rect(Rect2(-w, -h + 4, w * 2, 1), COLOR_BAND)
	draw_rect(Rect2(-w, h - 5, w * 2, 1), COLOR_BAND)
	# Bung near the top: shows which way up it is.
	draw_rect(Rect2(-1, -h + 1, 2, 2), COLOR_BAND.lightened(0.15))
