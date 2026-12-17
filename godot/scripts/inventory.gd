class_name Inventory
extends RefCounted
## Carried item stacks and the item database, ported 1:1 from
## src/inventory.rs. Recipes and crafting arrive in a later task.

## Everything the player can carry.
enum ItemId {
	# Raw resources
	WOOD, STONE, BERRY, FIBER, ESSENCE,
	# Tools
	AXE, PICKAXE, SWORD, SPEAR, TORCH, LANTERN,
	# Placeables
	CAMPFIRE, WORKBENCH, WALL, FLOOR, BEDROLL,
	# Consumables
	STEW, POTION,
}

## Every item, in enum order (used by save round-trips and tests).
const ALL_ITEMS: Array[int] = [
	ItemId.WOOD, ItemId.STONE, ItemId.BERRY, ItemId.FIBER, ItemId.ESSENCE,
	ItemId.AXE, ItemId.PICKAXE, ItemId.SWORD, ItemId.SPEAR, ItemId.TORCH, ItemId.LANTERN,
	ItemId.CAMPFIRE, ItemId.WORKBENCH, ItemId.WALL, ItemId.FLOOR, ItemId.BEDROLL,
	ItemId.STEW, ItemId.POTION,
]

## Per-item text: Indonesian display `name` (as in Rust), stable save-file
## `id_str`, and a short `label` for the mobile hotbar. No emoji: the
## Android font has none (the Rust icons are dropped on purpose).
const ITEM_INFO := {
	ItemId.WOOD: {"name": "Kayu", "id_str": "wood", "label": "Kayu"},
	ItemId.STONE: {"name": "Batu", "id_str": "stone", "label": "Batu"},
	ItemId.BERRY: {"name": "Beri", "id_str": "berry", "label": "Beri"},
	ItemId.FIBER: {"name": "Serat", "id_str": "fiber", "label": "Serat"},
	ItemId.ESSENCE: {"name": "Esensi", "id_str": "essence", "label": "Esensi"},
	ItemId.AXE: {"name": "Kapak", "id_str": "axe", "label": "Kapak"},
	ItemId.PICKAXE: {"name": "Beliung", "id_str": "pickaxe", "label": "Beliung"},
	ItemId.SWORD: {"name": "Pedang", "id_str": "sword", "label": "Pedang"},
	ItemId.SPEAR: {"name": "Tombak", "id_str": "spear", "label": "Tombak"},
	ItemId.TORCH: {"name": "Obor", "id_str": "torch", "label": "Obor"},
	ItemId.LANTERN: {"name": "Lentera", "id_str": "lantern", "label": "Lentera"},
	ItemId.CAMPFIRE: {"name": "Api Unggun", "id_str": "campfire", "label": "Api"},
	ItemId.WORKBENCH: {"name": "Meja Kerja", "id_str": "workbench", "label": "Meja"},
	ItemId.WALL: {"name": "Dinding", "id_str": "wall", "label": "Dinding"},
	ItemId.FLOOR: {"name": "Lantai", "id_str": "floor", "label": "Lantai"},
	ItemId.BEDROLL: {"name": "Kasur Gulung", "id_str": "bedroll", "label": "Kasur"},
	ItemId.STEW: {"name": "Sup Beri", "id_str": "stew", "label": "Sup"},
	ItemId.POTION: {"name": "Ramuan", "id_str": "potion", "label": "Ramuan"},
}

## Order in which owned tools/placeables appear on the hotbar.
const HOTBAR_ORDER: Array[int] = [
	ItemId.AXE, ItemId.PICKAXE, ItemId.SWORD, ItemId.SPEAR, ItemId.TORCH,
	ItemId.LANTERN, ItemId.CAMPFIRE, ItemId.WORKBENCH, ItemId.WALL,
	ItemId.FLOOR, ItemId.BEDROLL,
]

## How many hotbar slots fit on screen (the 11th item is hidden).
const HOTBAR_SLOTS := 10

## Counts of carried items, id -> stack size. Empty stacks are erased.
var counts: Dictionary = {}


## Adds `n` to the stack of `id` (creates it when missing).
func add(id: int, n: int) -> void:
	counts[id] = counts.get(id, 0) + n


## Removes `n` of `id`. Returns false (leaving the inventory untouched)
## when there is not enough of it.
func remove(id: int, n: int) -> bool:
	var have := count(id)
	if have < n:
		return false
	var left := have - n
	if left == 0:
		counts.erase(id)
	else:
		counts[id] = left
	return true


## How many of `id` are carried (0 when none).
func count(id: int) -> int:
	return counts.get(id, 0)


## Non-empty stacks as [[id, n], ...].
func iter() -> Array:
	var out: Array = []
	for id in counts:
		out.append([id, counts[id]])
	return out


## Rebuilds a stack from a save file (same as add, kept as its own
## entry point so loading reads clearly).
func restore(id: int, n: int) -> void:
	add(id, n)


## Indonesian display name of `id`.
static func item_name(id: int) -> String:
	return ITEM_INFO[id]["name"] if ITEM_INFO.has(id) else "?"


## Stable save-file string of `id`.
static func item_id_str(id: int) -> String:
	return ITEM_INFO[id]["id_str"] if ITEM_INFO.has(id) else ""


## Item for a save-file string, or -1 when it is unknown.
static func item_from_str(s: String) -> int:
	for id in ALL_ITEMS:
		if ITEM_INFO[id]["id_str"] == s:
			return id
	return -1


## Whether `id` can be placed in the world (campfire, workbench, wall,
## floor, bedroll).
static func is_placeable(id: int) -> bool:
	return id in [ItemId.CAMPFIRE, ItemId.WORKBENCH, ItemId.WALL, ItemId.FLOOR, ItemId.BEDROLL]


## Owned tools and placeables in hotbar order, at most HOTBAR_SLOTS.
static func hotbar_items(inv: Inventory) -> Array[int]:
	var out: Array[int] = []
	for id in HOTBAR_ORDER:
		if inv.count(id) > 0:
			out.append(id)
			if out.size() >= HOTBAR_SLOTS:
				break
	return out


## Attack damage of the best weapon owned (fists otherwise).
static func best_weapon_damage(inv: Inventory) -> float:
	var best := 6.0
	for entry in [[ItemId.AXE, 10.0], [ItemId.PICKAXE, 8.0],
			[ItemId.SWORD, 15.0], [ItemId.SPEAR, 20.0]]:
		if inv.count(entry[0]) > 0:
			best = maxf(best, entry[1])
	return best
