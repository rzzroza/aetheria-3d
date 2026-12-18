extends TestCase
## Game orchestrator tests: world creation, gathering, crafting, combat,
## eating, sleeping, placement, death/respawn, save/load, big-dt safety,
## autosave and the bot snapshot.
##
## Every test builds its own headless world and points the game's save path
## at a scratch file - the real save at user://save.json is never touched.


const TEST_PATH := "user://game_test_save.json"

var _parent: Node3D
var _game: Game


## Builds a fresh headless world without loading a save, then seeds the RNG
## and redirects the save path so the test is deterministic and safe.
func _make() -> Game:
	_parent = Node3D.new()
	_game = Game.new_game(_parent, false)
	_game.save_path = TEST_PATH
	_game.rng = GameRng.new_seeded(12345)
	return _game


func _free_world() -> void:
	if _parent != null:
		_parent.free()
		_parent = null
	_game = null


func _cleanup() -> void:
	_free_world()
	var dir := DirAccess.open("user://")
	if dir != null and dir.file_exists(TEST_PATH.get_file()):
		dir.remove(TEST_PATH.get_file())


func _empty() -> Bot.IntentFrame:
	return Bot.IntentFrame.new()


func _write_json(data: Dictionary) -> void:
	var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


## Sum of every carried stack - used to prove a gather added loot.
func _item_total(inv: Inventory) -> int:
	var total := 0
	for entry in inv.iter():
		total += int(entry[1])
	return total


## Moves resource `index` 1.5 m from the spawn point (every other resource
## stays at least 5 m away, so it is the only one in gather range) and puts
## the player at the origin.
func _put_player_next_to_resource(game: Game, index: int = 0) -> World.ResourceNode:
	var resource: World.ResourceNode = game.resources[index]
	resource.position = Vector3(1.5, 0.0, 0.0)
	game.player.pos = Vector3(0.0, World.terrain_height(0.0, 0.0), 0.0)
	return resource


func test_new_game_builds_the_world() -> void:
	var game := _make()
	check(game.player != null, "player created")
	check_eq(game.player.get_parent(), _parent, "player lives under the parent node")
	check(_parent.get_node_or_null("Terrain") != null, "terrain mesh built")
	check_eq(game.resources.size(), 320, "160 trees + 70 rocks + 90 bushes")
	check_eq(game.buildings.size(), 0, "no buildings at start")
	check_eq(game.time.day, 1, "day starts at 1")
	check_eq(game.level.level, 1, "level starts at 1")
	check_eq(game.quests.index, 0, "first quest active")
	check_eq(game.dead, false, "alive at start")
	check_eq(game.save_timer, 0.0, "save timer starts at 0")
	check_eq(game.bonus_damage, 0.0, "no bonus damage at level 1")
	check_eq(game.inventory.iter(), [], "empty inventory at start")
	_cleanup()


func test_gather_with_interact_held_adds_loot_and_depletes() -> void:
	var game := _make()
	var resource := _put_player_next_to_resource(game)
	resource.kind = World.ResourceKind.TREE
	game.inventory.add(Inventory.ItemId.AXE, 1)
	var intent := _empty()
	intent.interact = true
	var before := _item_total(game.inventory)
	for i in 9:
		game.update(0.1, intent)
	check_eq(resource.depleted, true, "tree chopped down")
	check(resource.node != null and not resource.node.visible, "depleted prop hidden")
	check_almost(resource.respawn, World.resource_respawn_secs(World.ResourceKind.TREE), 1e-3,
		"respawn timer armed")
	check(_item_total(game.inventory) > before, "loot added to the inventory")
	check(game.inventory.count(Inventory.ItemId.WOOD) >= 2, "a tree drops wood")
	check_eq(game.gather_progress, 0.0, "progress resets after the gather")
	check(game.quests.quests[0]["progress"] >= 2, "gathered wood counts for the quest")
	_cleanup()


