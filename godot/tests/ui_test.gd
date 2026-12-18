extends TestCase
## UI tests: HUD (Task 20), craft panel and hotbar (Task 21). Builds the
## widget trees, checks bar widths, texts, the craft rows with their
## availability colors, the panel toggle and the hotbar slots.
##
## ui.gd is loaded dynamically so a missing class fails these assertions
## instead of breaking the whole runner. Every built tree is freed at the
## end of its test so the run exits without leaked nodes.

const UI_PATH := "res://scripts/ui.gd"

## HUD parts the brief requires on the inner Hud class.
const HUD_PARTS := [
	"hp_bar", "hp_fill", "hunger_bar", "hunger_fill", "stamina_bar", "stamina_fill",
	"xp_bar", "xp_fill", "prompt_label", "clock_label", "level_label", "quest_label",
	"journal_label",
	"vignette", "gather_bar", "gather_fill", "banner",
]


## Loads ui.gd and builds the UI under `parent`, or null when missing.
func _make_ui(parent: Control) -> Control:
	var script: Script = load(UI_PATH)
	if script == null:
		return null
	return script.build(parent)


## Frees the UI tree created by _make_ui so nothing leaks at exit.
func _free_ui(parent: Control) -> void:
	parent.free()


## A stats/level pair with all bars at half, for compact update tests.
func _half_stats() -> Player.Stats:
	var stats := Player.Stats.new()
	stats.hp = 50.0
	stats.hunger = 50.0
	stats.stamina = 50.0
	return stats


func _half_level() -> Progression.Level:
	var level := Progression.Level.new()
	level.xp = level.xp_to_next(level.level) * 0.5
	return level


func test_build_adds_full_hud_to_parent() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	check_eq(ui.get_parent(), parent, "build() adds the UI under the given parent")
	check_eq(ui.anchor_right, 1.0, "UI spans the whole screen horizontally")
	check_eq(ui.anchor_bottom, 1.0, "UI spans the whole screen vertically")
	check_eq(ui.mouse_filter, Control.MOUSE_FILTER_IGNORE,
			"HUD must not swallow touches meant for the game")
	var hud = ui.hud
	check(hud != null, "GameUI exposes the Hud")
	if hud != null:
		for part in HUD_PARTS:
			check(hud.get(part) != null, "Hud must have %s" % part)
		check_eq(hud.hp_bar.size, Vector2(220, 14), "HP bar is 220x14")
		check_eq(hud.hunger_bar.size, Vector2(220, 14), "hunger bar is 220x14")
		check_eq(hud.stamina_bar.size, Vector2(220, 14), "stamina bar is 220x14")
		check_eq(hud.xp_bar.size, Vector2(220, 14), "XP bar is 220x14")
		check_eq(hud.gather_bar.size.x, 180.0, "gather bar is 180 wide")
		check(not hud.vignette.visible, "vignette is hidden by default")
		check(not hud.banner.visible, "banner is hidden by default")
		check(not hud.gather_bar.visible, "gather bar is hidden by default")
		check_eq(hud.vignette.mouse_filter, Control.MOUSE_FILTER_IGNORE,
				"vignette must not swallow touches")
	_free_ui(parent)


func test_bar_widths_follow_fractions() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var stats := _half_stats()
	stats.stamina = 75.0
	ui.update_hud(stats, _half_level(), "", "", "", 0.0)
	check_almost(ui.hud.hp_fill.size.x, 110.0, 0.01, "HP fill = hp/max_hp * 220")
	check_almost(ui.hud.hunger_fill.size.x, 110.0, 0.01, "hunger fill = hunger/max * 220")
	check_almost(ui.hud.stamina_fill.size.x, 165.0, 0.01, "stamina fill = stamina/max * 220")
	check_almost(ui.hud.xp_fill.size.x, 110.0, 0.01, "XP fill = level fraction * 220")
	_free_ui(parent)


