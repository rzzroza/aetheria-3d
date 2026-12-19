extends TestCase
## Enemy kind and cone combat math tests, mirroring the Rust enemy tests
## in src/enemies.rs (cone hits, day scaling, weighted kind picks, drops).

const ORIGIN := Vector3.ZERO


func test_target_in_front_is_in_cone() -> void:
	check_eq(EnemyManager.ATTACK_HALF_ANGLE, 60.0, "melee half angle is 60 degrees")
	check(EnemyManager.cone_contains(ORIGIN, 0.0, 2.4, 60.0, Vector3(0.0, 0.0, 2.0)),
		"target straight ahead, in range")


func test_target_behind_is_not_in_cone() -> void:
	check(not EnemyManager.cone_contains(ORIGIN, 0.0, 2.4, 60.0, Vector3(0.0, 0.0, -2.0)),
		"target behind the attacker")


func test_target_out_of_range_is_not_in_cone() -> void:
	check(not EnemyManager.cone_contains(ORIGIN, 0.0, 2.4, 60.0, Vector3(0.0, 0.0, 10.0)),
		"target too far away")


func test_cone_edges_and_rotation() -> void:
	check(EnemyManager.cone_contains(ORIGIN, 0.0, 3.0, 60.0, Vector3(2.0, 0.0, 2.0)),
		"45 degrees off-center is inside a 60 degree half angle")
	check(not EnemyManager.cone_contains(ORIGIN, 0.0, 3.0, 60.0, Vector3(2.9, 0.0, 0.5)),
		"nearly sideways is outside")
	check(EnemyManager.cone_contains(ORIGIN, PI / 2.0, 3.0, 60.0, Vector3(2.0, 0.0, 0.0)),
		"yaw rotates the cone")


func test_overlapping_target_counts_as_hit() -> void:
	check(EnemyManager.cone_contains(ORIGIN, 0.0, 2.4, 60.0, ORIGIN),
		"standing on the attacker counts as a hit")


func test_kind_stats_match_the_rust_formulas() -> void:
	var shade := EnemyManager.kind_stats(EnemyManager.EnemyKind.SHADE, 1)
	check_almost(shade["hp"], 36.0, 1e-4, "shade hp 30+6d")
	check_almost(shade["speed"], 2.72, 1e-4, "shade speed 2.6+0.12d")
	check_almost(shade["damage"], 9.0, 1e-4, "shade damage 8+d")
	check_almost(shade["xp"], 12.0, 1e-4, "shade xp 10+2d")
	check_eq(shade["scale"], 1.0, "shade scale")
	check_eq(shade["body"], Color8(52, 30, 70), "shade body color")
	check_eq(shade["eye"], Color8(235, 70, 210), "shade eye color")

	var swift := EnemyManager.kind_stats(EnemyManager.EnemyKind.SWIFT, 2)
	check_almost(swift["hp"], 26.0, 1e-4, "swift hp 18+4d")
	check_almost(swift["speed"], 4.7, 1e-4, "swift speed 4.4+0.15d")
	check_almost(swift["damage"], 7.6, 1e-4, "swift damage 6+0.8d")
	check_almost(swift["xp"], 11.0, 1e-4, "swift xp 8+1.5d")
	check_eq(swift["scale"], 0.75, "swift scale")
	check_eq(swift["body"], Color8(20, 80, 80), "swift body color")
	check_eq(swift["eye"], Color8(90, 255, 240), "swift eye color")

	var brute := EnemyManager.kind_stats(EnemyManager.EnemyKind.BRUTE, 3)
	check_almost(brute["hp"], 90.0, 1e-4, "brute hp 60+10d")
	check_almost(brute["speed"], 2.04, 1e-4, "brute speed 1.8+0.08d")
	check_almost(brute["damage"], 16.6, 1e-4, "brute damage 13+1.2d")
	check_almost(brute["xp"], 34.0, 1e-4, "brute xp 22+4d")
	check_eq(brute["scale"], 1.35, "brute scale")
	check_eq(brute["body"], Color8(80, 24, 30), "brute body color")
	check_eq(brute["eye"], Color8(255, 140, 50), "brute eye color")


