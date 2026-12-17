extends TestCase
## Bot tests: the IntentFrame defaults, the pure priority picker over
## synthetic snapshots, the 0.2 s decision cadence (Task 23) and
## gather/explore steering with the anti-stuck sidestep (Task 24).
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


# ---------------------------------------------------------------------------
# Task 25: combat, survival and sleep
# ---------------------------------------------------------------------------


func test_fight_approaches_faces_and_attacks() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_fight"):
		check(false, "bot must expose act_fight(s, frame)")
		return
	# 5 m out: close the distance, face the enemy, sprint, no attack yet.
	var frame = bot.decide(_snap({"night": true, "enemies": [Vector3(5.0, 0.0, 0.0)]}), 0.2)
	check(frame.move.x > 0.9, "walks toward the enemy")
	check_almost(frame.face_yaw, PI / 2.0, 0.001, "faces the enemy")
	check_eq(frame.sprint, true, "sprints to close the gap")
	check_eq(frame.attack, false, "no attack from 5 m")
	# 2.4 m: inside the 2.6 m cone, still outside the 2.2 m standoff.
	frame = bot.decide(_snap({"night": true, "enemies": [Vector3(2.4, 0.0, 0.0)]}), 0.2)
	check(frame.move.x > 0.9, "still approaches at 2.4 m")
	check_eq(frame.attack, true, "attacks inside the 2.6 m cone")
	# 2.0 m: close enough, stand at the standoff and keep striking.
	frame = bot.decide(_snap({"night": true, "enemies": [Vector3(2.0, 0.0, 0.0)]}), 0.2)
	check_eq(frame.move, Vector2.ZERO, "stops at the 2.2 m standoff")
	check_eq(frame.attack, true, "keeps attacking")
	check_almost(frame.face_yaw, PI / 2.0, 0.001, "still faces the enemy")
	# With several enemies the nearest one is faced and chased.
	frame = bot.decide(_snap({"night": true,
			"enemies": [Vector3(-6.0, 0.0, 0.0), Vector3(0.0, 0.0, 5.0)]}), 0.2)
	check(frame.move.y > 0.9, "heads for the nearest enemy")
	check_almost(frame.face_yaw, 0.0, 0.001, "faces the nearest enemy")


func test_flee_runs_away_and_stays_by_campfire() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_flee"):
		check(false, "bot must expose act_flee(s, frame)")
		return
	var s := _snap({"hp": 10.0, "night": true, "enemies": [Vector3(5.0, 0.0, 0.0)]})
	check_eq(bot.priority_choice(s), bot.Action.FLEE, "critical hp without food flees")
	var frame = bot.decide(s, 0.2)
	check_almost(frame.move.x, -1.0, 0.001, "runs straight away from the enemy")
	check_almost(frame.move.length(), 1.0, 0.001, "flees at full direction length")
	# The campfire heals: stay next to it instead of running.
	s = _snap({"hp": 10.0, "night": true, "near_campfire": true,
			"enemies": [Vector3(5.0, 0.0, 0.0)]})
	check_eq(bot.priority_choice(s), bot.Action.FLEE, "critical hp still picks FLEE")
	frame = bot.decide(s, 0.2)
	check_eq(frame.move, Vector2.ZERO, "stays put next to the campfire")


