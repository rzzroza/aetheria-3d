extends TestCase
## Save compatibility: Rust v1 schema + old Godot saves must keep loading.
## Fixtures are inline JSON strings (no binary fixtures). Tests never touch
## the real user://save.json - every case reads/writes a scratch file.

const TEST_PATH := "user://save_compat_test_save.json"

## Full v1 save as the Rust original writes it (pretty JSON, string item ids,
## [x,y,z] positions, no Godot-only fields). Values are non-default so a bad
## mapping shows up.
const V1_FULL := """{
  "version": 1,
  "player_pos": [1.5, 2.0, -3.5],
  "hp": 42.0,
  "hunger": 77.0,
  "inventory": [["wood", 5], ["axe", 1]],
  "day": 3,
  "time": 120.0,
  "level": 4,
  "xp": 33.0,
  "quest_index": 2,
  "buildings": [{"kind": "campfire", "pos": [2.0, 0.4, 1.0], "yaw": 0.5}]
}"""

## Minimal v1 save: only the version marker. Every other field must fall back
## to its documented default.
const V1_MINIMAL := "{\"version\": 1}"

## v1 save with unknown top-level fields and unknown fields inside a building.
## The known fields must still load; the unknown ones must be ignored.
const V1_UNKNOWN_FIELDS := """{
  "version": 1,
  "player_pos": [9.0, 1.0, -2.0],
  "hp": 55.0,
  "hunger": 66.0,
  "inventory": [["stone", 3]],
  "day": 2,
  "time": 45.0,
  "level": 1,
  "xp": 0.0,
  "quest_index": 0,
  "buildings": [{"kind": "bedroll", "pos": [0.0, 0.2, 0.0], "yaw": 1.5, "paint": "red"}],
  "future_flag": true,
  "dlc": {"name": "nope"}
}"""

## v1 save carrying an unknown item id in inventory and an unknown building
## kind. Both must be skipped gracefully; valid entries around them survive.
const V1_UNKNOWN_IDS := """{
  "version": 1,
  "player_pos": [0.0, 0.0, 0.0],
  "hp": 80.0,
  "hunger": 80.0,
  "inventory": [["wood", 4], ["mythril", 3], ["berry", 2]],
  "day": 1,
  "time": 0.0,
  "level": 1,
  "xp": 0.0,
  "quest_index": 0,
  "buildings": [
    {"kind": "campfire", "pos": [1.0, 0.4, 1.0], "yaw": 0.0},
    {"kind": "spaceship", "pos": [5.0, 0.0, 5.0], "yaw": 0.0}
  ]
}"""

## v1 save missing the Godot-port optional fields (stamina, max_hp,
## bonus_damage, quest_progress) - exactly the shape an old Rust/Godot-v1 file
## has. Defaults must fill them.
const V1_MISSING_OPTIONAL := """{
  "version": 1,
  "player_pos": [3.0, 2.0, 1.0],
  "hp": 70.0,
  "hunger": 60.0,
  "inventory": [["fiber", 2]],
  "day": 5,
  "time": 200.0,
  "level": 2,
  "xp": 10.0,
  "quest_index": 1,
  "buildings": []
}"""

const V1_TRUNCATED := "{\"version\": 1, \"player_pos\": [1.0, 2.0"
const V1_GARBAGE := "{ this is not json !!"
const V1_WRONG_VERSION := "{\"version\": 999, \"hp\": 10.0}"
const V1_MISSING_VERSION := "{\"hp\": 10.0, \"hunger\": 10.0}"

var _parent: Node3D
var _game: Game

func _write(text: String) -> void:
	var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()

func _cleanup() -> void:
	if _parent != null:
		_parent.free()
		_parent = null
	_game = null
	var dir := DirAccess.open("user://")
	if dir != null and dir.file_exists(TEST_PATH.get_file()):
		dir.remove(TEST_PATH.get_file())

func _make_game() -> Game:
	_parent = Node3D.new()
	_game = Game.new_game(_parent, false)
	_game.save_path = TEST_PATH
	_game.rng = GameRng.new_seeded(12345)
	return _game

func test_v1_full_loads_matching_values() -> void:
	_write(V1_FULL)
	var d := SaveSystem.load_data(TEST_PATH)
	check(not d.is_empty(), "full v1 save loads")
	check_eq(int(d["version"]), 1, "version preserved")
	check_eq(d["player_pos"], Vector3(1.5, 2.0, -3.5), "player_pos")
	check_almost(float(d["hp"]), 42.0, 1e-4, "hp")
	check_almost(float(d["hunger"]), 77.0, 1e-4, "hunger")
	check_eq(int(d["day"]), 3, "day")
	check_almost(float(d["time"]), 120.0, 1e-4, "time")
	check_eq(int(d["level"]), 4, "level")
	check_almost(float(d["xp"]), 33.0, 1e-4, "xp")
	check_eq(int(d["quest_index"]), 2, "quest_index")
	check_eq(d["inventory"].size(), 2, "inventory count")
	check_eq(int(d["inventory"][0][0]), Inventory.ItemId.WOOD, "inv[0] id wood")
	check_eq(int(d["inventory"][0][1]), 5, "inv[0] count")
	check_eq(int(d["inventory"][1][0]), Inventory.ItemId.AXE, "inv[1] id axe")
	check_eq(int(d["inventory"][1][1]), 1, "inv[1] count")
	check_eq(d["buildings"].size(), 1, "building count")
	check_eq(int(d["buildings"][0]["kind"]), Inventory.ItemId.CAMPFIRE, "building kind")
	check_eq(d["buildings"][0]["pos"], Vector3(2.0, 0.4, 1.0), "building pos")
	check_almost(float(d["buildings"][0]["yaw"]), 0.5, 1e-4, "building yaw")
	_cleanup()

