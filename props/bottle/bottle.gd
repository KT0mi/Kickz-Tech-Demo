@tool
class_name Bottle
extends RigidBody2D

const COLOR_BODY := Color(0.145, 0.37, 0.055, 1.0)
const COLOR_LABEL := Color(0.732, 0.74, 0.577, 1.0)
const COLOR_ARMED := Color("8a591aff")

var _size := Vector2(4, 10)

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

#Breaking
## Pieces flying out when it breaks.
@export var debris_amount: int = 3
var _broken: bool = false

@onready var hurtbox: Hurtbox = $Hurtbox
@onready var impact: Hitbox = $ImpactHitbox

var _pending_velocity: Variant = null  # Vector2 to apply in _integrate_forces, or null
var _pending_spin: float = 0.0
var _armed_team: StringName = &""
## Velocity the last time it was fast: the direction and force of its hit, even
## if the body has already bounced off the target.
var _travel_velocity: Vector2 = Vector2.ZERO

func _ready() -> void:
	if Engine.is_editor_hint():
		return
	hurtbox.team = &"prop"
	hurtbox.gives_footing = false
	hurtbox.hit_received.connect(_on_kicked)
	impact.hit_landed.connect(_on_impact)

func is_armed() -> bool:
	return _armed_team != &""

func _on_kicked(hit: HitInfo) -> void:
	_pending_velocity = hit.direction * kick_speed + Vector2(0.0, -kick_lift)
	# Tumble forward: top of the barrel goes the way you kicked.
	var side := signf(hit.direction.x) if absf(hit.direction.x) > 0.1 else signf(angular_velocity + 0.001)
	_pending_spin = side * kick_spin
	_armed_team = hit.team
	impact.team = hit.team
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

func _spawn_debris(hit: HitInfo) -> void:
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = debris_amount
	p.lifetime = 0.8
	p.explosiveness = 1.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_POINT
	p.direction = hit.direction
	p.spread = 50.0
	p.initial_velocity_min = 60.0
	p.initial_velocity_max = 160.0
	p.gravity = Vector2(0, 600)
	p.scale_amount_min = 2.0
	p.scale_amount_max = 3.0
	p.color = COLOR_BODY
	p.global_position = global_position
	get_parent().add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)

func _on_impact(_target: Hurtbox, hit: HitInfo) -> void:
	if _broken:
		return
	_broken = true
	_spawn_debris(hit)
	Events.prop_destroyed.emit(self, hit)
	queue_free()

func _draw() -> void:
	var body := COLOR_BODY
	if not Engine.is_editor_hint() and is_armed():
		body = body.lerp(COLOR_ARMED, 0.35)
	var pos := Vector2(-_size.x * 0.5, -_size.y)
	#Body
	draw_rect(Rect2(pos.x, pos.y+ 4, 4, 6), body)
	#Neck
	draw_rect(Rect2(pos.x+1, pos.y, 2, 4), body)
	#Label
	draw_rect(Rect2(pos.x, pos.y+ 6, 4, 2), COLOR_LABEL)
