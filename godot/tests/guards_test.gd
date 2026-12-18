extends TestCase
## GuardSystem tests: patrol, provoke/hostile chase+attack, kill rewards,
## save round-trip. Headless and standalone (no Game/main wiring).

func _make() -> GuardSystem:
	return GuardSystem.new()


func _noop(_dmg: float) -> void:
	pass


func test_patrol_stays_near_waypoints() -> void:
	var gs := _make()
	var g: GuardSystem.Guard = gs.guards[0]
	var start := g.pos
	for i in 180:
		gs.tick(1.0 / 60.0, Vector3(999.0, 0.0, 999.0), _noop)
	var moved := start.distance_to(g.pos)
	check(moved > 0.1, "neutral guard patrols (moves)")
	# Waypoints form a small loop near the village spawn.
	var near := false
	for wp: Vector3 in g.waypoints:
		if Vector2(g.pos.x - wp.x, g.pos.z - wp.z).length() < 6.0:
			near = true
	check(near, "neutral guard stays near its patrol waypoints")
	check(not g.hostile, "patrol does not make guard hostile")


func test_provoke_turns_guard_hostile() -> void:
	var gs := _make()
	var g: GuardSystem.Guard = gs.guards[0]
	var far: GuardSystem.Guard = gs.guards[2]
	var deaths := gs.provoke(g.pos, 2.0, 10.0)
	check_eq(deaths.size(), 0, "light hit does not kill")
	check(g.hostile, "survivor is hostile")
	check(g.hp < g.max_hp, "hp reduced")
	check(not far.hostile, "far guard stays neutral")
	# A second provoke hits the same guard, not the far one.
	var before := far.hp
	gs.provoke(g.pos, 2.0, 5.0)
	check_eq(far.hp, before, "out-of-radius guard not damaged")


func test_hostile_guard_chases_and_hits() -> void:
	var gs := _make()
	var g: GuardSystem.Guard = gs.guards[0]
	g.hostile = true
	g.attack_cd = 0.0
	var start := g.pos
	var player_pos := start + Vector3(0.0, 0.0, 6.0)
	player_pos.y = World.terrain_height(player_pos.x, player_pos.z)
	var hits: Array[float] = []
	var on_hit := func(dmg: float) -> void: hits.append(dmg)
	for i in 120:
		gs.tick(1.0 / 60.0, player_pos, on_hit)
	check(g.pos.distance_to(player_pos) < start.distance_to(player_pos), "hostile guard chases player")
	# Put player in melee range and ensure an attack lands.
	hits.clear()
	g.attack_cd = 0.0
	g.pos = Vector3(player_pos.x, player_pos.y, player_pos.z - 0.5)
	g.pos.y = World.terrain_height(g.pos.x, g.pos.z)
	gs.tick(1.0 / 60.0, player_pos, on_hit)
	check_eq(hits.size(), 1, "hostile guard hits in melee range")
	check(hits[0] > 0.0, "hit deals damage")
	# Cooldown blocks the next immediate hit.
	gs.tick(1.0 / 60.0, player_pos, on_hit)
	check_eq(hits.size(), 1, "cooldown blocks immediate second hit")


func test_kills_return_one_death_entry() -> void:
	var gs := _make()
	var g: GuardSystem.Guard = gs.guards[0]
	var pos := g.pos
	var deaths := gs.provoke(pos, 2.0, 9999.0)
	check_eq(deaths.size(), 1, "one death entry")
	var d: Dictionary = deaths[0]
	check_eq(d["kind"], EnemyManager.EnemyKind.SHADE, "kind is SHADE for existing kill handling")
	check(d["xp"] > 0.0, "xp reward")
	check(d["pos"] is Vector3, "pos is Vector3")
	check(d["color"] is Color, "color present for kill FX")
	check_eq(gs.guards.size(), 2, "slain guard removed")
	# Killing from distance/radius 0 does not affect others.
	var deaths2 := gs.provoke(Vector3(999.0, 0.0, 999.0), 0.5, 9999.0)
	check_eq(deaths2.size(), 0, "no kill outside radius")


func test_spawn_avatars_builds_one_humanoid_per_guard() -> void:
	var gs := _make()
	var parent := Node3D.new()
	gs.spawn_avatars(parent)
	check_eq(parent.get_child_count(), 3, "one avatar per guard")
	var avatar: Node3D = gs.guards[0].avatar
	check(avatar.get_node_or_null("Helmet") != null, "guard wears a helmet")
	check(avatar.get_node_or_null("Body") != null, "guard has a body")
	check(avatar.get_node_or_null("Spear") != null, "guard carries a spear")
	check_almost(avatar.position.y, World.terrain_height(avatar.position.x, avatar.position.z), 1e-3,
		"avatar stands on the terrain")
	parent.free()


func test_save_roundtrip() -> void:
	var gs := _make()
	gs.provoke(gs.guards[0].pos, 2.0, 10.0)
	gs.guards[1].hostile = true
	gs.guards[1].hp = 33.0
	var data := gs.to_save()
	var gs2 := GuardSystem.new()
	gs2.from_save(data)
	check(gs2.guards[0].hostile, "hostile flag restored")
	check(gs2.guards[1].hostile, "hostile flag restored")
	check_almost(gs2.guards[0].hp, gs.guards[0].hp, 0.01, "hp restored")
	check_almost(gs2.guards[1].hp, 33.0, 0.01, "hp value restored")
	check(not gs2.guards[2].hostile, "neutral guard stays neutral")
	# Empty save keeps defaults.
	var gs3 := GuardSystem.new()
	var hp_before := gs3.guards[0].hp
	gs3.from_save({})
	check_almost(gs3.guards[0].hp, hp_before, 0.01, "empty save keeps defaults")
