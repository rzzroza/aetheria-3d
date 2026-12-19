class_name CharacterKit
extends RefCounted
## Composes a humanoid character from the KayKit Rig_Medium kit:
## the Body.glb base skeleton, clothing/hair meshes reparented onto it and
## one merged AnimationLibrary (idle/walk/run/attack/jump/hurt).
##
## Every part GLB carries an identical copy of the 23-bone skeleton, so a
## mesh is moved onto the base Skeleton3D and its `skeleton` path reset to
## "..". The AnimationPlayer is a sibling of Rig_Medium, exactly like the
## animation GLBs, so the `Rig_Medium/Skeleton3D:<bone>` track paths resolve.
## Loaded resources are cached: the kit is instantiated for many actors.

const KIT_ROOT := "res://assets/models/character_kit/"
const BODY_PATH := KIT_ROOT + "ours/body/Body.glb"
const PARTS_DIR := KIT_ROOT + "ours/parts/"
const TOOLS_DIR := KIT_ROOT + "ours/tools/"
const ANIM_DIR := KIT_ROOT + "animations/"
## Hand bone a tool attaches to (the skeleton ships handslot.l/r).
const HAND_SLOT := "handslot.r"
const MANIFEST_PATH := KIT_ROOT + "ours/manifest.json"
const PRESETS_PATH := KIT_ROOT + "ours/presets.json"
const ANIM_FILES := [
	"Rig_Medium_General", "Rig_Medium_MovementBasic", "Rig_Medium_MovementAdvanced",
	"Rig_Medium_CombatMelee", "Rig_Medium_CombatRanged", "Rig_Medium_Simulation",
	"Rig_Medium_Special", "Rig_Medium_Tools", "Rig_Medium_Ours",
]
## Canonical clip name -> source clip in the animation libraries.
const CLIPS := {
	"idle": "Idle_A",
	"walk": "Walking_A",
	"run": "Running_A",
	"attack": "Melee_1H_Attack_Chop",
	"jump": "Jump_Start",
	"hurt": "Hit_A",
}
## Clips that must loop: the GLB importer leaves loop_mode at LOOP_NONE.
const LOOPING := ["idle", "walk", "run"]
## Preset material name -> appearance color key (eyes/mouth keep their own).
const MATERIAL_COLORS := {
	"skin": "skin", "hair": "hair", "shirt": "shirt", "trousers": "trousers",
	"boots": "boots", "belt": "belt", "linen": "linen", "hat": "hat",
	"hatband": "belt", "pack": "belt",
}

static var _presets: Dictionary
static var _parts: Dictionary
static var _library: AnimationLibrary


## True when the kit is imported and can be used.
static func available() -> bool:
	return ResourceLoader.exists(BODY_PATH)


## Builds a composed character from the named preset (first preset when
## unknown). `colors` overrides individual appearance colors and `tool` names
## a GLB in ours/tools/ to socket into the right hand ("" leaves it empty).
## The returned root is named after the body and already has its idle
## animation playing.
static func build(preset_id := "", colors := {}, tool := "") -> Node3D:
	var appearance := _appearance(preset_id)
	if not colors.is_empty():
		var merged: Dictionary = (appearance.get("colors", {}) as Dictionary).duplicate()
		merged.merge(colors, true)
		appearance["colors"] = merged
	var scene := load(BODY_PATH) as PackedScene
	if scene == null:
		return Node3D.new()
	var root := scene.instantiate() as Node3D
	if root == null:
		return Node3D.new()
	var skeleton := _find(root, Skeleton3D) as Skeleton3D
	if skeleton == null:
		return root
	var selected: Dictionary = appearance.get("parts", {})
	var hidden := {}
	var color_map: Dictionary = appearance.get("colors", {})
	for slot in selected:
		var part_id: String = selected[slot]
		var part: Dictionary = _parts.get(part_id, {})
		for mesh_name in part.get("hides", []):
			hidden[mesh_name] = true
	_color_body(skeleton, color_map)
	if not hidden.is_empty():
		for child in skeleton.get_children():
			if child is MeshInstance3D and hidden.has(str(child.name)):
				child.free()
	for slot in selected:
		_dress(skeleton, selected[slot], color_map)
	if tool != "":
		_equip_tool(skeleton, tool)
	_attach_animations(root)
	return root


