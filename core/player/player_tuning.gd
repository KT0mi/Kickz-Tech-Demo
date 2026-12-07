class_name PlayerTuning
extends Resource

@export var run_speed : float = 140

@export var gravity : float = 900

@export var ground_accel : float = 1200
@export var ground_deccel : float = 1600
@export var turn_accel : float = 2400
@export var air_accel : float = 800
@export var air_deccel : float = 300

@export var jump_speed : float = 300

@export var coyote_time : float = 0.1

@export_category("Kicks") 
@export var kick_reach : float = 20
@export var max_footing : int = 2
