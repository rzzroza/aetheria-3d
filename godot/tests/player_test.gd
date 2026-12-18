extends TestCase
## Player node tests: avatar spawn, manual movement/gravity simulation,
## world clamping, jump gating and attack cooldown, mirroring the Rust
## Player in src/player.rs.


## First descendant of `node` whose class matches `type_name`, or null.
func _find_type(node: Node, type_name: String) -> Node:
	for child in node.get_children():
		if child.is_class(type_name):
			return child
		var hit := _find_type(child, type_name)
		if hit != null:
			return hit
	return null


## Every MeshInstance3D with a mesh below `node`, recursively.
func _meshes(node: Node) -> Array:
	var found := []
	for child in node.get_children():
		if child is MeshInstance3D and child.mesh != null:
			found.append(child)
		found.append_array(_meshes(child))
	return found


## Headless contract of the rigged avatar: skinned meshes, a skeleton with
## bones and the clips the player drives.
func _check_rigged_avatar(player: Player, label: String) -> void:
	var skeleton := _find_type(player, "Skeleton3D") as Skeleton3D
	check(skeleton != null, "%s has a Skeleton3D" % label)
	if skeleton != null:
		check(skeleton.get_bone_count() > 0,
			"%s skeleton has bones (got %d)" % [label, skeleton.get_bone_count()])
	var anim := player._anim_player
	check(anim != null, "%s has an AnimationPlayer" % label)
	if anim != null:
		for clip in ["idle", "walk", "run"]:
			check(anim.has_animation(clip), "%s plays the %s clip" % [label, clip])
	check(_meshes(player).size() > 0, "%s has meshes" % label)


func test_spawn_places_player_on_terrain() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	check(player != null, "spawn must return a player")
	check_eq(player.get_parent(), parent, "player is added under the parent")
	check_eq(player.pos, Vector3(0.0, World.terrain_height(0.0, 0.0), 0.0), "player starts at the origin on the terrain")
	check_eq(player.position, player.pos, "node transform follows pos")
	check_eq(player.stats.hp, Player.Stats.MAX_HP, "spawned player has full survival stats")
	check_eq(player.yaw, 0.0, "player faces +Z at spawn")
	check_eq(player.vy, 0.0, "no vertical speed at spawn")
	check(player.grounded, "player starts grounded")
	parent.free()


func test_avatar_is_built_from_jointed_primitives() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	if player._anim_player != null:
		_check_rigged_avatar(player, "avatar")
		parent.free()
		return
	for joint_name in ["Torso", "Head", "ArmL", "ArmR", "LegL", "LegR"]:
		var joint := player.get_node_or_null(joint_name) as Node3D
		check(joint != null, "avatar is missing its %s joint" % joint_name)
		if joint == null:
			continue
		var meshes := 0
		for child in joint.get_children():
			if child is MeshInstance3D and child.mesh != null:
				meshes += 1
		check(meshes > 0, "%s joint has no mesh" % joint_name)
	parent.free()


func test_walk_moves_along_world_direction_and_turns_yaw() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	var start := player.pos
	var dt := 1.0 / 60.0
	var speed := player.update(dt, Vector3(1.0, 0.0, 0.0), false, false, [])
	check_almost(speed, Player.WALK_SPEED, 1e-5, "walk speed")
	check_almost(player.pos.x - start.x, Player.WALK_SPEED * dt, 1e-4, "moved along +x")
	check_almost(player.pos.z, start.z, 1e-4, "no sideways drift")
	check_almost(player.position.x, player.pos.x, 1e-6, "node follows the simulation")
	var expected_yaw := Player.lerp_angle(0.0, PI / 2.0, minf(dt * 12.0, 1.0))
	check_almost(player.yaw, expected_yaw, 1e-5, "yaw eases toward the move direction")
	check(player.yaw > 0.0 and player.yaw < PI / 2.0, "yaw does not snap in one frame")
	check_almost(player.rotation.y, player.yaw, 1e-5, "node yaw follows the simulation")
	# After enough frames the player faces the move direction.
	for i in range(120):
		player.update(dt, Vector3(1.0, 0.0, 0.0), false, false, [])
	check_almost(player.yaw, PI / 2.0, 1e-3, "yaw converges on the move direction")
	parent.free()


func test_idle_player_stays_put() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	var speed := player.update(1.0 / 60.0, Vector3.ZERO, false, false, [])
	check_eq(speed, 0.0, "no speed without input")
	check_eq(player.pos, Vector3(0.0, 0.0, 0.0), "idle player stays at spawn")
	parent.free()