func test_bar_widths_clamp_to_range() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var stats := Player.Stats.new()
	stats.hp = 1000.0
	ui.update_hud(stats, _half_level(), "", "", "", 0.0)
	check_almost(ui.hud.hp_fill.size.x, 220.0, 0.01, "over-full HP clamps to 220")
	stats.hp = -5.0
	ui.update_hud(stats, _half_level(), "", "", "", 0.0)
	check_almost(ui.hud.hp_fill.size.x, 0.0, 0.01, "negative HP clamps to 0")
	_free_ui(parent)


func test_texts_update() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var level := _half_level()
	ui.update_hud(_half_stats(), level, "Langkah Pertama: 3/8", "Hari 2 - Malam", "E ambil kayu", 0.0)
	check_eq(ui.hud.quest_label.text, "Langkah Pertama: 3/8", "quest tracker text")
	check_eq(ui.hud.clock_label.text, "Hari 2 - Malam", "clock text")
	check_eq(ui.hud.prompt_label.text, "E ambil kayu", "prompt text")
	check_eq(ui.hud.level_label.text, "Lv 1", "level text")
	level.level = 3
	ui.update_hud(_half_stats(), level, "", "", "", 0.0)
	check_eq(ui.hud.level_label.text, "Lv 3", "level text follows the level")
	_free_ui(parent)


func test_gather_bar_visibility_and_width() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var stats := _half_stats()
	var level := _half_level()
	ui.update_hud(stats, level, "", "", "", 0.0)
	check(not ui.hud.gather_bar.visible, "no gather progress hides the bar")
	ui.update_hud(stats, level, "", "", "", 0.5)
	check(ui.hud.gather_bar.visible, "gathering shows the bar")
	check_almost(ui.hud.gather_fill.size.x, 90.0, 0.01, "gather fill = progress * 180")
	ui.update_hud(stats, level, "", "", "", 1.5)
	check_almost(ui.hud.gather_fill.size.x, 180.0, 0.01, "gather progress clamps to 180")
	_free_ui(parent)


func test_vignette_toggles() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	ui.set_vignette(true)
	check(ui.hud.vignette.visible, "set_vignette(true) shows the red vignette")
	ui.set_vignette(false)
	check(not ui.hud.vignette.visible, "set_vignette(false) hides it again")
	_free_ui(parent)


func test_banner_shows_then_expires() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	ui.show_banner("LEVEL UP")
	check(ui.hud.banner.visible, "banner shows")
	check_eq(ui.hud.banner.text, "LEVEL UP", "banner carries its text")
	ui.hud._process(0.1)
	check(ui.hud.banner.visible, "banner stays for a moment")
	ui.hud._process(10.0)
	check(not ui.hud.banner.visible, "banner hides itself after its time")
	_free_ui(parent)


func test_labels_have_no_emoji() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	ui.update_hud(_half_stats(), _half_level(), "Langkah Pertama: 3/8",
			"Hari 2 - Malam", "E ambil kayu", 0.5)
	ui.show_banner("LEVEL UP")
	var inv := _inv([[Inventory.ItemId.AXE, 1], [Inventory.ItemId.CAMPFIRE, 3]])
	if ui.get("craft_panel") != null:
		ui.craft_panel.refresh(inv, true, true)
	if ui.get("hotbar") != null:
		ui.hotbar.refresh(Inventory.hotbar_items(inv), 0, inv)
	var labels: Array = ui.find_children("*", "Label", true, false)
	check(labels.size() >= 5, "UI labels are discoverable (got %d)" % labels.size())
	for node in labels:
		var text: String = node.text
		for i in text.length():
			var code := text.unicode_at(i)
			var emoji := (code >= 0x1F000 and code <= 0x1FAFF) \
					or (code >= 0x2600 and code <= 0x27BF) \
					or (code >= 0xFE00 and code <= 0xFE0F)
			check(not emoji, "no emoji in UI text %s (U+%X)" % [text, code])
	_free_ui(parent)


# ---------------------------------------------------------------------------
# Craft panel + hotbar (Task 21)
# ---------------------------------------------------------------------------


## Builds an inventory from [[id, n], ...] pairs.
func _inv(entries: Array) -> Inventory:
	var inv := Inventory.new()
	for entry in entries:
		inv.add(entry[0], entry[1])
	return inv


