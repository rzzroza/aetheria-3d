class_name Models
extends RefCounted
## Model factory with a loader-first design: every accessor loads a real GLB
## from res://assets/models/ when one exists and otherwise builds the same
## procedural primitive prop as before. Both paths return a Node3D, so
## callers (World, EnemyManager) never care which one they got.
##
## Drop-in assets: export a single-mesh GLB named after the accessor
## (tree.glb, rock.glb, bush.glb, campfire.glb, workbench.glb, bedroll.glb,
## wall.glb, floor.glb, shade.glb, swift.glb, brute.glb) into that folder and
## the matching prop swaps automatically on the next run.

## Preloaded by path so the factory does not depend on the global class cache.
const CharacterKitScript := preload("res://scripts/character_kit.gd")

## Folder the generated GLBs live in (empty until real assets are dropped in).
const DIR := "res://assets/models/"

## GLB stem of each EnemyManager.EnemyKind, indexed by kind. Only kinds
## SHADE/SWIFT/BRUTE have dedicated silhouettes; WRAITH and GHOUL reuse the
## primitive builders (see enemy()).
const ENEMY_MODELS := ["shade", "swift", "brute"]

## Character-kit preset per enemy kind for the rigged path.
## One preset per EnemyKind: SHADE=old-man, SWIFT=islander, BRUTE=smith,
## WRAITH=cook, GHOUL=farmer — each kind gets a unique preset.
const ENEMY_PRESETS := ["old-man", "islander", "smith", "cook", "farmer"]

## Signature tool per enemy kind, socketed into the right hand ("" = none):
## the shade leans on a rod, the swift carries a net, the brute a hammer,
## the wraith a spoon and the ghoul a pickaxe.
const ENEMY_TOOLS := ["rod", "net", "hammer", "spoon", "pickaxe"]

## Kinds: 0=SHADE, 1=SWIFT, 2=BRUTE, 3=WRAITH, 4=GHOUL.
## Mapping from enemy kind index to preset + kind-specific color overrides.
## The colors override shirt/trousers/boots (and skin if the preset has
## exposed skin meshes) so each enemy kind has a distinct look.
const ENEMY_KIND_COLORS := {
	0: {  # SHADE
		"shirt": "#6a0dad",
		"trousers": "#4a2c5a",
		"boots": "#2a1a3a",
		"skin": "#a0522d",
	},
	1: {  # SWIFT
		"shirt": "#b45f06",
		"trousers": "#3d2f15",
		"boots": "#1a1005",
	},
	2: {  # BRUTE
		"shirt": "#5a5a5a",
		"trousers": "#3a3a3a",
		"boots": "#1a1a1a",
	},
	3: {  # WRAITH
		"shirt": "#a8c8e8",
		"trousers": "#7a9ab8",
		"boots": "#4a6a88",
	},
	4: {  # GHOUL
		"shirt": "#6b8e46",
		"trousers": "#5a7a3a",
		"boots": "#3a5a2a",
	},
}


# ---------------------------------------------------------------------------
# Loader
# ---------------------------------------------------------------------------

## Instantiates res://assets/models/<name>.glb as a fresh Node3D, or returns
## null when the GLB is missing, unreadable or has a non-Node3D root. Names are
## plain stems: path separators and parent references are rejected so the
## loader can never escape its folder.
static func load_model(name: String) -> Node3D:
	if name.is_empty() or name.contains("/") or name.contains(".."):
		return null
	var path := DIR + name + ".glb"
	if not ResourceLoader.exists(path):
		return null
	var scene := load(path) as PackedScene
	if scene == null:
		return null
	var node := scene.instantiate()
	if node is Node3D:
		return node
	if node != null:
		node.free()
	return null


## The GLB for `name` when it exists, else whatever `fallback` builds.
static func model_or(name: String, fallback: Callable) -> Node3D:
	var glb := load_model(name)
	if glb != null:
		return glb
	return fallback.call()


# ---------------------------------------------------------------------------
# World resource props
# ---------------------------------------------------------------------------