func test_gather_needs_interact_held() -> void:
	var game := _make()
	var resource := _put_player_next_to_resource(game)
	resource.kind = World.ResourceKind.BUSH
	game.update(0.1, _empty())
	check_almost(game.gather_progress, 0.0, 1e-6, "no progress without interact")
	check_eq(resource.depleted, false, "bush untouched")
	_cleanup()


func test_axe_gather_speed_is_exactly_1_2() -> void:
	var game := _make()
	var resource := _put_player_next_to_resource(game)
	resource.kind = World.ResourceKind.TREE
	var intent := _empty()
	intent.interact = true
	game.update(0.1, intent)
	check_almost(game.gather_progress, 0.05, 1e-4, "bare hands chop a tree at 0.5/s")
	game.inventory.add(Inventory.ItemId.AXE, 1)
	game.update(0.1, intent)
	check_almost(game.gather_progress, 0.17, 1e-4, "the axe sets the speed to 1.2, not a multiplier")
	_cleanup()


func test_craft_intent_uses_the_shared_crafting_path() -> void:
	var game := _make()
	game.inventory.add(Inventory.ItemId.WOOD, 3)
	game.quests.index = 1  # the craft-an-axe quest
	var intent := _empty()
	intent.craft = Inventory.ItemId.AXE
	game.update(0.1, intent)
	check_eq(game.inventory.count(Inventory.ItemId.AXE), 1, "axe crafted")
	check_eq(game.inventory.count(Inventory.ItemId.WOOD), 0, "materials consumed")
	check_eq(game.quests.index, 2, "craft quest completed")
	check_eq(game.inventory.count(Inventory.ItemId.FIBER), 3, "quest reward granted")
	check_eq(intent.craft, -1, "craft edge consumed")
	game.update(0.1, intent)
	check_eq(game.inventory.count(Inventory.ItemId.AXE), 1, "a consumed edge does not craft twice")
	_cleanup()


func test_attack_kills_a_shade_in_front() -> void:
	var game := _make()
	game.time.time = TimeOfDay.DAY_LENGTH_SECS + 1.0  # night
	game.enemies.spawn_timer = 999.0  # no natural spawns during the test
	game.quests.index = 2  # the kill quest
	var node := Node3D.new()
	_parent.add_child(node)
	var enemy := EnemyManager.Enemy.new()
	enemy.node = node
	enemy.pos = game.player.pos + Vector3(0.0, 0.0, 2.0)
	enemy.hp = 5.0
	enemy.kind = EnemyManager.EnemyKind.SHADE
	enemy.xp = 10.0
	enemy.body_mat = StandardMaterial3D.new()
	game.enemies.enemies.append(enemy)
	var intent := _empty()
	intent.attack = true
	game.update(1.0 / 60.0, intent)
	check_eq(game.enemies.enemies.size(), 0, "shade slain")
	check_almost(game.level.xp, 10.0, 1e-4, "kill grants xp")
	check_eq(game.inventory.count(Inventory.ItemId.ESSENCE), 1, "kill drops essence")
	check_eq(game.quests.quests[2]["progress"], 1, "kill counts for the quest")
	check(game.trauma.value() > 0.0, "kill shakes the camera")
	check(game.hit_stop.is_active(), "kill freezes briefly")
	check_eq(intent.attack, false, "attack edge consumed")
	_cleanup()


