extends TestCase
## Bot core tests (Task 23): the IntentFrame defaults, the pure priority
## picker over synthetic snapshots and the 0.2 s decision cadence.
## bot.gd is loaded dynamically so its absence fails these checks instead
## of breaking the whole runner (the same pattern as main_test.gd).

const BOT_PATH := "res://scripts/bot.gd"


## A bare Bot instance, or null when bot.gd is missing.
func _new_bot():
	var script: Script = load(BOT_PATH)
	if script == null:
		return null
	return script.new()


## A synthetic snapshot with the same keys Game.snapshot() produces,
## overridable per test.
func _snap(overrides: Dictionary = {}) -> Dictionary:
	var s := {
		"pos": Vector3.ZERO,
		"hp": 100.0,
		"max_hp": 100.0,
		"hunger": 100.0,
		"stamina": 100.0,
		"inventory": Inventory.new(),
		"enemies": [],
		"night": false,
		"day": 1,
		"near_campfire": false,
		"near_workbench": false,
		"nearest_resource": {},
		"buildings": [],
		"dead": false,
	}
	s.merge(overrides, true)
	return s


## An inventory holding `n` of `item`.
func _with_item(item: int, n := 1) -> Inventory:
	var inv := Inventory.new()
	inv.add(item, n)
	return inv


func test_intent_frame_defaults() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	var frame = bot.IntentFrame.new()
	check_eq(frame.move, Vector2.ZERO, "move starts at zero")
	check_eq(frame.face_yaw, null, "no facing override by default")
	check_eq(frame.sprint, false, "sprint off")
	check_eq(frame.jump, false, "jump off")
	check_eq(frame.interact, false, "interact off")
	check_eq(frame.attack, false, "attack off")
	check_eq(frame.quick_eat, false, "quick eat off")
	check_eq(frame.respawn, false, "respawn off")
	check_eq(frame.sleep, false, "sleep off")
	check_eq(frame.craft, -1, "no craft by default")
	check_eq(frame.place, -1, "no place by default")
	check_eq(frame.eat, -1, "no eat by default")


func test_dead_respawns_first() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	var s := _snap({"dead": true, "hp": 1.0, "hunger": 0.0})
	check_eq(bot.priority_choice(s), bot.Action.RESPAWN, "dead -> RESPAWN")
	var frame = bot.decide(s, 0.2)
	check_eq(frame.respawn, true, "the frame asks for a respawn")


func test_critical_hp_eats_stew_then_berry() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	var s := _snap({"hp": 20.0, "inventory": _with_item(Inventory.ItemId.STEW)})
	check_eq(bot.priority_choice(s), bot.Action.EAT, "critical hp with stew -> EAT")
	var frame = bot.decide(s, 0.2)
	check_eq(frame.eat, Inventory.ItemId.STEW, "eats the stew")
	check_eq(frame.quick_eat, false, "a targeted eat, not the quick one")
	s = _snap({"hp": 20.0, "inventory": _with_item(Inventory.ItemId.BERRY)})
	check_eq(bot.decide(s, 0.2).eat, Inventory.ItemId.BERRY, "falls back to berries")
	check_eq(bot.priority_choice(_snap({"hp": 20.0})), bot.Action.FLEE,
			"critical hp without food -> FLEE")


func test_low_hunger_quick_eats() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	var s := _snap({"hunger": 30.0, "inventory": _with_item(Inventory.ItemId.BERRY)})
	check_eq(bot.priority_choice(s), bot.Action.EAT, "hunger < 35 with food -> EAT")
	check_eq(bot.decide(s, 0.2).quick_eat, true, "uses the quick-eat order")
	check_eq(bot.priority_choice(_snap({"hunger": 30.0})), bot.Action.EXPLORE,
			"hunger without food does not eat")


func test_night_enemy_fights() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	var s := _snap({"night": true, "enemies": [Vector3(5.0, 0.0, 0.0)]})
	check_eq(bot.priority_choice(s), bot.Action.FIGHT, "night + enemy -> FIGHT")
	var frame = bot.decide(s, 0.2)
	check(frame.move.x > 0.9, "moves toward the enemy")
	check_eq(bot.priority_choice(_snap({"night": false, "enemies": [Vector3(5.0, 0.0, 0.0)]})),
			bot.Action.EXPLORE, "a daytime enemy is ignored")
	check_eq(bot.priority_choice(_snap({"night": true, "enemies": [Vector3(20.0, 0.0, 0.0)]})),
			bot.Action.EXPLORE, "a far enemy is ignored")


