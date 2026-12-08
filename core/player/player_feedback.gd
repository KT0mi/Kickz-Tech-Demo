class_name PlayerFeedback
extends Node
## Turns what the player does into feel: dust, squash & stretch, afterimages, sounds.
##
## It only listens to the Player's signals (landed, kick_started, kick_connected,
## kick_flailed) and reads its state. It never changes gameplay, so removing this
## node leaves the game working, just flat. Combat feedback (hitstop, shake, kill
## flashes) lives in the Juice autoload instead, because enemies and barrels cause
## it too.
##
## Squash & stretch values are Vector2(x scale, y scale): x > 1 and y < 1 is
## flattened, x < 1 and y > 1 is stretched. They're exaggerated on purpose: they
## last 2-3 frames, so they have to be big to register at all.

@export_group("Squash & stretch")
@export var jump_stretch: Vector2 = Vector2(0.75, 1.3)
@export var land_squash: Vector2 = Vector2(1.3, 0.75)
## Landings slower than this (px/s) don't squash: stepping off a crate isn't an event.
@export var land_squash_min_speed: float = 120.0
@export var faceplant_squash: Vector2 = Vector2(1.4, 0.65)
@export var wall_kick_squash: Vector2 = Vector2(0.7, 1.25)
@export var ceiling_kick_squash: Vector2 = Vector2(1.25, 0.75)

@export_group("Landing")
## A landing faster than this is "hard": bigger dust, heavier sound, a little shake.
## A normal jump lands at ~390 px/s and the fall speed caps at 420: only real drops count.
@export var hard_landing_speed: float = 400.0
@export var hard_landing_trauma: float = 0.12
@export var faceplant_trauma: float = 0.25

@export_group("Run")
## Distance (px) between footstep sounds.
@export var step_distance: float = 11.0
## A puff of dust every this many steps (0 = never).
@export var dust_every_steps: int = 2

@export_group("Afterimages")
@export var wall_kick_trail: float = 0.22
@export var pogo_trail: float = 0.18
@export var roll_trail: float = 0.25

@onready var player: Player = owner as Player
@onready var visual: PlayerVisual = owner.get_node("Visual") as PlayerVisual
@onready var afterimages: PlayerAfterimages = owner.get_node_or_null("Afterimages") as PlayerAfterimages

var _step_travel: float = 0.0
var _steps: int = 0
var _whoosh_pending: bool = false


func _ready() -> void:
	player.landed.connect(_on_landed)
	player.kick_started.connect(_on_kick_started)
	player.kick_connected.connect(_on_kick_connected)
	player.kick_flailed.connect(_on_kick_flailed)
	player.shoved.connect(_on_shoved)
	Events.kick_hit.connect(_on_kick_hit)


func _physics_process(delta: float) -> void:
	_footsteps(delta)


## Footsteps from distance travelled, not time: they stay in sync with the legs at
## any speed.
func _footsteps(delta: float) -> void:
	if player.body_state != Player.Body.GROUNDED or absf(player.velocity.x) < 20.0:
		_step_travel = 0.0
		return
	_step_travel += absf(player.velocity.x) * delta
	if _step_travel < step_distance:
		return
	_step_travel -= step_distance
	_steps += 1
	Sfx.play(&"footstep", player.global_position, -6.0)
	if dust_every_steps > 0 and _steps % dust_every_steps == 0:
		Juice.dust(player.global_position, Vector2(-signf(player.velocity.x), -1.0), 2, 0.6)


# --- Kicks ----------------------------------------------------------------------------

## A kick's whoosh, unless it turns out to be a jump in the same frame (floor kicks
## announce kick_started and kick_connected together). Decided at the end of the frame.
func _on_kick_started(_aim: Vector2) -> void:
	_whoosh_pending = true
	_play_whoosh.call_deferred()


func _play_whoosh() -> void:
	if _whoosh_pending:
		_whoosh_pending = false
		Sfx.play(&"kick_whoosh", player.hip.global_position, -3.0)


