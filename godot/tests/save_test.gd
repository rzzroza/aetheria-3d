extends TestCase
## SaveSystem tests: the Rust save.rs cases (roundtrip, missing, corrupt,
## wrong version) plus the mobile port's backward compatibility (old saves
## without the new fields), foreign-field tolerance and sanitizing of
## untrusted inventory/building data.
##
## Every test writes to TEST_PATH and deletes it again - the real save at
## user://save.json is never touched.

const TEST_PATH := "user://save_test.json"


## Rust-style save as written by the Fyrox version: no port-only fields,
## item ids as strings, positions as arrays.
func _rust_style_save() -> Dictionary:
	return {
		"version": 1,
		"player_pos": [0.0, 1.25, -4.0],
		"hp": 42.0,
		"hunger": 77.0,
		"inventory": [["wood", 5], ["axe", 1]],
		"day": 3,
		"time": 120.0,
		"level": 4,
		"xp": 33.0,
		"quest_index": 2,
		"buildings": [{"kind": "campfire", "pos": [2.0, 0.4, 1.0], "yaw": 0.5}],
	}


func _cleanup() -> void:
	var dir := DirAccess.open("user://")
	if dir != null and dir.file_exists(TEST_PATH.get_file()):
		dir.remove(TEST_PATH.get_file())


func _save(data: Dictionary) -> Error:
	return SaveSystem.save_data(data, TEST_PATH)


func _load() -> Dictionary:
	return SaveSystem.load_data(TEST_PATH)


func _write_raw(text: String) -> void:
	var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _write_json(data) -> void:
	_write_raw(JSON.stringify(data))


func test_constants_match_the_rust_schema() -> void:
	check_eq(SaveSystem.SAVE_VERSION, 1, "save version is 1")
	check_eq(SaveSystem.SAVE_PATH, "user://save.json", "save lives in user://")


func test_save_then_load_roundtrips() -> void:
	_cleanup()
	var data := {
		"version": 1,
		"player_pos": Vector3(1.5, 2.0, -3.5),
		"hp": 42.0,
		"hunger": 77.0,
		"stamina": 55.0,
		"max_hp": 120.0,
		"bonus_damage": 3.0,
		"inventory": [[Inventory.ItemId.WOOD, 5], [Inventory.ItemId.AXE, 1]],
		"day": 3,
		"time": 120.0,
		"level": 4,
		"xp": 33.0,
		"quest_index": 2,
		"quest_progress": 1,
		"main_quest_index": 1,
		"main_quest_progress": 2,
		"buildings": [{"kind": Inventory.ItemId.CAMPFIRE, "pos": Vector3(2.0, 0.4, 1.0), "yaw": 0.5}],
	}
	check_eq(_save(data), OK, "saving succeeds")
	var loaded := _load()
	check_eq(loaded, data, "every field roundtrips")
	_cleanup()


func test_missing_file_loads_empty() -> void:
	_cleanup()
	check_eq(_load(), {}, "no file is a fresh start")
	_cleanup()


func test_corrupt_file_loads_empty() -> void:
	_cleanup()
	_write_raw("{ this is not json !!")
	check_eq(_load(), {}, "unparsable JSON is a fresh start")
	_write_raw("[1, 2, 3]")
	check_eq(_load(), {}, "JSON that is not an object is a fresh start")
	_cleanup()


func test_wrong_or_missing_version_loads_empty() -> void:
	_cleanup()
	var wrong := _rust_style_save()
	wrong["version"] = 999
	_write_json(wrong)
	check_eq(_load(), {}, "unknown version is a fresh start")
	var missing := _rust_style_save()
	missing.erase("version")
	_write_json(missing)
	check_eq(_load(), {}, "missing version is a fresh start")
	var fractional := _rust_style_save()
	fractional["version"] = 1.5
	_write_json(fractional)
	check_eq(_load(), {}, "a non-integer version is a fresh start")
	_cleanup()


func test_rust_style_save_loads_with_defaults() -> void:
	_cleanup()
	_write_json(_rust_style_save())
	var loaded := _load()
	check_eq(loaded["player_pos"], Vector3(0.0, 1.25, -4.0), "position comes back as a Vector3")
	check_eq(loaded["hp"], 42.0, "hp kept")
	check_eq(loaded["hunger"], 77.0, "hunger kept")
	check_eq(loaded["day"], 3, "day kept")
	check_eq(loaded["time"], 120.0, "time kept")
	check_eq(loaded["level"], 4, "level kept")
	check_eq(loaded["xp"], 33.0, "xp kept")
	check_eq(loaded["quest_index"], 2, "quest index kept")
	check_eq(loaded["inventory"], [[Inventory.ItemId.WOOD, 5], [Inventory.ItemId.AXE, 1]],
		"inventory ids are converted to ItemId")
	check_eq(loaded["buildings"],
		[{"kind": Inventory.ItemId.CAMPFIRE, "pos": Vector3(2.0, 0.4, 1.0), "yaw": 0.5}],
		"building kinds are converted to ItemId")
	check_eq(loaded["stamina"], Player.Stats.MAX_STAMINA, "stamina defaults for old saves")
	check_eq(loaded["max_hp"], Player.Stats.MAX_HP, "max_hp defaults for old saves")
	check_eq(loaded["bonus_damage"], 0.0, "bonus damage defaults for old saves")
	check_eq(loaded["quest_progress"], 0, "quest progress defaults for old saves")
	_cleanup()


