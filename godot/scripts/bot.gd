class_name Bot
extends RefCounted
## Priority-based autopilot: reads the read-only snapshot from Game (it never
## touches Game itself), picks one Action every 0.2 s and fills an IntentFrame
## that main.gd feeds back into Game.update - the same intent path the human
## input and the UI use.
##
## There is no Rust original (the desktop game had no bot); the priority list
## comes from the spec's "Bot (priority picker)" section. This is the core:
## the priority picker, the frame plumbing, movement steering, gather/explore,
## the anti-stuck sidestep, the combat/survival/sleep actions and the
## crafting/placement actions.

## One frame of bot intent. `move` is world-space on the XZ plane (x is world
## X, y is world Z, length <= 1) and held; `face_yaw` overrides the player's
## facing while it is not null. The edge fields (attack, quick_eat, respawn,
## sleep, craft, place, eat) are consumed and reset by Game after every update.
class IntentFrame:
	var move := Vector2.ZERO
	var face_yaw: Variant = null
	var sprint := false
	var jump := false
	var interact := false
	## Edge intents. `sign` casts a Signs.Sign when >= 0; `contract` accepts a
	## board contract id; `upgrade` buys a GearUpgrades.Line.
	var attack := false
	var sign := -1
	var contract := ""
	var upgrade := -1
	var quick_eat := false
	var respawn := false
	var sleep := false
	var craft := -1
	var place := -1
	var eat := -1


## The action the bot is executing, in priority order.
enum Action { IDLE, GATHER, FIGHT, EXPLORE, CRAFT, PLACE, EAT, FLEE, SLEEP, RESPAWN }

## Seconds between two priority re-evaluations (spec: 0.2 s).
const DECISION_INTERVAL := 0.2
## Rule 2: below this fraction of max HP the bot eats, or flees without food.
const CRITICAL_HP_FRAC := 0.3
## Rule 4: an enemy further than this is ignored at night; below FLEE_HP_FRAC
## with no food the bot runs instead of fighting.
const FIGHT_RANGE := 12.0
const FLEE_HP_FRAC := 0.25
## Rule 3: quick-eat below this hunger (percent).
const LOW_HUNGER := 35.0
## Rule 7: only walk to a resource when it is at most this far.
const GATHER_RANGE := 40.0
## Within this flat distance Game lets the bot gather, so it holds interact.
const INTERACT_RANGE := 2.6
## Rule 4: the bot closes in until this far from the enemy, then holds.
const FIGHT_STANDOFF := 2.2
## Rule 4: the melee cone range Game attacks with, so the bot swings here.
const ATTACK_REACH := 2.6
## Rule 8: sleep below this fraction of max HP at night.
const SLEEP_HP_FRAC := 0.35
## Game's bedroll reach: sleeping needs the bed within this flat distance.
const BED_RANGE := 2.5
## An explore waypoint is replaced once the bot is this close to it.
const WAYPOINT_REACHED := 1.5
## Anti-stuck: after this long without a position change while moving, sidestep.
const STUCK_TIME := 1.0
## How long a tangential sidestep lasts before direct steering resumes.
const SIDESTEP_TIME := 0.5
## Sidestep angle off the intended direction (the spec's ±60°).
const SIDESTEP_ANGLE := 60.0
## A position change below this is treated as no movement at all (meters).
const STUCK_EPSILON := 0.05
## Rule 5: the upgrade order (tools first, then stations, consumables,
## builds and finally the comfort items).
const UPGRADE_ORDER: Array[int] = [
	Inventory.ItemId.AXE, Inventory.ItemId.PICKAXE, Inventory.ItemId.SWORD,
	Inventory.ItemId.CAMPFIRE, Inventory.ItemId.WORKBENCH, Inventory.ItemId.SPEAR,
	Inventory.ItemId.LANTERN, Inventory.ItemId.STEW, Inventory.ItemId.POTION,
	Inventory.ItemId.BEDROLL, Inventory.ItemId.WALL, Inventory.ItemId.FLOOR,
]

