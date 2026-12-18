class_name Main
extends Node3D
## Scene root for Aetheria 3D: owns the camera, the HUD, the meta controls
## (pause, speed, sound) and the game/bot lifecycle. Each frame it feeds
## one IntentFrame into the Game, drains the sound queue, mirrors the game
## state into the GameUI and orbits the camera around the player.
##
## Wiring:
##   Main (this script)
##   ├── Camera3D        (main.tscn)
##   └── UILayer/UIRoot  (main.tscn, a Control that fills the screen)
## The world (terrain, player, resources, enemies) is built by
## Game.new_game(self) in _ready, so the simulation lives under Main too.

## Third-person orbit camera: distance 6 m, pitch 0.35 rad by default and
## clamped to [-0.25, 1.2], 0.0025 rad per dragged pixel (spec).
const CAMERA_DIST := 6.0
const CAMERA_PITCH_DEFAULT := 0.35
const CAMERA_PITCH_MIN := -0.25
const CAMERA_PITCH_MAX := 1.2
const CAMERA_DRAG_SENS := 0.0025
## Seconds without a camera drag before it swings back behind the player.
const CAMERA_RETURN_SECS := 4.0
## Return speed: fraction of the remaining angle per second while returning.
const CAMERA_RETURN_SPEED := 2.0

## Longest game step a single frame may simulate (lag-spike guard).
const MAX_GAME_DT := 0.1
## Speed multipliers the meta speed button cycles through.
const SPEED_STEPS: Array[float] = [1.0, 2.0, 4.0]

## Sound name queued by Game -> one-shot in the SoundBank.
const SFX := {
	&"chop": SoundBank.Sfx.CHOP,
	&"hit": SoundBank.Sfx.HIT,
	&"pickup": SoundBank.Sfx.PICKUP,
	&"hurt": SoundBank.Sfx.HURT,
	&"levelup": SoundBank.Sfx.LEVELUP,
	&"craft": SoundBank.Sfx.CRAFT,
}

## Meta bar geometry (top-right, below the Craft button): one row of
## touch-sized buttons with breathing room from the Craft button above.
const META_BAR_MARGIN := 16.0
const META_BAR_TOP := 72.0
## Four 72 px buttons plus three 8 px gaps.
const META_BAR_WIDTH := 312.0
const META_BAR_HEIGHT := 48.0
const META_BUTTON_SIZE := Vector2(72.0, 48.0)

## Own bus for one-shot SFX so the SFX volume setting is independent of music.
const SFX_BUS := "SFX"

@onready var camera: Camera3D = $Camera3D
@onready var ui_root: Control = $UILayer/UIRoot

## The simulation, built under this node in _ready.
var game: Game
## Bot that drives the game (decides once per 0.2 s, one frame at a time).
var bot: Bot
var ui: GameUI
var sounds: SoundBank

## Rendering quality nodes (Task 32), built under this node in _ready.
var environment_node: WorldEnvironment
var sun: DirectionalLight3D
## Seconds since the sky/sun were last refreshed from the clock.
var _graphics_timer := 0.0

## Meta state: 1x/2x/4x simulation speed, and whether all sound is muted.
var speed_multiplier := 1.0
var muted := false

## Settings applied by the menu (Task 36); persisted in user://settings.cfg.
var camera_sensitivity := 1.0
var invert_y := false
## Rendering quality index (0/1/2); Task 38's graphics code reads the same key.
var graphics_quality := 1

## Orbit camera state (yaw 0 looks toward +Z, the player's default facing).
var cam_yaw := 0.0
var cam_pitch := CAMERA_PITCH_DEFAULT

var meta_bar: HBoxContainer
var pause_button: Button
var speed_button: Button
var sound_button: Button
var map_button: Button

## Main/pause/settings overlay (built in _ready over the UI).
var menu: GameMenu

## Seconds since the last camera drag (auto-return after CAMERA_RETURN_SECS).
var _camera_idle := 0.0
## Whether the current pause was caused by the app going to the background.
var _paused_by_lifecycle := false
## Whether the player asked for the pause (kept across a background pause).
var _user_paused := false
## Last banner countdown seen, to fire the banner once per event.
var _last_banner := 0.0
## Last quest index seen, to toast once per completed quest (-1 = unknown).
var _last_quest_index := -1