func test_save_then_load_restores_the_session() -> void:
	var game := _make()
	game.player.pos = Vector3(3.0, 1.0, -2.0)
	game.player.stats.hp = 71.0
	game.player.stats.hunger = 44.0
	game.player.stats.stamina = 55.0
	game.player.stats.max_hp = 124.0
	game.bonus_damage = 3.0
	game.inventory.add(Inventory.ItemId.WOOD, 7)
	game.inventory.add(Inventory.ItemId.SWORD, 1)
	game.inventory.add(Inventory.ItemId.CAMPFIRE, 1)
	game.level.level = 4
	game.level.xp = 12.5
	game.time.day = 3
	game.time.time = 120.0
	game.quests.index = 2
	game.quests.quests[2]["progress"] = 2
	game.place_item(Inventory.ItemId.CAMPFIRE)
	game.save_game()
	_free_world()

	var loaded := SaveSystem.load_data(TEST_PATH)
	check(not loaded.is_empty(), "the save file reads back")
	var restored := _make()
	restored.apply_save(loaded)
	check_eq(restored.player.pos, Vector3(3.0, 1.0, -2.0), "position restored")
	check_almost(restored.player.stats.hp, 71.0, 1e-4, "hp restored")
	check_almost(restored.player.stats.hunger, 44.0, 1e-4, "hunger restored")
	check_almost(restored.player.stats.stamina, 55.0, 1e-4, "stamina restored")
	check_almost(restored.player.stats.max_hp, 124.0, 1e-4, "max hp restored")
	check_almost(restored.bonus_damage, 3.0, 1e-4, "bonus damage restored")
	check_eq(restored.inventory.count(Inventory.ItemId.WOOD), 7, "inventory restored")
	check_eq(restored.inventory.count(Inventory.ItemId.SWORD), 1, "weapon restored")
	check_eq(restored.level.level, 4, "level restored")
	check_almost(restored.level.xp, 12.5, 1e-4, "xp restored")
	check_eq(restored.time.day, 3, "day restored")
	check_almost(restored.time.time, 120.0, 1e-4, "time restored")
	check_eq(restored.quests.index, 2, "quest index restored")
	check_eq(restored.quests.quests[2]["progress"], 2, "quest progress restored")
	check_eq(restored.buildings.size(), 1, "building restored")
	if restored.buildings.size() == 1:
		var b: World.Building = restored.buildings[0]
		check_eq(b.kind, Inventory.ItemId.CAMPFIRE, "building kind restored")
		check_eq(b.node.get_parent(), _parent, "building node added to the new world")
	_cleanup()


func test_rust_style_save_derives_max_hp_and_bonus_damage_from_level() -> void:
	_write_json({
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
	})
	var game := _make()
	game.apply_save(SaveSystem.load_data(TEST_PATH))
	check_almost(game.player.stats.max_hp, 124.0, 1e-4, "max hp restored from the level")
	check_almost(game.bonus_damage, 3.0, 1e-4, "bonus damage restored from the level")
	check_almost(game.player.stats.hp, 42.0, 1e-4, "hp kept")
	check_eq(game.player.pos, Vector3(0.0, 1.25, -4.0), "position kept")
	check_eq(game.inventory.count(Inventory.ItemId.WOOD), 5, "inventory restored")
	check_eq(game.inventory.count(Inventory.ItemId.AXE), 1, "axe restored")
	check_eq(game.level.level, 4, "level kept")
	check_eq(game.quests.index, 2, "quest index kept")
	check_eq(game.time.day, 3, "day kept")
	check_almost(game.time.time, 120.0, 1e-4, "time kept")
	check_eq(game.buildings.size(), 1, "saved campfire placed")
	_cleanup()


func test_big_dt_keeps_stats_non_negative() -> void:
	var game := _make()
	game.player.stats.hunger = 0.01
	game.player.stats.hp = 0.05
	game.update(0.1, _empty())
	check(game.player.stats.hp >= 0.0, "hp never negative")
	check(game.player.stats.hunger >= 0.0, "hunger never negative")
	check(game.player.stats.stamina >= 0.0, "stamina never negative")
	check(game.player.pos.y >= World.terrain_height(game.player.pos.x, game.player.pos.z) - 1e-3,
		"player stays on the terrain")
	_cleanup()


func test_dt_is_clamped_to_0_1() -> void:
	var game := _make()
	game.update(10.0, _empty())
	check_almost(game.time.time, 0.1, 1e-5, "a huge dt only advances 0.1 s")
	_cleanup()


func test_hunger_drains_every_frame() -> void:
	var game := _make()
	var before := game.player.stats.hunger
	game.update(0.1, _empty())
	check_almost(before - game.player.stats.hunger, Player.Stats.HUNGER_DRAIN * 0.1, 1e-5,
		"hunger drains 0.25/s")
	_cleanup()


