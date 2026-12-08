extends CanvasLayer
## Text overlay showing the player's internal state. Toggle with F1.
## Shows the numbers behind the feel (states, timers, velocity), so when
## something feels wrong you can see why.

@onready var label: Label = $Label

var _player: Player
## Sounds requested recently (shown even before any audio file is assigned).
var _sounds: PackedStringArray = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.debug_visibility_changed.connect(func(v: bool) -> void: visible = v)
	visible = Game.debug_visible
	Sfx.requested.connect(_on_sound)


func _on_sound(id: StringName) -> void:
	_sounds.append(String(id))
	if _sounds.size() > 5:
		_sounds.remove_at(0)


func _process(_delta: float) -> void:
	if not visible:
		return
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Player
		if _player == null:
			return

	var p := _player
	var lines: PackedStringArray = [
		"FPS %d   time x%.2f%s" % [Engine.get_frames_per_second(), Engine.time_scale, "   [FROZEN - F4 step]" if get_tree().paused else ""],
		"body  %s   on_floor %s" % [Player.Body.keys()[p.body_state], p.is_on_floor()],
		"legs  %s (%d)   last %s" % [Player.Legs.keys()[p.legs_state], p.legs_frames_left, Player.KickKind.keys()[p.kick_result]],
		"vel   %6.1f, %6.1f" % [p.velocity.x, p.velocity.y],
		"footing %d/%d   last landing %s   down %.2f" % [p.footing, p.tuning.max_footing, Player.Landing.keys()[p.last_landing], maxf(p.body_timer, 0.0)],
		"coyote %.2f  kickbuf %.2f  jumpbuf %.2f  lock %.2f" % [p.coyote_timer, p.kick_buffer_timer, p.jump_buffer_timer, p.air_control_lock],
		"juice %s%s   sfx: %s" % ["ON" if Juice.enabled else "OFF", "  [HITSTOP]" if Juice.is_hitstopped() else "", ", ".join(_sounds)],
		"R restart  F1 debug  F2 slowmo  F3 freeze  F4 step  F5 juice",
	]
	label.text = "\n".join(lines)
