class_name PlayerTuning
extends Resource
## Every number that affects how the player feels lives here.
##
## Values are in pixels and seconds at the 480x270 internal resolution,
## and kick timings are in physics frames (60 per second).
## Edit player_tuning.tres in the inspector, or tweak it while the game runs
## through the Remote scene tree (Player > tuning).

@export_group("Run")
## Top horizontal speed from input alone (px/s).
@export var run_speed: float = 210.0
## How fast you reach run_speed on the ground (px/s²).
@export var ground_accel: float = 1800.0
## How fast you stop on the ground with no input (px/s²).
@export var ground_decel: float = 2400.0
## Used instead of ground_accel when input points against your velocity.
## Makes direction changes snappy.
@export var turn_accel: float = 3600.0

@export_group("Air")
@export var air_accel: float = 1200.0
## Low on purpose: in the air you keep your momentum when you let go.
@export var air_decel: float = 450.0
## Multiplier on air acceleration while the control lock (after a wall kick) is active.
@export_range(0.0, 1.0) var locked_air_control: float = 0.2

@export_group("Gravity")
@export var gravity: float = 1350.0
## Extra gravity while falling. Makes jumps snappy instead of floaty.
@export var fall_gravity_mult: float = 1.6
## Near the top of a jump (|velocity.y| below this) gravity is reduced...
@export var apex_threshold: float = 60.0
## ...by this much. Gives a short "hang" so you can aim a kick mid-air.
@export var apex_gravity_mult: float = 0.5
## Gravity while still rising but the jump/kick button was released (short hop).
@export var jump_cut_gravity_mult: float = 2.5
@export var max_fall_speed: float = 630.0

@export_group("Forgiveness")
## You can still kick off the floor this long after walking off a ledge (s).
@export var coyote_time: float = 0.1
## A kick/jump pressed this long before it becomes possible still comes out (s).
@export var input_buffer_time: float = 0.1
## If your head clips a ceiling corner by up to this many pixels, you get nudged around it.
@export var corner_correction_px: int = 6

@export_group("Kick: frame data")
## Physics frames before the kick can connect (wind-up).
@export var kick_startup_frames: int = 2
## Frames the kick can connect for. Hitting anything during this window counts.
@export var kick_active_frames: int = 4
## Recovery after a kick that connected (floor, wall, ceiling).
@export var kick_recovery_frames_hit: int = 6
## Recovery after a whiff. Longer, so missing costs you something.
@export var kick_recovery_frames_whiff: int = 12
## Gravity multiplier during startup + active frames of an AIR kick.
## A slight hang that makes mid-air kicks feel deliberate.
@export var air_kick_gravity_mult: float = 0.5

@export_group("Kick: reach")
## Distance from the hip the kick checks for surfaces (px). The cast shape adds its radius on top.
@export var kick_reach: float = 24.0
## On the ground / in coyote time, a kick counts as "at the floor" when aim.y is at least this.
## 0.55 is about 33° below horizontal: low kicks at an enemy's legs stay attacks, not jumps.
@export_range(0.0, 1.0) var floor_kick_min_aim_y: float = 0.55

@export_group("Kick: floor (jump)")
## Upward speed of a floor kick. Jump height = speed² / (2 * gravity) → ~75 px (about two bodies).
@export var floor_kick_speed: float = 450.0
## Horizontal push when the floor kick is aimed diagonally (long jump).
@export var floor_kick_horizontal: float = 240.0
## Horizontal speed cap after a long jump.
@export var floor_kick_max_x: float = 360.0

@export_group("Kick: wall")
## Authored launch: x = away from the wall, y = up.
@export var wallkick_speed: Vector2 = Vector2(330.0, 390.0)
## 0 = always the authored vector (reliable), 1 = pure "opposite of aim" (expressive).
@export_range(0.0, 1.0) var wallkick_aim_influence: float = 0.4
## Reduced air control right after a wall kick, so you don't steer straight back into the wall (s).
@export var wallkick_control_lock: float = 0.12

