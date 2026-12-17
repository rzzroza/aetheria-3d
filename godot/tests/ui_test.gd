extends TestCase
## HUD UI tests (Task 20): builds the HUD tree, bar widths follow the
## survival fractions, texts update, gather bar, vignette and banner.
##
## ui.gd is loaded dynamically so a missing class fails these assertions
## instead of breaking the whole runner. Every built tree is freed at the
## end of its test so the run exits without leaked nodes.

const UI_PATH := "res://scripts/ui.gd"

## HUD parts the brief requires on the inner Hud class.
const HUD_PARTS := [
	"hp_bar", "hp_fill", "hunger_bar", "hunger_fill", "stamina_bar", "stamina_fill",
	"xp_bar", "xp_fill", "prompt_label", "clock_label", "level_label", "quest_label",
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
	var labels: Array = ui.hud.find_children("*", "Label", true, false)
	check(labels.size() >= 5, "HUD labels are discoverable (got %d)" % labels.size())
	for node in labels:
		var text: String = node.text
		for i in text.length():
			var code := text.unicode_at(i)
			var emoji := (code >= 0x1F000 and code <= 0x1FAFF) \
					or (code >= 0x2600 and code <= 0x27BF) \
					or (code >= 0xFE00 and code <= 0xFE0F)
			check(not emoji, "no emoji in HUD text %s (U+%X)" % [text, code])
	_free_ui(parent)
