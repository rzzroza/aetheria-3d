extends TestCase
## World resource tests: prop collision, respawn timers, loot ranges and
## the 160/70/90 spawn layout, mirroring the resource section of
## src/world.rs.


func _make(kind: int, pos: Vector3, depleted: bool = false) -> World.ResourceNode:
	var r: World.ResourceNode = World.ResourceNode.new(kind, null, pos)
	r.depleted = depleted
	return r


func _loot_count(loot: Array, item: int) -> int:
	var total := 0
	for entry in loot:
		if entry[0] == item:
			total += int(entry[1])
	return total


func test_resource_stats_match_rust() -> void:
	check_almost(World.resource_radius(World.ResourceKind.TREE), 0.45, 1e-6, "tree radius")
	check_almost(World.resource_radius(World.ResourceKind.ROCK), 0.85, 1e-6, "rock radius")
	check_almost(World.resource_radius(World.ResourceKind.BUSH), 0.25, 1e-6, "bush radius")
	check_almost(World.resource_respawn_secs(World.ResourceKind.TREE), 120.0, 1e-6, "tree respawn")
	check_almost(World.resource_respawn_secs(World.ResourceKind.ROCK), 180.0, 1e-6, "rock respawn")
	check_almost(World.resource_respawn_secs(World.ResourceKind.BUSH), 45.0, 1e-6, "bush respawn")
	check_almost(World.resource_gather_speed(World.ResourceKind.TREE), 0.5, 1e-6, "tree gather")
	check_almost(World.resource_gather_speed(World.ResourceKind.ROCK), 0.15, 1e-6, "rock gather")
	check_almost(World.resource_gather_speed(World.ResourceKind.BUSH), 0.8, 1e-6, "bush gather")
	check_eq(World.resource_prompt(World.ResourceKind.TREE), "Tahan E · Tebang pohon", "tree prompt")
	check_eq(World.resource_prompt(World.ResourceKind.ROCK), "Tahan E · Tambang batu", "rock prompt")
	check_eq(World.resource_prompt(World.ResourceKind.BUSH), "Tahan E · Petik beri", "bush prompt")


func test_collision_pushes_player_out_of_a_tree() -> void:
	var resource := _make(World.ResourceKind.TREE, Vector3.ZERO)
	var pos := World.collide_player(Vector3(0.1, 0.0, 0.0), [resource])
	var dist := sqrt(pos.x * pos.x + pos.z * pos.z)
	check(dist >= World.resource_radius(World.ResourceKind.TREE) + 0.35 - 1e-3, "player still inside the tree: dist=%f" % dist)
	check(pos.x > 0.0, "player must be pushed away from the tree along +x, got %s" % pos)
	check_almost(pos.y, 0.0, 1e-6, "collision must not change y")


func test_collision_ignores_far_and_depleted_nodes() -> void:
	var rock := _make(World.ResourceKind.ROCK, Vector3.ZERO)
	rock.depleted = true
	var inside := Vector3(0.1, 0.0, 0.0)
	check_eq(World.collide_player(inside, [rock]), inside, "depleted node must not collide")
	rock.depleted = false
	var far := Vector3(30.0, 0.0, 0.0)
	check_eq(World.collide_player(far, [rock]), far, "far node must not collide")
	var pushed := World.collide_player(inside, [rock])
	check(pushed.distance_to(inside) > 0.0, "near rock must push the player")


func test_respawn_hides_then_reshows() -> void:
	var parent := Node3D.new()
	var prop := Node3D.new()
	parent.add_child(prop)
	var resource := World.ResourceNode.new(World.ResourceKind.BUSH, prop, Vector3.ZERO)
	resource.depleted = true
	resource.respawn = World.resource_respawn_secs(World.ResourceKind.BUSH)
	World.update_resources([resource], 20.0)
	check_eq(prop.visible, false, "depleted prop must be hidden")
	check_eq(resource.depleted, true, "still depleted before the timer ends")
	check_almost(resource.respawn, 25.0, 1e-4, "respawn timer counts down")
	World.update_resources([resource], 25.0)
	check_eq(resource.depleted, false, "resource respawned when the timer ran out")
	check_eq(prop.visible, true, "respawned prop must be visible again")
	parent.free()