@export_group("Kick: ceiling")
## Downward speed when kicking off a ceiling.
@export var ceiling_kick_speed: float = 420.0

@export_group("Footing")
## How many air kicks you can do before your legs are "spent".
@export_range(1, 5) var max_footing: int = 2
## Footing spent per kick started in the air. Kicks started on the ground are free.
@export var air_kick_cost: int = 1
## A wall kick refills footing completely. This is the reward for reading the level.
@export var wall_kick_restores: bool = true
## An air kick that bounces off the floor (with footing left) refills footing.
## Off by default: otherwise "kick, kick, bounce" chains forever near the ground.
@export var floor_kick_restores: bool = false
## Frames the legs flail when you try to kick with no footing and nothing to push against.
@export var flail_frames: int = 10

@export_group("Landing")
## Landing while a mid-air kick is still going: a short stumble.
@export var stumble_time: float = 0.2
## Speed multiplier while stumbling (you can still shuffle along).
@export_range(0.0, 1.0) var stumble_speed_mult: float = 0.4
## Landing with no footing left: you fall on your face and can't act.
@export var faceplant_time: float = 0.6
## How fast you stop sliding along the floor on your face (px/s²).
@export var faceplant_friction: float = 750.0

@export_group("Landing save (roll)")
## With no footing left, a kick aimed at the floor that's ACTIVE at the moment you touch
## down turns the faceplant into a roll. It's a save, not a boost: no bounce, no extra height.
@export var roll_save_enabled: bool = true
## How steeply you have to aim at the floor for the save (aim.y; 0.8 ≈ 53° below horizontal).
@export_range(0.0, 1.0) var roll_save_min_aim_y: float = 0.8
## Also count the kick's startup frames as part of the save window (wider window = easier).
@export var roll_save_counts_startup: bool = false
## How long the roll lasts (you can't act, but you keep your momentum).
@export var roll_time: float = 0.3
## Friction while rolling (px/s²). Low, so the roll carries you forward.
@export var roll_friction: float = 375.0

@export_group("Combat")
## How hard a kick knocks an enemy back (px/s).
@export var kick_knockback: float = 480.0
## Footing gained when a kick hits an enemy or a prop.
@export var target_hit_footing: int = 1
## Push you get from kicking an enemy in the air: x = away from it, y = up.
## Lighter than a wall kick: enemies aren't as solid as walls.
@export var target_recoil: Vector2 = Vector2(180.0, 225.0)
## Upward speed when you kick an enemy below you (a pogo bounce).
@export var pogo_speed: float = 390.0
## Aim assist: an enemy within reach and within this angle of your aim gets hit (degrees).
@export_range(0.0, 45.0) var aim_assist_degrees: float = 15.0
## Extra reach for hitting enemies, on top of kick_reach (px).
@export var target_reach_bonus: float = 4.5

@export_group("Shield block")
## Footing lost when you kick a shield.
@export var shield_block_footing_cost: int = 2
## Knockback when a shield blocks you: x = away from it, y = up (off your feet).
@export var shield_block_knockback: Vector2 = Vector2(225.0, 255.0)
## Reduced air control after being blocked, so you can't steer straight back (s).
@export var shield_block_control_lock: float = 0.25

@export_group("Shoved")
## When an enemy shoves you (standing inside a shield grunt): pushed away along the floor.
@export var shove_speed: float = 390.0
## How fast the shove slide stops (px/s²). You have no control while sliding.
@export var shove_friction: float = 975.0
## false: the shove makes you stumble. true: it knocks you on your face (harsher).
@export var shove_faceplants: bool = false
@export var shove_stumble_time: float = 0.4
@export var shove_faceplant_time: float = 0.55

@export_group("Death")
## Knockback speed when you get hit.
@export var death_knockback: float = 270.0