## The craft row that produces `item_id`, or null.
func _row_for(panel, item_id: int):
	for row in panel.rows:
		if row.output == item_id:
			return row
	return null


## Font color of a craft row's label (the availability color).
func _row_color(panel, item_id: int) -> Color:
	return _row_for(panel, item_id).label.get_theme_color("font_color")


func test_craft_panel_lists_every_recipe() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var panel = ui.get("craft_panel")
	check(panel != null, "GameUI must expose the CraftPanel")
	if panel == null:
		_free_ui(parent)
		return
	check(not panel.is_open(), "craft panel starts closed")
	check(not panel.visible, "closed craft panel is hidden")
	check_eq(panel.rows.size(), Inventory.RECIPES.size(), "one row per recipe")
	check_eq(panel.rows.size(), 13, "13 recipes")
	for i in Inventory.RECIPES.size():
		var recipe: Inventory.Recipe = Inventory.RECIPES[i]
		var row = panel.rows[i]
		check(row.button is Button, "row %d has a Button" % i)
		check(row.label is Label, "row %d has a Label" % i)
		check_eq(row.output, recipe.output, "row %d crafts recipe %d" % [i, i])
	_free_ui(parent)


func test_craft_panel_labels_and_colors() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var panel = ui.get("craft_panel")
	check(panel != null, "GameUI must expose the CraftPanel")
	if panel == null:
		_free_ui(parent)
		return
	var green := Color8(205, 240, 185)
	var grey := Color8(125, 125, 140)

	# 3 wood is enough for the axe and the floor, nothing else.
	panel.refresh(_inv([[Inventory.ItemId.WOOD, 3]]), false, false)
	var axe = _row_for(panel, Inventory.ItemId.AXE)
	check_eq(axe.label.text, "Kapak · 3 Kayu", "axe row reads 'name · cost'")
	check_eq(_row_color(panel, Inventory.ItemId.AXE), green, "craftable row is light green")
	check_eq(_row_color(panel, Inventory.ItemId.FLOOR), green, "affordable floor is green")
	check_eq(_row_color(panel, Inventory.ItemId.WALL), grey, "wall needs 4 wood, so it is grey")
	var pickaxe = _row_for(panel, Inventory.ItemId.PICKAXE)
	check_eq(pickaxe.label.text, "Beliung · 3 Kayu + 2 Batu",
			"row label lists every ingredient")
	check_eq(_row_color(panel, Inventory.ItemId.PICKAXE), grey, "missing materials row is grey")

	# Plenty of materials, but no station nearby: station recipes stay grey.
	var rich := _inv([[Inventory.ItemId.WOOD, 10], [Inventory.ItemId.STONE, 10],
			[Inventory.ItemId.FIBER, 10], [Inventory.ItemId.ESSENCE, 3],
			[Inventory.ItemId.BERRY, 3]])
	panel.refresh(rich, false, false)
	check_eq(_row_color(panel, Inventory.ItemId.SPEAR), grey, "spear needs a workbench nearby")
	check_eq(_row_color(panel, Inventory.ItemId.LANTERN), grey, "lantern needs a workbench nearby")
	check_eq(_row_color(panel, Inventory.ItemId.STEW), grey, "stew needs a campfire nearby")
	check_eq(_row_color(panel, Inventory.ItemId.AXE), green, "station-free recipe stays green")

	# With both stations everything is craftable.
	panel.refresh(rich, true, true)
	for recipe in Inventory.RECIPES:
		check_eq(_row_color(panel, recipe.output), green,
				"%s row turns green when craftable" % Inventory.item_name(recipe.output))
	_free_ui(parent)


func test_craft_panel_toggles() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var panel = ui.get("craft_panel")
	check(panel != null, "GameUI must expose the CraftPanel")
	if panel == null:
		_free_ui(parent)
		return
	panel.toggle()
	check(panel.is_open(), "toggle opens the panel")
	check(panel.visible, "open panel is visible")
	panel.toggle()
	check(not panel.is_open(), "toggle closes it again")
	check(not panel.visible, "closed panel is hidden")
	var craft_button = ui.get("craft_button")
	check(craft_button != null, "GameUI exposes the Craft button")
	if craft_button != null:
		check_eq(craft_button.text, "Craft", "the button is labelled Craft")
		craft_button.pressed.emit()
		check(panel.is_open(), "the Craft button opens the panel")
		craft_button.pressed.emit()
		check(not panel.is_open(), "the Craft button closes it again")
	_free_ui(parent)


