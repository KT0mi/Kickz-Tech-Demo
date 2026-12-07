# Kickz – Tech Demo Plan (Godot 4.6)

> A 2D action platformer: your hands are tied, so your legs do everything.
> Every kick moves you, attacks, or both. Your legs are your engine *and* your limit.

---

## 1. The core idea in one rule

The whole design fits in one rule, which keeps the controls consistent and easy to learn:

> **Every kick pushes against whatever it hits.**

| Kick hits…           | Result                                                              |
|----------------------|---------------------------------------------------------------------|
| **Floor** (aim down) | You get launched away from it: this is your **jump**. Aim down-back for a long jump. |
| **Wall** (in the air)| **Wall kick**: you're boosted away from the wall and your **footing is fully restored**. |
| **Ceiling**          | Spike down fast (good for quick drops and stomps).                  |
| **Enemy / prop**     | Damage, hitstop, a small knockback, and **+1 footing** so you can keep a combo going. |
| **Nothing** (in air) | A whiff. It costs footing and gives you nothing.                    |
| **Nothing** (ground) | A plain attack that doesn't stop you walking.                       |

On the ground, a kick aimed horizontally works like an attack and you keep running. A kick aimed at the floor works like a jump. These aren't two separate systems: it's the same kick, and what happens depends on what it hits. That's what makes it feel like *My Friend Pedro* (you aim with the mouse and get a physical response) instead of a fixed button-per-action layout.

### Footing: the "learning curve" resource

- **Footing** is a small number of charges, `max_footing = 2` to start (tune it; 3 might feel better).
- Shown on the character (leg pose/colour) plus 2–3 small pips near the player. Don't hide it in a corner HUD.
- **Costs:** each kick while airborne costs 1. The ground kick-jump is free, because it *uses* the ground.
- **Refunds:**
  - Landing on your feet → full.
  - Wall kick → full. This is the reward for reading the level.
  - Kick connecting with an enemy or prop → +1. This lets aggressive play chain kicks.
- **At 0 footing**, air kicks into empty space or enemies don't come out (the legs flail, which shows you're out). **A wall kick still works.** A wall is always your way out, and that's the lesson the game teaches.

### Landing quality (the "your legs aren't under you" consequence)

When you touch the floor, check the state of your legs:

| Condition at touchdown                               | Outcome       | Penalty (start values)                       |
|------------------------------------------------------|---------------|----------------------------------------------|
| Footing ≥ 1 and legs are ready                       | **Clean**     | none, full control                           |
| Legs are still in kick *recovery* (mid-kick)         | **Stumble**   | ~0.2 s with reduced speed, can't kick        |
| Footing = 0                                          | **Faceplant** | ~0.6 s on the ground, can't act, vulnerable  |

Optional skill ceiling (milestone 7+): **landing tech**. Kick at the floor within ~6 frames before you land and a faceplant becomes a roll. It's easy to learn and hard to do every time, and it gives good players something to master.

With one-hit deaths (Katana Zero style), a faceplant in front of an enemy is a real threat, so footing matters without needing a health bar.

---

## 2. What actually makes a platformer controller feel good

These are the techniques that make the difference. Most of them are tiny pieces of code; the feel comes from **all of them together** plus **tuning**.

1. **Your own physics, not Godot's.** Use `CharacterBody2D` + `move_and_slide()` and write velocity yourself. Never use a `RigidBody2D` for the player.
2. **Separate acceleration and deceleration**, for ground and air separately, plus a stronger **turn-around** acceleration. Use `move_toward(velocity.x, target, rate * delta)`.
3. **Asymmetric gravity.** Gravity is heavier when falling (×1.5–2) so jumps feel snappy, not floaty.
4. **Apex hang.** Use about half gravity when `|velocity.y|` is small near the top of the jump. Players get a moment to aim, which matters a lot here because you aim kicks mid-air.
5. **Max fall speed** cap.
6. **Coyote time** (~0.1 s). You can still kick-jump just after walking off a ledge.
7. **Input buffering** (~0.1 s). A kick pressed slightly before landing, or during kick recovery, still comes out when it becomes possible.
8. **Keep momentum after boosts.** After a wall kick you move faster than run speed. *Don't* let air control drag you back to run speed straight away: only slow down if the player pushes the opposite way, and briefly reduce air control (~0.12 s) right after a wall kick.
9. **Launch vectors you choose yourself, not just physics.** A wall kick's velocity should be a blend of a fixed vector you tune (reliable) and the opposite of your aim (expressive), e.g. `authored.lerp(-aim * speed, 0.4)`. Pure physics gives inconsistent jumps.
10. **Corner correction.** If your head clips a ceiling corner by 1–4 px, nudge the player sideways instead of stopping the jump. Cheap to do and removes a lot of frustration.
11. **Frame-based kick timing.** Kicks have *startup → active → recovery* frames (e.g. 2 / 4 / 10 at 60 fps). This is what makes "landing mid-kick" a readable, fair rule.
12. **Juice**: hitstop (freeze 3–6 frames on hit), screen shake (trauma-based), squash & stretch, dust puffs, afterimages, a short slow-mo on kills. This is half of what people mean by "feel".
13. **All numbers in one Resource** (`PlayerTuning.tres`) with `@export` values, so you can tweak while the game runs (Godot updates exported values live through the remote inspector).

