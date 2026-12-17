class_name EnemyManager
extends RefCounted
## Night enemies ("Shade" family): kinds, per-day stats, cone combat math,
## drops and the runtime spawner/AI, ported 1:1 from src/enemies.rs.

## Half-angle of the melee cone, in degrees.
const ATTACK_HALF_ANGLE := 60.0

## Which flavour of shade spawned.
enum EnemyKind { SHADE, SWIFT, BRUTE }

# --- Runtime tuning (from the Rust original unless noted) ---
## Seconds between night spawns.
const SPAWN_INTERVAL := 4.5
## Spawn ring around the player, in meters.
const SPAWN_MIN_DIST := 18.0
const SPAWN_MAX_DIST := 30.0
## A spawn must stay this far from the player after clamping to the world.
## (Owner-decided bug fix: the Rust clamp could pin one on top of the
## player at the map edge.)
const SPAWN_MIN_FROM_PLAYER := 8.0
## Candidate draws per spawn before accepting the farthest one.
const SPAWN_ATTEMPTS := 12
## A shade stops chasing and attacks inside this range.
const ATTACK_RANGE := 1.4
## Seconds between two attacks of one shade.
const ATTACK_INTERVAL := 1.2
## Shades farther than this from the player dissolve.
const DESPAWN_DIST := 60.0
## Seconds a hit tints the body white.
const FLASH_SECS := 0.15
## Elite shades (day 3+) wear these colors.
const ELITE_BODY := Color8(210, 175, 60)
const ELITE_EYE := Color8(255, 240, 150)


## A live shade: its visual node, position, health and combat state.
class Enemy:
	var node: Node3D
	var pos := Vector3.ZERO
	var hp := 0.0
	var kind := 0
	var xp := 0.0
	var body_color := Color.WHITE
	## Material of the body sphere, tinted by the hit flash.
	var body_mat: StandardMaterial3D
	var attack_cd := 0.0
	## Remaining seconds of the white hit flash.
	var flash := 0.0
	var bob := 0.0


## Live shades, and the countdown to the next night spawn.
var enemies: Array = []
var spawn_timer := 0.0


## True when `target` lies within `range_m` and inside the frontal cone
## (half angle `half_angle_deg`) of a character at `origin` facing `yaw`.
## Height is ignored: the cone is measured on the ground plane.
static func cone_contains(origin: Vector3, yaw: float, range_m: float,
		half_angle_deg: float, target: Vector3) -> bool:
	var rel := Vector3(target.x - origin.x, 0.0, target.z - origin.z)
	var dist := rel.length()
	if dist < 1e-4:
		# Overlapping the attacker counts as a hit.
		return true
	if dist > range_m:
		return false
	var forward := Vector3(sin(yaw), 0.0, cos(yaw))
	return rel.normalized().dot(forward) >= cos(deg_to_rad(half_angle_deg))


## Derived combat numbers for one kind at the current `day`:
## {hp, speed, damage, scale, body: Color, eye: Color, xp}.
static func kind_stats(kind: int, day: int) -> Dictionary:
	var d := float(day)
	match kind:
		EnemyKind.SWIFT:
			return {
				"hp": 18.0 + d * 4.0,
				"speed": 4.4 + d * 0.15,
				"damage": 6.0 + d * 0.8,
				"scale": 0.75,
				"body": Color8(20, 80, 80),
				"eye": Color8(90, 255, 240),
				"xp": 8.0 + d * 1.5,
			}
		EnemyKind.BRUTE:
			return {
				"hp": 60.0 + d * 10.0,
				"speed": 1.8 + d * 0.08,
				"damage": 13.0 + d * 1.2,
				"scale": 1.35,
				"body": Color8(80, 24, 30),
				"eye": Color8(255, 140, 50),
				"xp": 22.0 + d * 4.0,
			}
		_:
			return {
				"hp": 30.0 + d * 6.0,
				"speed": 2.6 + d * 0.12,
				"damage": 8.0 + d,
				"scale": 1.0,
				"body": Color8(52, 30, 70),
				"eye": Color8(235, 70, 210),
				"xp": 10.0 + d * 2.0,
			}


## Weighted pick of the shade flavour (Rust: EnemyKind::pick): brutes at
## 25% and swifts at 35% from day 2 on, shades otherwise. Always consumes
## one RNG roll, even on day 1, to keep the stream identical to the Rust
## original.
static func pick_kind(rng: GameRng, day: int) -> int:
	var roll := rng.unit()
	if day >= 2 and roll < 0.25:
		return EnemyKind.BRUTE
	elif day >= 2 and roll < 0.6:
		return EnemyKind.SWIFT
	return EnemyKind.SHADE


