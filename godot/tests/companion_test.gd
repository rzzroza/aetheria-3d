extends TestCase
## CompanionSystem tests: affinity, follow/wait orders, gifts, milestone
## quests, the player-triggered romance, abilities, banter, save round-trip
## and the Game integration.
##
## Every test that builds a world points the save path at a scratch file -
## the real save at user://save.json is never touched.

const TEST_PATH := "user://companion_test_save.json"

var _parent: Node3D
var _game: Game


func _make() -> Game:
	_parent = Node3D.new()
	_game = Game.new_game(_parent, false)
	_game.save_path = TEST_PATH
	_game.rng = GameRng.new_seeded(12345)
	return _game


func _cleanup() -> void:
	if _parent != null:
		_parent.free()
		_parent = null
	_game = null
	var dir := DirAccess.open("user://")
	if dir != null and dir.file_exists(TEST_PATH.get_file()):
		dir.remove(TEST_PATH.get_file())


func _empty() -> Bot.IntentFrame:
	return Bot.IntentFrame.new()


func _shade(pos: Vector3, hp: float) -> EnemyManager.Enemy:
	var enemy := EnemyManager.Enemy.new()
	enemy.pos = pos
	enemy.hp = hp
	enemy.kind = EnemyManager.EnemyKind.SHADE
	enemy.xp = 10.0
	enemy.body_mat = StandardMaterial3D.new()
	return enemy


func test_affinity_clamps_and_romance_needs_the_confession() -> void:
	var c := CompanionSystem.new()
	check_eq(c.stage(), 0, "a stranger starts at stage 0")
	c.add_affinity(35.0)
	check_eq(c.stage(), 1, "35 affinity is friendly")
	c.add_affinity(30.0)
	check_eq(c.stage(), 2, "65 affinity is close but not romanced")
	check(not c.confess(), "no confession below the threshold")
	c.add_affinity(10.0)
	check(c.confess(), "confession at 75 affinity starts the romance")
	check_eq(c.stage(), 3, "romance is stage 3")
	check(not c.confess(), "confessing twice does nothing")
	c.add_affinity(500.0)
	check_almost(c.affinity, CompanionSystem.MAX_AFFINITY, 1e-4, "affinity clamps at 100")


func test_follow_wait_toggle() -> void:
	var c := CompanionSystem.new()
	check(c.is_following(), "she starts following")
	check_eq(c.toggle_follow(), CompanionSystem.State.WAIT, "first order: wait")
	check(not c.is_following(), "waiting")
	check_eq(c.toggle_follow(), CompanionSystem.State.FOLLOW, "second order: follow again")


func test_gifts_consume_the_item_and_raise_affinity() -> void:
	var c := CompanionSystem.new()
	var inv := Inventory.new()
	inv.add(Inventory.ItemId.POTION, 2)
	check(c.give_gift(Inventory.ItemId.POTION, inv), "a potion is a welcome gift")
	check_eq(inv.count(Inventory.ItemId.POTION), 1, "one potion given")
	check_almost(c.affinity, 6.0, 1e-4, "a potion is worth 6 affinity")
	check(not c.give_gift(Inventory.ItemId.WOOD, inv), "wood is not a gift")
	check(not c.give_gift(Inventory.ItemId.STEW, inv), "cannot gift what is not carried")


func test_affinity_milestones_trigger_each_quest_once() -> void:
	var c := CompanionSystem.new()
	c.add_affinity(24.0)
	check_eq(c.take_quest_events().size(), 0, "nothing below the first milestone")
	c.add_affinity(2.0)
	var events := c.take_quest_events()
	check_eq(events.size(), 1, "25 affinity triggers one quest")
	check_eq(events[0], "bond_0", "the first bond quest")
	check_eq(c.take_quest_events().size(), 0, "events are drained")
	c.add_affinity(80.0)
	check_eq(c.take_quest_events().size(), 2, "crossing 50 and 80 triggers both")
	check(c.confess(), "confession at 100 affinity")
	check_eq(c.take_quest_events(), ["romance"], "the romance is a companion quest")


func test_heal_ability_only_when_hurt_in_combat() -> void:
	var c := CompanionSystem.new()
	var enemies := EnemyManager.new()
	var stats := Player.Stats.new()
	stats.hp = stats.max_hp * 0.3
	var alone := c.tick(0.1, Vector3.ZERO, stats, enemies)
	check(not bool(alone["healed"]), "no enemies, no heal")
	enemies.enemies.append(_shade(Vector3(0.0, 0.0, 5.0), 999.0))
	var result := c.tick(0.1, Vector3.ZERO, stats, enemies)
	check(bool(result["healed"]), "she heals a badly hurt player in combat")
	check_almost(stats.hp, stats.max_hp * 0.3 + CompanionSystem.HEAL_AMOUNT, 1e-4, "heal amount")
	check_almost(c.heal_cd, CompanionSystem.HEAL_CD, 1e-4, "heal goes on cooldown")
	stats.hp = stats.max_hp * 0.3
	var again := c.tick(0.1, Vector3.ZERO, stats, enemies)
	check(not bool(again["healed"]), "no second heal while the cooldown runs")
	stats.hp = stats.max_hp
	c.heal_cd = 0.0
	var full := c.tick(0.1, Vector3.ZERO, stats, enemies)
	check(not bool(full["healed"]), "no heal at full hp")