func test_eat_prefers_stew_and_counts_potion() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_eat"):
		check(false, "bot must expose act_eat(s, frame)")
		return
	# Critical HP with both foods: the stew heals more than the berries.
	var inv := Inventory.new()
	inv.add(Inventory.ItemId.STEW, 1)
	inv.add(Inventory.ItemId.BERRY, 1)
	var s := _snap({"hp": 20.0, "inventory": inv})
	check_eq(bot.priority_choice(s), bot.Action.EAT, "critical hp eats")
	var frame = bot.decide(s, 0.2)
	check_eq(frame.eat, Inventory.ItemId.STEW, "stew before berries")
	check_eq(frame.quick_eat, false, "a targeted eat, not the quick one")
	# A potion counts as food and goes through the quick-eat order.
	s = _snap({"hp": 20.0, "inventory": _with_item(Inventory.ItemId.POTION)})
	check_eq(bot.priority_choice(s), bot.Action.EAT, "a potion counts as food")
	frame = bot.decide(s, 0.2)
	check_eq(frame.eat, -1, "no targeted eat for a potion")
	check_eq(frame.quick_eat, true, "the potion is eaten via quick eat")
	# Low hunger with only a potion still asks for the quick eat.
	s = _snap({"hunger": 30.0, "inventory": _with_item(Inventory.ItemId.POTION)})
	check_eq(bot.priority_choice(s), bot.Action.EAT, "hungry and holding a potion")
	check_eq(bot.decide(s, 0.2).quick_eat, true, "quick eats at low hunger")


func test_sleep_only_at_night_hurt_near_bed() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_sleep"):
		check(false, "bot must expose act_sleep(s, frame)")
		return
	var bed := [{"kind": Inventory.ItemId.BEDROLL, "pos": Vector3(2.0, 0.0, 0.0), "yaw": 0.0}]
	var s := _snap({"night": true, "hp": 32.0, "buildings": bed})
	check_eq(bot.priority_choice(s), bot.Action.SLEEP, "night + hurt + bedroll -> SLEEP")
	check_eq(bot.decide(s, 0.2).sleep, true, "asks to sleep next to the bedroll")
	check_eq(bot.decide(s, 1.0 / 60.0).sleep, false, "the sleep edge is not repeated")
	# Placed but far: walk to the bedroll, never sleep from 10 m.
	bed = [{"kind": Inventory.ItemId.BEDROLL, "pos": Vector3(10.0, 0.0, 0.0), "yaw": 0.0}]
	s = _snap({"night": true, "hp": 32.0, "buildings": bed})
	var frame = bot.decide(s, 0.2)
	check_eq(frame.sleep, false, "no sleep from 10 m")
	check(frame.move.x > 0.9, "walks to the bedroll")
	# Neither daytime nor a healthy bot sleeps.
	check_eq(bot.decide(_snap({"night": false, "hp": 32.0, "buildings": bed}), 0.2).sleep,
			false, "no sleep during the day")
	check_eq(bot.decide(_snap({"night": true, "hp": 80.0, "buildings": bed}), 0.2).sleep,
			false, "no sleep at healthy hp")
	# A snapshot that flags the bed directly is honoured too.
	bot._fresh_decision = true
	frame = bot.IntentFrame.new()
	bot.act_sleep(_snap({"night": true, "hp": 32.0, "near_bed": true}), frame)
	check_eq(frame.sleep, true, "a near_bed flag counts as being next to the bedroll")


# ---------------------------------------------------------------------------
# Task 24: gather/explore + anti-stuck
# ---------------------------------------------------------------------------


## A snapshot with the bot at `bot_pos` and a tree at `resource_pos`.
func _resource_snap(bot_pos: Vector3, resource_pos: Vector3) -> Dictionary:
	return _snap({"pos": bot_pos, "nearest_resource": {
		"index": 0, "pos": resource_pos, "kind": World.ResourceKind.TREE}})


func test_gather_walks_then_interacts_in_range() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_gather"):
		check(false, "bot must expose act_gather(s, frame)")
		return
	var frame = bot.decide(_resource_snap(Vector3.ZERO, Vector3(0.0, 0.0, 8.0)), 0.2)
	check(frame.move.y > 0.9, "walks toward the resource")
	check_eq(frame.interact, false, "no interact from 8 m away")
	frame = bot.decide(_resource_snap(Vector3(0.0, 0.0, 6.0), Vector3(0.0, 0.0, 8.0)), 0.2)
	check_eq(frame.interact, true, "holds interact within 2.6 m")
	check_eq(frame.move, Vector2.ZERO, "stands still while gathering")


