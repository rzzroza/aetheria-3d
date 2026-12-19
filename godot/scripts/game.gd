class_name Game
extends RefCounted
## Headless game simulation: owns the world state (player, resources,
## buildings, enemies), the inventory, the progression and the clock, and
## executes one IntentFrame per update. Ported from the Game plugin in
## src/main.rs; the camera, HUD and sound are presentation and live in
## main.gd, which reads this state.
##
## The IntentFrame is the single path for bot and human actions into the
## simulation: every intent calls the same internal function the UI calls
## (craft_item, place_item, eat_item, _sleep, ...). It is defined in bot.gd.

## Edge-triggered intent fields and the value they are reset to after every
## update. Held fields (move, face_yaw, sprint, jump, interact) keep their
## value until the writer changes them.
const INTENT_KEYS := {
	"attack": false,
	"sign": -1,
	"contract": "",
	"upgrade": -1,
	"quick_eat": false,
	"respawn": false,
	"sleep": false,
	"craft": -1,
	"place": -1,
	"eat": -1,
}


## The node that holds every visual node of the simulation.
var parent: Node3D
var player: Player
var inventory := Inventory.new()
var time := TimeOfDay.new()
var level := Progression.Level.new()
var quests := Progression.QuestLog.new()
## Witcher-style monster contracts: rotating board plus one active contract.
var contracts := ContractSystem.new()
var enemies := EnemyManager.new()
## Witcher signs: cooldowns plus the Quen and Yrden windows.
var signs := Signs.new()
## Weapon/armor upgrade tree.
var upgrades := GearUpgrades.new()
## Village guards: neutral until provoked, then they fight back.
var guards := GuardSystem.new()
## Eleri, the sorceress companion (affinity, orders, support abilities).
var companion := CompanionSystem.new()
## Branching NPC dialogue runner (trees live in DialogueSystem.TREES).
var dialogue := DialogueSystem.new()
## TikTok LIVE director: off until live/bridge_url is configured, so headless
## tests and offline play never open a socket. It turns gifts and comments
## into the same actions the UI calls (add_xp, inventory.add, the clock).
var live: LiveDirector = LiveDirector.new(LiveDirector.load_rules())
var buildings: Array = []
var resources: Array = []
var rng: GameRng

## FX state (no rendering here; main.gd applies shake and particles).
var trauma := Fx.Trauma.new()
var hit_stop := Fx.HitStop.new()
var particles := Fx.Particles.new()
var particle_systems := Fx.ParticleSystems.new()  # Task 38
var floating_text := Fx.FloatingText.new()  # Task 38
var _campfire_smoke_spawned := false  # Task 38

## One-shot sound names queued during the current update ("chop", "hit",
## "pickup", "hurt", "levelup", "craft"). main.gd drains and plays them;
## the simulation itself never touches audio.
var sfx_events: Array = []

## Where autosaves go. Tests point this at a scratch file.
var save_path: String = SaveSystem.SAVE_PATH

var dead := false
var hurt_cd := 0.0
var vignette := 0.0
var banner := 0.0
var bonus_damage := 0.0
var was_night := false
var save_timer := 0.0

## Interaction state carried between frames.
var near_workbench := false
var near_campfire := false
var gather_target := -1
var gather_progress := 0.0
## Prompt line for the HUD ("Tahan E ...", death, level up).
var prompt := ""
## Camera focus point (the camera itself is presentation).
var camera_target := Vector3.ZERO

## Damage dealt to the player by enemies during the current update.
var _hurt_accum := 0.0


## Builds a fresh world under `parent`, optionally restoring the last save
## from `save_path`.
static func new_game(parent: Node3D, load_save: bool = true) -> Game:
	var game := Game.new()
	game.parent = parent
	game.enemies.rigged_visuals = true
	game.rng = GameRng.new_seeded(Time.get_ticks_usec() ^ GameRng.DEFAULT_SEED)
	# LIVE mode is opt-in: an empty URL leaves the bridge disabled.
	game.live.configure(str(ProjectSettings.get_setting("live/bridge_url", "")))
	World.build_terrain(parent)
	game.resources = World.spawn_resources(parent, game.rng)
	game.player = Player.spawn(parent)
	game.companion.spawn_avatar(parent)
	game.guards.spawn_avatars(parent)
	if load_save:
		var data := SaveSystem.load_data(game.save_path)
		if not data.is_empty():
			game.apply_save(data)
	return game