func test_craft_panel_background_uses_hd_texture() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var panel = ui.get("craft_panel")
	check(panel != null, "GameUI must expose the CraftPanel")
	if panel != null:
		var bg = panel.get_node("Background")
		check(bg is TextureRect, "craft panel background must be a TextureRect")
		if bg is TextureRect:
			check_eq(bg.texture, Textures.ui_panel(), "craft panel background texture")
	_free_ui(parent)


func test_craft_panel_emits_craft_requested() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var panel = ui.get("craft_panel")
	check(panel != null, "GameUI must expose the CraftPanel")
	if panel == null:
		_free_ui(parent)
		return
	var requested: Array = []
	panel.craft_requested.connect(func(item_id: int) -> void: requested.append(item_id))
	_row_for(panel, Inventory.ItemId.WALL).button.pressed.emit()
	check_eq(requested, [Inventory.ItemId.WALL], "pressing a row asks for its item")
	panel.rows[0].button.pressed.emit()
	check_eq(requested, [Inventory.ItemId.WALL, Inventory.RECIPES[0].output],
			"every row maps to its recipe")
	_free_ui(parent)


func test_hotbar_has_ten_slots() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var hotbar = ui.get("hotbar")
	check(hotbar != null, "GameUI must expose the Hotbar")
	if hotbar == null:
		_free_ui(parent)
		return
	check_eq(hotbar.slots.size(), 10, "10 hotbar slots")
	check_eq(hotbar.size, Vector2(480, 44), "hotbar is 10 slots of 44 plus 4 px gaps wide")
	check_eq(hotbar.anchor_left, 0.5, "hotbar is centered horizontally")
	check_eq(hotbar.anchor_right, 0.5, "hotbar is centered horizontally")
	check_eq(hotbar.anchor_top, 1.0, "hotbar sits on the bottom edge")
	check_eq(hotbar.anchor_bottom, 1.0, "hotbar sits on the bottom edge")
	check_almost(hotbar.offset_left, -240.0, 0.01, "hotbar starts half its width left of center")
	check_almost(hotbar.offset_top, -72.0, 0.01, "hotbar is 72 px above the bottom edge")
	for i in 10:
		var slot = hotbar.slots[i]
		check_eq(slot.bg.size, Vector2(44, 44), "slot %d is 44x44" % i)
		check_almost(slot.bg.position.x, i * 48.0, 0.01, "slot %d leaves a 4 px gap" % i)
		check_eq(slot.bg.position.y, 0.0, "slots share one row")
	_free_ui(parent)


func test_hotbar_refresh_fills_slots_in_order() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var hotbar = ui.get("hotbar")
	check(hotbar != null, "GameUI must expose the Hotbar")
	if hotbar == null:
		_free_ui(parent)
		return
	var inv := _inv([[Inventory.ItemId.AXE, 1], [Inventory.ItemId.SWORD, 1],
			[Inventory.ItemId.CAMPFIRE, 3]])
	var items := Inventory.hotbar_items(inv)
	check_eq(items, [Inventory.ItemId.AXE, Inventory.ItemId.SWORD,
			Inventory.ItemId.CAMPFIRE], "hotbar order is axe, sword, campfire")
	hotbar.refresh(items, 0, inv)
	check_eq(hotbar.slots[0].label.text, "Kapak", "first slot shows the axe")
	check_eq(hotbar.slots[1].label.text, "Pedang", "second slot shows the sword")
	check_eq(hotbar.slots[2].label.text, "Api", "placeable uses its short label")
	check_eq(hotbar.slots[0].count.text, "", "tools show no count")
	check_eq(hotbar.slots[2].count.text, "3", "placeables show their count")
	for i in range(3, 10):
		check_eq(hotbar.slots[i].label.text, "", "slot %d stays empty" % i)
	hotbar.refresh([Inventory.ItemId.AXE], 0, inv)
	check_eq(hotbar.slots[1].label.text, "", "stale slot content is cleared")
	check_eq(hotbar.slots[2].count.text, "", "stale counts are cleared")
	_free_ui(parent)


