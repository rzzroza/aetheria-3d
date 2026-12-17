class_name EnemyManager
extends RefCounted
## Night enemies ("Shade" family): kinds, per-day stats, cone combat math
## and drops, ported 1:1 from src/enemies.rs. Spawning, chasing and the
## attack loop are runtime work for the enemy nodes (later task); this
## class only owns the pure math.

## Half-angle of the melee cone, in degrees.
const ATTACK_HALF_ANGLE := 60.0

## Which flavour of shade spawned.
enum EnemyKind { SHADE, SWIFT, BRUTE }


## True when `target` lies within `range_m` and inside the frontal cone
## (half angle `half_angle_deg`) of a character at `origin` facing `yaw`.
## Height is ignored: the cone is measured on the ground plane.
static func cone_contains(origin: Vector3, yaw: float, range_m: float,
		half_angle_deg: float, target: Vector3) -> bool:
	var rel := Vector3(target.x - origin.x, 0.0, target.z - origin.z)
	var dist := rel.length()
	if dist < 1e-4:
		# Overlapping the attacker counts as a hit.
		return true
	if dist > range_m:
		return false
	var forward := Vector3(sin(yaw), 0.0, cos(yaw))
	return rel.normalized().dot(forward) >= cos(deg_to_rad(half_angle_deg))


## Derived combat numbers for one kind at the current `day`:
## {hp, speed, damage, scale, body: Color, eye: Color, xp}.
static func kind_stats(kind: int, day: int) -> Dictionary:
	var d := float(day)
	match kind:
		EnemyKind.SWIFT:
			return {
				"hp": 18.0 + d * 4.0,
				"speed": 4.4 + d * 0.15,
				"damage": 6.0 + d * 0.8,
				"scale": 0.75,
				"body": Color8(20, 80, 80),
				"eye": Color8(90, 255, 240),
				"xp": 8.0 + d * 1.5,
			}
		EnemyKind.BRUTE:
			return {
				"hp": 60.0 + d * 10.0,
				"speed": 1.8 + d * 0.08,
				"damage": 13.0 + d * 1.2,
				"scale": 1.35,
				"body": Color8(80, 24, 30),
				"eye": Color8(255, 140, 50),
				"xp": 22.0 + d * 4.0,
			}
		_:
			return {
				"hp": 30.0 + d * 6.0,
				"speed": 2.6 + d * 0.12,
				"damage": 8.0 + d,
				"scale": 1.0,
				"body": Color8(52, 30, 70),
				"eye": Color8(235, 70, 210),
				"xp": 10.0 + d * 2.0,
			}


## Weighted pick of the shade flavour (Rust: EnemyKind::pick): brutes at
## 25% and swifts at 35% from day 2 on, shades otherwise. Always consumes
## one RNG roll, even on day 1, to keep the stream identical to the Rust
## original.
static func pick_kind(rng: GameRng, day: int) -> int:
	var roll := rng.unit()
	if day >= 2 and roll < 0.25:
		return EnemyKind.BRUTE
	elif day >= 2 and roll < 0.6:
		return EnemyKind.SWIFT
	return EnemyKind.SHADE


## What `kills` slain shades leave behind: one shadow essence each, or
## nothing for zero kills.
static func drops_for_kills(kills: int) -> Array:
	if kills == 0:
		return []
	return [[Inventory.ItemId.ESSENCE, kills]]
