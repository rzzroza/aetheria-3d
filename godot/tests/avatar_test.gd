extends TestCase
## Avatar polish tests (Task 33): the third-person fallback avatar must read as
## a character (face, hands, shoes) while keeping the joint contract player.gd
## animates and staying cheap enough for mobile.

## Spawns the real player avatar under a bare parent: [parent, player].
func _spawn_player() -> Array:
	var parent := Node3D.new()
	var player := Player.spawn(parent)
	return [parent, player]


## Every MeshInstance3D with a mesh below `node`, recursively.
func _meshes(node: Node) -> Array:
	var found := []
	for child in node.get_children():
		if child is MeshInstance3D and child.mesh != null:
			found.append(child)
		found.append_array(_meshes(child))
	return found


## First mesh child directly under `node`, or null.
func _first_mesh(node: Node) -> MeshInstance3D:
	for child in node.get_children():
		if child is MeshInstance3D and child.mesh != null:
			return child
	return null


## First descendant named `part_name` anywhere below `node`, or null.
func _find(node: Node, part_name: String) -> Node:
	for child in node.get_children():
		if str(child.name) == part_name:
			return child
		var nested := _find(child, part_name)
		if nested != null:
			return nested
	return null


## First descendant of `node` whose class matches `type_name`, or null.
func _find_type(node: Node, type_name: String) -> Node:
	for child in node.get_children():
		if child.is_class(type_name):
			return child
		var hit := _find_type(child, type_name)
		if hit != null:
			return hit
	return null


## The rigged avatar's skeleton, or null on the primitive fallback.
func _skeleton(node: Node) -> Skeleton3D:
	return _find_type(node, "Skeleton3D") as Skeleton3D


## Triangle count of every mesh below `node`.
func _triangles(node: Node) -> int:
	var total := 0
	for mesh in _meshes(node):
		total += mesh.mesh.get_faces().size() / 3
	return total


## Headless contract of the rigged avatar: skinned meshes, a skeleton with
## bones and the idle/walk/run clips the player drives.
func _check_rigged_avatar(player: Node, label: String) -> void:
	var skeleton := _skeleton(player)
	check(skeleton != null, "%s has a Skeleton3D" % label)
	if skeleton != null:
		check(skeleton.get_bone_count() > 0,
			"%s skeleton has bones (got %d)" % [label, skeleton.get_bone_count()])
	var anim := _find_type(player, "AnimationPlayer") as AnimationPlayer
	check(anim != null, "%s has an AnimationPlayer" % label)
	if anim != null:
		for clip in ["idle", "walk", "run"]:
			check(anim.has_animation(clip), "%s plays the %s clip" % [label, clip])
	var meshes := _meshes(player)
	check(meshes.size() > 0, "%s has meshes" % label)
	for mesh in meshes:
		check(mesh.mesh != null, "%s mesh instance without a mesh" % label)


func test_avatar_keeps_the_joint_contract() -> void:
	var pair := _spawn_player()
	var parent: Node3D = pair[0]
	var player: Player = pair[1]
	if _skeleton(player) != null:
		_check_rigged_avatar(player, "avatar")
		parent.free()
		return
	var torso := player.get_node_or_null("Torso") as Node3D
	var head := player.get_node_or_null("Head") as Node3D
	check(torso != null, "avatar keeps the Torso joint")
	check(head != null, "avatar keeps the Head joint")
	if torso != null and head != null:
		check(head.position.y > torso.position.y, "the head sits above the torso")
	for joint_name in ["ArmL", "ArmR", "LegL", "LegR"]:
		var joint := player.get_node_or_null(joint_name) as Node3D
		check(joint != null, "avatar keeps the %s joint" % joint_name)
		if joint != null:
			check(joint.get_child_count() > 0, "%s joint has a mesh" % joint_name)
	parent.free()


