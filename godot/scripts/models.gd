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

## Folder the generated GLBs live in (empty until real assets are dropped in).
const DIR := "res://assets/models/"

## GLB stem of each EnemyManager.EnemyKind, indexed by kind.
const ENEMY_MODELS := ["shade", "swift", "brute"]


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

## Tree prop: trunk plus two canopy cones. `gen` adds the per-instance color
## and scale variation (and keeps the RNG stream identical to the original
## primitive builder); without it the shapes use mid-range defaults.
static func tree(gen: GameRng = null) -> Node3D:
	return model_or("tree", func() -> Node3D:
		var prop := Node3D.new()
		prop.name = "Resource"
		add_part(prop, cylinder_mesh(8, 0.22, 2.4), Color8(96, 66, 40),
				Vector3(0.0, 1.2, 0.0), Vector3.ONE, Textures.bark(), 0.95)
		add_part(prop, cone_mesh(10, 1.6, 2.4), _tree_green(_rand(gen, 0.85, 1.15)),
				Vector3(0.0, 3.0, 0.0), Vector3.ONE, Textures.leaves(), 0.9)
		add_part(prop, cone_mesh(8, 1.1, 1.8), _tree_green(_rand(gen, 0.95, 1.25)),
				Vector3(0.0, 4.1, 0.0), Vector3.ONE, Textures.leaves(), 0.9)
		prop.scale = Vector3.ONE * _rand(gen, 0.85, 1.35)
		return prop
	)


## Rock prop: a big squashed boulder plus a small satellite stone.
static func rock(gen: GameRng = null) -> Node3D:
	return model_or("rock", func() -> Node3D:
		var prop := Node3D.new()
		prop.name = "Resource"
		var shade := _rand(gen, 0.4, 0.62)
		add_part(
			prop, sphere_mesh(8, 6, 0.9), _rock_grey(shade),
			Vector3(0.0, 0.45, 0.0), Vector3(1.0, 0.65, 0.9), Textures.rock(), 0.8
		)
		add_part(prop, sphere_mesh(6, 5, 0.45), _rock_grey(shade * 0.85),
				Vector3(0.55, 0.25, 0.3), Vector3.ONE, Textures.rock(), 0.8)
		prop.scale = Vector3.ONE * _rand(gen, 0.7, 1.6)
		return prop
	)


## Berry bush prop: a squashed leaf sphere with three berries on top.
static func bush(gen: GameRng = null) -> Node3D:
	return model_or("bush", func() -> Node3D:
		var prop := Node3D.new()
		prop.name = "Resource"
		var g := _rand(gen, 0.8, 1.1)
		var leaf := Color8(50, int(110.0 * g), 45)
		var berry := Color8(190, 40, 55)
		add_part(
			prop, sphere_mesh(8, 6, 0.6), leaf,
			Vector3(0.0, 0.4, 0.0), Vector3(1.1, 0.75, 1.0), Textures.leaves(), 0.9
		)
		for i in 3:
			var a := i * 2.1
			add_part(
				prop, sphere_mesh(5, 4, 0.09), berry,
				Vector3(cos(a) * 0.5, 0.45 + 0.2 * sin(a * 1.7), sin(a) * 0.5)
			)
		prop.scale = Vector3.ONE * _rand(gen, 0.8, 1.2)
		return prop
	)


# ---------------------------------------------------------------------------
# Buildings
# ---------------------------------------------------------------------------

