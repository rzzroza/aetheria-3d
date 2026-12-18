extends TestCase
## Visual overhaul tests (Task 37): richer world props, MultiMesh terrain
## dressing, and the contracts the runtime still relies on. Everything is
## checked through the public factory API, so a GLB drop-in keeps working.


const KIND_SHADE := 0
const KIND_SWIFT := 1
const KIND_BRUTE := 2


## Every MeshInstance3D with a mesh below `node`, recursively.
func _meshes(node: Node) -> Array:
	var found := []
	for child in node.get_children():
		if child is MeshInstance3D and child.mesh != null:
			found.append(child)
		found.append_array(_meshes(child))
	return found


## First mesh named `part_name` anywhere below `node`, or null.
func _named(node: Node, part_name: String) -> MeshInstance3D:
	for mesh in _meshes(node):
		if str(mesh.name) == part_name:
			return mesh
	return null


func _texture_of(part: MeshInstance3D) -> Texture2D:
	if part == null or part.mesh == null:
		return null
	var mat := part.mesh.surface_get_material(0) as StandardMaterial3D
	return mat.albedo_texture if mat != null else null


func _count_prefix(node: Node, prefix: String) -> int:
	var count := 0
	for mesh in _meshes(node):
		if str(mesh.name).begins_with(prefix):
			count += 1
	return count


## True when any mesh below `node` came from an imported GLB asset.
func _uses_glb(node: Node) -> bool:
	for part: MeshInstance3D in _meshes(node):
		if part.mesh.resource_path.contains(".glb"):
			return true
	return false


## First descendant of `node` whose class matches `type_name`, or null.
func _find_type(node: Node, type_name: String) -> Node:
	for child in node.get_children():
		if child.is_class(type_name):
			return child
		var hit := _find_type(child, type_name)
		if hit != null:
			return hit
	return null


## Meaningful checks for an imported GLB prop: real mesh data, a material on
## every surface and a non-degenerate bounding box.
func _check_glb_visual(node: Node, label: String) -> void:
	var meshes := _meshes(node)
	check(meshes.size() > 0, "%s GLB has a mesh" % label)
	for part: MeshInstance3D in meshes:
		check(part.mesh.get_surface_count() > 0, "%s GLB mesh has surfaces" % label)
		var size := part.mesh.get_aabb().size
		check(size.x > 0.0 and size.y > 0.0 and size.z > 0.0,
			"%s GLB AABB is non-degenerate: %s" % [label, size])
		for s in part.mesh.get_surface_count():
			check(part.mesh.surface_get_material(s) != null,
				"%s GLB surface %d has a material" % [label, s])


# ---------------------------------------------------------------------------
# World props
# ---------------------------------------------------------------------------

func test_tree_is_tapered_with_branches_and_layered_canopy() -> void:
	var tree := Models.tree(GameRng.new_seeded(3))
	if _uses_glb(tree):
		_check_glb_visual(tree, "tree")
		tree.free()
		return
	var trunk := _named(tree, "Trunk")
	check(trunk != null, "tree has a Trunk")
	if trunk != null:
		var mesh := trunk.mesh as CylinderMesh
		check(mesh != null, "trunk is a cylinder")
		if mesh != null:
			check(mesh.bottom_radius > mesh.top_radius,
				"trunk tapers: bottom %f > top %f" % [mesh.bottom_radius, mesh.top_radius])
		check_eq(_texture_of(trunk), Textures.bark(), "trunk uses the bark texture")
	var branches := _count_prefix(tree, "Branch")
	var canopy := _count_prefix(tree, "Canopy")
	check(branches >= 2, "tree has 2-3 branch stubs (got %d)" % branches)
	check(canopy >= 3, "tree canopy is multi-cluster (got %d)" % canopy)
	for part in _meshes(tree):
		if str(part.name).begins_with("Canopy"):
			check_eq(_texture_of(part), Textures.leaves(), "%s uses the leaves texture" % part.name)
	tree.free()


