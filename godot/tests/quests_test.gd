extends TestCase
## Quest chain tests, mirroring the Rust quest tests in src/progression.rs
## plus the owner-approved fix: NIGHT_SURVIVED carries the number of nights
## already survived (not the day number), so the second-night quest completes
## only after the second night.

const Event := Progression.QuestLog.QuestEventType
const Goal := Progression.QuestLog.QuestGoalType


func _new_log() -> Progression.QuestLog:
	return Progression.QuestLog.new()


## Completes quests 1-4 (gather wood, axe, five kills, campfire).
func _finish_through_campfire(log: Progression.QuestLog) -> void:
	log.on_event(Event.GATHERED, Inventory.ItemId.WOOD, 8)
	log.on_event(Event.CRAFTED, Inventory.ItemId.AXE, 1)
	for i in 5:
		log.on_event(Event.KILLED, -1, 1)
	log.on_event(Event.CRAFTED, Inventory.ItemId.CAMPFIRE, 1)


func test_quest_chain_matches_the_spec() -> void:
	var log := _new_log()
	var expected := [
		# title, goal type, goal item, needed, reward xp, reward item, reward count
		["Langkah Pertama", Goal.GATHER, Inventory.ItemId.WOOD, 8, 25.0, Inventory.ItemId.BERRY, 3],
		["Bekal Bertahan", Goal.CRAFT, Inventory.ItemId.AXE, 1, 35.0, Inventory.ItemId.FIBER, 3],
		["Bayangan di Malam Hari", Goal.KILL, -1, 5, 60.0, Inventory.ItemId.ESSENCE, 2],
		["Titik Aman", Goal.CRAFT, Inventory.ItemId.CAMPFIRE, 1, 50.0, Inventory.ItemId.STONE, 5],
		["Melewati Malam", Goal.SURVIVE_NIGHT, -1, 2, 100.0, Inventory.ItemId.POTION, 2],
	]
	check_eq(log.quests.size(), 5, "the chain has five quests")
	check_eq(log.quests.size(), expected.size(), "five quests exactly as the spec")
	for i in mini(log.quests.size(), expected.size()):
		var q: Dictionary = log.quests[i]
		check_eq(q["title"], expected[i][0], "quest %d title" % i)
		check_eq(q["goal_type"], expected[i][1], "quest %d goal type" % i)
		check_eq(q["item"], expected[i][2], "quest %d goal item" % i)
		check_eq(q["needed"], expected[i][3], "quest %d needed count" % i)
		check_almost(q["reward_xp"], expected[i][4], 1e-4, "quest %d reward xp" % i)
		check_eq(q["reward_item"], expected[i][5], "quest %d reward item" % i)
		check_eq(q["reward_count"], expected[i][6], "quest %d reward count" % i)
		check_eq(q["progress"], 0, "quest %d starts at zero progress" % i)
	check_eq(log.index, 0, "the chain starts at the first quest")
	check_eq(log.current()["title"], "Langkah Pertama", "current is the first quest")


func test_gather_quest_progresses_and_completes_once() -> void:
	var log := _new_log()
	check(log.on_event(Event.GATHERED, Inventory.ItemId.WOOD, 5).is_empty(), "5/8 is no reward")
	check_eq(log.quests[0]["progress"], 5, "gather progress counted")
	check(log.on_event(Event.GATHERED, Inventory.ItemId.STONE, 5).is_empty(), "wrong item does nothing")
	check_eq(log.quests[0]["progress"], 5, "wrong item leaves progress alone")
	var reward: Dictionary = log.on_event(Event.GATHERED, Inventory.ItemId.WOOD, 3)
	check_almost(reward.get("xp", 0.0), 25.0, 1e-4, "gather quest xp reward")
	check_eq(reward.get("item"), Inventory.ItemId.BERRY, "gather quest item reward")
	check_eq(reward.get("item_count"), 3, "gather quest item count")
	check_eq(log.index, 1, "reward advances the chain")
	check(log.on_event(Event.GATHERED, Inventory.ItemId.WOOD, 3).is_empty(), "completes only once")


func test_craft_quest_needs_the_right_item() -> void:
	var log := _new_log()
	log.on_event(Event.GATHERED, Inventory.ItemId.WOOD, 8)  # finish quest 1
	check(log.on_event(Event.CRAFTED, Inventory.ItemId.SWORD, 1).is_empty(), "wrong craft does nothing")
	check_eq(log.quests[1]["progress"], 0, "wrong craft leaves progress alone")
	var reward: Dictionary = log.on_event(Event.CRAFTED, Inventory.ItemId.AXE, 1)
	check_almost(reward.get("xp", 0.0), 35.0, 1e-4, "craft quest xp reward")
	check_eq(reward.get("item"), Inventory.ItemId.FIBER, "craft quest item reward")
	check_eq(reward.get("item_count"), 3, "craft quest item count")


func test_kill_quest_counts_each_kill() -> void:
	var log := _new_log()
	log.on_event(Event.GATHERED, Inventory.ItemId.WOOD, 8)
	log.on_event(Event.CRAFTED, Inventory.ItemId.AXE, 1)
	for i in 4:
		check(log.on_event(Event.KILLED, -1, 1).is_empty(), "kill %d of 5 is no reward" % (i + 1))
	check_eq(log.quests[2]["progress"], 4, "every kill counted")
	var reward: Dictionary = log.on_event(Event.KILLED, -1, 1)
	check_almost(reward.get("xp", 0.0), 60.0, 1e-4, "kill quest xp reward")
	check_eq(reward.get("item"), Inventory.ItemId.ESSENCE, "kill quest item reward")
	check_eq(reward.get("item_count"), 2, "kill quest item count")


func test_night_quest_needs_second_night() -> void:
	var log := _new_log()
	_finish_through_campfire(log)
	check_eq(log.index, 4, "night quest is current")
	check_eq(log.current()["title"], "Melewati Malam", "current is the night quest")
	check(log.on_event(Event.NIGHT_SURVIVED, -1, 1).is_empty(), "one night survived is not enough")
	check(log.on_event(Event.NIGHT_SURVIVED, -1, 1).is_empty(), "still only one night survived")
	check_eq(log.index, 4, "quest stays open after the first night")
	check_eq(log.quests[4]["progress"], 0, "no progress before the target")
	var reward: Dictionary = log.on_event(Event.NIGHT_SURVIVED, -1, 2)
	check_almost(reward.get("xp", 0.0), 100.0, 1e-4, "night quest xp reward")
	check_eq(reward.get("item"), Inventory.ItemId.POTION, "night quest item reward")
	check_eq(reward.get("item_count"), 2, "night quest item count")
	check_eq(log.index, 5, "second night completes the chain")


func test_tracker_shows_progress() -> void:
	var log := _new_log()
	log.on_event(Event.GATHERED, Inventory.ItemId.WOOD, 3)
	var text := log.tracker_text()
	check(text.contains("3/8"), "tracker shows 3/8: %s" % text)
	check(text.contains("Langkah Pertama"), "tracker shows the quest title: %s" % text)


func test_tracker_after_all_quests() -> void:
	var log := _new_log()
	_finish_through_campfire(log)
	log.on_event(Event.NIGHT_SURVIVED, -1, 2)
	check_eq(log.tracker_text(), "Semua quest selesai!", "completion line")
	check(log.current().is_empty(), "no current quest once the chain is done")
	check(log.on_event(Event.GATHERED, Inventory.ItemId.WOOD, 1).is_empty(), "events after the chain do nothing")
