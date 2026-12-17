extends TestCase
## Survival stats tests, mirroring the Rust stats_tests in src/player.rs
## (Player.Stats: damage clamp, starvation drain, stamina sprint/regen).


func test_defaults_are_full() -> void:
	var s := Player.Stats.new()
	check_eq(s.hp, Player.Stats.MAX_HP, "hp starts at max")
	check_eq(s.max_hp, Player.Stats.MAX_HP, "max_hp starts at max")
	check_eq(s.hunger, Player.Stats.MAX_HUNGER, "hunger starts at max")
	check_eq(s.stamina, Player.Stats.MAX_STAMINA, "stamina starts at max")


func test_damage_never_makes_hp_negative() -> void:
	var s := Player.Stats.new()
	s.damage(1000.0)
	check_eq(s.hp, 0.0, "hp floors at zero")
	check(s.is_dead(), "zero hp is dead")
	s.damage(-5.0)  # negative damage is ignored
	check_eq(s.hp, 0.0, "negative damage must not heal")


func test_hunger_reaches_zero_and_stays() -> void:
	var s := Player.Stats.new()
	for i in range(10_000):
		s.update(1.0, false)
	check_eq(s.hunger, 0.0, "hunger bottoms out at zero")


func test_hp_drains_only_while_starving() -> void:
	var fed := Player.Stats.new()
	fed.update(1.0, false)
	check_eq(fed.hp, Player.Stats.MAX_HP, "no hp loss while fed")

	var starving := Player.Stats.new()
	starving.hunger = 0.0
	starving.update(1.0, false)
	check(starving.hp < Player.Stats.MAX_HP, "hp must drain while starving")


func test_stamina_drains_when_sprinting_and_regens_otherwise() -> void:
	var s := Player.Stats.new()
	s.update(1.0, true)
	check(s.stamina < Player.Stats.MAX_STAMINA, "sprint drains stamina")
	var drained := s.stamina
	s.update(1.0, false)
	check(s.stamina > drained, "rest regens stamina")
	# Never exceeds the cap.
	for i in range(1000):
		s.update(1.0, false)
	check_eq(s.stamina, Player.Stats.MAX_STAMINA, "stamina never exceeds cap")
