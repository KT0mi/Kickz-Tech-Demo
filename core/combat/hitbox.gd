class_name Hitbox
extends Area2D
## "This hurts." An attack area that's switched on for the attack's active frames.
##
## While active, every physics frame it hits each overlapping Hurtbox of another
## team, at most once per activation (so a lunge doesn't hit 30 times).
##
## Collision: sits on the "hitbox" layer (6) and scans the "hurtbox" layer (7).
## The player's kick doesn't use this: it sweeps a ShapeCast along the aim instead
## (see Player), but it produces the same HitInfo.

signal hit_landed(hurtbox: Hurtbox, hit: HitInfo)

@export var team: StringName = &"enemy"
@export var force: float = 200.0
@export var damage: int = 1
## Above 0: hits stun for this long instead of hurting (see HitInfo.stun).
@export var stun: float = 0.0
## Hurtboxes of these teams are ignored (a bottle shouldn't smash crates).
@export var ignore_teams: Array[StringName] = []

## Set by the owner every time it activates the hitbox.
var direction: Vector2 = Vector2.RIGHT

var _active: bool = false
var _already_hit: Array[Hurtbox] = []


func _ready() -> void:
	monitorable = false
	monitoring = false


func activate(p_direction: Vector2) -> void:
	direction = p_direction
	_already_hit.clear()
	_active = true
	monitoring = true


func deactivate() -> void:
	_active = false
	set_deferred("monitoring", false)


func is_active() -> bool:
	return _active


func _physics_process(_delta: float) -> void:
	if not _active:
		return
	for area in get_overlapping_areas():
		var hurtbox := area as Hurtbox
		if hurtbox == null or hurtbox in _already_hit or hurtbox.owner == owner:
			continue  # (never hit your own hurtbox: a barrel's hitbox overlaps its own)
		if hurtbox.team in ignore_teams:
			continue
		var hit := HitInfo.create(owner, team, direction, force, damage)
		hit.stun = stun
		if hurtbox.take_hit(hit):
			_already_hit.append(hurtbox)
			hit_landed.emit(hurtbox, hit)
