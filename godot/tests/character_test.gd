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


# ---------------------------------------------------------------------------
# Enemy kits: one preset, palette, tool and silhouette per kind
# ---------------------------------------------------------------------------

func test_enemy_kinds_get_unique_presets_and_tools() -> void:
	check_eq(Models.ENEMY_PRESETS.size(), 5, "one preset per enemy kind")
	check_eq(Models.ENEMY_TOOLS.size(), 5, "one tool per enemy kind")
	var presets := {}
	for preset in Models.ENEMY_PRESETS:
		check(not presets.has(preset), "preset %s is unique per kind" % preset)
		presets[preset] = true
	var tools := {}
	for tool in Models.ENEMY_TOOLS:
		check(not tools.has(tool), "tool %s is unique per kind" % tool)
		tools[tool] = true


func test_enemy_kind_palettes_are_distinct() -> void:
	var shades := {}
	for kind in 5:
		var colors: Dictionary = Models.ENEMY_KIND_COLORS.get(kind, {})
		check(colors.has("shirt"), "kind %d has a shirt color" % kind)
		var shirt: String = str(colors.get("shirt", ""))
		check(not shades.has(shirt), "kind %d shirt color %s is unique" % [kind, shirt])
		shades[shirt] = kind


func test_rigged_enemy_kits_have_bones_attack_tool_and_differ() -> void:
	if not CharacterKitScript.available():
		return
	var signatures := {}
	for kind in 5:
		var root := Models.enemy(kind, null, Color.WHITE, true)
		check(root != null, "kind %d builds a rigged kit" % kind)
		if root == null:
			continue
		var skeleton := _find(root, Skeleton3D) as Skeleton3D
		check(skeleton != null, "kind %d kit has a skeleton" % kind)
		if skeleton != null:
			check(skeleton.get_bone_count() > 0, "kind %d skeleton has bones" % kind)
			var slot := skeleton.get_node_or_null("ToolSlot") as BoneAttachment3D
			check(slot != null, "kind %d kit sockets a tool" % kind)
			if slot != null:
				check_eq(slot.bone_name, CharacterKitScript.HAND_SLOT,
					"kind %d tool rides the right hand slot" % kind)
				check(slot.get_child_count() > 0, "kind %d tool node is attached" % kind)
		var ap := _find(root, AnimationPlayer) as AnimationPlayer
		check(ap != null and ap.has_animation("attack"),
			"kind %d kit has the combat attack clip" % kind)
		var names: Array = []
		for mesh_instance in _meshes(root):
			names.append(str(mesh_instance.name))
		names.sort()
		var signature := "|".join(names)
		check(not signatures.has(signature),
			"kind %d kit differs from kind %d" % [kind, signatures.get(signature, -1)])
		signatures[signature] = kind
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