func test_eat_intent_consumes_the_item() -> void:
	var game := _make()
	game.inventory.add(Inventory.ItemId.BERRY, 2)
	game.player.stats.hunger = 50.0
	var intent := _empty()
	intent.eat = Inventory.ItemId.BERRY
	game.update(0.1, intent)
	check_eq(game.inventory.count(Inventory.ItemId.BERRY), 1, "one berry eaten")
	check_almost(game.player.stats.hunger, 67.975, 0.05, "a berry restores 18 hunger")
	check_eq(intent.eat, -1, "eat edge consumed")
	_cleanup()


func test_quick_eat_prefers_berry_then_stew_then_potion() -> void:
	var game := _make()
	game.inventory.add(Inventory.ItemId.POTION, 1)
	game.inventory.add(Inventory.ItemId.STEW, 1)
	var intent := _empty()
	intent.quick_eat = true
	game.update(0.1, intent)
	check_eq(game.inventory.count(Inventory.ItemId.STEW), 0, "stew eaten when there are no berries")
	check_eq(game.inventory.count(Inventory.ItemId.POTION), 1, "potion left for later")
	_cleanup()


func test_sleep_near_a_bedroll_skips_the_night() -> void:
	var game := _make()
	game.time.time = TimeOfDay.DAY_LENGTH_SECS + 10.0
	var day := game.time.day
	game.player.stats.hp = 50.0
	game.player.stats.hunger = 80.0
	var intent := _empty()
	intent.sleep = true
	game.update(0.05, intent)
	check(game.time.is_night(), "sleeping needs a bedroll")
	game.buildings.append(World.Building.new(
		Inventory.ItemId.BEDROLL, null, game.player.pos + Vector3(1.0, 0.0, 0.0), 0.0))
	intent.sleep = true
	game.update(0.05, intent)
	check(not game.time.is_night(), "woke up in the morning")
	check_eq(game.time.day, day + 1, "slept into the next day")
	check_almost(game.player.stats.hp, 90.0, 0.01, "sleep heals 40")
	check_almost(game.player.stats.hunger, 70.0 - Player.Stats.HUNGER_DRAIN * 0.1, 0.01,
		"sleep costs 10 hunger")
	check_eq(intent.sleep, false, "sleep edge consumed")
	_cleanup()


func test_place_intent_spawns_a_building() -> void:
	var game := _make()
	game.inventory.add(Inventory.ItemId.CAMPFIRE, 2)
	var intent := _empty()
	intent.place = Inventory.ItemId.CAMPFIRE
	game.update(0.1, intent)
	check_eq(game.buildings.size(), 1, "campfire placed")
	check_eq(game.inventory.count(Inventory.ItemId.CAMPFIRE), 1, "one campfire consumed")
	check_eq(intent.place, -1, "place edge consumed")
	var b: World.Building = game.buildings[0]
	check_eq(b.kind, Inventory.ItemId.CAMPFIRE, "placed kind")
	check_eq(b.position, World.placement_position(game.player.pos, game.player.yaw),
		"placed 3 m ahead of the player")
	_cleanup()


func test_death_then_respawn_resets_at_the_origin() -> void:
	var game := _make()
	game.player.pos = Vector3(5.0, 0.0, 5.0)
	game.player.stats.hp = 0.0
	game.update(0.1, _empty())
	check_eq(game.dead, true, "zero hp means dead")
	check(game.prompt.contains("tumbang"), "death prompt shown")
	var intent := _empty()
	intent.respawn = true
	game.update(0.1, intent)
	check_eq(game.dead, false, "respawned")
	check_eq(game.player.pos, Vector3(0.0, World.terrain_height(0.0, 0.0), 0.0),
		"back at the origin")
	check_almost(game.player.stats.hp, 60.0, 1e-4, "respawn hp")
	check_almost(game.player.stats.hunger, 60.0, 1e-4, "respawn hunger")
	_cleanup()


