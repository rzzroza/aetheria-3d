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
	main.cam_yaw = 0.0
	main.cam_pitch = 0.0
	main._orbit_camera(Vector2(100.0, 100.0))
	check(main.cam_yaw < 0.0,
		"dragging right turns the camera left (yaw decreases)")
	check(main.cam_pitch > 0.0, "dragging down raises the pitch")
	var sensitivity: float = main.CAMERA_DRAG_SENS
	main.cam_yaw = 0.0
	main._orbit_camera(Vector2(100.0, 0.0))
	check_almost(main.cam_yaw, -100.0 * sensitivity, 1e-6, "drag scales the yaw")
	main.cam_pitch = main.CAMERA_PITCH_MAX
	main._orbit_camera(Vector2(0.0, 1000.0))
	check_almost(main.cam_pitch, main.CAMERA_PITCH_MAX, 1e-6, "pitch clamps at the top")
	main.cam_pitch = main.CAMERA_PITCH_MIN
	main._orbit_camera(Vector2(0.0, -1000.0))
	check_almost(main.cam_pitch, main.CAMERA_PITCH_MIN, 1e-6, "pitch clamps at the bottom")
	main.free()


## Settings (volume, speed, sensitivity, invert-Y, quality) moved to
## menu.gd and are covered by menu_test.gd; main.gd only hosts the meta bar.


## One refresh wires the contract journal, companion summary and upgrade
## tiers into the HUD's second tracker line, with the contract first.
func test_refresh_ui_feeds_the_journal_line() -> void:
	var main = _new_main()
	check(main != null, "main.gd must load")
	if main == null:
		return
	if not _has(main, "_refresh_ui"):
		main.free()
		return
	var ui_parent := Control.new()
	var ui := GameUI.build(ui_parent)
	var world_parent := Node3D.new()
	var game := Game.new_game(world_parent, false)
	game.save_path = "user://main_test_save.json"
	main.game = game
	main.ui = ui
	main._refresh_ui()
	check_eq(ui.hud.journal_label.text, "Eleri: akrab 0 | Pedang 0 | Armor 0",
			"no contract: the companion line plus the zero upgrade tiers")
	var first_id: String = game.contracts.board()[0]["id"]
	check(game.accept_contract(first_id), "the first board contract can be accepted")
	main._refresh_ui()
	check(ui.hud.journal_label.text.begins_with("Kontrak: "),
			"an active contract takes priority in the journal line")
	check(ui.hud.journal_label.text.ends_with("| Pedang 0 | Armor 0"),
			"the upgrade suffix stays after the contract")
	game.upgrades.levels[GearUpgrades.Line.WEAPON] = 2
	main._refresh_ui()
	check(ui.hud.journal_label.text.contains("Pedang 2 | Armor 0"),
			"a weapon tier shows in the suffix")
	ui_parent.free()
	world_parent.free()
	main.free()


# ---------------------------------------------------------------------------
# Dialogue and gear shortcuts (HUD wiring)
# ---------------------------------------------------------------------------


## A Main wired to a real UI and a fresh headless world, never added to the
## tree: [main, ui, game, ui_parent, world_parent].
func _wired_main() -> Array:
	var main = _new_main()
	if main == null:
		return [null, null, null, null, null]
	var ui_parent := Control.new()
	var ui := GameUI.build(ui_parent)
	var world_parent := Node3D.new()
	var game := Game.new_game(world_parent, false)
	main.game = game
	main.ui = ui
	main._build_meta_bar()
	# _ready() does this wiring in the real scene; the test builds it by hand.
	ui.dialogue_choice.connect(main._on_dialogue_choice)
	return [main, ui, game, ui_parent, world_parent]


## Frees everything _wired_main() created.
func _free_wired(wired: Array) -> void:
	wired[3].free()
	wired[4].free()
	wired[0].free()


func test_talk_button_opens_the_eleri_dialogue() -> void:
	var wired := _wired_main()
	check(wired[0] != null, "main.gd must load")
	if wired[0] == null:
		return
	var main = wired[0]
	var ui: GameUI = wired[1]
	var game: Game = wired[2]
	check(main.talk_button != null, "Main exposes the talk button")
	check(main.upgrade_button != null, "Main exposes the upgrade button")
	if main.talk_button == null:
		_free_wired(wired)
		return
	main.talk_button.pressed.emit()
	check(ui.dialogue_overlay.visible, "the talk button opens the dialogue card")
	check_eq(ui.dialogue_overlay.speaker_label.text, "Eleri", "the card shows Eleri")
	check(ui.dialogue_overlay.choice_buttons[0].visible, "the first choice is shown")
	# Route: "Apa kabar?" -> "Ceritakan lebih lanjut." (give_affinity:2, end).
	ui.dialogue_overlay.choice_buttons[0].pressed.emit()
	check_eq(ui.dialogue_overlay.text_label.text,
			"Aku baik-baik saja. Kadang aku merindukan menara.",
			"choosing follows the route")
	ui.dialogue_overlay.choice_buttons[0].pressed.emit()
	check(not ui.dialogue_overlay.visible, "the card hides when the dialogue ends")
	check_almost(game.companion.affinity, 2.0, 0.01,
			"the terminal effect is applied on the last transition")
	_free_wired(wired)


func test_upgrade_button_buys_the_weapon_line() -> void:
	var wired := _wired_main()
	check(wired[0] != null, "main.gd must load")
	if wired[0] == null:
		return
	var main = wired[0]
	var ui: GameUI = wired[1]
	var game: Game = wired[2]
	check(main.upgrade_button != null, "Main exposes the upgrade button")
	if main.upgrade_button == null:
		_free_wired(wired)
		return
	game.inventory.add(Inventory.ItemId.ESSENCE, 2)
	game.inventory.add(Inventory.ItemId.WOOD, 5)
	main.upgrade_button.pressed.emit()
	check_eq(int(game.upgrades.levels[GearUpgrades.Line.WEAPON]), 1,
			"the button buys a weapon tier")
	check_eq(int(game.upgrades.levels[GearUpgrades.Line.ARMOR]), 0,
			"the armor line is untouched")
	check(ui.hud.journal_label.text.contains("Pedang 1"),
			"the journal line shows the new tier")
	main.upgrade_button.pressed.emit()
	check_eq(int(game.upgrades.levels[GearUpgrades.Line.WEAPON]), 1,
			"without materials nothing is bought")
	_free_wired(wired)