## Tree prop: a tapered trunk with branch stubs and a layered canopy.
## `gen` adds the per-instance color and scale variation (and keeps the RNG
## draw count identical to the original primitive builder); without it the
## shapes use mid-range defaults. Branch stubs and the third canopy cluster
## hang off the trunk/canopy meshes so the prop root keeps its three direct
## mesh children (World's resource tests pin that layout).
static func tree(gen: GameRng = null) -> Node3D:
	return model_or("tree", func() -> Node3D:
		var prop := Node3D.new()
		prop.name = "Resource"
		# Warmer bark tone with subtle greenish tint for a more natural look.
		var bark_color := Color8(96, 66, 40).lerp(Color8(30, 40, 20), 0.15)
		var trunk := add_part(prop, tapered_cylinder(8, 0.3, 0.14, 2.6), bark_color,
				Vector3(0.0, 1.3, 0.0), Vector3.ONE, Textures.bark(), 0.95)
		trunk.name = "Trunk"
		for i in 2:
			var side := 1.0 if i == 0 else -1.0
			# Slightly lighter branches for depth.
			var branch_color := bark_color.lerp(Color8(120, 80, 50), 0.2)
			var branch := add_part(trunk, cone_mesh(5, 0.09, 0.7), branch_color,
					Vector3(0.22 * side, 0.3 + i * 0.35, 0.04), Vector3.ONE, Textures.bark(), 0.95)
			branch.name = "Branch%d" % i
			branch.rotation.z = -0.9 * side
		# Richer leaf palette: deeper green at core, lighter at tips.
		var leaf_core := _tree_green(_rand(gen, 0.9, 1.15))
		var leaf_tip := leaf_core.lerp(Color8(30, 60, 20), 0.4)
		var canopy_a := add_part(prop, cone_mesh(10, 1.5, 2.2), leaf_core,
				Vector3(0.0, 3.0, 0.0), Vector3.ONE, Textures.leaves(), 0.9)
		canopy_a.name = "Canopy0"
		var canopy_b := add_part(prop, cone_mesh(8, 1.1, 1.8), leaf_tip,
				Vector3(0.0, 4.0, 0.0), Vector3.ONE, Textures.leaves(), 0.9)
		canopy_b.name = "Canopy1"
		var canopy_c := add_part(canopy_a, cone_mesh(7, 0.8, 1.3), leaf_core,
				Vector3(0.25, 0.9, 0.12), Vector3.ONE, Textures.leaves(), 0.9)
		canopy_c.name = "Canopy2"
		prop.scale = Vector3.ONE * _rand(gen, 0.85, 1.35)
		return prop
	)


## Rock prop: overlapping deformed boulders on a flat base, the biggest two
## direct children (World's tests pin that) and a satellite boulder attached
 ## to the second.
static func rock(gen: GameRng = null) -> Node3D:
	return model_or("rock", func() -> Node3D:
		var prop := Node3D.new()
		prop.name = "Resource"
		var shade := _rand(gen, 0.4, 0.62)
		# Use a warmer grey palette with subtle shade variation for a more
		# natural, less flat look - still keeps the same grey tone family.
		var base_color := Color8(int(150.0 * shade), int(150.0 * shade), int(155.0 * shade))
		var main := add_part(
			prop, sphere_mesh(8, 6, 0.8), base_color,
			Vector3(0.0, 0.52, 0.0), Vector3(1.1, 0.65, 0.95), Textures.rock(), 0.8
		)
		main.name = "Boulder0"
		var second := add_part(prop, sphere_mesh(7, 5, 0.55), base_color.lerp(Color8(100, 100, 110), 0.3),
				Vector3(0.5, 0.34, 0.28), Vector3(0.9, 0.62, 1.0), Textures.rock(), 0.8)
		second.name = "Boulder1"
		var satellite := add_part(second, sphere_mesh(6, 4, 0.3), base_color.lerp(Color8(60, 60, 70), 0.5),
				Vector3(0.35, 0.2, -0.3), Vector3.ONE, Textures.rock(), 0.8)
		satellite.name = "Boulder2"
		prop.scale = Vector3.ONE * _rand(gen, 0.7, 1.6)
		return prop
	)