## Current action and how long it still holds before the next re-evaluation.
var action := Action.IDLE
var decision_timer := 0.0

## Anti-stuck bookkeeping: time spent moving without changing position, the
## position the current attempt started from, and the remaining tangential
## sidestep (with its alternating sign).
var stuck_timer := 0.0
var last_pos := Vector3.ZERO
var sidestep_timer := 0.0
var sidestep_sign := 1.0

## Explore state: the current waypoint and the RNG that picks the next ones.
## The RNG is seeded from the clock (waypoints need no determinism); tests
## replace it with a fixed seed.
var waypoint := Vector3.ZERO
var rng: GameRng
var _has_waypoint := false

## Whether the current action was picked on this call: edge intents (eat,
## craft, ...) must be emitted once per decision, not on every held frame.
var _fresh_decision := false


func _init() -> void:
	rng = GameRng.new_seeded(int(Time.get_unix_time_from_system() * 1000.0))


## Builds this frame's intent: re-runs priority_choice when the decision
## interval elapsed (or on the first call) and fills the frame for the
## current action.
func decide(snapshot: Dictionary, dt: float) -> IntentFrame:
	decision_timer -= dt
	_fresh_decision = false
	if decision_timer <= 0.0:
		decision_timer = DECISION_INTERVAL
		action = priority_choice(snapshot)
		_fresh_decision = true
	var frame := IntentFrame.new()
	_fill_frame(snapshot, frame, dt)
	return frame


## The highest-priority Action for `s` (a Game.snapshot() dictionary, or a
## synthetic one in tests), following the spec's rules 1-9. Pure: it reads
## only `s` and returns an Action.
func priority_choice(s: Dictionary) -> int:
	var pos: Vector3 = s.get("pos", Vector3.ZERO)
	var hp := float(s.get("hp", 100.0))
	var max_hp := maxf(float(s.get("max_hp", 100.0)), 1.0)
	var inv: Inventory = s.get("inventory", null)
	var night := bool(s.get("night", false))
	var enemy_dist := _nearest_enemy_distance(pos, s.get("enemies", []))

	# 1. Tumbang -> bangkit segera.
	if bool(s.get("dead", false)):
		return Action.RESPAWN
	# 2. HP kritis -> makan (sup lalu beri); tanpa makanan lari.
	if hp < max_hp * CRITICAL_HP_FRAC:
		return Action.EAT if _has_food(inv) else Action.FLEE
	# 3. Lapar dan punya makanan -> makan cepat (Q).
	if float(s.get("hunger", 100.0)) < LOW_HUNGER and _has_food(inv):
		return Action.EAT
	# 4. Malam dan musuh dekat -> kejar/serang; nyaris mati tanpa makanan -> kabur.
	if night and enemy_dist <= FIGHT_RANGE:
		if hp < max_hp * FLEE_HP_FRAC and not _has_food(inv):
			return Action.FLEE
		return Action.FIGHT
	# 5. Upgrade yang bisa dibuat dan belum dimiliki, atau target quest aktif.
	if _quest_craft_target(s) >= 0 or _next_upgrade(s) >= 0:
		return Action.CRAFT
	# 6. Bangunan yang dibutuhkan.
	if _needed_placement(s) >= 0:
		return Action.PLACE
	# 7. Resource terdekat dalam 40 m.
	var nearest: Dictionary = s.get("nearest_resource", {})
	if not nearest.is_empty() and _flat_distance(pos, nearest["pos"]) <= GATHER_RANGE:
		return Action.GATHER
	# 8. Malam, HP rendah dan kasur gulung sudah ditempatkan -> tidur.
	if night and hp < max_hp * SLEEP_HP_FRAC and _has_bedroll(s):
		return Action.SLEEP
	# 9. Jelajah.
	return Action.EXPLORE


# ---------------------------------------------------------------------------
# Frame filling
# ---------------------------------------------------------------------------


