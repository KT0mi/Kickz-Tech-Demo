extends Node2D
## World-space debug drawing for the player: aim and kick reach, the last
## kick contact and its surface normal, velocity, and a trail of past positions
## (handy for comparing jump arcs while tuning). Toggled with F1 via Game.debug_visible.
##
## top_level = true, so this node ignores the Player's transform and draws in global coordinates.

const TRAIL_LENGTH := 120  # 2 seconds at 60 ticks

@onready var player: Player = owner as Player

var _trail: PackedVector2Array = []


func _ready() -> void:
	top_level = true
	global_position = Vector2.ZERO
	z_index = 100


func _physics_process(_delta: float) -> void:
	_trail.append(player.global_position)
	if _trail.size() > TRAIL_LENGTH:
		_trail.remove_at(0)


func _process(_delta: float) -> void:
	visible = Game.debug_visible
	if visible:
		queue_redraw()


func _draw() -> void:
	var hip := player.hip.global_position
	var aim := player.get_aim()
	var reach := player.tuning.kick_reach

	# Trail: dots, brighter = newer.
	for i in _trail.size():
		var alpha := float(i) / TRAIL_LENGTH
		draw_rect(Rect2(_trail[i], Vector2.ONE), Color(0.4, 0.9, 1.0, alpha * 0.6))

	# Aim line and reach circle (cast radius included).
	var radius := (player.surface_cast.shape as CircleShape2D).radius
		# Yellow = a kick would come out. Red = no footing and nothing to push against: it would flail.
	var aim_color := Color(1, 1, 0, 0.5)
	if not player.is_on_floor() and player.footing <= 0 and not player.restores_footing(player.probe_surface(aim)):
		aim_color = Color(1, 0.25, 0.25, 0.7)
	draw_line(hip, hip + aim * reach, aim_color, 1.0)
	draw_arc(hip + aim * reach, radius, 0.0, TAU, 12, aim_color, 1.0)

	# Would a kick right now be a floor kick (instant jump)?
	if player.can_floor_kick() and aim.y >= player.tuning.floor_kick_min_aim_y:
		draw_rect(Rect2(player.global_position + Vector2(-6, 1), Vector2(12, 1)), Color(0.3, 1, 0.3, 0.8))

	# Last contact point and normal.
	if player.last_contact_normal != Vector2.ZERO:
		var p := player.last_contact_point
		draw_line(p, p + player.last_contact_normal * 10.0, Color(1, 0.3, 0.3), 1.0)
		draw_rect(Rect2(p - Vector2.ONE, Vector2(2, 2)), Color(1, 0.3, 0.3))

	# Velocity (scaled down).
	draw_line(player.global_position + Vector2(0, -12), player.global_position + Vector2(0, -12) + player.velocity * 0.1, Color(0.5, 1, 0.5, 0.7), 1.0)
