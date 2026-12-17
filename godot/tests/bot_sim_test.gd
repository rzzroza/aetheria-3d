extends TestCase
## Bot headless simulation test (Task 27): the bot plays 10 minutes of real
## game time in a headless world and the session is checked for progress -
## resources gathered, tools crafted, a campfire placed, shades killed and
## quests completed - on several seeds, with the player alive and no
## runtime error.
##
## Every run builds its own world, seeds the gameplay RNG (the world layout
## comes from new_game's clock seed) and points the save path at a scratch
## file, so the real save at user://save.json is never touched.


## 10 minutes of game time, stepped at 60 Hz like the real frame loop.
const SECONDS := 600.0
const DT := 1.0 / 60.0
## One seed per run; every criterion must hold on every one of them.
## Three seeds take 3m06s on this machine (just over the ~3 min guide), so
## the run keeps two - the margins it asserts are wide on both.
const SEEDS: Array[int] = [12345, 777]
const TEST_PATH := "user://bot_sim_test_save.json"


func test_bot_plays_ten_minutes() -> void:
	for seed in SEEDS:
		var m := _simulate(seed)
		print("seed %d: res %d, axe %s, sword %s, campfires %d, kills %d, essence %d, quests %d, lvl %d, hp %.0f/%.0f, hunger %.0f, min hp %.1f, dead %s, deaths %d, day %d, walked %.0f m" % [
			seed, m["resources"], m["axe"], m["sword"], m["campfires"], m["kills"],
			m["essence"], m["quests"], m["level"], m["hp"], m["max_hp"], m["hunger"],
			m["min_hp"], m["dead"], m["deaths"], m["day"], m["distance"]])
		check(int(m["resources"]) >= 30,
				"seed %d: at least 30 gathered resources in the bag (got %d)" % [seed, m["resources"]])
		check(bool(m["axe"]), "seed %d: axe owned" % seed)
		check(bool(m["sword"]), "seed %d: sword owned" % seed)
		check(int(m["campfires"]) >= 1,
				"seed %d: at least 1 campfire placed (got %d)" % [seed, m["campfires"]])
		check(int(m["kills"]) >= 3,
				"seed %d: at least 3 shades killed (got %d)" % [seed, m["kills"]])
		check(int(m["quests"]) >= 2,
				"seed %d: at least 2 quests completed (got %d)" % [seed, m["quests"]])
		check(not bool(m["dead"]), "seed %d: not permanently dead at the end" % seed)
		check(float(m["hp"]) > 0.0, "seed %d: hp above 0 at the end (got %.1f)" % [seed, m["hp"]])
		var errors: Array = m["errors"]
		check(errors.is_empty(), "seed %d: no runtime errors (%s)" % [seed, errors])
	_remove_save()


## Runs one full 10-minute session with `seed` and returns the measured
## metrics. Kills are counted by watching the enemy roster: a shade that
## vanished from it at night near the player was slain (the only other ways
## out are dawn and the 60 m despawn). Runtime errors are approximated by
## per-frame state invariants, since the runner never fails on an error.
func _simulate(seed: int) -> Dictionary:
	var parent := Node3D.new()
	var game := Game.new_game(parent, false)
	game.rng = GameRng.new_seeded(seed)
	game.save_path = TEST_PATH
	var bot := Bot.new()
	bot.rng = GameRng.new_seeded(seed + 1)

	var stats := game.player.stats
	var m := {
		"seed": seed,
		"kills": 0,
		"deaths": 0,
		"errors": [],
		"min_hp": stats.hp,
		"distance": 0.0,
	}
	var was_dead := false
	var last_pos := game.player.pos
	var limit := World.WORLD_HALF - 2.0 + 1e-3
	for i in int(SECONDS / DT):
		var before: Array = game.enemies.enemies.duplicate()
		var before_pos: Array = []
		for enemy: EnemyManager.Enemy in before:
			before_pos.append(enemy.pos)
		var intent := bot.decide(game.snapshot(), DT)
		game.update(DT, intent)
		if game.time.is_night():
			for k in before.size():
				if not game.enemies.enemies.has(before[k]) \
						and before_pos[k].distance_to(game.player.pos) <= 15.0:
					m["kills"] += 1
		if game.dead and not was_dead:
			m["deaths"] += 1
		was_dead = game.dead

		# Invariants: a broken stat, a non-finite or out-of-world position
		# would mean a runtime error the runner cannot see.
		var pos := game.player.pos
		stats = game.player.stats
		m["distance"] += pos.distance_to(last_pos)
		last_pos = pos
		if not (is_finite(pos.x) and is_finite(pos.y) and is_finite(pos.z)):
			_record_error(m, "frame %d: non-finite position" % i)
		if absf(pos.x) > limit or absf(pos.z) > limit:
			_record_error(m, "frame %d: position %s outside the world" % [i, pos])
		if stats.hp < 0.0 or stats.hp > stats.max_hp + 1e-3:
			_record_error(m, "frame %d: hp %.2f outside [0, %.2f]" % [i, stats.hp, stats.max_hp])
		if stats.hunger < 0.0 or stats.hunger > Player.Stats.MAX_HUNGER:
			_record_error(m, "frame %d: hunger %.2f outside range" % [i, stats.hunger])
		if stats.stamina < 0.0 or stats.stamina > Player.Stats.MAX_STAMINA:
			_record_error(m, "frame %d: stamina %.2f outside range" % [i, stats.stamina])
		m["min_hp"] = minf(m["min_hp"], stats.hp)

	var inv := game.inventory
	m["resources"] = inv.count(Inventory.ItemId.WOOD) + inv.count(Inventory.ItemId.STONE) \
		+ inv.count(Inventory.ItemId.BERRY) + inv.count(Inventory.ItemId.FIBER)
	m["axe"] = inv.count(Inventory.ItemId.AXE) > 0
	m["sword"] = inv.count(Inventory.ItemId.SWORD) > 0
	m["essence"] = inv.count(Inventory.ItemId.ESSENCE)
	m["campfires"] = 0
	for building: World.Building in game.buildings:
		if building.kind == Inventory.ItemId.CAMPFIRE:
			m["campfires"] += 1
	m["quests"] = game.quests.index
	m["level"] = game.level.level
	m["hp"] = game.player.stats.hp
	m["max_hp"] = game.player.stats.max_hp
	m["hunger"] = game.player.stats.hunger
	m["dead"] = game.dead
	m["day"] = game.time.day
	parent.free()
	return m


## Keeps the error list small: the first few violations are enough to fail.
func _record_error(m: Dictionary, msg: String) -> void:
	var errors: Array = m["errors"]
	if errors.size() < 5:
		errors.append(msg)


func _remove_save() -> void:
	var dir := DirAccess.open("user://")
	if dir != null and dir.file_exists(TEST_PATH.get_file()):
		dir.remove(TEST_PATH.get_file())
