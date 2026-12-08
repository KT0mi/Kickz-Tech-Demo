extends Node
## Sound effects (autoload "Sfx", a scene: core/audio/sfx.tscn).
##
## Gameplay never loads or plays audio files itself. It only says *which* sound,
## by name:
##     Sfx.play(&"wall_kick", global_position)
## and the `sounds` table on this scene says which file that name is. Until you
## drop a file into a slot, playing it does nothing (no errors), so every hook
## can exist before any sound does.
##
## To add your sounds: open core/audio/sfx.tscn, select the root node, and drag
## audio files onto the entries of `sounds` in the inspector.
##
## Details that make the same sound not get tiring:
##   * random pitch per play (pitch_variation)
##   * the same sound can't restart within `min_interval` (a barrel killing three
##     enemies in one frame plays one hit, not three stacked at triple volume)
##   * positional sounds pan with where they happen on screen
##   * sounds drop in pitch in slow motion (but not during hitstop) unless the
##     id is in `unscaled`

## Emitted for every play request, even with no file set: the debug overlay lists them.
signal requested(id: StringName)

## Every sound the game asks for. Empty slots are silent.
@export var sounds: Dictionary[StringName, AudioStream] = {}
## Per-play random pitch, ± this fraction.
@export_range(0.0, 0.5) var pitch_variation: float = 0.08
## The same id can't play again within this many seconds.
@export var min_interval: float = 0.04
## Simultaneous sounds. When all are busy, the oldest is cut off.
@export var voices: int = 16
## Bus to play on (create an "SFX" bus in the Audio panel and set it here).
@export var bus: StringName = &"Master"
## Ids that ignore slow motion (keep normal pitch).
@export var unscaled: Array[StringName] = [&"slowmo_in", &"slowmo_out"]

var _players: Array[AudioStreamPlayer2D] = []
var _flat_players: Array[AudioStreamPlayer] = []
var _next: int = 0
var _last_played: Dictionary = {}  # id -> msec


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in voices:
		var p2d := AudioStreamPlayer2D.new()
		p2d.bus = bus
		p2d.max_distance = 600.0  # about a screen and a bit
		add_child(p2d)
		_players.append(p2d)
		var p := AudioStreamPlayer.new()
		p.bus = bus
		add_child(p)
		_flat_players.append(p)


## Play a sound by id. With `at`, it's positional (pans with screen position);
## without, it plays flat (UI, stingers).
func play(id: StringName, at: Variant = null, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	requested.emit(id)
	var stream: AudioStream = sounds.get(id)
	if stream == null:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_played.get(id, -100000)) < int(min_interval * 1000.0):
		return
	_last_played[id] = now

	var final_pitch := pitch * (1.0 + randf_range(-pitch_variation, pitch_variation))
	if not id in unscaled:
		final_pitch *= clampf(Juice.get_slow_factor(), 0.5, 1.0)

	var slot := _next
	_next = (_next + 1) % voices
	if at is Vector2:
		var p2d := _players[slot]
		p2d.stream = stream
		p2d.global_position = at
		p2d.volume_db = volume_db
		p2d.pitch_scale = final_pitch
		p2d.play()
	else:
		var p := _flat_players[slot]
		p.stream = stream
		p.volume_db = volume_db
		p.pitch_scale = final_pitch
		p.play()
