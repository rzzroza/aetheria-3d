extends TestCase
## Level progression tests, mirroring the Rust level tests in
## src/progression.rs (XP curve, level ups carrying the remainder,
## multiple levels from a huge XP grant).


func test_xp_curve_grows_with_level() -> void:
	check(Progression.Level.xp_to_next(2) > Progression.Level.xp_to_next(1), "level 2 costs more than level 1")
	check(Progression.Level.xp_to_next(10) > Progression.Level.xp_to_next(9), "curve keeps growing")
	check(Progression.Level.xp_to_next(1) > 0.0, "first level needs xp")


func test_add_xp_levels_up_and_carries_remainder() -> void:
	var l := Progression.Level.new()
	var need := Progression.Level.xp_to_next(1)
	check_eq(l.add_xp(need - 5.0), 0, "not enough xp to level up")
	check_eq(l.level, 1, "still level 1")
	check_eq(l.add_xp(10.0), 1, "ten more xp levels up")
	check_eq(l.level, 2, "now level 2")
	check_almost(l.xp, 5.0, 1e-4, "remainder carried into the new level")


func test_huge_xp_grants_multiple_levels() -> void:
	var l := Progression.Level.new()
	var gained := l.add_xp(10_000.0)
	check(gained >= 3, "huge xp gives many levels (gained=%d)" % gained)
	check(l.fraction() >= 0.0 and l.fraction() < 1.0, "fraction stays in 0..1")