## Writes the frame for `action`: movement toward the action's target, the
## edge intents already decided at this level, and the anti-stuck correction.
func _fill_frame(s: Dictionary, frame: IntentFrame, dt: float) -> void:
	if _fresh_decision:
		_manage_contracts(s, frame)
		_manage_upgrades(s, frame)
	match action:
		Action.RESPAWN:
			frame.respawn = true
		Action.EAT:
			if _fresh_decision:
				act_eat(s, frame)
		Action.FIGHT:
			act_fight(s, frame)
		Action.FLEE:
			act_flee(s, frame)
		Action.SLEEP:
			act_sleep(s, frame)
		Action.CRAFT:
			if _fresh_decision:
				act_craft(s, frame)
		Action.PLACE:
			if _fresh_decision:
				act_place(s, frame)
		Action.GATHER:
			act_gather(s, frame)
		Action.EXPLORE:
			act_explore(s, frame)
	_apply_anti_stuck(s, frame, dt)


## Accepts the first board contract while none is active.
func _manage_contracts(s: Dictionary, frame: IntentFrame) -> void:
	var board: Array = s.get("contracts", [])
	for entry in board:
		if bool(entry.get("active", false)):
			return
	for entry in board:
		frame.contract = str(entry.get("id", ""))
		return


## Buys the next tier of the first line the inventory can afford,
## weapon first.
func _manage_upgrades(s: Dictionary, frame: IntentFrame) -> void:
	var inv: Inventory = s.get("inventory", null)
	if inv == null:
		return
	var levels: Dictionary = s.get("upgrades", {})
	for line in [GearUpgrades.Line.WEAPON, GearUpgrades.Line.ARMOR]:
		var key := "weapon" if line == GearUpgrades.Line.WEAPON else "armor"
		var tier := int(levels.get(key, 0))
		var tiers: Array = GearUpgrades.TIERS[line]
		if tier >= tiers.size():
			continue
		var affordable := true
		for cost in tiers[tier]["costs"]:
			if _count(inv, int(cost[0])) < int(cost[1]):
				affordable = false
				break
		if affordable:
			frame.upgrade = line
			return


## FIGHT: chase the nearest enemy with sprint on, face it, and swing once
## inside the melee cone (2.6 m). Closer than the 2.2 m standoff the bot stops
## walking but keeps attacking; Game's own attack cooldown paces the swings.
func act_fight(s: Dictionary, frame: IntentFrame) -> void:
	var enemy_pos: Variant = _nearest_enemy_pos(s)
	if enemy_pos == null:
		return
	var pos: Vector3 = s.get("pos", Vector3.ZERO)
	var to_enemy := Vector2(enemy_pos.x - pos.x, enemy_pos.z - pos.z)
	frame.face_yaw = atan2(to_enemy.x, to_enemy.y)
	frame.sprint = true
	if to_enemy.length() > FIGHT_STANDOFF:
		steer_toward(enemy_pos, s, frame)
	if to_enemy.length() <= ATTACK_REACH:
		frame.attack = true
	# Signs: Quen shield when hurt, Igni when the shade is in fire range.
	var hp := float(s.get("hp", 100.0))
	var max_hp := maxf(float(s.get("max_hp", 100.0)), 1.0)
	if hp < max_hp * 0.5:
		frame.sign = Signs.Sign.QUEN
	elif to_enemy.length() <= Signs.IGNI_RANGE:
		frame.sign = Signs.Sign.IGNI


## FLEE: run away from the nearest enemy. Beside a campfire the bot stays put
## instead, because the fire heals faster than the enemy hurts.
func act_flee(s: Dictionary, frame: IntentFrame) -> void:
	if bool(s.get("near_campfire", false)):
		return
	var enemy_pos: Variant = _nearest_enemy_pos(s)
	if enemy_pos != null:
		_steer_away(enemy_pos, s, frame)


