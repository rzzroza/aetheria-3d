class_name EnemyManager
extends RefCounted
## Night enemies ("Shade" family): kinds, per-day stats, cone combat math,
## drops and the runtime spawner/AI, ported 1:1 from src/enemies.rs.
## WRAITH and GHOUL are owner-requested additions on top of the Rust roster.

## Half-angle of the melee cone, in degrees.
const ATTACK_HALF_ANGLE := 60.0

## Which flavour of shade spawned. Ids are referenced by contracts and save
## files: append new kinds at the end, never reorder or remove one.
enum EnemyKind { SHADE, SWIFT, BRUTE, WRAITH, GHOUL }

## Display name per kind; kind_name() falls back to the shade for unknown ids.
const KIND_NAMES := {
	EnemyKind.SHADE: "Shade",
	EnemyKind.SWIFT: "Swift",
	EnemyKind.BRUTE: "Brute",
	EnemyKind.WRAITH: "Wraith",
	EnemyKind.GHOUL: "Ghoul",
}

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
## Movement multiplier while under a slowing sign (Yrden).
const SLOW_FACTOR := 0.5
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
	## Brute pounce recovery (werewolf-like charge); also gates ghoul lunges.
	var pounce_cd := 0.0
	## Wraith blink recovery (phantom hop toward the player).
	var blink_cd := 0.0
	## Remaining seconds of the white hit flash.
	var flash := 0.0
	var bob := 0.0
	## Short forward lunge after an attack (visual only, horizontal).
	var lunge := 0.0
	var lunge_dir := Vector3.ZERO
	## Hurt wobble timer (visual only).
	var hurt := 0.0
	## Remaining seconds of sign status effects (0 = unaffected).
	var slow := 0.0
	var stun := 0.0
	## Animation drive of a rigged kit (null on primitive visuals).
	var anim: AnimationPlayer