func test_v1_minimal_loads_documented_defaults() -> void:
	_write(V1_MINIMAL)
	var d := SaveSystem.load_data(TEST_PATH)
	check(not d.is_empty(), "minimal v1 save loads")
	check_eq(d["player_pos"], Vector3.ZERO, "pos defaults to origin")
	check_almost(float(d["hp"]), Player.Stats.MAX_HP, 1e-4, "hp defaults to max")
	check_almost(float(d["hunger"]), Player.Stats.MAX_HUNGER, 1e-4, "hunger defaults to max")
	check_almost(float(d["stamina"]), Player.Stats.MAX_STAMINA, 1e-4, "stamina defaults to max")
	check_almost(float(d["max_hp"]), Player.Stats.MAX_HP, 1e-4, "max_hp defaults")
	check_almost(float(d["bonus_damage"]), 0.0, 1e-4, "bonus_damage defaults to 0")
	check_eq(int(d["day"]), 1, "day defaults to 1")
	check_almost(float(d["time"]), 0.0, 1e-4, "time defaults to 0")
	check_eq(int(d["level"]), 1, "level defaults to 1")
	check_almost(float(d["xp"]), 0.0, 1e-4, "xp defaults to 0")
	check_eq(int(d["quest_index"]), 0, "quest_index defaults to 0")
	check_eq(int(d["quest_progress"]), 0, "quest_progress defaults to 0")
	check_eq(d["inventory"].size(), 0, "inventory defaults empty")
	check_eq(d["buildings"].size(), 0, "buildings default empty")
	_cleanup()

func test_unknown_fields_ignored_without_error() -> void:
	_write(V1_UNKNOWN_FIELDS)
	var d := SaveSystem.load_data(TEST_PATH)
	check(not d.is_empty(), "save with unknown fields loads")
	check_eq(d["player_pos"], Vector3(9.0, 1.0, -2.0), "known pos kept")
	check_almost(float(d["hp"]), 55.0, 1e-4, "known hp kept")
	check_almost(float(d["hunger"]), 66.0, 1e-4, "known hunger kept")
	check_eq(int(d["day"]), 2, "known day kept")
	check_eq(d["inventory"].size(), 1, "known inventory kept")
	check_eq(int(d["inventory"][0][0]), Inventory.ItemId.STONE, "inventory item kept")
	check_eq(d["buildings"].size(), 1, "known building kept")
	check_eq(int(d["buildings"][0]["kind"]), Inventory.ItemId.BEDROLL, "building kind kept")
	check_almost(float(d["buildings"][0]["yaw"]), 1.5, 1e-4, "building yaw kept")
	check(not d.has("future_flag"), "unknown top-level field not leaked")
	check(not d.has("dlc"), "unknown nested field not leaked")
	check(not d["buildings"][0].has("paint"), "unknown building field not leaked")
	_cleanup()

func test_unknown_item_id_skipped_gracefully() -> void:
	_write(V1_UNKNOWN_IDS)
	var d := SaveSystem.load_data(TEST_PATH)
	check(not d.is_empty(), "save with unknown ids loads")
	check_eq(d["inventory"].size(), 2, "unknown item dropped, known kept")
	check_eq(int(d["inventory"][0][0]), Inventory.ItemId.WOOD, "first known item kept")
	check_eq(int(d["inventory"][0][1]), 4, "first count kept")
	check_eq(int(d["inventory"][1][0]), Inventory.ItemId.BERRY, "second known item kept")
	check_eq(int(d["inventory"][1][1]), 2, "second count kept")
	check_eq(d["buildings"].size(), 1, "unknown building kind dropped")
	check_eq(int(d["buildings"][0]["kind"]), Inventory.ItemId.CAMPFIRE, "known building kept")
	_cleanup()