## EAT: at critical HP eat the best healing food (stew before berries), else
## fall back to the human quick-eat order (berry, stew, potion). Below critical
## HP this is the low-hunger quick eat.
func act_eat(s: Dictionary, frame: IntentFrame) -> void:
	var inv: Inventory = s.get("inventory", null)
	var hp := float(s.get("hp", 100.0))
	var max_hp := maxf(float(s.get("max_hp", 100.0)), 1.0)
	if hp < max_hp * CRITICAL_HP_FRAC:
		if _count(inv, Inventory.ItemId.STEW) > 0:
			frame.eat = Inventory.ItemId.STEW
		elif _count(inv, Inventory.ItemId.BERRY) > 0:
			frame.eat = Inventory.ItemId.BERRY
		else:
			frame.quick_eat = true
	else:
		frame.quick_eat = true


## SLEEP: with a bedroll placed, walk to it while it is out of reach and ask
## to sleep once it is within Game's 2.5 m bed reach. Re-checks the rule so a
## held SLEEP action stops when the night ends or HP recovers. The sleep edge
## is only emitted on a fresh decision: Game heals on every sleep it runs, so
## repeating it on the held frames would heal every frame.
func act_sleep(s: Dictionary, frame: IntentFrame) -> void:
	var hp := float(s.get("hp", 100.0))
	var max_hp := maxf(float(s.get("max_hp", 100.0)), 1.0)
	if not bool(s.get("night", false)) or hp >= max_hp * SLEEP_HP_FRAC:
		return
	var pos: Vector3 = s.get("pos", Vector3.ZERO)
	var bed: Variant = _nearest_bed_pos(s)
	if bool(s.get("near_bed", false)) or (bed != null and _flat_distance(pos, bed) < BED_RANGE):
		if _fresh_decision:
			frame.sleep = true
	elif bed != null:
		steer_toward(bed, s, frame)


## CRAFT: asks Game for the active quest's craft target first, then the next
## missing upgrade (the same craft path the craft panel uses). The edge is
## emitted once per decision: Game crafts one item per intent, so repeating it
## on the held frames would drain the materials into a stack of items.
func act_craft(s: Dictionary, frame: IntentFrame) -> void:
	var item := _quest_craft_target(s)
	if item < 0:
		item = _next_upgrade(s)
	if item >= 0:
		frame.craft = item


## PLACE: asks Game to place the building the bot needs right now (campfire,
## workbench or bedroll). Once per decision like craft: Game removes one
## carried item per intent.
func act_place(s: Dictionary, frame: IntentFrame) -> void:
	var item := _needed_placement(s)
	if item >= 0:
		frame.place = item


## GATHER: walk to the nearest resource and hold interact once inside the
## range Game gathers from (2.6 m).
func act_gather(s: Dictionary, frame: IntentFrame) -> void:
	var nearest: Dictionary = s.get("nearest_resource", {})
	if nearest.is_empty():
		return
	var pos: Vector3 = s.get("pos", Vector3.ZERO)
	if _flat_distance(pos, nearest["pos"]) <= INTERACT_RANGE:
		frame.interact = true
	else:
		steer_toward(nearest["pos"], s, frame)


## EXPLORE: walk to a random waypoint inside the world, replacing it on
## arrival. The first call always picks one, so the bot never steers at the
## origin by default.
func act_explore(s: Dictionary, frame: IntentFrame) -> void:
	var pos: Vector3 = s.get("pos", Vector3.ZERO)
	if not _has_waypoint or _flat_distance(pos, waypoint) <= WAYPOINT_REACHED:
		waypoint = _pick_waypoint()
		_has_waypoint = true
	steer_toward(waypoint, s, frame)


## Points `frame.move` at `target` (world XZ, unit length); zero when the
## target is already reached.
func steer_toward(target: Vector3, s: Dictionary, frame: IntentFrame) -> void:
	var pos: Vector3 = s.get("pos", Vector3.ZERO)
	var flat := Vector2(target.x - pos.x, target.z - pos.z)
	if flat.length_squared() > 1e-4:
		frame.move = flat.normalized()