## Advances the simulation one frame, in the same order as the Rust update:
## hit-stop, clock, eat, movement, resources/gather, buildings, placement,
## crafting, enemies, attack, death/respawn, timers, autosave.
func update(dt: float, intent: Bot.IntentFrame) -> void:
	var real_dt := clampf(dt, 0.0, 0.1)
	# Hit-stop freezes the world briefly; shake and timers keep real time.
	var frozen := hit_stop.tick(real_dt)
	var game_dt := 0.0 if frozen else real_dt
	time.advance(game_dt)
	# LIVE events run on real time (cooldowns are wall-clock seconds) and are
	# a cheap no-op while the bridge is disabled.
	live.poll(real_dt, self)

	# Quick-eat (the human Q order) and the bot's targeted eat share the
	# same consume functions.
	if intent.quick_eat:
		quick_eat()
	if intent.eat >= 0:
		eat_item(intent.eat)

	# Movement: bot intents are already world-space.
	var move_world := Vector3.ZERO
	var sprint := intent.sprint
	var jump := intent.jump
	if not dead:
		move_world = Vector3(intent.move.x, 0.0, intent.move.y)
		if move_world.length_squared() > 1.0:
			move_world = move_world.normalized()
	else:
		sprint = false
		jump = false
	player.update(game_dt, move_world, sprint, jump, resources)
	if intent.face_yaw != null:
		player.yaw = float(intent.face_yaw)
		player.rotation.y = player.yaw
	camera_target = player.pos + Vector3(0.0, 1.5, 0.0)

	# Resources: respawn timers, then gathering while interact is held.
	World.update_resources(resources, game_dt)
	var prompt_text := _update_gather(game_dt, intent.interact)

	# Buildings: proximity, campfire healing, bedroll sleep.
	_update_buildings(game_dt)
	if intent.sleep:
		_sleep()

	# Placement and crafting requested by the bot or the UI.
	if intent.place >= 0:
		place_item(intent.place)
	if intent.craft >= 0:
		craft_item(intent.craft)
	if not intent.contract.is_empty():
		accept_contract(intent.contract)
	if intent.upgrade >= 0:
		upgrade_gear(intent.upgrade)

	# Night transition, debris, enemies and their hits.
	var night := time.is_night()
	if was_night and not night:
		# The day counter already wrapped at dawn, so nights survived is
		# day - 1 (the Rust bug passed the day number instead).
		var night_reward := quests.on_event(
			Progression.QuestLog.QuestEventType.NIGHT_SURVIVED, -1, time.day - 1)
		if not night_reward.is_empty():
			grant_reward(night_reward)
	was_night = night
	particles.update(game_dt, parent)
	floating_text.update(game_dt)  # Task 38
	# The Rust original never decayed hurt_cd, which made the player
	# permanently invulnerable after the first hit; the 0.6 s of i-frames
	# it was clearly meant to give are kept here.
	hurt_cd = maxf(hurt_cd - game_dt, 0.0)
	_hurt_accum = 0.0
	enemies.update(game_dt, player.pos, night, time.day, rng, _on_enemy_hit, parent)
	guards.tick(game_dt, player.pos, _on_enemy_hit)
	if _hurt_accum > 0.0:
		trauma.add(0.5)
		vignette = 0.25

	# Companion: she follows, wards, heals and fights on her own cooldowns.
	var companion_result := companion.tick(game_dt, player.pos, player.stats, enemies)
	var companion_deaths: Array = companion_result["deaths"]
	_handle_deaths(companion_deaths)

	# Player melee attack.
	if intent.attack and not dead:
		_attack()

	# Signs: age cooldowns, keep the Yrden field slowing shades inside it,
	# then cast the requested sign.
	signs.tick(game_dt)
	if signs.yrden_timer > 0.0:
		enemies.apply_area(signs.yrden_pos, Signs.YRDEN_RADIUS, 0.2, 0.0)
	if intent.sign >= 0 and not dead:
		_cast_sign(intent.sign)

	# Death and respawn.
	if player.stats.is_dead():
		dead = true
	if dead:
		prompt_text = "Kamu tumbang! Tekan R untuk bangkit"
		if intent.respawn:
			_respawn()

	# Real-time timers: vignette, level banner and shake.
	vignette = maxf(vignette - real_dt, 0.0)
	if banner > 0.0:
		banner = maxf(banner - real_dt, 0.0)
		prompt_text = "LEVEL UP! Sekarang Lv %d" % level.level
	trauma.update(real_dt)
	prompt = prompt_text

	# Autosave every 30 s of game time.
	save_timer += game_dt
	if save_timer >= 30.0:
		save_timer = 0.0
		save_game()

	# Edge intents are consumed exactly once.
	for key in INTENT_KEYS:
		intent.set(key, INTENT_KEYS[key])


