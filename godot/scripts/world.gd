class_name World
extends RefCounted
## Procedural world math: deterministic 32-bit hash, value noise and the
## terrain height field, ported 1:1 from src/world.rs.

## Half extent of the playable world, in meters. The terrain covers
## [-WORLD_HALF, WORLD_HALF] on both axes.
const WORLD_HALF := 80.0

## Terrain grid resolution: 192x192 segments (up from 128) smooths the hills
## without breaking the mobile vertex budget (~37k vertices).
const TERRAIN_SEGMENTS := 192

## Decorative instance budgets. Repeated props are MultiMeshes, so the whole
## dressing costs four draw calls regardless of these counts: 700 grass
## tufts, 180 flowers, 18 cloud billboards and one water plane.
const GRASS_COUNT := 700
const FLOWER_COUNT := 180
const CLOUD_COUNT := 18
## Water fills the lowest basins only; the terrain minimum is around -0.7.
const WATER_LEVEL := -0.6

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


## Builds the terrain mesh under `parent` and returns its node: a
## TERRAIN_SEGMENTS x TERRAIN_SEGMENTS grid over the world, UVs repeating the
## texture every 6 meters, height-field normals and the generated grass
## material (fully rough, non-metallic, anisotropic filtering).
static func build_terrain(parent: Node3D) -> MeshInstance3D:
	const SEGMENTS := TERRAIN_SEGMENTS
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
	material.normal_enabled = true
	material.normal_texture = Textures.terrain_normal()
	material.normal_scale = 0.15
	material.roughness = 1.0
	material.metallic = 0.0
	# Grazing-angle ground is the worst case for texture shimmer.
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	# Subtle distance-based blend: fade albedo contribution with distance from
	# world origin so far terrain feels less repetitive and more grounded.
	# The terrain spans WORLD_HALF meters from center; use that as the scale.
	var t := 0.3  # fixed mild blend; can be made dynamic per-instance later
	# Blend the albedo contribution: mild desaturation at "infinite" distance
	var blend := 1.0 - t * 0.2
	material.albedo_color = material.albedo_color.lerp(Color(0.9, 0.92, 0.95), blend)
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
	_dress_terrain(parent, resources)
	return resources


# ---------------------------------------------------------------------------
# Terrain dressing: grass, flowers, water and clouds
# ---------------------------------------------------------------------------

## Adds the cheap decorative layer under `parent`: a translucent water plane
## in the low basins, MultiMesh grass and flowers on the height field, and
## cloud billboards ringing the world. Uses its own RNG derived from the
## spawned layout, so the gameplay RNG stream is untouched.
static func _dress_terrain(parent: Node3D, resources: Array) -> void:
	var dress := GameRng.new_seeded(_dressing_seed(resources))
	_add_water(parent)
	_scatter_ground(parent, "Grass", GRASS_COUNT, dress, _tuft_mesh(Color8(60, 130, 50)))
	_scatter_ground(parent, "Flowers", FLOWER_COUNT, dress, _tuft_mesh(Color8(240, 210, 90)))
	_add_clouds(parent, dress)


## Render-only seed: a stable hash of the spawned resource layout, so the
## same world seed dresses the same way without consuming gameplay draws.
static func _dressing_seed(resources: Array) -> int:
	var value := 0x51ED270B
	for r: ResourceNode in resources:
		value = (value * 33 + int(r.position.x * 1024.0) + int(r.position.z * 2048.0)) & 0x7FFFFFFF
	return value


## Flat translucent water plane at WATER_LEVEL, covering the world.
static func _add_water(parent: Node3D) -> void:
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(WORLD_HALF * 2.0, WORLD_HALF * 2.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.15, 0.35, 0.6, 0.45)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = 0.15
	mesh.material = material
	var water := MeshInstance3D.new()
	water.name = "Water"
	water.mesh = mesh
	water.position = Vector3(0.0, WATER_LEVEL, 0.0)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(water)


