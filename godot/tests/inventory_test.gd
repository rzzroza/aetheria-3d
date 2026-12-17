extends TestCase
## Inventory and item database tests, mirroring the Rust inventory_tests in
## src/inventory.rs (counts, atomic removal, save strings, hotbar, best
## weapon) plus the mobile-UI item info.


func test_add_remove_count_roundtrip() -> void:
	var inv := Inventory.new()
	inv.add(Inventory.ItemId.WOOD, 3)
	inv.add(Inventory.ItemId.WOOD, 2)
	check_eq(inv.count(Inventory.ItemId.WOOD), 5, "stacks add up")
	check(inv.remove(Inventory.ItemId.WOOD, 2), "removing what is held succeeds")
	check_eq(inv.count(Inventory.ItemId.WOOD), 3, "removal leaves the rest")
	check_eq(inv.count(Inventory.ItemId.STONE), 0, "unheld item counts zero")


func test_removing_more_than_held_fails_and_changes_nothing() -> void:
	var inv := Inventory.new()
	inv.add(Inventory.ItemId.STONE, 2)
	check(not inv.remove(Inventory.ItemId.STONE, 3), "removing more than held fails")
	check_eq(inv.count(Inventory.ItemId.STONE), 2, "failed removal changes nothing")


func test_removing_everything_empties_the_stack_without_underflow() -> void:
	var inv := Inventory.new()
	inv.add(Inventory.ItemId.BERRY, 4)
	check(inv.remove(Inventory.ItemId.BERRY, 4), "removing the whole stack succeeds")
	check_eq(inv.count(Inventory.ItemId.BERRY), 0, "stack is empty")
	check(not inv.remove(Inventory.ItemId.BERRY, 1), "cannot remove from an empty stack")
	check_eq(inv.count(Inventory.ItemId.BERRY), 0, "no underflow")


func test_iter_lists_held_stacks() -> void:
	var inv := Inventory.new()
	check_eq(inv.iter(), [], "nothing held, nothing listed")
	inv.add(Inventory.ItemId.FIBER, 2)
	inv.add(Inventory.ItemId.ESSENCE, 1)
	var seen := {}
	for pair in inv.iter():
		seen[pair[0]] = pair[1]
	check_eq(seen, {Inventory.ItemId.FIBER: 2, Inventory.ItemId.ESSENCE: 1}, "each held stack once")
	inv.remove(Inventory.ItemId.FIBER, 2)
	check_eq(inv.iter(), [[Inventory.ItemId.ESSENCE, 1]], "emptied stacks drop out")


func test_restore_rebuilds_saved_stacks() -> void:
	var inv := Inventory.new()
	inv.restore(Inventory.ItemId.TORCH, 3)
	inv.restore(Inventory.ItemId.TORCH, 2)
	check_eq(inv.count(Inventory.ItemId.TORCH), 5, "restore stacks like add")


func test_item_ids_roundtrip_through_save_strings() -> void:
	check_eq(Inventory.ALL_ITEMS.size(), 18, "18 items")
	check_eq(Inventory.ALL_ITEMS.size(), Inventory.ItemId.size(), "ALL_ITEMS covers the enum")
	var seen := {}
	for id in Inventory.ALL_ITEMS:
		var s := Inventory.item_id_str(id)
		check(not s.is_empty(), "item %d has a save string" % id)
		check(not seen.has(s), "save string %s is unique" % s)
		seen[s] = true
		check_eq(Inventory.item_from_str(s), id, "roundtrip %s" % s)
	check_eq(Inventory.item_from_str("nope"), -1, "unknown save string is -1")


func test_item_info_matches_the_rust_names() -> void:
	check_eq(Inventory.item_name(Inventory.ItemId.WOOD), "Kayu", "wood name")
	check_eq(Inventory.item_name(Inventory.ItemId.CAMPFIRE), "Api Unggun", "campfire name")
	check_eq(Inventory.item_name(Inventory.ItemId.STEW), "Sup Beri", "stew name")
	check_eq(Inventory.item_id_str(Inventory.ItemId.BEDROLL), "bedroll", "bedroll save string")


func test_mobile_labels_are_short_ascii_text() -> void:
	# Android's default font has no emoji: names, labels and save strings
	# must be plain ASCII (the Rust icons are dropped on purpose).
	for id in Inventory.ALL_ITEMS:
		var info: Dictionary = Inventory.ITEM_INFO[id]
		for key in ["name", "id_str", "label"]:
			var text: String = info[key]
			check(not text.is_empty(), "item %d has a %s" % [id, key])
			var ascii := true
			for i in text.length():
				if text.unicode_at(i) > 127:
					ascii = false
			check(ascii, "item %d %s is ASCII: %s" % [id, key, text])
		check((info["label"] as String).length() <= (info["name"] as String).length(),
			"label is not longer than the name for item %d" % id)


func test_hotbar_lists_only_owned_items_in_fixed_order() -> void:
	var inv := Inventory.new()
	var empty: Array[int] = []
	check_eq(Inventory.hotbar_items(inv), empty, "empty inventory, empty hotbar")
	inv.add(Inventory.ItemId.WALL, 2)
	inv.add(Inventory.ItemId.WOOD, 9)  # raw resources never show
	inv.add(Inventory.ItemId.AXE, 1)
	var two: Array[int] = [Inventory.ItemId.AXE, Inventory.ItemId.WALL]
	check_eq(Inventory.hotbar_items(inv), two, "fixed order, owned only")
	inv.add(Inventory.ItemId.PICKAXE, 1)
	var three: Array[int] = [Inventory.ItemId.AXE, Inventory.ItemId.PICKAXE, Inventory.ItemId.WALL]
	check_eq(Inventory.hotbar_items(inv), three, "new tool slots in by order")
	var full: Array[int] = []
	for id in Inventory.HOTBAR_ORDER:
		inv.add(id, 1)
		full.append(id)
	check_eq(Inventory.hotbar_items(inv), full.slice(0, 10), "hotbar caps at 10 slots")
	check(not Inventory.hotbar_items(inv).has(Inventory.ItemId.BEDROLL), "11th item is hidden")


func test_best_weapon_scales_with_owned_gear() -> void:
	var inv := Inventory.new()
	check_eq(Inventory.best_weapon_damage(inv), 6.0, "fists")
	inv.add(Inventory.ItemId.PICKAXE, 1)
	check_eq(Inventory.best_weapon_damage(inv), 8.0, "pickaxe")
	inv.add(Inventory.ItemId.AXE, 1)
	check_eq(Inventory.best_weapon_damage(inv), 10.0, "axe beats pickaxe")
	inv.add(Inventory.ItemId.SWORD, 1)
	check_eq(Inventory.best_weapon_damage(inv), 15.0, "sword")
	inv.add(Inventory.ItemId.SPEAR, 1)
	check_eq(Inventory.best_weapon_damage(inv), 20.0, "spear")


func test_placeable_flags_match_the_rust_item_set() -> void:
	for id in [
		Inventory.ItemId.CAMPFIRE, Inventory.ItemId.WORKBENCH,
		Inventory.ItemId.WALL, Inventory.ItemId.FLOOR, Inventory.ItemId.BEDROLL,
	]:
		check(Inventory.is_placeable(id), "item %d is placeable" % id)
	for id in [
		Inventory.ItemId.WOOD, Inventory.ItemId.AXE, Inventory.ItemId.SPEAR,
		Inventory.ItemId.STEW, Inventory.ItemId.POTION,
	]:
		check(not Inventory.is_placeable(id), "item %d is not placeable" % id)
