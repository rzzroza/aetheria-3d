class_name Player
extends Node3D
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
var _leg_l: Node3D
var _leg_r: Node3D
var _arm_l: Node3D
var _arm_r: Node3D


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
	var s := sin(_walk_phase)
	var swing := 0.7 if moving else 0.0
	var attack := 0.0
	if _attack_anim > 0.0:
		attack = sin(_attack_anim / ATTACK_ANIM_TIME * PI) * -1.7
	_leg_l.rotation.x = s * swing
	_leg_r.rotation.x = -s * swing
	_arm_l.rotation.x = -s * swing * 0.8
	_arm_r.rotation.x = s * swing * 0.8 + attack
	return speed


## Builds the avatar as a jointed hierarchy of primitive parts: the
## limbs rotate around their pivots for the walk and attack animation.
func _build_avatar() -> void:
	var skin := Color8(240, 196, 158)
	var shirt := Color8(72, 112, 205)
	var pants := Color8(64, 52, 40)
	var hair := Color8(74, 48, 32)

	_leg_l = _limb("LegL", Vector3(0.15, 0.64, 0.0), Vector3(0.22, 0.64, 0.24), pants)
	_leg_r = _limb("LegR", Vector3(-0.15, 0.64, 0.0), Vector3(0.22, 0.64, 0.24), pants)
	_arm_l = _limb("ArmL", Vector3(0.39, 1.34, 0.0), Vector3(0.16, 0.62, 0.16), skin)
	_arm_r = _limb("ArmR", Vector3(-0.39, 1.34, 0.0), Vector3(0.16, 0.62, 0.16), skin)

	var torso := Node3D.new()
	torso.name = "Torso"
	torso.position = Vector3(0.0, 1.03, 0.0)
	add_child(torso)
	_part(torso, _box_mesh(Vector3(0.56, 0.74, 0.34)), shirt, Vector3.ZERO)
	# Belt.
	_part(torso, _box_mesh(Vector3(0.58, 0.1, 0.36)), Color8(120, 84, 50), Vector3(0.0, -0.36, 0.0))

	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(0.0, 1.63, 0.0)
	add_child(head)
	_part(head, _sphere_mesh(0.23), skin, Vector3.ZERO)
	var hair_part := _part(head, _sphere_mesh(0.235), hair, Vector3(0.0, 0.1, -0.04))
	hair_part.scale = Vector3(1.0, 0.7, 1.0)


## One limb: a pivot at its joint with the box hanging below it, so
## rotating the pivot swings the limb.
func _limb(joint_name: String, pivot: Vector3, limb_size: Vector3, color: Color) -> Node3D:
	var joint := Node3D.new()
	joint.name = joint_name
	joint.position = pivot
	add_child(joint)
	_part(joint, _box_mesh(limb_size), color, Vector3(0.0, -limb_size.y / 2.0, 0.0))
	return joint


## Adds one colored primitive part under `parent`.
func _part(parent: Node3D, mesh: PrimitiveMesh, color: Color, offset: Vector3) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = offset
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


static func _box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


## Low-poly sphere matching the Rust original's 12x12 tesselation.
static func _sphere_mesh(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 12
	return mesh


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
