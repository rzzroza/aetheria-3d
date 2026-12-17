extends TestCase
## Crafting tests, mirroring the Rust crafting tests in src/inventory.rs
## (exact materials, atomic failure, station gating, reachable
## ingredients) plus the full 13-recipe table and its UI text.

## The Rust RECIPES table: [output, [[id, n], ...], needs_workbench, needs_campfire].
func _expected_recipes() -> Array:
	return [
		[Inventory.ItemId.AXE, [[Inventory.ItemId.WOOD, 3]], false, false],
		[Inventory.ItemId.PICKAXE, [[Inventory.ItemId.WOOD, 3], [Inventory.ItemId.STONE, 2]], false, false],
		[Inventory.ItemId.SWORD, [[Inventory.ItemId.WOOD, 2], [Inventory.ItemId.STONE, 3]], false, false],
		[Inventory.ItemId.TORCH, [[Inventory.ItemId.WOOD, 1], [Inventory.ItemId.FIBER, 2]], false, false],
		[Inventory.ItemId.CAMPFIRE, [[Inventory.ItemId.WOOD, 5], [Inventory.ItemId.STONE, 5]], false, false],
		[Inventory.ItemId.WORKBENCH, [[Inventory.ItemId.WOOD, 8], [Inventory.ItemId.STONE, 4]], false, false],
		[Inventory.ItemId.WALL, [[Inventory.ItemId.WOOD, 4]], false, false],
		[Inventory.ItemId.FLOOR, [[Inventory.ItemId.WOOD, 2]], false, false],
		[Inventory.ItemId.BEDROLL, [[Inventory.ItemId.WOOD, 3], [Inventory.ItemId.FIBER, 4]], false, false],
		[Inventory.ItemId.SPEAR, [[Inventory.ItemId.WOOD, 4], [Inventory.ItemId.STONE, 2], [Inventory.ItemId.ESSENCE, 1]], true, false],
		[Inventory.ItemId.LANTERN, [[Inventory.ItemId.ESSENCE, 2], [Inventory.ItemId.WOOD, 2], [Inventory.ItemId.STONE, 1]], true, false],
		[Inventory.ItemId.STEW, [[Inventory.ItemId.BERRY, 3]], false, true],
		[Inventory.ItemId.POTION, [[Inventory.ItemId.BERRY, 2], [Inventory.ItemId.ESSENCE, 1]], false, false],
	]


func _inv_with(cost: Array) -> Inventory:
	var inv := Inventory.new()
	for entry in cost:
		inv.add(entry[0], entry[1])
	return inv


func test_recipe_table_matches_the_rust_recipes() -> void:
	var expected := _expected_recipes()
	check_eq(Inventory.RECIPES.size(), expected.size(), "13 recipes")
	check_eq(Inventory.RECIPES.size(), 13, "the Rust table has 13 recipes")
	for i in mini(Inventory.RECIPES.size(), expected.size()):
		var recipe: Inventory.Recipe = Inventory.RECIPES[i]
		check_eq(recipe.output, expected[i][0], "recipe %d output (display order)" % i)
		check_eq(recipe.cost, expected[i][1], "recipe %d cost" % i)
		check_eq(recipe.needs_workbench, expected[i][2], "recipe %d workbench flag" % i)
		check_eq(recipe.needs_campfire, expected[i][3], "recipe %d campfire flag" % i)


func test_recipe_for_finds_each_output_and_rejects_raw_items() -> void:
	var seen := {}
	for expected in _expected_recipes():
		var recipe := Inventory.recipe_for(expected[0])
		check(recipe != null, "recipe_for finds %d" % expected[0])
		if recipe != null:
			check_eq(recipe.output, expected[0], "recipe_for returns the matching recipe")
			check(not seen.has(recipe.output), "output %d appears in RECIPES once" % recipe.output)
			seen[recipe.output] = true
	check_eq(Inventory.recipe_for(Inventory.ItemId.WOOD), null, "raw wood has no recipe")
	check_eq(Inventory.recipe_for(Inventory.ItemId.ESSENCE), null, "raw essence has no recipe")


func test_cost_text_lists_each_ingredient() -> void:
	var pickaxe := Inventory.recipe_for(Inventory.ItemId.PICKAXE)
	check_eq(pickaxe.cost_text(), "3 Kayu + 2 Batu", "pickaxe cost text")
	var spear := Inventory.recipe_for(Inventory.ItemId.SPEAR)
	check_eq(spear.cost_text(), "4 Kayu + 2 Batu + 1 Esensi", "spear cost text")
	var potion := Inventory.recipe_for(Inventory.ItemId.POTION)
	check_eq(potion.cost_text(), "2 Beri + 1 Esensi", "potion cost text")


func test_craft_with_exact_materials_succeeds() -> void:
	var recipe := Inventory.recipe_for(Inventory.ItemId.AXE)
	var inv := Inventory.new()
	inv.add(Inventory.ItemId.WOOD, 3)
	check(Inventory.can_craft(recipe, inv, false, false), "axe is craftable by hand")
	check(Inventory.craft(recipe, inv, false, false), "craft succeeds")
	check_eq(inv.count(Inventory.ItemId.AXE), 1, "axe made")
	check_eq(inv.count(Inventory.ItemId.WOOD), 0, "wood consumed")


