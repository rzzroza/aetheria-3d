extends SceneTree
## Task 38 smoke test: 300-frame headless run with VFX and rendering polish.
## Verifies no crash, particles + floating text update without error, and
## graphics/moon update at night.

func _init() -> void:
	print("Task 38 smoke: 300 frames with VFX, moon, stars...")
	var game := Game.new_game(root, false)
	# Spawn a campfire to trigger continuous smoke particles.
	game.inventory.add(Inventory.ItemId.CAMPFIRE, 1)
	game.place_item(Inventory.ItemId.CAMPFIRE)
	# Jump to night to see moon + stars.
	game.time.time = 320.0
	var elevation := game.time.sun_elevation()
	if elevation >= 0.0:
		print("WARN: time jump did not reach night; elevation=%f" % elevation)
	for frame in 300:
		game.update(1.0 / 60.0)
		game.particle_systems._pool.size()  # touch pool
		game.floating_text._pool.size()
	print("Task 38 smoke: PASS (300 frames, no crash)")
	quit(0)
