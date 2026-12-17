class_name GameUI
extends Control
## In-game HUD, ported from src/ui.rs (Hud): survival bars, interaction
## prompt, clock, level, quest tracker, gather progress, damage vignette
## and the level-up banner.
##
## Entry point (static factory, chosen over a node method so main.gd can
## build the HUD without pre-placing anything in main.tscn):
##   var ui := GameUI.build(canvas_layer)
## then push state with ui.update_hud(...), ui.set_vignette(...) and
## ui.show_banner(...).
##
## No emoji: the Android default font does not render them.

# Bar geometry, matching the Rust HUD (ui.rs BAR_WIDTH/BAR_HEIGHT/GATHER_WIDTH).
const BAR_WIDTH := 220.0
const BAR_HEIGHT := 14.0
const GATHER_WIDTH := 180.0
const GATHER_HEIGHT := 8.0

## HUD block margins. Task 22 swaps these for the device safe-area insets.
const MARGIN_LEFT := 16.0
const MARGIN_TOP := 16.0

## Seconds the level-up banner stays on screen.
const BANNER_SECONDS := 2.0

const COLOR_BAR_BG := Color8(12, 12, 18)
const COLOR_HP := Color8(220, 70, 80)
const COLOR_HUNGER := Color8(230, 160, 60)
const COLOR_STAMINA := Color8(240, 210, 90)
const COLOR_XP := Color8(170, 120, 255)
const COLOR_GATHER := Color8(160, 230, 120)
const COLOR_TEXT := Color8(235, 235, 240)
const COLOR_BANNER := Color8(255, 230, 120)
const COLOR_VIGNETTE := Color(1.0, 0.16, 0.16, 0.35)

## Readable on a phone in landscape.
const FONT_SIZE := 18
const BANNER_FONT_SIZE := 32

