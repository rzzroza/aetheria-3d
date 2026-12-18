extends TestCase
## RNG and terrain height field tests, mirroring the Rust unit tests in
## src/world.rs (height field) and its resource RNG tests.


func test_rng_range_within_bounds() -> void:
	var rng := GameRng.new_seeded(42)
	for i in 1000:
		var v := rng.range_i(2, 4)
		check(v >= 2 and v <= 4, "range_i out of bounds: %d" % v)
		var f := rng.range_f32(-1.0, 1.0)
		check(f >= -1.0 and f <= 1.0, "range_f32 out of bounds: %f" % f)
		var u := rng.unit()
		check(u >= 0.0 and u <= 1.0, "unit out of bounds: %f" % u)


func test_rng_deterministic_per_seed() -> void:
	var a := GameRng.new_seeded(7)
	var b := GameRng.new_seeded(7)
	for i in 10:
		check_eq(a.next_u32(), b.next_u32(), "next_u32 differs at step %d" % i)


func test_height_deterministic() -> void:
	check_eq(
		World.terrain_height(12.3, -7.8),
		World.terrain_height(12.3, -7.8),
		"terrain_height is not deterministic"
	)


func test_height_finite_everywhere() -> void:
	var points := [
		Vector2(0.0, 0.0),
		Vector2(World.WORLD_HALF, World.WORLD_HALF),
		Vector2(-World.WORLD_HALF, -World.WORLD_HALF),
		Vector2(World.WORLD_HALF, -World.WORLD_HALF),
		Vector2(1e6, -1e6),
		Vector2(-1e30, 1e30),
		Vector2(3.4e38, -3.4e38),
		Vector2(INF, 0.0),
		Vector2(NAN, NAN),
	]
	for p in points:
		var h := World.terrain_height(p.x, p.y)
		check(is_finite(h), "height at (%s, %s) is not finite: %s" % [p.x, p.y, h])


func test_spawn_area_flat() -> void:
	check_almost(World.terrain_height(0.0, 0.0), 0.0, 0.01, "spawn is not flat")
	check_almost(World.terrain_height(2.0, -2.0), 0.0, 0.2, "near spawn is not flat")


func test_height_continuous() -> void:
	# No cliffs: neighbors 0.1 m apart differ by a small amount, walking
	# diagonally so both axes stay continuous.
	var x := -40.0
	var z := -40.0
	var prev := World.terrain_height(x, z)
	while x < 40.0:
		x += 0.1
		z += 0.037
		var h := World.terrain_height(x, z)
		if absf(h - prev) >= 0.5:
			check(false, "jump at (%f, %f): %f -> %f" % [x, z, prev, h])
			return
		prev = h


func test_height_varies() -> void:
	# Guards against a trivially flat implementation.
	var min_h := INF
	var max_h := -INF
	var x := -60.0
	while x <= 60.0:
		var z := -60.0
		while z <= 60.0:
			var h := World.terrain_height(x, z)
			min_h = minf(min_h, h)
			max_h = maxf(max_h, h)
			z += 3.0
		x += 3.0
	check(max_h - min_h > 1.0, "terrain is too flat: min=%f max=%f" % [min_h, max_h])


func test_normal_unit_upward() -> void:
	for p in [Vector2(5.0, 5.0), Vector2(0.0, 0.0), Vector2(-30.0, 20.0)]:
		var n := World.terrain_normal(p.x, p.y)
		check_almost(n.length(), 1.0, 1e-4, "normal not unit at %s: %f" % [p, n.length()])
		check(n.y > 0.0, "normal not upward at %s: %s" % [p, n])


func test_terrain_material_enables_normal_map() -> void:
	var root := Node3D.new()
	var terrain := World.build_terrain(root)
	var material := terrain.mesh.surface_get_material(0) as StandardMaterial3D
	check(material != null, "terrain has a material")
	if material != null:
		check(material.normal_enabled, "terrain normal mapping is enabled")
		check(material.normal_texture != null, "terrain normal texture is set")
		check_almost(material.normal_scale, 0.15, 1e-4, "terrain normal scale")
	root.free()