## The bot's read-only view of the state; it never touches Game fields.
func snapshot() -> Dictionary:
	var enemy_positions: Array = []
	for enemy: EnemyManager.Enemy in enemies.enemies:
		enemy_positions.append(enemy.pos)
	var nearest_info: Dictionary = {}
	var nearest := nearest_resource_index(INF)
	if nearest >= 0:
		var resource: World.ResourceNode = resources[nearest]
		nearest_info = {"index": nearest, "pos": resource.position, "kind": resource.kind}
	var building_list: Array = []
	for building: World.Building in buildings:
		building_list.append({"kind": building.kind, "pos": building.position, "yaw": building.yaw})
	return {
		"pos": player.pos,
		"hp": player.stats.hp,
		"max_hp": player.stats.max_hp,
		"hunger": player.stats.hunger,
		"stamina": player.stats.stamina,
		"inventory": inventory,
		"enemies": enemy_positions,
		"night": time.is_night(),
		"day": time.day,
		"near_campfire": near_campfire,
		"near_workbench": near_workbench,
		"nearest_resource": nearest_info,
		"buildings": building_list,
		"dead": dead,
		"quest": _quest_snapshot(),
		"contracts": contracts.journal(),
		"upgrades": upgrades.to_save(),
		"companion": companion.summary(),
	}


## The active quest as a bot-readable dictionary (empty once the chain is
## done): its index, goal type, target item, needed amount and progress.
func _quest_snapshot() -> Dictionary:
	var quest := quests.current()
	if quest.is_empty():
		return {}
	return {
		"index": quests.index,
		"goal_type": quest["goal_type"],
		"item": quest["item"],
		"needed": quest["needed"],
		"progress": quest["progress"],
	}


## Index of the closest non-depleted resource within `max_dist` meters, or
## -1 when none is close enough.
func nearest_resource_index(max_dist: float) -> int:
	var best := -1
	var best_dist := max_dist
	for i in resources.size():
		var resource: World.ResourceNode = resources[i]
		if resource.depleted:
			continue
		var d := Vector2(
			resource.position.x - player.pos.x, resource.position.z - player.pos.z).length()
		if d < best_dist:
			best_dist = d
			best = i
	return best


## Serializes the persistent part of the game to `save_path`.
## Progress of the active main-chain stage, 0 once the chain is done.
func _main_quest_progress() -> int:
	if quests.main_index >= quests.main_quests.size():
		return 0
	return int(quests.main_quests[quests.main_index]["progress"])


