@tool
class_name Block
extends StaticBody2D
## A solid rectangle you can size in the editor (drag `size` in the inspector).
## Placeholder level geometry that needs no tileset or art. Swap for a
## TileMapLayer once there's a tileset.
##
## The origin is the top-left corner. The collision shape is built in code and isn't
## saved into the scene, so `size` is the only thing to edit.

@export var size: Vector2 = Vector2(64, 16):
	set(value):
		size = value.max(Vector2.ONE)
		_rebuild()

@export var color: Color = Color("2b2d42"):
	set(value):
		color = value
		queue_redraw()

## A lighter 1 px edge on the top, which helps read floors at low resolution.
@export var edge_color: Color = Color("5c5f80"):
	set(value):
		edge_color = value
		queue_redraw()

var _shape_node: CollisionShape2D


func _ready() -> void:
	_rebuild()


func _rebuild() -> void:
	if not is_inside_tree():
		return
	if _shape_node == null:
		_shape_node = CollisionShape2D.new()
		_shape_node.shape = RectangleShape2D.new()
		add_child(_shape_node)  # no owner → not saved into the .tscn
	(_shape_node.shape as RectangleShape2D).size = size
	_shape_node.position = size * 0.5
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), color)
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, 1.0)), edge_color)
