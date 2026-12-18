class_name CompanionSystem
extends RefCounted
## Eleri, the player's sorceress companion: an affinity meter, follow/wait
## orders, three support abilities on their own cooldowns, gifts, milestone
## quests, a player-triggered romance and contextual banter.
##
## The system is owned by Game and runs headless: the avatar is only a visual
## node under Game.parent, all state lives in plain fields and is serialized
## with to_save()/from_save().

enum State { FOLLOW, WAIT }

## Preloaded by path so the avatar does not depend on the global class cache.
const CharacterKitScript := preload("res://scripts/character_kit.gd")

const NAME := "Eleri"
const MAX_AFFINITY := 100.0
## Affinity needed before a confession can start the romance.
const CONFESS_MIN_AFFINITY := 70.0

# Ability tuning.
const HEAL_CD := 15.0
const HEAL_AMOUNT := 20.0
## She heals only below this fraction of max HP (and only in combat).
const HEAL_THRESHOLD := 0.6
const FROST_CD := 8.0
const FROST_RANGE := 7.0
const FROST_DAMAGE := 12.0
const WARD_CD := 25.0
const WARD_DURATION := 6.0
## Damage reduction while the ward is up (the same as the Quen sign).
const WARD_REDUCTION := 0.5
## Enemies closer than this make her ward and attack.
const ENGAGE_RADIUS := 10.0

# Follow behaviour.
const FOLLOW_OFFSET := Vector3(-1.6, 0.0, -1.6)
const FOLLOW_SPEED := 6.0
## A waiting companion snaps back to the player beyond this distance.
const WAIT_LEASH := 16.0

## Affinity gained by gifting one item.
const GIFT_VALUES := {
	Inventory.ItemId.BERRY: 2.0,
	Inventory.ItemId.STEW: 4.0,
	Inventory.ItemId.POTION: 6.0,
	Inventory.ItemId.ESSENCE: 8.0,
}
## Affinity milestones that trigger companion quests (bond_0, bond_1, ...).
const QUEST_AFFINITY := [25.0, 50.0, 80.0]
const ROMANCE_QUEST := "romance"

## Contextual lines; the pick rotates with the bond so it changes as the
## affinity grows. Keys: idle, combat, gift, wait, romance.
const BANTER := {
	"idle": [
		"Eleri: Angin di lembah ini terasa aneh...",
		"Eleri: Kau bertahan lebih lama dari yang kuduga.",
		"Eleri: Aku mencium jejak sihir lama di utara.",
		"Eleri: Beristirahatlah, aku menjaga malam ini.",
	],
	"combat": [
		"Eleri: Mundur! Aku menahannya!",
		"Eleri: Awas sayap kirimu!",
		"Eleri: Es membekukan mereka. Serang sekarang!",
		"Eleri: Kau bertarung baik. Aku di belakangmu.",
	],
	"gift": [
		"Eleri: Untukku? ...Terima kasih.",
		"Eleri: Kau ingat apa yang kusuka.",
		"Eleri: Ini berharga. Aku menyimpannya.",
		"Eleri: Hampir seperti kau membacaku.",
	],
	"wait": [
		"Eleri: Baik, aku menunggu di sini.",
		"Eleri: Panggil bila kau butuh aku.",
	],
	"romance": [
		"Eleri: Aku tidak mudah percaya. Tapi kau... lain.",
		"Eleri: Jangan beri harapan yang tidak bisa kau pegang.",
		"Eleri: Kau membuatku lupa bahwa aku harus kembali ke menara.",
		"Eleri: Aku memilihmu. Bukan karena takdir, karena keputusanku.",
	],
}

var affinity := 0.0
var state := State.FOLLOW
var romanced := false
## Gift history as given item ids (duplicates keep the count JSON-safe).
var gift_log: Array[int] = []
## Triggered companion quests: id -> true.
var quests: Dictionary = {}
var pending_quests: Array[String] = []

var heal_cd := 0.0
var frost_cd := 0.0
var ward_cd := 0.0
## Remaining seconds of the damage-reduction ward.
var ward_timer := 0.0
## Visual avatar (null in pure-logic tests).
var avatar: Node3D


## Raises the affinity meter (clamped) and triggers any milestone quests.
func add_affinity(amount: float) -> void:
	affinity = clampf(affinity + amount, 0.0, MAX_AFFINITY)
	_check_quests()