func test_snapshot_exposes_the_bot_view() -> void:
	var game := _make()
	var s := game.snapshot()
	for key in ["pos", "hp", "max_hp", "hunger", "stamina", "inventory", "enemies", "night",
			"day", "near_campfire", "near_workbench", "nearest_resource", "buildings", "dead",
			"quest"]:
		check(s.has(key), "snapshot has %s" % key)
	check_eq(s["pos"], game.player.pos, "position")
	check(s["inventory"] is Inventory, "inventory object")
	check_eq(s["night"], false, "daytime")
	check_eq(s["day"], 1, "day 1")
	var quest: Dictionary = s["quest"]
	check_eq(quest["index"], 0, "first quest active")
	check_eq(quest["goal_type"], Progression.QuestLog.QuestGoalType.GATHER, "gather goal")
	check_eq(quest["item"], Inventory.ItemId.WOOD, "gather wood")
	check_eq(quest["needed"], 8, "needs 8 wood")
	check_eq(quest["progress"], 0, "no progress yet")
	var nearest: Dictionary = s["nearest_resource"]
	check(nearest.has("index") and nearest.has("pos") and nearest.has("kind"),
		"nearest resource shape")
	var resource: World.ResourceNode = game.resources[nearest["index"]]
	check_eq(nearest["pos"], resource.position, "nearest resource position")
	game.buildings.append(World.Building.new(
		Inventory.ItemId.CAMPFIRE, null, game.player.pos, 0.0))
	game.buildings.append(World.Building.new(
		Inventory.ItemId.WORKBENCH, null, game.player.pos, 0.0))
	game.update(0.01, _empty())
	s = game.snapshot()
	check_eq(s["near_campfire"], true, "campfire nearby")
	check_eq(s["near_workbench"], true, "workbench nearby")
	check_eq(s["buildings"].size(), 2, "buildings listed")
	_cleanup()


func test_sky_ambient_follows_the_sun() -> void:
	var game := _make()
	game.time.time = TimeOfDay.DAY_LENGTH_SECS / 2.0  # noon
	var noon := game.sky_ambient()
	game.time.time = TimeOfDay.DAY_LENGTH_SECS + TimeOfDay.NIGHT_LENGTH_SECS / 2.0  # midnight
	var midnight := game.sky_ambient()
	check_eq(noon.size(), 2, "sky and ambient")
	check(noon[0].get_luminance() > midnight[0].get_luminance(), "day sky is brighter than night")
	check(noon[1].get_luminance() > midnight[1].get_luminance(), "day ambient is brighter than night")
	_cleanup()


func test_autosave_every_thirty_seconds() -> void:
	var game := _make()
	for i in 310:
		game.update(0.1, _empty())
	check(FileAccess.file_exists(TEST_PATH), "autosaved after 30 s of game time")
	check(game.save_timer < 30.0, "save timer wrapped")
	_cleanup()


func test_sfx_events_follow_the_rust_points() -> void:
	var game := _make()
	var resource := _put_player_next_to_resource(game)
	resource.kind = World.ResourceKind.BUSH
	var intent := _empty()
	intent.interact = true
	for i in 20:
		game.update(0.1, intent)
	check(game.sfx_events.has(&"chop"), "gathering queues the chop sound")
	check(game.sfx_events.has(&"pickup"), "gathering queues the pickup sound")
	game.sfx_events.clear()
	game.inventory.add(Inventory.ItemId.WOOD, 3)
	game.craft_item(Inventory.ItemId.AXE)
	check(game.sfx_events.has(&"craft"), "crafting queues the craft sound")
	game.sfx_events.clear()
	game.add_xp(1000.0)
	check(game.sfx_events.has(&"levelup"), "a level up queues the level song")
	_cleanup()


func test_all_edge_intents_reset_after_update() -> void:
	var game := _make()
	var intent := _empty()
	intent.attack = true
	intent.quick_eat = true
	intent.respawn = true
	intent.sleep = true
	intent.craft = Inventory.ItemId.AXE
	intent.place = Inventory.ItemId.WALL
	intent.eat = Inventory.ItemId.BERRY
	game.update(0.01, intent)
	for key in Game.INTENT_KEYS:
		check_eq(intent.get(key), Game.INTENT_KEYS[key], "%s is reset" % key)
	check_eq(intent.move, Vector2.ZERO, "held fields are untouched")
	check_eq(intent.interact, false, "held fields are untouched")
	_cleanup()


