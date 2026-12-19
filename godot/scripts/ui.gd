class_name GameUI
extends Control
## In-game HUD and mobile controls, ported from src/ui.rs: survival bars,
## interaction prompt, clock, level, quest tracker, gather progress,
## damage vignette, level-up banner, the toggleable craft panel and the
## bottom-center hotbar.
##
## Entry point (static factory, chosen over a node method so main.gd can
## build the UI without pre-placing anything in main.tscn):
##   var ui := GameUI.build(canvas_layer)
## then push state with ui.update_hud(...), ui.set_vignette(...),
## ui.show_banner(...), ui.craft_panel.refresh(...) and
## ui.hotbar.refresh(...).
##
## No emoji: the Android default font does not render them.

## Emitted when a dialogue choice button is pressed, with the 0-based index
## of the visible choice (the order DialogueSystem.current() returned).
signal dialogue_choice(index: int)

# Bar geometry, matching the Rust HUD (ui.rs BAR_WIDTH/BAR_HEIGHT/GATHER_WIDTH).
const BAR_WIDTH := 220.0
const BAR_HEIGHT := 14.0
const GATHER_WIDTH := 180.0
const GATHER_HEIGHT := 8.0

## HUD block margins; the device safe-area insets (set_safe_area) are added
## on top of them.
const MARGIN_LEFT := 16.0
const MARGIN_TOP := 16.0
## Height of the top-right Craft button (a full touch target).
const CRAFT_BUTTON_HEIGHT := 48.0
## Smallest touch target on a phone; every interactive control meets it.
const MIN_TOUCH := 44.0

## Design height of the project viewport (720): the safe-area layout budget.
const DESIGN_HEIGHT := 720.0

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
## Semi-transparent backdrop behind the top-left HUD block. Alpha 0.62 keeps
## COLOR_TEXT at WCAG AA (>= 4.5:1) even when the plate sits on white terrain:
## the test compounds plate-over-scene and checks both white and black.
const COLOR_HUD_BG := Color(0.02, 0.02, 0.05, 0.62)

## Craft row colors, matching ui.rs: light-green rows when the recipe is
## craftable and grey rows when it is not.
const COLOR_CRAFT_OK := Color8(205, 240, 185)
const COLOR_CRAFT_OFF := Color8(125, 125, 140)

## Craft panel geometry (ui.rs: 356 wide, 30 per row + header). The header and
## rows are touch-sized and the panel is capped so it ends above the hotbar;
## the rows live in a ScrollContainer because 13 recipes do not fit.
const CRAFT_PANEL_POS := Vector2(16.0, 196.0)
const CRAFT_PANEL_WIDTH := 356.0
const CRAFT_HEADER_HEIGHT := 48.0
const CRAFT_ROW_HEIGHT := 52.0
## Row width leaves room for the vertical scrollbar on the right.
const CRAFT_ROW_WIDTH := 336.0
const CRAFT_ROW_BUTTON_HEIGHT := 48.0
const CRAFT_FONT_SIZE := 18
const CRAFT_PANEL_MAX_HEIGHT := 440.0

## Hotbar geometry (ui.rs SLOT_SIZE/SLOT_GAP/HOTBAR_SLOTS).
const SLOT_SIZE := 44.0
const SLOT_GAP := 4.0
const SLOT_FONT_SIZE := 14
const COUNT_FONT_SIZE := 12
## Distance from the bottom edge to the top of the bar (ui.rs screen.y - 72).
const HOTBAR_BOTTOM_MARGIN := 72.0

const COLOR_SLOT_BG := Color8(20, 20, 28)
const COLOR_SLOT_SELECTED := Color8(90, 78, 34)

## Dialogue card geometry: a bottom-center card above the hotbar, with up to
## four touch-sized choice rows.
const DIALOGUE_WIDTH := 560.0
const DIALOGUE_HEIGHT := 280.0
## Distance from the bottom edge to the card (the hotbar tops out at 116).
const DIALOGUE_BOTTOM_OFFSET := 128.0
const DIALOGUE_MAX_CHOICES := 4
const DIALOGUE_CHOICE_HEIGHT := 44.0
const DIALOGUE_CHOICE_STEP := 48.0
const COLOR_DIALOGUE_BG := Color(0.02, 0.02, 0.05, 0.85)

## Readable on a phone in landscape.
const FONT_SIZE := 18
const BANNER_FONT_SIZE := 32

