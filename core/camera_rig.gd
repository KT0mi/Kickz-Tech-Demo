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
## * Shake (milestone 5) goes in `offset`, not the position, so it never disturbs
##   the follow. It's updated in _process on the *real* clock: during a hitstop the
##   game's time is frozen (delta = 0) but the screen should still shake.
##     trauma: 0-1, adds up, fades out. Shake amount = trauma², so it ramps hard.
##     punch:  a single nudge along a direction that springs back (with a bit of overshoot).

@export var target_path: NodePath
## Higher = follows more tightly.
@export var follow_speed: float = 8.0
## Fraction of the mouse's distance from the screen centre to look ahead.
@export var mouse_lookahead: float = 0.2
@export var max_lookahead: float = 48.0
## Keep the target a bit below the screen centre (you need to see what's above and ahead).
@export var vertical_offset: float = -24.0

@export_group("Shake")
## Biggest shake offset (px) at full trauma.
@export var max_shake: float = 6.0
## Trauma lost per second.
@export var trauma_decay: float = 1.8
## How fast the shake wobbles.
@export var shake_frequency: float = 30.0
## Punch spring: stiffness and damping. Lower damping = more wobble after the punch.
@export var punch_stiffness: float = 700.0
@export var punch_damping: float = 22.0

var _target: Node2D
var _smooth_pos: Vector2

var trauma: float = 0.0
var _punch: Vector2 = Vector2.ZERO
var _punch_vel: Vector2 = Vector2.ZERO
var _noise := FastNoiseLite.new()
var _noise_t: float = 0.0
var _last_usec: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keep shaking through debug freeze too
	_noise.seed = randi()
	_noise.frequency = 1.0
	_last_usec = Time.get_ticks_usec()
	position_smoothing_enabled = false
	_target = get_node_or_null(target_path) as Node2D
	if _target:
		_smooth_pos = _desired_position()
		global_position = _smooth_pos.round()
		reset_smoothing()


func _physics_process(delta: float) -> void:
	if get_tree().paused or not is_instance_valid(_target):
		return
	_smooth_pos = _smooth_pos.lerp(_desired_position(), 1.0 - exp(-follow_speed * delta))
	global_position = _smooth_pos.round()


func _desired_position() -> Vector2:
	var viewport_size := get_viewport_rect().size
	var mouse_offset := get_viewport().get_mouse_position() - viewport_size * 0.5
	var look := (mouse_offset * mouse_lookahead).limit_length(max_lookahead)
	return _target.global_position + Vector2(0.0, vertical_offset) + look


# --- Shake ------------------------------------------------------------------------------

func add_trauma(amount: float) -> void:
	trauma = minf(trauma + amount, 1.0)


func punch(direction: Vector2, strength: float) -> void:
	if direction == Vector2.ZERO:
		return
	# Initial velocity chosen so the peak offset comes out at about `strength` px.
	_punch_vel += direction.normalized() * strength * sqrt(punch_stiffness) * 1.6


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var dt := minf((now - _last_usec) / 1_000_000.0, 0.05)
	_last_usec = now

	trauma = maxf(trauma - trauma_decay * dt, 0.0)
	_noise_t += dt * shake_frequency
	var amount := trauma * trauma * max_shake
	var shake := Vector2(_noise.get_noise_2d(_noise_t, 0.0), _noise.get_noise_2d(0.0, _noise_t)) * 2.0 * amount

	# Damped spring pulling the punch offset back to zero.
	var accel := -_punch * punch_stiffness - _punch_vel * punch_damping
	_punch_vel += accel * dt
	_punch += _punch_vel * dt

	# Whole pixels only: a half-pixel camera offset blurs or shimmers pixel art.
	offset = (shake + _punch).round()
