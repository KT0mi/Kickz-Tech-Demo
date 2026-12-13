class_name PlayerAfterimages
extends Node2D
## Afterimages: fading copies of the player's silhouette left behind while moving fast.
##
## Every `interval` seconds while a trail is on, it copies the exact lines and boxes
## PlayerVisual drew that frame (PlayerVisual.capture_silhouette()) and redraws them
## here in one flat colour, fading out. One node draws every ghost; no extra nodes
## are created.
##
## A trail is on:
##   * for a moment after a burst of speed (trail(), called by PlayerFeedback on
##     wall kicks, pogos, rolls...)
##   * whenever the player is moving faster than `speed_threshold` sideways or upward
##     (not when just falling: every long drop would leave a streak)
##
## top_level = true: the ghosts stay where they were drawn instead of moving with
## the player. z_index -1: they draw behind the player.

@export var color: Color = Color("7fe8ff")
## Starting opacity of a fresh ghost.
@export_range(0.0, 1.0) var start_alpha: float = 0.55
@export var lifetime: float = 0.18
## Seconds between ghosts.
@export var interval: float = 0.03
## Always trail above this speed (px/s), sideways or upward. Running is 140, a jump 300.
@export var speed_threshold: float = 330.0

@onready var player: Player = owner as Player
@onready var visual: PlayerVisual = owner.get_node("Visual") as PlayerVisual

var _ghosts: Array = []  # {"shape": Dictionary, "age": float}
var _trail_left: float = 0.0
var _spawn_timer: float = 0.0


## Draws everything in one flat colour (the modulate), keeping only the texture's
## alpha: sprites come out as solid silhouettes, like the lines.
const SILHOUETTE_SHADER := """
shader_type canvas_item;
varying vec4 tint;
void vertex() { tint = COLOR; }
void fragment() { COLOR = vec4(tint.rgb, tint.a * texture(TEXTURE, UV).a); }
"""


func _ready() -> void:
	var shader := Shader.new()
	shader.code = SILHOUETTE_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	material = mat
	top_level = true
	z_index = -1
	global_position = Vector2.ZERO


## Leave a trail for the next `duration` seconds.
func trail(duration: float) -> void:
	_trail_left = maxf(_trail_left, duration)
	_spawn_timer = 0.0  # first ghost right away


func _process(delta: float) -> void:
	if delta <= 0.0:
		return  # hitstop: everything holds still, ghosts included
	for g in _ghosts:
		g.age += delta
	_ghosts = _ghosts.filter(func(g: Dictionary) -> bool: return g.age < lifetime)

	_trail_left = maxf(_trail_left - delta, 0.0)
	var v := player.velocity if player else Vector2.ZERO
	var fast := absf(v.x) > speed_threshold or -v.y > speed_threshold
	var on := Juice.enabled and player and not player.is_dead() and (_trail_left > 0.0 or fast)
	if on:
		_spawn_timer -= delta
		if _spawn_timer <= 0.0:
			_spawn_timer = interval
			_ghosts.append({"shape": visual.capture_silhouette(), "age": 0.0})
	queue_redraw()


func _draw() -> void:
	for g in _ghosts:
		var k: float = 1.0 - g.age / lifetime
		var c := Color(color, start_alpha * k * k)
		for l in g.shape.lines:
			draw_line(l[0], l[1], c, l[2])
		for sp in g.shape.sprites:
			draw_set_transform_matrix(sp[2])
			draw_texture_rect_region(sp[0], Rect2(-(sp[3] as Vector2), (sp[1] as Rect2).size), sp[1], c)
		draw_set_transform_matrix(Transform2D.IDENTITY)
