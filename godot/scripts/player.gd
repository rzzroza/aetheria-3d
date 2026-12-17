class_name Player
extends Node3D
## Player avatar and movement math, ported 1:1 from src/player.rs.
## This file currently holds the static math helpers and the survival
## stats; the avatar and per-frame simulation come in a later task.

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
