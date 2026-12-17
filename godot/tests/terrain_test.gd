extends TestCase
## Terrain rendering tests: the procedural grass texture, the high-resolution
## segment terrain mesh and its material, mirroring build_terrain() in
## src/world.rs.

const SEGMENTS := World.TERRAIN_SEGMENTS
const ROW := SEGMENTS + 1

var _mesh: ArrayMesh = null
var _material: Material = null


## Builds the terrain once, keeps the mesh and material, then frees the
## scene node so the headless run leaks nothing.
func _built() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var parent := Node3D.new()
	var instance := World.build_terrain(parent)
	check_eq(instance.get_parent(), parent, "terrain was not added to its parent")
	_mesh = instance.mesh as ArrayMesh
	check(_mesh != null, "terrain mesh is not an ArrayMesh")
	if _mesh != null:
		_material = _mesh.surface_get_material(0)
	parent.free()
	return _mesh


func test_texture_is_64x64_opaque_and_varied() -> void:
	var texture := World.make_terrain_texture()
	check_eq(texture.get_width(), 64, "texture width")
	check_eq(texture.get_height(), 64, "texture height")
	var image := texture.get_image()
	check_eq(image.get_format(), Image.FORMAT_RGBA8, "texture format")
	var colors := {}
	var opaque := 0
	var sum := Color(0, 0, 0, 0)
	for y in 64:
		for x in 64:
			var c := image.get_pixel(x, y)
			if c.a == 1.0:
				opaque += 1
			colors[c.to_rgba32()] = true
			sum += c
	check_eq(opaque, 64 * 64, "every texel must be opaque")
	check(colors.size() > 8, "texture has no variation: %d colors" % colors.size())
	var count := float(64 * 64)
	var avg := Color(sum.r / count, sum.g / count, sum.b / count)
	check(avg.g > avg.r and avg.r > avg.b, "average color is not grass green: %s" % avg)


func test_mesh_has_one_triangle_surface_with_full_grid() -> void:
	var mesh := _built()
	if mesh == null:
		return
	check_eq(mesh.get_surface_count(), 1, "surface count")
	check_eq(mesh.surface_get_primitive_type(0), Mesh.PRIMITIVE_TRIANGLES, "primitive")
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	check_eq(verts.size(), ROW * ROW, "vertex count")
	check_eq(normals.size(), ROW * ROW, "normal count")
	check_eq(uvs.size(), ROW * ROW, "uv count")
	check_eq(indices.size(), SEGMENTS * SEGMENTS * 6, "index count")


func test_vertices_are_finite_and_on_the_height_field() -> void:
	var mesh := _built()
	if mesh == null:
		return
	var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	var bad := 0
	for i in verts.size():
		var v := verts[i]
		if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)):
			bad += 1
			continue
		if absf(v.y - World.terrain_height(v.x, v.z)) > 1e-4:
			bad += 1
		min_x = minf(min_x, v.x)
		max_x = maxf(max_x, v.x)
		min_z = minf(min_z, v.z)
		max_z = maxf(max_z, v.z)
	check_eq(bad, 0, "vertices not finite or off the height field")
	check_almost(min_x, -World.WORLD_HALF, 1e-5, "min x")
	check_almost(max_x, World.WORLD_HALF, 1e-5, "max x")
	check_almost(min_z, -World.WORLD_HALF, 1e-5, "min z")
	check_almost(max_z, World.WORLD_HALF, 1e-5, "max z")


func test_uvs_repeat_every_six_meters() -> void:
	var mesh := _built()
	if mesh == null:
		return
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	for i in verts.size():
		var v := verts[i]
		if absf(uvs[i].x - v.x / 6.0) > 1e-5 or absf(uvs[i].y - v.z / 6.0) > 1e-5:
			check(false, "uv %s does not match position %s" % [uvs[i], v])
			return


func test_normals_follow_the_height_field() -> void:
	var mesh := _built()
	if mesh == null:
		return
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in range(0, verts.size(), 64):
		var v := verts[i]
		var expected := World.terrain_normal(v.x, v.z)
		var n := normals[i]
		if n.distance_to(expected) > 1e-3:
			check(false, "normal %s at %s, expected %s" % [n, v, expected])
			return
		if n.y <= 0.0:
			check(false, "normal not upward at %s: %s" % [v, n])
			return


func test_triangles_are_front_facing_from_above() -> void:
	# Godot treats clockwise triangles (as seen by the camera) as front
	# faces, so the right-hand-rule normal of a front face seen from above
	# points down (-Y) - Godot's own PlaneMesh is wound the same way. That is
	# what keeps the terrain visible from above.
	var mesh := _built()
	if mesh == null:
		return
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for t in range(0, indices.size(), 3):
		var ia := indices[t]
		var ib := indices[t + 1]
		var ic := indices[t + 2]
		if ia < 0 or ib < 0 or ic < 0 or ia >= verts.size() or ib >= verts.size() or ic >= verts.size():
			check(false, "index out of range in triangle %d" % (t / 3))
			return
		var a := verts[ia]
		var b := verts[ib]
		var c := verts[ic]
		if (b - a).cross(c - a).y >= 0.0:
			check(false, "triangle %d is back-facing from above: %s %s %s" % [t / 3, a, b, c])
			return


func test_sample_cell_triangles_face_up() -> void:
	# Both triangles of one cell, from their vertex positions: the pair must
	# be front-facing when seen from above (negative right-hand-rule Y under
	# Godot's clockwise convention) while the shading normals point +Y.
	var mesh := _built()
	if mesh == null:
		return
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var cell := Vector2i(37, 53)
	var first := (cell.y * SEGMENTS + cell.x) * 6
	for t in [first, first + 3]:
		var a := verts[indices[t]]
		var b := verts[indices[t + 1]]
		var c := verts[indices[t + 2]]
		var n := (b - a).cross(c - a)
		check(n.y < 0.0, "cell triangle %d is back-facing from above: %s" % [t / 3, n])
		for idx in [indices[t], indices[t + 1], indices[t + 2]]:
			check(normals[idx].y > 0.0, "shading normal not upward at vertex %d" % idx)


func test_material_uses_generated_texture() -> void:
	var mesh := _built()
	if mesh == null:
		return
	var mat := _material as StandardMaterial3D
	check(mat != null, "terrain material is not a StandardMaterial3D")
	if mat == null:
		return
	check(mat.albedo_texture != null, "material has no albedo texture")
	if mat.albedo_texture != null:
		check(mat.albedo_texture.get_width() >= Textures.SIZE, "material texture width")
		check(mat.albedo_texture.get_height() >= Textures.SIZE, "material texture height")
	check_almost(mat.roughness, 1.0, 1e-6, "terrain must stay fully rough")
	check_almost(mat.metallic, 0.0, 1e-6, "terrain is not metal")
	check_eq(mat.texture_filter, BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC,
			"terrain must use anisotropic filtering")
	check_almost(mat.uv1_scale.x, 1.0, 1e-6, "uv1_scale.x must stay 1")
	check_almost(mat.uv1_scale.y, 1.0, 1e-6, "uv1_scale.y must stay 1")
