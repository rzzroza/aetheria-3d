class_name GuardSystem
extends RefCounted
## Village guards: three humanoids that patrol waypoints around the village
## spawn (the origin). A provoked guard turns hostile, chases the player and
## hits in melee on a cooldown.
##
## Owned by the caller and runs headless: all state lives in plain fields and
## is serialized with to_save()/from_save(); the avatars are optional visual
## nodes under the parent passed to spawn_avatars().

const GUARD_COUNT := 3

# Patrol ring around the origin.
const WAYPOINT_RADIUS := 6.0
const WAYPOINT_STEP := 1.5
const WAYPOINT_PHASE := 0.7
const WAYPOINTS_PER_GUARD := 4

# Movement and combat tuning.
const PATROL_SPEED := 1.6
const CHASE_SPEED := 3.4
const ARRIVE_DIST := 0.4
const ATTACK_RANGE := 1.6
const ATTACK_INTERVAL := 1.4
const ATTACK_DAMAGE := 8.0
const MAX_HP := 40.0
## XP and flash color a slain guard reports to the kill handling.
const DEATH_XP := 15.0
const DEATH_COLOR := Color8(200, 60, 50)

## One village guard.
class Guard:
	var pos := Vector3.ZERO
	var hp := 40.0
	var max_hp := 40.0
	var hostile := false
	var attack_cd := 0.0
	var patrol_index := 0
	## Patrol loop for this guard (around the origin).
	var waypoints: Array[Vector3] = []
	## Visual humanoid (null in pure-logic tests).
	var avatar: Node3D

var guards: Array[Guard] = []

func _init() -> void:
	for i in GUARD_COUNT:
		var guard := Guard.new()
		guard.max_hp = MAX_HP
		guard.hp = MAX_HP
		for k in WAYPOINTS_PER_GUARD:
			var angle := k * TAU / WAYPOINTS_PER_GUARD + i * WAYPOINT_PHASE
			var radius := WAYPOINT_RADIUS + i * WAYPOINT_STEP
			var x := sin(angle) * radius
			var z := cos(angle) * radius
			guard.waypoints.append(Vector3(x, World.terrain_height(x, z), z))
		guard.pos = guard.waypoints[0]
		guards.append(guard)

## Advances every guard one step: patrol while neutral; chase the player and
## attack in melee range on a cooldown while hostile. `on_hit_player(damage)`
## is called once per landed attack. Returns {attacks: int, damage: float}.
func tick(dt: float, player_pos: Vector3, on_hit_player: Callable) -> Dictionary:
	var result := {"attacks": 0, "damage": 0.0}
	if dt <= 0.0:
		return result
	for guard: Guard in guards:
		guard.attack_cd = maxf(guard.attack_cd - dt, 0.0)
		var to_player := Vector3(player_pos.x - guard.pos.x, 0.0, player_pos.z - guard.pos.z)
		var dist := to_player.length()
		if not guard.hostile:
			_patrol(guard, dt)
		elif dist > ATTACK_RANGE:
			var dir := to_player / maxf(dist, 1e-4)
			guard.pos.x += dir.x * CHASE_SPEED * dt
			guard.pos.z += dir.z * CHASE_SPEED * dt
		elif guard.attack_cd <= 0.0:
			guard.attack_cd = ATTACK_INTERVAL
			on_hit_player.call(ATTACK_DAMAGE)
			result["attacks"] += 1
			result["damage"] += ATTACK_DAMAGE
		guard.pos.y = World.terrain_height(guard.pos.x, guard.pos.z)
		_sync_avatar(guard, to_player)
	return result

## Walks the guard toward its current waypoint and advances the patrol index
## on arrival.
func _patrol(guard: Guard, dt: float) -> void:
	if guard.waypoints.is_empty():
		return
	var target: Vector3 = guard.waypoints[guard.patrol_index]
	var delta := Vector3(target.x - guard.pos.x, 0.0, target.z - guard.pos.z)
	var dist := delta.length()
	if dist < ARRIVE_DIST:
		guard.patrol_index = (guard.patrol_index + 1) % guard.waypoints.size()
		return
	var dir := delta / dist
	guard.pos.x += dir.x * PATROL_SPEED * dt
	guard.pos.z += dir.z * PATROL_SPEED * dt