func save_game() -> void:
	if player == null:
		return
	var building_list: Array = []
	for building: World.Building in buildings:
		building_list.append({
			"kind": building.kind,
			"pos": building.position,
			"yaw": building.yaw,
		})
	SaveSystem.save_data({
		"player_pos": player.pos,
		"hp": player.stats.hp,
		"hunger": player.stats.hunger,
		"stamina": player.stats.stamina,
		"max_hp": player.stats.max_hp,
		"bonus_damage": bonus_damage,
		"inventory": inventory.iter(),
		"day": time.day,
		"time": time.time,
		"level": level.level,
		"xp": level.xp,
		"quest_index": quests.index,
		"quest_progress": int(quests.current().get("progress", 0)),
		"main_quest_index": quests.main_index,
		"main_quest_progress": _main_quest_progress(),
		"buildings": building_list,
		"companion": companion.to_save(),
		"contracts": contracts.to_save(),
		"upgrades": upgrades.to_save(),
		"guards": guards.to_save(),
	}, save_path)


## Restores a save dictionary (as returned by SaveSystem.load_data).
func apply_save(data: Dictionary) -> void:
	if player == null:
		return
	player.pos = data.get("player_pos", Vector3.ZERO)
	player.position = player.pos
	level.level = maxi(int(data.get("level", 1)), 1)
	level.xp = float(data.get("xp", 0.0))
	# Owner fix: old saves predate max_hp/bonus_damage, so they normalize to
	# the defaults - never below what the level implies (8 max HP and 1
	# bonus damage per level gained).
	var derived_max := Player.Stats.MAX_HP + 8.0 * float(level.level - 1)
	var derived_bonus := float(level.level - 1)
	player.stats.max_hp = maxf(float(data.get("max_hp", derived_max)), derived_max)
	bonus_damage = maxf(float(data.get("bonus_damage", derived_bonus)), derived_bonus)
	player.stats.hp = clampf(float(data.get("hp", Player.Stats.MAX_HP)), 0.0, player.stats.max_hp)
	player.stats.hunger = clampf(
		float(data.get("hunger", Player.Stats.MAX_HUNGER)), 0.0, Player.Stats.MAX_HUNGER)
	player.stats.stamina = clampf(
		float(data.get("stamina", Player.Stats.MAX_STAMINA)), 0.0, Player.Stats.MAX_STAMINA)
	inventory.counts.clear()
	for entry in data.get("inventory", []):
		inventory.restore(int(entry[0]), int(entry[1]))
	time.day = maxi(int(data.get("day", 1)), 1)
	time.time = float(data.get("time", 0.0))
	quests.index = clampi(int(data.get("quest_index", 0)), 0, quests.quests.size())
	var quest := quests.current()
	if not quest.is_empty():
		quest["progress"] = clampi(
			int(data.get("quest_progress", 0)), 0, int(quest["needed"]))
	quests.main_index = clampi(int(data.get("main_quest_index", 0)),
			0, quests.main_quests.size())
	if quests.main_index < quests.main_quests.size():
		var stage: Dictionary = quests.main_quests[quests.main_index]
		stage["progress"] = clampi(int(data.get("main_quest_progress", 0)),
				0, int(stage["needed"]))
	for b in data.get("buildings", []):
		var building: Dictionary = b
		var pos: Vector3 = building["pos"]
		var yaw := float(building["yaw"])
		var node := World.spawn_building(building["kind"], pos, yaw, parent)
		if node != null:
			buildings.append(World.Building.new(building["kind"], node, pos, yaw))
	contracts.from_save(data.get("contracts", {}))
	upgrades.from_save(data.get("upgrades", {}))
	guards.from_save(data.get("guards", {}))
	companion.from_save(data.get("companion", {}))


## Sky clear color (index 0) and ambient light color (index 1) for the
## current time of day; the presentation layer applies them.
func sky_ambient() -> Array[Color]:
	return TimeOfDay.sky_and_ambient(time.sun_elevation())


## One small HUD line for the LIVE feed: status, vote tally, last event
## ("" while LIVE mode is off).
func live_hud_text() -> String:
	return live.hud_text()


# ---------------------------------------------------------------------------
# Intent actions (shared by the bot, the human input and the UI)
# ---------------------------------------------------------------------------