func _ready() -> void:
	_ensure_sfx_bus()
	child_entered_tree.connect(_route_sfx_to_bus)
	sounds = SoundBank.new().build()
	# The menu decides whether the save is loaded ("Lanjutkan"), so the game
	# starts fresh.
	game = Game.new_game(self, false)
	bot = Bot.new()
	environment_node = Graphics.apply_environment(self)
	sun = Graphics.apply_sun(self)
	Graphics.update(environment_node, sun, game.time.sun_elevation())
	ui = GameUI.build(ui_root)
	# The UI and the meta buttons keep working while the world is paused.
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	ui.craft_panel.craft_requested.connect(_on_craft_requested)
	_build_meta_bar()
	_build_menu()
	_apply_safe_area()
	get_viewport().size_changed.connect(_apply_safe_area)
	cam_yaw = game.player.yaw
	cam_pitch = CAMERA_PITCH_DEFAULT
	camera.current = true
	_refresh_ui()
	_update_camera(0.0)
	# The main menu gates the start: the world waits until Mulai/Lanjutkan.
	menu.open_main()
	get_tree().paused = true
	_refresh_meta_labels()


func _process(delta: float) -> void:
	if game == null:
		return
	var frame_dt := consume_dt(delta, speed_multiplier)
	# The bot decides on the same clamped, speed-scaled step the game
	# simulates, so its 0.2 s re-evaluation stays in game time at 4x speed.
	var intent: Bot.IntentFrame = bot.decide(game.snapshot(), frame_dt)
	game.update(frame_dt, intent)
	_drain_sfx()
	_refresh_ui()
	_update_graphics(delta)
	_update_camera(delta)
	ui.minimap.update_world(delta, game.player.pos, game.player.yaw,
		game.resources, game.enemies.enemies, game.buildings)


# ---------------------------------------------------------------------------
# Pure helpers (unit-tested headless)
# ---------------------------------------------------------------------------


## Next speed multiplier: 1x -> 2x -> 4x -> 1x. An unknown value (corrupt
## state, a save from another build) resets to 1x.
static func cycle_speed(speed: float) -> float:
	var index := SPEED_STEPS.find(speed)
	if index < 0:
		return SPEED_STEPS[0]
	return SPEED_STEPS[(index + 1) % SPEED_STEPS.size()]


## Game-time step for one frame: the frame delta clamped to
## [0, MAX_GAME_DT] (lag-spike guard, matched by Game.update) and then
## scaled by the speed multiplier. UI, camera and banners keep real dt.
static func consume_dt(dt: float, speed: float) -> float:
	return clampf(dt, 0.0, MAX_GAME_DT) * maxf(speed, 0.0)


## Camera yaw after a horizontal drag of `dx` pixels at `sensitivity`:
## dragging right turns the camera left (the scene rotates with the finger).
static func orbit_yaw(yaw: float, dx: float, sensitivity: float) -> float:
	return yaw - dx * CAMERA_DRAG_SENS * sensitivity


## Camera pitch after a vertical drag of `dy` pixels, clamped like the live
## camera; `invert` flips the direction for players who prefer it.
static func orbit_pitch(pitch: float, dy: float, sensitivity: float, invert: bool) -> float:
	var direction := -1.0 if invert else 1.0
	return clampf(pitch + dy * CAMERA_DRAG_SENS * sensitivity * direction,
		CAMERA_PITCH_MIN, CAMERA_PITCH_MAX)


## A 0..1 volume setting as a bus decibel value; 0 (and below) is silence.
static func volume_db(volume: float) -> float:
	var v := clampf(volume, 0.0, 1.0)
	if v <= 0.0:
		return -80.0
	return linear_to_db(v)