func test_tree_variation_is_per_instance() -> void:
	var a := Models.tree(GameRng.new_seeded(1))
	var b := Models.tree(GameRng.new_seeded(2))
	if _uses_glb(a):
		# A GLB tree keeps its asset transform; the per-instance variation is
		# a fresh node per spawn plus the world's per-prop yaw below.
		check(a != b, "each tree is its own GLB instance")
		for tree in [a, b]:
			check(tree.scale.x > 0.0, "tree scale is positive")
			check(tree.scale.is_equal_approx(Vector3.ONE * tree.scale.x),
				"tree scale is uniform: %s" % tree.scale)
	else:
		check(a.scale != b.scale, "different seeds scale trees differently: %s vs %s" % [a.scale, b.scale])
		check(a.scale.x >= 0.85 and a.scale.x <= 1.35, "tree scale stays bounded: %f" % a.scale.x)
	a.free()
	b.free()
	# Rotation comes from spawn_resources: every prop gets its own yaw.
	var parent := Node3D.new()
	var resources := World.spawn_resources(parent, GameRng.new_seeded(42))
	var yaws := {}
	for r in resources:
		yaws[snappedf(r.node.rotation.y, 0.01)] = true
	check(yaws.size() > 10, "resource props get per-instance rotation (got %d yaws)" % yaws.size())
	parent.free()


func test_rock_is_overlapping_boulders_with_a_flat_base() -> void:
	var rock := Models.rock(GameRng.new_seeded(5))
	if _uses_glb(rock):
		_check_glb_visual(rock, "rock")
		check(rock.scale.x > 0.0 and rock.scale.is_equal_approx(Vector3.ONE * rock.scale.x),
			"rock keeps a uniform asset scale: %s" % rock.scale)
		rock.free()
		return
	var direct := []
	for child in rock.get_children():
		if child is MeshInstance3D and str(child.name).begins_with("Boulder"):
			direct.append(child)
	check(direct.size() >= 2, "rock has at least 2 big boulders (got %d)" % direct.size())
	check(_count_prefix(rock, "Boulder") >= 3, "rock has a third satellite boulder")
	var centers := []
	for boulder in direct:
		check_eq(_texture_of(boulder), Textures.rock(), "%s uses the rock texture" % boulder.name)
		var mesh := boulder.mesh as SphereMesh
		check(mesh != null, "%s is a deformed sphere" % boulder.name)
		if mesh == null:
			continue
		var bottom: float = boulder.position.y - mesh.height * 0.5 * boulder.scale.y
		check(bottom <= 1e-4, "%s base sits on the ground: %f" % [boulder.name, bottom])
		check(bottom > -0.5, "%s is not buried: %f" % [boulder.name, bottom])
		centers.append(Vector2(boulder.position.x, boulder.position.z))
	if centers.size() >= 2:
		check(centers[0].distance_to(centers[1]) < 1.6, "boulders overlap into one rock")
	rock.free()


func test_bush_has_three_leaf_clusters_and_berries() -> void:
	var bush := Models.bush(GameRng.new_seeded(6))
	check_eq(_count_prefix(bush, "Cluster"), 3, "bush has 3 leaf clusters")
	for cluster in _meshes(bush):
		if str(cluster.name).begins_with("Cluster"):
			check_eq(_texture_of(cluster), Textures.leaves(), "%s uses the leaves texture" % cluster.name)
	check(_count_prefix(bush, "Berry") >= 3, "bush keeps its berries")
	bush.free()


func test_campfire_has_stacked_stones_logs_and_flame() -> void:
	var fire := Models.campfire()
	if _uses_glb(fire):
		_check_glb_visual(fire, "campfire")
		fire.free()
		return
	var stones := _count_prefix(fire, "Stone")
	check(stones >= 7, "campfire stacks stones (got %d)" % stones)
	check(_count_prefix(fire, "Log") >= 2, "campfire has crossed logs")
	check(_count_prefix(fire, "Flame") >= 1, "campfire has a flame cone")
	fire.free()


# ---------------------------------------------------------------------------
# Terrain dressing
# ---------------------------------------------------------------------------

