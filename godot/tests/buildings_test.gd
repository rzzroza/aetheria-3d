extends TestCase
## Building tests: rotation snapping, placement ahead of the player and the
## primitive shapes of every placeable, mirroring the building section of
## src/world.rs.


func test_snap_rotation_to_quarter_turns() -> void:
	check_almost(World.snap_rotation(0.1), 0.0, 1e-6, "small yaw snaps to 0")
	check_almost(World.snap_rotation(PI / 4.0 * 0.9), 0.0, 1e-6, "just below half a quarter snaps down")
	check_almost(World.snap_rotation(PI / 4.0 * 1.1), PI / 2.0, 1e-6, "just above half a quarter snaps up")
	check_almost(World.snap_rotation(PI / 2.0 + 0.1), PI / 2.0, 1e-6, "quarter turn plus a bit")
	check_almost(World.snap_rotation(PI), PI, 1e-6, "half turn")
	check_almost(World.snap_rotation(-0.1), 0.0, 1e-6, "negative small yaw snaps to 0")
	check_almost(World.snap_rotation(TAU - 0.05), TAU, 1e-6, "near a full turn stays there")


func test_placement_three_meters_ahead_on_terrain() -> void:
	var player := Vector3(4.0, 0.0, -6.0)
	# yaw 0 faces +Z.
	var pos := World.placement_position(player, 0.0)
	check_almost(pos.x, 4.0, 1e-4, "yaw 0 keeps x")
	check_almost(pos.z, -3.0, 1e-4, "yaw 0 moves 3 m along +z")
	check_almost(pos.y, World.terrain_height(pos.x, pos.z), 1e-4, "placement sits on the terrain")
	var east := World.placement_position(player, PI / 2.0)
	check_almost(east.x, 7.0, 1e-4, "yaw 90 moves 3 m along +x")
	check_almost(east.z, -6.0, 1e-4, "yaw 90 keeps z")
	check_almost(east.y, World.terrain_height(east.x, east.z), 1e-4, "east placement sits on the terrain")


func test_spawn_wall_returns_mesh_node() -> void:
	var parent := Node3D.new()
	var pos := Vector3(1.0, 2.0, 3.0)
	var node = World.spawn_building(Inventory.ItemId.WALL, pos, PI / 2.0, parent)
	check(node != null, "wall must spawn")
	if node == null:
		parent.free()
		return
	check(node is Node3D, "building node is a Node3D")
	check_eq(node.get_parent(), parent, "building is added to the parent")
	check_eq(node.position, pos, "building sits at the requested position")
	check_almost(node.rotation.y, PI / 2.0, 1e-5, "building keeps the requested yaw")
	var meshes := 0
	for child in node.get_children():
		if child is MeshInstance3D:
			meshes += 1
			check(child.mesh != null, "wall part without a mesh")
	check_eq(meshes, 1, "wall is one box")
	var part: MeshInstance3D = node.get_child(0)
	var box := part.mesh as BoxMesh
	check(box != null, "wall part must be a BoxMesh")
	if box != null:
		check_almost(box.size.x, 2.0, 1e-5, "wall width")
		check_almost(box.size.y, 2.0, 1e-5, "wall height")
		check_almost(box.size.z, 0.26, 1e-5, "wall thickness")
	check_almost(part.position.y, 1.0, 1e-5, "wall stands on the ground")
	parent.free()


func test_non_placeable_items_return_null() -> void:
	var parent := Node3D.new()
	for kind in [Inventory.ItemId.WOOD, Inventory.ItemId.AXE, Inventory.ItemId.LANTERN, Inventory.ItemId.STEW]:
		check(World.spawn_building(kind, Vector3.ZERO, 0.0, parent) == null, "item %d must not spawn a building" % kind)
	check_eq(parent.get_child_count(), 0, "nothing is added for non-placeable items")
	parent.free()


func test_campfire_adds_warm_light() -> void:
	var parent := Node3D.new()
	var pos := Vector3(2.5, 0.5, -1.0)
	var node = World.spawn_building(Inventory.ItemId.CAMPFIRE, pos, 0.0, parent)
	check(node != null, "campfire must spawn")
	var lights := 0
	for child in parent.get_children():
		if child is OmniLight3D:
			lights += 1
			check_almost(child.omni_range, 9.0, 1e-5, "campfire light radius")
			check_eq(child.position, pos + Vector3(0.0, 1.0, 0.0), "campfire light sits 1 m above the fire")
			var c: Color = child.light_color
			check(c.r > c.g and c.g > c.b, "campfire light is warm: %s" % c)
			check(child.light_energy > 0.0, "campfire light must shine")
	check_eq(lights, 1, "campfire adds exactly one light")
	parent.free()


## Every MeshInstance3D below `node`, recursively.
func _meshes(node: Node) -> Array:
	var found := []
	for child in node.get_children():
		if child is MeshInstance3D:
			found.append(child)
		found.append_array(_meshes(child))
	return found


## True when `mesh` came from an imported GLB asset instead of a primitive.
func _is_glb(mesh: Mesh) -> bool:
	return mesh != null and mesh.resource_path.contains(".glb")


## Meaningful checks for an imported GLB building: real mesh data, a material
## on every surface and a non-degenerate bounding box.
func _check_glb_visual(node: Node, label: String) -> void:
	var meshes := _meshes(node)
	check(meshes.size() > 0, "%s GLB has a mesh" % label)
	for part: MeshInstance3D in meshes:
		check(part.mesh != null, "%s mesh instance without a mesh" % label)
		if part.mesh == null:
			continue
		check(part.mesh.get_surface_count() > 0, "%s GLB mesh has surfaces" % label)
		var size := part.mesh.get_aabb().size
		check(size.x > 0.0 and size.y > 0.0 and size.z > 0.0,
			"%s GLB AABB is non-degenerate: %s" % [label, size])
		for s in part.mesh.get_surface_count():
			check(part.mesh.surface_get_material(s) != null,
				"%s GLB surface %d has a material" % [label, s])


func test_shapes_match_rust_surfaces() -> void:
	# Surface counts of building_surfaces in src/world.rs. They pin the
	# primitive fallback; a GLB building is validated by its own mesh data.
	var expected := {
		Inventory.ItemId.CAMPFIRE: 11,
		Inventory.ItemId.WORKBENCH: 5,
		Inventory.ItemId.WALL: 1,
		Inventory.ItemId.FLOOR: 1,
		Inventory.ItemId.BEDROLL: 2,
	}
	for kind in expected:
		var parent := Node3D.new()
		var node = World.spawn_building(kind, Vector3.ZERO, 0.0, parent)
		check(node != null, "building %d must spawn" % kind)
		if node == null:
			parent.free()
			continue
		var direct := []
		var glb := false
		for child in node.get_children():
			if child is MeshInstance3D:
				direct.append(child)
				glb = glb or _is_glb(child.mesh)
		if glb:
			_check_glb_visual(node, "building %d" % kind)
		else:
			for child: MeshInstance3D in direct:
				check_eq(child.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "building shadows must be off")
			check_eq(direct.size(), expected[kind], "mesh part count for building %d" % kind)
		parent.free()


func test_building_holds_its_fields() -> void:
	var node := Node3D.new()
	var b: World.Building = World.Building.new(Inventory.ItemId.WALL, node, Vector3(1.0, 2.0, 3.0), 1.5)
	check_eq(b.kind, Inventory.ItemId.WALL, "building kind")
	check_eq(b.node, node, "building node")
	check_eq(b.position, Vector3(1.0, 2.0, 3.0), "building position")
	check_almost(b.yaw, 1.5, 1e-6, "building yaw")
	node.free()
