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


func test_avatar_keeps_the_joint_contract() -> void:
	var pair := _spawn_player()
	var parent: Node3D = pair[0]
	var player: Player = pair[1]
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
	check(parts <= 24, "avatar stays cheap for mobile (got %d parts)" % parts)
	parent.free()