func test_ward_engages_when_enemies_are_near() -> void:
	var c := CompanionSystem.new()
	var enemies := EnemyManager.new()
	enemies.enemies.append(_shade(Vector3(0.0, 0.0, 5.0), 999.0))
	var result := c.tick(0.1, Vector3.ZERO, Player.Stats.new(), enemies)
	check(bool(result["warded"]), "she wards when a shade is near")
	check(c.ward_timer > 0.0, "the ward is up")
	check_almost(c.ward_cd, CompanionSystem.WARD_CD, 1e-4, "ward goes on cooldown")


func test_frost_ability_damages_the_nearest_shade() -> void:
	var c := CompanionSystem.new()
	var enemies := EnemyManager.new()
	enemies.enemies.append(_shade(Vector3(0.0, 0.0, 3.0), 5.0))
	var result := c.tick(1.0, Vector3.ZERO, Player.Stats.new(), enemies)
	check_eq(enemies.enemies.size(), 0, "the frost bolt slew the shade")
	check_almost(c.frost_cd, CompanionSystem.FROST_CD, 1e-4, "frost goes on cooldown")
	var deaths: Array = result["deaths"]
	check_eq(deaths.size(), 1, "the kill is reported to the caller")
	check(not String(result["banter"]).is_empty(), "she says something in combat")


func test_banter_follows_the_bond() -> void:
	var c := CompanionSystem.new()
	var distant := c.banter("idle")
	check(not distant.is_empty(), "she has something to say")
	check(distant.begins_with("Eleri: "), "lines are attributed to her")
	c.add_affinity(100.0)
	check(c.banter("romance") != c.banter("idle"), "romance lines are their own pool")
	check_eq(c.banter("unknown"), c.banter("idle"), "unknown contexts fall back to idle")


func test_save_roundtrip_keeps_the_bond() -> void:
	var c := CompanionSystem.new()
	c.add_affinity(64.0)
	c.toggle_follow()
	c.gift_log.append(Inventory.ItemId.ESSENCE)
	c.romanced = true
	var restored := CompanionSystem.new()
	restored.from_save(c.to_save())
	check_almost(restored.affinity, 64.0, 1e-4, "affinity restored")
	check_eq(restored.state, CompanionSystem.State.WAIT, "order restored")
	check(restored.romanced, "romance restored")
	check_eq(restored.gift_log, c.gift_log, "gift history restored")
	restored.from_save({})
	check_almost(restored.affinity, 64.0, 1e-4, "an empty save keeps the current state")
	restored.from_save({"affinity": 999.0})
	check_almost(restored.affinity, CompanionSystem.MAX_AFFINITY, 1e-4, "loaded affinity clamps")


func test_game_update_lets_the_companion_fight() -> void:
	var game := _make()
	game.time.time = TimeOfDay.DAY_LENGTH_SECS + 1.0  # night
	game.enemies.spawn_timer = 999.0  # no natural spawns during the test
	var node := Node3D.new()
	_parent.add_child(node)
	var enemy := _shade(game.player.pos + Vector3(0.0, 0.0, 2.0), 5.0)
	enemy.node = node
	game.enemies.enemies.append(enemy)
	game.update(1.0 / 60.0, _empty())
	check_eq(game.enemies.enemies.size(), 0, "Eleri finishes the shade")
	check_almost(game.level.xp, 10.0, 1e-4, "her kills still grant xp")
	_cleanup()


func test_ward_reduces_enemy_damage() -> void:
	var game := _make()
	game.companion.ward_timer = 5.0
	game.player.stats.hp = 100.0
	game.player.stats.max_hp = 100.0
	game._on_enemy_hit(20.0)
	check_almost(game.player.stats.hp, 90.0, 1e-4, "the ward halves the hit")
	_cleanup()


func test_game_orders_and_full_save_roundtrip() -> void:
	var game := _make()
	check(game.companion.avatar != null, "the companion avatar is spawned in the world")
	game.inventory.add(Inventory.ItemId.POTION, 1)
	check(game.gift_to_companion(Inventory.ItemId.POTION), "gift accepted")
	check_eq(game.inventory.count(Inventory.ItemId.POTION), 0, "gift leaves the inventory")
	game.toggle_companion()
	check(not game.companion.is_following(), "the wait order stuck")
	game.companion.add_affinity(100.0)
	check(game.confess_to_companion(), "the confession starts the romance")
	game.save_game()
	var data := SaveSystem.load_data(TEST_PATH)
	check(not data.is_empty(), "the save loaded back")
	var parent2 := Node3D.new()
	var game2 := Game.new_game(parent2, false)
	game2.apply_save(data)
	check_almost(game2.companion.affinity, 100.0, 1e-4, "affinity restored")
	check(not game2.companion.is_following(), "waiting restored")
	check(game2.companion.romanced, "romance restored")
	check_eq(game2.companion.gift_log.size(), 1, "gift history restored")
	parent2.free()
	_cleanup()