## Crafts `output` if the recipe's stations are near and the materials are
## carried; reports the quest and grants its reward on completion.
func craft_item(output: int) -> bool:
	var recipe := Inventory.recipe_for(output)
	if recipe == null:
		return false
	if not Inventory.craft(recipe, inventory, near_workbench, near_campfire):
		return false
	sfx_events.append(&"craft")
	var reward := quests.on_event(Progression.QuestLog.QuestEventType.CRAFTED, output, 1)
	if not reward.is_empty():
		grant_reward(reward)
	return true


## Places one `item` 3 m ahead of the player (snapped yaw) when it is a
## carried placeable.
func place_item(item: int) -> bool:
	if not Inventory.is_placeable(item) or inventory.count(item) <= 0:
		return false
	var pos := World.placement_position(player.pos, player.yaw)
	var yaw := World.snap_rotation(player.yaw)
	var node := World.spawn_building(item, pos, yaw, parent)
	if node == null:
		return false
	buildings.append(World.Building.new(item, node, pos, yaw))
	if item == Inventory.ItemId.CAMPFIRE:
		particle_systems.campfire(pos, parent)
	inventory.remove(item, 1)
	return true


## Eats one `item` through the shared consume rules. Returns false when it
## is not edible or not carried.
func eat_item(item: int) -> bool:
	var stats := player.stats
	match item:
		Inventory.ItemId.BERRY:
			if not inventory.remove(item, 1):
				return false
			stats.hunger = minf(stats.hunger + 18.0, Player.Stats.MAX_HUNGER)
			stats.hp = minf(stats.hp + 3.0, stats.max_hp)
		Inventory.ItemId.STEW:
			if not inventory.remove(item, 1):
				return false
			stats.hunger = minf(stats.hunger + 35.0, Player.Stats.MAX_HUNGER)
			stats.hp = minf(stats.hp + 40.0, stats.max_hp)
		Inventory.ItemId.POTION:
			if not inventory.remove(item, 1):
				return false
			stats.hp = minf(stats.hp + 50.0, stats.max_hp)
		_:
			return false
	return true


## The human quick-eat order: berry, then stew, then potion.
func quick_eat() -> bool:
	for item in [Inventory.ItemId.BERRY, Inventory.ItemId.STEW, Inventory.ItemId.POTION]:
		if eat_item(item):
			return true
	return false


## Accepts a board contract for the bot or UI; false when one is active.
func accept_contract(contract_id: String) -> bool:
	return contracts.accept(contract_id)


## Contract board and active contract as HUD-ready dictionaries.
func contract_journal() -> Array:
	return contracts.journal()


## Buys the next tier of `line` with carried materials; false when maxed or
## short on materials.
func upgrade_gear(line: int) -> bool:
	return upgrades.upgrade(line, inventory)


## Starts an NPC dialogue tree with the live world as condition context and
## returns the first node view ({} for an unknown tree).
func talk(tree_id: String) -> Dictionary:
	dialogue.set_context({
		"affinity": companion.affinity,
		"active_contract": contracts.active_id,
	})
	dialogue.start(tree_id)
	return dialogue.current()


## Picks a visible dialogue choice and applies the terminal effect it pays
## out (contract accepted, companion affinity). Returns DialogueSystem.choose().
func dialogue_choose(index: int) -> Dictionary:
	var result := dialogue.choose(index)
	var effect := str(result.get("effect", ""))
	if not effect.is_empty():
		_apply_dialogue_effect(effect)
	return result


## Applies one terminal dialogue effect ("accept_contract:<id>",
## "give_affinity:<n>"; "end" needs no action).
func _apply_dialogue_effect(effect: String) -> void:
	var parts := effect.split(":", true, 1)
	match parts[0]:
		"accept_contract":
			# The giver hands the contract over directly, so it need not be
			# on today's board rotation.
			contracts.accept(parts[1], false)
		"give_affinity":
			companion.add_affinity(float(parts[1]))


## Companion orders shared by the UI and the bot: follow/wait toggle.
func toggle_companion() -> int:
	return companion.toggle_follow()


## Gifts one carried item to the companion (raises affinity).
func gift_to_companion(item: int) -> bool:
	var given := companion.give_gift(item, inventory)
	if given:
		sfx_events.append(&"pickup")
	return given