## Anti-stuck bookkeeping: true when the bot has been trying to move for
## STUCK_TIME without its position changing. That starts a SIDESTEP_TIME
## tangential detour; the return value marks the triggering frame.
func detect_stuck(s: Dictionary, dt: float) -> bool:
	var pos: Vector3 = s.get("pos", Vector3.ZERO)
	if sidestep_timer > 0.0:
		# Already handling it: count the sidestep down, start a fresh window after.
		sidestep_timer = 0.0 if sidestep_timer <= dt else sidestep_timer - dt
		last_pos = pos
		return false
	if _flat_distance(pos, last_pos) > STUCK_EPSILON:
		last_pos = pos
		stuck_timer = 0.0
		return false
	stuck_timer += dt
	# dt sums carry float error (10 x 0.1 s is 0.999...), so compare with slack.
	if stuck_timer < STUCK_TIME - 1e-6:
		return false
	stuck_timer = 0.0
	sidestep_timer = SIDESTEP_TIME
	sidestep_sign = -sidestep_sign
	return true


## A random waypoint on the XZ plane, 2 m inside the world edge.
func _pick_waypoint() -> Vector3:
	var limit := World.WORLD_HALF - 2.0
	return Vector3(rng.range_f32(-limit, limit), 0.0, rng.range_f32(-limit, limit))


## Runs the stuck detector while the bot is trying to move and rotates the
## move vector by the sidestep angle while a sidestep is active. A zero move
## (gathering, eating, ...) resets the detector and any sidestep, so standing
## still is never treated as stuck.
func _apply_anti_stuck(s: Dictionary, frame: IntentFrame, dt: float) -> void:
	if frame.move.length_squared() <= 1e-6:
		stuck_timer = 0.0
		sidestep_timer = 0.0
		last_pos = s.get("pos", Vector3.ZERO)
		return
	detect_stuck(s, dt)
	if sidestep_timer > 0.0:
		frame.move = frame.move.rotated(deg_to_rad(SIDESTEP_ANGLE) * sidestep_sign)


## Points `frame.move` straight away from `target`.
func _steer_away(target: Vector3, s: Dictionary, frame: IntentFrame) -> void:
	var pos: Vector3 = s.get("pos", Vector3.ZERO)
	steer_toward(pos + (pos - target), s, frame)


# ---------------------------------------------------------------------------
# Priority helpers
# ---------------------------------------------------------------------------


## Whether the inventory holds food the bot can eat: the two foods and the
## potion (the human quick-eat order is berry, stew, potion).
func _has_food(inv: Inventory) -> bool:
	return _count(inv, Inventory.ItemId.STEW) > 0 \
		or _count(inv, Inventory.ItemId.BERRY) > 0 \
		or _count(inv, Inventory.ItemId.POTION) > 0


## Count of `item`, tolerating a synthetic snapshot without an inventory.
func _count(inv: Inventory, item: int) -> int:
	return inv.count(item) if inv != null else 0


## Flat (XZ) distance between two world points.
func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(b.x - a.x, b.z - a.z).length()


## Distance to the closest enemy, or INF when there is none.
func _nearest_enemy_distance(pos: Vector3, enemies: Array) -> float:
	var best := INF
	for enemy_pos in enemies:
		best = minf(best, _flat_distance(pos, enemy_pos))
	return best


## Position of the closest enemy, or null when there is none.
func _nearest_enemy_pos(s: Dictionary) -> Variant:
	var pos: Vector3 = s.get("pos", Vector3.ZERO)
	var best: Variant = null
	var best_dist := INF
	for enemy_pos in s.get("enemies", []):
		var d := _flat_distance(pos, enemy_pos)
		if d < best_dist:
			best_dist = d
			best = enemy_pos
	return best


## Whether a bedroll is already placed in the world.
func _has_bedroll(s: Dictionary) -> bool:
	return _nearest_bed_pos(s) != null