func test_steer_toward_normalizes_world_direction() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("steer_toward"):
		check(false, "bot must expose steer_toward(target, s, frame)")
		return
	var frame = bot.IntentFrame.new()
	bot.steer_toward(Vector3(3.0, 0.0, 4.0), _snap(), frame)
	check_almost(frame.move.x, 0.6, 0.001, "x component of the unit direction")
	check_almost(frame.move.y, 0.8, 0.001, "y component is world z")
	frame = bot.IntentFrame.new()
	bot.steer_toward(Vector3.ZERO, _snap(), frame)
	check_eq(frame.move, Vector2.ZERO, "no move when the target is reached")


func test_explore_picks_and_replaces_waypoints() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_explore"):
		check(false, "bot must expose act_explore(s, frame)")
		return
	bot.rng = GameRng.new_seeded(1234)
	var s := _snap()
	var frame = bot.IntentFrame.new()
	bot.act_explore(s, frame)
	var first: Vector3 = bot.waypoint
	check(first != Vector3.ZERO, "a fresh explore picks a real waypoint, not ZERO")
	check(frame.move.length() > 0.9, "steers toward the waypoint")
	check(frame.move.distance_to(Vector2(first.x, first.z).normalized()) < 0.01,
			"move points at the waypoint")
	s["pos"] = first
	bot.act_explore(s, frame)
	check(bot.waypoint != first, "a reached waypoint is replaced")


func test_explore_waypoints_stay_inside_the_world() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_explore"):
		check(false, "bot must expose act_explore(s, frame)")
		return
	bot.rng = GameRng.new_seeded(99)
	var s := _snap()
	var frame = bot.IntentFrame.new()
	var inside := true
	var limit := World.WORLD_HALF - 2.0
	for i in 100:
		bot.act_explore(s, frame)
		inside = inside and absf(bot.waypoint.x) <= limit and absf(bot.waypoint.z) <= limit
		s["pos"] = bot.waypoint
	check(inside, "waypoints always stay inside the ±78 m world")


func test_stuck_detector_fires_after_one_second_still() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("detect_stuck"):
		check(false, "bot must expose detect_stuck(s, dt)")
		return
	var s := _snap()
	var fired := false
	for i in 9:
		fired = fired or bot.detect_stuck(s, 0.1)
	check_eq(fired, false, "not stuck before a full second without motion")
	check_eq(bot.detect_stuck(s, 0.1), true, "stuck after 1 s without moving")


func test_stuck_detector_resets_when_moving() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("detect_stuck"):
		check(false, "bot must expose detect_stuck(s, dt)")
		return
	var still := _snap()
	var fired := false
	for i in 4:
		fired = fired or bot.detect_stuck(still, 0.2)
	check_eq(fired, false, "0.8 s still is not stuck")
	var moved := _snap({"pos": Vector3(5.0, 0.0, 5.0)})
	bot.detect_stuck(moved, 0.2)
	for i in 4:
		fired = fired or bot.detect_stuck(moved, 0.2)
	check_eq(fired, false, "moving restarts the 1 s window")


func test_anti_stuck_sidesteps_then_resumes() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_explore") or not bot.has_method("detect_stuck"):
		check(false, "bot must expose act_explore and detect_stuck")
		return
	bot.rng = GameRng.new_seeded(4242)
	var s := _snap()
	var direct: Vector2 = bot.decide(s, 0.2).move
	check(direct.length() > 0.9, "explore starts moving")
	var t := 0.2
	var mid := direct
	while t < 1.2:
		mid = bot.decide(s, 0.1).move
		t += 0.1
	check_almost(absf(rad_to_deg(mid.angle_to(direct))), 60.0, 1.0,
			"sidesteps 60° after being stuck for 1 s")
	var after := mid
	while t < 1.6:
		after = bot.decide(s, 0.1).move
		t += 0.1
	check(after.distance_to(direct) < 0.01, "resumes direct steering after the 0.5 s sidestep")