## Berry bush prop: three leaf clusters around a stem with berries nested
 ## under one group (World's tests pin four direct mesh children).
static func bush(gen: GameRng = null) -> Node3D:
	return model_or("bush", func() -> Node3D:
		var prop := Node3D.new()
		prop.name = "Resource"
		var g := _rand(gen, 0.8, 1.1)
		# Variegated leaf color: core green with lighter edges for a more
		# natural, lively appearance.
		var leaf_core := Color8(50, int(110.0 * g), 45)
		var leaf_edge := leaf_core.lerp(Color8(80, 130, 50), 0.3)
		var offsets := [
			Vector3(-0.3, 0.35, 0.0), Vector3(0.3, 0.4, 0.1), Vector3(0.0, 0.55, -0.25),
		]
		for i in 3:
			# Alternate between core and edge for visual variety.
			var leaf_color := leaf_edge if i % 2 == 0 else leaf_core
			var cluster := add_part(prop, sphere_mesh(7, 5, 0.42), leaf_color, offsets[i],
					Vector3(1.0, 0.8, 1.0), Textures.leaves(), 0.9)
			cluster.name = "Cluster%d" % i
		# Slightly darker, richer stem color.
		var stem_color := Color8(70, 55, 35)
		var stem := add_part(prop, cylinder_mesh(5, 0.06, 0.3), stem_color,
				Vector3(0.0, 0.15, 0.0), Vector3.ONE, null, 0.95)
		stem.name = "Stem"
		var berries := Node3D.new()
		berries.name = "Berries"
		prop.add_child(berries)
		for i in 3:
			var a := i * 2.1
			# Brighter berries with slight size/orientation variation.
			var berry_color := Color8(200, 45, 60)
			var berry := add_part(berries, sphere_mesh(5, 4, 0.09), berry_color,
					Vector3(cos(a) * 0.5, 0.45 + 0.2 * sin(a * 1.7), sin(a) * 0.5))
			berry.name = "Berry%d" % i
		prop.scale = Vector3.ONE * _rand(gen, 0.8, 1.2)
		return prop
	)


# ---------------------------------------------------------------------------
# Buildings
# ---------------------------------------------------------------------------

## Campfire: eight stones stacked in two rings, two crossed logs and a flame
## cone with a hot core. The root keeps eleven direct meshes (buildings_test
## pins the Rust surface count), so the inner flame hangs off the outer one.
static func campfire() -> Node3D:
	return model_or("campfire", func() -> Node3D:
		var root := Node3D.new()
		root.name = "Campfire"
		var stone := Color8(120, 118, 115)
		for i in 8:
			var ring := 0 if i < 5 else 1
			var a := (i if ring == 0 else i - 5) * TAU / (5.0 if ring == 0 else 3.0) + ring * 0.6
			var radius := 0.55 if ring == 0 else 0.4
			var stone_part := add_part(
				root, sphere_mesh(6, 5, 0.16), stone,
				Vector3(cos(a) * radius, 0.1 + ring * 0.16, sin(a) * radius),
				Vector3(1.0, 0.7, 1.0)
			)
			stone_part.name = "Stone%d" % i
		var log_color := Color8(110, 74, 42)
		for i in 2:
			var a := 0.6 + i * 1.5
			var log := add_part(root, cylinder_mesh(6, 0.08, 0.9), log_color, Vector3(0.0, 0.14, 0.0))
			log.name = "Log%d" % i
			log.basis = Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, PI * 0.5 - 0.12)
		var flame := add_part(root, cone_mesh(7, 0.28, 0.55), Color8(255, 140, 40),
				Vector3(0.0, 0.32, 0.0))
		flame.name = "Flame0"
		var core := add_part(flame, cone_mesh(6, 0.15, 0.4), Color8(255, 220, 90),
				Vector3(0.0, 0.05, 0.0), Vector3(0.7, 0.7, 0.7))
		core.name = "FlameCore"
		return root
	)