## Damages every guard within `radius` (ground plane) of `pos` and marks the
## survivors hostile. Slain guards are removed and returned as
## [{pos, xp, color, kind}] so the caller can feed them to the existing kill
## handling.
##
## kind is EnemyManager.EnemyKind.SHADE because Game._handle_deaths and
## ContractSystem.on_kill only know EnemyKind: reusing the shade kind lets a
## guard death grant XP, particles, quest/contract progress and essence drops
## without touching the caller. A dedicated GUARD kind would need changes in
## enemies.gd and game.gd, which this module must not make.
func provoke(pos: Vector3, radius: float, damage: float) -> Array:
	var deaths: Array = []
	var i := 0
	while i < guards.size():
		var guard: Guard = guards[i]
		if Vector2(guard.pos.x - pos.x, guard.pos.z - pos.z).length() <= radius:
			guard.hp -= damage
			if guard.hp <= 0.0:
				deaths.append({
					"pos": guard.pos,
					"xp": DEATH_XP,
					"color": DEATH_COLOR,
					"kind": EnemyManager.EnemyKind.SHADE,
				})
				_free_avatar(guard)
				guards.remove_at(i)
				continue
			guard.hostile = true
		i += 1
	return deaths

## Builds one primitive humanoid per guard under `parent` (helmet, body and
## spear through the Models helpers, like CompanionSystem.spawn_avatar).
func spawn_avatars(parent: Node3D) -> void:
	for guard: Guard in guards:
		if guard.avatar != null:
			continue
		var root := Node3D.new()
		root.name = "VillageGuard"
		var body := Models.add_part(root, Models.cylinder_mesh(8, 0.22, 1.0),
			Color8(70, 90, 120), Vector3(0.0, 0.85, 0.0))
		body.name = "Body"
		var legs := Models.add_part(root, Models.cylinder_mesh(6, 0.16, 0.5),
			Color8(50, 45, 40), Vector3(0.0, 0.28, 0.0))
		legs.name = "Legs"
		var head := Models.add_part(root, Models.sphere_mesh(8, 6, 0.16),
			Color8(0.92, 0.78, 0.66), Vector3(0.0, 1.5, 0.0))
		head.name = "Head"
		var helmet := Models.add_part(root, Models.sphere_mesh(8, 4, 0.19, 0.6),
			Color8(120, 125, 130), Vector3(0.0, 1.6, 0.0))
		helmet.name = "Helmet"
		var spear := Models.add_part(root, Models.cylinder_mesh(6, 0.03, 1.9),
			Color8(95, 70, 45), Vector3(0.32, 1.0, 0.0))
		spear.name = "Spear"
		var tip := Models.add_part(spear, Models.cone_mesh(6, 0.06, 0.22),
			Color8(170, 175, 180), Vector3(0.0, 1.05, 0.0))
		tip.name = "SpearTip"
		parent.add_child(root)
		guard.avatar = root
		root.position = guard.pos
		root.rotation.y = atan2(guard.pos.x, guard.pos.z)

## JSON-safe guard state (hostile flags and hp, one entry per live guard).
func to_save() -> Dictionary:
	var entries: Array = []
	for guard: Guard in guards:
		entries.append({"hostile": guard.hostile, "hp": guard.hp})
	return {"guards": entries}

## Restores to_save() data; an empty dictionary keeps the defaults (old
## saves have no guard section). Extra saved guards are ignored.
func from_save(data: Dictionary) -> void:
	if data.is_empty():
		return
	var entries: Array = data.get("guards", [])
	for i in mini(entries.size(), guards.size()):
		var entry: Dictionary = entries[i]
		var guard: Guard = guards[i]
		guard.hostile = bool(entry.get("hostile", false))
		guard.hp = clampf(float(entry.get("hp", guard.max_hp)), 0.0, guard.max_hp)

## Keeps the avatar at the authoritative position, facing the player.
func _sync_avatar(guard: Guard, to_player: Vector3) -> void:
	if guard.avatar == null:
		return
	guard.avatar.position = guard.pos
	if to_player.length_squared() > 1e-6:
		guard.avatar.rotation.y = atan2(to_player.x, to_player.z)

## Detaches a slain guard's avatar and frees it.
func _free_avatar(guard: Guard) -> void:
	if guard.avatar == null or not is_instance_valid(guard.avatar):
		return
	if guard.avatar.get_parent() != null:
		guard.avatar.get_parent().remove_child(guard.avatar)
	guard.avatar.queue_free()