func test_new_kinds_match_their_formulas() -> void:
	var shade := EnemyManager.kind_stats(EnemyManager.EnemyKind.SHADE, 1)
	var swift := EnemyManager.kind_stats(EnemyManager.EnemyKind.SWIFT, 1)
	var brute := EnemyManager.kind_stats(EnemyManager.EnemyKind.BRUTE, 1)
	var wraith := EnemyManager.kind_stats(EnemyManager.EnemyKind.WRAITH, 1)
	var ghoul := EnemyManager.kind_stats(EnemyManager.EnemyKind.GHOUL, 1)

	# Wraith: fastest kind, frailer than a shade, cold blue, drains on hit.
	check_almost(wraith["hp"], 19.0, 1e-4, "wraith hp 16+3d")
	check_almost(wraith["speed"], 5.2, 1e-4, "wraith speed 5.0+0.2d")
	check_almost(wraith["damage"], 7.7, 1e-4, "wraith damage 7+0.7d")
	check_almost(wraith["drain"], 2.2, 1e-4, "wraith drain 2+0.2d")
	check_almost(wraith["xp"], 16.0, 1e-4, "wraith xp 14+2d")
	check(wraith["hp"] < shade["hp"], "wraith is frailer than a shade")
	check(wraith["speed"] > swift["speed"], "wraith is faster than a swift")
	var wraith_body: Color = wraith["body"]
	var wraith_eye: Color = wraith["eye"]
	check(wraith_body.b > wraith_body.r and wraith_body.b > wraith_body.g,
		"wraith palette is cold blue")
	check(wraith_eye.b > wraith_eye.r, "wraith eyes are blue")
	check(float(shade.get("drain", 0.0)) == 0.0 and float(swift.get("drain", 0.0)) == 0.0
		and float(brute.get("drain", 0.0)) == 0.0, "only the wraith drains")

	# Ghoul: medium speed, green-grey, hp between the shade and the brute.
	check_almost(ghoul["hp"], 53.0, 1e-4, "ghoul hp 45+8d")
	check_almost(ghoul["speed"], 2.3, 1e-4, "ghoul speed 2.2+0.1d")
	check_almost(ghoul["damage"], 10.9, 1e-4, "ghoul damage 10+0.9d")
	check_almost(ghoul["xp"], 19.0, 1e-4, "ghoul xp 16+3d")
	check(ghoul["speed"] > brute["speed"] and ghoul["speed"] < shade["speed"],
		"ghoul speed sits between the brute and the shade")
	var ghoul_body: Color = ghoul["body"]
	check(ghoul_body.g >= ghoul_body.r and ghoul_body.g >= ghoul_body.b,
		"ghoul palette is green-grey")


func test_ghoul_hp_between_shade_and_brute() -> void:
	for day in [1, 2, 3, 5, 8]:
		var shade := EnemyManager.kind_stats(EnemyManager.EnemyKind.SHADE, day)
		var ghoul := EnemyManager.kind_stats(EnemyManager.EnemyKind.GHOUL, day)
		var brute := EnemyManager.kind_stats(EnemyManager.EnemyKind.BRUTE, day)
		check(shade["hp"] < ghoul["hp"] and ghoul["hp"] < brute["hp"],
			"day %d ghoul hp sits between shade and brute" % day)


func test_kind_names_tolerate_new_and_unknown_kinds() -> void:
	for kind in [EnemyManager.EnemyKind.SHADE, EnemyManager.EnemyKind.SWIFT,
			EnemyManager.EnemyKind.BRUTE, EnemyManager.EnemyKind.WRAITH,
			EnemyManager.EnemyKind.GHOUL]:
		check(EnemyManager.KIND_NAMES.has(kind), "kind %d has a display name" % kind)
	check_eq(EnemyManager.kind_name(EnemyManager.EnemyKind.WRAITH), "Wraith", "wraith name")
	check_eq(EnemyManager.kind_name(EnemyManager.EnemyKind.GHOUL), "Ghoul", "ghoul name")
	check_eq(EnemyManager.kind_name(999), "Shade", "unknown kinds fall back to the shade name")


func test_stats_grow_with_day() -> void:
	for kind in [EnemyManager.EnemyKind.SHADE, EnemyManager.EnemyKind.SWIFT, EnemyManager.EnemyKind.BRUTE,
			EnemyManager.EnemyKind.WRAITH, EnemyManager.EnemyKind.GHOUL]:
		var early := EnemyManager.kind_stats(kind, 1)
		var late := EnemyManager.kind_stats(kind, 5)
		check(late["hp"] > early["hp"], "kind %d hp grows with day" % kind)
		check(late["speed"] > early["speed"], "kind %d speed grows with day" % kind)
		check(late["damage"] > early["damage"], "kind %d damage grows with day" % kind)
		check(late["xp"] > early["xp"], "kind %d xp grows with day" % kind)