## The HUD widget tree. Every part that changes at runtime is kept as a
## field so update_hud() can reach it without node-path lookups.
class Hud extends Control:
	## Top-left block holding the bars, clock, level, prompt, gather and
	## quest lines; moved by set_safe_area().
	var panel: Control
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
	## Second tracker line: active contract or companion, plus upgrade tiers.
	var journal_label: Label
	## LIVE overlay line (status, vote tally, last event); hidden while off.
	var live_label: Label
	var vignette: Control
	var gather_bar: Control
	var gather_fill: ColorRect
	var banner: Label

	## Seconds left before the banner hides itself.
	var _banner_left := 0.0
	## Quest/level-up toast (Task 36), separate from the level-up banner.
	var toast: Label
	var _toast_left := 0.0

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

		panel = Control.new()
		panel.name = "Panel"
		panel.position = Vector2(GameUI.MARGIN_LEFT, GameUI.MARGIN_TOP)
		panel.size = Vector2(460.0, 170.0)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(panel)

		# Semi-transparent plate so the bars and text read over any terrain.
		var backdrop := ColorRect.new()
		backdrop.name = "Backdrop"
		backdrop.color = GameUI.COLOR_HUD_BG
		backdrop.size = panel.size
		backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(backdrop)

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
		prompt_label = _make_label(panel, "Prompt", Vector2(0.0, 88.0), Vector2(420.0, 22.0))
		quest_label = _make_label(panel, "Quest", Vector2(0.0, 128.0), Vector2(460.0, 20.0))
		journal_label = _make_label(panel, "Journal", Vector2(0.0, 150.0), Vector2(460.0, 20.0))

		var gather := _make_bar(panel, "GatherBar", Vector2(0.0, 112.0),
				Vector2(GameUI.GATHER_WIDTH, GameUI.GATHER_HEIGHT), GameUI.COLOR_GATHER)
		gather_bar = gather[0]
		gather_fill = gather[1]
		gather_bar.visible = false

		banner = _make_banner()
		add_child(banner)

		toast = _make_toast()
		add_child(toast)

		live_label = _make_live_line()
		add_child(live_label)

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

	## Formats the second tracker line: active contract (priority) or companion,
	## plus the upgrade tiers as a short suffix. Only rewrites the label when the
	## text actually changed (no per-frame churn).
	func update_journal(contract: Dictionary, companion: Dictionary, upgrades: Dictionary) -> void:
		var parts: Array[String] = []
		if not contract.is_empty() and contract.has("title"):
			parts.append("Kontrak: %s (%d/%d)" % [
				str(contract.get("title", "")),
				int(contract.get("progress", 0)),
				int(contract.get("needed", 0)),
			])
		elif not companion.is_empty():
			var name := str(companion.get("name", "Eleri"))
			var affinity := int(companion.get("affinity", 0))
			parts.append("%s: akrab %d" % [name, affinity])
		if not upgrades.is_empty():
			parts.append("Pedang %d | Armor %d" % [
				int(upgrades.get("weapon", 0)),
				int(upgrades.get("armor", 0)),
			])
		var text := " | ".join(parts)
		if journal_label.text != text:
			journal_label.text = text

	## Shows the LIVE overlay line (status, vote tally, last event) and hides
	## it again when there is nothing to show (LIVE mode off).
	func update_live(text: String) -> void:
		live_label.visible = not text.is_empty()
		if live_label.text != text:
			live_label.text = text

	## Shows `text` in the center banner; it hides itself after BANNER_SECONDS.
	func show_banner(text: String) -> void:
		banner.text = text
		banner.visible = true
		_banner_left = GameUI.BANNER_SECONDS

	## Shows a brief quest/level toast near the top of the screen.
	func show_toast(text: String) -> void:
		toast.text = text
		toast.visible = true
		_toast_left = GameUI.BANNER_SECONDS

	## Moves the HUD block and the banner inside the device safe area
	## (insets in UI pixels: x = left, y = top, z = right, w = bottom).
	func set_safe_area(insets: Vector4i) -> void:
		panel.position = Vector2(
			GameUI.MARGIN_LEFT + float(insets.x), GameUI.MARGIN_TOP + float(insets.y))
		banner.offset_top = 80.0 + float(insets.y)
		banner.offset_bottom = 120.0 + float(insets.y)

	## Counts the banner/toast down (called by the engine every frame).
	func _process(delta: float) -> void:
		if _banner_left > 0.0:
			_banner_left -= delta
			if _banner_left <= 0.0:
				banner.visible = false
		if _toast_left > 0.0:
			_toast_left -= delta
			if _toast_left <= 0.0:
				toast.visible = false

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

	## Smaller toast under the banner for quest/level-up notices (Task 36).
	func _make_toast() -> Label:
		var label := Label.new()
		label.name = "Toast"
		label.anchor_right = 1.0
		label.offset_top = 128.0
		label.offset_bottom = 156.0
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", GameUI.FONT_SIZE)
		label.add_theme_color_override("font_color", GameUI.COLOR_TEXT)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 4)
		label.visible = false
		return label

	## Small LIVE status line under the toast (status, vote tally, last event),
	## hidden until LIVE mode is on. Kept out of the top-left block, which has
	## no room left before the craft panel at y=196.
	func _make_live_line() -> Label:
		var label := _make_toast()
		label.name = "Live"
		label.offset_top = 158.0
		label.offset_bottom = 178.0
		return label