## What `kills` slain shades leave behind: one shadow essence each, or
## nothing for zero kills.
static func drops_for_kills(kills: int) -> Array:
	if kills == 0:
		return []
	return [[Inventory.ItemId.ESSENCE, kills]]


# ---------------------------------------------------------------------------
# Runtime: spawning, chasing, attacking, cone damage
# ---------------------------------------------------------------------------

## Blends two colors channel by channel (hit flash), clamped to [0, 1].
static func mix_color(from: Color, to: Color, t: float) -> Color:
	var k := clampf(t, 0.0, 1.0)
	return Color(
		lerpf(from.r, to.r, k),
		lerpf(from.g, to.g, k),
		lerpf(from.b, to.b, k),
		lerpf(from.a, to.a, k)
	)


## Runtime tick: spawns shades at night, chases the player, attacks through
## `on_hit_player(damage)` and dissolves shades at dawn or when left far
## behind. Visual nodes are parented under `parent`.
func update(dt: float, player_pos: Vector3, night: bool, day: int, rng: GameRng,
		on_hit_player: Callable, parent: Node3D) -> void:
	# Spawning.
	if night:
		spawn_timer -= dt
		var cap := 4 + day * 2
		if spawn_timer <= 0.0 and enemies.size() < cap:
			spawn_timer = SPAWN_INTERVAL
			# Same RNG order as the Rust original: position, kind, elite, bob.
			var pos := _spawn_position(player_pos, rng)
			var kind := pick_kind(rng, day)
			var elite := day >= 3 and rng.unit() < 0.15
			enemies.append(_spawn_enemy(pos, kind, elite, day, rng, parent))

	# Movement, attacks and cleanup.
	var i := 0
	while i < enemies.size():
		var enemy: Enemy = enemies[i]
		enemy.bob += dt * 3.0
		enemy.attack_cd = maxf(enemy.attack_cd - dt, 0.0)

		# Hit flash decays and tints the body material toward white.
		if enemy.flash > 0.0:
			enemy.flash = maxf(enemy.flash - dt, 0.0)
			var tint := clampf(enemy.flash / FLASH_SECS, 0.0, 1.0) * 0.9
			enemy.body_mat.albedo_color = mix_color(enemy.body_color, Color.WHITE, tint)

		var st := kind_stats(enemy.kind, day)
		var dx := player_pos.x - enemy.pos.x
		var dz := player_pos.z - enemy.pos.z
		var dist := sqrt(dx * dx + dz * dz)

		if not night or dist > DESPAWN_DIST:
			# Shades dissolve at dawn (or when left far behind).
			_free_shade(_swap_remove(i))
			continue

		if dist > ATTACK_RANGE:
			var step: float = st["speed"] * dt / maxf(dist, 1e-4)
			enemy.pos.x += dx * step
			enemy.pos.z += dz * step
		elif enemy.attack_cd <= 0.0:
			enemy.attack_cd = ATTACK_INTERVAL
			on_hit_player.call(st["damage"])

		var ground := World.terrain_height(enemy.pos.x, enemy.pos.z)
		enemy.pos.y = ground + 0.75 + sin(enemy.bob) * 0.08
		enemy.node.position = enemy.pos
		enemy.node.rotation = Vector3(0.0, atan2(dx, dz), 0.0)
		i += 1

	# Keep shades from stacking into one blob.
	var n := enemies.size()
	for a in n:
		for b in range(a + 1, n):
			var ea: Enemy = enemies[a]
			var eb: Enemy = enemies[b]
			var delta := Vector3(ea.pos.x - eb.pos.x, 0.0, ea.pos.z - eb.pos.z)
			var d := delta.length()
			if d < 1.0 and d > 1e-4:
				var push := delta / d * (1.0 - d) * 0.5
				ea.pos += push
				eb.pos -= push