func test_loot_ranges() -> void:
	var rng := GameRng.new_seeded(1234)
	var fiber_hits := 0
	for i in 2000:
		var tree := World.resource_loot(World.ResourceKind.TREE, rng)
		var wood := _loot_count(tree, Inventory.ItemId.WOOD)
		check(wood >= 2 and wood <= 4, "tree wood out of range: %d" % wood)
		for entry in tree:
			check(entry[0] == Inventory.ItemId.WOOD or entry[0] == Inventory.ItemId.FIBER, "unexpected tree item %s" % entry[0])
			if entry[0] == Inventory.ItemId.FIBER:
				fiber_hits += 1
				check_eq(int(entry[1]), 1, "tree fiber amount")
		var rock := World.resource_loot(World.ResourceKind.ROCK, rng)
		check_eq(rock.size(), 1, "rock loot size")
		check_eq(rock[0][0], Inventory.ItemId.STONE, "rock loot item")
		check(rock[0][1] >= 2 and rock[0][1] <= 3, "rock stone out of range: %d" % rock[0][1])
		var bush := World.resource_loot(World.ResourceKind.BUSH, rng)
		check_eq(bush.size(), 2, "bush loot size")
		check_eq(bush[0][0], Inventory.ItemId.BERRY, "bush loot item")
		check(bush[0][1] >= 1 and bush[0][1] <= 2, "bush berry out of range: %d" % bush[0][1])
		check_eq(bush[1][0], Inventory.ItemId.FIBER, "bush fiber item")
		check_eq(bush[1][1], 1, "bush fiber amount")
	# 40% of trees drop one extra fiber.
	var rate := float(fiber_hits) / 2000.0
	check(rate > 0.35 and rate < 0.45, "tree fiber rate not near 40%%: %f" % rate)


func test_loot_deterministic_per_seed() -> void:
	var a := GameRng.new_seeded(77)
	var b := GameRng.new_seeded(77)
	for i in 50:
		for kind in [World.ResourceKind.TREE, World.ResourceKind.ROCK, World.ResourceKind.BUSH]:
			check_eq(World.resource_loot(kind, a), World.resource_loot(kind, b), "loot diverged at step %d" % i)


func test_spawn_counts_and_layout() -> void:
	var parent := Node3D.new()
	var resources := World.spawn_resources(parent, GameRng.new_seeded(42))
	check_eq(resources.size(), 320, "total resource count")
	var counts := {World.ResourceKind.TREE: 0, World.ResourceKind.ROCK: 0, World.ResourceKind.BUSH: 0}
	var min_origin := {World.ResourceKind.TREE: 8.0, World.ResourceKind.ROCK: 6.0, World.ResourceKind.BUSH: 5.0}
	var spacing := {World.ResourceKind.TREE: 4.2, World.ResourceKind.ROCK: 5.0, World.ResourceKind.BUSH: 3.6}
	var limit := World.WORLD_HALF - 6.0
	for i in resources.size():
		var r = resources[i]
		counts[r.kind] += 1
		var p: Vector3 = r.position
		check(absf(p.x) <= limit and absf(p.z) <= limit, "resource outside the world: %s" % p)
		check_almost(p.y, World.terrain_height(p.x, p.z), 1e-5, "resource off the height field")
		check(sqrt(p.x * p.x + p.z * p.z) >= min_origin[r.kind] - 1e-3, "resource too close to spawn: %s" % p)
		check_eq(r.depleted, false, "spawned resource starts depleted")
		check_eq(r.node.get_parent(), parent, "prop node not added to the parent")
		check_eq(r.node.position, p, "prop node not at the resource position")
		for j in i:
			var other = resources[j]
			var d := Vector2(p.x - other.position.x, p.z - other.position.z).length()
			check(d >= spacing[r.kind] - 1e-3, "resources %d and %d too close: %f < %f" % [j, i, d, spacing[r.kind]])
	check_eq(counts[World.ResourceKind.TREE], 160, "tree count")
	check_eq(counts[World.ResourceKind.ROCK], 70, "rock count")
	check_eq(counts[World.ResourceKind.BUSH], 90, "bush count")
	parent.free()


func test_spawn_deterministic_per_seed() -> void:
	var a_parent := Node3D.new()
	var b_parent := Node3D.new()
	var a := World.spawn_resources(a_parent, GameRng.new_seeded(99))
	var b := World.spawn_resources(b_parent, GameRng.new_seeded(99))
	check_eq(a.size(), b.size(), "same seed must spawn the same count")
	for i in mini(a.size(), b.size()):
		check_eq(a[i].kind, b[i].kind, "kind differs at %d" % i)
		check_eq(a[i].position, b[i].position, "position differs at %d" % i)
	a_parent.free()
	b_parent.free()


## Every MeshInstance3D below `node`, recursively.
func _meshes(node: Node) -> Array:
	var found := []
	for child in node.get_children():
		if child is MeshInstance3D:
			found.append(child)
		found.append_array(_meshes(child))
	return found