func test_standing_still_cancels_the_sidestep() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_explore") or not bot.has_method("detect_stuck"):
		check(false, "bot must expose act_explore and detect_stuck")
		return
	bot.rng = GameRng.new_seeded(4242)
	var s := _snap()
	var direct: Vector2 = bot.decide(s, 0.2).move
	var t := 0.2
	while t < 1.2:
		bot.decide(s, 0.1)
		t += 0.1
	# The bot reaches a resource and stops: standing still is not stuck.
	var gather := _resource_snap(Vector3.ZERO, Vector3(0.0, 0.0, 2.0))
	check_eq(bot.decide(gather, 0.2).interact, true, "gathers while standing")
	var resumed = bot.decide(s, 0.2)
	check(resumed.move.distance_to(direct) < 0.01, "no stale sidestep after standing still")


# ---------------------------------------------------------------------------
# Task 26: crafting and placement
# ---------------------------------------------------------------------------


## An inventory holding one of every item in `items`, plus the
## [[id, count], ...] `materials`.
func _with_items(items: Array, materials: Array = []) -> Inventory:
	var inv := Inventory.new()
	for item in items:
		inv.add(item, 1)
	for entry in materials:
		inv.add(entry[0], entry[1])
	return inv


## Everything before the spear owned plus spear materials and a carried
## workbench: the spear is the only waiting upgrade.
func _spear_ready_inv() -> Inventory:
	return _with_items([
		Inventory.ItemId.AXE, Inventory.ItemId.PICKAXE, Inventory.ItemId.SWORD,
		Inventory.ItemId.CAMPFIRE, Inventory.ItemId.WORKBENCH,
		Inventory.ItemId.WALL, Inventory.ItemId.FLOOR,
	], [[Inventory.ItemId.WOOD, 4], [Inventory.ItemId.STONE, 2], [Inventory.ItemId.ESSENCE, 1]])


func test_craft_targets_the_first_missing_upgrade() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_craft"):
		check(false, "bot must expose act_craft(s, frame)")
		return
	# 3 wood: the axe, the first upgrade in the priority order.
	var s := _snap({"inventory": _with_item(Inventory.ItemId.WOOD, 3)})
	check_eq(bot.priority_choice(s), bot.Action.CRAFT, "materials for an axe -> CRAFT")
	check_eq(bot.decide(s, 0.2).craft, Inventory.ItemId.AXE, "crafts the axe")
	# The axe owned: the same materials plus stone target the pickaxe.
	var inv := _with_item(Inventory.ItemId.AXE)
	inv.add(Inventory.ItemId.WOOD, 3)
	inv.add(Inventory.ItemId.STONE, 2)
	s = _snap({"inventory": inv})
	check_eq(bot.priority_choice(s), bot.Action.CRAFT, "still something to craft")
	check_eq(bot.decide(s, 0.2).craft, Inventory.ItemId.PICKAXE,
			"the axe is owned, the pickaxe is next")


func test_craft_edge_fires_once_per_decision() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_craft"):
		check(false, "bot must expose act_craft(s, frame)")
		return
	var s := _snap({"inventory": _with_item(Inventory.ItemId.WOOD, 3)})
	check_eq(bot.decide(s, 0.2).craft, Inventory.ItemId.AXE, "the decision frame crafts")
	check_eq(bot.decide(s, 1.0 / 60.0).craft, -1, "the craft edge is not repeated")
	check_eq(bot.decide(s, 1.0 / 60.0).craft, -1, "still held inside the interval")
	check_eq(bot.decide(s, 0.2).craft, Inventory.ItemId.AXE, "a new decision re-emits it")