func test_head_has_a_readable_face() -> void:
	var pair := _spawn_player()
	var parent: Node3D = pair[0]
	var player: Player = pair[1]
	var skeleton := _skeleton(player)
	if skeleton != null:
		check(skeleton.find_bone("head") >= 0, "rigged avatar has a head bone")
		var eyes := _find(player, "face_eyes") as MeshInstance3D
		check(eyes != null, "rigged head has a face eyes mesh")
		if eyes != null and eyes.mesh != null:
			check(eyes.mesh.get_surface_count() > 0, "face eyes have surfaces")
			check(eyes.mesh.surface_get_material(0) != null, "face eyes have a material")
		check(_find(player, "face_mouth") != null, "rigged head has a mouth")
		var head_mesh := _find(player, "skin_head") as MeshInstance3D
		check(head_mesh != null and head_mesh.mesh != null, "rigged head has a skin mesh")
		parent.free()
		return
	var head := player.get_node_or_null("Head") as Node3D
	check(head != null, "head exists")
	if head == null:
		parent.free()
		return
	var eye_l := head.get_node_or_null("EyeL") as MeshInstance3D
	var eye_r := head.get_node_or_null("EyeR") as MeshInstance3D
	check(eye_l != null, "head has a left eye")
	check(eye_r != null, "head has a right eye")
	if eye_l != null and eye_r != null:
		check(eye_l.position.x * eye_r.position.x < 0.0, "the eyes sit on opposite sides")
		check(eye_l.position.z > 0.1, "eyes look forward (+Z)")
		check(eye_r.position.z > 0.1, "eyes look forward (+Z)")
	# The skin is shaded, not a flat fully-rough blob.
	var head_mesh := _first_mesh(head)
	check(head_mesh != null, "head has a mesh")
	if head_mesh != null:
		var material := head_mesh.mesh.material as StandardMaterial3D
		check(material != null, "head mesh has a standard material")
		if material != null:
			check(material.roughness < 1.0, "skin roughness is tuned")
	parent.free()


func test_limbs_have_hands_and_shoes() -> void:
	var pair := _spawn_player()
	var parent: Node3D = pair[0]
	var player: Player = pair[1]
	var skeleton := _skeleton(player)
	if skeleton != null:
		for hand in ["skin_handL", "skin_handR"]:
			var hand_mesh := _find(player, hand) as MeshInstance3D
			check(hand_mesh != null and hand_mesh.mesh != null, "rigged avatar has %s" % hand)
		for foot in ["skin_footL", "skin_footR"]:
			var foot_mesh := _find(player, foot) as MeshInstance3D
			check(foot_mesh != null and foot_mesh.mesh != null, "rigged avatar has %s" % foot)
		for bone in ["hand.l", "hand.r", "foot.l", "foot.r"]:
			check(skeleton.find_bone(bone) >= 0, "rigged skeleton has the %s bone" % bone)
		parent.free()
		return
	for arm_name in ["ArmL", "ArmR"]:
		var arm := player.get_node_or_null(arm_name) as Node3D
		check(arm != null, "%s exists" % arm_name)
		if arm != null:
			check(_find(arm, "Hand") is MeshInstance3D, "%s has a hand" % arm_name)
	for leg_name in ["LegL", "LegR"]:
		var leg := player.get_node_or_null(leg_name) as Node3D
		check(leg != null, "%s exists" % leg_name)
		if leg != null:
			check(_find(leg, "Shoe") is MeshInstance3D, "%s has a shoe" % leg_name)
	parent.free()


func test_avatar_stays_cheap() -> void:
	var pair := _spawn_player()
	var parent: Node3D = pair[0]
	var player: Player = pair[1]
	var parts := _meshes(player).size()
	check(parts >= 12, "avatar has enough parts to read as a character (got %d)" % parts)
	if _skeleton(player) != null:
		check(parts <= 40, "rigged avatar mesh count stays bounded (got %d)" % parts)
		var tris := _triangles(player)
		check(tris > 0 and tris <= 30000,
			"rigged avatar stays within the mobile triangle budget (got %d)" % tris)
	else:
		check(parts <= 24, "avatar stays cheap for mobile (got %d parts)" % parts)
	parent.free()
