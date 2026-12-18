extends TestCase
## Minimap tests (Task 36): the world-to-map projection, dot collection from
## world data (resources/enemies/campfires, alive and in range only), the
## 2 Hz refresh throttle, the toggle and the bottom-right placement.
## minimap.gd is loaded dynamically so a missing class fails these checks
## instead of breaking the runner.


const MINIMAP_PATH := "res://scripts/minimap.gd"


func _load_minimap_script() -> Script:
	return load(MINIMAP_PATH)


## Builds the minimap under a Control of `screen` size: [parent, map].
func _build(screen: Vector2 = Vector2(1280, 720)) -> Array:
	var script := _load_minimap_script()
	if script == null:
		return [null, null]
	var parent := Control.new()
	parent.size = screen
	var map = script.new()
	map.build(parent)
	return [parent, map]


func _constant(script: Script, name: String):
	return script.get_script_constant_map()[name]


## Layout rect of `control` from its anchors/offsets against `parent_size`,
## the same math Control uses when the window is resized.
func _rect(control: Control, parent_size: Vector2) -> Rect2:
	var left := control.anchor_left * parent_size.x + control.offset_left
	var top := control.anchor_top * parent_size.y + control.offset_top
	var right := control.anchor_right * parent_size.x + control.offset_right
	var bottom := control.anchor_bottom * parent_size.y + control.offset_bottom
	return Rect2(left, top, right - left, bottom - top)


func test_projection_maps_world_offsets_to_pixels() -> void:
	var script := _load_minimap_script()
	check(script != null, "minimap.gd must exist")
	if script == null:
		return
	var center := Vector3(10.0, 0.0, -5.0)
	var size: float = _constant(script, "SIZE")
	var radius: float = _constant(script, "RADIUS")
	check_eq(script.call("project", center, center, radius, size),
		Vector2(size / 2.0, size / 2.0), "the player is the center of the map")
	check_eq(script.call("project", center + Vector3(radius, 0.0, 0.0), center, radius, size),
		Vector2(size, size / 2.0), "+x is right")
	check_eq(script.call("project", center + Vector3(0.0, 50.0, radius), center, radius, size),
		Vector2(size / 2.0, size), "+z is down and height is ignored")
	check_eq(script.call("project", center + Vector3(radius * 0.5, 0.0, 0.0), center, radius, size),
		Vector2(size * 0.75, size / 2.0), "half the radius is half way to the edge")


func test_range_check_drops_far_dots() -> void:
	var script := _load_minimap_script()
	check(script != null, "minimap.gd must exist")
	if script == null:
		return
	var center := Vector3.ZERO
	var radius: float = _constant(script, "RADIUS")
	check(script.call("in_range", Vector3(radius, 0.0, 0.0), center, radius),
		"a dot exactly at the radius counts")
	check(not script.call("in_range", Vector3(radius + 0.1, 0.0, 0.0), center, radius),
		"a dot beyond the radius is dropped")
	check(script.call("in_range", Vector3(0.0, 999.0, 0.0), center, radius),
		"height does not matter for the top-down map")


func test_refresh_collects_world_dots() -> void:
	var built := _build()
	var parent: Control = built[0]
	var map = built[1]
	check(map != null, "minimap.gd must exist and build")
	if map == null:
		parent.free()
		return
	var center := Vector3.ZERO
	var resources := [
		World.ResourceNode.new(World.ResourceKind.TREE, null, Vector3(5, 0, 0)),
		World.ResourceNode.new(World.ResourceKind.ROCK, null, Vector3(0, 0, 5)),
		World.ResourceNode.new(World.ResourceKind.BUSH, null, Vector3(-5, 0, 0)),
	]
	resources[0].depleted = true
	resources.append(World.ResourceNode.new(World.ResourceKind.TREE, null, Vector3(999, 0, 0)))
	var enemy := EnemyManager.Enemy.new()
	enemy.pos = Vector3(0, 0, -5)
	var buildings := [
		World.Building.new(Inventory.ItemId.CAMPFIRE, null, Vector3(3, 0, 3), 0.0),
		World.Building.new(Inventory.ItemId.WALL, null, Vector3(4, 0, 4), 0.0),
	]
	map.refresh(center, 0.0, resources, [enemy], buildings)
	var kinds: Array = []
	for dot in map.dots:
		kinds.append(dot["kind"])
	check_eq(kinds, ["rock", "bush", "enemy", "campfire"],
		"one dot per alive, in-range resource/enemy/campfire; depleted and far ones are skipped")
	var colors := {}
	for dot in map.dots:
		colors[dot["kind"]] = dot["color"]
	check(colors["enemy"] != colors["campfire"], "enemies and campfires have distinct colors")
	check(colors["rock"] != colors["bush"], "resource kinds have their own colors")
	var half: float = _constant(_load_minimap_script(), "SIZE") / 2.0
	var radius: float = _constant(_load_minimap_script(), "RADIUS")
	for dot in map.dots:
		if dot["kind"] == "enemy":
			check_almost(dot["pos"].x, half, 0.01, "the enemy dot keeps its x")
			check_almost(dot["pos"].y, half - 5.0 / radius * half, 0.01,
				"the enemy dot is projected on the z axis")
	parent.free()


func test_refresh_is_throttled_to_2hz() -> void:
	var built := _build()
	var parent: Control = built[0]
	var map = built[1]
	check(map != null, "minimap.gd must exist and build")
	if map == null:
		parent.free()
		return
	var before: int = map.refresh_count
	var refreshed := 0
	for i in 4:
		if map.update_world(0.25, Vector3.ZERO, 0.0, [], [], []):
			refreshed += 1
	check_eq(refreshed, 2, "four 0.25 s frames refresh twice (2 Hz)")
	check_eq(map.refresh_count - before, 2, "the refresh counter matches")
	check(not map.update_world(0.25, Vector3.ZERO, 0.0, [], [], []),
		"a frame before the interval does not refresh")
	check(map.update_world(0.25, Vector3.ZERO, 0.0, [], [], []),
		"the interval boundary refreshes")
	parent.free()


func test_toggle_hides_the_map() -> void:
	var built := _build()
	var parent: Control = built[0]
	var map = built[1]
	check(map != null, "minimap.gd must exist and build")
	if map == null:
		parent.free()
		return
	check(map.visible, "the minimap starts visible")
	map.toggle()
	check(not map.visible, "toggle hides it")
	map.toggle()
	check(map.visible, "toggle shows it again")
	parent.free()


func test_bottom_right_placement() -> void:
	for screen in [Vector2(1280, 720), Vector2(1600, 720)]:
		var built := _build(screen)
		var parent: Control = built[0]
		var map = built[1]
		check(map != null, "minimap.gd must exist and build")
		if map == null:
			parent.free()
			continue
		var rect := _rect(map, screen)
		var size: float = _constant(_load_minimap_script(), "SIZE")
		check_eq(rect.size, Vector2(size, size), "the minimap is a small square")
		check(Rect2(Vector2.ZERO, screen).encloses(rect),
			"the minimap stays on screen at %s" % screen)
		check(rect.position.x >= screen.x / 2.0, "the minimap sits on the right half")
		check(rect.position.y >= screen.y / 2.0, "the minimap sits on the bottom half")
		parent.free()