## Safe-area margins between the window rect and the display's safe rect,
## as (left, top, right, bottom). Clamped to the window and to >= 0; an
## empty safe rect (headless, unknown display) yields no insets.
static func safe_area_insets(window_rect: Rect2i, safe_rect: Rect2i) -> Vector4i:
	if safe_rect.size.x <= 0 or safe_rect.size.y <= 0:
		return Vector4i.ZERO
	var left := clampi(safe_rect.position.x - window_rect.position.x, 0, window_rect.size.x)
	var top := clampi(safe_rect.position.y - window_rect.position.y, 0, window_rect.size.y)
	var right := clampi(window_rect.end.x - safe_rect.end.x, 0, window_rect.size.x)
	var bottom := clampi(window_rect.end.y - safe_rect.end.y, 0, window_rect.size.y)
	return Vector4i(left, top, right, bottom)


# ---------------------------------------------------------------------------
# Meta controls
# ---------------------------------------------------------------------------


## Builds the top-right meta buttons. They live under the UI root (always
## processing) so they keep working while the tree is paused; the keyboard
## shortcuts are for desktop development only.
func _build_meta_bar() -> void:
	meta_bar = HBoxContainer.new()
	meta_bar.name = "MetaBar"
	meta_bar.process_mode = Node.PROCESS_MODE_ALWAYS
	meta_bar.anchor_left = 1.0
	meta_bar.anchor_right = 1.0
	meta_bar.offset_top = META_BAR_TOP
	meta_bar.offset_bottom = META_BAR_TOP + META_BAR_HEIGHT
	meta_bar.offset_right = -META_BAR_MARGIN
	meta_bar.offset_left = -META_BAR_MARGIN - META_BAR_WIDTH
	meta_bar.alignment = BoxContainer.ALIGNMENT_END
	meta_bar.add_theme_constant_override("separation", 8)
	ui.add_child(meta_bar)
	pause_button = _meta_button("Jeda", KEY_ESCAPE)
	speed_button = _meta_button("1×", KEY_F)
	sound_button = _meta_button("Suara", KEY_M)
	map_button = _meta_button("Peta", KEY_N)
	pause_button.pressed.connect(_toggle_pause)
	speed_button.pressed.connect(_advance_speed)
	sound_button.pressed.connect(toggle_mute)
	map_button.pressed.connect(func() -> void: ui.minimap.toggle())


## One meta button with an optional desktop shortcut key.
func _meta_button(text: String, keycode: Key) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = META_BUTTON_SIZE
	button.focus_mode = Control.FOCUS_NONE
	var shortcut := Shortcut.new()
	var key := InputEventKey.new()
	key.keycode = keycode
	shortcut.events = [key]
	button.shortcut = shortcut
	meta_bar.add_child(button)
	return button


## Pauses or resumes the simulation. The UI keeps processing while paused.
func _toggle_pause() -> void:
	if menu != null:
		if menu.screen == GameMenu.Screen.PAUSE:
			menu.close()
			_on_menu_resume()
		else:
			get_tree().paused = true
			menu.open_pause()
		return
	_user_paused = not get_tree().paused
	get_tree().paused = _user_paused
	_paused_by_lifecycle = false
	_refresh_meta_labels()


## Cycles the speed button 1x -> 2x -> 4x -> 1x.
func _advance_speed() -> void:
	speed_multiplier = cycle_speed(speed_multiplier)
	_refresh_meta_labels()


## Mutes or unmutes all sound on the Master bus and returns the new state.
func toggle_mute() -> bool:
	muted = not muted
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), muted)
	if sound_button != null:
		sound_button.text = "Bisu" if muted else "Suara"
	return muted


func _refresh_meta_labels() -> void:
	if speed_button != null:
		speed_button.text = "%d×" % int(speed_multiplier)
	if pause_button != null and is_inside_tree():
		pause_button.text = "Lanjut" if get_tree().paused else "Jeda"


# ---------------------------------------------------------------------------
# Menus and settings
# ---------------------------------------------------------------------------


## Builds the main/pause/settings overlay above the HUD and wires it.
func _build_menu() -> void:
	menu = GameMenu.new()
	menu.build(ui_root)
	menu.start_new_game.connect(_on_menu_start)
	menu.continue_game.connect(_on_menu_continue)
	menu.resume_game.connect(_on_menu_resume)
	menu.restart_game.connect(_on_menu_restart)
	menu.quit_to_menu.connect(_on_menu_quit_to_menu)
	menu.quit_game.connect(_on_menu_quit)
	menu.settings_changed.connect(_apply_settings)
	_apply_settings(menu.settings)


