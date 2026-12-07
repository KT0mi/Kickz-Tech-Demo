class_name CameraRig
extends Camera2D
## Follow camera for a low-res pixel game.
##
## * Smooths toward the target itself (Camera2D's built-in smoothing is off), keeping
##   the smooth position as a float and rounding only the final position, so the
##   world moves in whole pixels and doesn't shimmer.
## * Looks ahead toward the mouse, like My Friend Pedro / Katana Zero. Uses the
##   mouse's *screen* offset from the centre, not its world position: the world
##   position moves with the camera and would feed back into itself.
## * Runs in _physics_process, in step with the player, to avoid jitter
##   between physics ticks and rendered frames.

@export var target_path: NodePath
## Higher = follows more tightly.
@export var follow_speed: float = 8.0
## Fraction of the mouse's distance from the screen centre to look ahead.
@export var mouse_lookahead: float = 0.2
@export var max_lookahead: float = 48.0
## Keep the target a bit below the screen centre (you need to see what's above and ahead).
@export var vertical_offset: float = -24.0

var _target: Node2D
var _smooth_pos: Vector2


func _ready() -> void:
	position_smoothing_enabled = false
	_target = get_node_or_null(target_path) as Node2D
	if _target:
		_smooth_pos = _desired_position()
		global_position = _smooth_pos.round()
		reset_smoothing()


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_target):
		return
	_smooth_pos = _smooth_pos.lerp(_desired_position(), 1.0 - exp(-follow_speed * delta))
	global_position = _smooth_pos.round()


func _desired_position() -> Vector2:
	var viewport_size := get_viewport_rect().size
	var mouse_offset := get_viewport().get_mouse_position() - viewport_size * 0.5
	var look := (mouse_offset * mouse_lookahead).limit_length(max_lookahead)
	return _target.global_position + Vector2(0.0, vertical_offset) + look