## One recipe row: its button, the label drawn over it and the item it crafts.
class CraftRow extends RefCounted:
	var button: Button
	var label: Label
	var output: int


## Toggleable crafting overlay listing every recipe, ported from the Rust
## CraftPanel: a dark panel with one button+label row per recipe. The rows
## are a viewer for the bot; pressing one only emits craft_requested.
class CraftPanel extends Control:
	## Asks the game to craft `item_id` (wired by main.gd).
	signal craft_requested(item_id: int)

	## CraftRow per Inventory.RECIPES entry, in recipe order.
	var rows: Array = []
	## Scrolling view holding the rows; the header stays fixed above it.
	var scroll: ScrollContainer

	## Builds the panel under `parent`; it starts closed.
	func build(parent: Control) -> void:
		name = "CraftPanel"
		position = GameUI.CRAFT_PANEL_POS
		size = Vector2(GameUI.CRAFT_PANEL_WIDTH, GameUI.CRAFT_PANEL_MAX_HEIGHT)
		mouse_filter = Control.MOUSE_FILTER_STOP
		visible = false

		# Textures.ui_panel() always returns a texture (it paints a fallback
		# when no PNG exists), so there is no flat-colour branch.
		var bg := TextureRect.new()
		bg.texture = Textures.ui_panel()
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.stretch_mode = TextureRect.STRETCH_TILE
		bg.name = "Background"
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg)

		var header := Label.new()
		header.name = "Header"
		header.text = "Crafting"
		header.position = Vector2(12.0, 8.0)
		header.size = Vector2(330.0, 32.0)
		header.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		header.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_theme_font_size_override("font_size", GameUI.FONT_SIZE)
		header.add_theme_color_override("font_color", GameUI.COLOR_TEXT)
		add_child(header)

		# The 13 rows are taller than the panel, so they scroll vertically
		# instead of spilling past the screen; the header stays fixed.
		scroll = ScrollContainer.new()
		scroll.name = "Scroll"
		scroll.position = Vector2(0.0, GameUI.CRAFT_HEADER_HEIGHT)
		scroll.size = Vector2(GameUI.CRAFT_PANEL_WIDTH,
				size.y - GameUI.CRAFT_HEADER_HEIGHT)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		add_child(scroll)

		var content := Control.new()
		content.name = "Content"
		content.custom_minimum_size = Vector2(GameUI.CRAFT_PANEL_WIDTH,
				Inventory.RECIPES.size() * GameUI.CRAFT_ROW_HEIGHT)
		scroll.add_child(content)

		for i in Inventory.RECIPES.size():
			var recipe: Inventory.Recipe = Inventory.RECIPES[i]
			var row := CraftRow.new()
			row.output = recipe.output

			var button := Button.new()
			button.name = "Row%d" % i
			button.position = Vector2(4.0, i * GameUI.CRAFT_ROW_HEIGHT)
			button.size = Vector2(GameUI.CRAFT_ROW_WIDTH, GameUI.CRAFT_ROW_BUTTON_HEIGHT)
			button.focus_mode = Control.FOCUS_NONE
			button.mouse_filter = Control.MOUSE_FILTER_STOP
			button.pressed.connect(func() -> void: craft_requested.emit(row.output))

			var label := Label.new()
			label.name = "Text"
			label.position = Vector2(12.0, 12.0)
			label.size = Vector2(312.0, 24.0)
			label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			label.add_theme_font_size_override("font_size", GameUI.CRAFT_FONT_SIZE)
			label.add_theme_color_override("font_color", GameUI.COLOR_CRAFT_OFF)
			label.add_theme_color_override("font_outline_color", Color.BLACK)
			label.add_theme_constant_override("outline_size", 3)
			button.add_child(label)

			content.add_child(button)
			row.button = button
			row.label = label
			rows.append(row)

		parent.add_child(self)

	## Shrinks (or grows) the panel to `available` pixels so it always ends
	## above the hotbar; the scroll view takes the remaining height.
	func fit_height(available: float) -> void:
		size.y = clampf(available, GameUI.CRAFT_HEADER_HEIGHT + 2.0 * GameUI.MIN_TOUCH,
				GameUI.CRAFT_PANEL_MAX_HEIGHT)
		scroll.size.y = size.y - GameUI.CRAFT_HEADER_HEIGHT

	## Opens the panel when closed and closes it when open.
	func toggle() -> void:
		visible = not visible

	func is_open() -> bool:
		return visible

	## Rewrites every row's "Name · cost" label and its availability color.
	func refresh(inv: Inventory, near_workbench: bool, near_campfire: bool) -> void:
		for row in rows:
			var recipe := Inventory.recipe_for(row.output)
			if recipe == null:
				continue
			row.label.text = "%s · %s" % [Inventory.item_name(row.output), recipe.cost_text()]
			var craftable := Inventory.can_craft(recipe, inv, near_workbench, near_campfire)
			row.label.add_theme_color_override("font_color",
					GameUI.COLOR_CRAFT_OK if craftable else GameUI.COLOR_CRAFT_OFF)


