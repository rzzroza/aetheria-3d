class_name World
extends RefCounted
## Procedural world math: deterministic 32-bit hash, value noise and the
## terrain height field, ported 1:1 from src/world.rs.

## Half extent of the playable world, in meters. The terrain covers
## [-WORLD_HALF, WORLD_HALF] on both axes.
const WORLD_HALF := 80.0

## Gatherable world props.
enum ResourceKind { TREE, ROCK, BUSH }


## A gatherable world object: its kind, prop node, ground position and
## depletion/respawn state.
class ResourceNode:
	var kind: int
	var node: Node3D
	var position: Vector3
	var depleted := false
	## Seconds until respawn while depleted.
	var respawn := 0.0

	func _init(kind_: int = 0, node_: Node3D = null, position_: Vector3 = Vector3.ZERO) -> void:
		kind = kind_
		node = node_
		position = position_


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
	material.albedo_texture = Textures.terrain_albedo()
	material.roughness = 1.0
	mesh.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.name = "Terrain"
	instance.mesh = mesh
	parent.add_child(instance)
	return instance


# ---------------------------------------------------------------------------
# Resources: trees, rocks, berry bushes
# ---------------------------------------------------------------------------

## Collision radius of a resource kind, in meters.
static func resource_radius(kind: int) -> float:
	match kind:
		ResourceKind.ROCK:
			return 0.85
		ResourceKind.BUSH:
			return 0.25
		_:
			return 0.45


## Seconds a depleted resource takes to grow back.
static func resource_respawn_secs(kind: int) -> float:
	match kind:
		ResourceKind.ROCK:
			return 180.0
		ResourceKind.BUSH:
			return 45.0
		_:
			return 120.0


## Gathering progress per second with bare hands.
static func resource_gather_speed(kind: int) -> float:
	match kind:
		ResourceKind.ROCK:
			return 0.15
		ResourceKind.BUSH:
			return 0.8
		_:
			return 0.5


## Interaction prompt shown near a resource.
static func resource_prompt(kind: int) -> String:
	match kind:
		ResourceKind.ROCK:
			return "Tahan E · Tambang batu"
		ResourceKind.BUSH:
			return "Tahan E · Petik beri"
		_:
			return "Tahan E · Tebang pohon"


## Loot from gathering a resource: an Array of [ItemId, amount] pairs,
## drawn in the same order as the Rust original.
static func resource_loot(kind: int, rng: GameRng) -> Array:
	match kind:
		ResourceKind.TREE:
			var loot: Array = [[Inventory.ItemId.WOOD, rng.range_i(2, 4)]]
			if rng.unit() < 0.4:
				loot.append([Inventory.ItemId.FIBER, 1])
			return loot
		ResourceKind.ROCK:
			return [[Inventory.ItemId.STONE, rng.range_i(2, 3)]]
		_:
			return [[Inventory.ItemId.BERRY, rng.range_i(1, 2)], [Inventory.ItemId.FIBER, 1]]


## Spawns trees, rocks and bushes across the world (160/70/90) under
## `parent` and returns the ResourceNode list. With `rng` null the layout is
## seeded from the clock, like Rust's Rand::from_clock(); tests pass a
## seeded GameRng so spawns are deterministic.
static func spawn_resources(parent: Node3D, rng: GameRng = null) -> Array:
	var gen := rng
	if gen == null:
		gen = GameRng.new_seeded(Time.get_ticks_usec() ^ GameRng.DEFAULT_SEED)
	var resources: Array = []
	var placed: Array[Vector3] = []
	var limit := WORLD_HALF - 6.0

	# (kind, count, min distance from spawn, min spacing between props)
	var plan := [
		[ResourceKind.TREE, 160, 8.0, 4.2],
		[ResourceKind.ROCK, 70, 6.0, 5.0],
		[ResourceKind.BUSH, 90, 5.0, 3.6],
	]
	for entry in plan:
		var kind: int = entry[0]
		var count: int = entry[1]
		var min_origin: float = entry[2]
		var spacing: float = entry[3]
		var spawned := 0
		var attempts := 0
		while spawned < count and attempts < count * 40:
			attempts += 1
			var x := gen.range_f32(-limit, limit)
			var z := gen.range_f32(-limit, limit)
			if sqrt(x * x + z * z) < min_origin:
				continue
			var pos := Vector3(x, terrain_height(x, z), z)
			var blocked := false
			for p in placed:
				if Vector2(p.x - pos.x, p.z - pos.z).length() < spacing:
					blocked = true
					break
			if blocked:
				continue
			placed.append(pos)
			var prop := _make_resource_prop(kind, gen)
			prop.position = pos
			prop.rotation.y = gen.range_f32(0.0, TAU)
			parent.add_child(prop)
			resources.append(ResourceNode.new(kind, prop, pos))
			spawned += 1
	return resources