func test_missing_optional_fields_filled() -> void:
	_write(V1_MISSING_OPTIONAL)
	var d := SaveSystem.load_data(TEST_PATH)
	check(not d.is_empty(), "v1 save without port-only fields loads")
	# Original v1 fields preserved.
	check_eq(d["player_pos"], Vector3(3.0, 2.0, 1.0), "pos preserved")
	check_almost(float(d["hp"]), 70.0, 1e-4, "hp preserved")
	check_almost(float(d["hunger"]), 60.0, 1e-4, "hunger preserved")
	check_eq(int(d["day"]), 5, "day preserved")
	check_eq(int(d["level"]), 2, "level preserved")
	check_almost(float(d["xp"]), 10.0, 1e-4, "xp preserved")
	check_eq(int(d["quest_index"]), 1, "quest_index preserved")
	# Port-only fields defaulted.
	check_almost(float(d["stamina"]), Player.Stats.MAX_STAMINA, 1e-4, "stamina defaulted")
	check_almost(float(d["max_hp"]), Player.Stats.MAX_HP, 1e-4, "max_hp defaulted")
	check_almost(float(d["bonus_damage"]), 0.0, 1e-4, "bonus_damage defaulted")
	check_eq(int(d["quest_progress"]), 0, "quest_progress defaulted")
	_cleanup()

func test_corrupted_json_returns_clean_empty_no_crash() -> void:
	for case in [[V1_TRUNCATED, "truncated"], [V1_GARBAGE, "garbage"], ["", "empty"], ["null", "null"], ["[]", "array root"]]:
		_write(case[0])
		var d := SaveSystem.load_data(TEST_PATH)
		check(d.is_empty(), "%s JSON yields empty dict (no crash)" % case[1])
	_cleanup()

func test_missing_or_wrong_version_rejected() -> void:
	_write(V1_WRONG_VERSION)
	check(SaveSystem.load_data(TEST_PATH).is_empty(), "wrong version rejected")
	_write(V1_MISSING_VERSION)
	check(SaveSystem.load_data(TEST_PATH).is_empty(), "missing version rejected")
	_cleanup()

func test_missing_file_returns_empty() -> void:
	_cleanup()
	var d := SaveSystem.load_data(TEST_PATH)
	check(d.is_empty(), "missing file yields empty dict")

func test_v1_full_applies_to_game_end_to_end() -> void:
	var game := _make_game()
	_write(V1_FULL)
	var d := SaveSystem.load_data(TEST_PATH)
	check(not d.is_empty(), "fixture loads")
	game.apply_save(d)
	check_eq(game.player.pos, Vector3(1.5, 2.0, -3.5), "player pos applied")
	check_almost(game.player.stats.hp, 42.0, 1e-3, "hp applied")
	check_almost(game.player.stats.hunger, 77.0, 1e-3, "hunger applied")
	check_eq(game.time.day, 3, "day applied")
	check_almost(game.time.time, 120.0, 1e-3, "time applied")
	check_eq(game.level.level, 4, "level applied")
	check_almost(game.level.xp, 33.0, 1e-3, "xp applied")
	check_eq(game.quests.index, 2, "quest index applied")
	check_eq(game.inventory.count(Inventory.ItemId.WOOD), 5, "wood restored")
	check_eq(game.inventory.count(Inventory.ItemId.AXE), 1, "axe restored")
	check_eq(game.buildings.size(), 1, "building restored")
	var b: World.Building = game.buildings[0]
	check_eq(b.kind, Inventory.ItemId.CAMPFIRE, "building kind restored")
	check_eq(b.position, Vector3(2.0, 0.4, 1.0), "building pos restored")
	check_almost(b.yaw, 0.5, 1e-3, "building yaw restored")
	# Port-only defaults: stamina/max_hp/bonus_damage derived safely.
	check_almost(game.player.stats.stamina, Player.Stats.MAX_STAMINA, 1e-3, "stamina defaulted")
	check(game.player.stats.max_hp >= Player.Stats.MAX_HP + 8.0 * 3.0,
		"max_hp at least level-derived floor")
	check(game.bonus_damage >= 3.0, "bonus_damage at least level-derived floor")
	_cleanup()

func test_v1_unknown_ids_apply_to_game_without_crash() -> void:
	var game := _make_game()
	_write(V1_UNKNOWN_IDS)
	var d := SaveSystem.load_data(TEST_PATH)
	game.apply_save(d)
	check_eq(game.inventory.count(Inventory.ItemId.WOOD), 4, "known wood kept")
	check_eq(game.inventory.count(Inventory.ItemId.BERRY), 2, "known berry kept")
	# mythril must not exist as an item; total stacks == 2
	check_eq(game.inventory.iter().size(), 2, "only known stacks present")
	check_eq(game.buildings.size(), 1, "only known building spawned")
	check_eq(game.buildings[0].kind, Inventory.ItemId.CAMPFIRE, "campfire kept")
	_cleanup()

func test_corrupted_json_never_crashes_apply_path() -> void:
	# load_data shields apply_save: corrupt -> {}, caller sees empty.
	_write(V1_TRUNCATED)
	var d := SaveSystem.load_data(TEST_PATH)
	check(d.is_empty(), "corrupt load returns empty")
	# Applying nothing is a no-op by contract; make sure a fresh game stays sane.
	var game := _make_game()
	if not d.is_empty():
		game.apply_save(d)
	check_eq(game.level.level, 1, "game untouched after corrupt load")
	check_eq(game.inventory.iter().size(), 0, "inventory untouched")
	_cleanup()
