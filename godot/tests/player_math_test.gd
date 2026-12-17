extends TestCase
## Player movement math tests, mirroring the Rust unit tests in
## src/player.rs (move_dir, clamp_to_world, camera_pose, lerp_angle).


func _close(a: Vector3, b: Vector3) -> bool:
	return (a - b).length() < 1e-4


func test_forward_input_moves_along_camera_forward() -> void:
	var v := Player.move_dir(0.0, 1.0, 0.0)
	check(_close(v, Vector3(0.0, 0.0, 1.0)), "forward should be +Z, got %s" % v)


func test_right_input_moves_to_screen_right() -> void:
	# Facing +Z, screen-right is -X in a right-handed Y-up space.
	var v := Player.move_dir(0.0, 0.0, 1.0)
	check(_close(v, Vector3(-1.0, 0.0, 0.0)), "right should be -X, got %s" % v)


func test_diagonal_is_normalized() -> void:
	var v := Player.move_dir(0.7, 1.0, 1.0)
	check_almost(v.length(), 1.0, 1e-4, "diagonal should be unit length, got %s" % v)


func test_no_input_stays_put() -> void:
	check_eq(Player.move_dir(1.3, 0.0, 0.0), Vector3.ZERO, "no input should give zero")


func test_world_clamp_limits_xz_but_not_height() -> void:
	var p := Player.clamp_to_world(Vector3(1000.0, 5.0, -1000.0))
	var limit := World.WORLD_HALF - 2.0
	check_eq(p.x, limit, "x should clamp to +limit")
	check_eq(p.z, -limit, "z should clamp to -limit")
	check_eq(p.y, 5.0, "height should stay unchanged")


func test_camera_looks_at_target() -> void:
	var target := Vector3(3.0, 1.5, -2.0)
	var pose := Player.camera_pose(target, 0.8, 0.35, 5.5)
	var eye: Vector3 = pose[0]
	var forward: Vector3 = pose[1]
	var expected := (target - eye).normalized()
	check(
		(forward - expected).length() < 1e-4,
		"camera forward %s should point at target, expected %s" % [forward, expected]
	)


func test_camera_sits_behind_and_above_player() -> void:
	var target := Vector3(0.0, 1.5, 0.0)
	var pose := Player.camera_pose(target, 0.0, 0.3, 5.5)
	var eye: Vector3 = pose[0]
	check(eye.z < target.z, "camera should be behind (+Z forward), eye %s" % eye)
	check(eye.y > target.y, "camera should be above, eye %s" % eye)


func test_angle_lerp_takes_shortest_path() -> void:
	var result := Player.lerp_angle(3.0, -3.0, 1.0)
	# Shortest path from 3.0 to -3.0 crosses PI: ends at -3.0 + TAU.
	check_almost(result, -3.0 + TAU, 1e-4, "shortest arc should end at -3.0 + TAU")
