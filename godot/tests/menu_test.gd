extends TestCase
## Menu overlay tests (Task 36): the main/pause/settings state machine, the
## "Lanjutkan" gating on user://save.json, settings persistence through
## user://settings.cfg (including the cross-task graphics quality key) and
## touch-sized controls. menu.gd is loaded dynamically so a missing class
## fails these checks instead of breaking the runner.
##
## Every test writes to scratch user:// files - the real save and settings
## are never touched.


const MENU_PATH := "res://scripts/menu.gd"
const TEST_SAVE := "user://menu_test_save.json"
const TEST_CFG := "user://menu_test_settings.cfg"


func _load_menu_script() -> Script:
	return load(MENU_PATH)


## Builds the menu under a Control of `screen` size: [parent, menu].
func _build(screen: Vector2 = Vector2(1280, 720)) -> Array:
	var script := _load_menu_script()
	if script == null:
		return [null, null]
	var parent := Control.new()
	parent.size = screen
	var menu = script.new()
	menu.build(parent)
	return [parent, menu]


func _cleanup_files() -> void:
	var dir := DirAccess.open("user://")
	if dir == null:
		return
	for path in [TEST_SAVE, TEST_CFG]:
		if dir.file_exists(path.get_file()):
			dir.remove(path.get_file())


func _write_save() -> void:
	var file := FileAccess.open(TEST_SAVE, FileAccess.WRITE)
	if file != null:
		file.store_string("{}")


func test_build_adds_a_hidden_overlay() -> void:
	var built := _build()
	var parent: Control = built[0]
	var menu = built[1]
	check(menu != null, "menu.gd must exist and build")
	if menu == null:
		parent.free()
		return
	check_eq(menu.get_parent(), parent, "the menu is added under the UI root")
	check(not menu.visible, "the menu starts hidden")
	check_eq(menu.screen, menu.Screen.NONE, "the menu starts with no screen")
	check_eq(menu.mouse_filter, Control.MOUSE_FILTER_STOP,
		"the menu blocks touches to the world behind it")
	parent.free()


func test_main_menu_buttons_and_continue_gating() -> void:
	_cleanup_files()
	var built := _build()
	var parent: Control = built[0]
	var menu = built[1]
	check(menu != null, "menu.gd must exist and build")
	if menu == null:
		parent.free()
		return
	menu.save_path = TEST_SAVE
	menu.open_main()
	check(menu.visible, "open_main shows the overlay")
	check_eq(menu.screen, menu.Screen.MAIN, "open_main selects the main screen")
	for key in ["start", "continue", "settings", "quit"]:
		check(menu.buttons.has(key), "the main menu has a %s button" % key)
	check(menu.buttons["continue"].disabled, "Lanjutkan is disabled without a save")
	_write_save()
	menu.refresh()
	check(not menu.buttons["continue"].disabled,
		"Lanjutkan enables once the save file exists")
	_cleanup_files()
	parent.free()


func test_start_and_continue_signals() -> void:
	_cleanup_files()
	var built := _build()
	var parent: Control = built[0]
	var menu = built[1]
	check(menu != null, "menu.gd must exist and build")
	if menu == null:
		parent.free()
		return
	menu.save_path = TEST_SAVE
	var started := [0]
	var continued := [0]
	menu.start_new_game.connect(func() -> void: started[0] += 1)
	menu.continue_game.connect(func() -> void: continued[0] += 1)
	menu.open_main()
	menu.buttons["start"].pressed.emit()
	check_eq(started[0], 1, "Mulai asks for a new game")
	check(not menu.visible, "choosing a start option closes the menu")
	menu.open_main()
	menu.buttons["continue"].pressed.emit()
	check_eq(continued[0], 0, "Lanjutkan does nothing without a save")
	_write_save()
	menu.refresh()
	menu.buttons["continue"].pressed.emit()
	check_eq(continued[0], 1, "Lanjutkan starts the saved game")
	_cleanup_files()
	parent.free()


