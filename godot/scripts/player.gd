class_name Player
extends Node3D

signal attacked()
## Player avatar, movement simulation and survival stats, ported 1:1
## from src/player.rs. The simulation is manual (terrain snapping,
## gravity and circle push against world props), not Godot physics.
##
## `pos` is the authoritative world position; the node transform is
## kept in sync every frame (position + walk bob, yaw rotation).

## Rust's f32::EPSILON, used by the move_dir dead zone.
const F32_EPSILON := 1.1920929e-7


## Camera-relative movement direction on the XZ plane. `forward` points
## where the camera looks (yaw 0 is +Z), `right` is screen-right. The
## result is normalized when the input vector is longer than 1.
static func move_dir(yaw: float, forward: float, right: float) -> Vector3:
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var rgt := Vector3(-cos(yaw), 0.0, sin(yaw))
	var v := fwd * forward + rgt * right
	var len_sq := v.length_squared()
	if len_sq > 1.0:
		return v.normalized()
	elif len_sq > F32_EPSILON:
		return v
	return Vector3.ZERO


## Keeps the player inside the generated world bounds (x/z clamped,
## height untouched).
static func clamp_to_world(pos: Vector3) -> Vector3:
	var limit := World.WORLD_HALF - 2.0
	return Vector3(clampf(pos.x, -limit, limit), pos.y, clampf(pos.z, -limit, limit))


## Camera eye position and look direction orbiting a target point.
## `yaw` rotates around Y (0 looks toward +Z), `pitch` (radians, positive
## looks down) tilts, `dist` is the orbit radius. Returns
## [eye: Vector3, forward: Vector3].
static func camera_pose(target: Vector3, yaw: float, pitch: float, dist: float) -> Array:
	var rotation := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var forward := rotation * Vector3(0.0, 0.0, 1.0)
	return [target - forward * dist, forward]


## Interpolates angles along the shortest arc (degrees-agnostic).
static func lerp_angle(a: float, b: float, t: float) -> float:
	var d := fmod(b - a, TAU)
	if d > PI:
		d -= TAU
	if d < -PI:
		d += TAU
	return a + d * t


# ---------------------------------------------------------------------------
# Avatar and per-frame simulation
# ---------------------------------------------------------------------------

const WALK_SPEED := 4.5
const SPRINT_SPEED := 7.5
const GRAVITY := 22.0
const JUMP_SPEED := 8.0
## Seconds between melee attacks.
const ATTACK_COOLDOWN := 0.5
## Duration of the attack swing animation, in seconds.
const ATTACK_ANIM_TIME := 0.25
## Yaw turn rate toward the movement direction, in radians per second.
const TURN_RATE := 12.0

var stats: Stats = Stats.new()
## Authoritative world position of the player's feet.
var pos := Vector3.ZERO
var yaw := 0.0
var vy := 0.0
var grounded := true

var _attack_cd := 0.0
## Remaining seconds of the attack swing animation.
var _attack_anim := 0.0
var _walk_phase := 0.0
var _idle_phase := 0.0
var _leg_l: Node3D
var _leg_r: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _knee_l: Node3D
var _knee_r: Node3D
var _elbow_l: Node3D
var _elbow_r: Node3D
var _torso: Node3D
var _head: Node3D
var _torso_rest_y := 0.0
var _torso_rest_scale := Vector3.ONE
## Rigged-character drive: when the avatar comes from the character kit the
## AnimationPlayer owns the pose and the procedural joints below stay null.
var _anim_player: AnimationPlayer
var _anim_state := ""


## Creates the player avatar under `parent`, standing on the terrain at
## the origin, and returns it.
static func spawn(parent: Node3D) -> Player:
	var player := Player.new()
	player.name = "Player"
	player.pos = Vector3(0.0, World.terrain_height(0.0, 0.0), 0.0)
	player._build_avatar()
	player.position = player.pos
	parent.add_child(player)
	return player


## Fires a melee attack if the cooldown is ready.
func try_attack() -> bool:
	if _attack_cd > 0.0:
		return false
	_attack_cd = ATTACK_COOLDOWN
	_attack_anim = ATTACK_ANIM_TIME
	if _anim_player != null:
		_play_anim("attack")
	attacked.emit()
	return true