func _on_kick_connected(kind: Player.KickKind, point: Vector2, normal: Vector2) -> void:
	match kind:
		Player.KickKind.FLOOR:
			# A roll save also reports a floor contact, but it's a landing (see _on_landed),
			# not a jump: you only go up from a real floor kick.
			if player.velocity.y >= 0.0:
				return
			_whoosh_pending = false
			visual.squash(jump_stretch)
			Juice.dust(player.global_position, Vector2.UP, 5)
			Sfx.play(&"jump", player.global_position)
		Player.KickKind.WALL:
			visual.squash(wall_kick_squash)
			Juice.dust(point, normal, 7, 1.2)
			Juice.punch(-normal, 2.0)  # a small bump into the wall
			_trail(wall_kick_trail)
			Sfx.play(&"wall_kick", point)
		Player.KickKind.CEILING:
			visual.squash(ceiling_kick_squash)
			Juice.dust(point, Vector2.DOWN, 5)
			Sfx.play(&"ceiling_kick", point)
		# TARGET: the Juice autoload handles hits (Events.kick_hit / enemy_killed).


func _on_kick_hit(_target: Node, hit: HitInfo) -> void:
	if hit.source != player:
		return
	# Bounced off something in the air: a pogo or a recoil.
	if not player.is_on_floor() and player.velocity.y < 0.0:
		_trail(pogo_trail)
		visual.squash(jump_stretch.lerp(Vector2.ONE, 0.4))


func _on_kick_flailed(_aim: Vector2) -> void:
	Sfx.play(&"flail", player.hip.global_position)
	# A few panicked bits of nothing: the legs found no footing.
	Juice.burst(player.hip.global_position, Vector2.UP, 3, 60.0, Vector2(20.0, 40.0), 0.3, 80.0,
			Color("e0434d"), 1.0, 1.0, 40.0)


## Shoved by an enemy: knocked flat-ish and skidding back.
func _on_shoved(direction_x: int) -> void:
	visual.squash(Vector2(1.25, 0.8))
	Juice.dust(player.global_position, Vector2(-direction_x, -0.4), 5, 1.2)
	Juice.punch(Vector2(direction_x, 0.0), 2.5)


# --- Landings -------------------------------------------------------------------------

func _on_landed(speed: float, quality: Player.Landing) -> void:
	var feet := player.global_position
	var hard := speed >= hard_landing_speed
	match quality:
		Player.Landing.CLEAN:
			if speed >= land_squash_min_speed:
				# Squash harder the faster you fell.
				var k := clampf(inverse_lerp(land_squash_min_speed, hard_landing_speed, speed), 0.3, 1.0)
				visual.squash(Vector2.ONE.lerp(land_squash, k))
			_landing_dust(feet, 6 if hard else 4, 1.3 if hard else 1.0)
			Sfx.play(&"land_hard" if hard else &"land", feet)
			if hard:
				Juice.shake(hard_landing_trauma)
		Player.Landing.STUMBLE:
			visual.squash(land_squash)
			_landing_dust(feet, 6, 1.2)
			Sfx.play(&"stumble", feet)
		Player.Landing.FACEPLANT:
			visual.squash(faceplant_squash)
			_landing_dust(feet, 10, 1.6)
			Juice.shake(faceplant_trauma)
			Sfx.play(&"faceplant", feet)
		Player.Landing.ROLL:
			visual.squash(land_squash.lerp(Vector2.ONE, 0.5))
			Juice.dust(feet, Vector2(-player.facing, -0.5), 6, 1.2)
			_trail(roll_trail)
			Sfx.play(&"roll", feet)


## Dust to both sides of the feet, like it's pushed out from under you.
func _landing_dust(at: Vector2, amount: int, strength: float) -> void:
	Juice.dust(at + Vector2(-2.0, 0.0), Vector2(-1.0, -0.35), amount / 2 + 1, strength)
	Juice.dust(at + Vector2(2.0, 0.0), Vector2(1.0, -0.35), amount / 2 + 1, strength)


func _trail(duration: float) -> void:
	if afterimages:
		afterimages.trail(duration)
