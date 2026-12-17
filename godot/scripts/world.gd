class_name World
extends RefCounted
## Procedural world math: deterministic 32-bit hash, value noise and the
## terrain height field, ported 1:1 from src/world.rs.

## Half extent of the playable world, in meters. The terrain covers
## [-WORLD_HALF, WORLD_HALF] on both axes.
const WORLD_HALF := 80.0


## Deterministic hash of an integer lattice point, in [0, 1]. Every step
## wraps at 32 bits (GDScript ints are 64-bit) so it matches the Rust u32 math.
static func hash2(x: int, z: int) -> float:
	var h := ((x & 0xFFFFFFFF) * 374761393 + (z & 0xFFFFFFFF) * 668265263) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	return float((h ^ (h >> 16)) & 0xFFFF) / 65535.0


## Smoothly interpolated value noise over the hash lattice.
static func value_noise(x: float, z: float) -> float:
	if not is_finite(x) or not is_finite(z):
		return 0.0
	var xi := floorf(x)
	var zi := floorf(z)
	var xf := x - xi
	var zf := z - zi
	var u := xf * xf * (3.0 - 2.0 * xf)
	var v := zf * zf * (3.0 - 2.0 * zf)
	var x0 := _lattice_index(xi)
	var z0 := _lattice_index(zi)
	var a := hash2(x0, z0)
	var b := hash2(x0 + 1, z0)
	var c := hash2(x0, z0 + 1)
	var d := hash2(x0 + 1, z0 + 1)
	return lerpf(lerpf(a, b, u), lerpf(c, d, u), v)


## Three octaves of value noise, before spawn flattening.
static func raw_height(x: float, z: float) -> float:
	return (
		value_noise(x * 0.02 + 10.0, z * 0.02 + 10.0) * 5.0
		+ value_noise(x * 0.06 + 40.0, z * 0.06 + 40.0) * 1.8
		+ value_noise(x * 0.15, z * 0.15) * 0.5
	)


## Terrain height at a world position. Deterministic, finite for every
## finite input, and flattened around the spawn point (origin).
static func terrain_height(x: float, z: float) -> float:
	if not is_finite(x) or not is_finite(z):
		return 0.0
	var origin := raw_height(0.0, 0.0)
	var h := raw_height(x, z) - origin
	var flat := clampf(1.0 - sqrt(x * x + z * z) / 16.0, 0.0, 1.0)
	return lerpf(h, 0.0, flat)


## Approximate surface normal of the height field.
static func terrain_normal(x: float, z: float) -> Vector3:
	var d := 0.5
	var dx := terrain_height(x + d, z) - terrain_height(x - d, z)
	var dz := terrain_height(x, z + d) - terrain_height(x, z - d)
	return Vector3(-dx, 2.0 * d, -dz).normalized()


## Lattice index like Rust's saturating `f32 as i32` cast.
static func _lattice_index(v: float) -> int:
	return int(clampf(v, -2147483648.0, 2147483647.0))