# --- Task 38: VFX integration ---------------------------------------------


func test_particle_systems_spawn_on_gather() -> void:
	var game := _make()
	var resource := _put_player_next_to_resource(game)
	resource.kind = World.ResourceKind.TREE
	var intent := _empty()
	intent.interact = true
	for i in 20:
		game.update(0.1, intent)
	check(game.particle_systems._pool.size() > 0, "gather spawned particle system")
	check(game.floating_text._pool.size() > 0, "gather spawned floating text")
	_cleanup()


func test_floating_text_spawns_on_kill() -> void:
	var game := _make()
	game.time.time = TimeOfDay.DAY_LENGTH_SECS + 1.0
	game.enemies.spawn_timer = 999.0
	var node := Node3D.new()
	_parent.add_child(node)
	var enemy := EnemyManager.Enemy.new()
	enemy.node = node
	enemy.pos = game.player.pos + Vector3(0.0, 0.0, 2.0)
	enemy.hp = 5.0
	enemy.kind = EnemyManager.EnemyKind.SHADE
	enemy.xp = 10.0
	enemy.body_mat = StandardMaterial3D.new()
	game.enemies.enemies.append(enemy)
	var intent := _empty()
	intent.attack = true
	game.update(1.0 / 60.0, intent)
	check(game.floating_text._pool.size() >= 2, "kill spawned DEFEATED + loot text")
	_cleanup()



## Choice texts of one dialogue view, for gate assertions.
func _choice_texts(choices: Array) -> Array:
	var out: Array = []
	for choice in choices:
		out.append(choice["text"])
	return out


func test_dialogue_hands_over_the_contract() -> void:
	var game := _make()
	game.talk("contract_giver")
	game.dialogue_choose(0)  # "Ya, berikan saya kontrak."
	var result := game.dialogue_choose(0)  # "Baik, saya terima."
	check_eq(str(result["effect"]), "accept_contract:bayangan_keling",
			"the accepted node pays its effect")
	check_eq(game.contracts.active_id, "bayangan_keling",
			"and the contract becomes active")


func test_dialogue_affinity_choice_needs_affinity_and_grants_it() -> void:
	var game := _make()
	game.talk("eleri")
	game.dialogue_choose(1)  # "Ceritakan soal bayangan."
	var low: Array = game.dialogue.current()["choices"]
	check(not _choice_texts(low).has("Lihatlah hatinya."),
			"the heart choice stays hidden below 30 affinity")
	game.companion.affinity = 30.0
	game.talk("eleri")
	game.dialogue_choose(1)
	var high: Array = game.dialogue.current()["choices"]
	check(_choice_texts(high).has("Lihatlah hatinya."), "30 affinity unlocks it")
	game.talk("eleri")
	game.dialogue_choose(0)  # "Apa kabar?"
	game.dialogue_choose(0)  # "Ceritakan lebih lanjut." -> give_affinity:2
	check(absf(game.companion.affinity - 32.0) < 0.001,
			"the story choice pays its affinity once")


func test_main_quest_progress_survives_a_save_round_trip() -> void:
	var game := _make()
	game.quests.on_event(Progression.QuestLog.QuestEventType.GATHERED, Inventory.ItemId.WOOD, 5)
	game.quests.on_event(Progression.QuestLog.QuestEventType.KILLED, -1, 2)
	var stage := game.quests.main_index
	var progress: int = game.quests.main_quests[stage]["progress"]
	game.save_game()
	var restored := _make()
	restored.apply_save(SaveSystem.load_data(TEST_PATH))
	check_eq(restored.quests.main_index, stage, "the main stage index is restored")
	check_eq(restored.quests.main_quests[stage]["progress"], progress,
			"and its partial progress")
