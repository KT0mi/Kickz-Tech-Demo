class_name PlayerController
extends CharacterBody2D

@export var tuning : PlayerTuning

func _physics_process(delta: float) -> void:
	var t := tuning
	var input_x := Input.get_axis("move_left", "move_right")
	
	# - Horizontal -
	var target := input_x * t.run_speed
	var rate: float
	if is_on_floor():
		rate = t.ground_accel if input_x != 0.0 else t.ground_decel
		if input_x != 0.0 and signf(input_x) != signf(velocity.x):
			rate = t.turn_accel
	else:
		rate = t.air_accel if input_x != 0.0 else t.air_decel
		#if air_control_lock > 0.0:
			#rate *= 0.2
		# keep momentum: don't slow a boost down to run speed unless the player pushes against it
		if absf(velocity.x) > t.run_speed and signf(input_x) == signf(velocity.x):
			rate = 0.0
	velocity.x = move_toward(velocity.x, target, rate * delta)