## One hotbar slot: its background and the two text lines drawn on it.
class HotbarSlot extends RefCounted:
	var bg: ColorRect
	var label: Label
	var count: Label


## Bottom-center hotbar showing owned tools/placeables, ported from the
## Rust Hotbar. It only displays; selection and use happen in the game.
class Hotbar extends Control:
	## HotbarSlot per slot, left to right.
	var slots: Array = []

	## Builds the 10 slots under `parent`.
	func build(parent: Control) -> void:
		name = "Hotbar"
		anchor_left = 0.5
		anchor_right = 0.5
		anchor_top = 1.0
		anchor_bottom = 1.0
		var width := Inventory.HOTBAR_SLOTS * (GameUI.SLOT_SIZE + GameUI.SLOT_GAP)
		offset_left = -width / 2.0
		offset_right = width / 2.0
		offset_top = -GameUI.HOTBAR_BOTTOM_MARGIN
		offset_bottom = -GameUI.HOTBAR_BOTTOM_MARGIN + GameUI.SLOT_SIZE
		mouse_filter = Control.MOUSE_FILTER_IGNORE

		for i in Inventory.HOTBAR_SLOTS:
			var bg := ColorRect.new()
			bg.name = "Slot%d" % i
			bg.position = Vector2(i * (GameUI.SLOT_SIZE + GameUI.SLOT_GAP), 0.0)
			bg.size = Vector2(GameUI.SLOT_SIZE, GameUI.SLOT_SIZE)
			bg.color = GameUI.COLOR_SLOT_BG
			bg.mouse_filter = Control.MOUSE_FILTER_IGNORE

			var label := _make_slot_label(bg, "Label", Vector2(2.0, 2.0), Vector2(40.0, 22.0),
					GameUI.SLOT_FONT_SIZE, HORIZONTAL_ALIGNMENT_CENTER)
			var count := _make_slot_label(bg, "Count", Vector2(26.0, 24.0), Vector2(18.0, 16.0),
					GameUI.COUNT_FONT_SIZE, HORIZONTAL_ALIGNMENT_RIGHT)

			add_child(bg)
			var slot := HotbarSlot.new()
			slot.bg = bg
			slot.label = label
			slot.count = count
			slots.append(slot)

		parent.add_child(self)

	## Fills every slot from `items` (short labels; counts for placeables)
	## and highlights slot `selected` in dark gold when it holds an item.
	func refresh(items: Array, selected: int, inv: Inventory) -> void:
		for i in slots.size():
			var slot: HotbarSlot = slots[i]
			var item := -1
			if i < items.size():
				item = items[i]
			var has_item := item >= 0
			slot.label.text = Inventory.ITEM_INFO[item]["label"] if has_item else ""
			slot.count.text = str(inv.count(item)) if has_item and Inventory.is_placeable(item) else ""
			var highlighted := i == selected and has_item
			slot.bg.color = GameUI.COLOR_SLOT_SELECTED if highlighted else GameUI.COLOR_SLOT_BG

	## One text line on a slot, outlined so it stays readable.
	static func _make_slot_label(parent: Control, label_name: String, pos: Vector2,
			label_size: Vector2, font_size: int, alignment: int) -> Label:
		var label := Label.new()
		label.name = label_name
		label.position = pos
		label.size = label_size
		label.horizontal_alignment = alignment
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", font_size)
		label.add_theme_color_override("font_color", GameUI.COLOR_TEXT)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 3)
		parent.add_child(label)
		return label