func test_sprint_uses_sprint_speed_and_drains_stamina() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	var dt := 1.0 / 60.0
	var stamina := player.stats.stamina
	var speed := player.update(dt, Vector3(0.0, 0.0, 1.0), true, false, [])
	check_almost(speed, Player.SPRINT_SPEED, 1e-5, "sprint speed")
	check(player.stats.stamina < stamina, "sprinting drains stamina")
	# An exhausted player falls back to walking.
	player.stats.stamina = 0.0
	speed = player.update(dt, Vector3(0.0, 0.0, 1.0), true, false, [])
	check_almost(speed, Player.WALK_SPEED, 1e-5, "no sprint without stamina")
	parent.free()


func test_world_edge_clamps_position() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	player.pos = Vector3(1000.0, 0.0, -1000.0)
	player.update(1.0 / 60.0, Vector3.ZERO, false, false, [])
	var limit := World.WORLD_HALF - 2.0
	check_almost(player.pos.x, limit, 1e-4, "x clamps to the world edge")
	check_almost(player.pos.z, -limit, 1e-4, "z clamps to the world edge")
	check_almost(player.position.x, player.pos.x, 1e-6, "node follows the clamped position")
	parent.free()


func test_gravity_pulls_player_down_to_terrain() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	var dt := 1.0 / 60.0
	player.pos.y += 3.0
	player.update(dt, Vector3.ZERO, false, false, [])
	check_almost(player.vy, -Player.GRAVITY * dt, 1e-5, "gravity adds downward speed")
	check(not player.grounded, "player is airborne after being lifted")
	for i in range(120):
		player.update(dt, Vector3.ZERO, false, false, [])
	check(player.grounded, "player lands eventually")
	var ground := World.terrain_height(player.pos.x, player.pos.z)
	check_almost(player.pos.y, ground, 1e-4, "player rests on the terrain")
	check_eq(player.vy, 0.0, "vertical speed is cleared on landing")
	parent.free()


func test_jump_only_when_grounded() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	var dt := 1.0 / 60.0
	player.update(dt, Vector3.ZERO, false, true, [])
	check_almost(player.vy, Player.JUMP_SPEED, 1e-5, "jump sets upward speed")
	check(not player.grounded, "jump leaves the ground")
	player.update(dt, Vector3.ZERO, false, true, [])
	check(player.vy < Player.JUMP_SPEED, "cannot jump again in mid-air")
	check(player.pos.y > World.terrain_height(player.pos.x, player.pos.z), "player is above the ground mid-jump")
	parent.free()


func test_attack_cooldown() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	check(player.try_attack(), "first attack fires")
	check(not player.try_attack(), "attack is on cooldown")
	player.update(0.25, Vector3.ZERO, false, false, [])
	check(not player.try_attack(), "still cooling down after 0.25 s")
	player.update(0.25, Vector3.ZERO, false, false, [])
	check(player.try_attack(), "attack ready again after 0.5 s")
	parent.free()


func test_attack_swings_the_right_arm() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	check(player.try_attack(), "attack fires")
	player.update(0.05, Vector3.ZERO, false, false, [])
	if player._anim_player != null:
		check_eq(player._anim_state, "attack", "rigged avatar switches to the attack clip")
		check_eq(player._anim_player.current_animation, "attack", "attack clip is playing")
		player.update(0.25, Vector3.ZERO, false, false, [])
		check(player._anim_state != "attack", "rigged avatar leaves the attack clip")
		parent.free()
		return
	var arm_r := player.get_node("ArmR") as Node3D
	var arm_l := player.get_node("ArmL") as Node3D
	check(arm_r.rotation.x < -0.5, "right arm swings on attack, got %f" % arm_r.rotation.x)
	check_almost(arm_l.rotation.x, 0.0, 1e-6, "left arm is not part of the attack swing")
	player.update(0.25, Vector3.ZERO, false, false, [])
	check_almost(arm_r.rotation.x, 0.0, 1e-6, "the swing ends after 0.25 s")
	parent.free()