## Campfire: six stones around three logs under a two-cone flame.
static func campfire() -> Node3D:
	return model_or("campfire", func() -> Node3D:
		var root := Node3D.new()
		root.name = "Campfire"
		var stone := Color8(120, 118, 115)
		for i in 6:
			var a := i * TAU / 6.0
			add_part(
				root, sphere_mesh(6, 5, 0.16), stone,
				Vector3(cos(a) * 0.55, 0.1, sin(a) * 0.55), Vector3(1.0, 0.7, 1.0)
			)
		var log_color := Color8(110, 74, 42)
		for i in 3:
			var a := i * TAU / 3.0
			var log := add_part(root, cylinder_mesh(6, 0.08, 0.8), log_color, Vector3(0.0, 0.12, 0.0))
			log.basis = Basis(Vector3(cos(a), 0.0, sin(a)).normalized(), 0.5)
		add_part(root, cone_mesh(7, 0.28, 0.55), Color8(255, 140, 40), Vector3(0.0, 0.32, 0.0))
		add_part(root, cone_mesh(6, 0.15, 0.4), Color8(255, 220, 90), Vector3(0.0, 0.42, 0.0))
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


## Builds the player avatar under `parent` and returns the four animatable
## joints {leg_l, leg_r, arm_l, arm_r}. A player.glb replaces the primitive
## body; invisible joint pivots are kept so the walk and attack math still
## runs without a rig.
static func player(parent: Node3D) -> Dictionary:
	var glb := load_model("player")
	if glb != null:
		parent.add_child(glb)
		return _joint_pivots(parent)
	return _player_avatar(parent)


## The jointed primitive avatar: limbs hang off pivots at their joints so
## rotating a pivot swings the limb; torso and head carry their own parts.
## Cheap boxes/spheres only, but with hands, shoes, a neck and eyes so the
## third-person silhouette reads as a character.
static func _player_avatar(parent: Node3D) -> Dictionary:
	var skin := Color8(240, 196, 158)
	var shirt := Color8(72, 112, 205)
	var shirt_dark := Color8(52, 84, 160)
	var pants := Color8(64, 52, 40)
	var shoes := Color8(38, 32, 28)
	var hair := Color8(74, 48, 32)
	var eye := Color8(30, 26, 30)

	var leg_l := _limb(parent, "LegL", Vector3(0.15, 0.66, 0.0), Vector3(0.22, 0.58, 0.24), pants, 0.95)
	var leg_r := _limb(parent, "LegR", Vector3(-0.15, 0.66, 0.0), Vector3(0.22, 0.58, 0.24), pants, 0.95)
	for leg in [leg_l, leg_r]:
		_named_part(leg, "Shoe", box_mesh(Vector3(0.24, 0.12, 0.32)), shoes,
			Vector3(0.0, -0.6, 0.04), Vector3.ONE, 0.8)

	var arm_l := _limb(parent, "ArmL", Vector3(0.39, 1.34, 0.0), Vector3(0.16, 0.56, 0.16), skin, 0.7)
	var arm_r := _limb(parent, "ArmR", Vector3(-0.39, 1.34, 0.0), Vector3(0.16, 0.56, 0.16), skin, 0.7)
	for arm in [arm_l, arm_r]:
		# Short sleeve at the shoulder and a hand at the wrist.
		_named_part(arm, "Sleeve", box_mesh(Vector3(0.2, 0.22, 0.2)), shirt,
			Vector3(0.0, -0.1, 0.0), Vector3.ONE, 0.85)
		_named_part(arm, "Hand", sphere_mesh(8, 6, 0.09), skin,
			Vector3(0.0, -0.58, 0.0), Vector3.ONE, 0.7)

	var torso := Node3D.new()
	torso.name = "Torso"
	torso.position = Vector3(0.0, 1.03, 0.0)
	parent.add_child(torso)
	add_part(torso, box_mesh(Vector3(0.56, 0.74, 0.34)), shirt, Vector3.ZERO, Vector3.ONE, null, 0.85)
	# Belt and collar.
	add_part(torso, box_mesh(Vector3(0.58, 0.1, 0.36)), Color8(120, 84, 50),
		Vector3(0.0, -0.36, 0.0), Vector3.ONE, null, 0.9)
	add_part(torso, box_mesh(Vector3(0.44, 0.08, 0.3)), shirt_dark,
		Vector3(0.0, 0.36, 0.0), Vector3.ONE, null, 0.85)

	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(0.0, 1.63, 0.0)
	parent.add_child(head)
	add_part(head, sphere_mesh(12, 12, 0.23), skin, Vector3.ZERO, Vector3.ONE, null, 0.65)
	var hair_part := add_part(head, sphere_mesh(12, 12, 0.235), hair,
		Vector3(0.0, 0.1, -0.04), Vector3.ONE, null, 0.6)
	hair_part.scale = Vector3(1.0, 0.7, 1.0)
	_named_part(head, "EyeL", sphere_mesh(6, 4, 0.032), eye,
		Vector3(0.08, 0.03, 0.21), Vector3.ONE, 0.35)
	_named_part(head, "EyeR", sphere_mesh(6, 4, 0.032), eye,
		Vector3(-0.08, 0.03, 0.21), Vector3.ONE, 0.35)
	_named_part(head, "Neck", cylinder_mesh(8, 0.07, 0.14), skin,
		Vector3(0.0, -0.25, 0.0), Vector3.ONE, 0.65)

	return {"leg_l": leg_l, "leg_r": leg_r, "arm_l": arm_l, "arm_r": arm_r}


## One limb: a pivot at its joint with the box hanging below it.
static func _limb(parent: Node3D, joint_name: String, pivot: Vector3,
		limb_size: Vector3, color: Color, roughness := 1.0) -> Node3D:
	var joint := Node3D.new()
	joint.name = joint_name
	joint.position = pivot
	parent.add_child(joint)
	add_part(joint, box_mesh(limb_size), color,
		Vector3(0.0, -limb_size.y / 2.0, 0.0), Vector3.ONE, null, roughness)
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
static func enemy(kind: int, body_mat: StandardMaterial3D = null, eye := Color.WHITE) -> Node3D:
	var mat := body_mat
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.albedo_color = Color.WHITE
	if kind < 0 or kind >= ENEMY_MODELS.size():
		push_error("Models.enemy: unknown enemy kind %d (expected 0..%d)" % [kind, ENEMY_MODELS.size() - 1])
	var name: String = ENEMY_MODELS[clampi(kind, 0, ENEMY_MODELS.size() - 1)]
	var glb := load_model(name)
	if glb != null:
		_override_material(glb, mat)
		return glb
	var node := Node3D.new()
	node.name = "Shade"
	var body := _part_node(sphere_mesh(12, 6, 0.55, 0.85), mat)
	body.name = "Body"
	node.add_child(body)
	for side in [1.0, -1.0]:
		var eye_mat := StandardMaterial3D.new()
		eye_mat.albedo_color = eye
		var eye_node := _part_node(sphere_mesh(6, 4, 0.09, 1.0), eye_mat)
		eye_node.name = "EyeR" if side > 0.0 else "EyeL"
		eye_node.position = Vector3(0.17 * side, 0.18, 0.42)
		node.add_child(eye_node)
	return node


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
