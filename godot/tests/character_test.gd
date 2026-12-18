extends TestCase
## Character kit tests: the composed avatar has a real skeleton and skinned
## meshes, the merged library carries the gameplay clips, and playing "walk"
## actually poses a bone (not just the AnimationPlayer state).

const REQUIRED_CLIPS := ["idle", "walk", "run", "attack"]
const CharacterKitScript := preload("res://scripts/character_kit.gd")


func _find(node: Node, type) -> Node:
	if is_instance_of(node, type):
		return node
	for child in node.get_children():
		var hit := _find(child, type)
		if hit != null:
			return hit
	return null


func _meshes(node: Node, found: Array = []) -> Array:
	for child in node.get_children():
		if child is MeshInstance3D:
			found.append(child)
		_meshes(child, found)
	return found


func test_kit_has_a_skeleton_with_bones() -> void:
	var root := CharacterKitScript.build("islander")
	check(root != null, "the character kit builds a node")
	if root == null:
		return
	var skeleton := _find(root, Skeleton3D) as Skeleton3D
	check(skeleton != null, "the kit has a Skeleton3D")
	if skeleton != null:
		check(skeleton.get_bone_count() > 0, "the skeleton has bones")
	root.free()


func test_kit_has_a_mesh_with_geometry() -> void:
	var root := CharacterKitScript.build("islander")
	if root == null:
		return
	var meshes := _meshes(root)
	check(meshes.size() > 0, "the kit has at least one MeshInstance3D")
	var skinned := 0
	for mesh_instance in meshes:
		var mesh := mesh_instance as MeshInstance3D
		check(mesh.mesh != null, "every kit mesh has geometry")
		if mesh.mesh != null and mesh.skeleton != NodePath():
			skinned += 1
	check(skinned > 0, "at least one mesh is skinned to the skeleton")
	root.free()


func test_kit_has_the_gameplay_clips() -> void:
	var root := CharacterKitScript.build("islander")
	if root == null:
		return
	var ap := _find(root, AnimationPlayer) as AnimationPlayer
	check(ap != null, "the kit has an AnimationPlayer")
	if ap != null:
		for clip in REQUIRED_CLIPS:
			check(ap.has_animation(clip), "the library has the %s clip" % clip)
	root.free()


func test_walk_poses_the_skeleton() -> void:
	var root := CharacterKitScript.build("islander")
	if root == null:
		return
	var skeleton := _find(root, Skeleton3D) as Skeleton3D
	var ap := _find(root, AnimationPlayer) as AnimationPlayer
	check(skeleton != null and ap != null, "the kit is ready to animate")
	if skeleton == null or ap == null:
		root.free()
		return
	var before := []
	for bone in skeleton.get_bone_count():
		before.append(skeleton.get_bone_pose_position(bone))
	ap.play("walk")
	check_eq(ap.current_animation, "walk", "walk is the current clip")
	ap.advance(0.4)
	var moved := false
	for bone in skeleton.get_bone_count():
		if skeleton.get_bone_pose_position(bone).distance_to(before[bone]) > 1e-5:
			moved = true
			break
	check(moved, "playing walk changes a bone position, not only the clip state")
	root.free()