func test_pause_menu() -> void:
	var built := _build()
	var parent: Control = built[0]
	var menu = built[1]
	check(menu != null, "menu.gd must exist and build")
	if menu == null:
		parent.free()
		return
	menu.open_pause()
	check(menu.visible, "open_pause shows the overlay")
	check_eq(menu.screen, menu.Screen.PAUSE, "open_pause selects the pause screen")
	for key in ["resume", "restart", "settings", "quit_to_menu"]:
		check(menu.buttons.has(key), "the pause menu has a %s button" % key)
	var resumed := [0]
	menu.resume_game.connect(func() -> void: resumed[0] += 1)
	menu.buttons["resume"].pressed.emit()
	check_eq(resumed[0], 1, "Lanjutkan resumes the game")
	check(not menu.visible, "resuming closes the pause menu")
	parent.free()


func test_settings_screen_navigation() -> void:
	var built := _build()
	var parent: Control = built[0]
	var menu = built[1]
	check(menu != null, "menu.gd must exist and build")
	if menu == null:
		parent.free()
		return
	menu.open_main()
	menu.open_settings()
	check_eq(menu.screen, menu.Screen.SETTINGS, "Pengaturan opens the settings screen")
	check(menu.visible, "the settings screen stays visible")
	menu.back()
	check_eq(menu.screen, menu.Screen.MAIN, "back returns to the main menu")
	menu.open_pause()
	menu.open_settings()
	menu.back()
	check_eq(menu.screen, menu.Screen.PAUSE, "back returns to the pause menu")
	parent.free()


func test_settings_round_trip() -> void:
	_cleanup_files()
	var script := _load_menu_script()
	check(script != null, "menu.gd must exist")
	if script == null:
		return
	var custom := {
		"master_volume": 0.5,
		"sfx_volume": 0.25,
		"game_speed": 2.0,
		"camera_sensitivity": 1.5,
		"invert_y": true,
		"graphics_quality": 2,
	}
	var err: int = script.call("save_settings", custom, TEST_CFG)
	check_eq(err, OK, "saving settings succeeds")
	var loaded: Dictionary = script.call("load_settings", TEST_CFG)
	for key in custom:
		check_eq(loaded[key], custom[key], "setting %s survives the round-trip" % key)
	_cleanup_files()


func test_defaults_when_missing() -> void:
	_cleanup_files()
	var script := _load_menu_script()
	check(script != null, "menu.gd must exist")
	if script == null:
		return
	var defaults: Dictionary = script.call("default_settings")
	var loaded: Dictionary = script.call("load_settings", TEST_CFG)
	for key in defaults:
		check_eq(loaded[key], defaults[key], "%s falls back to its default" % key)
	check_eq(defaults["graphics_quality"], 1, "graphics quality defaults to Sedang (1)")


func test_sanitize_clamps_untrusted_values() -> void:
	var script := _load_menu_script()
	check(script != null, "menu.gd must exist")
	if script == null:
		return
	var clean: Dictionary = script.call("sanitize", {
		"master_volume": 5.0,
		"sfx_volume": -2.0,
		"game_speed": 3.4,
		"camera_sensitivity": 99.0,
		"invert_y": 1,
		"graphics_quality": 9,
	})
	check_eq(clean["master_volume"], 1.0, "loud volume clamps to 1")
	check_eq(clean["sfx_volume"], 0.0, "negative volume clamps to 0")
	check_eq(clean["game_speed"], 4.0, "an unknown speed snaps to the nearest step")
	check_eq(clean["camera_sensitivity"], 3.0, "sensitivity clamps to 3")
	check_eq(clean["invert_y"], true, "a truthy value becomes a bool")
	check_eq(clean["graphics_quality"], 2, "out-of-range quality clamps to Tinggi")


