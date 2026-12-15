class_name Dummy
extends Enemy
## Training dummy: takes every kick, never dies, wobbles where it's hit.
## For tuning reach, aim assist and recoil without enemies fighting back.

const COLOR_POST := Color("6b5d48")
const COLOR_BAG := Color("b9a27a")

## Wobble: angle and angular velocity of a damped spring.
var _tilt: float = 0.0
var _tilt_velocity: float = 0.0


func _ready() -> void:
	invulnerable = true
	super._ready()


func _on_hit_survived(hit: HitInfo) -> void:
	_tilt_velocity += signf(hit.direction.x if hit.direction.x != 0.0 else 1.0) * 9.0


func _think(delta: float) -> void:
	velocity.x = 0.0
	# Damped spring back to upright.
	_tilt_velocity += (-_tilt * 120.0 - _tilt_velocity * 9.0) * delta
	_tilt += _tilt_velocity * delta


func _draw() -> void:
	var bag := COLOR_BAG.lerp(Color.WHITE, hit_flash)
	draw_rect(Rect2(-1, -9, 3, 9), COLOR_POST)
	draw_set_transform(Vector2(0, -9), _tilt)
	draw_rect(Rect2(-7, -27, 14, 27), bag)
	draw_rect(Rect2(-7, -18, 14, 2), COLOR_POST)
	draw_set_transform(Vector2.ZERO, 0.0)
