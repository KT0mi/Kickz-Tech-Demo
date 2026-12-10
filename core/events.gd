extends Node
## Global signal bus (autoload "Events").
##
## Gameplay code announces what happened here; things that only react (screen
## shake, hitstop, sounds, UI, the restart logic) listen. Neither side needs a
## reference to the other, so milestone 5 (game feel) can hook in without
## touching player or enemy code.

## The player's kick hit something that has a Hurtbox (enemy or prop).
signal kick_hit(target: Node, hit: HitInfo)
## The player's kick was blocked (a shield).
signal kick_blocked(blocker: Node, hit: HitInfo)
## Something with a Hurtbox was destroyed or killed.
signal enemy_killed(enemy: Node, hit: HitInfo)
## An enemy was stunned (a bottle hit it).
signal enemy_stunned(enemy: Node, hit: HitInfo)
signal prop_destroyed(prop: Node, hit: HitInfo)
## The player's kick deflected a bullet (it now flies along the kick, on the player's team).
signal bullet_deflected(bullet: Node, by: Node)
## A bullet ended: on a wall/prop, on a hurtbox, or sparking off a shield (blocked).
signal bullet_impact(bullet: Node, at: Vector2, normal: Vector2, blocked: bool)
## An enemy fired (muzzle position and direction), for muzzle flashes and sounds.
signal enemy_fired(enemy: Node, muzzle: Vector2, direction: Vector2)
## The player was hit and died.
signal player_died(player: Node, hit: HitInfo)
