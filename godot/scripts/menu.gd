class_name GameMenu
extends Control
## Menu overlay (Task 36): the main menu, the pause menu and the settings
## screen, drawn on top of the HUD. It owns only presentation and the
## persisted settings; main.gd reacts to its signals (start/continue/
## resume/restart/quit) and applies the settings to the game.
##
## Settings live in user://settings.cfg (ConfigFile) - never in
## user://save.json. Most keys sit in [settings]; the graphics quality is the
## cross-task contract under [graphics] quality (0/1/2), which Task 38's
## graphics code reads and applies.


signal start_new_game
signal continue_game
signal resume_game
signal restart_game
signal quit_to_menu
signal quit_game
## Emitted after every change with the sanitized settings dictionary.
signal settings_changed(settings: Dictionary)

enum Screen { NONE, MAIN, PAUSE, SETTINGS }

const SETTINGS_PATH := "user://settings.cfg"
const SETTINGS_SECTION := "settings"
## Cross-task contract with the graphics settings: section/key for quality.
const GRAPHICS_SECTION := "graphics"
const GRAPHICS_QUALITY_KEY := "quality"

const SPEED_STEPS: Array[float] = [1.0, 2.0, 4.0]
const SENSITIVITY_MIN := 0.25
const SENSITIVITY_MAX := 3.0
## Quality options: index = persisted value, text = option label.
const QUALITY_LABELS: Array[String] = ["Rendah (60 fps)", "Sedang (90 fps)", "Tinggi (120 fps)"]
const QUALITY_DEFAULT := 1

const DEFAULT_SETTINGS := {
	"master_volume": 1.0,
	"sfx_volume": 1.0,
	"game_speed": 1.0,
	"camera_sensitivity": 1.0,
	"invert_y": false,
	"graphics_quality": QUALITY_DEFAULT,
}

const MIN_TOUCH := 48.0
const PANEL_WIDTH := 360.0
const TITLE_FONT_SIZE := 40
const FONT_SIZE := 18
const SMALL_FONT_SIZE := 14

const COLOR_DIM := Color(0.0, 0.0, 0.0, 0.55)
const COLOR_PANEL := Color(0.03, 0.03, 0.07, 0.90)
const COLOR_TEXT := Color8(235, 235, 240)
const COLOR_ACCENT := Color8(140, 200, 255)

## Current screen; NONE means the overlay is closed.
var screen := Screen.NONE
## Last non-settings screen, so Kembali returns where the player came from.
var previous_screen := Screen.MAIN
## Sanitized live settings (see DEFAULT_SETTINGS).
var settings := {}
var settings_path := SETTINGS_PATH
## The save file "Lanjutkan" checks; tests point it at a scratch file.
var save_path := SaveSystem.SAVE_PATH

## Named controls (tests reach them; main.gd wires the meta buttons).
var buttons := {}
var sliders := {}
var speed_buttons: Array = []
var quality_buttons: Array = []
var invert_check: CheckButton
var title_label: Label
var panel: VBoxContainer
var _main_box: VBoxContainer
var _pause_box: VBoxContainer
var _settings_box: VBoxContainer


# ---------------------------------------------------------------------------
# Settings model (pure, unit-tested headless)
# ---------------------------------------------------------------------------


## A fresh copy of the defaults.
static func default_settings() -> Dictionary:
	return DEFAULT_SETTINGS.duplicate()


## Reads user://settings.cfg, falling back to the defaults for missing or
## invalid keys. Never touches the save file.
static func load_settings(path: String = SETTINGS_PATH) -> Dictionary:
	var raw := default_settings()
	var cfg := ConfigFile.new()
	if cfg.load(path) == OK:
		for key in raw:
			var section := _section_for(key)
			var cfg_key := _cfg_key_for(key)
			if cfg.has_section_key(section, cfg_key):
				raw[key] = cfg.get_value(section, cfg_key)
	return sanitize(raw)


