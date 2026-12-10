extends Node
## Game feel director (autoload "Juice", a scene: core/juice/juice.tscn).
##
## Gameplay code only announces what happened (the Events bus, and the player's own
## signals). This node decides how it should *feel*, and owns the global tools:
##
##   hitstop    freeze the whole game for a few frames on impact
##   slowmo     slow time down, then ease back (last kill of a room, death)
##   shake      camera trauma (random) and punch (one kick in a direction)
##   bursts     one-shot pixel particles: dust, sparks
##   flash      a 2-3 frame white impact star at the contact point
##
## All the numbers are exports on core/juice/juice.tscn, so you tune them in the
## inspector. F5 turns everything off, to feel the difference.
##
## Time: Engine.time_scale scales every node's delta, physics included, so setting it
## to (almost) 0 freezes the whole world in place without touching any gameplay script.
## The catch is that this node can't measure time with delta any more (it's ~0 too), so
## it uses the real clock (Time.get_ticks_usec).

signal enabled_changed(is_enabled: bool)

## Time scale during a hitstop. NOT 0: Godot keeps stepping physics while time is
## "stopped", and a rigid body touching something (a barrel against an enemy) then gets
## its push-apart divided by a 0 time step. That gives NaN, and the body teleports to
## infinity (the barrel at 999999999). 1/10000 speed looks exactly as frozen, and the
## maths stays finite. Measured: 51 of 60 barrels broke at 0, none at this value.
const HITSTOP_TIME_SCALE := 0.0001

@export var enabled: bool = true

@export_group("Hitstop (s)")
@export var hitstop_kill: float = 0.085
@export var hitstop_kill_indirect: float = 0.05  ## a barrel killed it
@export var hitstop_hit: float = 0.05            ## a hit that didn't kill (dummy)
@export var hitstop_barrel: float = 0.035
@export var hitstop_prop: float = 0.045
@export var hitstop_block: float = 0.12
@export var hitstop_player_death: float = 0.16
@export var hitstop_deflect: float = 0.07

@export_group("Shake")
@export var trauma_kill: float = 0.3
@export var trauma_prop: float = 0.15
@export var trauma_block: float = 0.45
@export var trauma_player_death: float = 0.6
## Camera punch (px) along the hit direction.
@export var punch_kill: float = 5.0
@export var punch_hit: float = 3.0
@export var punch_block: float = 4.0

@export_group("Slow motion")
## The last enemy of the room dies in slow motion (Katana Zero's room-clear beat).
@export var last_kill_slowmo: bool = true
@export var last_kill_scale: float = 0.15
@export var last_kill_hold: float = 0.35  ## real seconds at full slow motion
@export var last_kill_ramp: float = 0.45  ## real seconds easing back to normal
@export var death_scale: float = 0.3
@export var death_hold: float = 0.25
@export var death_ramp: float = 0.4

@export_group("Colors")
@export var spark_color: Color = Color("fff3b0")
@export var block_spark_color: Color = Color("b8d8ff")
@export var dust_color: Color = Color("c9c3b6")

## Set by the Game autoload's F2 debug slow motion. Multiplies with everything here.
var debug_time_scale: float = 1.0:
	set(value):
		debug_time_scale = value
		_apply_time_scale()

var _hitstop_left: float = 0.0
var _slow_scale: float = 1.0
var _slow_hold: float = 0.0
var _slow_ramp: float = 0.0
var _slow_t: float = 0.0
var _last_usec: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_last_usec = Time.get_ticks_usec()
	Events.kick_hit.connect(_on_kick_hit)
	Events.kick_blocked.connect(_on_kick_blocked)
	Events.enemy_killed.connect(_on_enemy_killed)
	Events.prop_destroyed.connect(_on_prop_destroyed)
	Events.enemy_stunned.connect(_on_enemy_stunned)
	Events.bullet_deflected.connect(_on_bullet_deflected)
	Events.bullet_impact.connect(_on_bullet_impact)
	Events.enemy_fired.connect(_on_enemy_fired)
	Events.player_died.connect(_on_player_died)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_juice"):
		enabled = not enabled
		if not enabled:
			reset()
		enabled_changed.emit(enabled)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var real_dt := minf((now - _last_usec) / 1_000_000.0, 0.1)
	_last_usec = now
	if get_tree().paused:
		return  # debug freeze: don't let a hitstop run out while frozen
	if _hitstop_left > 0.0:
		_hitstop_left = maxf(_hitstop_left - real_dt, 0.0)
	if _slow_scale < 1.0:
		_slow_t += real_dt
	_apply_time_scale()


## Clear any hitstop or slow motion (called on restart).
func reset() -> void:
	_hitstop_left = 0.0
	_slow_scale = 1.0
	_apply_time_scale()


# --- Time ------------------------------------------------------------------------------

## Freeze everything for `duration` real seconds. Overlapping requests don't add up:
## the longest one wins (three kills in one frame = one solid freeze, not three).
func hitstop(duration: float) -> void:
	if not enabled:
		return
	_hitstop_left = maxf(_hitstop_left, duration)
	_apply_time_scale()