---

## 3. Godot architecture

### 3.1 Project settings (pixel-art, Katana Zero–style look)

| Setting | Value | Why |
|---|---|---|
| `display/window/size/viewport_width × height` | **480 × 270** (or 384 × 216) | Both scale to 1080p with whole-number scaling (×4 / ×5) |
| `display/window/size/window_width_override × height` | 1440 × 810 (or 1920 × 1080) | Desktop window size |
| `display/window/stretch/mode` | **`viewport`** | Renders at true low resolution, so even rotated sprites and particles snap to the pixel grid, which is the authentic look |
| `display/window/stretch/scale_mode` | **`integer`** | No uneven pixel sizes |
| `rendering/textures/canvas_textures/default_texture_filter` | **Nearest** | Crisp pixels |
| `rendering/2d/snap/snap_2d_transforms_to_pixel` | on | Avoids pixel shimmer |
| `physics/common/physics_ticks_per_second` | 60 (try 120 later) | Predictable frame data |
| `physics/common/physics_interpolation` | try it | Smoother on high-refresh monitors; test it together with pixel snapping |

**Camera jitter:** a smoothed `Camera2D` in `viewport` mode moves in whole-pixel steps and can look choppy. Start simple: smooth the camera *target*, and round the camera position. If it still bothers you later, the known advanced fix is to render into a slightly larger `SubViewport` (+2 px) and shift it by the leftover fraction of a pixel when upscaling. That's a polish item, not milestone 1.

**Katana Zero mood:** dark `CanvasModulate` + `PointLight2D` neon accents, a full-screen post-process shader (chromatic aberration, light scanlines, vignette, slight bloom via `WorldEnvironment` glow), a limited colour palette, afterimage trails, slow-mo on kills.

### 3.2 Folder layout

```
res://
  core/            # autoloads: Events (signal bus), GameFeel (hitstop/shake/slowmo), Game (restart)
  player/          player.gd, player.tscn, player_tuning.gd, player_tuning.tres, states/
  combat/          hitbox.gd, hurtbox.gd, kick_hit.gd (data), health.gd
  enemies/         enemy_base.gd, grunt/, dummy/
  props/           crate/, door/
  levels/          test_hallway.tscn, tilesets/
  fx/              shaders/, particles/
  ui/              debug_overlay.tscn
  art/  audio/     # your assets – never committed by me (you decide: gitignore or LFS)
```

Until you have art, everything uses **placeholder visuals drawn in code** (`_draw()` rectangles and lines for the body and legs), so the repo needs no assets.

### 3.3 Collision layers

| # | Name | Used by |
|---|---|---|
| 1 | world | TileMapLayer, static walls |
| 2 | one_way | one-way platforms |
| 3 | player | player body |
| 4 | enemies | enemy bodies |
| 5 | props | breakables, doors |
| 6 | hitbox | kick hitbox, enemy attacks (Area2D) |
| 7 | hurtbox | things that can be hit (Area2D) |

Use **`TileMapLayer`** for levels (the old `TileMap` node is deprecated). Add a custom data layer like `surface_type` (e.g. "metal", "glass" for breakable windows) for sounds/effects later.

### 3.4 The player: two state machines running in parallel

The key structural point: **"kicking while walking doesn't interfere with movement"** means the kick can't be just another state *of* the body. Use two separate state machines that run at the same time:

```
Player (CharacterBody2D)
├─ BodyFSM  (locomotion):  Grounded · Airborne · Stumble · Faceplant · Hurt · Dead
└─ LegsFSM  (action):      Ready · Startup · Active · Recovery · Flail
```

- The **BodyFSM** owns velocity, gravity, and landings.
- The **LegsFSM** owns kicks. When a kick lands (Active frame), it asks the body to apply an impulse (`body.launch(vel)`), or to deal damage.
- Landing quality = `BodyFSM` touching down while asking `LegsFSM` "are you in Recovery?" and checking footing.

For a demo this size, **enum-based states inside the script** (`match state:`) are simpler and easier to debug than one node per state. Move to node-based states only if the player script grows past ~400 lines.

