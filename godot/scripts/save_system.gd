class_name SaveSystem
extends RefCounted
## JSON save/load of the game state, ported 1:1 from src/save.rs and
## extended for the mobile port. All static.
##
## The on-disk schema is the Rust one (version 1):
##   version, player_pos, hp, hunger, inventory, day, time, level, xp,
##   quest_index, buildings [{kind, pos, yaw}]
## plus the port's optional fields (stamina, max_hp, bonus_damage,
## quest_progress, main_quest_index, main_quest_progress). Old saves without
## them still load: missing fields get defaults and unknown fields are ignored.
##
## In memory the dictionary uses Godot types: Vector3 positions, ItemId
## ints for items (`inventory: [[ItemId, count], ...]`, `buildings:
## [{kind: ItemId, pos: Vector3, yaw: float}, ...]`) and ints for whole
## counters. Untrusted save data is sanitized: unknown item ids and
## non-positive counts are dropped.

const SAVE_VERSION := 1
const SAVE_PATH := "user://save.json"


## Writes `data` as pretty JSON to `path`. Returns OK or the FileAccess
## error (the parent directory must exist; user:// always does).
static func save_data(data: Dictionary, path: String = SAVE_PATH) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(_to_save(data), "  ", false))
	var err := file.get_error()
	file.close()
	return err


## Reads the save at `path`. Returns {} for a missing, corrupt or
## incompatible (wrong or missing version) file - the game starts fresh
## instead of crashing. Unknown fields are ignored, missing fields get
## defaults and inventory/buildings are sanitized.
static func load_data(path: String = SAVE_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		return {}
	if typeof(json.data) != TYPE_DICTIONARY:
		return {}
	var version = json.data.get("version")
	if not _is_number(version) or float(version) != float(SAVE_VERSION):
		return {}
	return _from_save(json.data)


## Normalized in-memory form of a save dictionary (JSON or native types).
static func _from_save(raw: Dictionary) -> Dictionary:
	var data := {
		"version": SAVE_VERSION,
		"player_pos": _vec3(raw.get("player_pos"), Vector3.ZERO),
		"hp": _number(raw.get("hp"), Player.Stats.MAX_HP),
		"hunger": _number(raw.get("hunger"), Player.Stats.MAX_HUNGER),
		"inventory": _inventory(raw.get("inventory")),
		"day": maxi(_whole(raw.get("day"), 1), 1),
		"time": _number(raw.get("time"), 0.0),
		"level": maxi(_whole(raw.get("level"), 1), 1),
		"xp": _number(raw.get("xp"), 0.0),
		"quest_index": maxi(_whole(raw.get("quest_index"), 0), 0),
		"buildings": _buildings(raw.get("buildings")),
		"stamina": _number(raw.get("stamina"), Player.Stats.MAX_STAMINA),
		"max_hp": _number(raw.get("max_hp"), Player.Stats.MAX_HP),
		"bonus_damage": _number(raw.get("bonus_damage"), 0.0),
		"quest_progress": maxi(_whole(raw.get("quest_progress"), 0), 0),
		"main_quest_index": maxi(_whole(raw.get("main_quest_index"), 0), 0),
		"main_quest_progress": maxi(_whole(raw.get("main_quest_progress"), 0), 0),
	}
	# Optional sections owned by their subsystems: old saves omit them.
	for key in ["companion", "contracts", "upgrades", "guards"]:
		var section = raw.get(key)
		if typeof(section) == TYPE_DICTIONARY and not section.is_empty():
			data[key] = section
	return data


## JSON form of a (possibly partial) save dictionary: every schema field is
## written, so the file is complete and readable by the Rust version.
static func _to_save(data: Dictionary) -> Dictionary:
	var d := _from_save(data)
	var inventory: Array = []
	for entry in d["inventory"]:
		inventory.append([Inventory.item_id_str(entry[0]), entry[1]])
	var buildings: Array = []
	for b in d["buildings"]:
		buildings.append({
			"kind": Inventory.item_id_str(b["kind"]),
			"pos": _vec3_array(b["pos"]),
			"yaw": b["yaw"],
		})
	return {
		"version": SAVE_VERSION,
		"player_pos": _vec3_array(d["player_pos"]),
		"hp": d["hp"],
		"hunger": d["hunger"],
		"inventory": inventory,
		"day": d["day"],
		"time": d["time"],
		"level": d["level"],
		"xp": d["xp"],
		"quest_index": d["quest_index"],
		"buildings": buildings,
		"stamina": d["stamina"],
		"max_hp": d["max_hp"],
		"bonus_damage": d["bonus_damage"],
		"quest_progress": d["quest_progress"],
		"main_quest_index": d["main_quest_index"],
		"main_quest_progress": d["main_quest_progress"],
		"companion": d.get("companion", {}),
		"contracts": d.get("contracts", {}),
		"upgrades": d.get("upgrades", {}),
		"guards": d.get("guards", {}),
	}


## Whether `v` is a JSON-style number (bool is not a number).
static func _is_number(v) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


## `v` as a finite float, or `fallback`.
static func _number(v, fallback: float) -> float:
	if _is_number(v) and is_finite(float(v)):
		return float(v)
	return fallback


## `v` as a whole number, or `fallback` (JSON numbers arrive as floats).
static func _whole(v, fallback: int) -> int:
	if _is_number(v) and is_finite(float(v)):
		return int(v)
	return fallback


## `v` as a Vector3, accepting a Vector3 or a [x, y, z] array.
static func _vec3(v, fallback: Vector3) -> Vector3:
	if v is Vector3:
		return v
	if v is Array and v.size() >= 3 \
			and _is_number(v[0]) and _is_number(v[1]) and _is_number(v[2]):
		return Vector3(v[0], v[1], v[2])
	return fallback


## [x, y, z] JSON array for a Vector3.
static func _vec3_array(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


## ItemId for a save-file id string or an in-memory ItemId int, or -1.
static func _item_id(v) -> int:
	if v is String:
		return Inventory.item_from_str(v)
	if _is_number(v) and Inventory.ITEM_INFO.has(int(v)):
		return int(v)
	return -1


## Validated [[ItemId, count], ...] - save data is untrusted, so unknown
## item ids and non-positive counts are dropped.
static func _inventory(v) -> Array:
	var out: Array = []
	if typeof(v) != TYPE_ARRAY:
		return out
	for entry in v:
		if typeof(entry) != TYPE_ARRAY or entry.size() != 2:
			continue
		var id := _item_id(entry[0])
		var count := _whole(entry[1], 0)
		if id < 0 or count <= 0:
			continue
		out.append([id, count])
	return out


## Validated [{kind: ItemId, pos: Vector3, yaw: float}, ...] - entries with
## an unknown kind are dropped and missing placement fields default.
static func _buildings(v) -> Array:
	var out: Array = []
	if typeof(v) != TYPE_ARRAY:
		return out
	for entry in v:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var kind := _item_id(entry.get("kind"))
		if kind < 0:
			continue
		out.append({
			"kind": kind,
			"pos": _vec3(entry.get("pos"), Vector3.ZERO),
			"yaw": _number(entry.get("yaw"), 0.0),
		})
	return out