## Drop to `scale`, hold it for `hold` real seconds, then ease back over `ramp`.
func slowmo(scale: float, hold: float, ramp: float) -> void:
	if not enabled:
		return
	_slow_scale = scale
	_slow_hold = hold
	_slow_ramp = ramp
	_slow_t = 0.0
	Sfx.play(&"slowmo_in")
	_apply_time_scale()


func is_hitstopped() -> bool:
	return _hitstop_left > 0.0


## How fast time runs, ignoring hitstop (a hit sound shouldn't play at half pitch
## just because the hitstop that came with it froze the game).
func get_slow_factor() -> float:
	return (_current_slow_factor() if _slow_scale < 1.0 else 1.0) * debug_time_scale


func _current_slow_factor() -> float:
	if _slow_scale >= 1.0:
		return 1.0
	if _slow_t < _slow_hold:
		return _slow_scale
	var t := (_slow_t - _slow_hold) / maxf(_slow_ramp, 0.001)
	if t >= 1.0:
		_slow_scale = 1.0
		Sfx.play(&"slowmo_out")
		return 1.0
	return lerpf(_slow_scale, 1.0, t * t)  # ease-in: lingers slow, then snaps back


func _apply_time_scale() -> void:
	var scale := HITSTOP_TIME_SCALE if _hitstop_left > 0.0 else _current_slow_factor()
	scale *= debug_time_scale
	if Engine.time_scale != scale:
		Engine.time_scale = scale


# --- Camera ----------------------------------------------------------------------------

## Random shake. Trauma (0-1) adds up and fades; the shake is trauma², so small hits
## barely move the screen and big ones really do.
func shake(trauma: float) -> void:
	var cam := _camera()
	if enabled and cam:
		cam.add_trauma(trauma)


## One sharp nudge of the view along `direction` that springs back. Reads as
## "the impact went that way", better than random shake for single hits.
func punch(direction: Vector2, strength: float) -> void:
	var cam := _camera()
	if enabled and cam:
		cam.punch(direction, strength)


func _camera() -> CameraRig:
	return get_viewport().get_camera_2d() as CameraRig


# --- Particles and flashes ---------------------------------------------------------------

## A puff of dust: feet on the floor, kicks off walls.
## `direction` is where the puff goes (away from the surface).
func dust(at: Vector2, direction: Vector2 = Vector2.UP, amount: int = 6, strength: float = 1.0) -> void:
	if not enabled:
		return
	burst(at, direction, amount, 70.0, Vector2(15.0, 45.0) * strength, 0.35, -20.0, dust_color, 1.0, 2.0, 120.0)


## Sparks shooting along the hit.
func sparks(at: Vector2, direction: Vector2, color: Color = spark_color, amount: int = 8) -> void:
	if not enabled:
		return
	burst(at, direction, amount, 35.0, Vector2(90.0, 220.0), 0.22, 300.0, color, 1.0, 1.0, 400.0)


## A white impact star at the contact point, frozen on screen during the hitstop.
func flash(at: Vector2, direction: Vector2, size: float = 1.0, color: Color = Color.WHITE) -> void:
	if not enabled:
		return
	var f := ImpactFlash.new()
	f.direction = direction
	f.size = size
	f.color = color
	_spawn(f, at)


## A one-shot pixel particle burst. Particles are 1-2 px squares (no texture), which
## at 480x270 are real pixels. Frees itself when done.
func burst(at: Vector2, direction: Vector2, amount: int, spread_degrees: float, speed: Vector2,
		lifetime: float, gravity: float, color: Color, size_min: float, size_max: float,
		damping: float) -> void:
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = maxi(amount, 1)
	p.lifetime = lifetime
	p.lifetime_randomness = 0.4
	p.local_coords = false
	p.direction = direction.normalized() if direction != Vector2.ZERO else Vector2.UP
	p.spread = spread_degrees
	p.initial_velocity_min = speed.x
	p.initial_velocity_max = speed.y
	p.gravity = Vector2(0.0, gravity)
	p.damping_min = damping * 0.5
	p.damping_max = damping
	p.scale_amount_min = size_min
	p.scale_amount_max = size_max
	var fade := Gradient.new()
	fade.set_color(0, color)
	fade.set_color(1, Color(color, 0.0))
	p.color_ramp = fade
	p.finished.connect(p.queue_free)
	_spawn(p, at)
	p.emitting = true


## Effects go in the current scene, so a restart clears them.
func _spawn(node: Node2D, at: Vector2) -> void:
	var parent: Node = get_tree().current_scene
	if parent == null:
		parent = get_tree().root
	node.position = at
	node.z_index = 10
	parent.add_child(node)


# --- Reactions -------------------------------------------------------------------------