## Advances the player one frame. `move_world` is the world-space move
## direction from move_dir() (normalized by the caller), `sprint`/`jump`
## are the buttons held and `resources` the world props to collide with.
## Returns the horizontal speed used.
func update(dt: float, move_world: Vector3, sprint: bool, jump: bool, resources: Array) -> float:
	_attack_cd = maxf(_attack_cd - dt, 0.0)
	_attack_anim = maxf(_attack_anim - dt, 0.0)

	var moving := move_world.length_squared() > 1e-6
	var sprinting := sprint and moving and stats.stamina > 0.0
	stats.update(dt, sprinting)
	var speed := 0.0
	if moving:
		speed = SPRINT_SPEED if sprinting else WALK_SPEED

	if moving:
		var target_yaw := atan2(move_world.x, move_world.z)
		yaw = lerp_angle(yaw, target_yaw, minf(dt * TURN_RATE, 1.0))
		pos += move_world * speed * dt

	# Gravity + ground snapping against the height field: a lag spike
	# (large dt) may overshoot below the ground but is snapped back up.
	vy -= GRAVITY * dt
	pos.y += vy * dt
	var ground := World.terrain_height(pos.x, pos.z)
	if pos.y <= ground:
		pos.y = ground
		vy = 0.0
		grounded = true
	else:
		grounded = false
	if jump and grounded:
		vy = JUMP_SPEED
		grounded = false
	pos = World.collide_player(pos, resources)
	pos = clamp_to_world(pos)

	# Walk bob + facing.
	_walk_phase += speed * dt * 2.2
	var bob := 0.0
	if moving:
		bob = absf(sin(_walk_phase)) * 0.06
	position = pos + Vector3(0.0, bob, 0.0)
	rotation.y = yaw

	# Limb swing: legs alternate, arms counter-swing, right arm attacks.
	if _anim_player != null:
		_drive_animation(moving, sprinting)
	else:
		var s := sin(_walk_phase)
		var swing := 0.7 if moving else 0.0
		var attack := 0.0
		if _attack_anim > 0.0:
			attack = sin(_attack_anim / ATTACK_ANIM_TIME * PI) * -1.7
		_leg_l.rotation.x = s * swing
		_leg_r.rotation.x = -s * swing
		_arm_l.rotation.x = -s * swing * 0.8
		_arm_r.rotation.x = s * swing * 0.8 + attack

		# Knee/elbow bends follow the walk amplitude (zero when idle). The bend
		# peaks on the back swing so the limb folds naturally.
		var bend := 0.55 * swing
		if _knee_l != null:
			_knee_l.rotation.x = maxf(-s, 0.0) * bend
		if _knee_r != null:
			_knee_r.rotation.x = maxf(s, 0.0) * bend
		if _elbow_l != null:
			_elbow_l.rotation.x = maxf(s, 0.0) * bend * 0.7
		if _elbow_r != null:
			_elbow_r.rotation.x = maxf(-s, 0.0) * bend * 0.7

		# Idle breathing: a slow torso lift/expand when standing still.
		if _torso != null:
			if moving:
				_idle_phase = 0.0
				_torso.position.y = _torso_rest_y
				_torso.scale = _torso_rest_scale
			else:
				_idle_phase += dt
				var breath := sin(_idle_phase * 2.2) * 0.012
				_torso.position.y = _torso_rest_y + breath
				_torso.scale = Vector3(_torso_rest_scale.x, _torso_rest_scale.y + breath * 0.25, _torso_rest_scale.z)
	_animate_head(moving)
	return speed


## Picks the rigged clip for the current state: attack swing first, then
## air, run/walk while moving, idle otherwise.
func _drive_animation(moving: bool, sprinting: bool) -> void:
	var want := "idle"
	if _attack_anim > 0.0:
		want = "attack"
	elif not grounded:
		want = "jump"
	elif moving:
		want = "run" if sprinting else "walk"
	_play_anim(want)


## Plays `clip` on the rigged avatar when it differs from the current one.
func _play_anim(clip: String) -> void:
	if _anim_player == null or _anim_state == clip:
		return
	if not _anim_player.has_animation(clip):
		return
	_anim_state = clip
	_anim_player.play(clip)


## Builds the avatar through the Models factory (GLB when present, jointed
## primitives otherwise) and keeps the animatable joint references.
func _build_avatar() -> void:
	var joints := Models.player(self)
	_anim_player = joints.get("animation_player") as AnimationPlayer
	_leg_l = joints.get("leg_l") as Node3D
	_leg_r = joints.get("leg_r") as Node3D
	_arm_l = joints.get("arm_l") as Node3D
	_arm_r = joints.get("arm_r") as Node3D
	_knee_l = joints.get("knee_l") as Node3D
	_knee_r = joints.get("knee_r") as Node3D
	_elbow_l = joints.get("elbow_l") as Node3D
	_elbow_r = joints.get("elbow_r") as Node3D
	_torso = joints.get("torso") as Node3D
	_head = joints.get("head") as Node3D
	if _torso != null:
		_torso_rest_y = _torso.position.y
		_torso_rest_scale = _torso.scale


func _animate_head(moving: bool) -> void:
	if _head == null:
		return
	if moving:
		_head.rotation.x = 0.0
	else:
		_head.rotation.x = sin(_idle_phase * 1.4) * 0.015


# ---------------------------------------------------------------------------
# Survival stats
# ---------------------------------------------------------------------------

## Survival vitals: health, hunger and stamina (Rust: player::Stats).
class Stats:
	const MAX_HP := 100.0
	const MAX_HUNGER := 100.0
	const MAX_STAMINA := 100.0
	## Hunger lost per second.
	const HUNGER_DRAIN := 0.25
	## HP lost per second while starving.
	const STARVE_DAMAGE := 2.0
	const STAMINA_DRAIN := 18.0
	const STAMINA_REGEN := 12.0

	var hp := MAX_HP
	var max_hp := MAX_HP
	var hunger := MAX_HUNGER
	var stamina := MAX_STAMINA

	## Applies damage, clamped so HP never goes below zero.
	func damage(amount: float) -> void:
		hp = maxf(hp - maxf(amount, 0.0), 0.0)

	func is_dead() -> bool:
		return hp <= 0.0

	## Advances needs for one frame.
	func update(dt: float, sprinting: bool) -> void:
		hunger = maxf(hunger - HUNGER_DRAIN * dt, 0.0)
		if hunger <= 0.0:
			hp = maxf(hp - STARVE_DAMAGE * dt, 0.0)
		if sprinting:
			stamina = maxf(stamina - STAMINA_DRAIN * dt, 0.0)
		else:
			stamina = minf(stamina + STAMINA_REGEN * dt, MAX_STAMINA)