func test_hotbar_selection_highlight() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var hotbar = ui.get("hotbar")
	check(hotbar != null, "GameUI must expose the Hotbar")
	if hotbar == null:
		_free_ui(parent)
		return
	var inv := _inv([[Inventory.ItemId.AXE, 1], [Inventory.ItemId.CAMPFIRE, 2]])
	var items := Inventory.hotbar_items(inv)
	var gold := Color8(90, 78, 34)
	var normal := Color8(20, 20, 28)
	hotbar.refresh(items, 1, inv)
	check_eq(hotbar.slots[1].bg.color, gold, "selected slot is dark gold")
	check_eq(hotbar.slots[0].bg.color, normal, "unselected slot keeps its dark background")
	hotbar.refresh(items, 0, inv)
	check_eq(hotbar.slots[0].bg.color, gold, "selection moves")
	check_eq(hotbar.slots[1].bg.color, normal, "old selection loses the highlight")
	hotbar.refresh(items, 7, inv)
	check_eq(hotbar.slots[7].bg.color, normal, "an empty selected slot is not highlighted")
	_free_ui(parent)


func test_safe_area_moves_hud_craft_and_hotbar() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	check(ui.has_method("set_safe_area"), "GameUI must expose set_safe_area")
	if not ui.has_method("set_safe_area"):
		_free_ui(parent)
		return
	ui.set_safe_area(Vector4i(60, 10, 20, 30))
	check_eq(ui.hud.panel.position, Vector2(76.0, 26.0),
			"HUD block moves inside the top-left inset")
	check_eq(ui.craft_panel.position, GameUI.CRAFT_PANEL_POS + Vector2(60.0, 10.0),
			"craft panel follows the same inset")
	check_almost(ui.craft_button.offset_top, 26.0, 0.01, "craft button clears the top inset")
	check_almost(ui.craft_button.offset_right, -36.0, 0.01, "craft button clears the right inset")
	check_almost(ui.hotbar.offset_top, -102.0, 0.01, "hotbar clears the bottom inset")
	check_almost(ui.hotbar.offset_bottom, -58.0, 0.01, "hotbar keeps its 44 px height")
	ui.set_safe_area(Vector4i.ZERO)
	check_eq(ui.hud.panel.position, Vector2(16.0, 16.0),
			"zero insets restore the base margins")
	_free_ui(parent)


# ---------------------------------------------------------------------------
# Task 36: quest toast and minimap
# ---------------------------------------------------------------------------


func test_toast_shows_then_expires() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var toast = ui.hud.get("toast")
	check(toast != null, "the HUD has a quest/level toast banner")
	if toast == null:
		_free_ui(parent)
		return
	check(not toast.visible, "the toast is hidden by default")
	ui.show_toast("Quest selesai: Langkah Pertama")
	check(toast.visible, "show_toast shows it")
	check_eq(toast.text, "Quest selesai: Langkah Pertama", "the toast carries its text")
	ui.hud._process(0.1)
	check(toast.visible, "the toast stays for a moment")
	ui.hud._process(10.0)
	check(not toast.visible, "the toast hides itself after its time")
	_free_ui(parent)


func test_minimap_is_built_and_toggleable() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var map = ui.get("minimap")
	check(map != null, "GameUI exposes the minimap")
	if map != null:
		check(map.get_script() == load("res://scripts/minimap.gd"),
			"the corner widget is the Minimap class")
		check(map.visible, "the minimap is visible by default")
		map.toggle()
		check(not map.visible, "the minimap can be hidden")
		map.toggle()
		check(map.visible, "and shown again")
	_free_ui(parent)

# ---------------------------------------------------------------------------
# Journal tracker line (contracts / companion / upgrades)
# ---------------------------------------------------------------------------