```
Player
├─ CollisionShape2D          (capsule, ~10×26 px at 480×270)
├─ Visual (Node2D)           (flip with scale.x; squash/stretch here)
│   ├─ Body (Sprite2D / placeholder)
│   └─ Legs (Node2D)         (procedural or sprite poses; points toward aim)
├─ Hip (Marker2D)            (kick origin + aim pivot)
│   ├─ SurfaceCast (ShapeCast2D)  mask: world, one_way, props
│   └─ HitCast (ShapeCast2D)      collide_with_areas, mask: hurtbox
├─ Hurtbox (Area2D)
├─ Camera2D (or a separate camera rig in the level)
└─ DebugDraw (Node2D)        (aim line, velocity vector, footing, state names)
```

Use **frame/second counters in code** for coyote, buffer and kick phases rather than `Timer` nodes. They're more precise and easier to reason about.

### 3.5 Kick resolution (the heart of the game)

On the first **Active** frame:

```gdscript
func _resolve_kick(aim: Vector2) -> void:
	# 1. Enemies/props first: hitting things takes priority over pushing off surfaces.
	hit_cast.target_position = aim * tuning.kick_reach
	hit_cast.force_shapecast_update()
	if hit_cast.is_colliding():
		var hurtbox := hit_cast.get_collider(0) as Hurtbox
		if hurtbox:
			hurtbox.take_hit(KickHit.new(tuning.kick_damage, aim, global_position))
			footing = mini(footing + 1, tuning.max_footing)
			GameFeel.hitstop(0.06)
			if aim.y > 0.5:             # downward kick on an enemy = small pogo bounce
				velocity.y = -tuning.pogo_speed
			return

	# 2. Surfaces: push away from them.
	surface_cast.target_position = aim * tuning.kick_reach
	surface_cast.force_shapecast_update()
	if surface_cast.is_colliding():
		var n := surface_cast.get_collision_normal(0)
		if n.y < -0.7:
			_kick_off_floor(aim)        # jump / long jump
		elif absf(n.x) > 0.7:
			_kick_off_wall(n, aim)      # wall kick, refill footing
		else:
			_kick_off_ceiling()
		return

	# 3. Whiff. On the ground it's just an attack with no effect on movement.
```

Wall kick with a tuned vector blended with the aim direction:

```gdscript
func _kick_off_wall(normal: Vector2, aim: Vector2) -> void:
	var authored := Vector2(signf(normal.x) * tuning.wallkick_speed.x, -tuning.wallkick_speed.y)
	var physical := -aim * tuning.wallkick_speed.length()
	velocity = authored.lerp(physical, tuning.wallkick_aim_influence)  # ~0.3–0.5
	footing = tuning.max_footing
	air_control_lock = tuning.wallkick_control_lock                     # ~0.12 s
```

Small extras that help a lot:
- **Aim assist:** if an enemy is within reach and within about ±15° of the aim, snap the kick to it.
- **Wall reach is generous:** the surface ShapeCast can be slightly longer than the enemy one, so wall kicks don't fail by one pixel.
- **Gamepad:** use the right stick for aim (same `aim` vector), so the code stays the same.

### 3.6 Movement core (sketch)

```gdscript
func _physics_process(delta: float) -> void:
	var t := tuning
	var input_x := Input.get_axis("move_left", "move_right")

	# --- horizontal ---
	var target := input_x * t.run_speed
	var rate: float
	if is_on_floor():
		rate = t.ground_accel if input_x != 0.0 else t.ground_decel
		if input_x != 0.0 and signf(input_x) != signf(velocity.x):
			rate = t.turn_accel
	else:
		rate = t.air_accel if input_x != 0.0 else t.air_decel
		if air_control_lock > 0.0:
			rate *= 0.2
		# keep momentum: don't slow a boost down to run speed unless the player pushes against it
		if absf(velocity.x) > t.run_speed and signf(input_x) == signf(velocity.x):
			rate = 0.0
	velocity.x = move_toward(velocity.x, target, rate * delta)

	# --- vertical ---
	if not is_on_floor():
		var g := t.gravity
		if absf(velocity.y) < t.apex_threshold:
			g *= t.apex_gravity_mult
		elif velocity.y > 0.0:
			g *= t.fall_gravity_mult
		velocity.y = minf(velocity.y + g * delta, t.max_fall_speed)

	var was_on_floor := is_on_floor()
	move_and_slide()
	if is_on_floor() and not was_on_floor:
		_on_landed()
	elif was_on_floor and not is_on_floor():
		coyote_timer = t.coyote_time
```

Starting tuning values at 480×270 (px, seconds):

