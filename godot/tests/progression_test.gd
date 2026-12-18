extends TestCase
## Level progression tests, mirroring the Rust level tests in
## src/progression.rs (XP curve, level ups carrying the remainder,
## multiple levels from a huge XP grant), plus the four-stage main
## quest chain ("Jejak Bayangan") running beside the side quest chain.

const Event := Progression.QuestLog.QuestEventType


func test_xp_curve_grows_with_level() -> void:
	check(Progression.Level.xp_to_next(2) > Progression.Level.xp_to_next(1), "level 2 costs more than level 1")
	check(Progression.Level.xp_to_next(10) > Progression.Level.xp_to_next(9), "curve keeps growing")
	check(Progression.Level.xp_to_next(1) > 0.0, "first level needs xp")


func test_add_xp_levels_up_and_carries_remainder() -> void:
	var l := Progression.Level.new()
	var need := Progression.Level.xp_to_next(1)
	check_eq(l.add_xp(need - 5.0), 0, "not enough xp to level up")
	check_eq(l.level, 1, "still level 1")
	check_eq(l.add_xp(10.0), 1, "ten more xp levels up")
	check_eq(l.level, 2, "now level 2")
	check_almost(l.xp, 5.0, 1e-4, "remainder carried into the new level")


func test_huge_xp_grants_multiple_levels() -> void:
	var l := Progression.Level.new()
	var gained := l.add_xp(10_000.0)
	check(gained >= 3, "huge xp gives many levels (gained=%d)" % gained)
	check(l.fraction() >= 0.0 and l.fraction() < 1.0, "fraction stays in 0..1")


func test_main_chain_advances_in_order() -> void:
	var log := Progression.QuestLog.new()
	check_eq(log.main_quests.size(), 4, "the main chain has four stages")
	check_eq(log.main_index, 0, "the main chain starts at stage 1")
	log.on_event(Event.CRAFTED, Inventory.ItemId.CAMPFIRE, 1)
	check_eq(log.main_index, 0, "an unrelated event leaves the stage alone")
	log.on_event(Event.GATHERED, Inventory.ItemId.WOOD, 4)
	check_eq(log.main_index, 0, "partial progress does not advance")
	log.on_event(Event.GATHERED, Inventory.ItemId.WOOD, 1)
	check_eq(log.main_index, 1, "stage 1 completes on the fifth wood")
	for i in 2:
		log.on_event(Event.KILLED, -1, 0)
	check_eq(log.main_index, 1, "two of three kills keep stage 2")
	log.on_event(Event.KILLED, -1, 0)
	check_eq(log.main_index, 2, "stage 2 completes on the third kill")
	log.on_event(Event.KILLED, -1, 0)
	check_eq(log.main_index, 2, "extra kills do not skip stage 3")
	log.on_event(Event.CRAFTED, Inventory.ItemId.AXE, 1)
	check_eq(log.main_index, 2, "the wrong craft does not advance")
	log.on_event(Event.CRAFTED, Inventory.ItemId.CAMPFIRE, 1)
	check_eq(log.main_index, 3, "stage 3 completes on the campfire")
	log.on_event(Event.NIGHT_SURVIVED, -1, 1)
	check_eq(log.main_index, 4, "stage 4 completes on the first night")
	log.on_event(Event.GATHERED, Inventory.ItemId.WOOD, 50)
	check_eq(log.main_index, 4, "the main index stops at the end")


func test_main_chain_tracker_text() -> void:
	var log := Progression.QuestLog.new()
	var text := log.tracker_text()
	check(text.contains("Langkah Pertama"), "the side quest line stays: %s" % text)
	check(text.contains("Jejak Bayangan (1/4)"), "the main stage is shown: %s" % text)
	check(text.contains("Jejak Pertama"), "the stage title is shown: %s" % text)
	log.on_event(Event.GATHERED, Inventory.ItemId.WOOD, 5)
	text = log.tracker_text()
	check(text.contains("Jejak Bayangan (2/4)"), "the tracker follows the next stage: %s" % text)
	check(text.contains("Darah Bayangan"), "the next stage title: %s" % text)


func test_main_chain_completion() -> void:
	var log := Progression.QuestLog.new()
	log.on_event(Event.GATHERED, Inventory.ItemId.WOOD, 5)
	for i in 3:
		log.on_event(Event.KILLED, -1, 0)
	log.on_event(Event.CRAFTED, Inventory.ItemId.CAMPFIRE, 1)
	log.on_event(Event.NIGHT_SURVIVED, -1, 1)
	check_eq(log.main_index, 4, "all four stages complete")
	check_eq(log.main_tracker_text(), "", "the finished chain has no stage line")
	check(not log.tracker_text().contains("Jejak Bayangan"), "the tracker drops the finished chain")
	check(log.tracker_text().contains("Langkah Pertama"), "the side chain is unaffected")