func test_brute_is_stronger_than_swift() -> void:
	var brute := EnemyManager.kind_stats(EnemyManager.EnemyKind.BRUTE, 1)
	var swift := EnemyManager.kind_stats(EnemyManager.EnemyKind.SWIFT, 1)
	check(brute["hp"] > swift["hp"], "brute has more hp")
	check(brute["damage"] > swift["damage"], "brute hits harder")
	check(brute["speed"] < swift["speed"], "brute is slower")
	check(brute["xp"] > swift["xp"], "brute gives more xp")


func test_day_one_only_picks_shades() -> void:
	var rng := GameRng.new_seeded(123)
	for i in 50:
		check_eq(EnemyManager.pick_kind(rng, 1), EnemyManager.EnemyKind.SHADE,
			"day 1 pick %d is a shade" % i)


func test_new_kinds_never_pick_on_day_one() -> void:
	var rng := GameRng.new_seeded(321)
	for i in 200:
		var kind := EnemyManager.pick_kind(rng, 1)
		check(kind != EnemyManager.EnemyKind.WRAITH and kind != EnemyManager.EnemyKind.GHOUL,
			"day 1 pick %d is never a wraith or ghoul" % i)


func test_day_two_pool_widens_with_rust_weights() -> void:
	var rng := GameRng.new_seeded(123)
	var saw_other := false
	for i in 50:
		if EnemyManager.pick_kind(rng, 2) != EnemyManager.EnemyKind.SHADE:
			saw_other = true
	check(saw_other, "day 2 can pick swift or brute")

	# Brute 25% and swift 35% keep their original roll windows; the tail that
	# used to be all shade now splits into wraith 5%, ghoul 10% and shade 25%
	# (roll < 0.25 / < 0.6 / < 0.65 / < 0.75).
	var rng2 := GameRng.new_seeded(999)
	var counts := {
		EnemyManager.EnemyKind.SHADE: 0,
		EnemyManager.EnemyKind.SWIFT: 0,
		EnemyManager.EnemyKind.BRUTE: 0,
		EnemyManager.EnemyKind.WRAITH: 0,
		EnemyManager.EnemyKind.GHOUL: 0,
	}
	var n := 4000
	for i in n:
		counts[EnemyManager.pick_kind(rng2, 2)] += 1
	check_almost(float(counts[EnemyManager.EnemyKind.BRUTE]) / n, 0.25, 0.03, "brute share")
	check_almost(float(counts[EnemyManager.EnemyKind.SWIFT]) / n, 0.35, 0.03, "swift share")
	check_almost(float(counts[EnemyManager.EnemyKind.WRAITH]) / n, 0.05, 0.03, "wraith share")
	check_almost(float(counts[EnemyManager.EnemyKind.GHOUL]) / n, 0.10, 0.03, "ghoul share")
	check_almost(float(counts[EnemyManager.EnemyKind.SHADE]) / n, 0.25, 0.03, "shade share")
	check(counts[EnemyManager.EnemyKind.WRAITH] > 0 and counts[EnemyManager.EnemyKind.GHOUL] > 0,
		"the new kinds can spawn from day 2 on")


func test_kills_drop_essence() -> void:
	check_eq(EnemyManager.drops_for_kills(0), [], "no kills, no drops")
	check_eq(EnemyManager.drops_for_kills(2), [[Inventory.ItemId.ESSENCE, 2]],
		"two kills drop two essence")
	check_eq(EnemyManager.drops_for_kills(5), [[Inventory.ItemId.ESSENCE, 5]],
		"kills map to essence one to one")


# ---------------------------------------------------------------------------
# Runtime: spawning, chasing, attacking, despawn, cone damage, flash, clamp
# ---------------------------------------------------------------------------

## Runs one EnemyManager.update step. Until the runtime API exists the call
## would abort the test silently (the runner would print PASS anyway), so a
## missing method records a real failure instead.
func _update(mgr: EnemyManager, dt: float, pos: Vector3, night: bool, day: int,
		rng: GameRng, on_hit: Callable, parent: Node3D) -> bool:
	if not mgr.has_method("update"):
		check(false, "EnemyManager.update(dt, player_pos, night, day, rng, on_hit_player, parent) is missing")
		return false
	mgr.update(dt, pos, night, day, rng, on_hit, parent)
	return true