## Live shades, and the countdown to the next night spawn.
var enemies: Array = []
var spawn_timer := 0.0
## Opt into animated character-kit enemy visuals. Game turns this on; bare
## managers (tests, tools) keep the primitive silhouettes.
var rigged_visuals := false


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
		EnemyKind.WRAITH:
			# Fast and frail phantom; `drain` is extra damage on a hit.
			return {
				"hp": 16.0 + d * 3.0,
				"speed": 5.0 + d * 0.2,
				"damage": 7.0 + d * 0.7,
				"drain": 2.0 + d * 0.2,
				"scale": 0.8,
				"body": Color8(30, 60, 150),
				"eye": Color8(120, 210, 255),
				"xp": 14.0 + d * 2.0,
			}
		EnemyKind.GHOUL:
			# Pack scavenger: hp and speed sit between the shade and the brute.
			return {
				"hp": 45.0 + d * 8.0,
				"speed": 2.2 + d * 0.1,
				"damage": 10.0 + d * 0.9,
				"scale": 1.05,
				"body": Color8(64, 72, 48),
				"eye": Color8(170, 220, 90),
				"xp": 16.0 + d * 3.0,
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


## Display name of `kind`; unknown ids fall back to the shade name so an old
## build reading a newer save never crashes the spawner.
static func kind_name(kind: int) -> String:
	return KIND_NAMES.get(kind, KIND_NAMES[EnemyKind.SHADE])


## Weighted pick of the shade flavour (Rust: EnemyKind::pick): brutes at
## 25% and swifts at 35% from day 2 on, then wraiths at 5% and ghouls at 10%,
## shades otherwise. Always consumes one RNG roll, even on day 1, to keep the
## stream identical to the Rust original; the brute/swift roll windows are
## unchanged and the two new kinds only take from the old shade tail, so a
## day-1 night is still all shades.
static func pick_kind(rng: GameRng, day: int) -> int:
	var roll := rng.unit()
	if day >= 2 and roll < 0.25:
		return EnemyKind.BRUTE
	elif day >= 2 and roll < 0.6:
		return EnemyKind.SWIFT
	elif day >= 2 and roll < 0.65:
		return EnemyKind.WRAITH
	elif day >= 2 and roll < 0.75:
		return EnemyKind.GHOUL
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
		enemy.pounce_cd = maxf(enemy.pounce_cd - dt, 0.0)
		enemy.blink_cd = maxf(enemy.blink_cd - dt, 0.0)

		# Hit flash decays and tints the body material toward white.
		if enemy.flash > 0.0:
			enemy.flash = maxf(enemy.flash - dt, 0.0)
			var tint := clampf(enemy.flash / FLASH_SECS, 0.0, 1.0) * 0.9
			enemy.body_mat.albedo_color = mix_color(enemy.body_color, Color.WHITE, tint)
		if enemy.lunge > 0.0:
			enemy.lunge = maxf(enemy.lunge - dt, 0.0)
		if enemy.hurt > 0.0:
			enemy.hurt = maxf(enemy.hurt - dt, 0.0)
		enemy.slow = maxf(enemy.slow - dt, 0.0)
		enemy.stun = maxf(enemy.stun - dt, 0.0)

		var st := kind_stats(enemy.kind, day)
		var dx := player_pos.x - enemy.pos.x
		var dz := player_pos.z - enemy.pos.z
		var dist := sqrt(dx * dx + dz * dz)

		if not night or dist > DESPAWN_DIST:
			# Shades dissolve at dawn (or when left far behind).
			_free_shade(_swap_remove(i))
			continue

		if enemy.stun > 0.0:
			pass  # Axii: no chase, no attack while stunned.
		elif dist > ATTACK_RANGE:
			var speed: float = st["speed"] * (SLOW_FACTOR if enemy.slow > 0.0 else 1.0)
			var dir := Vector3(dx, 0.0, dz) / maxf(dist, 1e-4)
			match enemy.kind:
				EnemyKind.BRUTE:
					# Werewolf: charges in from mid range, then recovers.
					if enemy.pounce_cd <= 0.0 and dist < 8.0:
						speed *= 2.4
						if dist < 4.0:
							enemy.pounce_cd = 5.0
				EnemyKind.SWIFT:
					# Wraith: drifts sideways instead of beelining.
					dir = (dir + Vector3(-dir.z, 0.0, dir.x) * sin(enemy.bob) * 0.7).normalized()
				EnemyKind.WRAITH:
					# Phantom: blinks a short hop toward the player from mid
					# range, capped so it never lands past them.
					if enemy.blink_cd <= 0.0 and dist > 6.0 and dist < 20.0:
						var hop := minf(4.0, dist - ATTACK_RANGE - 0.1)
						enemy.pos += Vector3(dx, 0.0, dz) / maxf(dist, 1e-4) * hop
						enemy.blink_cd = 2.0
				EnemyKind.GHOUL:
					# Pack hunter: short lunges instead of a werewolf charge.
					if enemy.pounce_cd <= 0.0 and dist < 6.0:
						speed *= 1.8
						if dist < 3.0:
							enemy.pounce_cd = 3.5
			enemy.pos.x += dir.x * speed * dt
			enemy.pos.z += dir.z * speed * dt
		elif enemy.attack_cd <= 0.0:
			enemy.attack_cd = ATTACK_INTERVAL * (0.6 if enemy.kind == EnemyKind.SWIFT else 1.4 if enemy.kind == EnemyKind.BRUTE else 1.0)
			enemy.lunge = 0.18
			var flat := Vector2(dx, dz).length()
			enemy.lunge_dir = Vector3(dx / maxf(flat, 1e-4), 0.0, dz / maxf(flat, 1e-4))
			on_hit_player.call(st["damage"] + float(st.get("drain", 0.0)))
			# Rigged kits swing their combat clip, then settle back to idle.
			if enemy.anim != null and enemy.anim.has_animation("attack"):
				enemy.anim.play("attack")
				enemy.anim.queue("idle")

		var ground := World.terrain_height(enemy.pos.x, enemy.pos.z)
		enemy.pos.y = ground + 0.75 + sin(enemy.bob) * 0.08
		# Visual-only lunge: offset the node forward, never the authoritative pos.
		var lunge_offset := Vector3.ZERO
		if enemy.lunge > 0.0:
			lunge_offset = enemy.lunge_dir * (enemy.lunge / 0.18) * 0.28
		enemy.node.position = enemy.pos + lunge_offset
		var wobble := 0.0
		if enemy.hurt > 0.0:
			wobble = sin(enemy.hurt * 55.0) * 0.18 * (enemy.hurt / 0.25)
		enemy.node.rotation = Vector3(0.0, atan2(dx, dz), wobble)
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


## Applies sign status effects to every shade within `radius` of `center`:
## `slow_secs` of half-speed movement and/or `stun_secs` of frozen action.
func apply_area(center: Vector3, radius: float, slow_secs: float, stun_secs: float) -> void:
	for enemy: Enemy in enemies:
		var d := Vector2(enemy.pos.x - center.x, enemy.pos.z - center.z).length()
		if d <= radius:
			enemy.slow = maxf(enemy.slow, slow_secs)
			enemy.stun = maxf(enemy.stun, stun_secs)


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
			enemy.hurt = 0.25
			var away := enemy.pos - player_pos
			var flat := Vector2(away.x, away.z).length()
			if flat > 1e-4:
				enemy.pos.x += away.x / flat * 0.6
				enemy.pos.z += away.z / flat * 0.6
			if enemy.hp <= 0.0:
				var dead := _swap_remove(i)
				deaths.append({"pos": dead.pos, "xp": dead.xp, "color": dead.body_color, "kind": dead.kind})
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
	var found := false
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
			found = true
			break
	# If no candidate satisfied the minimum safe distance, force one by moving
	# the best pick outward from the player until it is far enough away.
	if not found:
		var to_best := Vector2(best.x - player_pos.x, best.z - player_pos.z)
		if to_best.length() < 1e-4:
			to_best = Vector2(SPAWN_MIN_FROM_PLAYER, 0.0)
		to_best = to_best.normalized() * SPAWN_MIN_FROM_PLAYER
		best.x = clampf(player_pos.x + to_best.x, -limit, limit)
		best.z = clampf(player_pos.z + to_best.y, -limit, limit)
	best.y = World.terrain_height(best.x, best.z)
	return best


## Builds one shade visual through the Models factory (GLB when present,
## primitive body plus eyes otherwise), scaled and registered under `parent`.
func _spawn_enemy(pos: Vector3, kind: int, elite: bool, day: int, rng: GameRng,
		parent: Node3D) -> Enemy:
	var st := kind_stats(kind, day)
	var body_color: Color = ELITE_BODY if elite else st["body"]
	var eye_color: Color = ELITE_EYE if elite else st["eye"]

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = body_color
	var node := Models.enemy(kind, body_mat, eye_color, rigged_visuals)
	node.name = kind_name(kind)
	node.position = pos
	node.scale = Vector3.ONE * float(st["scale"]) * (1.35 if elite else 1.0)
	parent.add_child(node)

	var enemy := Enemy.new()
	enemy.node = node
	enemy.pos = pos
	enemy.hp = float(st["hp"]) * (2.2 if elite else 1.0)
	enemy.kind = kind
	enemy.xp = float(st["xp"]) * (3.0 if elite else 1.0)
	enemy.body_color = body_color
	enemy.body_mat = body_mat
	enemy.anim = node.find_child("AnimationPlayer", true, false) as AnimationPlayer
	enemy.bob = rng.range_f32(0.0, TAU)
	return enemy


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