func test_minimal_save_gets_all_defaults() -> void:
	_cleanup()
	_write_json({"version": 1})
	var loaded := _load()
	check_eq(loaded, {
		"version": 1,
		"player_pos": Vector3.ZERO,
		"hp": Player.Stats.MAX_HP,
		"hunger": Player.Stats.MAX_HUNGER,
		"inventory": [],
		"day": 1,
		"time": 0.0,
		"level": 1,
		"xp": 0.0,
		"quest_index": 0,
		"buildings": [],
		"stamina": Player.Stats.MAX_STAMINA,
		"max_hp": Player.Stats.MAX_HP,
		"bonus_damage": 0.0,
		"quest_progress": 0,
		"main_quest_index": 0,
		"main_quest_progress": 0,
	}, "a version-only save gets every default")
	_cleanup()


func test_foreign_fields_are_ignored() -> void:
	_cleanup()
	var data := _rust_style_save()
	data["future_field"] = {"nested": [1, 2, 3]}
	data["another_one"] = "ignored"
	_write_json(data)
	var loaded := _load()
	check(not loaded.has("future_field"), "unknown field dropped")
	check(not loaded.has("another_one"), "unknown field dropped")
	check_eq(loaded["hp"], 42.0, "known fields still load")
	_cleanup()


func test_unknown_item_ids_and_bad_counts_are_dropped() -> void:
	_cleanup()
	var data := _rust_style_save()
	data["inventory"] = [
		["wood", 5], ["unknown_item", 2], ["stone", 0], ["berry", -3],
		["axe", 1], ["wood"], [999, 2], "not a pair", ["torch", 2.5],
	]
	_write_json(data)
	check_eq(_load()["inventory"],
		[[Inventory.ItemId.WOOD, 5], [Inventory.ItemId.AXE, 1], [Inventory.ItemId.TORCH, 2]],
		"only known ids with positive counts survive")
	data["inventory"] = 42
	_write_json(data)
	check_eq(_load()["inventory"], [], "non-array inventory is empty")
	_cleanup()


func test_building_entries_are_validated() -> void:
	_cleanup()
	var data := _rust_style_save()
	data["buildings"] = [
		{"kind": "campfire", "pos": [2.0, 0.4, 1.0], "yaw": 0.5},
		{"kind": "not_an_item", "pos": [0.0, 0.0, 0.0], "yaw": 0.0},
		{"kind": "wall"},
		"garbage",
	]
	_write_json(data)
	check_eq(_load()["buildings"], [
		{"kind": Inventory.ItemId.CAMPFIRE, "pos": Vector3(2.0, 0.4, 1.0), "yaw": 0.5},
		{"kind": Inventory.ItemId.WALL, "pos": Vector3.ZERO, "yaw": 0.0},
	], "unknown kinds are dropped, missing placement fields default")
	_cleanup()


func test_malformed_fields_fall_back_to_defaults() -> void:
	_cleanup()
	_write_json({
		"version": 1,
		"player_pos": "over there",
		"hp": "lots",
		"hunger": [1, 2],
		"day": -5,
		"time": "noon",
		"level": 0,
		"xp": "none",
		"quest_index": -2,
		"buildings": {"not": "an array"},
		"stamina": "tired",
		"max_hp": "big",
		"bonus_damage": "sharp",
		"quest_progress": "half",
	})
	var loaded := _load()
	check_eq(loaded["player_pos"], Vector3.ZERO, "bad position defaults")
	check_eq(loaded["hp"], Player.Stats.MAX_HP, "bad hp defaults")
	check_eq(loaded["hunger"], Player.Stats.MAX_HUNGER, "bad hunger defaults")
	check_eq(loaded["day"], 1, "day never below 1")
	check_eq(loaded["time"], 0.0, "bad time defaults")
	check_eq(loaded["level"], 1, "level never below 1")
	check_eq(loaded["xp"], 0.0, "bad xp defaults")
	check_eq(loaded["quest_index"], 0, "quest index never negative")
	check_eq(loaded["buildings"], [], "non-array buildings is empty")
	check_eq(loaded["stamina"], Player.Stats.MAX_STAMINA, "bad stamina defaults")
	check_eq(loaded["max_hp"], Player.Stats.MAX_HP, "bad max_hp defaults")
	check_eq(loaded["bonus_damage"], 0.0, "bad bonus damage defaults")
	check_eq(loaded["quest_progress"], 0, "bad quest progress defaults")
	check_eq(loaded["inventory"], [], "missing inventory is empty")
	_cleanup()


func test_save_forces_the_current_version_and_writes_the_full_schema() -> void:
	_cleanup()
	check_eq(_save({"version": 999, "hp": 10.0}), OK, "saving succeeds")
	var raw = JSON.parse_string(FileAccess.get_file_as_string(TEST_PATH))
	check_eq(raw["version"], 1, "version is always the current one")
	check_eq(raw["hp"], 10.0, "provided fields are kept")
	check_eq(raw["player_pos"], [0.0, 0.0, 0.0], "missing fields are written with defaults")
	check_eq(raw["inventory"], [], "inventory is written as an array")
	check_eq(raw["buildings"], [], "buildings are written as an array")
	check_eq(raw["level"], 1, "level default written")
	_cleanup()
