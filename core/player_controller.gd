class_name PlayerController
extends Node


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass

func _unhandled_input(event: InputEvent) -> void:
	if event.is_pressed():
		match event.keycode:
			KEY_W:
				pass
			KEY_S:
				pass
			KEY_A:
				pass
			KEY_D:
				pass
