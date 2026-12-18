extends TestCase
## Sign cooldowns, timed windows and their effects on the enemy manager.

const ORIGIN := Vector3.ZERO


## A bare shade (no visual node) at `pos` with `hp` health, already in `mgr`.
func _shade(mgr: EnemyManager, pos: Vector3, hp: float = 100.0) -> EnemyManager.Enemy:
	var enemy := EnemyManager.Enemy.new()
	enemy.pos = pos
	enemy.hp = hp
	mgr.enemies.append(enemy)
	return enemy


func test_igni_burns_once_then_waits_for_the_cooldown() -> void:
	var signs := Signs.new()
	var mgr := EnemyManager.new()
	var enemy := _shade(mgr, Vector3(0.0, 0.0, 2.0))
	var first := signs.cast(Signs.Sign.IGNI, ORIGIN, 0.0, mgr)
	check(bool(first["ok"]), "the first Igni casts")
	check_almost(enemy.hp, 100.0 - Signs.IGNI_DAMAGE, 1e-4, "Igni burns the shade in front")
	var second := signs.cast(Signs.Sign.IGNI, ORIGIN, 0.0, mgr)
	check(not bool(second["ok"]), "Igni is on cooldown right after a cast")
	signs.tick(Signs.COOLDOWN[Signs.Sign.IGNI])
	check(signs.ready(Signs.Sign.IGNI), "the cooldown expires after its duration")


func test_igni_kills_and_returns_the_dead_shade() -> void:
	var signs := Signs.new()
	var mgr := EnemyManager.new()
	_shade(mgr, Vector3(0.0, 0.0, 2.0), 5.0)
	var result := signs.cast(Signs.Sign.IGNI, ORIGIN, 0.0, mgr)
	check_eq(result["deaths"].size(), 1, "the slain shade is reported")
	check_eq(mgr.enemies.size(), 0, "and removed from the manager")


func test_quen_opens_a_timed_shield_window() -> void:
	var signs := Signs.new()
	var mgr := EnemyManager.new()
	signs.cast(Signs.Sign.QUEN, ORIGIN, 0.0, mgr)
	check_almost(signs.quen_timer, Signs.QUEN_SECS, 1e-4, "Quen starts its window")
	signs.tick(1.0)
	check_almost(signs.quen_timer, Signs.QUEN_SECS - 1.0, 1e-4, "and ages with time")
	check(Signs.QUEN_REDUCTION > 0.0 and Signs.QUEN_REDUCTION < 1.0,
		"the shield only absorbs part of the damage")


func test_yrden_places_a_field_at_the_caster() -> void:
	var signs := Signs.new()
	var mgr := EnemyManager.new()
	var where := Vector3(3.0, 0.0, 4.0)
	signs.cast(Signs.Sign.YRDEN, where, 0.0, mgr)
	check_eq(signs.yrden_pos, where, "the field is placed where the sign was cast")
	check_almost(signs.yrden_timer, Signs.YRDEN_SECS, 1e-4, "and runs for its duration")


func test_axii_stuns_only_shades_in_range() -> void:
	var signs := Signs.new()
	var mgr := EnemyManager.new()
	var near := _shade(mgr, Vector3(2.0, 0.0, 0.0))
	var far := _shade(mgr, Vector3(30.0, 0.0, 0.0))
	signs.cast(Signs.Sign.AXII, ORIGIN, 0.0, mgr)
	check_almost(near.stun, Signs.AXII_STUN, 1e-4, "the nearby shade is stunned")
	check_eq(far.stun, 0.0, "the distant shade is unaffected")
	near.stun = 0.0
	mgr.apply_area(ORIGIN, 5.0, 2.0, 0.0)
	check_almost(near.slow, 2.0, 1e-4, "apply_area slows shades inside the radius")
	check_eq(far.slow, 0.0, "and leaves the ones outside alone")


func test_aard_pushes_the_shade_away() -> void:
	var signs := Signs.new()
	var mgr := EnemyManager.new()
	var enemy := _shade(mgr, Vector3(0.0, 0.0, 2.0))
	signs.cast(Signs.Sign.AARD, ORIGIN, 0.0, mgr)
	check(enemy.pos.z > 2.0, "Aard pushes the shade along the facing direction")


func test_unknown_sign_id_is_refused_not_crashing() -> void:
	var signs := Signs.new()
	var mgr := EnemyManager.new()
	check(not signs.ready(99), "an unknown sign is never ready")
	var result := signs.cast(99, ORIGIN, 0.0, mgr)
	check(not bool(result["ok"]), "casting an unknown sign fails cleanly")
