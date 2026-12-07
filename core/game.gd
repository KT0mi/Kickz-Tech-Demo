extends Node
## Global game controller (autoload "Game"): restart, plus the debug keys.
##   R  restart the room
##   F1 toggle debug drawing and overlay
##   F2 toggle slow motion (x0.25), to watch kicks frame by frame in real time
##   F3 freeze / unfreeze the game
##   F4 while frozen: advance exactly one physics frame

signal debug_visibility_changed(is_visible: bool)

const SLOWMO_SCALE := 0.25

var debug_visible: bool = true

var _stepping: bool = false


func _ready() -> void:
	# Keep handling input while the tree is paused (needed for freeze/step).
	process_mode = Node.PROCESS_MODE_ALWAYS


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart"):
		restart()
	elif event.is_action_pressed("debug_toggle"):
		debug_visible = not debug_visible
		debug_visibility_changed.emit(debug_visible)
	elif event.is_action_pressed("debug_slowmo"):
		Engine.time_scale = SLOWMO_SCALE if Engine.time_scale == 1.0 else 1.0
	elif event.is_action_pressed("debug_freeze"):
		get_tree().paused = not get_tree().paused
	elif event.is_action_pressed("debug_step") and get_tree().paused:
		_step_one_frame()


func restart() -> void:
	get_tree().paused = false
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