## A journal entry as ContractSystem.journal() would shape it.
func _contract(active: bool, progress: int = 0, needed: int = 5) -> Dictionary:
	return {
		"id": "bayangan_keling",
		"title": "Bayangan di Jembatan Keling",
		"progress": progress,
		"needed": needed,
		"active": active,
	}

## A companion summary as CompanionSystem.summary() would shape it.
func _companion(affinity: float) -> Dictionary:
	return {"name": "Eleri", "affinity": affinity, "stage": 0, "following": true, "romanced": false}

func test_journal_contract_line() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	ui.hud.update_journal(_contract(true, 2, 5), {}, {})
	check_eq(ui.hud.journal_label.text, "Kontrak: Bayangan di Jembatan Keling (2/5)",
			"active contract shows title and progress")
	_free_ui(parent)

func test_journal_companion_fallback() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	ui.hud.update_journal({}, _companion(42.0), {})
	check_eq(ui.hud.journal_label.text, "Eleri: akrab 42", "no contract shows the companion line")
	_free_ui(parent)

func test_journal_contract_beats_companion() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	ui.hud.update_journal(_contract(true, 1, 4), _companion(42.0), {})
	check(ui.hud.journal_label.text.begins_with("Kontrak:"),
			"the active contract has priority over the companion")
	_free_ui(parent)

func test_journal_upgrade_suffix() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var upgrades := {"weapon": 2, "armor": 1}
	ui.hud.update_journal({}, {}, upgrades)
	check_eq(ui.hud.journal_label.text, "Pedang 2 | Armor 1", "upgrades-only line")
	ui.hud.update_journal(_contract(true, 0, 2), _companion(10.0), upgrades)
	check_eq(ui.hud.journal_label.text, "Kontrak: Bayangan di Jembatan Keling (0/2) | Pedang 2 | Armor 1",
			"the upgrades are a suffix after the contract")
	_free_ui(parent)

func test_journal_empty_state() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	ui.hud.update_journal(_contract(true, 1, 3), _companion(5.0), {"weapon": 1, "armor": 1})
	ui.hud.update_journal({}, {}, {})
	check_eq(ui.hud.journal_label.text, "", "nothing active clears the line")
	_free_ui(parent)

## Label that counts every text assignment, to prove the equality guard.
class CountingLabel extends Label:
	var writes := 0

	func _set(property: StringName, value: Variant) -> bool:
		if property == &"text":
			writes += 1
		return false

func test_journal_skips_identical_updates() -> void:
	var parent := Control.new()
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var counter := CountingLabel.new()
	ui.hud.journal_label = counter
	var contract := _contract(true, 3, 5)
	var companion := _companion(20.0)
	var upgrades := {"weapon": 1, "armor": 0}
	ui.hud.update_journal(contract, companion, upgrades)
	check_eq(counter.writes, 1, "the first update writes the label")
	ui.hud.update_journal(contract, companion, upgrades)
	check_eq(counter.writes, 1, "an identical update does not rewrite the label")
	ui.hud.update_journal(contract, companion, {"weapon": 2, "armor": 0})
	check_eq(counter.writes, 2, "a changed update writes again")
	check_eq(counter.text, "Kontrak: Bayangan di Jembatan Keling (3/5) | Pedang 2 | Armor 0",
			"the rewritten line carries the new suffix")
	counter.free()
	_free_ui(parent)


# ---------------------------------------------------------------------------
# Dialogue overlay
# ---------------------------------------------------------------------------


## A DialogueSystem.current() view with one choice per `choices` entry.
func _dialogue_view(speaker: String, text: String, choices: Array) -> Dictionary:
	var list: Array = []
	for choice_text in choices:
		list.append({"text": choice_text, "next": ""})
	return {"speaker": speaker, "text": text, "choices": list}


