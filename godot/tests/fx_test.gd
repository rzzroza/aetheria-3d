extends TestCase
## FX tests, mirroring the Rust tests in src/fx.rs: trauma shake,
## overlapping hit-stops (with the corrected semantics) and debris cubes.


# --- Trauma ---------------------------------------------------------------


func test_trauma_clamps_and_decays_to_zero() -> void:
	var t := Fx.Trauma.new()
	t.add(0.6)
	t.add(0.6)
	check_almost(t.value(), 1.0, 1e-6, "trauma clamps at 1.0")
	for i in 100:
		t.update(0.1)
	check_eq(t.value(), 0.0, "trauma decays to zero")
	check_eq(t.offset(), Vector3.ZERO, "offset snaps to zero at rest")


func test_trauma_decays_at_1_4_per_second() -> void:
	var t := Fx.Trauma.new()
	t.add(1.0)
	t.update(0.5)
	check_almost(t.value(), 0.3, 1e-5, "half a second removes 0.7 trauma")


func test_trauma_offset_is_bounded() -> void:
	var t := Fx.Trauma.new()
	t.add(1.0)
	t.update(0.05)
	var o := t.offset()
	check(o.length() < 1.0, "offset magnitude stays bounded: %f" % o.length())
	check(absf(o.x) <= 0.35 + 1e-6, "x stays within the max offset")
	check(absf(o.y) <= 0.35 * 0.6 + 1e-6, "y stays within the max offset")
	check(absf(o.z) <= 0.35 * 0.5 + 1e-6, "z stays within the max offset")


func test_trauma_offset_is_quadratic_in_trauma() -> void:
	var t := Fx.Trauma.new()
	t.add(1.0)
	t.update(0.1)
	var v := 1.0 - 1.4 * 0.1
	var shake := v * v * 0.35
	var o := t.offset()
	check_almost(o.x, sin(0.1 * 37.0) * shake, 1e-5, "shake x")
	check_almost(o.y, sin(0.1 * 47.0) * shake * 0.6, 1e-5, "shake y")
	check_almost(o.z, sin(0.1 * 31.0) * shake * 0.5, 1e-5, "shake z")


# --- HitStop ---------------------------------------------------------------


func test_hit_stop_freezes_for_the_requested_time() -> void:
	var h := Fx.HitStop.new()
	check(not h.is_active(), "hit-stop is inactive at rest")
	check(not h.tick(0.1), "ticking at rest is not frozen")
	h.trigger(0.08)
	check(h.is_active(), "trigger activates the freeze")
	check(h.tick(0.05), "still frozen after 50 ms")
	check(h.tick(0.02), "still frozen after 70 ms")
	check(not h.tick(0.03), "the tick that exhausts the freeze reports not frozen")
	check(not h.is_active(), "freeze is over")


func test_overlapping_hit_stops_keep_the_longest_freeze() -> void:
	var h := Fx.HitStop.new()
	h.trigger(0.08)
	check(h.tick(0.05), "still frozen after 50 ms")
	h.trigger(0.08)  # second hit extends the freeze
	check(h.tick(0.05), "second hit must extend the freeze")
	check(not h.tick(0.1), "the tick that exhausts the freeze reports not frozen")
	check(not h.is_active(), "freeze ended")


func test_short_hit_does_not_cut_a_longer_freeze() -> void:
	var h := Fx.HitStop.new()
	h.trigger(0.08)
	h.trigger(0.03)
	check(h.tick(0.05), "shorter second hit must not shorten the freeze")


# --- Particles -------------------------------------------------------------


func test_burst_spawns_colored_debris_under_parent() -> void:
	var parent := Node3D.new()
	var p := Fx.Particles.new()
	p.burst(Vector3(1.0, 0.0, 2.0), Color.RED, 6, GameRng.new_seeded(7), parent)
	check_eq(p.items.size(), 6, "one debris item per particle")
	check_eq(parent.get_child_count(), 6, "debris nodes are children of the parent")
	var cube := p.items[0].node as MeshInstance3D
	check(cube is MeshInstance3D, "debris is a mesh instance")
	check(cube.mesh is BoxMesh, "debris is a cube")
	var mat := cube.mesh.material as StandardMaterial3D
	check_eq(mat.albedo_color, Color.RED, "debris takes the burst color")
	check_eq(cube.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"debris casts no shadow")
	check_almost(cube.position.x, 1.0, 1e-5, "burst x follows pos")
	check_almost(cube.position.y, 0.7, 1e-5, "burst at chest height above pos")
	check_almost(cube.position.z, 2.0, 1e-5, "burst z follows pos")
	check(cube.scale.x >= 0.05 and cube.scale.x <= 0.14, "debris scale in range")
	parent.free()


func test_burst_of_zero_spawns_nothing() -> void:
	var parent := Node3D.new()
	var p := Fx.Particles.new()
	p.burst(Vector3.ZERO, Color.WHITE, 0, GameRng.new_seeded(1), parent)
	check_eq(p.items.size(), 0, "no debris")
	check_eq(parent.get_child_count(), 0, "no nodes")
	parent.free()


func test_particles_fall_and_expire() -> void:
	var parent := Node3D.new()
	var p := Fx.Particles.new()
	p.burst(Vector3.ZERO, Color.WHITE, 3, GameRng.new_seeded(1), parent)
	var cube := p.items[0].node as MeshInstance3D
	var start_y := cube.position.y
	var start_vy: float = p.items[0].velocity.y
	p.update(0.1, parent)
	check_almost(p.items[0].velocity.y, start_vy - 0.9, 1e-5, "gravity pulls debris down")
	check(cube.position.y > start_y, "debris moves while alive")
	check_eq(p.items.size(), 3, "nothing expired yet")
	p.update(0.2, parent)
	check_eq(p.items.size(), 3, "alive before 0.45 s")
	p.update(0.2, parent)
	check_eq(p.items.size(), 0, "debris expires after 0.45 s")
	check_eq(parent.get_child_count(), 0, "expired nodes are removed from the parent")
	parent.free()
