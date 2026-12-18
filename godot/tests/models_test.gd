extends TestCase
## Model factory tests (Task 31): every accessor returns a usable Node3D, a
## missing GLB falls back to the procedural primitive prop, the loader handles
## a nonexistent path gracefully, and the API shape is the same on both paths.

## Primitive fallbacks of every prop accessor, with their mesh part counts.
const PROP_PARTS := {
	"tree": 3,
	"rock": 2,
	"bush": 4,
	"campfire": 11,
	"workbench": 5,
	"bedroll": 2,
}


func _prop(name: String) -> Node3D:
	match name:
		"tree":
			return Models.tree(GameRng.new_seeded(1))
		"rock":
			return Models.rock(GameRng.new_seeded(1))
		"bush":
			return Models.bush(GameRng.new_seeded(1))
		"campfire":
			return Models.campfire()
		"workbench":
			return Models.workbench()
		_:
			return Models.bedroll()


func _mesh_count(node: Node3D) -> int:
	var count := 0
	for child in node.get_children():
		if child is MeshInstance3D:
			count += 1
	return count


func test_every_accessor_returns_node3d() -> void:
	for name in PROP_PARTS:
		var node := _prop(name)
		check(node != null, name + "() returned null")
		if node != null:
			check(node is Node3D, name + "() is not a Node3D")
			node.free()
	for kind in 3:
		var enemy := Models.enemy(kind)
		check(enemy != null, "enemy(%d) returned null" % kind)
		if enemy != null:
			check(enemy is Node3D, "enemy(%d) is not a Node3D" % kind)
			enemy.free()


func test_missing_glb_falls_back_to_primitives() -> void:
	check_eq(Models.load_model("no_such_model_anywhere"), null,
		"a missing GLB must load as null")
	for name in PROP_PARTS:
		if ResourceLoader.exists(Models.DIR + name + ".glb"):
			continue
		var node := _prop(name)
		check_eq(_mesh_count(node), PROP_PARTS[name], name + " fallback part count")
		node.free()


func test_loader_rejects_bad_names_gracefully() -> void:
	for bad in ["", "../project", "a/b", "..", "/etc/passwd"]:
		check_eq(Models.load_model(bad), null, "load_model(%s) must be null" % bad)


func test_model_or_returns_fallback_for_missing_glb() -> void:
	var node := Models.model_or("no_such_model_anywhere", func() -> Node3D: return Node3D.new())
	check(node != null, "model_or fell through to the fallback")
	if node != null:
		check_eq(node.get_child_count(), 0, "fallback node is returned as-is")
		node.free()


func test_player_fallback_has_animatable_joints() -> void:
	var parent := Node3D.new()
	# Force the primitive fallback so this test keeps pinning its layout even
	# when the character kit is imported.
	var joints := Models.player(parent, true)
	for key in ["leg_l", "leg_r", "arm_l", "arm_r"]:
		var joint := joints.get(key) as Node3D
		check(joint != null, "player joint %s missing" % key)
		if joint != null:
			check_eq(joint.get_parent(), parent, "player joint %s is a direct child" % key)
			check(joint.get_child_count() > 0, "player joint %s has a mesh" % key)
	parent.free()
	# The kit path, when available, must expose the same headless drive.
	var kit_parent := Node3D.new()
	var kit_joints := Models.player(kit_parent)
	if kit_joints.has("skeleton"):
		var skeleton := kit_joints.get("skeleton") as Skeleton3D
		var anim := kit_joints.get("animation_player") as AnimationPlayer
		check(skeleton != null and skeleton.get_bone_count() > 0, "kit skeleton has bones")
		check(anim != null, "kit avatar has an AnimationPlayer")
		if anim != null:
			for clip in ["idle", "walk", "run"]:
				check(anim.has_animation(clip), "kit avatar plays the %s clip" % clip)
	kit_parent.free()


func test_enemy_fallback_keeps_the_body_contract() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color8(52, 30, 70)
	for kind in 3:
		var node := Models.enemy(kind, mat, Color8(235, 70, 210))
		var body := node.get_node_or_null("Body") as MeshInstance3D
		check(body != null, "enemy %d has no Body" % kind)
		if body != null:
			check_eq((body.mesh as PrimitiveMesh).material, mat, "enemy %d body material" % kind)
		check(node.get_node_or_null("EyeL") != null, "enemy %d has no EyeL" % kind)
		check(node.get_node_or_null("EyeR") != null, "enemy %d has no EyeR" % kind)
		node.free()