## Mulai/Resume: unpauses the world and closes any pause state.
func _on_menu_start() -> void:
	get_tree().paused = false
	_paused_by_lifecycle = false
	_user_paused = false
	_refresh_meta_labels()


## Lanjutkan: restores the save into the fresh game, then unpauses.
func _on_menu_continue() -> void:
	var data := SaveSystem.load_data(game.save_path)
	if not data.is_empty():
		game.apply_save(data)
	_on_menu_start()


func _on_menu_resume() -> void:
	_on_menu_start()


## Ulangi: reloads the scene (the save on disk is kept).
func _on_menu_restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


## Menu Utama: back to the main menu with the world paused.
func _on_menu_quit_to_menu() -> void:
	get_tree().paused = true
	menu.open_main()


func _on_menu_quit() -> void:
	get_tree().quit()


## The SFX bus, created on first use; one-shots play through it.
func _ensure_sfx_bus() -> int:
	var index := AudioServer.get_bus_index(SFX_BUS)
	if index >= 0:
		return index
	AudioServer.add_bus()
	index = AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, SFX_BUS)
	AudioServer.set_bus_send(index, "Master")
	return index


## Routes the one-shot players SoundBank adds under Main to the SFX bus.
func _route_sfx_to_bus(node: Node) -> void:
	if node is AudioStreamPlayer:
		(node as AudioStreamPlayer).bus = SFX_BUS


## Applies the menu settings to the live game (audio, speed, camera).
## Graphics quality is stored for Task 38's rendering code to read.
func _apply_settings(new_settings: Dictionary) -> void:
	speed_multiplier = float(new_settings.get("game_speed", speed_multiplier))
	camera_sensitivity = float(new_settings.get("camera_sensitivity", camera_sensitivity))
	invert_y = bool(new_settings.get("invert_y", invert_y))
	graphics_quality = int(new_settings.get("graphics_quality", graphics_quality))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"),
		volume_db(float(new_settings.get("master_volume", 1.0))))
	AudioServer.set_bus_volume_db(_ensure_sfx_bus(),
		volume_db(float(new_settings.get("sfx_volume", 1.0))))
	_refresh_meta_labels()


# ---------------------------------------------------------------------------
# Simulation wiring
# ---------------------------------------------------------------------------


## Plays and clears the one-shot sounds Game queued during its update.
func _drain_sfx() -> void:
	for event in game.sfx_events:
		if SFX.has(event):
			sounds.play(SFX[event], self)
	game.sfx_events.clear()


## Refreshes the sky, ambient, fog and sun from the clock a few times a
## second; the palette changes smoothly, so per-frame updates are wasted.
func _update_graphics(real_dt: float) -> void:
	if environment_node == null:
		return
	_graphics_timer += real_dt
	if _graphics_timer < Graphics.UPDATE_INTERVAL:
		return
	_graphics_timer = 0.0
	Graphics.update(environment_node, sun, game.time.sun_elevation())


## Mirrors the simulation state into the HUD, craft panel and hotbar.
func _refresh_ui() -> void:
	ui.update_hud(game.player.stats, game.level, game.quests.tracker_text(),
			game.time.clock_text(), game.prompt, game.gather_progress)
	ui.set_vignette(game.vignette > 0.0)
	# The banner fires once per level-up: Game's countdown starts at 2.5 s.
	if game.banner > 0.0 and _last_banner <= 0.0:
		ui.show_banner("LEVEL UP!")
	_last_banner = game.banner
	# Quest completion: the log advances to the next quest.
	if _last_quest_index >= 0 and game.quests.index != _last_quest_index:
		ui.show_toast("Quest selesai!")
	_last_quest_index = game.quests.index
	# The craft panel is only visible when open, so only then is it worth
	# rewriting its 13 rows (each theme override is a redraw).
	if ui.craft_panel.is_open():
		ui.craft_panel.refresh(game.inventory, game.near_workbench, game.near_campfire)
	# The hotbar is a viewer in the bot port; nothing is ever selected.
	ui.hotbar.refresh(Inventory.hotbar_items(game.inventory), -1, game.inventory)


