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


func test_stats_grow_with_day() -> void:
	for kind in [EnemyManager.EnemyKind.SHADE, EnemyManager.EnemyKind.SWIFT, EnemyManager.EnemyKind.BRUTE]:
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


func test_day_two_pool_widens_with_rust_weights() -> void:
	var rng := GameRng.new_seeded(123)
	var saw_other := false
	for i in 50:
		if EnemyManager.pick_kind(rng, 2) != EnemyManager.EnemyKind.SHADE:
			saw_other = true
	check(saw_other, "day 2 can pick swift or brute")

	# Brute 25%, swift 35%, shade 40% (roll < 0.25 / < 0.6).
	var rng2 := GameRng.new_seeded(999)
	var counts := {
		EnemyManager.EnemyKind.SHADE: 0,
		EnemyManager.EnemyKind.SWIFT: 0,
		EnemyManager.EnemyKind.BRUTE: 0,
	}
	var n := 4000
	for i in n:
		counts[EnemyManager.pick_kind(rng2, 2)] += 1
	check_almost(float(counts[EnemyManager.EnemyKind.BRUTE]) / n, 0.25, 0.03, "brute share")
	check_almost(float(counts[EnemyManager.EnemyKind.SWIFT]) / n, 0.35, 0.03, "swift share")
	check_almost(float(counts[EnemyManager.EnemyKind.SHADE]) / n, 0.40, 0.03, "shade share")


func test_kills_drop_essence() -> void:
	check_eq(EnemyManager.drops_for_kills(0), [], "no kills, no drops")
	check_eq(EnemyManager.drops_for_kills(2), [[Inventory.ItemId.ESSENCE, 2]],
		"two kills drop two essence")
	check_eq(EnemyManager.drops_for_kills(5), [[Inventory.ItemId.ESSENCE, 5]],
		"kills map to essence one to one")