func test_station_recipe_waits_for_its_station() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_place") or not bot.has_method("act_craft"):
		check(false, "bot must expose act_place(s, frame) and act_craft(s, frame)")
		return
	var inv := _spear_ready_inv()
	var s := _snap({"inventory": inv})
	check_eq(bot.priority_choice(s), bot.Action.PLACE,
			"no bench nearby -> place the carried one before the spear")
	var frame = bot.decide(s, 0.2)
	check_eq(frame.place, Inventory.ItemId.WORKBENCH, "places the workbench")
	check_eq(frame.craft, -1, "the spear is not crafted without a workbench")
	check_eq(bot.decide(s, 1.0 / 60.0).place, -1, "the place edge is not repeated")
	# With the bench in reach the spear becomes the craft target.
	s = _snap({"inventory": inv, "near_workbench": true})
	check_eq(bot.priority_choice(s), bot.Action.CRAFT, "near the bench -> CRAFT")
	check_eq(bot.decide(s, 0.2).craft, Inventory.ItemId.SPEAR, "crafts the spear")
	# A spear already owned is not a reason to place the bench.
	inv.add(Inventory.ItemId.SPEAR, 1)
	s = _snap({"inventory": inv})
	check_eq(bot.decide(s, 0.2).place, -1, "no workbench for an owned spear")


func test_workbench_placed_only_for_a_waiting_recipe() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_place"):
		check(false, "bot must expose act_place(s, frame)")
		return
	# A carried workbench with no station recipe waiting: keep walking.
	var s := _snap({"inventory": _with_item(Inventory.ItemId.WORKBENCH)})
	check_eq(bot.priority_choice(s), bot.Action.EXPLORE, "no waiting recipe -> no placement")
	check_eq(bot.decide(s, 0.2).place, -1, "nothing to place")
	# Even with a waiting recipe, a workbench in reach is not duplicated.
	s = _snap({"inventory": _spear_ready_inv(), "near_workbench": true})
	check_eq(bot.decide(s, 0.2).place, -1, "no duplicate workbench next to one")


func test_campfire_placement_at_night() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_place"):
		check(false, "bot must expose act_place(s, frame)")
		return
	var s := _snap({"night": true, "inventory": _with_item(Inventory.ItemId.CAMPFIRE)})
	check_eq(bot.priority_choice(s), bot.Action.PLACE, "night without a fire -> PLACE")
	check_eq(bot.decide(s, 0.2).place, Inventory.ItemId.CAMPFIRE, "places the campfire")
	check_eq(bot.decide(s, 1.0 / 60.0).place, -1, "the place edge is not repeated")
	# Beside an existing fire, or with none carried, nothing is placed.
	s = _snap({"night": true, "near_campfire": true,
			"inventory": _with_item(Inventory.ItemId.CAMPFIRE)})
	check_eq(bot.decide(s, 0.2).place, -1, "no duplicate campfire")
	s = _snap({"night": true})
	check_eq(bot.decide(s, 0.2).place, -1, "nothing carried, nothing placed")


func test_campfire_placement_for_a_campfire_recipe() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_place") or not bot.has_method("act_craft"):
		check(false, "bot must expose act_place(s, frame) and act_craft(s, frame)")
		return
	# Daytime, 3 berries and a carried fire: the stew is gated on the fire.
	var inv := _with_item(Inventory.ItemId.CAMPFIRE)
	inv.add(Inventory.ItemId.BERRY, 3)
	var s := _snap({"inventory": inv})
	check_eq(bot.priority_choice(s), bot.Action.PLACE, "the stew needs a campfire -> PLACE")
	check_eq(bot.decide(s, 0.2).place, Inventory.ItemId.CAMPFIRE, "places it for the stew")
	# With the fire in reach the stew is crafted instead.
	s = _snap({"inventory": inv, "near_campfire": true})
	check_eq(bot.priority_choice(s), bot.Action.CRAFT, "near the fire -> CRAFT")
	check_eq(bot.decide(s, 0.2).craft, Inventory.ItemId.STEW, "crafts the stew")
	# A stew already carried is not a reason to place or craft another.
	inv.add(Inventory.ItemId.STEW, 1)
	s = _snap({"inventory": inv})
	check_eq(bot.decide(s, 0.2).place, -1, "no fire for an owned stew")


