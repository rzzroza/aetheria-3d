class_name Progression
extends RefCounted
## Character progression (XP/levels) and the quest chain, ported 1:1 from
## src/progression.rs.

# ---------------------------------------------------------------------------
# Levels
# ---------------------------------------------------------------------------

## Player level and XP toward the next level (Rust: progression::Level).
class Level:
	var level := 1
	var xp := 0.0

	## XP needed to go from `level` to `level + 1` (cubic-ish curve keeps
	## early levels fast and later ones longer).
	static func xp_to_next(level: int) -> float:
		return 60.0 * pow(level, 1.35)

	## Adds XP and returns how many levels were gained.
	func add_xp(amount: float) -> int:
		xp += maxf(amount, 0.0)
		var gained := 0
		while xp >= xp_to_next(level):
			xp -= xp_to_next(level)
			level += 1
			gained += 1
		return gained

	## Progress into the current level, 0..1.
	func fraction() -> float:
		return clampf(xp / xp_to_next(level), 0.0, 1.0)


# ---------------------------------------------------------------------------
# Quests
# ---------------------------------------------------------------------------


## The ordered quest chain (Rust: progression::QuestLog). A quest is a
## Dictionary with keys title, goal_type, item, needed, progress,
## reward_xp, reward_item and reward_count.
class QuestLog:
	## What a quest asks for.
	enum QuestGoalType { GATHER, CRAFT, KILL, SURVIVE_NIGHT }

	## Events the game reports to the quest log.
	enum QuestEventType { GATHERED, CRAFTED, KILLED, NIGHT_SURVIVED }

	var quests: Array
	## Index of the active quest (== quests.size() once the chain is done).
	var index := 0
	## The four-stage main quest chain ("Jejak Bayangan"), in order. Stages
	## share the quest shape but pay no reward: they drive the story line the
	## tracker shows. They advance on the same events as the side chain.
	var main_quests: Array
	## Index of the active main stage (== main_quests.size() once done).
	var main_index := 0

	func _init() -> void:
		quests = [
			_make_quest("Langkah Pertama", QuestGoalType.GATHER, Inventory.ItemId.WOOD, 8, 25.0, Inventory.ItemId.BERRY, 3),
			_make_quest("Bekal Bertahan", QuestGoalType.CRAFT, Inventory.ItemId.AXE, 1, 35.0, Inventory.ItemId.FIBER, 3),
			_make_quest("Bayangan di Malam Hari", QuestGoalType.KILL, -1, 5, 60.0, Inventory.ItemId.ESSENCE, 2),
			_make_quest("Titik Aman", QuestGoalType.CRAFT, Inventory.ItemId.CAMPFIRE, 1, 50.0, Inventory.ItemId.STONE, 5),
			_make_quest("Melewati Malam", QuestGoalType.SURVIVE_NIGHT, -1, 2, 100.0, Inventory.ItemId.POTION, 2),
		]
		main_quests = [
			_make_quest("Jejak Pertama", QuestGoalType.GATHER, Inventory.ItemId.WOOD, 5),
			_make_quest("Darah Bayangan", QuestGoalType.KILL, -1, 3),
			_make_quest("Titik Aman", QuestGoalType.CRAFT, Inventory.ItemId.CAMPFIRE, 1),
			_make_quest("Malam Terakhir", QuestGoalType.SURVIVE_NIGHT, -1, 1),
		]

	## One quest entry: -1 `item` means the goal has no item (kill, night).
	## Main-chain stages omit the rewards (they default to none).
	func _make_quest(title: String, goal_type: int, item: int, needed: int,
			reward_xp: float = 0.0, reward_item: int = -1, reward_count: int = 0) -> Dictionary:
		return {
			"title": title,
			"goal_type": goal_type,
			"item": item,
			"needed": needed,
			"progress": 0,
			"reward_xp": reward_xp,
			"reward_item": reward_item,
			"reward_count": reward_count,
		}

	## The active quest, or an empty Dictionary when the chain is done.
	func current() -> Dictionary:
		if index < quests.size():
			return quests[index]
		return {}

	## Reports an event. Returns {} normally, or {xp, item, item_count} when
	## the event completes the current quest (exactly once per quest).
	## `item` is the ItemId for GATHERED/CRAFTED (ignored otherwise); `n` is
	## the gathered amount, the nights already survived for NIGHT_SURVIVED
	## (so a target of 2 completes only after the second night - the Rust
	## bug passed the day number instead), and ignored for the others.
	func on_event(type: int, item: int, n: int) -> Dictionary:
		# The main chain runs beside the side chain and pays no reward, so it
		# never changes this return value.
		_advance_main_chain(type, item, n)
		if index >= quests.size():
			return {}
		var quest: Dictionary = quests[index]
		if not _apply_event(quest, type, item, n) or quest["progress"] < quest["needed"]:
			return {}
		var reward := {
			"xp": quest["reward_xp"],
			"item": quest["reward_item"],
			"item_count": quest["reward_count"],
		}
		index += 1
		return reward

	## Applies one event to `quest`; true when it matched the quest's goal.
	func _apply_event(quest: Dictionary, type: int, item: int, n: int) -> bool:
		match quest["goal_type"]:
			QuestGoalType.GATHER:
				if type == QuestEventType.GATHERED and item == quest["item"]:
					quest["progress"] += n
					return true
			QuestGoalType.CRAFT:
				if type == QuestEventType.CRAFTED and item == quest["item"]:
					quest["progress"] = 1
					return true
			QuestGoalType.KILL:
				if type == QuestEventType.KILLED:
					quest["progress"] += 1
					return true
			QuestGoalType.SURVIVE_NIGHT:
				if type == QuestEventType.NIGHT_SURVIVED and n >= quest["needed"]:
					quest["progress"] = quest["needed"]
					return true
		return false

	## Advances the main chain when the event fulfills its current stage.
	func _advance_main_chain(type: int, item: int, n: int) -> void:
		if main_index >= main_quests.size():
			return
		var stage: Dictionary = main_quests[main_index]
		if _apply_event(stage, type, item, n) and stage["progress"] >= stage["needed"]:
			main_index += 1

	## Tracker line for the HUD (no emoji: the Android font has none). The
	## active main-chain stage follows the side quest on the same line.
	func tracker_text() -> String:
		var quest := current()
		var text := "Semua quest selesai!"
		if not quest.is_empty():
			text = "%s: %s (%d/%d)" % [
				quest["title"], _describe(quest),
				mini(quest["progress"], quest["needed"]), quest["needed"],
			]
		var stage := main_tracker_text()
		if stage.is_empty():
			return text
		return "%s | %s" % [text, stage]

	## The current main-chain stage as one line, "" once the chain is done.
	func main_tracker_text() -> String:
		if main_index >= main_quests.size():
			return ""
		var stage: Dictionary = main_quests[main_index]
		return "Jejak Bayangan (%d/%d): %s: %s (%d/%d)" % [
			main_index + 1, main_quests.size(), stage["title"], _describe(stage),
			mini(stage["progress"], stage["needed"]), stage["needed"],
		]

	## Goal line of `quest`, e.g. "Kumpulkan 8 Kayu".
	func _describe(quest: Dictionary) -> String:
		match quest["goal_type"]:
			QuestGoalType.GATHER:
				return "Kumpulkan %d %s" % [quest["needed"], Inventory.item_name(quest["item"])]
			QuestGoalType.CRAFT:
				return "Buat %s" % Inventory.item_name(quest["item"])
			QuestGoalType.KILL:
				return "Kalahkan %d bayangan" % quest["needed"]
			QuestGoalType.SURVIVE_NIGHT:
				return "Bertahan sampai malam ke-%d" % quest["needed"]
		return ""