## Craft rows call back here; the bot and the player use the same path.
func _on_craft_requested(item_id: int) -> void:
	if game == null or get_tree().paused:
		return
	if game.craft_item(item_id):
		ui.craft_panel.refresh(game.inventory, game.near_workbench, game.near_campfire)


# ---------------------------------------------------------------------------
# Camera
# ---------------------------------------------------------------------------


## Orbits the camera around the player: drag rotates it and, after a few
## idle seconds, it swings back behind the player. The eye never sinks
## below the terrain (+0.4 m).
func _update_camera(real_dt: float) -> void:
	_camera_idle += real_dt
	if _camera_idle >= CAMERA_RETURN_SECS:
		cam_yaw = Player.lerp_angle(cam_yaw, game.player.yaw, minf(real_dt * CAMERA_RETURN_SPEED, 1.0))
	var target := game.camera_target
	var pose := Player.camera_pose(target, cam_yaw, cam_pitch, CAMERA_DIST)
	var eye: Vector3 = pose[0] + game.trauma.offset()
	eye.y = maxf(eye.y, World.terrain_height(eye.x, eye.z) + 0.4)
	var forward: Vector3 = pose[1]
	camera.position = eye
	camera.look_at(eye + forward, Vector3.UP)


## Touch drag or right-mouse drag rotates the camera (0.0025 rad per pixel).
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenDrag:
		_orbit_camera(event.relative)
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0:
		_orbit_camera(event.relative)


func _orbit_camera(relative: Vector2) -> void:
	cam_yaw = orbit_yaw(cam_yaw, relative.x, camera_sensitivity)
	cam_pitch = orbit_pitch(cam_pitch, relative.y, camera_sensitivity, invert_y)
	_camera_idle = 0.0


# ---------------------------------------------------------------------------
# Safe area
# ---------------------------------------------------------------------------


## Passes the device safe-area margins to the UI and the meta bar.
func _apply_safe_area() -> void:
	if ui == null:
		return
	var window := get_window()
	var insets := safe_area_insets(
		Rect2i(window.position, window.size), DisplayServer.get_display_safe_area())
	insets = _to_ui_pixels(insets)
	ui.set_safe_area(insets)
	if meta_bar != null:
		meta_bar.offset_top = META_BAR_TOP + float(insets.y)
		meta_bar.offset_bottom = META_BAR_TOP + META_BAR_HEIGHT + float(insets.y)
		meta_bar.offset_right = -META_BAR_MARGIN - float(insets.z)
		meta_bar.offset_left = meta_bar.offset_right - META_BAR_WIDTH


## Converts screen-pixel insets to the UI's logical pixels (the project
## stretches the UI with canvas_items, so a phone's window is larger than
## the coordinate space the Controls use).
func _to_ui_pixels(insets: Vector4i) -> Vector4i:
	var window_size := Vector2(get_window().size)
	var view_size := get_viewport().get_visible_rect().size
	if window_size.x <= 0.0 or view_size.x <= 0.0:
		return insets
	var factor := view_size.x / window_size.x
	return Vector4i(roundi(insets.x * factor), roundi(insets.y * factor),
			roundi(insets.z * factor), roundi(insets.w * factor))


# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------


## Android lifecycle and desktop close: save the session, pause while the
## app is in the background and resume where it left off.
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			_save_and_pause()
		NOTIFICATION_APPLICATION_RESUMED:
			_resume_after_lifecycle()
		NOTIFICATION_WM_CLOSE_REQUEST:
			_save_and_pause()


## Saves and pauses the world (backgrounding or closing).
func _save_and_pause() -> void:
	if game != null:
		game.save_game()
	if is_inside_tree() and not get_tree().paused:
		_paused_by_lifecycle = true
		get_tree().paused = true
		_refresh_meta_labels()


## Coming back to the foreground unpauses unless the player paused.
func _resume_after_lifecycle() -> void:
	if _paused_by_lifecycle and not _user_paused and is_inside_tree():
		get_tree().paused = false
	_paused_by_lifecycle = false
	_refresh_meta_labels()