## Advances respawn timers: depleted props are hidden, and grow back
## visible once their timer runs out.
static func update_resources(resources: Array, dt: float) -> void:
	for r: ResourceNode in resources:
		if not r.depleted:
			continue
		if r.node != null:
			r.node.visible = false
		r.respawn -= dt
		if r.respawn <= 0.0:
			r.depleted = false
			if r.node != null:
				r.node.visible = true


## Pushes `pos` out of the props' circle collisions on the XZ plane and
## returns it. Depleted resources do not collide.
static func collide_player(pos: Vector3, resources: Array) -> Vector3:
	for r: ResourceNode in resources:
		if r.depleted:
			continue
		var radius := resource_radius(r.kind) + 0.35
		var dx := pos.x - r.position.x
		var dz := pos.z - r.position.z
		var dist_sq := dx * dx + dz * dz
		if dist_sq < radius * radius and dist_sq > 1e-6:
			var dist := sqrt(dist_sq)
			var push := (radius - dist) / dist
			pos.x += dx * push
			pos.z += dz * push
	return pos


## Builds a resource prop from primitives, consuming RNG in the same order
## as the Rust original: part colors first, then the overall scale. Parts
## take the HD material textures (bark, leaves, stone) when they exist and
## keep their flat colors otherwise.
static func _make_resource_prop(kind: int, gen: GameRng) -> Node3D:
	var prop := Node3D.new()
	prop.name = "Resource"
	match kind:
		ResourceKind.TREE:
			_add_part(prop, _cylinder_mesh(8, 0.22, 2.4), Color8(96, 66, 40),
					Vector3(0.0, 1.2, 0.0), Vector3.ONE, Textures.bark(), 0.95)
			_add_part(prop, _cone_mesh(10, 1.6, 2.4), _tree_green(gen.range_f32(0.85, 1.15)),
					Vector3(0.0, 3.0, 0.0), Vector3.ONE, Textures.leaves(), 0.9)
			_add_part(prop, _cone_mesh(8, 1.1, 1.8), _tree_green(gen.range_f32(0.95, 1.25)),
					Vector3(0.0, 4.1, 0.0), Vector3.ONE, Textures.leaves(), 0.9)
			prop.scale = Vector3.ONE * gen.range_f32(0.85, 1.35)
		ResourceKind.ROCK:
			var shade := gen.range_f32(0.4, 0.62)
			_add_part(
				prop, _sphere_mesh(8, 6, 0.9), _rock_grey(shade),
				Vector3(0.0, 0.45, 0.0), Vector3(1.0, 0.65, 0.9), Textures.rock(), 0.8
			)
			_add_part(prop, _sphere_mesh(6, 5, 0.45), _rock_grey(shade * 0.85),
					Vector3(0.55, 0.25, 0.3), Vector3.ONE, Textures.rock(), 0.8)
			prop.scale = Vector3.ONE * gen.range_f32(0.7, 1.6)
		_:
			var g := gen.range_f32(0.8, 1.1)
			var leaf := Color8(50, int(110.0 * g), 45)
			var berry := Color8(190, 40, 55)
			_add_part(
				prop, _sphere_mesh(8, 6, 0.6), leaf,
				Vector3(0.0, 0.4, 0.0), Vector3(1.1, 0.75, 1.0), Textures.leaves(), 0.9
			)
			for i in 3:
				var a := i * 2.1
				_add_part(
					prop, _sphere_mesh(5, 4, 0.09), berry,
					Vector3(cos(a) * 0.5, 0.45 + 0.2 * sin(a * 1.7), sin(a) * 0.5)
				)
			prop.scale = Vector3.ONE * gen.range_f32(0.8, 1.2)
	return prop


static func _tree_green(g: float) -> Color:
	return Color8(60, int(120.0 * g), 50)


static func _rock_grey(s: float) -> Color:
	return Color8(int(150.0 * s), int(150.0 * s), int(155.0 * s))


## Adds one primitive part to a prop: mesh, colored material, offset,
## optional part scale, optional HD texture and roughness, and no shadow
## casting like the Rust build. With a texture the flat color becomes a light
## tint so the texture reads; without one the part keeps its solid color.
static func _add_part(
	parent: Node3D,
	mesh: PrimitiveMesh,
	color: Color,
	offset: Vector3,
	part_scale: Vector3 = Vector3.ONE,
	texture: Texture2D = null,
	roughness: float = 1.0
) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	if texture != null:
		material.albedo_texture = texture
		material.albedo_color = color.lerp(Color.WHITE, 0.75)
	else:
		material.albedo_color = color
	material.roughness = roughness
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = offset
	instance.scale = part_scale
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