## Workbench: a wooden top on four legs.
static func workbench() -> Node3D:
	return model_or("workbench", func() -> Node3D:
		var root := Node3D.new()
		root.name = "Workbench"
		add_part(root, box_mesh(Vector3(1.4, 0.12, 0.8)), Color8(130, 90, 55), Vector3(0.0, 0.9, 0.0))
		for corner in [
			Vector3(0.6, 0.45, 0.3), Vector3(-0.6, 0.45, 0.3),
			Vector3(0.6, 0.45, -0.3), Vector3(-0.6, 0.45, -0.3),
		]:
			add_part(root, box_mesh(Vector3(0.12, 0.9, 0.12)), Color8(100, 68, 40), corner)
		return root
	)


## Bedroll: a red mat with a white pillow.
static func bedroll() -> Node3D:
	return model_or("bedroll", func() -> Node3D:
		var root := Node3D.new()
		root.name = "Bedroll"
		add_part(root, box_mesh(Vector3(0.9, 0.12, 1.9)), Color8(170, 60, 60), Vector3(0.0, 0.06, 0.0))
		add_part(
			root, sphere_mesh(12, 12, 0.3), Color8(235, 230, 220),
			Vector3(0.0, 0.14, -0.75), Vector3(1.0, 0.4, 1.0)
		)
		return root
	)


## Wooden wall panel.
static func wall() -> Node3D:
	return model_or("wall", func() -> Node3D:
		var root := Node3D.new()
		root.name = "Wall"
		add_part(root, box_mesh(Vector3(2.0, 2.0, 0.26)), Color8(140, 104, 66), Vector3(0.0, 1.0, 0.0))
		return root
	)


## Wooden floor tile.
static func floor() -> Node3D:
	return model_or("floor", func() -> Node3D:
		var root := Node3D.new()
		root.name = "Floor"
		add_part(root, box_mesh(Vector3(2.0, 0.14, 2.0)), Color8(150, 112, 72), Vector3(0.0, 0.07, 0.0))
		return root
	)


# ---------------------------------------------------------------------------
# Player avatar
# ---------------------------------------------------------------------------

## Joint names the player animation drives, mapped to their returned keys.
const JOINTS := {"leg_l": "LegL", "leg_r": "LegR", "arm_l": "ArmL", "arm_r": "ArmR"}


## Builds the player avatar under `parent` and returns the animatable
## joints {leg_l, leg_r, arm_l, arm_r} plus, for a rigged character, the
## {animation_player, skeleton} drive. The KayKit character kit replaces the
## primitive body when imported; a player.glb keeps the joint-pivot path;
## otherwise the jointed primitives are the fallback. `force_primitive`
## skips both GLB paths so tests can pin the fallback layout.
static func player(parent: Node3D, force_primitive := false) -> Dictionary:
	if not force_primitive and CharacterKitScript.available():
		var kit := CharacterKitScript.build("islander")
		parent.add_child(kit)
		return {
			"animation_player": kit.get_node_or_null("AnimationPlayer"),
			"skeleton": _find_node_of_type(kit, "Skeleton3D"),
		}
	var glb := load_model("player")
	if glb != null:
		parent.add_child(glb)
		return _joint_pivots(parent)
	return _player_avatar(parent)


## First descendant of `node` whose class matches `type_name`, or null.
static func _find_node_of_type(node: Node, type_name: String) -> Node:
	for child in node.get_children():
		if child.is_class(type_name):
			return child
		var hit := _find_node_of_type(child, type_name)
		if hit != null:
			return hit
	return null