## Confesses to the companion - the only way the romance advances.
func confess_to_companion() -> bool:
	var started := companion.confess()
	if started:
		banner = 2.5
		sfx_events.append(&"levelup")
	return started


## Grants XP and applies the level-up bonuses (max HP, bonus damage).
func add_xp(amount: float) -> void:
	var gained := level.add_xp(amount)
	if gained > 0:
		bonus_damage += float(gained)
		player.stats.max_hp += 8.0 * float(gained)
		player.stats.hp = minf(player.stats.hp + 20.0 * float(gained), player.stats.max_hp)
		banner = 2.5
		trauma.add(0.25)
		sfx_events.append(&"levelup")


## Applies a quest reward: XP, the reward item and the level banner.
func grant_reward(reward: Dictionary) -> void:
	if reward.is_empty():
		return
	add_xp(float(reward["xp"]))
	if int(reward["item"]) >= 0:
		inventory.add(int(reward["item"]), int(reward["item_count"]))
	banner = 2.5


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------


## Gathers the nearest resource while interact is held. Returns the HUD
## prompt ("" when nothing is in range).
func _update_gather(game_dt: float, interact: bool) -> String:
	var nearest := nearest_resource_index(2.6)
	if nearest < 0:
		gather_target = -1
		gather_progress = 0.0
		return ""
	var resource: World.ResourceNode = resources[nearest]
	if gather_target != nearest:
		gather_target = nearest
		gather_progress = 0.0
	if not interact:
		gather_progress = 0.0
		return World.resource_prompt(resource.kind)
	var speed := World.resource_gather_speed(resource.kind)
	if resource.kind == World.ResourceKind.TREE and inventory.count(Inventory.ItemId.AXE) > 0:
		speed = 1.2
	elif resource.kind == World.ResourceKind.ROCK and inventory.count(Inventory.ItemId.PICKAXE) > 0:
		speed = 1.2
	gather_progress += game_dt * speed
	if gather_progress >= 1.0:
		gather_progress = 0.0
		_gather(resource)
	return World.resource_prompt(resource.kind)


## Harvests one resource: loot, quest events, depletion and hide.
func _gather(resource: World.ResourceNode) -> void:
	var loot := World.resource_loot(resource.kind, rng)
	for entry in loot:
		var item: int = entry[0]
		var amount: int = entry[1]
		inventory.add(item, amount)
		# Task 38: gather sparkle + floating pickup text
		particle_systems.gather_sparkle(resource.position, parent)
		var item_info: Dictionary = Inventory.ITEM_INFO.get(item, {"name": "Item"})
		var item_name: String = item_info["name"]
		floating_text.spawn(resource.position + Vector3(0.0, 1.0, 0.0), "%s +%d" % [item_name, amount], Color(1.0, 0.95, 0.5), parent)
		var reward := quests.on_event(
			Progression.QuestLog.QuestEventType.GATHERED, item, amount)
		if not reward.is_empty():
			grant_reward(reward)
	resource.depleted = true
	resource.respawn = World.resource_respawn_secs(resource.kind)
	if resource.node != null:
		resource.node.visible = false
	sfx_events.append(&"chop")
	sfx_events.append(&"pickup")


## Recomputes the station proximity flags and heals beside a campfire.
func _update_buildings(game_dt: float) -> void:
	near_workbench = false
	near_campfire = false
	if not _campfire_smoke_spawned:
		for building: World.Building in buildings:
			if building.kind == Inventory.ItemId.CAMPFIRE:
				particle_systems.campfire(building.position, parent)
		_campfire_smoke_spawned = true
	for building: World.Building in buildings:
		var d := Vector2(
			building.position.x - player.pos.x, building.position.z - player.pos.z).length()
		if building.kind == Inventory.ItemId.WORKBENCH and d < 5.0:
			near_workbench = true
		if building.kind == Inventory.ItemId.CAMPFIRE and d < 4.5:
			near_campfire = true
	if near_campfire:
		player.stats.hp = minf(player.stats.hp + 3.0 * game_dt, player.stats.max_hp)