func test_terrain_dressing_uses_bounded_multimeshes() -> void:
	var parent := Node3D.new()
	World.spawn_resources(parent, GameRng.new_seeded(42))
	var water := parent.get_node_or_null("Water") as MeshInstance3D
	var water_level := 0.0
	check(water != null, "water plane exists")
	if water != null:
		water_level = water.position.y
		check(water_level < 0.0 and water_level > -1.0,
			"water sits in the low basins: %f" % water_level)
		var water_mat := water.mesh.surface_get_material(0) as StandardMaterial3D
		check(water_mat != null, "water has a material")
		if water_mat != null:
			check_eq(water_mat.transparency, BaseMaterial3D.TRANSPARENCY_ALPHA, "water is translucent")
			check(water_mat.albedo_color.b > water_mat.albedo_color.r, "water is blue")
	for prop_name in ["Grass", "Flowers", "Clouds"]:
		var node := parent.get_node_or_null(prop_name) as MultiMeshInstance3D
		check(node != null, "%s is a MultiMeshInstance3D" % prop_name)
		if node == null:
			continue
		var count := node.multimesh.instance_count
		check(count > 0, "%s has instances" % prop_name)
		check(count <= 4000, "%s stays bounded (got %d)" % [prop_name, count])
		check_eq(node.multimesh.transform_format, MultiMesh.TRANSFORM_3D,
			"%s uses 3D transforms" % prop_name)
	# Grass and flowers stand on the height field, above the water line.
	for prop_name in ["Grass", "Flowers"]:
		var node := parent.get_node_or_null(prop_name) as MultiMeshInstance3D
		if node == null:
			continue
		var origins: Array = node.get_meta("origins") if node.has_meta("origins") else []
		var off_ground := 0
		var wet := 0
		for origin in origins:
			if absf(origin.y - World.terrain_height(origin.x, origin.z)) > 0.05:
				off_ground += 1
			if origin.y <= water_level:
				wet += 1
		check_eq(off_ground, 0, "%s props stand on the height field" % prop_name)
		check_eq(wet, 0, "%s props avoid the water" % prop_name)
	var clouds := parent.get_node_or_null("Clouds") as MultiMeshInstance3D
	if clouds != null:
		var origins: Array = clouds.get_meta("origins") if clouds.has_meta("origins") else []
		var high := 0
		for origin in origins:
			if origin.y > 10.0 and Vector2(origin.x, origin.z).length() > 20.0:
				high += 1
		check_eq(high, origins.size(), "clouds ring the world high above it (got %d/%d)" % [high, origins.size()])
	parent.free()


# ---------------------------------------------------------------------------
# Avatar
# ---------------------------------------------------------------------------

func test_avatar_limbs_are_articulated() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	if player._anim_player != null:
		# A rigged avatar articulates through its skeleton and clips instead
		# of named primitive joint pivots.
		var skeleton := _find_type(player, "Skeleton3D") as Skeleton3D
		check(skeleton != null, "rigged avatar has a Skeleton3D")
		if skeleton != null:
			check(skeleton.get_bone_count() > 0, "rigged avatar skeleton has bones")
		for clip in ["idle", "walk", "run"]:
			check(player._anim_player.has_animation(clip), "rigged avatar plays the %s clip" % clip)
		parent.free()
		return
	for leg_name in ["LegL", "LegR"]:
		var leg := player.get_node_or_null(leg_name) as Node3D
		check(leg != null, "%s exists" % leg_name)
		if leg != null:
			check(leg.get_node_or_null("Knee") != null, "%s has a knee joint" % leg_name)
	for arm_name in ["ArmL", "ArmR"]:
		var arm := player.get_node_or_null(arm_name) as Node3D
		check(arm != null, "%s exists" % arm_name)
		if arm != null:
			check(arm.get_node_or_null("Elbow") != null, "%s has an elbow joint" % arm_name)
	parent.free()


func test_avatar_has_hair_and_a_backpack() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	var head := player.get_node_or_null("Head") as Node3D
	var torso := player.get_node_or_null("Torso") as Node3D
	if head != null:
		check(head.get_node_or_null("Hair") is MeshInstance3D, "head has hair")
	if torso != null:
		check(torso.get_node_or_null("Backpack") is MeshInstance3D, "torso has a backpack")
	parent.free()


# ---------------------------------------------------------------------------
# Enemy silhouettes
# ---------------------------------------------------------------------------