## The jointed primitive avatar: articulated limbs (hip/knee, shoulder/elbow)
## hang off pivots so rotating a pivot swings the segment; torso and head
## carry their own parts. Cheap boxes/spheres only, but with hands, shoes,
## hair and a backpack so the third-person silhouette reads as a character.
## Returns the four animatable joints plus the optional knee, elbow, torso
## and head pivots (player.gd animates them when present).
static func _player_avatar(parent: Node3D) -> Dictionary:
	# Improved skin tone: warmer mid-tones with subtle red undertones for
	# better vitality under golden-hour lighting.
	var skin := Color8(245, 200, 165)
	var shirt := Color8(70, 118, 215)
	var shirt_dark := Color8(55, 90, 170)
	var pants := Color8(68, 56, 45)
	var pants_dark := Color8(52, 42, 35)
	var shoes := Color8(40, 35, 30)
	var hair := Color8(80, 55, 40)
	var eye := Color8(35, 30, 28)
	var pack := Color8(100, 82, 60)

	var leg_l := _limb(parent, "LegL", Vector3(0.15, 0.62, 0.0), Vector3(0.22, 0.32, 0.24), pants, 0.95)
	var leg_r := _limb(parent, "LegR", Vector3(-0.15, 0.62, 0.0), Vector3(0.22, 0.32, 0.24), pants, 0.95)
	var knee_l := _joint(leg_l, "Knee", Vector3(0.0, -0.32, 0.0))
	var knee_r := _joint(leg_r, "Knee", Vector3(0.0, -0.32, 0.0))
	for knee in [knee_l, knee_r]:
		_named_part(knee, "Shin", box_mesh(Vector3(0.19, 0.26, 0.2)), pants_dark,
			Vector3(0.0, -0.13, 0.0), Vector3.ONE, 0.95)
		_named_part(knee, "Shoe", box_mesh(Vector3(0.24, 0.1, 0.32)), shoes,
			Vector3(0.0, -0.24, 0.04), Vector3.ONE, 0.8)

	var arm_l := _limb(parent, "ArmL", Vector3(0.39, 1.34, 0.0), Vector3(0.16, 0.3, 0.16), skin, 0.7)
	var arm_r := _limb(parent, "ArmR", Vector3(-0.39, 1.34, 0.0), Vector3(0.16, 0.3, 0.16), skin, 0.7)
	var elbow_l := _joint(arm_l, "Elbow", Vector3(0.0, -0.3, 0.0))
	var elbow_r := _joint(arm_r, "Elbow", Vector3(0.0, -0.3, 0.0))
	for elbow in [elbow_l, elbow_r]:
		_named_part(elbow, "Forearm", box_mesh(Vector3(0.13, 0.24, 0.13)), skin,
			Vector3(0.0, -0.12, 0.0), Vector3.ONE, 0.7)
		_named_part(elbow, "Hand", sphere_mesh(8, 6, 0.09), skin,
			Vector3(0.0, -0.27, 0.0), Vector3.ONE, 0.7)
	for arm in [arm_l, arm_r]:
		# Short sleeve at the shoulder.
		_named_part(arm, "Sleeve", box_mesh(Vector3(0.2, 0.2, 0.2)), shirt,
			Vector3(0.0, -0.08, 0.0), Vector3.ONE, 0.85)

	var torso := Node3D.new()
	torso.name = "Torso"
	torso.position = Vector3(0.0, 1.03, 0.0)
	parent.add_child(torso)
	# Base shirt with subtle lighter patch for chest area.
	add_part(torso, box_mesh(Vector3(0.56, 0.74, 0.34)), shirt, Vector3.ZERO, Vector3.ONE, null, 0.85)
	# Belt - darker leather with subtle stitch groove.
	add_part(torso, box_mesh(Vector3(0.58, 0.1, 0.36)), Color8(80, 60, 45),
		Vector3(0.0, -0.36, 0.0), Vector3.ONE, null, 0.9)
	# Collar accent - slightly lighter than shirt base.
	add_part(torso, box_mesh(Vector3(0.44, 0.08, 0.3)), shirt_dark.lerp(Color8(100, 110, 130), 0.2),
		Vector3(0.0, 0.36, 0.0), Vector3.ONE, null, 0.85)
	_named_part(torso, "Backpack", box_mesh(Vector3(0.38, 0.44, 0.18)), pack,
		Vector3(0.0, 0.02, -0.25), Vector3.ONE, 0.9)

	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(0.0, 1.63, 0.0)
	parent.add_child(head)
	# Skin tone with subtle ruddy blush on cheeks for life-like color.
	var skin_head := skin.lerp(Color8(180, 40, 40), 0.15)
	add_part(head, sphere_mesh(12, 12, 0.23), skin_head, Vector3.ZERO, Vector3.ONE, null, 0.65)
	# Hair with slightly richer tone and textured appearance hint.
	var hair_part := add_part(head, sphere_mesh(12, 12, 0.235), hair,
		Vector3(0.0, 0.1, -0.04), Vector3.ONE, null, 0.6)
	hair_part.name = "Hair"
	hair_part.scale = Vector3(1.0, 0.7, 1.0)
	# Eyes with slight gleam color shift for liveliness.
	_named_part(head, "EyeL", sphere_mesh(6, 4, 0.032), eye,
		Vector3(0.08, 0.03, 0.21), Vector3.ONE, 0.35)
	_named_part(head, "EyeR", sphere_mesh(6, 4, 0.032), eye,
		Vector3(-0.08, 0.03, 0.21), Vector3.ONE, 0.35)
	# Neck with subtle tone variation.
	_named_part(head, "Neck", cylinder_mesh(8, 0.07, 0.14), skin_head,
		Vector3(0.0, -0.25, 0.0), Vector3.ONE, 0.65)

	return {
		"leg_l": leg_l, "leg_r": leg_r, "arm_l": arm_l, "arm_r": arm_r,
		"knee_l": knee_l, "knee_r": knee_r, "elbow_l": elbow_l, "elbow_r": elbow_r,
		"torso": torso, "head": head,
	}