## Writes the sanitized settings to user://settings.cfg. Existing sections
## and keys from other systems are kept (the graphics task shares the file).
static func save_settings(settings_to_save: Dictionary, path: String = SETTINGS_PATH) -> Error:
	var clean := sanitize(settings_to_save)
	var cfg := ConfigFile.new()
	cfg.load(path)  # keep keys written by other systems
	for key in clean:
		cfg.set_value(_section_for(key), _cfg_key_for(key), clean[key])
	return cfg.save(path)


## Clamps untrusted values (a hand-edited cfg) into their valid ranges.
static func sanitize(raw: Dictionary) -> Dictionary:
	var defaults := default_settings()
	return {
		"master_volume": clampf(_num(raw.get("master_volume"), defaults["master_volume"]), 0.0, 1.0),
		"sfx_volume": clampf(_num(raw.get("sfx_volume"), defaults["sfx_volume"]), 0.0, 1.0),
		"game_speed": _nearest_speed(_num(raw.get("game_speed"), defaults["game_speed"])),
		"camera_sensitivity": clampf(
			_num(raw.get("camera_sensitivity"), defaults["camera_sensitivity"]),
			SENSITIVITY_MIN, SENSITIVITY_MAX),
		"invert_y": bool(raw.get("invert_y", defaults["invert_y"])),
		"graphics_quality": clampi(
			int(_num(raw.get("graphics_quality"), float(QUALITY_DEFAULT))),
			0, QUALITY_LABELS.size() - 1),
	}


## Whether the Keluar button applies: everything except a web build (a
## browser page cannot quit itself the way a desktop app can).
static func quit_visible(features: PackedStringArray) -> bool:
	return not features.has("web")


static func _num(value, fallback: float) -> float:
	if value is int or value is float:
		return float(value)
	return fallback


static func _nearest_speed(value: float) -> float:
	var best := SPEED_STEPS[0]
	for step in SPEED_STEPS:
		if absf(value - step) < absf(value - best):
			best = step
	return best


static func _section_for(key: String) -> String:
	return GRAPHICS_SECTION if key == "graphics_quality" else SETTINGS_SECTION


static func _cfg_key_for(key: String) -> String:
	return GRAPHICS_QUALITY_KEY if key == "graphics_quality" else key


# ---------------------------------------------------------------------------
# Widget tree
# ---------------------------------------------------------------------------


## Builds the overlay under `parent` (the UI root) and starts closed.
func build(parent: Control) -> void:
	name = "GameMenu"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Menus must keep working while the world is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	settings = load_settings()

	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = COLOR_DIM
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var plate := PanelContainer.new()
	plate.name = "Plate"
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR_PANEL
	style.corner_radius_top_left = 12
	style.corner_radius_top_right = 12
	style.corner_radius_bottom_left = 12
	style.corner_radius_bottom_right = 12
	style.content_margin_left = 20.0
	style.content_margin_right = 20.0
	style.content_margin_top = 16.0
	style.content_margin_bottom = 16.0
	plate.add_theme_stylebox_override("panel", style)
	center.add_child(plate)

	panel = VBoxContainer.new()
	panel.name = "Panel"
	panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0.0)
	panel.add_theme_constant_override("separation", 10)
	plate.add_child(panel)

	title_label = _label(panel, "Aetheria 3D", TITLE_FONT_SIZE)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_color_override("font_color", COLOR_ACCENT)
	_label(panel, "Bertahan, kumpulkan, bangun.", SMALL_FONT_SIZE)

	_main_box = _box(panel, "MainBox")
	buttons["start"] = _button(_main_box, "start", "Mulai")
	buttons["continue"] = _button(_main_box, "continue", "Lanjutkan")
	buttons["settings"] = _button(_main_box, "settings", "Pengaturan")
	buttons["quit"] = _button(_main_box, "quit", "Keluar")
	buttons["quit"].visible = not OS.has_feature("web")

	_pause_box = _box(panel, "PauseBox")
	buttons["resume"] = _button(_pause_box, "resume", "Lanjutkan")
	buttons["restart"] = _button(_pause_box, "restart", "Ulangi")
	buttons["pause_settings"] = _button(_pause_box, "pause_settings", "Pengaturan")
	buttons["quit_to_menu"] = _button(_pause_box, "quit_to_menu", "Menu Utama")

	_settings_box = _box(panel, "SettingsBox")
	_build_settings(_settings_box)

	buttons["start"].pressed.connect(_on_start)
	buttons["continue"].pressed.connect(_on_continue)
	buttons["settings"].pressed.connect(_on_settings)
	buttons["quit"].pressed.connect(_on_quit)
	buttons["resume"].pressed.connect(_on_resume)
	buttons["restart"].pressed.connect(_on_restart)
	buttons["pause_settings"].pressed.connect(_on_settings)
	buttons["quit_to_menu"].pressed.connect(_on_quit_to_menu)
	buttons["back"].pressed.connect(back)

	_show_screen(Screen.NONE)
	parent.add_child(self)