func _on_kick_hit(target: Node, hit: HitInfo) -> void:
	var at := _center_of(target)
	if target is Enemy:
		if (target as Enemy).dead:
			return  # the kill already got its feedback in _on_enemy_killed
		hitstop(hitstop_hit)
		punch(hit.direction, punch_hit)
		flash(at, hit.direction, 0.7)
		sparks(at, hit.direction, spark_color, 5)
		Sfx.play(&"hit_enemy", at)
	elif target is Barrel:
		hitstop(hitstop_barrel)
		punch(hit.direction, punch_hit * 0.6)
		flash(at, hit.direction, 0.6)
		Sfx.play(&"kick_barrel", at)
	elif is_instance_valid(target) and not target.is_queued_for_deletion():
		Sfx.play(&"hit_prop", at)


func _on_kick_blocked(blocker: Node, hit: HitInfo) -> void:
	var at := _center_of(blocker) - Vector2(hit.direction.x, 0.0).normalized() * 6.0
	hitstop(hitstop_block)
	shake(trauma_block)
	punch(-hit.direction, punch_block)  # the screen gets pushed back at you
	flash(at, -hit.direction, 1.0, block_spark_color)
	sparks(at, Vector2(-signf(hit.direction.x), -0.6), block_spark_color, 12)
	Sfx.play(&"shield_block", at)


func _on_enemy_killed(enemy: Node, hit: HitInfo) -> void:
	var at := _center_of(enemy)
	var by_player := hit.source is Player
	hitstop(hitstop_kill if by_player else hitstop_kill_indirect)
	shake(trauma_kill)
	punch(hit.direction, punch_kill)
	flash(at, hit.direction, 1.2)
	sparks(at, hit.direction, spark_color, 10)
	Sfx.play(&"hit_enemy", at, 0.0, 0.9)
	if last_kill_slowmo and _enemies_left() == 0:
		slowmo(last_kill_scale, last_kill_hold, last_kill_ramp)


func _on_prop_destroyed(prop: Node, hit: HitInfo) -> void:
	var at := _center_of(prop)
	if prop is Bottle:
		# A bottle smashing on a wall happens a lot: sound and a glint, no freeze.
		flash(at, hit.direction, 0.5, Color("c8f7c5"))
		Sfx.play(&"bottle_break", at)
		return
	hitstop(hitstop_prop)
	shake(trauma_prop)
	punch(hit.direction, punch_hit)
	dust(at, hit.direction, 8, 1.5)
	Sfx.play(&"crate_break", at)


func _on_enemy_stunned(enemy: Node, hit: HitInfo) -> void:
	var at := _center_of(enemy)
	hitstop(hitstop_hit)
	punch(hit.direction, punch_hit * 0.7)
	sparks(at + Vector2(0.0, -8.0), Vector2.UP, Color("ffd166"), 6)
	Sfx.play(&"enemy_stunned", at)


## Deflecting a bullet is the coolest thing you can do: freeze, flash, push.
func _on_bullet_deflected(bullet: Node, _by: Node) -> void:
	var b := bullet as Bullet
	var dir := b.velocity.normalized()
	hitstop(hitstop_deflect)
	punch(dir, punch_hit)
	flash(b.global_position, dir, 0.9, Color("7fe8ff"))
	sparks(b.global_position, dir, Color("7fe8ff"), 6)
	Sfx.play(&"bullet_deflect", b.global_position)


func _on_bullet_impact(_bullet: Node, at: Vector2, normal: Vector2, blocked: bool) -> void:
	if blocked:
		flash(at, normal, 0.5, block_spark_color)
		sparks(at, normal, block_spark_color, 5)
		Sfx.play(&"shield_block", at, -4.0)
		return
	if normal != Vector2.ZERO:  # a wall or a prop (a body hit has no normal: the kill handles it)
		sparks(at, normal, spark_color, 3)
		Sfx.play(&"bullet_impact", at, -6.0)


func _on_enemy_fired(_enemy: Node, muzzle: Vector2, direction: Vector2) -> void:
	flash(muzzle, direction, 0.4, Color("ffd166"))
	shake(0.08)


func _on_player_died(player: Node, hit: HitInfo) -> void:
	var at := (player as Node2D).global_position + Vector2(0.0, -12.0)
	hitstop(hitstop_player_death)
	shake(trauma_player_death)
	flash(at, hit.direction, 1.4, Color("ff6b6b"))
	slowmo(death_scale, death_hold, death_ramp)
	Sfx.play(&"player_death", at)


## Living enemies that can die (the invulnerable training dummy doesn't count).
func _enemies_left() -> int:
	var n := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		var enemy := e as Enemy
		if enemy and not enemy.dead and not enemy.invulnerable:
			n += 1
	return n


## Where to put a flash: the middle of the thing's hurtbox if it has one.
func _center_of(node: Node) -> Vector2:
	var hurtbox := node.get_node_or_null("Hurtbox") as Hurtbox if node else null
	if hurtbox:
		return hurtbox.get_center()
	return (node as Node2D).global_position if node is Node2D else Vector2.ZERO