static func _cylinder_mesh(segments: int, radius: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	return mesh


static func _cone_mesh(segments: int, radius: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	return mesh


static func _sphere_mesh(segments: int, rings: int, radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radial_segments = segments
	mesh.rings = rings
	mesh.radius = radius
	mesh.height = radius * 2.0
	return mesh


static func _box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


# ---------------------------------------------------------------------------
# Buildings: placeable structures
# ---------------------------------------------------------------------------

## A placed structure: what it is, its mesh node, where it stands and its
## snapped yaw.
class Building:
	var kind: int
	var node: Node3D
	var position: Vector3
	var yaw: float

	func _init(kind_: int = 0, node_: Node3D = null, position_: Vector3 = Vector3.ZERO, yaw_: float = 0.0) -> void:
		kind = kind_
		node = node_
		position = position_
		yaw = yaw_


## Snaps a yaw to the nearest quarter turn (walls and floors align to a grid).
static func snap_rotation(yaw: float) -> float:
	return roundf(yaw / (PI / 2.0)) * (PI / 2.0)


## Position where a placeable lands: 3 m ahead of the player, on the terrain.
static func placement_position(player_pos: Vector3, player_yaw: float) -> Vector3:
	var x := player_pos.x + sin(player_yaw) * 3.0
	var z := player_pos.z + cos(player_yaw) * 3.0
	return Vector3(x, terrain_height(x, z), z)


## Spawns a placed structure under `parent` and returns its node, or null
## when `kind` is not placeable. A campfire also adds its point light.
static func spawn_building(kind: int, pos: Vector3, yaw: float, parent: Node3D) -> Node3D:
	if not Inventory.is_placeable(kind):
		return null
	var root := Node3D.new()
	root.name = "Building"
	root.position = pos
	root.rotation.y = yaw
	match kind:
		Inventory.ItemId.CAMPFIRE:
			_build_campfire(root)
		Inventory.ItemId.WORKBENCH:
			_build_workbench(root)
		Inventory.ItemId.WALL:
			_add_part(root, _box_mesh(Vector3(2.0, 2.0, 0.26)), Color8(140, 104, 66), Vector3(0.0, 1.0, 0.0))
		Inventory.ItemId.FLOOR:
			_add_part(root, _box_mesh(Vector3(2.0, 0.14, 2.0)), Color8(150, 112, 72), Vector3(0.0, 0.07, 0.0))
		Inventory.ItemId.BEDROLL:
			_add_part(root, _box_mesh(Vector3(0.9, 0.12, 1.9)), Color8(170, 60, 60), Vector3(0.0, 0.06, 0.0))
			_add_part(
				root, _sphere_mesh(12, 12, 0.3), Color8(235, 230, 220),
				Vector3(0.0, 0.14, -0.75), Vector3(1.0, 0.4, 1.0)
			)
	parent.add_child(root)
	if kind == Inventory.ItemId.CAMPFIRE:
		_add_campfire_light(pos, parent)
	return root


## Six stones around three logs under a two-cone flame, like the Rust build.
static func _build_campfire(root: Node3D) -> void:
	var stone := Color8(120, 118, 115)
	for i in 6:
		var a := i * TAU / 6.0
		_add_part(
			root, _sphere_mesh(6, 5, 0.16), stone,
			Vector3(cos(a) * 0.55, 0.1, sin(a) * 0.55), Vector3(1.0, 0.7, 1.0)
		)
	var log_color := Color8(110, 74, 42)
	for i in 3:
		var a := i * TAU / 3.0
		var log := _add_part(root, _cylinder_mesh(6, 0.08, 0.8), log_color, Vector3(0.0, 0.12, 0.0))
		log.basis = Basis(Vector3(cos(a), 0.0, sin(a)).normalized(), 0.5)
	_add_part(root, _cone_mesh(7, 0.28, 0.55), Color8(255, 140, 40), Vector3(0.0, 0.32, 0.0))
	_add_part(root, _cone_mesh(6, 0.15, 0.4), Color8(255, 220, 90), Vector3(0.0, 0.42, 0.0))


## A wooden top on four legs.
static func _build_workbench(root: Node3D) -> void:
	_add_part(root, _box_mesh(Vector3(1.4, 0.12, 0.8)), Color8(130, 90, 55), Vector3(0.0, 0.9, 0.0))
	for corner in [
		Vector3(0.6, 0.45, 0.3), Vector3(-0.6, 0.45, 0.3),
		Vector3(0.6, 0.45, -0.3), Vector3(-0.6, 0.45, -0.3),
	]:
		_add_part(root, _box_mesh(Vector3(0.12, 0.9, 0.12)), Color8(100, 68, 40), corner)


## Warm point light of a campfire, 1 m above the flames.
static func _add_campfire_light(pos: Vector3, parent: Node3D) -> void:
	var light := OmniLight3D.new()
	light.name = "CampfireLight"
	light.position = pos + Vector3(0.0, 1.0, 0.0)
	light.omni_range = 9.0
	light.light_color = Color(1.0, 0.66, 0.32)
	parent.add_child(light)
