@tool
class_name ThrowableProp
extends RigidBody2D
## What the barrel and the bottle share: being kicked, and being "armed" (dangerous
## to whatever it flies into) while it moves like a projectile.
##
## When is a prop armed?
##   * FAST: it was kicked, and it's still moving faster than lethal_speed.
##   * FALLING: it has dropped at least lethal_fall_distance since the top of its
##     arc. That covers both:
##       - a kick straight up: it slows down at the top (disarms), then comes back
##         down and arms again once it has fallen far enough.
##       - a prop that was never kicked and falls off a ledge or a crate.
##
## Who does it hurt? The team that last kicked it ("owner"), kept until the prop
## comes to rest. A prop nobody kicked uses fall_team, the player's team by default:
## a falling barrel is your weapon, it doesn't hurt you.
##
## Godot details:
##   * A RigidBody2D is moved by the physics engine. To set its velocity yourself
##     reliably you do it inside _integrate_forces(), where the engine hands you
##     its state. So a kick only *stores* the new velocity (launch()), and
##     _integrate_forces applies it.
##   * Subclasses call _update_arming(delta) from their _physics_process, and get
##     the impact Hitbox switched on and off for them.

## Armed while faster than this, after a kick (px/s).
@export var lethal_speed: float = 180.0
## Armed while falling, once it has dropped this far since the top of its arc (px).
## Kicked or not.
@export var lethal_fall_distance: float = 36.0
## Stays armed this long after it stops being fast or falling (s). The body can bump
## into a target (and bounce, losing speed) a physics frame before its hitbox
## registers the overlap.
@export var disarm_delay: float = 0.1
## Slower than this for rest_time seconds = at rest: it forgets who kicked it (px/s).
@export var rest_speed: float = 30.0
@export var rest_time: float = 0.25
## Team of a prop that falls without having been kicked.
@export var fall_team: StringName = &"player"

## The subclass's ImpactHitbox node (set in its _ready): switched on while armed.
var impact: Hitbox

## The team of whoever kicked it last, until it comes to rest ("" = nobody).
var _owner_team: StringName = &""
## The team it hurts while armed ("" = not armed).
var _armed_team: StringName = &""
var _slow_time: float = 0.0
var _rest_time: float = 0.0
## Highest point (smallest y) since it last stopped going up.
var _apex_y: float = 0.0
## Time since the last kick (s). Starts huge: a prop placed in the level was never kicked.
var _since_launch: float = INF
## Velocity the last time it was armed: the direction and force of its hit, even if
## the body has already bounced off the target.
var _travel_velocity: Vector2 = Vector2.ZERO
var _pending_velocity: Variant = null  # Vector2 to apply in _integrate_forces, or null
var _pending_spin: float = 0.0


func is_armed() -> bool:
	return _armed_team != &""


## How far it has fallen since the top of its arc (0 while going up or resting).
func fall_distance() -> float:
	return maxf(global_position.y - _apex_y, 0.0) if linear_velocity.y > 0.0 else 0.0


## Throw it: velocity and spin are applied on the next physics step, `team` owns it.
func launch(velocity: Vector2, spin: float, team: StringName) -> void:
	_pending_velocity = velocity
	_pending_spin = spin
	_owner_team = team
	_since_launch = 0.0
	_rest_time = 0.0
	_apex_y = global_position.y
	_arm(team, velocity)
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


func _arm(team: StringName, velocity: Vector2) -> void:
	_armed_team = team
	_slow_time = 0.0
	_travel_velocity = velocity


func _update_arming(delta: float) -> void:
	_since_launch += delta
	if _pending_velocity == null:
		var v := linear_velocity
		# Going up (or level): this is the new top of the arc.
		if v.y <= 0.0:
			_apex_y = global_position.y
		# Settled down: nobody owns it any more.
		if v.length() < rest_speed:
			_rest_time += delta
			if _rest_time >= rest_time:
				_owner_team = &""
		else:
			_rest_time = 0.0

		var fast := _owner_team != &"" and v.length() >= lethal_speed
		var dropping := v.y > 0.0 and global_position.y - _apex_y >= lethal_fall_distance
		if fast or dropping:
			_arm(_owner_team if _owner_team != &"" else fall_team, v)
		elif is_armed():
			_slow_time += delta
			if _slow_time > disarm_delay:
				_armed_team = &""

	# The impact hitbox is on while armed, aimed along the last armed motion.
	if impact == null:
		return
	if is_armed():
		var dir := _travel_velocity.normalized() if _travel_velocity != Vector2.ZERO else Vector2.DOWN
		impact.team = _armed_team
		if not impact.is_active():
			impact.activate(dir)
		else:
			impact.direction = dir
	elif impact.is_active():
		impact.deactivate()