func test_bedroll_placement_when_sleepy() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	if not bot.has_method("act_place"):
		check(false, "bot must expose act_place(s, frame)")
		return
	var s := _snap({"night": true, "hp": 32.0,
			"inventory": _with_item(Inventory.ItemId.BEDROLL)})
	check_eq(bot.priority_choice(s), bot.Action.PLACE, "hurt at night with a bedroll -> PLACE")
	check_eq(bot.decide(s, 0.2).place, Inventory.ItemId.BEDROLL, "places the bedroll")
	# Nothing carried, daytime or healthy: no bedroll placed.
	check_eq(bot.decide(_snap({"night": true, "hp": 32.0}), 0.2).place, -1,
			"nothing carried")
	check_eq(bot.decide(_snap({"night": false, "hp": 32.0,
			"inventory": _with_item(Inventory.ItemId.BEDROLL)}), 0.2).place, -1,
			"no bedroll during the day")
	check_eq(bot.decide(_snap({"night": true, "hp": 80.0,
			"inventory": _with_item(Inventory.ItemId.BEDROLL)}), 0.2).place, -1,
			"no bedroll at healthy hp")
	# A placed bedroll is not duplicated.
	var bed := [{"kind": Inventory.ItemId.BEDROLL, "pos": Vector3(10.0, 0.0, 0.0), "yaw": 0.0}]
	check_eq(bot.decide(_snap({"night": true, "hp": 32.0, "buildings": bed,
			"inventory": _with_item(Inventory.ItemId.BEDROLL)}), 0.2).place, -1,
			"no second bedroll")


# ---------------------------------------------------------------------------
# Task 27: quest pursuit
# ---------------------------------------------------------------------------


## A snapshot with `inventory` and an active craft quest for `item`.
func _quest_snap(item: int, inventory: Inventory) -> Dictionary:
	return _snap({
		"inventory": inventory,
		"quest": {"index": 1, "goal_type": Progression.QuestLog.QuestGoalType.CRAFT,
				"item": item, "needed": 1, "progress": 0},
	})


func test_craft_quest_is_pursued_even_when_owned() -> void:
	var bot = _new_bot()
	check(bot != null, "bot.gd must load")
	if bot == null:
		return
	# The axe is owned and the quest still asks for it: craft another one.
	var s := _quest_snap(Inventory.ItemId.AXE, _with_item(Inventory.ItemId.AXE, 1))
	s["inventory"].add(Inventory.ItemId.WOOD, 3)
	check_eq(bot.priority_choice(s), bot.Action.CRAFT, "the active craft quest -> CRAFT")
	check_eq(bot.decide(s, 0.2).craft, Inventory.ItemId.AXE, "crafts the quest item again")
	# Without the materials the quest does not starve normal behavior.
	s = _quest_snap(Inventory.ItemId.AXE, _with_item(Inventory.ItemId.AXE, 1))
	check_eq(bot.priority_choice(s), bot.Action.EXPLORE, "no materials -> normal behavior")
	# A non-craft quest is ignored by the rule.
	s = _snap({"quest": {"index": 0, "goal_type": Progression.QuestLog.QuestGoalType.GATHER,
			"item": Inventory.ItemId.WOOD, "needed": 8, "progress": 0}})
	check_eq(bot.priority_choice(s), bot.Action.EXPLORE, "a gather quest adds no craft")
	# Snapshots without quest info (older callers) still work.
	check_eq(bot.priority_choice(_snap()), bot.Action.EXPLORE, "no quest key -> no crash")