func _cone_hit(mgr: EnemyManager, pos: Vector3, yaw: float, range_m: float, damage: float):
	if not mgr.has_method("damage_in_cone"):
		check(false, "EnemyManager.damage_in_cone(player_pos, player_yaw, range_m, damage) is missing")
		return null
	return mgr.damage_in_cone(pos, yaw, range_m, damage)


func test_runtime_spawns_only_at_night_and_respects_cap() -> void:
	var mgr := EnemyManager.new()
	var parent := Node3D.new()
	var rng := GameRng.new_seeded(7)
	var noop := func(_dmg: float) -> void: pass
	if not _update(mgr, 10.0, Vector3.ZERO, false, 1, rng, noop, parent):
		parent.free()
		return
	check_eq(mgr.enemies.size(), 0, "no spawns during the day")
	check_eq(mgr.spawn_timer, 0.0, "daytime does not tick the spawn timer")
	if not _update(mgr, 0.1, Vector3.ZERO, true, 1, rng, noop, parent):
		parent.free()
		return
	check_eq(mgr.enemies.size(), 1, "the first night frame spawns a shade")
	check_almost(mgr.spawn_timer, 4.5, 1e-4, "the spawn timer resets to 4.5 s")
	_update(mgr, 4.0, Vector3.ZERO, true, 1, rng, noop, parent)
	check_eq(mgr.enemies.size(), 1, "no spawn before the timer elapses")
	_update(mgr, 0.5, Vector3.ZERO, true, 1, rng, noop, parent)
	check_eq(mgr.enemies.size(), 2, "second spawn after 4.5 s")
	for i in 20:
		_update(mgr, 4.5, Vector3.ZERO, true, 1, rng, noop, parent)
	check_eq(mgr.enemies.size(), 6, "night spawns stop at the day-1 cap (4 + 2*day)")
	check_eq(parent.get_child_count(), 6, "one visual node per enemy")
	# The cap grows with the day.
	var mgr2 := EnemyManager.new()
	var parent2 := Node3D.new()
	var rng2 := GameRng.new_seeded(8)
	for i in 30:
		_update(mgr2, 4.5, Vector3.ZERO, true, 2, rng2, noop, parent2)
	check_eq(mgr2.enemies.size(), 8, "day-2 cap is 4 + 2*2")
	parent.free()
	parent2.free()


func test_enemy_chases_player_and_faces_them() -> void:
	var mgr := EnemyManager.new()
	var parent := Node3D.new()
	var rng := GameRng.new_seeded(11)
	var noop := func(_dmg: float) -> void: pass
	if not _update(mgr, 0.1, Vector3.ZERO, true, 1, rng, noop, parent):
		parent.free()
		return
	check_eq(mgr.enemies.size(), 1, "one shade spawned")
	var enemy = mgr.enemies[0]
	enemy.pos = Vector3(0.0, 0.0, 10.0)
	_update(mgr, 0.5, Vector3.ZERO, true, 1, rng, noop, parent)
	check_almost(Vector2(enemy.pos.x, enemy.pos.z).length(), 10.0 - 2.72 * 0.5, 1e-3,
		"the shade closes in at the day-1 shade speed")
	check_almost(enemy.node.rotation.y, PI, 1e-4, "the shade faces the player")
	check_almost(enemy.node.position.y, World.terrain_height(enemy.pos.x, enemy.pos.z) + 0.75, 0.09,
		"the shade hovers above the terrain with a small bob")
	# Contact range: it stops instead of walking through the player.
	enemy.pos = Vector3(0.0, 0.0, 1.2)
	_update(mgr, 0.5, Vector3.ZERO, true, 1, rng, noop, parent)
	check_almost(enemy.pos.z, 1.2, 1e-4, "inside 1.4 m the shade holds position")
	parent.free()


func test_enemy_attacks_every_attack_interval() -> void:
	var mgr := EnemyManager.new()
	var parent := Node3D.new()
	var rng := GameRng.new_seeded(13)
	var hits: Array = []
	var on_hit := func(dmg: float) -> void: hits.append(dmg)
	if not _update(mgr, 0.1, Vector3.ZERO, true, 1, rng, on_hit, parent):
		parent.free()
		return
	var enemy = mgr.enemies[0]
	enemy.pos = Vector3(0.0, 0.0, 1.0)
	_update(mgr, 0.1, Vector3.ZERO, true, 1, rng, on_hit, parent)
	check_eq(hits.size(), 1, "contact range lands one hit")
	check_almost(hits[0], 9.0, 1e-4, "day-1 shade damage is 8 + d")
	_update(mgr, 0.5, Vector3.ZERO, true, 1, rng, on_hit, parent)
	check_eq(hits.size(), 1, "the 1.2 s cooldown blocks the next hit")
	_update(mgr, 0.7, Vector3.ZERO, true, 1, rng, on_hit, parent)
	check_eq(hits.size(), 2, "another hit once the cooldown expires")
	parent.free()


