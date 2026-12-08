class_name HitInfo
extends RefCounted
## Everything a hit carries: who sent it, which way, how hard.
## Passed from a Hitbox (or the player's kick) to a Hurtbox.

## The node that dealt the hit (the player, an enemy...).
var source: Node
## The attacker's team. Hurtboxes ignore hits from their own team.
var team: StringName
## Direction of the hit (unit vector). Used for knockback.
var direction: Vector2 = Vector2.RIGHT
## Knockback speed (px/s).
var force: float = 0.0
var damage: int = 1
## Set by the receiver if it blocked the hit (e.g. a shield). The attacker checks
## this after take_hit() to react: the player gets knocked back, a barrel bounces off.
var blocked: bool = false
## If above 0, the hit doesn't hurt: it stuns enemies for this long (s) instead.
## Used by thrown bottles.
var stun: float = 0.0



static func create(p_source: Node, p_team: StringName, p_direction: Vector2, p_force: float, p_damage: int = 1) -> HitInfo:
	var hit := HitInfo.new()
	hit.source = p_source
	hit.team = p_team
	hit.direction = p_direction.normalized()
	hit.force = p_force
	hit.damage = p_damage
	return hit