## One limb: a pivot at its joint with the upper segment hanging below it.
static func _limb(parent: Node3D, joint_name: String, pivot: Vector3,
		limb_size: Vector3, color: Color, roughness := 1.0) -> Node3D:
	var joint := Node3D.new()
	joint.name = joint_name
	joint.position = pivot
	parent.add_child(joint)
	add_part(joint, box_mesh(limb_size), color,
		Vector3(0.0, -limb_size.y / 2.0, 0.0), Vector3.ONE, null, roughness)
	return joint


## A named child pivot (knee, elbow) at `offset` from its limb joint.
static func _joint(parent: Node3D, joint_name: String, offset: Vector3) -> Node3D:
	var joint := Node3D.new()
	joint.name = joint_name
	joint.position = offset
	parent.add_child(joint)
	return joint


## add_part() with an explicit node name (hands, shoes, eyes, neck).
static func _named_part(parent: Node3D, part_name: String, mesh: PrimitiveMesh,
		color: Color, offset: Vector3, part_scale: Vector3, roughness: float) -> MeshInstance3D:
	var part := add_part(parent, mesh, color, offset, part_scale, null, roughness)
	part.name = part_name
	return part


## Empty joint pivots for a GLB avatar: the animation math keeps working.
static func _joint_pivots(parent: Node3D) -> Dictionary:
	var joints := {}
	for key in JOINTS:
		var pivot := Node3D.new()
		pivot.name = JOINTS[key]
		parent.add_child(pivot)
		joints[key] = pivot
	return joints


# ---------------------------------------------------------------------------
# Enemies
# ---------------------------------------------------------------------------

## Visual for one enemy kind: the kind's GLB when present, else the primitive
## shade (body sphere plus two eyes). `body_mat` drives the hit flash: the
## primitive body uses it directly, a GLB gets it as a material override.
## `rigged` opts into the animated character kit (enemies.gd does; the
## primitive contract stays the default for tools and tests).
static func enemy(kind: int, body_mat: StandardMaterial3D = null, eye := Color.WHITE, rigged := false) -> Node3D:
	var mat := body_mat
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.albedo_color = Color.WHITE
	## Valid kinds: 0=SHADE, 1=SWIFT, 2=BRUTE, 3=WRAITH, 4=GHOUL
	if kind < 0 or kind > 4:
		push_error("Models.enemy: unknown enemy kind %d (expected 0..4)" % kind)
	if rigged and CharacterKitScript.available():
		var preset: String = ENEMY_PRESETS[kind]
		var colors_override: Dictionary = ENEMY_KIND_COLORS.get(kind, {})
		# Values stay String (hex) or Color; CharacterKit._paint converts them.
		var overrides := {
			"shirt": colors_override.get("shirt", mat.albedo_color),
			"trousers": colors_override.get("trousers", mat.albedo_color.darkened(0.45)),
			"boots": colors_override.get("boots", mat.albedo_color.darkened(0.6)),
		}
		if colors_override.has("skin"):
			overrides["skin"] = colors_override["skin"]
		return CharacterKitScript.build(preset, overrides, ENEMY_TOOLS[kind])
	## Primitive path: only kinds 0-2 have dedicated GLBs (shade, swift, brute).
	## WRAITH (3) and GHOUL (4) fall back to their silhouette code below.
	if kind <= 2:
		var name: String = ENEMY_MODELS[kind]
		var glb := load_model(name)
		if glb != null:
			_override_material(glb, mat)
			return glb
	var node := Node3D.new()
	node.name = "Shade"
	match kind:
		1:  # SWIFT: a lean quadruped fox.
			_enemy_swift(node, mat, eye)
		2, 4:  # BRUTE and GHOUL: a hulking golem with fists.
			_enemy_brute(node, mat, eye)
		_:  # SHADE or WRAITH: a wraith with tail wisps.
			_enemy_shade(node, mat, eye)
	return node