## Bottom-center dialogue card: speaker, line and up to four choice buttons,
## built once and only visible while a dialogue runs. Pressing a choice emits
## choice_pressed; main.gd routes it to Game.dialogue_choose and feeds the next
## view back in. Texts are written only when they change, so an unchanged view
## never triggers a relayout.
class DialogueOverlay extends Control:
	## Emitted with the 0-based index of the pressed visible choice.
	signal choice_pressed(index: int)

	var backdrop: ColorRect
	var speaker_label: Label
	var text_label: Label
	## One button per possible choice; extras are hidden and disabled.
	var choice_buttons: Array[Button] = []

	## Builds the card under `parent`; it starts hidden.
	func build(parent: Control) -> void:
		name = "DialogueOverlay"
		anchor_left = 0.5
		anchor_right = 0.5
		anchor_top = 1.0
		anchor_bottom = 1.0
		offset_left = -GameUI.DIALOGUE_WIDTH / 2.0
		offset_right = GameUI.DIALOGUE_WIDTH / 2.0
		offset_top = -(GameUI.DIALOGUE_BOTTOM_OFFSET + GameUI.DIALOGUE_HEIGHT)
		offset_bottom = -GameUI.DIALOGUE_BOTTOM_OFFSET
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false

		backdrop = ColorRect.new()
		backdrop.name = "Backdrop"
		backdrop.color = GameUI.COLOR_DIALOGUE_BG
		backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(backdrop)

		var inner_width := GameUI.DIALOGUE_WIDTH - 24.0
		speaker_label = _make_label(self, "Speaker", Vector2(12.0, 6.0),
				Vector2(inner_width, 24.0))
		speaker_label.add_theme_color_override("font_color", GameUI.COLOR_BANNER)
		text_label = _make_label(self, "Text", Vector2(12.0, 32.0),
				Vector2(inner_width, 48.0))
		text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

		for i in GameUI.DIALOGUE_MAX_CHOICES:
			var button := Button.new()
			button.name = "Choice%d" % i
			button.position = Vector2(12.0, 88.0 + float(i) * GameUI.DIALOGUE_CHOICE_STEP)
			button.size = Vector2(inner_width, GameUI.DIALOGUE_CHOICE_HEIGHT)
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.focus_mode = Control.FOCUS_NONE
			button.visible = false
			button.disabled = true
			button.pressed.connect(_on_choice_pressed.bind(i))
			add_child(button)
			choice_buttons.append(button)

		parent.add_child(self)

	## Fills the card from a DialogueSystem.current() view and shows it; an
	## empty view counts as the end of the dialogue and hides it.
	func show_view(view: Dictionary) -> void:
		if view.is_empty():
			hide_view()
			return
		visible = true
		var speaker := str(view.get("speaker", ""))
		if speaker_label.text != speaker:
			speaker_label.text = speaker
		var line := str(view.get("text", ""))
		if text_label.text != line:
			text_label.text = line
		var choices: Array = view.get("choices", [])
		for i in choice_buttons.size():
			var button := choice_buttons[i]
			var shown := i < choices.size()
			button.visible = shown
			button.disabled = not shown
			if not shown:
				continue
			var label := str(choices[i].get("text", ""))
			if button.text != label:
				button.text = label

	## Hides the card; the last line stays in the labels so a closing node can
	## still be read.
	func hide_view() -> void:
		visible = false

	## Only a visible, enabled row may ask for a choice.
	func _on_choice_pressed(index: int) -> void:
		if index < 0 or index >= choice_buttons.size():
			return
		var button := choice_buttons[index]
		if not button.visible or button.disabled:
			return
		choice_pressed.emit(index)

	## One text line on the card, outlined so it reads over any scene.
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


const MinimapScript = preload("res://scripts/minimap.gd")

var hud: Hud
var craft_panel: CraftPanel
var hotbar: Hotbar
## Bottom-right world minimap (Task 36).
var minimap: Control
## Top-right "Craft" button that opens and closes the craft panel.
var craft_button: Button
## Bottom-center dialogue card, built once and shown only during a dialogue.
var dialogue_overlay: DialogueOverlay