func test_enemies_despawn_at_dawn_and_when_far() -> void:
	var mgr := EnemyManager.new()
	var parent := Node3D.new()
	var rng := GameRng.new_seeded(17)
	var noop := func(_dmg: float) -> void: pass
	if not _update(mgr, 0.1, Vector3.ZERO, true, 1, rng, noop, parent):
		parent.free()
		return
	check_eq(mgr.enemies.size(), 1, "spawned at night")
	_update(mgr, 0.1, Vector3.ZERO, false, 1, rng, noop, parent)
	check_eq(mgr.enemies.size(), 0, "dawn dissolves the shades")
	check_eq(parent.get_child_count(), 0, "the visual node is removed")
	_update(mgr, 4.5, Vector3.ZERO, true, 1, rng, noop, parent)
	check_eq(mgr.enemies.size(), 1, "spawned again the next night")
	mgr.enemies[0].pos = Vector3(100.0, 0.0, 100.0)
	_update(mgr, 0.1, Vector3.ZERO, true, 1, rng, noop, parent)
	check_eq(mgr.enemies.size(), 0, "shades left behind dissolve")
	parent.free()


func test_damage_in_cone_hurts_kills_and_drops() -> void:
	var mgr := EnemyManager.new()
	var parent := Node3D.new()
	var rng := GameRng.new_seeded(19)
	var noop := func(_dmg: float) -> void: pass
	if not _update(mgr, 0.1, Vector3.ZERO, true, 1, rng, noop, parent):
		parent.free()
		return
	var enemy = mgr.enemies[0]
	enemy.pos = Vector3(0.0, 0.0, 2.0)
	var hp_before: float = enemy.hp
	var deaths = _cone_hit(mgr, Vector3.ZERO, 0.0, 2.6, 5.0)
	if deaths == null:
		parent.free()
		return
	check_eq(deaths.size(), 0, "a weak hit does not kill")
	check_almost(enemy.hp, hp_before - 5.0, 1e-4, "the cone hit removes hp")
	check(enemy.flash > 0.0, "the hit starts the white flash")
	# Behind the player nothing is hit.
	enemy.pos = Vector3(0.0, 0.0, -2.0)
	_cone_hit(mgr, Vector3.ZERO, 0.0, 2.6, 5.0)
	check_almost(enemy.hp, hp_before - 5.0, 1e-4, "behind the player is out of the cone")
	# Beyond the weapon range nothing is hit.
	enemy.pos = Vector3(0.0, 0.0, 4.0)
	_cone_hit(mgr, Vector3.ZERO, 0.0, 2.6, 5.0)
	check_almost(enemy.hp, hp_before - 5.0, 1e-4, "beyond 2.6 m is out of range")
	# Kill it.
	enemy.pos = Vector3(0.0, 0.0, 2.0)
	var kills = _cone_hit(mgr, Vector3.ZERO, 0.0, 2.6, 1000.0)
	check_eq(kills.size(), 1, "one kill")
	check_eq(mgr.enemies.size(), 0, "the dead shade is removed")
	check_eq(parent.get_child_count(), 0, "its visual node is removed")
	var st := EnemyManager.kind_stats(EnemyManager.EnemyKind.SHADE, 1)
	check_almost(kills[0]["xp"], st["xp"], 1e-4, "the death carries the shade xp")
	check_eq(kills[0]["color"], st["body"], "the death carries the body color")
	check_eq(typeof(kills[0]["pos"]), TYPE_VECTOR3, "the death carries its position")
	parent.free()