## True when any mesh below `node` came from an imported GLB asset.
func _uses_glb(node: Node) -> bool:
	for part: MeshInstance3D in _meshes(node):
		if part.mesh != null and part.mesh.resource_path.contains(".glb"):
			return true
	return false


func test_prop_visuals_from_primitives() -> void:
	var parent := Node3D.new()
	var resources := World.spawn_resources(parent, GameRng.new_seeded(7))
	var parts := {World.ResourceKind.TREE: 3, World.ResourceKind.ROCK: 2, World.ResourceKind.BUSH: 4}
	var seen := {}
	for r in resources:
		if seen.has(r.kind):
			continue
		seen[r.kind] = true
		if _uses_glb(r.node):
			# A GLB drop-in is validated by its own mesh data, not by the
			# primitive layout it replaces.
			var glb_meshes := _meshes(r.node)
			check(glb_meshes.size() > 0, "GLB resource kind %d has a mesh" % r.kind)
			for part: MeshInstance3D in glb_meshes:
				check(part.mesh != null, "GLB mesh instance without a mesh")
				if part.mesh == null:
					continue
				check(part.mesh.get_surface_count() > 0, "GLB resource kind %d has surfaces" % r.kind)
				var size := part.mesh.get_aabb().size
				check(size.x > 0.0 and size.y > 0.0 and size.z > 0.0,
					"GLB resource kind %d AABB is non-degenerate: %s" % [r.kind, size])
				for s in part.mesh.get_surface_count():
					check(part.mesh.surface_get_material(s) != null,
						"GLB resource kind %d surface %d has a material" % [r.kind, s])
			continue
		var meshes := 0
		for child in r.node.get_children():
			if child is MeshInstance3D:
				meshes += 1
				check_eq(child.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "resource shadows must be off")
				check(child.mesh != null, "mesh instance without a mesh")
				if child.mesh != null:
					var mat := child.mesh.surface_get_material(0) as StandardMaterial3D
					check(mat != null, "resource part without a StandardMaterial3D")
		check_eq(meshes, parts[r.kind], "mesh part count for kind %d" % r.kind)
	check_eq(seen.size(), 3, "all resource kinds spawned")
	parent.free()


func test_prop_materials_use_hd_textures() -> void:
	var parent := Node3D.new()
	var resources := World.spawn_resources(parent, GameRng.new_seeded(7))
	var expected := {
		World.ResourceKind.TREE: Textures.bark(),
		World.ResourceKind.ROCK: Textures.rock(),
		World.ResourceKind.BUSH: Textures.leaves(),
	}
	var seen := {}
	for r in resources:
		if seen.has(r.kind):
			continue
		seen[r.kind] = true
		if _uses_glb(r.node):
			# The imported GLB carries its own baked PBR texture per surface.
			var textured := 0
			for part: MeshInstance3D in _meshes(r.node):
				if part.mesh == null:
					check(false, "GLB mesh instance without a mesh")
					continue
				for s in part.mesh.get_surface_count():
					var glb_mat := part.mesh.surface_get_material(s) as StandardMaterial3D
					check(glb_mat != null, "GLB surface without a StandardMaterial3D")
					if glb_mat != null and glb_mat.albedo_texture != null:
						textured += 1
			check(textured > 0, "GLB kind %d keeps HD textures" % r.kind)
			continue
		var body := r.node.get_child(0) as MeshInstance3D
		check(body != null, "primitive body for kind %d missing" % r.kind)
		if body == null or body.mesh == null:
			continue
		var mat := body.mesh.surface_get_material(0) as StandardMaterial3D
		check(expected[r.kind] != null, "HD texture for kind %d missing" % r.kind)
		check(mat != null, "body material for kind %d missing" % r.kind)
		if mat != null:
			check_eq(mat.albedo_texture, expected[r.kind], "body texture for kind %d" % r.kind)
			check(mat.roughness >= 0.8, "body roughness for kind %d" % r.kind)
		if r.kind == World.ResourceKind.TREE:
			var canopy := r.node.get_child(1) as MeshInstance3D
			check(canopy != null, "tree canopy exists")
			if canopy != null and canopy.mesh != null:
				var canopy_mat := canopy.mesh.surface_get_material(0) as StandardMaterial3D
				check(canopy_mat != null, "tree canopy material")
				if canopy_mat != null:
					check_eq(canopy_mat.albedo_texture, Textures.leaves(), "tree canopy texture")
	check_eq(seen.size(), 3, "all resource kinds spawned")
	parent.free()
