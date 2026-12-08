class_name ImpactFlash
extends Node2D
## A white impact star drawn for a few frames where a hit lands, spawned by Juice.flash().
##
##   frame 1-2: a solid disc (the "pop")
##   then:      a ring that expands and thins, plus two streaks along the hit
##
## It runs on scaled time, so during a hitstop (time frozen) it stays on screen at
## its biggest, which is exactly when you want to see it.

const LIFETIME := 0.12

var direction: Vector2 = Vector2.RIGHT
var size: float = 1.0
var color: Color = Color.WHITE

var _t: float = 0.0


func _process(delta: float) -> void:
	_t += delta
	if _t >= LIFETIME:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var k := _t / LIFETIME  # 0 → 1
	var r := (3.0 + 7.0 * k) * size
	if k < 0.3:
		draw_circle(Vector2.ZERO, 4.0 * size, color)
	else:
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 16, Color(color, 1.0 - k), maxf(2.0 * (1.0 - k), 1.0))
	# Streaks: one along the hit, one across it, shrinking.
	var d := direction.normalized() if direction != Vector2.ZERO else Vector2.RIGHT
	var len_along := (10.0 * (1.0 - k) + 2.0) * size
	var len_across := (5.0 * (1.0 - k) + 1.0) * size
	draw_line(-d * len_along * 0.4, d * len_along, color, 1.0)
	draw_line(-d.orthogonal() * len_across, d.orthogonal() * len_across, color, 1.0)