## Position of the nearest placed bedroll, or null when none is placed.
func _nearest_bed_pos(s: Dictionary) -> Variant:
	var pos: Vector3 = s.get("pos", Vector3.ZERO)
	var best: Variant = null
	var best_dist := INF
	for building in s.get("buildings", []):
		if int(building.get("kind", -1)) != Inventory.ItemId.BEDROLL:
			continue
		var d := _flat_distance(pos, building["pos"])
		if d < best_dist:
			best_dist = d
			best = building["pos"]
	return best


## The next upgrade in UPGRADE_ORDER that is not owned yet and can be
## crafted right now (stations included), or -1.
func _next_upgrade(s: Dictionary) -> int:
	var inv: Inventory = s.get("inventory", null)
	if inv == null:
		return -1
	for item in UPGRADE_ORDER:
		if inv.count(item) > 0:
			continue
		var recipe := Inventory.recipe_for(item)
		if recipe == null:
			continue
		if Inventory.can_craft(recipe, inv,
				bool(s.get("near_workbench", false)), bool(s.get("near_campfire", false))):
			return item
	return -1


## The item the active quest wants crafted, or -1. The bot crafts it even
## when it already owns one, because the quest log only counts crafts made
## while the quest is active - an axe crafted during the first quest would
## otherwise leave the chain stuck forever. -1 unless the recipe's materials
## and stations are ready, so a waiting quest never starves gathering.
func _quest_craft_target(s: Dictionary) -> int:
	var quest: Dictionary = s.get("quest", {})
	if int(quest.get("goal_type", -1)) != Progression.QuestLog.QuestGoalType.CRAFT:
		return -1
	var item := int(quest.get("item", -1))
	var inv: Inventory = s.get("inventory", null)
	if item < 0 or inv == null:
		return -1
	var recipe := Inventory.recipe_for(item)
	if recipe == null:
		return -1
	if not Inventory.can_craft(recipe, inv,
			bool(s.get("near_workbench", false)), bool(s.get("near_campfire", false))):
		return -1
	return item


## The building the bot should place now (rule 6), or -1: a campfire when it
## is dark and none is near (heal/shelter) or a campfire recipe waits, a
## workbench when a workbench recipe waits, a bedroll when the bot wants to
## sleep. Nothing is placed just to own a building: each case is a real need.
func _needed_placement(s: Dictionary) -> int:
	var inv: Inventory = s.get("inventory", null)
	if inv == null:
		return -1
	var hp := float(s.get("hp", 100.0))
	var max_hp := maxf(float(s.get("max_hp", 100.0)), 1.0)
	var night := bool(s.get("night", false))
	if not bool(s.get("near_campfire", false)) \
			and inv.count(Inventory.ItemId.CAMPFIRE) > 0 \
			and (night or _station_recipe_waiting(inv, Inventory.ItemId.CAMPFIRE)):
		return Inventory.ItemId.CAMPFIRE
	if not bool(s.get("near_workbench", false)) \
			and inv.count(Inventory.ItemId.WORKBENCH) > 0 \
			and _station_recipe_waiting(inv, Inventory.ItemId.WORKBENCH):
		return Inventory.ItemId.WORKBENCH
	if night and hp < max_hp * SLEEP_HP_FRAC and not _has_bedroll(s) \
			and inv.count(Inventory.ItemId.BEDROLL) > 0:
		return Inventory.ItemId.BEDROLL
	return -1


## Whether `station` unlocks a recipe that is actually wanted: its materials
## are ready and its product is not owned yet (so placing the station is
## worth it, and an owned item never keeps a station waiting).
func _station_recipe_waiting(inv: Inventory, station: int) -> bool:
	for recipe in Inventory.RECIPES:
		var gated := (station == Inventory.ItemId.WORKBENCH and recipe.needs_workbench) \
			or (station == Inventory.ItemId.CAMPFIRE and recipe.needs_campfire)
		if not gated or inv.count(recipe.output) > 0:
			continue
		var ready := true
		for entry in recipe.cost:
			if inv.count(entry[0]) < entry[1]:
				ready = false
				break
		if ready:
			return true
	return false