## Builds the HUD, craft panel, hotbar and Craft button under `parent`
## (usually a CanvasLayer) and returns the UI root.
static func build(parent: Control) -> GameUI:
	var ui := GameUI.new()
	ui.name = "GameUI"
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.hud = Hud.new()
	ui.hud.build()
	ui.add_child(ui.hud)
	ui.hotbar = Hotbar.new()
	ui.hotbar.build(ui)
	ui.minimap = MinimapScript.new()
	ui.minimap.build(ui)
	ui.craft_panel = CraftPanel.new()
	ui.craft_panel.build(ui)
	ui.craft_button = Button.new()
	ui.craft_button.name = "CraftButton"
	ui.craft_button.text = "Craft"
	ui.craft_button.anchor_left = 1.0
	ui.craft_button.anchor_right = 1.0
	ui.craft_button.offset_left = -120.0
	ui.craft_button.offset_right = -16.0
	ui.craft_button.offset_top = GameUI.MARGIN_TOP
	ui.craft_button.offset_bottom = GameUI.MARGIN_TOP + GameUI.CRAFT_BUTTON_HEIGHT
	ui.craft_button.pressed.connect(ui.craft_panel.toggle)
	ui.add_child(ui.craft_button)
	# The dialogue card is built last so it draws above the craft panel.
	ui.dialogue_overlay = DialogueOverlay.new()
	ui.dialogue_overlay.build(ui)
	ui.dialogue_overlay.choice_pressed.connect(
		func(index: int) -> void: ui.dialogue_choice.emit(index))
	parent.add_child(ui)
	return ui


## Refreshes the HUD from the current player stats, level, quest tracker,
## clock, interaction prompt and gather progress.
func update_hud(stats: Player.Stats, level: Progression.Level, quest_text: String,
		clock_text: String, prompt: String, gather_progress: float) -> void:
	hud.update_hud(stats, level, quest_text, clock_text, prompt, gather_progress)


## Shows the top toast (quest/level notices).
func show_toast(text: String) -> void:
	hud.show_toast(text)


## Shows or hides the red damage vignette.
func set_vignette(shown: bool) -> void:
	hud.vignette.visible = shown


## Shows a short center banner (for example "LEVEL UP"); it hides itself.
func show_banner(text: String) -> void:
	hud.show_banner(text)


## Shows the dialogue card for a DialogueSystem.current() view (speaker, text
## and up to four choices).
func show_dialogue(view: Dictionary) -> void:
	dialogue_overlay.show_view(view)


## Hides the dialogue card; the last line stays readable in its labels.
func hide_dialogue() -> void:
	dialogue_overlay.hide_view()


## Keeps the HUD, craft panel/button and hotbar inside the device safe area
## (notch, rounded corners, system bars). Insets are in UI pixels:
## x = left, y = top, z = right, w = bottom. The vignette stays full-screen.
func set_safe_area(insets: Vector4i) -> void:
	hud.set_safe_area(insets)
	craft_panel.position = CRAFT_PANEL_POS + Vector2(float(insets.x), float(insets.y))
	craft_button.offset_top = MARGIN_TOP + float(insets.y)
	craft_button.offset_bottom = MARGIN_TOP + float(insets.y) + CRAFT_BUTTON_HEIGHT
	craft_button.offset_left = -120.0 - float(insets.z)
	craft_button.offset_right = -16.0 - float(insets.z)
	hotbar.offset_top = -(HOTBAR_BOTTOM_MARGIN + float(insets.w))
	hotbar.offset_bottom = -(HOTBAR_BOTTOM_MARGIN + float(insets.w)) + SLOT_SIZE
	# The dialogue card sits above the safe-area-shifted hotbar.
	dialogue_overlay.offset_top = -(DIALOGUE_BOTTOM_OFFSET + DIALOGUE_HEIGHT + float(insets.w))
	dialogue_overlay.offset_bottom = -(DIALOGUE_BOTTOM_OFFSET + float(insets.w))
	minimap.set_safe_area(insets)
	# Keep the open craft panel above the safe-area-shifted hotbar.
	var available := DESIGN_HEIGHT - (CRAFT_PANEL_POS.y + float(insets.y)) \
			- (HOTBAR_BOTTOM_MARGIN + float(insets.w)) - 8.0
	craft_panel.fit_height(available)