## Bond tier: 0 distant, 1 friendly, 2 close, 3 romanced. Tier 3 only ever
## comes from the player's confession, never from affinity alone.
func stage() -> int:
	if romanced:
		return 3
	if affinity >= 60.0:
		return 2
	if affinity >= 30.0:
		return 1
	return 0


## Follow/wait order. Returns the new state.
func toggle_follow() -> int:
	state = State.WAIT if state == State.FOLLOW else State.FOLLOW
	return state


func is_following() -> bool:
	return state == State.FOLLOW


## Gifts one carried item: removes it from `inventory` and raises affinity.
## Returns false for an unliked or uncarried item.
func give_gift(item: int, inventory: Inventory) -> bool:
	if not GIFT_VALUES.has(item):
		return false
	if not inventory.remove(item, 1):
		return false
	gift_log.append(item)
	var value: float = GIFT_VALUES[item]
	add_affinity(value)
	return true


## The player's confession. High affinity alone never advances the romance:
## this call is the player's explicit choice (stage 3). Returns true when it
## started the romance.
func confess() -> bool:
	if romanced or affinity < CONFESS_MIN_AFFINITY:
		return false
	romanced = true
	add_affinity(10.0)
	return true


## Companion quests triggered since the last call (drained).
func take_quest_events() -> Array[String]:
	var events: Array[String] = []
	events.assign(pending_quests)
	pending_quests.clear()
	return events


## A contextual line for the dialogue box or interaction prompt.
func banter(context: String) -> String:
	var lines: Array = BANTER.get(context, BANTER["idle"])
	if lines.is_empty():
		return ""
	var index := (int(affinity) + gift_log.size()) % lines.size()
	var line: String = lines[index]
	return line


## Advances cooldowns and the avatar, then lets her act: heal a hurt player in
## combat, ward when enemies are near, frost-bolt the nearest shade. Returns
## {healed: bool, warded: bool, deaths: Array, banter: String}.
func tick(dt: float, player_pos: Vector3, stats: Player.Stats, enemies: EnemyManager) -> Dictionary:
	var result := {"healed": false, "warded": false, "deaths": [], "banter": ""}
	if dt <= 0.0:
		return result
	heal_cd = maxf(heal_cd - dt, 0.0)
	frost_cd = maxf(frost_cd - dt, 0.0)
	ward_cd = maxf(ward_cd - dt, 0.0)
	ward_timer = maxf(ward_timer - dt, 0.0)
	_move_avatar(dt, player_pos)
	var origin := player_pos
	if avatar != null:
		origin = avatar.position
	var target := _nearest_enemy(origin, enemies)
	if target.is_empty():
		return result
	if stats.hp > 0.0 and stats.hp < stats.max_hp * HEAL_THRESHOLD and heal_cd <= 0.0:
		stats.hp = minf(stats.hp + HEAL_AMOUNT, stats.max_hp)
		heal_cd = HEAL_CD
		result["healed"] = true
	if ward_timer <= 0.0 and ward_cd <= 0.0:
		ward_timer = WARD_DURATION
		ward_cd = WARD_CD
		result["warded"] = true
	if frost_cd <= 0.0:
		var enemy_pos: Vector3 = target["pos"]
		var to := enemy_pos - origin
		var yaw := atan2(to.x, to.z)
		result["deaths"] = enemies.damage_in_cone(origin, yaw, FROST_RANGE, FROST_DAMAGE)
		frost_cd = FROST_CD
		result["banter"] = banter("combat")
	return result


