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


## 64x64 RGBA8 grass texture for the terrain, with the same color math as
## the Rust original: a grass base with soft noise, darker patches and
## sparse bright flecks.
static func make_terrain_texture() -> ImageTexture:
	const SIZE := 64
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var n := value_noise(x * 0.35, y * 0.35)
			var patch := value_noise(x * 0.08 + 7.0, y * 0.08 + 3.0)
			var r := 0.36 + n * 0.12
			var g := 0.55 + n * 0.14
			var b := 0.26 + n * 0.08
			if patch > 0.62:
				r *= 0.82
				g *= 0.88
				b *= 0.8
			if hash2(x, y) > 0.985:
				r = 0.82
				g = 0.78
				b = 0.42
			# Color8 truncates like Rust's `(c * 255.0) as u8`.
			image.set_pixel(x, y, Color8(
				int(clampf(r, 0.0, 1.0) * 255.0),
				int(clampf(g, 0.0, 1.0) * 255.0),
				int(clampf(b, 0.0, 1.0) * 255.0)
			))
	return ImageTexture.create_from_image(image)


## Builds the terrain mesh under `parent` and returns its node: a
## 128x128 segment grid over the world, UVs repeating the texture every
## 6 meters, height-field normals and the generated grass material.
static func build_terrain(parent: Node3D) -> MeshInstance3D:
	const SEGMENTS := 128
	var step := (WORLD_HALF * 2.0) / SEGMENTS
	var row := SEGMENTS + 1
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	vertices.resize(row * row)
	normals.resize(row * row)
	uvs.resize(row * row)
	for j in row:
		for i in row:
			var x := -WORLD_HALF + i * step
			var z := -WORLD_HALF + j * step
			var v := j * row + i
			vertices[v] = Vector3(x, terrain_height(x, z), z)
			normals[v] = terrain_normal(x, z)
			uvs[v] = Vector2(x / 6.0, z / 6.0)
	var indices := PackedInt32Array()
	indices.resize(SEGMENTS * SEGMENTS * 6)
	var k := 0
	for j in SEGMENTS:
		for i in SEGMENTS:
			var v00 := j * row + i
			var v10 := v00 + 1
			var v01 := v00 + row
			var v11 := v01 + 1
			# Godot treats clockwise triangles, as seen by the camera, as
			# front faces, so this order keeps the terrain visible from above.
			indices[k] = v00
			indices[k + 1] = v10
			indices[k + 2] = v01
			indices[k + 3] = v10
			indices[k + 4] = v11
			indices[k + 5] = v01
			k += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := StandardMaterial3D.new()
	material.albedo_texture = make_terrain_texture()
	mesh.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.name = "Terrain"
	instance.mesh = mesh
	parent.add_child(instance)
	return instance