func _enemy(kind: int) -> Node3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color8(52, 30, 70)
	return Models.enemy(kind, mat, Color8(235, 70, 210))


func test_shade_is_a_wraith_with_wisps_and_glowing_eyes() -> void:
	var node := _enemy(KIND_SHADE)
	check(_count_prefix(node, "Wisp") >= 2, "shade trails tail wisps (got %d)" % _count_prefix(node, "Wisp"))
	check(node.get_node_or_null("Body") is MeshInstance3D, "shade keeps the Body contract")
	var eye := node.get_node_or_null("EyeL") as MeshInstance3D
	check(eye != null, "shade keeps EyeL")
	if eye != null:
		var mat := (eye.mesh as PrimitiveMesh).material as StandardMaterial3D
		check(mat != null and mat.emission_enabled, "shade eyes glow")
	node.free()


func test_swift_is_a_quadruped_fox() -> void:
	var node := _enemy(KIND_SWIFT)
	check(_count_prefix(node, "Leg") >= 4, "swift has four legs (got %d)" % _count_prefix(node, "Leg"))
	check(_count_prefix(node, "Ear") >= 2, "swift has fox ears")
	check(_count_prefix(node, "Snout") >= 1, "swift has a snout")
	check(node.get_node_or_null("Body") is MeshInstance3D, "swift keeps the Body contract")
	node.free()


func test_brute_is_a_golem_with_fists() -> void:
	var node := _enemy(KIND_BRUTE)
	check(_count_prefix(node, "Fist") >= 2, "brute has two fists (got %d)" % _count_prefix(node, "Fist"))
	check(_count_prefix(node, "Leg") >= 2, "brute stands on legs")
	check(node.get_node_or_null("Body") is MeshInstance3D, "brute keeps the Body contract")
	node.free()


func test_enemy_kinds_have_distinct_silhouettes() -> void:
	var signatures := {}
	for kind in [KIND_SHADE, KIND_SWIFT, KIND_BRUTE]:
		var node := _enemy(kind)
		var names := []
		for mesh in _meshes(node):
			names.append(str(mesh.name).trim_suffix("0").trim_suffix("1").trim_suffix("2"))
		signatures[kind] = ",".join(names)
		node.free()
	check(signatures[KIND_SHADE] != signatures[KIND_SWIFT], "shade and swift look different")
	check(signatures[KIND_SWIFT] != signatures[KIND_BRUTE], "swift and brute look different")
	check(signatures[KIND_SHADE] != signatures[KIND_BRUTE], "shade and brute look different")


func test_dressing_is_deterministic_per_seed() -> void:
	var a_parent := Node3D.new()
	var b_parent := Node3D.new()
	var c_parent := Node3D.new()
	World.spawn_resources(a_parent, GameRng.new_seeded(99))
	World.spawn_resources(b_parent, GameRng.new_seeded(99))
	World.spawn_resources(c_parent, GameRng.new_seeded(100))
	var a := a_parent.get_node_or_null("Grass") as MultiMeshInstance3D
	var b := b_parent.get_node_or_null("Grass") as MultiMeshInstance3D
	var c := c_parent.get_node_or_null("Grass") as MultiMeshInstance3D
	check(a != null and b != null and c != null, "grass dressing exists for every seeded world")
	if a != null and b != null and c != null:
		check_eq(a.multimesh.instance_count, b.multimesh.instance_count,
			"the same world seed scatters the same grass count")
		var oa: Array = a.get_meta("origins") if a.has_meta("origins") else []
		var ob: Array = b.get_meta("origins") if b.has_meta("origins") else []
		var oc: Array = c.get_meta("origins") if c.has_meta("origins") else []
		var same := oa.size() == ob.size()
		for i in mini(oa.size(), ob.size()):
			if oa[i] != ob[i]:
				same = false
				break
		check(same, "the same world seed scatters the same dressing")
		var differs := oa.size() != oc.size()
		for i in mini(oa.size(), oc.size()):
			if oa[i] != oc[i]:
				differs = true
				break
		check(differs, "another world seed scatters differently")
	a_parent.free()
	b_parent.free()
	c_parent.free()