## The HUD widget tree. Every part that changes at runtime is kept as a
## field so update_hud() can reach it without node-path lookups.
class Hud extends Control:
	var hp_bar: Control
	var hp_fill: ColorRect
	var hunger_bar: Control
	var hunger_fill: ColorRect
	var stamina_bar: Control
	var stamina_fill: ColorRect
	var xp_bar: Control
	var xp_fill: ColorRect
	var prompt_label: Label
	var clock_label: Label
	var level_label: Label
	var quest_label: Label
	var vignette: Control
	var gather_bar: Control
	var gather_fill: ColorRect
	var banner: Label

	## Seconds left before the banner hides itself.
	var _banner_left := 0.0

	## Builds every HUD widget. The layout mirrors the Rust HUD: a top-left
	## block with the four bars, the clock/level at its right and the
	## prompt/gather/quest lines below it.
	func build() -> void:
		name = "Hud"
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_process(true)

		vignette = _make_vignette()
		add_child(vignette)

		var panel := Control.new()
		panel.name = "Panel"
		panel.position = Vector2(GameUI.MARGIN_LEFT, GameUI.MARGIN_TOP)
		panel.size = Vector2(460.0, 170.0)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(panel)

		var bar_size := Vector2(GameUI.BAR_WIDTH, GameUI.BAR_HEIGHT)
		var hp := _make_bar(panel, "HPBar", Vector2(0.0, 0.0), bar_size, GameUI.COLOR_HP)
		hp_bar = hp[0]
		hp_fill = hp[1]
		var hunger := _make_bar(panel, "HungerBar", Vector2(0.0, 22.0), bar_size, GameUI.COLOR_HUNGER)
		hunger_bar = hunger[0]
		hunger_fill = hunger[1]
		var stamina := _make_bar(panel, "StaminaBar", Vector2(0.0, 44.0), bar_size, GameUI.COLOR_STAMINA)
		stamina_bar = stamina[0]
		stamina_fill = stamina[1]
		var xp := _make_bar(panel, "XPBar", Vector2(0.0, 66.0), bar_size, GameUI.COLOR_XP)
		xp_bar = xp[0]
		xp_fill = xp[1]

		clock_label = _make_label(panel, "Clock", Vector2(232.0, 0.0), Vector2(180.0, 22.0))
		level_label = _make_label(panel, "Level", Vector2(232.0, 22.0), Vector2(120.0, 22.0))
		level_label.text = "Lv 1"
		prompt_label = _make_label(panel, "Prompt", Vector2(0.0, 96.0), Vector2(420.0, 24.0))
		quest_label = _make_label(panel, "Quest", Vector2(0.0, 144.0), Vector2(460.0, 22.0))

		var gather := _make_bar(panel, "GatherBar", Vector2(0.0, 122.0),
				Vector2(GameUI.GATHER_WIDTH, GameUI.GATHER_HEIGHT), GameUI.COLOR_GATHER)
		gather_bar = gather[0]
		gather_fill = gather[1]
		gather_bar.visible = false

		banner = _make_banner()
		add_child(banner)

	## Refreshes every dynamic HUD element from the current game state.
	## `gather_progress` 0 (or less) hides the gather bar; above 0 it shows
	## and clamps to 1.
	func update_hud(stats: Player.Stats, level: Progression.Level, quest_text: String,
			clock_text: String, prompt: String, gather_progress: float) -> void:
		_set_width(hp_fill, GameUI.BAR_WIDTH, _fraction(stats.hp, stats.max_hp))
		_set_width(hunger_fill, GameUI.BAR_WIDTH, _fraction(stats.hunger, Player.Stats.MAX_HUNGER))
		_set_width(stamina_fill, GameUI.BAR_WIDTH, _fraction(stats.stamina, Player.Stats.MAX_STAMINA))
		_set_width(xp_fill, GameUI.BAR_WIDTH, level.fraction())
		level_label.text = "Lv %d" % level.level
		quest_label.text = quest_text
		clock_label.text = clock_text
		prompt_label.text = prompt
		gather_bar.visible = gather_progress > 0.0
		_set_width(gather_fill, GameUI.GATHER_WIDTH, clampf(gather_progress, 0.0, 1.0))

	## Shows `text` in the center banner; it hides itself after BANNER_SECONDS.
	func show_banner(text: String) -> void:
		banner.text = text
		banner.visible = true
		_banner_left = GameUI.BANNER_SECONDS

	## Counts the banner down (called by the engine every frame).
	func _process(delta: float) -> void:
		if _banner_left > 0.0:
			_banner_left -= delta
			if _banner_left <= 0.0:
				banner.visible = false

	static func _fraction(value: float, max_value: float) -> float:
		if max_value <= 0.0:
			return 0.0
		return clampf(value / max_value, 0.0, 1.0)

	static func _set_width(fill: ColorRect, max_width: float, fraction: float) -> void:
		fill.size.x = max_width * fraction

	## One bar: dark background with a colored fill on top. Returns
	## [bar: Control, fill: ColorRect].
	static func _make_bar(parent: Control, bar_name: String, pos: Vector2,
			bar_size: Vector2, fill_color: Color) -> Array:
		var bar := Control.new()
		bar.name = bar_name
		bar.position = pos
		bar.size = bar_size
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bg := ColorRect.new()
		bg.name = "Background"
		bg.color = GameUI.COLOR_BAR_BG
		bg.size = bar_size
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_child(bg)
		var fill := ColorRect.new()
		fill.name = "Fill"
		fill.color = fill_color
		fill.size = bar_size
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_child(fill)
		parent.add_child(bar)
		return [bar, fill]

	## A HUD text line with an outline so it stays readable over the world.
	static func _make_label(parent: Control, label_name: String, pos: Vector2,
			label_size: Vector2) -> Label:
		var label := Label.new()
		label.name = label_name
		label.position = pos
		label.size = label_size
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", GameUI.FONT_SIZE)
		label.add_theme_color_override("font_color", GameUI.COLOR_TEXT)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 4)
		parent.add_child(label)
		return label

	## Full-screen red flash shown while the player is hit; hidden by default.
	func _make_vignette() -> Control:
		var root := Control.new()
		root.name = "Vignette"
		root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.visible = false
		var rect := ColorRect.new()
		rect.name = "Red"
		rect.color = GameUI.COLOR_VIGNETTE
		rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(rect)
		return root

	## Centered top banner ("LEVEL UP"), hidden until show_banner().
	func _make_banner() -> Label:
		var label := Label.new()
		label.name = "Banner"
		label.anchor_right = 1.0
		label.offset_top = 80.0
		label.offset_bottom = 120.0
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", GameUI.BANNER_FONT_SIZE)
		label.add_theme_color_override("font_color", GameUI.COLOR_BANNER)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 6)
		label.visible = false
		return label


var hud: Hud


## Builds the HUD under `parent` (usually a CanvasLayer) and returns it.
static func build(parent: Control) -> GameUI:
	var ui := GameUI.new()
	ui.name = "GameUI"
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.hud = Hud.new()
	ui.hud.build()
	ui.add_child(ui.hud)
	parent.add_child(ui)
	return ui


## Refreshes the HUD from the current player stats, level, quest tracker,
## clock, interaction prompt and gather progress.
func update_hud(stats: Player.Stats, level: Progression.Level, quest_text: String,
		clock_text: String, prompt: String, gather_progress: float) -> void:
	hud.update_hud(stats, level, quest_text, clock_text, prompt, gather_progress)


## Shows or hides the red damage vignette.
func set_vignette(shown: bool) -> void:
	hud.vignette.visible = shown


## Shows a short center banner (for example "LEVEL UP"); it hides itself.
func show_banner(text: String) -> void:
	hud.show_banner(text)
