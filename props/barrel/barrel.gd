@tool
class_name Barrel
extends ThrowableProp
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
##   * The node rotates as it spins, and _draw() is in local space, so the drawing
##     rotates with it for free.
##
## Being armed (dangerous to whatever it flies or falls into) is handled by
## ThrowableProp, shared with the bottle: fast after a kick, or after falling far enough.
##
## Collision: body on "props" (layer 5), colliding with world, one_way, enemies
## and props, so it bumps into enemy bodies and other barrels. The player stands on it.

const COLOR_BODY := Color("32652fff")
const COLOR_BAND := Color("042a1dff")
const COLOR_ARMED := Color("8a591aff")

## Speed given by a kick (px/s), along the kick direction.
@export var kick_speed: float = 300.0
## Extra lift on every kick, so ground kicks arc instead of skidding (px/s).
@export var kick_lift: float = 165.0
## Spin a kick gives (rad/s), in the direction of the kick. ~25 is about four
## turns per second
@export var kick_spin: float = 25.0
## Knockback the barrel's hit gives, as a fraction of its speed.
@export var impact_force_ratio: float = 0.9
## Speed kept after hitting something (0-1).
@export var speed_kept_on_hit: float = 0.55

@onready var hurtbox: Hurtbox = $Hurtbox

## Half the size of the body: set from the collision shape.
var _half: Vector2 = Vector2(9.0, 12.0)
## Speed last physics frame: a bump's sound is as loud as the speed *before* it.
var _prev_speed: float = 0.0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	impact = $ImpactHitbox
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
	if _prev_speed < 90.0:
		return
	var loudness := clampf(inverse_lerp(90.0, 450.0, _prev_speed), 0.0, 1.0)
	Sfx.play(&"barrel_bounce", global_position, lerpf(-14.0, 0.0, loudness))
	if _prev_speed > 225.0:
		Juice.dust(global_position + Vector2(0.0, _half.y), Vector2.UP, 3, 0.8)


func _on_kicked(hit: HitInfo) -> void:
	# Tumble forward: top of the barrel goes the way you kicked.
	var side := signf(hit.direction.x) if absf(hit.direction.x) > 0.1 else signf(angular_velocity + 0.001)
	launch(hit.direction * kick_speed + Vector2(0.0, -kick_lift), side * kick_spin, hit.team)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_prev_speed = linear_velocity.length()
	_update_arming(delta)
	impact.force = _travel_velocity.length() * impact_force_ratio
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