| Param | Value | Param | Value |
|---|---|---|---|
| run_speed | 140 | gravity | 900 |
| ground_accel / decel | 1200 / 1600 | fall_gravity_mult | 1.6 |
| turn_accel | 2400 | apex_threshold / mult | 40 / 0.5 |
| air_accel / decel | 800 / 300 | max_fall_speed | 420 |
| jump (floor kick) speed | 300 (≈ 50 px high) | wallkick_speed | (220, 260) |
| kick_reach | 18–22 | max_footing | 2 |
| coyote_time / kick_buffer | 0.1 / 0.1 | kick frames (S/A/R) | 2 / 4 / 10 |

### 3.7 Combat & enemies

- **Hitbox / Hurtbox components** (`Area2D` scripts) shared by player, enemies and props. A `KickHit` data object carries damage, direction and source.
- **One-hit deaths both ways** + **instant restart** (`R`, or automatically after ~0.5 s). This is the Katana Zero loop, it suits a short demo, and it gives footing real stakes.
- Enemies for the demo:
  1. **Dummy**: stands still, takes hits. For tuning.
  2. **Grunt**: patrol → notice → telegraphed melee lunge (clear wind-up that you learn to read).
  3. **Gunner** (stretch goal): slow, visible projectile you can dodge or **kick back** (a reflected projectile is a great "aha" moment for this mechanic).
- **Props**: breakable crates (they give +1 footing like enemies, so they work as mid-air "footholds" in level design!) and **kickable doors** that stun enemies behind them.

### 3.8 Autoloads

- `Events`: a global signal bus (`player_died`, `enemy_killed`, `footing_changed`…).
- `GameFeel`: `hitstop(duration)` (set `Engine.time_scale` to ~0 briefly, using a timer that ignores time scale), `shake(trauma)`, `slowmo(scale, duration)`.
- `Game`: restart the room, checkpoints.

### 3.9 Debug tools (build these early, they matter as much as the movement code)

- Overlay showing: body state, legs state, footing, velocity, `is_on_floor`, coyote/buffer timers.
- Draw the aim line, kick reach, and the surface normal on hit.
- Keys: `F1` toggle overlay, `F2` slow time ×0.25, `F3` frame advance, `R` restart.
- Optional: draw the player's past positions as a dotted trail to compare jump arcs while tuning.

---

## 4. Milestones

Each milestone ends with something playable. Don't go further until the current one feels good.

| # | Milestone | Done when |
|---|---|---|
| **0** (built, needs playtest) | **Project setup**: pixel settings, input map, collision layers, folders, autoload stubs | Empty grey room runs at 480×270 with integer scaling |
| **1** (built, needs playtest) | **Movement core**: run, accel/decel, gravity shaping, coyote, jump button, debug overlay | Running and jumping feels good with a placeholder box |
| **2** (built, needs playtest) | **Kick system**: mouse aim, LegsFSM frame data, floor/wall/ceiling resolution, buffering, debug draw | You can cross a test room *only by kicking*, and it's fun |
| **3** | **Footing**: costs/refunds, pips, landing quality (clean/stumble/faceplant) | Abusing kicks gets punished, and wall kicks feel like a rescue |
| **4** | **Combat**: hitbox/hurtbox, dummy, grunt, one-hit deaths, instant restart, crates | A short fight in a hallway works start to finish |
| **5** | **Juice**: hitstop, shake, squash/stretch, dust, afterimages, kill slow-mo, SFX hooks | Hitting things *feels* powerful |
| **6** | **Look**: lighting, post-process shader, camera polish, your art swapped in | Screenshots read as "Katana Zero–ish" |
| **7** | **Demo level + tuning**: 1 tutorial hallway → 1 combat hall → 1 combined room; landing tech | Someone else plays it without you explaining anything |

---

## 5. Open design questions (decide while playtesting)

1. ~~Keep a dedicated jump button?~~ **Decided: yes.** `Space`/`W`/gamepad A is a shortcut for "kick the floor straight down". It only works when a floor kick is possible (on the ground or in coyote time), and it never acts as a double jump.
2. **Footing max of 2 or 3?** 2 = tense, 3 = more expressive combos.
3. **Should whiffed ground kicks slow you down at all?** Your description says no, so start with no slowdown, but a tiny slowdown (90% speed) can make kicks feel heavier.
4. **Wall slide / wall cling?** Not having one keeps the "wall kick = deliberate aim" identity. I'd leave it out at first.
5. **Bullet time** (both inspirations have it)? Strong fit, but it's a whole system. Save it for after the demo.
6. ~~Leg visuals: sprite poses or procedural?~~ **Decided for prototyping: procedural** (two-bone IK legs drawn in code, `player/player_visual.gd`). Gameplay never reads the visuals, so switching to sprites later only replaces that one node.