func test_quit_visibility() -> void:
	var script := _load_menu_script()
	check(script != null, "menu.gd must exist")
	if script == null:
		return
	check(script.call("quit_visible", PackedStringArray(["linuxbsd", "pc"])),
		"desktop shows Keluar")
	check(not script.call("quit_visible", PackedStringArray(["web", "mobile"])),
		"mobile web hides Keluar")
	check(not script.call("quit_visible", PackedStringArray(["web"])),
		"web hides Keluar")


func test_buttons_and_sliders_are_touch_sized() -> void:
	var built := _build()
	var parent: Control = built[0]
	var menu = built[1]
	check(menu != null, "menu.gd must exist and build")
	if menu == null:
		parent.free()
		return
	menu.open_main()
	var buttons: Array = menu.find_children("*", "Button", true, false)
	check(buttons.size() >= 4, "the menu has its buttons (got %d)" % buttons.size())
	for button in buttons:
		check(button.custom_minimum_size.x >= 48.0,
			"button %s is at least 48 px wide" % button.text)
		check(button.custom_minimum_size.y >= 48.0,
			"button %s is at least 48 px tall" % button.text)
	for key in menu.sliders:
		var slider: Control = menu.sliders[key]
		check(slider.custom_minimum_size.y >= 48.0,
			"slider %s is a touch target" % key)
	parent.free()


func test_settings_widgets_persist() -> void:
	_cleanup_files()
	var built := _build()
	var parent: Control = built[0]
	var menu = built[1]
	check(menu != null, "menu.gd must exist and build")
	if menu == null:
		parent.free()
		return
	menu.settings_path = TEST_CFG
	menu.open_settings()
	menu.sliders["master_volume"].value = 0.4
	# Range only emits value_changed for user input; the menu polls the
	# widgets once per frame, so the test runs one frame.
	menu._process(0.0)
	check_almost(menu.settings["master_volume"], 0.4, 0.001,
		"the master slider writes the setting")
	menu.speed_buttons[1].pressed.emit()
	check_eq(menu.settings["game_speed"], 2.0, "a speed button selects its multiplier")
	menu.invert_check.button_pressed = true
	menu._process(0.0)
	check_eq(menu.settings["invert_y"], true, "the invert toggle writes the setting")
	var loaded: Dictionary = _load_menu_script().call("load_settings", TEST_CFG)
	check_almost(loaded["master_volume"], 0.4, 0.001, "the slider value is persisted")
	check_eq(loaded["game_speed"], 2.0, "the speed is persisted")
	check_eq(loaded["invert_y"], true, "the invert flag is persisted")
	_cleanup_files()
	parent.free()


func test_graphics_quality_options_and_persistence() -> void:
	_cleanup_files()
	var built := _build()
	var parent: Control = built[0]
	var menu = built[1]
	check(menu != null, "menu.gd must exist and build")
	if menu == null:
		parent.free()
		return
	menu.settings_path = TEST_CFG
	menu.open_settings()
	check_eq(menu.quality_buttons.size(), 3, "exactly three graphics quality options")
	var labels: Array = _load_menu_script().get_script_constant_map()["QUALITY_LABELS"]
	check_eq(labels.size(), 3, "three quality labels")
	for i in 3:
		check_eq(menu.quality_buttons[i].text, labels[i],
			"quality option %d has its label" % i)
	check_eq(menu.settings["graphics_quality"], 1, "Sedang is selected by default")
	check(menu.quality_buttons[1].button_pressed, "the default option is highlighted")
	menu.quality_buttons[2].pressed.emit()
	check_eq(menu.settings["graphics_quality"], 2, "choosing Tinggi updates the setting")
	check(menu.quality_buttons[2].button_pressed, "the chosen option is highlighted")
	check(not menu.quality_buttons[1].button_pressed, "the old option is cleared")
	var cfg := ConfigFile.new()
	check_eq(cfg.load(TEST_CFG), OK, "settings.cfg exists")
	check_eq(cfg.get_value("graphics", "quality"), 2,
		"quality lives under [graphics] quality for Task 38")
	_cleanup_files()
	parent.free()
