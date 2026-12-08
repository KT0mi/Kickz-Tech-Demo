class_name Hurtbox
extends Area2D
## "This can be hit." Put one on anything kickable: enemies, props, the player.
##
## The Hurtbox doesn't decide what a hit does. It just emits hit_received and its
## owner (Enemy, Crate, Player) reacts. That keeps the combat code identical for
## everything that can be hit.
##
## Collision: sits on the "hurtbox" layer (7) and doesn't scan for anything itself
## (mask 0). Hitboxes and the player's kick look for it.

signal hit_received(hit: HitInfo)

## Hits from the same team are ignored (enemies don't hurt each other).
@export var team: StringName = &"enemy"
## Turn off to make the owner temporarily (or permanently, once dead) unhittable.
@export var active: bool = true
## Does kicking this give the player footing back? Off for things you can kick
## over and over (a barrel), so they can't be used to stay in the air forever.
@export var gives_footing: bool = true



func _ready() -> void:
	monitoring = false   # we never need to detect others, only be detected
	monitorable = true


func can_be_hit_by(attacker_team: StringName) -> bool:
	return active and attacker_team != team


## Returns true if the hit was accepted.
func take_hit(hit: HitInfo) -> bool:
	if not can_be_hit_by(hit.team):
		return false
	hit_received.emit(hit)
	return true


## Centre of the first collision shape, in global coordinates. Used for aim assist.
func get_center() -> Vector2:
	for child in get_children():
		if child is CollisionShape2D:
			return (child as CollisionShape2D).global_position
	return global_position