## Damages every shade inside the player's frontal melee cone. Returns the
## slain ones as [{pos: Vector3, xp: float, color: Color}] so the caller can
## pop particles, grant XP and drop loot.
func damage_in_cone(player_pos: Vector3, player_yaw: float, range_m: float,
		damage: float) -> Array:
	var deaths: Array = []
	var i := 0
	while i < enemies.size():
		var enemy: Enemy = enemies[i]
		if cone_contains(player_pos, player_yaw, range_m, ATTACK_HALF_ANGLE, enemy.pos):
			enemy.hp -= damage
			enemy.flash = FLASH_SECS
			var away := enemy.pos - player_pos
			var flat := Vector2(away.x, away.z).length()
			if flat > 1e-4:
				enemy.pos.x += away.x / flat * 0.6
				enemy.pos.z += away.z / flat * 0.6
			if enemy.hp <= 0.0:
				var dead := _swap_remove(i)
				deaths.append({"pos": dead.pos, "xp": dead.xp, "color": dead.body_color})
				_free_shade(dead)
				continue
		i += 1
	return deaths


## Spawn point on the 18-30 m ring around the player, clamped to the world
## bounds. The clamp can drag a spawn onto the player at the map edge, so a
## few draws are tried and the farthest candidate wins (owner-decided fix).
static func _spawn_position(player_pos: Vector3, rng: GameRng) -> Vector3:
	var limit := World.WORLD_HALF - 6.0
	var best := Vector3(player_pos.x, 0.0, player_pos.z)
	var best_dist := -1.0
	for attempt in SPAWN_ATTEMPTS:
		var angle := rng.range_f32(0.0, TAU)
		var dist := rng.range_f32(SPAWN_MIN_DIST, SPAWN_MAX_DIST)
		var x := clampf(player_pos.x + sin(angle) * dist, -limit, limit)
		var z := clampf(player_pos.z + cos(angle) * dist, -limit, limit)
		var d := Vector2(x - player_pos.x, z - player_pos.z).length()
		if d > best_dist:
			best = Vector3(x, 0.0, z)
			best_dist = d
		if d >= SPAWN_MIN_FROM_PLAYER:
			break
	best.y = World.terrain_height(best.x, best.z)
	return best


## Builds one shade: a squashed body sphere with two eyes, scaled and
## colored per kind (gold and tougher when elite), registered under `parent`.
func _spawn_enemy(pos: Vector3, kind: int, elite: bool, day: int, rng: GameRng,
		parent: Node3D) -> Enemy:
	var st := kind_stats(kind, day)
	var body_color: Color = ELITE_BODY if elite else st["body"]
	var eye_color: Color = ELITE_EYE if elite else st["eye"]

	var node := Node3D.new()
	node.name = "Shade"
	node.position = pos
	node.scale = Vector3.ONE * float(st["scale"]) * (1.35 if elite else 1.0)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = body_color
	var body := _part_node(_sphere_mesh(12, 6, 0.55, 0.85), body_mat)
	body.name = "Body"
	node.add_child(body)
	for side in [1.0, -1.0]:
		var eye_mat := StandardMaterial3D.new()
		eye_mat.albedo_color = eye_color
		var eye := _part_node(_sphere_mesh(6, 4, 0.09, 1.0), eye_mat)
		eye.name = "EyeR" if side > 0.0 else "EyeL"
		eye.position = Vector3(0.17 * side, 0.18, 0.42)
		node.add_child(eye)
	parent.add_child(node)

	var enemy := Enemy.new()
	enemy.node = node
	enemy.pos = pos
	enemy.hp = float(st["hp"]) * (2.2 if elite else 1.0)
	enemy.kind = kind
	enemy.xp = float(st["xp"]) * (3.0 if elite else 1.0)
	enemy.body_color = body_color
	enemy.body_mat = body_mat
	enemy.bob = rng.range_f32(0.0, TAU)
	return enemy


## A shaded primitive part; shades cast no shadows, like the Rust build.
static func _part_node(mesh: PrimitiveMesh, material: StandardMaterial3D) -> MeshInstance3D:
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


## A sphere mesh, optionally squashed on Y (the Rust sphere_surface).
static func _sphere_mesh(segments: int, rings: int, radius: float, squash_y: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radial_segments = segments
	mesh.rings = rings
	mesh.radius = radius
	mesh.height = radius * 2.0 * squash_y
	return mesh


## Removes the shade at `index` order-free like Rust's swap_remove and
## returns it.
func _swap_remove(index: int) -> Enemy:
	var enemy: Enemy = enemies[index]
	var last := enemies.size() - 1
	if index != last:
		enemies[index] = enemies[last]
	enemies.pop_back()
	return enemy


## Detaches a shade's visual node from the scene and frees it.
static func _free_shade(enemy: Enemy) -> void:
	if enemy.node == null or not is_instance_valid(enemy.node):
		return
	if enemy.node.get_parent() != null:
		enemy.node.get_parent().remove_child(enemy.node)
	enemy.node.queue_free()