## Scatters `count` copies of `mesh` on dry terrain as one MultiMesh.
static func _scatter_ground(parent: Node3D, node_name: String, count: int,
		rng: GameRng, mesh: PrimitiveMesh) -> void:
	var transforms: Array[Transform3D] = []
	var limit := WORLD_HALF - 4.0
	var attempts := 0
	while transforms.size() < count and attempts < count * 20:
		attempts += 1
		var x := rng.range_f32(-limit, limit)
		var z := rng.range_f32(-limit, limit)
		var h := terrain_height(x, z)
		if h <= WATER_LEVEL:
			continue
		var basis := Basis(Vector3.UP, rng.range_f32(0.0, TAU)).scaled(Vector3.ONE * rng.range_f32(0.7, 1.3))
		transforms.append(Transform3D(basis, Vector3(x, h, z)))
	_add_multimesh(parent, node_name, mesh, transforms)


## A small three-sided tuft: the grass/flower billboard stand-in.
static func _tuft_mesh(color: Color) -> PrimitiveMesh:
	var mesh := Models.cone_mesh(3, 0.07, 0.3)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	mesh.material = material
	return mesh


## Cloud billboards on a high ring around the world.
static func _add_clouds(parent: Node3D, rng: GameRng) -> void:
	var transforms: Array[Transform3D] = []
	for i in CLOUD_COUNT:
		var angle := TAU * float(i) / CLOUD_COUNT + rng.range_f32(-0.08, 0.08)
		var radius := rng.range_f32(28.0, 62.0)
		var size := rng.range_f32(2.0, 4.5)
		var basis := Basis(Vector3.UP, rng.range_f32(0.0, TAU)).scaled(
			Vector3(size, size * 0.35, size * 0.7))
		transforms.append(Transform3D(
			basis, Vector3(sin(angle) * radius, rng.range_f32(16.0, 26.0), cos(angle) * radius)))
	var mesh := Models.sphere_mesh(6, 4, 1.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.95, 0.95, 1.0, 0.85)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = material
	_add_multimesh(parent, "Clouds", mesh, transforms)


## Packs `transforms` into one MultiMeshInstance3D named `node_name`.
static func _add_multimesh(parent: Node3D, node_name: String, mesh: PrimitiveMesh,
		transforms: Array[Transform3D]) -> void:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Tests in headless Godot read positions back via metadata (dummy renderer
	# does not round-trip MultiMesh instance transforms reliably).
	var origins: Array[Vector3] = []
	for t in transforms:
		origins.append(t.origin)
	instance.set_meta("origins", origins)
	parent.add_child(instance)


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


## Builds a resource prop through the Models factory, which loads a GLB when
## one exists and otherwise builds the same primitive prop as before. The RNG
## is passed through in the same order as the Rust original.
static func _make_resource_prop(kind: int, gen: GameRng) -> Node3D:
	match kind:
		ResourceKind.TREE:
			return Models.tree(gen)
		ResourceKind.ROCK:
			return Models.rock(gen)
		_:
			return Models.bush(gen)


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
## when `kind` is not placeable. The visual comes from the Models factory
## (GLB when present, primitive fallback otherwise); a campfire also adds
## its point light.
static func spawn_building(kind: int, pos: Vector3, yaw: float, parent: Node3D) -> Node3D:
	if not Inventory.is_placeable(kind):
		return null
	var root: Node3D = null
	match kind:
		Inventory.ItemId.CAMPFIRE:
			root = Models.campfire()
		Inventory.ItemId.WORKBENCH:
			root = Models.workbench()
		Inventory.ItemId.WALL:
			root = Models.wall()
		Inventory.ItemId.FLOOR:
			root = Models.floor()
		Inventory.ItemId.BEDROLL:
			root = Models.bedroll()
	if root == null:
		return null
	root.position = pos
	root.rotation.y = yaw
	parent.add_child(root)
	if kind == Inventory.ItemId.CAMPFIRE:
		_add_campfire_light(pos, parent)
	return root


## Warm point light of a campfire, 1 m above the flames.
static func _add_campfire_light(pos: Vector3, parent: Node3D) -> void:
	var light := OmniLight3D.new()
	light.name = "CampfireLight"
	light.position = pos + Vector3(0.0, 1.0, 0.0)
	light.omni_range = 9.0
	light.light_color = Color(1.0, 0.66, 0.32)
	parent.add_child(light)