func test_dialogue_overlay_builds_hidden_and_touch_sized() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var overlay = ui.get("dialogue_overlay")
	check(overlay != null, "GameUI must expose the dialogue overlay")
	if overlay == null:
		_free_ui(parent)
		return
	check(not overlay.visible, "the dialogue overlay starts hidden")
	check(overlay.speaker_label is Label, "the card has a speaker label")
	check(overlay.text_label is Label, "the card has a text label")
	check_eq(overlay.choice_buttons.size(), 4, "up to four choice buttons")
	for i in overlay.choice_buttons.size():
		var button: Button = overlay.choice_buttons[i]
		check(button is Button, "choice %d is a Button" % i)
		check(not button.visible, "choice %d starts hidden" % i)
		check(button.disabled, "choice %d starts disabled" % i)
		check(button.size.y >= 44.0, "choice %d is a touch target" % i)
	_free_ui(parent)


func test_show_dialogue_fills_the_card() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	ui.show_dialogue(_dialogue_view("Eleri", "Ada yang ingin kau tanyakan?",
			["Apa kabar?", "Ceritakan soal bayangan."]))
	var overlay = ui.dialogue_overlay
	check(overlay.visible, "show_dialogue shows the card")
	check_eq(overlay.speaker_label.text, "Eleri", "the speaker is filled")
	check_eq(overlay.text_label.text, "Ada yang ingin kau tanyakan?", "the line is filled")
	check(overlay.choice_buttons[0].visible and not overlay.choice_buttons[0].disabled,
			"the first choice is pressable")
	check_eq(overlay.choice_buttons[0].text, "Apa kabar?", "the first choice carries its text")
	check_eq(overlay.choice_buttons[1].text, "Ceritakan soal bayangan.",
			"the second choice carries its text")
	check(not overlay.choice_buttons[2].visible, "unused choice buttons stay hidden")
	# A shorter node hides the rows the previous one left visible.
	ui.show_dialogue(_dialogue_view("Eleri", "Hati-hati di luar.", ["Sampai jumpa."]))
	check_eq(overlay.text_label.text, "Hati-hati di luar.", "the line is replaced")
	check(not overlay.choice_buttons[1].visible, "stale choice rows are hidden")
	check(overlay.choice_buttons[1].disabled, "hidden choice rows are disabled")
	# An empty view means the dialogue is over.
	ui.show_dialogue({})
	check(not overlay.visible, "an empty view hides the card")
	_free_ui(parent)


func test_dialogue_choice_buttons_emit_the_signal() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var picked: Array = []
	ui.dialogue_choice.connect(func(index: int) -> void: picked.append(index))
	ui.show_dialogue(_dialogue_view("Eleri", "Pilih.", ["Satu", "Dua", "Tiga"]))
	ui.dialogue_overlay.choice_buttons[1].pressed.emit()
	check_eq(picked, [1], "pressing choice 1 emits index 1")
	ui.dialogue_overlay.choice_buttons[2].pressed.emit()
	check_eq(picked, [1, 2], "each visible button maps to its index")
	ui.dialogue_overlay.choice_buttons[3].pressed.emit()
	check_eq(picked, [1, 2], "a hidden choice button emits nothing")
	_free_ui(parent)


func test_dialogue_keeps_text_when_hidden_and_skips_identical_rewrites() -> void:
	var parent := Control.new()
	parent.size = Vector2(1280, 720)
	var ui := _make_ui(parent)
	check(ui != null, "ui.gd must exist and expose a static build(parent)")
	if ui == null:
		_free_ui(parent)
		return
	var view := _dialogue_view("Eleri", "Aku di sini bila kau butuh.", ["Baik."])
	var counter := CountingLabel.new()
	ui.dialogue_overlay.text_label = counter
	ui.show_dialogue(view)
	check_eq(counter.writes, 1, "the first view writes the line")
	ui.show_dialogue(view)
	check_eq(counter.writes, 1, "an identical view does not rewrite the line")
	ui.hide_dialogue()
	check(not ui.dialogue_overlay.visible, "hide_dialogue hides the card")
	check_eq(counter.text, "Aku di sini bila kau butuh.", "hiding keeps the last line")
	ui.show_dialogue(view)
	check(ui.dialogue_overlay.visible, "the same view shows the card again")
	check_eq(counter.writes, 1, "re-showing unchanged text does not rewrite it")
	counter.free()
	_free_ui(parent)