func test_hit_flash_tints_body_then_fades() -> void:
	var mgr := EnemyManager.new()
	var parent := Node3D.new()
	var rng := GameRng.new_seeded(23)
	var noop := func(_dmg: float) -> void: pass
	if not _update(mgr, 0.1, Vector3.ZERO, true, 1, rng, noop, parent):
		parent.free()
		return
	var enemy = mgr.enemies[0]
	enemy.pos = Vector3(0.0, 0.0, 2.0)
	var base: Color = enemy.body_color
	var body := enemy.node.get_node("Body") as MeshInstance3D
	var body_mat := (body.mesh as PrimitiveMesh).material
	check_eq(body_mat.albedo_color, base, "the body starts at its kind color")
	var deaths = _cone_hit(mgr, Vector3.ZERO, 0.0, 2.6, 1.0)
	if deaths == null:
		parent.free()
		return
	_update(mgr, 0.05, Vector3.ZERO, true, 1, rng, noop, parent)
	var tinted: Color = body_mat.albedo_color
	check(tinted.r > base.r and tinted.g > base.g and tinted.b > base.b,
		"the hit flash tints the body toward white")
	_update(mgr, 0.2, Vector3.ZERO, true, 1, rng, noop, parent)
	check_eq(body_mat.albedo_color, base, "the flash fades back to the body color")
	parent.free()


func test_spawns_keep_clear_of_the_player_at_world_edge() -> void:
	var rng := GameRng.new_seeded(42)
	var noop := func(_dmg: float) -> void: pass
	var limit := World.WORLD_HALF - 6.0
	# The player lives within +/-78 m; at the edge the Rust clamp could pin a
	# spawn right on top of them. Every spawn must stay at least 8 m away.
	for player_pos in [Vector3(78.0, 0.0, 0.0), Vector3(78.0, 0.0, 78.0)]:
		for i in 12:
			var mgr := EnemyManager.new()
			var parent := Node3D.new()
			# dt 0: the spawn timer starts ready so a shade spawns, but it
			# does not move yet, so the checked position is the spawn point.
			if not _update(mgr, 0.0, player_pos, true, 1, rng, noop, parent):
				parent.free()
				return
			check_eq(mgr.enemies.size(), 1, "one spawn")
			var enemy = mgr.enemies[0]
			var flat := Vector2(enemy.pos.x - player_pos.x, enemy.pos.z - player_pos.z)
			check(flat.length() >= 8.0,
				"spawn stays 8 m clear of the player at the edge (got %f)" % flat.length())
			check(absf(enemy.pos.x) <= limit + 1e-4 and absf(enemy.pos.z) <= limit + 1e-4,
				"spawn stays inside the world clamp")
			check_almost(enemy.pos.y, World.terrain_height(enemy.pos.x, enemy.pos.z) + 0.75, 0.09,
				"spawn hovers above the terrain")
			parent.free()


func test_attack_lunges_and_hit_wobbles() -> void:
	var mgr := EnemyManager.new()
	var parent := Node3D.new()
	var rng := GameRng.new_seeded(29)
	var noop := func(_dmg: float) -> void: pass
	if not _update(mgr, 0.1, Vector3.ZERO, true, 1, rng, noop, parent):
		parent.free()
		return
	var enemy = mgr.enemies[0]
	# In contact range the shade attacks, then lunges forward for a moment.
	enemy.pos = Vector3(0.0, 0.0, 1.2)
	_update(mgr, 0.05, Vector3.ZERO, true, 1, rng, noop, parent)
	_update(mgr, 0.05, Vector3.ZERO, true, 1, rng, noop, parent)
	var offset := Vector2(enemy.node.position.x - enemy.pos.x, enemy.node.position.z - enemy.pos.z).length()
	check(offset > 0.01, "the attack lunges the visual forward (got %f)" % offset)
	# A cone hit starts the flash and the hurt wobble.
	enemy.pos = Vector3(0.0, 0.0, 2.0)
	if _cone_hit(mgr, Vector3.ZERO, 0.0, 2.6, 1.0) == null:
		parent.free()
		return
	_update(mgr, 0.05, Vector3.ZERO, true, 1, rng, noop, parent)
	check(absf(enemy.node.rotation.z) > 1e-4,
		"the hit wobbles the silhouette (got %f)" % enemy.node.rotation.z)
	check_almost(enemy.node.rotation.y, PI, 1e-4, "the wobble keeps the facing yaw")
	parent.free()