## The merged animation library, built once.
static func animation_library() -> AnimationLibrary:
	if _library != null:
		return _library
	var sources := {}
	for file: String in ANIM_FILES:
		var path: String = ANIM_DIR + file + ".glb"
		if not ResourceLoader.exists(path):
			continue
		var scene := load(path) as PackedScene
		var inst := scene.instantiate()
		var ap := _find(inst, AnimationPlayer) as AnimationPlayer
		if ap != null:
			for clip in ap.get_animation_list():
				if not sources.has(clip):
					sources[clip] = ap.get_animation(clip)
		inst.free()
	var lib := AnimationLibrary.new()
	for role in CLIPS:
		var source: String = CLIPS[role]
		if not sources.has(source):
			continue
		var anim := (sources[source] as Animation).duplicate() as Animation
		anim.loop_mode = Animation.LOOP_LINEAR if role in LOOPING else Animation.LOOP_NONE
		lib.add_animation(role, anim)
	_library = lib
	return lib


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

## Preset appearance {parts, colors} for `preset_id`, the first preset when
## unknown, or an empty appearance when the presets file is missing.
static func _appearance(preset_id: String) -> Dictionary:
	if _presets.is_empty() and ResourceLoader.exists(PRESETS_PATH):
		var data = JSON.parse_string(FileAccess.get_file_as_string(PRESETS_PATH))
		if data is Dictionary:
			for preset in data.get("presets", []):
				_presets[str(preset.get("id", ""))] = preset.get("appearance", {})
	if _presets.is_empty():
		return {}
	if preset_id != "" and _presets.has(preset_id):
		return (_presets[preset_id] as Dictionary).duplicate(true)
	return (_presets.values()[0] as Dictionary).duplicate(true)


## Manifest parts indexed by id: {slot, hides, materials}.
static func _load_parts() -> void:
	if not _parts.is_empty() or not ResourceLoader.exists(MANIFEST_PATH):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	if data is Dictionary:
		for part in data.get("parts", []):
			_parts[str(part.get("id", ""))] = part


static func _part(id: String) -> Dictionary:
	if _parts.is_empty():
		_load_parts()
	return _parts.get(id, {})


## Applies the preset colors to the base body's own meshes.
static func _color_body(skeleton: Skeleton3D, colors: Dictionary) -> void:
	for child in skeleton.get_children():
		if child is MeshInstance3D:
			_paint(child, colors)


## Reparents one clothing/hair part's meshes onto the base skeleton.
static func _dress(skeleton: Skeleton3D, part_id: String, colors: Dictionary) -> void:
	var path := PARTS_DIR + part_id + ".glb"
	if not ResourceLoader.exists(path):
		return
	var part := (load(path) as PackedScene).instantiate()
	var part_skeleton := _find(part, Skeleton3D) as Skeleton3D
	if part_skeleton != null:
		for child in part_skeleton.get_children():
			if child is MeshInstance3D:
				child.owner = null
				child.reparent(skeleton, false)
				child.name = "%s_%s" % [part_id, child.name]
				(child as MeshInstance3D).skeleton = NodePath("..")
				_paint(child, colors)
	part.free()


## Sockets a tool GLB onto the right hand slot bone. The tool GLB origin sits
## at the grip, so it rides the bone transform as-is; fine rotation tweaks are
## an editor-pass job (headless runs cannot see the result).
static func _equip_tool(skeleton: Skeleton3D, tool_id: String) -> void:
	var path := TOOLS_DIR + tool_id + ".glb"
	if not ResourceLoader.exists(path) or skeleton.find_bone(HAND_SLOT) < 0:
		return
	var attachment := BoneAttachment3D.new()
	attachment.name = "ToolSlot"
	attachment.bone_name = HAND_SLOT
	skeleton.add_child(attachment)
	var tool := (load(path) as PackedScene).instantiate()
	tool.name = "Tool_" + tool_id
	attachment.add_child(tool)


## Overrides the mesh material color when its material name maps to a color.
static func _paint(mesh: MeshInstance3D, colors: Dictionary) -> void:
	if mesh.mesh == null or mesh.mesh.get_surface_count() == 0:
		return
	var base := mesh.mesh.surface_get_material(0)
	if base == null:
		return
	var key: String = MATERIAL_COLORS.get(base.resource_name, "")
	if key == "" or not colors.has(key):
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(colors[key])
	mat.roughness = 0.8
	mesh.material_override = mat


static func _attach_animations(root: Node3D) -> void:
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	root.add_child(ap)
	ap.add_animation_library(&"", animation_library())
	if ap.has_animation("idle"):
		ap.play("idle")


## First node of `type` below `node`, depth-first, or null.
static func _find(node: Node, type) -> Node:
	if is_instance_of(node, type):
		return node
	for child in node.get_children():
		var hit := _find(child, type)
		if hit != null:
			return hit
	return null
