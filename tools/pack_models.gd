extends SceneTree
## Packs the CC0 Poly Haven glTF models in the vault into engine-ready GLBs:
## centres each model on the origin, drops it onto the ground plane and scales
## it to a game-appropriate height, then writes res://assets/models/<name>.glb.
##
## Run from the godot/ folder:  godot --headless -s ../tools/pack_models.gd
## The vault (and this tool) are dev-only; the produced GLBs are committed.

const VAULT := "../.vault/models"

## Output name -> source glTF under the vault and target height in metres.
const MODELS := {
	"tree": {"src": "tree_small_02/tree_opt.glb", "height": 7.0},
	"rock": {"src": "boulder_01/boulder_01_1k.gltf", "height": 1.5},
	"campfire": {"src": "stone_fire_pit/stone_fire_pit_1k.gltf", "height": 0.9},
	"workbench": {"src": "wooden_table_02/wooden_table_02_1k.gltf", "height": 1.0},
}


func _initialize() -> void:
	var failed := 0
	for out_name in MODELS:
		var spec: Dictionary = MODELS[out_name]
		if not _pack(out_name, VAULT + "/" + str(spec["src"]), float(spec["height"])):
			failed += 1
	quit(1 if failed > 0 else 0)


## Loads one glTF, normalizes it and writes assets/models/<out_name>.glb.
func _pack(out_name: String, src: String, target_height: float) -> bool:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_file(src, state)
	if error != OK:
		push_error("pack_models: cannot read %s (error %d)" % [src, error])
		return false
	var scene := document.generate_scene(state)
	if scene == null:
		push_error("pack_models: no scene in %s" % src)
		return false
	var box := _bounds(scene)
	if box.size.y <= 0.0:
		push_error("pack_models: empty bounds in %s" % src)
		return false
	var factor := target_height / box.size.y
	scene.scale *= factor
	var centre := box.get_center()
	scene.position = Vector3(-centre.x * factor, -box.position.y * factor, -centre.z * factor)
	scene.name = out_name.capitalize()

	var out_document := GLTFDocument.new()
	var out_state := GLTFState.new()
	error = out_document.append_from_scene(scene, out_state)
	if error != OK:
		push_error("pack_models: cannot export %s (error %d)" % [out_name, error])
		return false
	var out_path := "res://assets/models/" + out_name + ".glb"
	error = out_document.write_to_filesystem(out_state, out_path)
	if error != OK:
		push_error("pack_models: cannot write %s (error %d)" % [out_path, error])
		return false
	print("pack_models: %s -> %s (height %.1f m)" % [src, out_path, target_height])
	return true


## Bounds of every mesh under `node` in the root's local space. The scene is
## not inside the tree, so the transform chain is walked manually.
func _bounds(node: Node) -> AABB:
	var box := AABB()
	var first := true
	for mesh_instance in node.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh_instance as MeshInstance3D
		if mi.mesh == null:
			continue
		var xform := Transform3D.IDENTITY
		var walk: Node = mi
		while walk != null and walk != node:
			if walk is Node3D:
				xform = (walk as Node3D).transform * xform
			walk = walk.get_parent()
		var mesh_box: AABB = xform * mi.get_aabb()
		box = mesh_box if first else box.merge(mesh_box)
		first = false
	return box