func test_elites_are_gold_and_tougher_from_day_three() -> void:
	var noop := func(_dmg: float) -> void: pass
	var parent := Node3D.new()
	# No elites before day 3.
	for attempt in 40:
		var mgr := EnemyManager.new()
		if not _update(mgr, 0.1, Vector3.ZERO, true, 2, GameRng.new_seeded(attempt + 1), noop, parent):
			parent.free()
			return
		if not mgr.enemies.is_empty():
			var enemy = mgr.enemies[0]
			check_eq(enemy.body_color, EnemyManager.kind_stats(enemy.kind, 2)["body"],
				"day 2 never spawns elites")
	# Day 3+ elites are gold, 1.35x bigger, hp x2.2 and xp x3.
	var found := false
	for attempt in 60:
		var mgr := EnemyManager.new()
		if not _update(mgr, 0.1, Vector3.ZERO, true, 3, GameRng.new_seeded(attempt + 1), noop, parent):
			parent.free()
			return
		if mgr.enemies.is_empty():
			continue
		var enemy = mgr.enemies[0]
		if enemy.body_color != Color8(210, 175, 60):
			continue
		found = true
		var st := EnemyManager.kind_stats(enemy.kind, 3)
		check_almost(enemy.hp, st["hp"] * 2.2, 1e-4, "elite hp is 2.2x")
		check_almost(enemy.xp, st["xp"] * 3.0, 1e-4, "elite xp is 3x")
		check_almost(enemy.node.scale.x, st["scale"] * 1.35, 1e-4, "elite is 1.35x bigger")
		break
	check(found, "a gold elite spawns within 60 seeded attempts on day 3")
	parent.free()


func test_brute_pounces_at_mid_range_then_recovers() -> void:
	var mgr := EnemyManager.new()
	var parent := Node3D.new()
	var rng := GameRng.new_seeded(17)
	var noop := func(_dmg: float) -> void: pass
	if not _update(mgr, 0.1, Vector3.ZERO, true, 1, rng, noop, parent):
		parent.free()
		return
	var enemy = mgr.enemies[0]
	enemy.kind = EnemyManager.EnemyKind.BRUTE
	enemy.pos = Vector3(0.0, 0.0, 7.0)
	enemy.pounce_cd = 0.0
	_update(mgr, 0.2, Vector3.ZERO, true, 1, rng, noop, parent)
	check_almost(Vector2(enemy.pos.x, enemy.pos.z).length(), 7.0 - 1.88 * 2.4 * 0.2, 1e-2,
		"the werewolf charges at 2.4x speed inside 8 m")
	check_eq(enemy.pounce_cd, 0.0, "still charging while farther than 4 m")
	enemy.pos = Vector3(0.0, 0.0, 3.5)
	_update(mgr, 0.05, Vector3.ZERO, true, 1, rng, noop, parent)
	check(enemy.pounce_cd > 0.0, "the pounce goes on cooldown at close range")
	parent.free()


func test_wraith_blinks_closer_but_never_past_the_player() -> void:
	var mgr := EnemyManager.new()
	var parent := Node3D.new()
	var rng := GameRng.new_seeded(31)
	var noop := func(_dmg: float) -> void: pass
	if not _update(mgr, 0.1, Vector3.ZERO, true, 2, rng, noop, parent):
		parent.free()
		return
	var enemy = mgr.enemies[0]
	enemy.kind = EnemyManager.EnemyKind.WRAITH
	enemy.pos = Vector3(0.0, 0.0, 12.0)
	enemy.blink_cd = 0.0
	var before: float = Vector2(enemy.pos.x, enemy.pos.z).length()
	_update(mgr, 0.05, Vector3.ZERO, true, 2, rng, noop, parent)
	var after: float = Vector2(enemy.pos.x, enemy.pos.z).length()
	check(after < before - 3.0, "the blink closes at least 3 m (got %f)" % (before - after))
	check(enemy.pos.z > 0.0, "the blink never crosses the player")
	check(enemy.blink_cd > 0.0, "the blink goes on cooldown")

	# Right beside the player the hop is capped short of them.
	enemy.pos = Vector3(0.0, 0.0, 5.0)
	enemy.blink_cd = 0.0
	_update(mgr, 0.05, Vector3.ZERO, true, 2, rng, noop, parent)
	check(enemy.pos.z > 0.0, "a close blink stops in front of the player")

	# Repeated blinks approach the player but never overtake them (the short
	# loop stays under one spawn interval, so no other shade interferes).
	enemy.pos = Vector3(0.0, 0.0, 12.0)
	var min_z := 12.0
	for i in 20:
		enemy.blink_cd = 0.0
		_update(mgr, 0.2, Vector3.ZERO, true, 2, rng, noop, parent)
		min_z = minf(min_z, enemy.pos.z)
	check(min_z > 0.0, "20 blinks never put the wraith past the player (min z %f)" % min_z)
	check(Vector2(enemy.pos.x, enemy.pos.z).length() < 2.0,
		"the repeated blinks bring the wraith to the player")
	parent.free()


