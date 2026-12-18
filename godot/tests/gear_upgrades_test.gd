extends TestCase
## GearUpgrades: cost checks, tier limits and the derived damage/armor bonuses.


func _vault() -> Inventory:
	var inv := Inventory.new()
	inv.add(Inventory.ItemId.ESSENCE, 100)
	inv.add(Inventory.ItemId.WOOD, 100)
	inv.add(Inventory.ItemId.STONE, 100)
	inv.add(Inventory.ItemId.FIBER, 100)
	inv.add(Inventory.ItemId.POTION, 5)
	return inv


func test_upgrade_spends_materials_and_raises_the_bonus() -> void:
	var up := GearUpgrades.new()
	var inv := _vault()
	check_eq(up.damage_bonus(), 0.0, "no bonus at tier 0")
	check(up.can_upgrade(GearUpgrades.Line.WEAPON, inv), "the first tier is affordable")
	check(up.upgrade(GearUpgrades.Line.WEAPON, inv), "the upgrade applies")
	check_eq(inv.count(Inventory.ItemId.ESSENCE), 98, "essence was spent")
	check_eq(inv.count(Inventory.ItemId.WOOD), 95, "wood was spent")
	check_almost(up.damage_bonus(), 3.0, 1e-4, "the tier adds damage")


func test_upgrade_refused_without_materials() -> void:
	var up := GearUpgrades.new()
	var inv := Inventory.new()
	inv.add(Inventory.ItemId.ESSENCE, 1)
	check(not up.can_upgrade(GearUpgrades.Line.WEAPON, inv), "missing materials block it")
	check(not up.upgrade(GearUpgrades.Line.WEAPON, inv), "and nothing is applied")
	check_eq(up.levels[GearUpgrades.Line.WEAPON], 0, "the tier did not move")


func test_lines_max_out_and_armor_is_capped() -> void:
	var up := GearUpgrades.new()
	var inv := _vault()
	var tiers: int = GearUpgrades.TIERS[GearUpgrades.Line.ARMOR].size()
	for i in tiers:
		check(up.upgrade(GearUpgrades.Line.ARMOR, inv), "tier %d applies" % i)
	check(not up.upgrade(GearUpgrades.Line.ARMOR, inv), "a maxed line refuses more")
	check(up.armor_reduction() <= GearUpgrades.MAX_REDUCTION,
		"reduction stays under the cap")


func test_save_round_trip() -> void:
	var up := GearUpgrades.new()
	var inv := _vault()
	up.upgrade(GearUpgrades.Line.WEAPON, inv)
	up.upgrade(GearUpgrades.Line.ARMOR, inv)
	var restored := GearUpgrades.new()
	restored.from_save(up.to_save())
	check_almost(restored.damage_bonus(), up.damage_bonus(), 1e-4, "damage survives the save")
	check_almost(restored.armor_reduction(), up.armor_reduction(), 1e-4, "armor survives the save")
	restored.from_save({"weapon": 99, "armor": -3})
	check_eq(restored.levels[GearUpgrades.Line.WEAPON],
		GearUpgrades.TIERS[GearUpgrades.Line.WEAPON].size(), "saved tiers clamp to the tree")
	check_eq(restored.levels[GearUpgrades.Line.ARMOR], 0, "negative tiers clamp to 0")
