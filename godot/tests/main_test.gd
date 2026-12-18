extends TestCase
## Main scene-root helpers (Task 22): the speed cycle, the game-time step,
## the safe-area margins and the mute toggle. main.gd is loaded dynamically
## so a broken script fails these checks instead of breaking the runner.

const MAIN_PATH := "res://scripts/main.gd"


## A bare Main instance, never added to the tree (so _ready does not build
## the world), or null when main.gd is missing.
func _new_main():
	var script: Script = load(MAIN_PATH)
	if script == null:
		return null
	return script.new()


## Records a failure and returns false when `main` lacks `method`.
func _has(main, method: String) -> bool:
	var present: bool = main.has_method(method)
	check(present, "Main must expose %s()" % method)
	return present


func test_cycle_speed_wraps_1_2_4() -> void:
	var main = _new_main()
	check(main != null, "main.gd must load")
	if main == null:
		return
	if _has(main, "cycle_speed"):
		check_eq(main.cycle_speed(1.0), 2.0, "1x cycles to 2x")
		check_eq(main.cycle_speed(2.0), 4.0, "2x cycles to 4x")
		check_eq(main.cycle_speed(4.0), 1.0, "4x wraps back to 1x")
		check_eq(main.cycle_speed(3.0), 1.0, "an unknown multiplier resets to 1x")
	main.free()


func test_consume_dt_clamps_then_scales() -> void:
	var main = _new_main()
	check(main != null, "main.gd must load")
	if main == null:
		return
	if _has(main, "consume_dt"):
		var frame := 1.0 / 60.0
		check_almost(main.consume_dt(frame, 1.0), frame, 1e-6, "a normal frame passes through at 1x")
		check_almost(main.consume_dt(frame, 2.0), frame * 2.0, 1e-6, "2x doubles the step")
		check_almost(main.consume_dt(0.05, 4.0), 0.2, 1e-6, "4x quadruples the step")
		check_almost(main.consume_dt(0.25, 1.0), 0.1, 1e-6, "a lag spike is clamped to 0.1 s")
		check_almost(main.consume_dt(10.0, 4.0), 0.4, 1e-6, "the clamp applies before the multiplier")
		check_almost(main.consume_dt(-1.0, 2.0), 0.0, 1e-6, "negative dt yields no game time")
	main.free()


func test_safe_area_insets() -> void:
	var main = _new_main()
	check(main != null, "main.gd must load")
	if main == null:
		return
	if _has(main, "safe_area_insets"):
		var window := Rect2i(0, 0, 1280, 720)
		check_eq(main.safe_area_insets(window, Rect2i(0, 0, 1280, 720)), Vector4i.ZERO,
				"a safe area equal to the window has no insets")
		check_eq(main.safe_area_insets(window, Rect2i(56, 0, 1168, 664)), Vector4i(56, 0, 56, 56),
				"landscape notch: 56 px left/right and 56 px bottom")
		check_eq(main.safe_area_insets(Rect2i(100, 50, 300, 200), Rect2i(120, 70, 260, 160)),
				Vector4i(20, 20, 20, 20), "the window position is taken into account")
		check_eq(main.safe_area_insets(Rect2i(0, 0, 1000, 500), Rect2i(100, 20, 850, 460)),
				Vector4i(100, 20, 50, 20), "each edge gets its own inset")
		check_eq(main.safe_area_insets(window, Rect2i()), Vector4i.ZERO,
				"an unknown (empty) safe area yields no insets")
		check_eq(main.safe_area_insets(Rect2i(0, 0, 100, 50), Rect2i(-10, -10, 140, 70)),
				Vector4i.ZERO, "a safe area bigger than the window clamps to zero")
	main.free()


func test_mute_toggle_flips_master_bus() -> void:
	var main = _new_main()
	check(main != null, "main.gd must load")
	if main == null:
		return
	if not _has(main, "toggle_mute"):
		main.free()
		return
	var bus := AudioServer.get_bus_index("Master")
	var bus_was_muted := AudioServer.is_bus_mute(bus)
	var before: bool = main.muted
	var after: bool = main.toggle_mute()
	check_eq(after, not before, "toggle_mute flips the state")
	check_eq(main.muted, after, "the muted field follows")
	check_eq(AudioServer.is_bus_mute(bus), after, "the Master bus is muted accordingly")
	main.toggle_mute()
	check_eq(main.muted, before, "a second toggle restores the state")
	AudioServer.set_bus_mute(bus, bus_was_muted)
	main.free()


func test_orbit_camera_helpers() -> void:
	var main = _new_main()
	check(main != null, "main.gd must load")
	if main == null:
		return
	if _has(main, "orbit_yaw") and _has(main, "orbit_pitch"):
		check(main.orbit_yaw(0.0, 100.0, 1.0) < 0.0,
			"dragging right turns the camera left (yaw decreases)")
		check_almost(main.orbit_yaw(0.0, 100.0, 2.0), main.orbit_yaw(0.0, 100.0, 1.0) * 2.0,
			1e-6, "sensitivity scales the yaw")
		check_almost(main.orbit_pitch(0.0, 100.0, 1.0, false), 0.25, 1e-6,
			"dragging down raises the pitch")
		check_almost(main.orbit_pitch(0.0, 100.0, 1.0, true), -0.25, 1e-6,
			"invert-Y flips the pitch")
		check_almost(main.orbit_pitch(1.2, 1000.0, 1.0, false), 1.2, 1e-6,
			"pitch clamps at the top")
	main.free()


func test_volume_db_mapping() -> void:
	var main = _new_main()
	check(main != null, "main.gd must load")
	if main == null:
		return
	if _has(main, "volume_db"):
		check_almost(main.volume_db(1.0), 0.0, 1e-6, "full volume is 0 dB")
		check_almost(main.volume_db(0.5), -6.0206, 0.01, "half volume is about -6 dB")
		check_eq(main.volume_db(0.0), -80.0, "zero volume is silence")
		check_eq(main.volume_db(-1.0), -80.0, "negative volume clamps to silence")
		check_almost(main.volume_db(2.0), 0.0, 1e-6, "over-full volume clamps to 0 dB")
	main.free()


func test_apply_settings_updates_state() -> void:
	var main = _new_main()
	check(main != null, "main.gd must load")
	if main == null:
		return
	if not _has(main, "_apply_settings"):
		main.free()
		return
	var master := AudioServer.get_bus_index("Master")
	var old_volume := AudioServer.get_bus_volume_db(master)
	main._apply_settings({
		"master_volume": 0.5,
		"sfx_volume": 0.5,
		"game_speed": 4.0,
		"camera_sensitivity": 2.0,
		"invert_y": true,
		"graphics_quality": 2,
	})
	check_eq(main.speed_multiplier, 4.0, "the speed setting drives the multiplier")
	check_almost(main.camera_sensitivity, 2.0, 1e-6, "the camera sensitivity is stored")
	check_eq(main.invert_y, true, "invert-Y is stored")
	check_almost(AudioServer.get_bus_volume_db(master), main.volume_db(0.5), 0.01,
		"the master volume reaches the Master bus")
	var sfx := AudioServer.get_bus_index("SFX")
	check(sfx >= 0, "the SFX bus is created")
	if sfx >= 0:
		check_almost(AudioServer.get_bus_volume_db(sfx), main.volume_db(0.5), 0.01,
			"the SFX volume reaches its own bus")
	AudioServer.set_bus_volume_db(master, old_volume)
	main.free()