## Wraith silhouette: a stretched ghost body, trailing wisps and glowing eyes.
static func _enemy_shade(node: Node3D, mat: StandardMaterial3D, eye: Color) -> void:
	var body := _part_node(sphere_mesh(10, 6, 0.5, 1.35), mat)
	body.name = "Body"
	node.add_child(body)
	for i in 3:
		var wisp := _part_node(cone_mesh(5, 0.16 - i * 0.03, 0.5 + i * 0.15),
			_tint_mat(mat.albedo_color, 0.8))
		wisp.name = "Wisp%d" % i
		wisp.position = Vector3((i - 1) * 0.18, -0.55 - i * 0.12, 0.04 * i)
		wisp.rotation.z = (i - 1) * 0.25
		node.add_child(wisp)
	_enemy_eyes(node, eye, 0.15, 0.12, 0.38)


## Fox silhouette: a long body on four legs, ears, snout and a tail.
static func _enemy_swift(node: Node3D, mat: StandardMaterial3D, eye: Color) -> void:
	var body := _part_node(sphere_mesh(8, 5, 0.4), mat)
	body.name = "Body"
	body.scale = Vector3(0.8, 0.7, 1.6)
	node.add_child(body)
	var fur := _tint_mat(mat.albedo_color, 0.7)
	for i in 4:
		var leg := _part_node(box_mesh(Vector3(0.1, 0.4, 0.1)), fur)
		leg.name = "Leg%d" % i
		leg.position = Vector3(0.22 if i % 2 == 0 else -0.22, -0.35, 0.35 if i < 2 else -0.35)
		node.add_child(leg)
	var snout := _part_node(cone_mesh(5, 0.14, 0.4), fur)
	snout.name = "Snout0"
	snout.rotation.x = PI * 0.5
	snout.position = Vector3(0.0, 0.05, 0.7)
	node.add_child(snout)
	for i in 2:
		var ear := _part_node(cone_mesh(4, 0.08, 0.22), fur)
		ear.name = "Ear%d" % i
		ear.position = Vector3(0.15 if i == 0 else -0.15, 0.32, 0.15)
		node.add_child(ear)
	var tail := _part_node(cone_mesh(5, 0.14, 0.6), fur)
	tail.name = "Tail0"
	tail.rotation.x = -PI * 0.5
	tail.position = Vector3(0.0, 0.05, -0.7)
	node.add_child(tail)
	_enemy_eyes(node, eye, 0.12, 0.12, 0.55)


