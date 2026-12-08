extends Node
## Global game controller (autoload "Game"): restart, plus the debug keys.
##   R  restart the room
##   F1 toggle debug drawing and overlay
##   F2 toggle slow motion (x0.25), to watch kicks frame by frame in real time
##   F3 freeze / unfreeze the game
##   F4 while frozen: advance exactly one physics frame
##   F5 toggle game feel (Juice: hitstop, shake, particles...) to compare

signal debug_visibility_changed(is_visible: bool)

const SLOWMO_SCALE := 0.25
## Seconds between dying and the automatic restart (R restarts immediately).
const RESTART_DELAY := 0.9

var debug_visible: bool = true

var _stepping: bool = false
var _restart_pending: bool = false


func _ready() -> void:
	# Keep handling input while the tree is paused (needed for freeze/step).
	process_mode = Node.PROCESS_MODE_ALWAYS
	Events.player_died.connect(_on_player_died)


## Katana Zero loop: die → short beat to see what happened → straight back in.
func _on_player_died(_player: Node, _hit: HitInfo) -> void:
	if _restart_pending:
		return
	_restart_pending = true
	await get_tree().create_timer(RESTART_DELAY, true, false, true).timeout
	if _restart_pending:
		restart()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart"):
		restart()
	elif event.is_action_pressed("debug_toggle"):
		debug_visible = not debug_visible
		debug_visibility_changed.emit(debug_visible)
	elif event.is_action_pressed("debug_slowmo"):
		# Goes through Juice, which owns Engine.time_scale (hitstop and slow motion
		# change it too) and multiplies this in.
		Juice.debug_time_scale = SLOWMO_SCALE if Juice.debug_time_scale == 1.0 else 1.0
	elif event.is_action_pressed("debug_freeze"):
		get_tree().paused = not get_tree().paused
	elif event.is_action_pressed("debug_step") and get_tree().paused:
		_step_one_frame()


func restart() -> void:
	_restart_pending = false
	get_tree().paused = false
	Juice.reset()  # don't carry a death's slow motion into the fresh room
	get_tree().reload_current_scene()


## Unpause for exactly one physics frame, then pause again.
## physics_frame fires right *before* nodes run _physics_process, so we let
## one frame through and pause at the start of the next.
func _step_one_frame() -> void:
	if _stepping:
		return
	_stepping = true
	get_tree().paused = false
	await get_tree().physics_frame
	await get_tree().physics_frame
	get_tree().paused = true
	_stepping = false