## Builds the sorceress avatar under `parent`: the rigged character kit when
## imported (idle playing), else primitives (robe, torso, head, hair, staff
## and orb). Returns the root node.
func spawn_avatar(parent: Node3D) -> Node3D:
	if CharacterKitScript.available():
		avatar = CharacterKitScript.build("cook", {
			"shirt": "#6a3fa0", "trousers": "#3a2a55", "boots": "#2a1f3a",
			"hair": "#3a1f14", "linen": "#d8c8f0",
		})
		avatar.name = "Companion"
		avatar.scale = Vector3.ONE * 0.92
		parent.add_child(avatar)
		return avatar
	avatar = Node3D.new()
	avatar.name = "Companion"
	var robe := Models.add_part(avatar, Models.cone_mesh(10, 0.45, 1.3),
		Color(0.42, 0.2, 0.62), Vector3(0.0, 0.65, 0.0))
	robe.name = "Robe"
	var torso := Models.add_part(avatar, Models.cylinder_mesh(8, 0.2, 0.6),
		Color(0.5, 0.26, 0.7), Vector3(0.0, 1.25, 0.0))
	torso.name = "Torso"
	var head := Models.add_part(avatar, Models.sphere_mesh(8, 6, 0.18),
		Color(0.92, 0.78, 0.66), Vector3(0.0, 1.68, 0.0))
	head.name = "Head"
	var hair := Models.add_part(avatar, Models.sphere_mesh(8, 6, 0.2, 0.9),
		Color(0.35, 0.12, 0.08), Vector3(0.0, 1.74, -0.03))
	hair.name = "Hair"
	var staff := Models.add_part(avatar, Models.cylinder_mesh(6, 0.03, 1.7),
		Color(0.35, 0.25, 0.15), Vector3(0.35, 0.9, 0.0))
	staff.name = "Staff"
	var orb := Models.add_part(avatar, Models.sphere_mesh(8, 6, 0.1),
		Color(0.4, 0.8, 1.0), Vector3(0.35, 1.8, 0.0))
	orb.name = "Orb"
	parent.add_child(avatar)
	return avatar


## JSON-safe companion state for the save file.
func to_save() -> Dictionary:
	return {
		"affinity": affinity,
		"state": state,
		"romanced": romanced,
		"gifts": gift_log.duplicate(),
		"quests": quests.duplicate(),
	}


## Restores to_save() data; an empty dictionary keeps the defaults (old saves
## have no companion section).
func from_save(data: Dictionary) -> void:
	if data.is_empty():
		return
	affinity = clampf(float(data.get("affinity", 0.0)), 0.0, MAX_AFFINITY)
	state = State.WAIT if int(data.get("state", State.FOLLOW)) == State.WAIT else State.FOLLOW
	romanced = bool(data.get("romanced", false))
	gift_log.clear()
	for item in data.get("gifts", []):
		gift_log.append(int(item))
	quests.clear()
	var saved_quests: Dictionary = data.get("quests", {})
	for key in saved_quests:
		quests[str(key)] = bool(saved_quests[key])
	# Re-derive milestones, then drop the popups for quests already done.
	_check_quests()
	pending_quests.clear()


## Bot/UI-readable state.
func summary() -> Dictionary:
	return {
		"name": NAME,
		"affinity": affinity,
		"stage": stage(),
		"following": is_following(),
		"romanced": romanced,
	}


## Marks every affinity milestone and the romance once, queueing the newly
## reached ones for the caller.
func _check_quests() -> void:
	for i in QUEST_AFFINITY.size():
		var threshold: float = QUEST_AFFINITY[i]
		var id := "bond_%d" % i
		if affinity >= threshold and not quests.has(id):
			quests[id] = true
			pending_quests.append(id)
	if romanced and not quests.has(ROMANCE_QUEST):
		quests[ROMANCE_QUEST] = true
		pending_quests.append(ROMANCE_QUEST)


## The closest shade within ENGAGE_RADIUS of `origin` as {"pos": Vector3}, or
## {} when none is near.
func _nearest_enemy(origin: Vector3, enemies: EnemyManager) -> Dictionary:
	var best := {}
	var best_dist := ENGAGE_RADIUS
	for enemy: EnemyManager.Enemy in enemies.enemies:
		var d := Vector2(enemy.pos.x - origin.x, enemy.pos.z - origin.z).length()
		if d < best_dist:
			best_dist = d
			best = {"pos": enemy.pos}
	return best


## Follows the player at her offset, or holds position while waiting (she
## snaps back when the player leaves the leash).
func _move_avatar(dt: float, player_pos: Vector3) -> void:
	if avatar == null:
		return
	var target := player_pos + FOLLOW_OFFSET
	target.y = World.terrain_height(target.x, target.z)
	var dist := avatar.position.distance_to(player_pos)
	if state == State.WAIT:
		if dist > WAIT_LEASH:
			avatar.position = target
	else:
		avatar.position = avatar.position.lerp(target, minf(dt * FOLLOW_SPEED, 1.0))
	avatar.rotation.y = atan2(player_pos.x - avatar.position.x, player_pos.z - avatar.position.z)
