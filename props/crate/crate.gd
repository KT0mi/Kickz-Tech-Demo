@tool
class_name Crate
extends StaticBody2D
## A breakable crate. Solid (you can stand on it), and one kick breaks it.
## Breaking it gives you footing back like hitting an enemy does, so crates
## placed in the air work as "footholds" in level design.
##
## Collision: body on "props" (layer 5), which the player collides with.
## Its Hurtbox (team "prop") is what the kick hits.

const COLOR_WOOD := Color("8a6a43")
const COLOR_EDGE := Color("5b4329")

## Pieces flying out when it breaks.
@export var debris_amount: int = 10

@onready var hurtbox: Hurtbox = $Hurtbox

var _broken: bool = false
var _size := Vector2(14, 14)


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	hurtbox.team = &"prop"
	hurtbox.hit_received.connect(_on_hit)


func _on_hit(hit: HitInfo) -> void:
	if _broken:
		return
	_broken = true
	_spawn_debris(hit)
	Events.prop_destroyed.emit(self, hit)
	queue_free()


## Debris: CPUParticles2D without a texture draws plain squares, so no art is needed.
func _spawn_debris(hit: HitInfo) -> void:
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = debris_amount
	p.lifetime = 0.8
	p.explosiveness = 1.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = _size * 0.4
	p.direction = hit.direction
	p.spread = 50.0
	p.initial_velocity_min = 60.0
	p.initial_velocity_max = 160.0
	p.gravity = Vector2(0, 600)
	p.scale_amount_min = 2.0
	p.scale_amount_max = 3.0
	p.color = COLOR_WOOD
	p.global_position = global_position + Vector2(0, -_size.y * 0.5)
	get_parent().add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


func _draw() -> void:
	var r := Rect2(Vector2(-_size.x * 0.5, -_size.y), _size)
	draw_rect(r, COLOR_WOOD)
	draw_rect(r, COLOR_EDGE, false, 1.0)
	draw_line(r.position, r.end, COLOR_EDGE, 1.0)
