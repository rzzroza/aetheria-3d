extends TestCase
## Mobile UI polish tests (Task 33): touch-sized controls, non-overlapping HUD
## blocks at 16:9 and 20:9, safe-area bounds, a scrollable craft panel and a
## semi-transparent HUD backdrop. Layout rects are computed from the real
## controls' anchors/offsets against a headless viewport size.

const UI_PATH := "res://scripts/ui.gd"
const MAIN_PATH := "res://scripts/main.gd"

const SCREEN_16_9 := Vector2(1280.0, 720.0)
## 20:9 phone in landscape: canvas_items + expand keeps the 720 design height
## and widens the logical viewport to 1600.
const SCREEN_20_9 := Vector2(1600.0, 720.0)

## The smallest comfortable touch target: 44 px (the brief's 48 is the ideal,
## 44 the hard floor on phones).
const MIN_TOUCH := 44.0


## Builds the UI under a Control of `screen` size: [parent, ui].
func _build(screen: Vector2) -> Array:
	var parent := Control.new()
	parent.size = screen
	var script: Script = load(UI_PATH)
	if script == null:
		return [parent, null]
	return [parent, script.build(parent)]


## Layout rect of `control` from its anchors/offsets against `parent_size`,
## the same math Control uses when the window is resized.
func _rect(control: Control, parent_size: Vector2) -> Rect2:
	var left := control.anchor_left * parent_size.x + control.offset_left
	var top := control.anchor_top * parent_size.y + control.offset_top
	var right := control.anchor_right * parent_size.x + control.offset_right
	var bottom := control.anchor_bottom * parent_size.y + control.offset_bottom
	return Rect2(left, top, right - left, bottom - top)


func test_every_button_is_touch_sized() -> void:
	for screen in [SCREEN_16_9, SCREEN_20_9]:
		var built := _build(screen)
		var parent: Control = built[0]
		var ui = built[1]
		check(ui != null, "ui.gd must build")
		if ui == null:
			parent.free()
			continue
		var buttons: Array = ui.find_children("*", "Button", true, false)
		check(buttons.size() >= 14,
			"the craft button and every craft row are buttons (got %d)" % buttons.size())
		for button in buttons:
			check(button.size.x >= MIN_TOUCH,
				"button %s is at least %d px wide (got %.1f)" % [button.name, MIN_TOUCH, button.size.x])
			check(button.size.y >= MIN_TOUCH,
				"button %s is at least %d px tall (got %.1f)" % [button.name, MIN_TOUCH, button.size.y])
		parent.free()


func test_hud_blocks_do_not_overlap() -> void:
	for screen in [SCREEN_16_9, SCREEN_20_9]:
		var built := _build(screen)
		var parent: Control = built[0]
		var ui = built[1]
		check(ui != null, "ui.gd must build")
		if ui == null:
			parent.free()
			continue
		ui.craft_panel.toggle()  # the open panel is part of the visible HUD
		var screen_rect := Rect2(Vector2.ZERO, screen)
		var blocks := {
			"hud panel": _rect(ui.hud.panel, screen),
			"craft button": _rect(ui.craft_button, screen),
			"hotbar": _rect(ui.hotbar, screen),
			"craft panel": Rect2(ui.craft_panel.position, ui.craft_panel.size),
		}
		var minimap = ui.get("minimap")
		check(minimap != null, "the UI has a minimap (ui.gd must build it)")
		if minimap != null:
			blocks["minimap"] = _rect(minimap, screen)
		for name in blocks:
			check(screen_rect.encloses(blocks[name]),
				"%s stays on screen at %s" % [name, screen])
		var names: Array = blocks.keys()
		for i in names.size():
			for j in range(i + 1, names.size()):
				var a: String = names[i]
				var b: String = names[j]
				check(not blocks[a].intersects(blocks[b]),
					"%s must not overlap %s at %s" % [a, b, screen])
		parent.free()


func test_hud_has_a_semi_transparent_backdrop() -> void:
	var built := _build(SCREEN_16_9)
	var parent: Control = built[0]
	var ui = built[1]
	check(ui != null, "ui.gd must build")
	if ui == null:
		parent.free()
		return
	var backdrop := ui.hud.panel.get_node_or_null("Backdrop") as ColorRect
	check(backdrop != null, "the HUD block has a backdrop")
	if backdrop != null:
		check(backdrop.color.a > 0.0 and backdrop.color.a < 1.0,
			"the backdrop is semi-transparent (alpha %.2f)" % backdrop.color.a)
		check_eq(backdrop.size, ui.hud.panel.size, "the backdrop covers the HUD block")
	parent.free()


## WCAG relative luminance of an sRGB color (alpha ignored).
func _luminance(color: Color) -> float:
	var channels := [color.r, color.g, color.b]
	var linear := []
	for c in channels:
		linear.append(c / 12.92 if c <= 0.03928 else pow((c + 0.055) / 1.055, 2.4))
	return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


## WCAG contrast ratio between two opaque colors.
func _contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