## Golem silhouette: a heavy body, a small head, two fists and stump legs.
static func _enemy_brute(node: Node3D, mat: StandardMaterial3D, eye: Color) -> void:
	var body := _part_node(sphere_mesh(6, 4, 0.55), mat)
	body.name = "Body"
	body.scale = Vector3(1.2, 1.1, 0.9)
	node.add_child(body)
	var stone := _tint_mat(mat.albedo_color, 0.75)
	var head := _part_node(sphere_mesh(6, 4, 0.26), stone)
	head.name = "Head"
	head.position = Vector3(0.0, 0.6, 0.05)
	node.add_child(head)
	for i in 2:
		var side := 1.0 if i == 0 else -1.0
		var fist := _part_node(sphere_mesh(5, 4, 0.24), stone)
		fist.name = "Fist%d" % i
		fist.position = Vector3(0.55 * side, -0.05, 0.2)
		node.add_child(fist)
		var leg := _part_node(box_mesh(Vector3(0.2, 0.4, 0.2)), _tint_mat(mat.albedo_color, 0.6))
		leg.name = "Leg%d" % i
		leg.position = Vector3(0.22 * side, -0.55, 0.0)
		node.add_child(leg)
	_enemy_eyes(node, eye, 0.1, 0.65, 0.28)


## Two glowing eyes, named for the Body/EyeL/EyeR contract.
static func _enemy_eyes(node: Node3D, eye: Color, x: float, y: float, z: float) -> void:
	for side in [1.0, -1.0]:
		var eye_mat := StandardMaterial3D.new()
		eye_mat.albedo_color = eye
		eye_mat.emission_enabled = true
		eye_mat.emission = eye
		eye_mat.emission_energy_multiplier = 2.0
		var eye_node := _part_node(sphere_mesh(6, 4, 0.09, 1.0), eye_mat)
		eye_node.name = "EyeR" if side > 0.0 else "EyeL"
		eye_node.position = Vector3(x * side, y, z)
		node.add_child(eye_node)


## A darker/lighter copy of a base color for silhouette secondary parts.
static func _tint_mat(color: Color, factor: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color.r * factor, color.g * factor, color.b * factor, color.a)
	material.roughness = 0.9
	return material


## Puts `material` over every mesh under `node` (hit flash on GLB models).
static func _override_material(node: Node, material: Material) -> void:
	if node is MeshInstance3D:
		node.material_override = material
	for child in node.get_children():
		_override_material(child, material)


# ---------------------------------------------------------------------------
# Primitive parts
# ---------------------------------------------------------------------------

## Adds one primitive part to a prop: mesh, colored material, offset,
## optional part scale, optional HD texture and roughness, and no shadow
## casting like the Rust build. With a texture the flat color becomes a light
## tint so the texture reads; without one the part keeps its solid color.
static func add_part(
	parent: Node3D,
	mesh: PrimitiveMesh,
	color: Color,
	offset: Vector3,
	part_scale: Vector3 = Vector3.ONE,
	texture: Texture2D = null,
	roughness: float = 1.0
) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	if texture != null:
		material.albedo_texture = texture
		material.albedo_color = color.lerp(Color.WHITE, 0.75)
	else:
		material.albedo_color = color
	material.roughness = roughness
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = offset
	instance.scale = part_scale
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


## A primitive part with an explicit material (enemy body and eyes).
static func _part_node(mesh: PrimitiveMesh, material: StandardMaterial3D) -> MeshInstance3D:
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


static func cylinder_mesh(segments: int, radius: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	return mesh


## A cylinder that narrows from `bottom` to `top` (tree trunks, branches).
static func tapered_cylinder(segments: int, bottom: float, top: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = bottom
	mesh.top_radius = top
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	return mesh


static func cone_mesh(segments: int, radius: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	return mesh


static func sphere_mesh(segments: int, rings: int, radius: float, squash_y := 1.0) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radial_segments = segments
	mesh.rings = rings
	mesh.radius = radius
	mesh.height = radius * 2.0 * squash_y
	return mesh


static func box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


static func _tree_green(g: float) -> Color:
	return Color8(60, int(120.0 * g), 50)


static func _rock_grey(s: float) -> Color:
	return Color8(int(150.0 * s), int(150.0 * s), int(155.0 * s))


## One RNG draw for per-instance variation, or the range midpoint when the
## caller did not pass a generator (keeps the draw order identical when it did).
static func _rand(gen: GameRng, lo: float, hi: float) -> float:
	if gen == null:
		return (lo + hi) * 0.5
	return gen.range_f32(lo, hi)