func _build_settings(parent: VBoxContainer) -> void:
	var quality := VBoxContainer.new()
	quality.name = "Quality"
	quality.add_theme_constant_override("separation", 2)
	parent.add_child(quality)
	_label(quality, "Kualitas grafis", FONT_SIZE)
	var quality_row := HBoxContainer.new()
	quality_row.name = "QualityRow"
	quality_row.add_theme_constant_override("separation", 6)
	quality.add_child(quality_row)
	var quality_width := (PANEL_WIDTH - 12.0) / 3.0
	for i in QUALITY_LABELS.size():
		var button := Button.new()
		button.name = "Quality%d" % i
		button.text = QUALITY_LABELS[i]
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(quality_width, MIN_TOUCH)
		button.pressed.connect(_choose_quality.bind(i))
		quality_row.add_child(button)
		quality_buttons.append(button)

	_slider_row(parent, "master_volume", "Volume utama", 0.0, 1.0, 0.05)
	_slider_row(parent, "sfx_volume", "Volume efek suara", 0.0, 1.0, 0.05)

	var speed := VBoxContainer.new()
	speed.name = "Speed"
	speed.add_theme_constant_override("separation", 2)
	parent.add_child(speed)
	_label(speed, "Kecepatan permainan", FONT_SIZE)
	var speed_row := HBoxContainer.new()
	speed_row.name = "SpeedRow"
	speed_row.add_theme_constant_override("separation", 6)
	speed.add_child(speed_row)
	var speed_width := (PANEL_WIDTH - 12.0) / 3.0
	for step in SPEED_STEPS:
		var button := Button.new()
		button.name = "Speed%d" % int(step)
		button.text = "%d×" % int(step)
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(speed_width, MIN_TOUCH)
		button.pressed.connect(_choose_speed.bind(step))
		speed_row.add_child(button)
		speed_buttons.append(button)

	_slider_row(parent, "camera_sensitivity", "Sensitivitas kamera",
		SENSITIVITY_MIN, SENSITIVITY_MAX, 0.05)
	invert_check = CheckButton.new()
	invert_check.name = "InvertY"
	invert_check.text = "Balik sumbu Y"
	invert_check.focus_mode = Control.FOCUS_NONE
	invert_check.custom_minimum_size = Vector2(PANEL_WIDTH, MIN_TOUCH)
	parent.add_child(invert_check)

	buttons["back"] = _button(parent, "back", "Kembali")