## `fg` (with alpha) composited over the opaque `bg`, in sRGB.
func _over(fg: Color, bg: Color) -> Color:
	return Color(
		fg.r * fg.a + bg.r * (1.0 - fg.a),
		fg.g * fg.a + bg.g * (1.0 - fg.a),
		fg.b * fg.a + bg.b * (1.0 - fg.a),
		1.0)


func test_hud_text_meets_wcag_aa_over_worst_case_scene() -> void:
	# 18 px normal text is not "large" per WCAG, so AA needs 4.5:1. The HUD
	# text sits on the semi-transparent plate, which can sit on any scene
	# brightness - white and black are the worst cases.
	var text := GameUI.COLOR_TEXT
	var plate := GameUI.COLOR_HUD_BG
	for pair in [["white", Color.WHITE], ["black", Color.BLACK]]:
		var bg := _over(plate, pair[1])
		var ratio := _contrast(text, bg)
		check(ratio >= 4.5,
			"HUD text over %s is %.2f:1, WCAG AA needs 4.5:1" % [pair[0], ratio])


func test_craft_panel_scrolls_instead_of_overflowing() -> void:
	for screen in [SCREEN_16_9, SCREEN_20_9]:
		var built := _build(screen)
		var parent: Control = built[0]
		var ui = built[1]
		check(ui != null, "ui.gd must build")
		if ui == null:
			parent.free()
			continue
		var panel = ui.craft_panel
		var scroll := panel.get("scroll") as ScrollContainer
		check(scroll != null, "the craft panel has a ScrollContainer")
		if scroll != null:
			check(scroll.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED,
				"vertical scrolling is enabled")
			check(scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED,
				"rows never need horizontal scrolling")
			var content_height: float = Inventory.RECIPES.size() * GameUI.CRAFT_ROW_HEIGHT
			check(content_height > scroll.size.y,
				"all recipe rows are taller than the scroll view, so it actually scrolls")
			check_eq(scroll.size.x, panel.size.x, "the scroll view spans the panel width")
		check(panel.position.y + panel.size.y <= screen.y - GameUI.HOTBAR_BOTTOM_MARGIN,
			"the craft panel ends above the hotbar")
		parent.free()


func test_safe_area_keeps_every_block_on_screen() -> void:
	var insets := Vector4i(40, 24, 30, 20)
	for screen in [SCREEN_16_9, SCREEN_20_9]:
		var built := _build(screen)
		var parent: Control = built[0]
		var ui = built[1]
		check(ui != null, "ui.gd must build")
		if ui == null:
			parent.free()
			continue
		ui.set_safe_area(insets)
		var panel := _rect(ui.hud.panel, screen)
		var craft := _rect(ui.craft_button, screen)
		var hotbar := _rect(ui.hotbar, screen)
		check(panel.position.x >= insets.x, "HUD clears the left inset")
		check(panel.position.y >= insets.y, "HUD clears the top inset")
		check(craft.end.x <= screen.x - insets.z, "craft button clears the right inset")
		check(craft.position.y >= insets.y, "craft button clears the top inset")
		check(hotbar.end.y <= screen.y - insets.w + 0.01, "hotbar clears the bottom inset")
		var craft_panel := Rect2(ui.craft_panel.position, ui.craft_panel.size)
		var hotbar_top: float = screen.y - GameUI.HOTBAR_BOTTOM_MARGIN - float(insets.w)
		check(craft_panel.position.y >= insets.y, "craft panel clears the top inset")
		check(craft_panel.end.y <= hotbar_top, "craft panel ends above the safe-area hotbar")
		var minimap = ui.get("minimap")
		if minimap != null:
			var map_rect := _rect(minimap, screen)
			check(map_rect.end.x <= screen.x - insets.z + 0.01, "minimap clears the right inset")
			check(map_rect.end.y <= screen.y - insets.w + 0.01, "minimap clears the bottom inset")
		parent.free()


func test_meta_buttons_are_touch_sized_and_clear_of_the_craft_button() -> void:
	var main_script: Script = load(MAIN_PATH)
	check(main_script != null, "main.gd must load")
	if main_script == null:
		return
	for screen in [SCREEN_16_9, SCREEN_20_9]:
		var built := _build(screen)
		var parent: Control = built[0]
		var ui = built[1]
		check(ui != null, "ui.gd must build")
		if ui == null:
			parent.free()
			continue
		var main = main_script.new()
		main.ui = ui
		main._build_meta_bar()
		check_eq(main.meta_bar.get_child_count(), 3, "three meta controls (pause, speed, sound)")
		for button in main.meta_bar.get_children():
			check(button is Button, "meta control is a Button")
			if button is Button:
				check(button.custom_minimum_size.y >= MIN_TOUCH,
					"meta button %s is touch sized (got %.1f)" % [button.text, button.custom_minimum_size.y])
		var meta := _rect(main.meta_bar, screen)
		var craft := _rect(ui.craft_button, screen)
		check(not meta.intersects(craft), "the meta bar clears the craft button")
		check(Rect2(Vector2.ZERO, screen).encloses(meta), "the meta bar stays on screen")
		main.free()
		parent.free()