## Whether a bedroll is within reach.
func _near_bed() -> bool:
	for building: World.Building in buildings:
		if building.kind == Inventory.ItemId.BEDROLL:
			var d := Vector2(
				building.position.x - player.pos.x, building.position.z - player.pos.z).length()
			if d < 2.5:
				return true
	return false


## The bedroll rule: heal, spend hunger and skip the rest of the night.
func _sleep() -> void:
	if not _near_bed():
		return
	player.stats.hp = minf(player.stats.hp + 40.0, player.stats.max_hp)
	player.stats.hunger = maxf(player.stats.hunger - 10.0, 0.0)
	time.sleep_until_morning()


## One melee swing: cone damage, FX state, XP, quest and essence drops.
func _attack() -> void:
	if not player.try_attack():
		return
	sfx_events.append(&"hit")
	var damage := Inventory.best_weapon_damage(inventory) + bonus_damage + upgrades.damage_bonus()
	var forward := Vector3(sin(player.yaw), 0.0, cos(player.yaw))
	particle_systems.combat_hit(player.pos + forward * 1.5 + Vector3(0.0, 1.0, 0.0), forward, parent)
	_handle_deaths(enemies.damage_in_cone(player.pos, player.yaw, 2.6, damage))
	_handle_deaths(guards.provoke(player.pos + forward * 1.5, 2.6, damage))


## Casts one sign if the player has the stamina: spends it, lets Signs apply
## the effect and handles the shades Igni/Aard slew.
func _cast_sign(sign_id: int) -> void:
	if player.stats.stamina < Signs.STAMINA_COST:
		return
	var result := signs.cast(sign_id, player.pos, player.yaw, enemies)
	if not bool(result["ok"]):
		return
	player.stats.stamina -= Signs.STAMINA_COST
	sfx_events.append(&"hit")
	_handle_deaths(result["deaths"])


## Shared kill bookkeeping for melee and signs: XP, quests, FX and drops.
func _handle_deaths(deaths: Array) -> void:
	for death in deaths:
		var death_pos: Vector3 = death["pos"]
		var death_color: Color = death["color"]
		particles.burst(death_pos, death_color, 10, rng, parent)
		# Task 38: death pop with particles and floating text
		particle_systems.levelup_burst(death_pos, parent)
		floating_text.spawn(death_pos, "DEFEATED", Color(0.8, 0.9, 1.0), parent)
		add_xp(float(death["xp"]))
		var reward := quests.on_event(Progression.QuestLog.QuestEventType.KILLED, -1, 0)
		if not reward.is_empty():
			grant_reward(reward)
		var contract_reward := contracts.on_kill(int(death.get("kind", -1)))
		if not contract_reward.is_empty():
			grant_reward(contract_reward)
	if deaths.size() > 0:
		trauma.add(0.3)
		hit_stop.trigger(0.05)
	for entry in EnemyManager.drops_for_kills(deaths.size()):
		inventory.add(int(entry[0]), int(entry[1]))
		# Task 38: loot pop text
		floating_text.spawn(player.pos + Vector3(0.0, 1.0, 0.0), "Essence +%d" % entry[1], Color(1.0, 0.8, 0.5), parent)


## Enemy hit callback: applies damage unless the invulnerability window is
## running.
func _on_enemy_hit(damage: float) -> void:
	if hurt_cd > 0.0:
		return
	var applied := damage
	if signs.quen_timer > 0.0:
		applied *= 1.0 - Signs.QUEN_REDUCTION
	if companion.ward_timer > 0.0:
		applied *= 1.0 - CompanionSystem.WARD_REDUCTION
	applied *= 1.0 - upgrades.armor_reduction()
	player.stats.damage(applied)
	_hurt_accum += applied
	hurt_cd = 0.6
	sfx_events.append(&"hurt")


## Puts the player back at the spawn point with a fresh 60 hp / hunger.
func _respawn() -> void:
	player.pos = Vector3(0.0, World.terrain_height(0.0, 0.0), 0.0)
	player.position = player.pos
	player.stats.hp = 60.0
	player.stats.hunger = 60.0
	dead = false