func test_craft_without_materials_fails_and_changes_nothing() -> void:
	var recipe := Inventory.recipe_for(Inventory.ItemId.PICKAXE)
	var inv := Inventory.new()
	inv.add(Inventory.ItemId.WOOD, 2)  # not enough wood, no stone
	check(not Inventory.can_craft(recipe, inv, false, false), "missing stone blocks the craft")
	check(not Inventory.craft(recipe, inv, false, false), "craft fails")
	check_eq(inv.count(Inventory.ItemId.WOOD), 2, "wood untouched on failure")
	check_eq(inv.count(Inventory.ItemId.PICKAXE), 0, "nothing made")
	check_eq(inv.count(Inventory.ItemId.STONE), 0, "nothing invented")


func test_craft_leaves_surplus_and_stacks_output() -> void:
	var recipe := Inventory.recipe_for(Inventory.ItemId.WALL)
	var inv := Inventory.new()
	inv.add(Inventory.ItemId.WOOD, 10)
	check(Inventory.craft(recipe, inv, false, false), "first wall")
	check(Inventory.craft(recipe, inv, false, false), "second wall")
	check_eq(inv.count(Inventory.ItemId.WALL), 2, "outputs stack")
	check_eq(inv.count(Inventory.ItemId.WOOD), 2, "only the cost is consumed")


func test_station_gated_recipe_requires_station() -> void:
	var recipe := Inventory.recipe_for(Inventory.ItemId.STEW)  # needs a campfire
	var inv := Inventory.new()
	inv.add(Inventory.ItemId.BERRY, 3)
	check(not Inventory.can_craft(recipe, inv, true, false), "no campfire, no stew")
	check(not Inventory.craft(recipe, inv, true, false), "craft refused without a campfire")
	check_eq(inv.count(Inventory.ItemId.BERRY), 3, "berries kept on refusal")
	check(Inventory.craft(recipe, inv, true, true), "campfire lights the pot")
	check_eq(inv.count(Inventory.ItemId.STEW), 1, "stew made")
	check_eq(inv.count(Inventory.ItemId.BERRY), 0, "berries eaten")


func test_workbench_recipe_needs_the_workbench_not_the_campfire() -> void:
	var recipe := Inventory.recipe_for(Inventory.ItemId.SPEAR)  # needs a workbench
	var inv := _inv_with(recipe.cost)
	check(not Inventory.can_craft(recipe, inv, false, true), "a campfire is not a workbench")
	check(not Inventory.craft(recipe, inv, false, true), "craft refused without a workbench")
	check_eq(inv.count(Inventory.ItemId.SPEAR), 0, "no spear yet")
	check(Inventory.can_craft(recipe, inv, true, false), "workbench is enough")
	check(Inventory.craft(recipe, inv, true, false), "spear crafts at the workbench")
	check_eq(inv.count(Inventory.ItemId.SPEAR), 1, "spear made")


func test_every_recipe_crafts_with_exact_materials_and_stations() -> void:
	for recipe in Inventory.RECIPES:
		var inv := _inv_with(recipe.cost)
		check(Inventory.can_craft(recipe, inv, true, true), "recipe %d craftable with materials and stations" % recipe.output)
		check(Inventory.craft(recipe, inv, true, true), "recipe %d crafts" % recipe.output)
		check_eq(inv.count(recipe.output), 1, "recipe %d made one output" % recipe.output)
		for entry in recipe.cost:
			check_eq(inv.count(entry[0]), 0, "recipe %d consumed ingredient %d" % [recipe.output, entry[0]])


func test_each_station_requirement_is_enforced() -> void:
	for recipe in Inventory.RECIPES:
		var inv := _inv_with(recipe.cost)
		check_eq(Inventory.can_craft(recipe, inv, false, true), not recipe.needs_workbench,
			"recipe %d workbench gate" % recipe.output)
		check_eq(Inventory.can_craft(recipe, inv, true, false), not recipe.needs_campfire,
			"recipe %d campfire gate" % recipe.output)


func test_missing_any_single_ingredient_blocks_crafting() -> void:
	for recipe in Inventory.RECIPES:
		for i in recipe.cost.size():
			var inv := Inventory.new()
			for j in recipe.cost.size():
				var n: int = recipe.cost[j][1] - 1 if j == i else recipe.cost[j][1]
				if n > 0:
					inv.add(recipe.cost[j][0], n)
			check(not Inventory.can_craft(recipe, inv, true, true),
				"recipe %d blocked without ingredient %d" % [recipe.output, i])


func test_every_recipe_has_accessible_ingredients() -> void:
	# Every cost item must be a raw resource or itself craftable.
	var raw := [Inventory.ItemId.WOOD, Inventory.ItemId.STONE, Inventory.ItemId.BERRY,
		Inventory.ItemId.FIBER, Inventory.ItemId.ESSENCE]
	for recipe in Inventory.RECIPES:
		for entry in recipe.cost:
			check(entry[0] in raw or Inventory.recipe_for(entry[0]) != null,
				"recipe %d needs %d which cannot be obtained" % [recipe.output, entry[0]])