func test_limbs_swing_while_walking() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	var dt := 1.0 / 60.0
	player.update(dt, Vector3(0.0, 0.0, 1.0), false, false, [])
	if player._anim_player != null:
		check_eq(player._anim_state, "walk", "rigged avatar walks")
		check_eq(player._anim_player.current_animation, "walk", "walk clip is playing")
		player.update(dt, Vector3.ZERO, false, false, [])
		check_eq(player._anim_state, "idle", "rigged avatar idles when standing still")
		parent.free()
		return
	var leg_l := player.get_node("LegL") as Node3D
	var leg_r := player.get_node("LegR") as Node3D
	var arm_l := player.get_node("ArmL") as Node3D
	var arm_r := player.get_node("ArmR") as Node3D
	check(absf(leg_l.rotation.x) > 1e-4, "left leg swings while walking")
	check_almost(leg_l.rotation.x, -leg_r.rotation.x, 1e-6, "legs alternate")
	check_almost(arm_l.rotation.x, -leg_l.rotation.x * 0.8, 1e-6, "left arm counter-swings")
	check_almost(arm_r.rotation.x, -arm_l.rotation.x, 1e-6, "arms alternate")
	# Standing still relaxes the swing.
	player.update(dt, Vector3.ZERO, false, false, [])
	check_almost(leg_l.rotation.x, 0.0, 1e-6, "legs relax when idle")
	check_almost(arm_r.rotation.x, 0.0, 1e-6, "arms relax when idle")
	parent.free()


func test_walk_cycle_bends_knees_and_elbows() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	player.update(1.0 / 60.0, Vector3(0.0, 0.0, 1.0), false, false, [])
	if player._anim_player != null:
		var walk := player._anim_player.get_animation("walk")
		check(walk != null, "walk clip exists")
		if walk != null:
			check(walk.get_track_count() > 0, "walk clip animates the rig")
		check_eq(player._anim_player.current_animation, "walk", "walk clip is playing")
		parent.free()
		return
	var knee_r := (player.get_node("LegR") as Node3D).get_node_or_null("Knee") as Node3D
	var elbow_l := (player.get_node("ArmL") as Node3D).get_node_or_null("Elbow") as Node3D
	check(knee_r != null, "the right leg has a knee joint")
	check(elbow_l != null, "the left arm has an elbow joint")
	if knee_r != null:
		check(knee_r.rotation.x > 1e-4, "the trailing leg bends its knee, got %f" % knee_r.rotation.x)
	if elbow_l != null:
		check(elbow_l.rotation.x > 1e-4, "the swinging arm bends its elbow, got %f" % elbow_l.rotation.x)
	# Standing still relaxes the joints.
	player.update(1.0 / 60.0, Vector3.ZERO, false, false, [])
	if knee_r != null:
		check_almost(knee_r.rotation.x, 0.0, 1e-6, "the knee relaxes when idle")
	if elbow_l != null:
		check_almost(elbow_l.rotation.x, 0.0, 1e-6, "the elbow relaxes when idle")
	parent.free()


func test_idle_breathing_animates_the_torso() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	if player._anim_player != null:
		var idle := player._anim_player.get_animation("idle")
		check_eq(player._anim_player.current_animation, "idle", "idle clip is playing at spawn")
		check(idle != null and idle.length > 0.0, "idle clip has a duration")
		if idle != null:
			check(idle.get_track_count() > 0, "idle clip animates the rig")
		parent.free()
		return
	var torso := player.get_node("Torso") as Node3D
	var rest := torso.position.y
	for i in 10:
		player.update(0.1, Vector3.ZERO, false, false, [])
	check(absf(torso.position.y - rest) > 1e-4,
		"the torso breathes while idle: %f -> %f" % [rest, torso.position.y])
	check(absf(torso.scale.y - 1.0) > 1e-4, "the chest expands while breathing")
	parent.free()


func test_attack_signal_fires_the_swing() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	check(player.has_signal("attacked"), "Player exposes an attacked signal")
	var count := [0]
	if player.has_signal("attacked"):
		player.attacked.connect(func() -> void: count[0] += 1)
	check(player.try_attack(), "attack fires")
	check_eq(count[0], 1, "the attack emits the attacked signal")
	check(not player.try_attack(), "a second attack waits for the cooldown")
	check_eq(count[0], 1, "no signal while cooling down")
	parent.free()


func test_large_dt_never_leaves_the_player_under_terrain() -> void:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	player.pos = Vector3(3.0, 20.0, -4.0)
	var dirs := [Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, -1.0)]
	for i in range(40):
		var dir: Vector3 = dirs[i % dirs.size()]
		player.update(0.1, dir, i % 2 == 0, i % 3 == 0, [])
		var ground := World.terrain_height(player.pos.x, player.pos.z)
		check(player.pos.y >= ground - 1e-4, "player under the terrain at step %d: y=%f ground=%f" % [i, player.pos.y, ground])
	parent.free()