func _box(parent: VBoxContainer, box_name: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.name = box_name
	box.add_theme_constant_override("separation", 8)
	parent.add_child(box)
	return box


func _label(parent: Control, text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", COLOR_TEXT)
	parent.add_child(label)
	return label


func _button(parent: Control, key: String, text: String, width: float = PANEL_WIDTH) -> Button:
	var button := Button.new()
	button.name = key
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(width, MIN_TOUCH)
	parent.add_child(button)
	return button


## A labelled touch-sized slider bound to the setting `key`.
func _slider_row(parent: VBoxContainer, key: String, text: String,
		min_value: float, max_value: float, step: float) -> HSlider:
	var row := VBoxContainer.new()
	row.name = key + "Row"
	row.add_theme_constant_override("separation", 2)
	parent.add_child(row)
	_label(row, text, FONT_SIZE)
	var slider := HSlider.new()
	slider.name = key
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.custom_minimum_size = Vector2(PANEL_WIDTH, MIN_TOUCH)
	# Not wired to value_changed: Range only emits it for user input, and
	# _process() polls the widget values, covering both cases with one path.
	row.add_child(slider)
	sliders[key] = slider
	return slider


# ---------------------------------------------------------------------------
# Screen state machine
# ---------------------------------------------------------------------------


func open_main() -> void:
	refresh()
	_show_screen(Screen.MAIN)


func open_pause() -> void:
	_show_screen(Screen.PAUSE)


## Opens the settings screen, remembering where Kembali goes.
func open_settings() -> void:
	if screen != Screen.SETTINGS:
		previous_screen = screen
	_show_screen(Screen.SETTINGS)
	apply_settings_to_controls()


## Kembali: from the settings back to the caller, elsewhere closes the menu.
func back() -> void:
	if screen == Screen.SETTINGS:
		_show_screen(previous_screen)
	else:
		close()


func close() -> void:
	_show_screen(Screen.NONE)


func _show_screen(next: int) -> void:
	screen = next
	visible = next != Screen.NONE
	if _main_box == null:
		return
	_main_box.visible = next == Screen.MAIN
	_pause_box.visible = next == Screen.PAUSE
	_settings_box.visible = next == Screen.SETTINGS


## Polls slider/toggle values so programmatic .value changes (tests, code)
## are picked up even though Range.value_changed does not fire for them.
func _process(_delta: float) -> void:
	if screen != Screen.SETTINGS:
		return
	for key in sliders:
		var value: float = float(sliders[key].value)
		if not is_equal_approx(value, float(settings.get(key, 0.0))):
			_set_setting(key, value)
	if invert_check != null and invert_check.button_pressed != bool(settings.get("invert_y", false)):
		_set_setting("invert_y", invert_check.button_pressed)


## Whether the save file "Lanjutkan" would load exists.
func has_save() -> bool:
	return FileAccess.file_exists(save_path)


## Re-checks the save file and enables/disables Lanjutkan.
func refresh() -> void:
	if buttons.has("continue"):
		buttons["continue"].disabled = not has_save()


## Copies the settings dictionary into the widgets without re-saving them.
func apply_settings_to_controls() -> void:
	for key in sliders:
		sliders[key].set_value_no_signal(settings[key])
	_sync_speed()
	_sync_quality()
	invert_check.set_pressed_no_signal(settings["invert_y"])


func _sync_speed() -> void:
	for i in speed_buttons.size():
		speed_buttons[i].set_pressed_no_signal(
			is_equal_approx(settings["game_speed"], SPEED_STEPS[i]))


func _sync_quality() -> void:
	for i in quality_buttons.size():
		quality_buttons[i].set_pressed_no_signal(int(settings["graphics_quality"]) == i)


# ---------------------------------------------------------------------------
# Signal handlers
# ---------------------------------------------------------------------------


func _on_start() -> void:
	close()
	start_new_game.emit()


func _on_continue() -> void:
	if not has_save():
		return
	close()
	continue_game.emit()


func _on_settings() -> void:
	open_settings()


func _on_quit() -> void:
	close()
	quit_game.emit()


func _on_resume() -> void:
	close()
	resume_game.emit()


func _on_restart() -> void:
	close()
	restart_game.emit()


func _on_quit_to_menu() -> void:
	open_main()
	quit_to_menu.emit()


func _choose_speed(value: float) -> void:
	_set_setting("game_speed", value)
	_sync_speed()


func _choose_quality(index: int) -> void:
	_set_setting("graphics_quality", index)
	_sync_quality()


## Stores one changed setting, persists the whole set and notifies main.gd.
func _set_setting(key: String, value) -> void:
	if settings.get(key) == value:
		return
	settings[key] = value
	settings = sanitize(settings)
	save_settings(settings, settings_path)
	settings_changed.emit(settings)
