class_name GearUpgrades
extends RefCounted
## Witcher-style equipment upgrade tree: two lines (silver sword, armor),
## each with a few tiers that cost crafting materials. Game applies
## damage_bonus() on top of the best weapon and armor_reduction() when the
## player is hit; this class only owns and validates the tree.

enum Line { WEAPON, ARMOR }

## One entry per tier: material costs plus what the tier adds.
## Costs are [item id, count] pairs, in order.
const TIERS := {
	Line.WEAPON: [
		{"costs": [[Inventory.ItemId.ESSENCE, 2], [Inventory.ItemId.WOOD, 5]], "damage": 3.0},
		{"costs": [[Inventory.ItemId.ESSENCE, 4], [Inventory.ItemId.STONE, 5]], "damage": 4.0},
		{"costs": [[Inventory.ItemId.ESSENCE, 8], [Inventory.ItemId.POTION, 1]], "damage": 6.0},
	],
	Line.ARMOR: [
		{"costs": [[Inventory.ItemId.FIBER, 6], [Inventory.ItemId.WOOD, 4]], "reduction": 0.05},
		{"costs": [[Inventory.ItemId.ESSENCE, 3], [Inventory.ItemId.STONE, 6]], "reduction": 0.05},
		{"costs": [[Inventory.ItemId.ESSENCE, 6], [Inventory.ItemId.POTION, 1]], "reduction": 0.08},
	],
}
## Total damage reduction never exceeds this, however far the tree goes.
const MAX_REDUCTION := 0.4

## Current tier per line (index into TIERS).
var levels := {Line.WEAPON: 0, Line.ARMOR: 0}


## The next tier of `line`, or {} when the line is maxed.
func next_tier(line: int) -> Dictionary:
	var tiers: Array = TIERS.get(line, [])
	var level: int = levels.get(line, 0)
	return tiers[level] if level < tiers.size() else {}


## True when `line` has a next tier and `inventory` holds every cost.
func can_upgrade(line: int, inventory: Inventory) -> bool:
	var tier := next_tier(line)
	if tier.is_empty():
		return false
	for cost in tier["costs"]:
		if inventory.count(int(cost[0])) < int(cost[1]):
			return false
	return true


## Spends the materials and advances the line. Returns false when maxed or
## short on materials.
func upgrade(line: int, inventory: Inventory) -> bool:
	if not can_upgrade(line, inventory):
		return false
	for cost in next_tier(line)["costs"]:
		inventory.remove(int(cost[0]), int(cost[1]))
	levels[line] = int(levels.get(line, 0)) + 1
	return true


## Extra melee damage from the silver-sword line.
func damage_bonus() -> float:
	var total := 0.0
	var earned: int = levels.get(Line.WEAPON, 0)
	for i in earned:
		total += float(TIERS[Line.WEAPON][i]["damage"])
	return total


## Fraction of incoming damage absorbed by the armor line, capped.
func armor_reduction() -> float:
	var total := 0.0
	var earned: int = levels.get(Line.ARMOR, 0)
	for i in earned:
		total += float(TIERS[Line.ARMOR][i]["reduction"])
	return minf(total, MAX_REDUCTION)


func to_save() -> Dictionary:
	return {"weapon": int(levels.get(Line.WEAPON, 0)), "armor": int(levels.get(Line.ARMOR, 0))}


func from_save(data: Dictionary) -> void:
	levels[Line.WEAPON] = clampi(int(data.get("weapon", 0)), 0, TIERS[Line.WEAPON].size())
	levels[Line.ARMOR] = clampi(int(data.get("armor", 0)), 0, TIERS[Line.ARMOR].size())
