@tool
class_name Bottle
extends RigidBody2D
## A glass bottle. Lying around it's harmless and in nobody's way. Kick it and it
## flies; the first thing it hits, it smashes on. If that's an enemy, the enemy is
## STUNNED (not killed). A shield blocks the stun (the bottle still smashes).
##
## Why it wasn't breaking: the ImpactHitbox was never switched on. A Hitbox only
## checks for hurtboxes while it's active (Hitbox.activate()), and nothing called
## that. Now _physics_process keeps it active while the bottle is armed, like the barrel.
## Also, a Hitbox only finds hurtboxes, never walls or floors, so smashing on
## level geometry needs a second check: body_entered (contact_monitor on).
##
## Collision (set in the scene):
##   layer 0 (none): nothing collides with the bottle, so the player and enemies
##     walk straight through it. You kick it through its Hurtbox instead.
##   mask world + one_way + props + physics_props: it bounces off the level,
##     crates and barrels, and smashes on them when armed.
##   The ImpactHitbox ignores team "prop": a bottle doesn't break crates or launch
##     barrels, it just smashes on them.

const COLOR_BODY := Color(0.145, 0.37, 0.055, 1.0)
const COLOR_LABEL := Color(0.732, 0.74, 0.577, 1.0)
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
## How long an enemy hit by it is stunned (s).
@export var stun_time: float = 1.5
## Right after a kick, touches don't count for this long (s): the bottle starts out
## resting on the floor, and that contact shouldn't smash it.
@export var arm_grace: float = 0.06

#Breaking
@export_group("Breaking")
## Glass pieces flying out when it breaks.
@export var debris_amount: int = 6

@onready var hurtbox: Hurtbox = $Hurtbox
@onready var impact: Hitbox = $ImpactHitbox

var _size := Vector2(4, 10)
var _broken: bool = false
var _pending_velocity: Variant = null  # Vector2 to apply in _integrate_forces, or null
var _pending_spin: float = 0.0
var _armed_team: StringName = &""
var _armed_time: float = 0.0
var _slow_time: float = 0.0
## Velocity the last time it was fast: the direction of its hit and of the shards.
var _travel_velocity: Vector2 = Vector2.ZERO

func _ready() -> void:
	if Engine.is_editor_hint():
		return
	hurtbox.team = &"prop"
	hurtbox.gives_footing = false
	hurtbox.hit_received.connect(_on_kicked)
	impact.stun = stun_time
	impact.ignore_teams = [&"prop"]
	impact.hit_landed.connect(_on_impact)
	# Report touches with the level, so an armed bottle can smash on walls and floors.
	contact_monitor = true
	max_contacts_reported = 2
	body_entered.connect(_on_body_entered)


func is_armed() -> bool:
	return _armed_team != &""

func _on_kicked(hit: HitInfo) -> void:
	if _broken:
		return
	_pending_velocity = hit.direction * kick_speed + Vector2(0.0, -kick_lift)
	# Tumble forward: top goes the way you kicked.
	var side := signf(hit.direction.x) if absf(hit.direction.x) > 0.1 else signf(angular_velocity + 0.001)
	_pending_spin = side * kick_spin
	_armed_team = hit.team
	_armed_time = 0.0
	_slow_time = 0.0
	impact.team = hit.team
	_travel_velocity = _pending_velocity
	sleeping = false

func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	if _pending_velocity != null:
		var v: Vector2 = _pending_velocity
		# Lift it off the floor first: a spinning box resting on the floor would
		# catch a corner on it and lose a third of its speed on the first frame.
		if v.y < 0.0:
			state.transform.origin.y -= 2.0  # off the floor first, so it doesn't catch on it
		state.linear_velocity = v
		state.angular_velocity = _pending_spin
		_pending_velocity = null

func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or _broken:
		return
	if is_armed() and _pending_velocity == null:
		_armed_time += delta
		if linear_velocity.length() >= lethal_speed:
			_slow_time = 0.0
			_travel_velocity = linear_velocity
		else:
			_slow_time += delta
			if _slow_time > disarm_delay:
				_armed_team = &""
	# The impact hitbox is only on while armed (this was the missing piece).
	if is_armed():
		var dir := _travel_velocity.normalized() if _travel_velocity != Vector2.ZERO else Vector2.RIGHT
		if not impact.is_active():
			impact.activate(dir)
		else:
			impact.direction = dir
	elif impact.is_active():
		impact.deactivate()
	queue_redraw()


## Hit an enemy's hurtbox (stunned, or blocked by a shield): smash.
func _on_impact(_target: Hurtbox, hit: HitInfo) -> void:
	_shatter(hit.direction)


## Hit the level, a crate or a barrel while flying: smash.
func _on_body_entered(_body: Node) -> void:
	if is_armed() and _armed_time >= arm_grace:
		_shatter(_travel_velocity.normalized())


func _shatter(direction: Vector2) -> void:
	if _broken:
		return
	_broken = true
	impact.deactivate()
	_spawn_debris(direction)
	var hit := HitInfo.create(self, _armed_team, direction, 0.0, 0)
	Events.prop_destroyed.emit(self, hit)
	queue_free()


## Glass shards: small, fast, and they bounce back a bit from where it hit.
func _spawn_debris(direction: Vector2) -> void:
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = debris_amount
	p.lifetime = 0.6
	p.explosiveness = 1.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_POINT
	p.direction = -direction if direction != Vector2.ZERO else Vector2.UP
	p.spread = 70.0
	p.initial_velocity_min = 40.0
	p.initial_velocity_max = 120.0
	p.gravity = Vector2(0, 600)
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.0
	p.color = COLOR_BODY.lightened(0.3)
	p.local_coords = false
	get_parent().add_child(p)
	p.global_position = global_position
	p.emitting = true
	p.finished.connect(p.queue_free)

func _draw() -> void:
	var body := COLOR_BODY
	if not Engine.is_editor_hint() and is_armed():
		body = body.lerp(COLOR_ARMED, 0.35)
	var pos := Vector2(-_size.x * 0.5, -_size.y)
	#Body
	draw_rect(Rect2(pos.x, pos.y + 4, 4, 6), body)
	#Neck
	draw_rect(Rect2(pos.x + 1, pos.y, 2, 4), body)
	#Label
	draw_rect(Rect2(pos.x, pos.y + 6, 4, 2), COLOR_LABEL)