func test_ghoul_lunges_at_mid_range() -> void:
	var mgr := EnemyManager.new()
	var parent := Node3D.new()
	var rng := GameRng.new_seeded(41)
	var noop := func(_dmg: float) -> void: pass
	if not _update(mgr, 0.1, Vector3.ZERO, true, 1, rng, noop, parent):
		parent.free()
		return
	var enemy = mgr.enemies[0]
	enemy.kind = EnemyManager.EnemyKind.GHOUL
	enemy.pos = Vector3(0.0, 0.0, 5.0)
	enemy.pounce_cd = 0.0
	var ghoul_speed: float = EnemyManager.kind_stats(EnemyManager.EnemyKind.GHOUL, 1)["speed"]
	_update(mgr, 0.2, Vector3.ZERO, true, 1, rng, noop, parent)
	check_almost(Vector2(enemy.pos.x, enemy.pos.z).length(), 5.0 - ghoul_speed * 1.8 * 0.2, 1e-2,
		"the ghoul lunges at 1.8x speed inside 6 m")
	check_eq(enemy.pounce_cd, 0.0, "the lunge stays ready while farther than 3 m")
	enemy.pos = Vector3(0.0, 0.0, 2.5)
	_update(mgr, 0.05, Vector3.ZERO, true, 1, rng, noop, parent)
	check(enemy.pounce_cd > 0.0, "the lunge goes on cooldown at close range")
	parent.free()


func test_spawning_new_kinds_keeps_a_known_model_and_name() -> void:
	var mgr := EnemyManager.new()
	var parent := Node3D.new()
	var rng := GameRng.new_seeded(37)
	for kind in [EnemyManager.EnemyKind.WRAITH, EnemyManager.EnemyKind.GHOUL]:
		var enemy := mgr._spawn_enemy(Vector3.ZERO, kind, false, 2, rng, parent)
		check_eq(enemy.kind, kind, "the spawned enemy keeps its kind")
		check_eq(enemy.node.name, EnemyManager.kind_name(kind), "the visual is named after the kind")
		check_eq(enemy.hp, EnemyManager.kind_stats(kind, 2)["hp"], "the spawn uses the kind hp")
	parent.free()


func test_five_kinds_spawn_five_distinct_scales() -> void:
	var kinds := [EnemyManager.EnemyKind.SHADE, EnemyManager.EnemyKind.SWIFT,
		EnemyManager.EnemyKind.BRUTE, EnemyManager.EnemyKind.WRAITH,
		EnemyManager.EnemyKind.GHOUL]
	var stats_scales := {}
	for kind in kinds:
		var scale: float = EnemyManager.kind_stats(kind, 1)["scale"]
		check(not stats_scales.has(scale), "kind %d has a unique stats scale (%f)" % [kind, scale])
		stats_scales[scale] = kind
	var mgr := EnemyManager.new()
	var parent := Node3D.new()
	var rng := GameRng.new_seeded(53)
	var node_scales := {}
	for kind in kinds:
		var enemy := mgr._spawn_enemy(Vector3.ZERO, kind, false, 1, rng, parent)
		node_scales[enemy.node.scale.x] = kind
	check_eq(node_scales.size(), 5, "five kinds spawn five distinct visual scales")
	parent.free()


func test_rigged_enemy_swings_its_combat_attack_clip() -> void:
	# Needs the imported character kit; the primitive path has no animation.
	if not CharacterKit.available():
		return
	var mgr := EnemyManager.new()
	mgr.rigged_visuals = true
	var parent := Node3D.new()
	var rng := GameRng.new_seeded(59)
	var noop := func(_dmg: float) -> void: pass
	if not _update(mgr, 0.1, Vector3.ZERO, true, 1, rng, noop, parent):
		parent.free()
		return
	var enemy = mgr.enemies[0]
	if enemy.anim == null:
		check(false, "the rigged shade has an animation drive")
		parent.free()
		return
	check(enemy.anim.has_animation("attack"), "the enemy library carries the combat attack clip")
	enemy.pos = Vector3(0.0, 0.0, 1.0)
	_update(mgr, 0.05, Vector3.ZERO, true, 1, rng, noop, parent)
	check_eq(enemy.anim.current_animation, "attack", "an attack swings the combat clip")
	parent.free()