func test_nearest_resource_gathers() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	var s := _snap({"nearest_resource": {
		"index": 0, "pos": Vector3(0.0, 0.0, 8.0), "kind": World.ResourceKind.TREE}})
	check_eq(bot.priority_choice(s), bot.Action.GATHER, "resource in range -> GATHER")
	var frame = bot.decide(s, 0.2)
	check(frame.move.y > 0.9, "moves toward the resource")
	check_eq(bot.priority_choice(_snap({"nearest_resource": {
		"index": 0, "pos": Vector3(0.0, 0.0, 60.0), "kind": World.ResourceKind.TREE}})),
		bot.Action.EXPLORE, "a resource beyond 40 m is not worth a trip")


func test_craftable_upgrade() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	var s := _snap({"inventory": _with_item(Inventory.ItemId.WOOD, 3)})
	check_eq(bot.priority_choice(s), bot.Action.CRAFT, "materials for an axe -> CRAFT")
	# With every wood-only upgrade owned, 3 wood is not enough for the rest.
	var owned := _snap({"inventory": _with_item(Inventory.ItemId.AXE)})
	owned["inventory"].add(Inventory.ItemId.WALL, 1)
	owned["inventory"].add(Inventory.ItemId.FLOOR, 1)
	owned["inventory"].add(Inventory.ItemId.WOOD, 3)
	check_eq(bot.priority_choice(owned), bot.Action.EXPLORE, "owned upgrades are not crafted again")


func test_nothing_to_do_explores() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	check_eq(bot.priority_choice(_snap()), bot.Action.EXPLORE, "an empty world -> EXPLORE")


func test_priority_order_beats_lower_rules() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	var s := _snap({"dead": true, "hp": 10.0, "night": true, "enemies": [Vector3(2.0, 0.0, 0.0)]})
	check_eq(bot.priority_choice(s), bot.Action.RESPAWN, "dead beats everything")
	s = _snap({"hp": 10.0, "night": true, "enemies": [Vector3(2.0, 0.0, 0.0)]})
	check_eq(bot.priority_choice(s), bot.Action.FLEE,
			"critical hp without food flees before fighting")
	s = _snap({"night": true, "enemies": [Vector3(5.0, 0.0, 0.0)],
			"nearest_resource": {"index": 0, "pos": Vector3(3.0, 0.0, 0.0), "kind": 0}})
	check_eq(bot.priority_choice(s), bot.Action.FIGHT, "an enemy beats a tree")


func test_sleep_and_placement_rules() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	# Night, hp between 30% and 35%, a bedroll placed -> sleep (rule 8).
	var bed := [{"kind": Inventory.ItemId.BEDROLL, "pos": Vector3(2.0, 0.0, 0.0), "yaw": 0.0}]
	var s := _snap({"night": true, "hp": 32.0, "buildings": bed})
	check_eq(bot.priority_choice(s), bot.Action.SLEEP, "night + hurt + bedroll -> SLEEP")
	# Night, no campfire nearby and a campfire carried -> place it (rule 6).
	s = _snap({"night": true, "inventory": _with_item(Inventory.ItemId.CAMPFIRE)})
	check_eq(bot.priority_choice(s), bot.Action.PLACE, "a campfire at night -> PLACE")


func test_decision_holds_for_0_2_seconds() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	bot.decide(_snap(), 1.0 / 60.0)
	check_eq(bot.action, bot.Action.EXPLORE, "the first decide evaluates immediately")
	bot.decide(_snap({"dead": true}), 0.1)
	check_eq(bot.action, bot.Action.EXPLORE, "the action is held inside the interval")
	bot.decide(_snap({"dead": true}), 0.1)
	check_eq(bot.action, bot.Action.RESPAWN, "re-evaluated after 0.2 s")


func test_edge_intent_fires_once_per_decision() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	var s := _snap({"hp": 20.0, "inventory": _with_item(Inventory.ItemId.STEW)})
	var first = bot.decide(s, 0.2)
	check_eq(first.eat, Inventory.ItemId.STEW, "the decision frame asks to eat the stew")
	var held = bot.decide(s, 1.0 / 60.0)
	check_eq(held.eat, -1, "the eat edge is not repeated before the next decision")
	check_eq(held.move, Vector2.ZERO, "no movement while eating")
