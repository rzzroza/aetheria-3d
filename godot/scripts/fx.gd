class_name Fx
extends RefCounted
## Game-feel helpers ported from src/fx.rs: decaying camera shake
## (Squirrel Eiserloh's trauma model), hit-stop freezes and short-lived
## debris cubes for impacts and kills.

## Decaying screen-shake amount. Callers add trauma on impactful events;
## the camera offset is applied on top of the follow position.
class Trauma:
	## Trauma lost per second.
	const DECAY := 1.4
	## Largest positional shake at full trauma.
	const MAX_OFFSET := 0.35

	var _value := 0.0
	var _time := 0.0

	## Adds trauma, clamped to 1.0. Small events: 0.1-0.2, hits: 0.3-0.5,
	## kills/boss hits: 0.7-1.0. Negative amounts are ignored.
	func add(amount: float) -> void:
		_value = minf(_value + maxf(amount, 0.0), 1.0)

	## Decays the trauma and advances the shake clock.
	func update(dt: float) -> void:
		if _value > 0.0:
			_value = maxf(_value - DECAY * dt, 0.0)
			_time += dt

	## Camera offset for this frame. Shrinks quadratically with trauma and
	## snaps to zero at rest.
	func offset() -> Vector3:
		if _value <= 0.0:
			return Vector3.ZERO
		var shake := _value * _value * MAX_OFFSET
		return Vector3(
			sin(_time * 37.0) * shake,
			sin(_time * 47.0) * shake * 0.6,
			sin(_time * 31.0) * shake * 0.5)

	## Current trauma in [0, 1].
	func value() -> float:
		return _value

## Short freeze after impactful hits. Overlapping hits keep the longest
## freeze instead of ending each other early.
class HitStop:
	var _remaining := 0.0

	## Starts (or extends) a freeze. A shorter hit never cuts a longer one.
	func trigger(seconds: float) -> void:
		_remaining = maxf(_remaining, seconds)

	## Advances in real seconds and returns true while the world is frozen.
	## The tick that exhausts the remaining time reports false, so a freeze
	## lasts about as long as it was asked to.
	func tick(dt: float) -> bool:
		if _remaining <= 0.0:
			return false
		_remaining = maxf(_remaining - dt, 0.0)
		return _remaining > 0.0

	## Whether a freeze is still running.
	func is_active() -> bool:
		return _remaining > 0.0

## One short-lived debris chunk.
class Particle:
	var node: MeshInstance3D
	var velocity: Vector3
	var life: float

	func _init(p_node: MeshInstance3D, p_velocity: Vector3, p_life: float) -> void:
		node = p_node
		velocity = p_velocity
		life = p_life

## Pool of debris particles spawned on impacts and deaths.
class Particles:
	## How long a debris cube lives, in seconds.
	const LIFE := 0.45
	## Downward acceleration of debris, in m/s^2.
	const GRAVITY := 9.0

	## Live debris, oldest first.
	var items: Array[Particle] = []

	## Spawns `count` small colored cubes at `pos` as children of `parent`.
	func burst(pos: Vector3, color: Color, count: int, rng: GameRng, parent: Node3D) -> void:
		for i in count:
			var dir := Vector3(
				rng.range_f32(-1.0, 1.0),
				rng.range_f32(0.3, 1.3),
				rng.range_f32(-1.0, 1.0))
			var cube_scale := rng.range_f32(0.05, 0.14)
			var material := StandardMaterial3D.new()
			material.albedo_color = color
			var mesh := BoxMesh.new()
			mesh.material = material
			var node := MeshInstance3D.new()
			node.mesh = mesh
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.position = pos + Vector3(0.0, 0.7, 0.0)
			node.scale = Vector3.ONE * cube_scale
			parent.add_child(node)
			items.append(Particle.new(node, dir * rng.range_f32(2.0, 5.0), LIFE))

	## Ages every cube (gravity, motion) and removes the expired ones from
	## `parent`.
	func update(dt: float, parent: Node3D) -> void:
		var alive: Array[Particle] = []
		for p in items:
			p.life -= dt
			if p.life <= 0.0:
				if is_instance_valid(p.node):
					if p.node.get_parent() == parent:
						parent.remove_child(p.node)
					p.node.queue_free()
				continue
			p.velocity.y -= GRAVITY * dt
			p.node.position += p.velocity * dt
			alive.append(p)
		items = alive

## CPUParticles3D pre-configured for mobile-cheap game VFX (Task 38): one
## pool handles multiple effects, capped, pooled and reused.
class ParticleSystems:
	## Max systems live at once; oldest ones are recycled when cap is hit.
	const MAX_SYSTEMS := 12
	## Per-system particle budget.
	const PARTICLES_PER_SYSTEM := 20

	var _pool: Array = []  # Array of CPUParticles3D

	## Spawns sparkles at a gather point (brief upward burst, gold tint).
	func gather_sparkle(pos: Vector3, parent: Node3D) -> void:
		var sys := _get_system(parent)
		sys.position = pos
		sys.amount = 8
		sys.lifetime = 0.6
		sys.one_shot = true
		sys.explosiveness = 0.9
		sys.direction = Vector3.UP
		sys.spread = 25.0
		sys.initial_velocity_min = 2.0
		sys.initial_velocity_max = 3.5
		sys.gravity = Vector3(0.0, -4.0, 0.0)
		sys.scale_amount_min = 0.08
		sys.scale_amount_max = 0.15
		sys.color = Color(1.0, 0.85, 0.3, 0.9)
		sys.emitting = true

	## Hit sparks + dust at combat (orange sparks up, gray dust out).
	func combat_hit(pos: Vector3, forward: Vector3, parent: Node3D) -> void:
		var sys := _get_system(parent)
		sys.position = pos
		sys.amount = 12
		sys.lifetime = 0.4
		sys.one_shot = true
		sys.explosiveness = 0.85
		sys.direction = (Vector3.UP + forward * 0.5).normalized()
		sys.spread = 35.0
		sys.initial_velocity_min = 2.5
		sys.initial_velocity_max = 4.0
		sys.gravity = Vector3(0.0, -6.0, 0.0)
		sys.scale_amount_min = 0.06
		sys.scale_amount_max = 0.12
		sys.color = Color(1.0, 0.6, 0.2, 0.95)
		sys.emitting = true

	## Campfire smoke and embers (continuous, looping).
	func campfire(pos: Vector3, parent: Node3D) -> CPUParticles3D:
		var sys := _get_system(parent)
		sys.position = pos + Vector3(0.0, 0.8, 0.0)
		sys.amount = 15
		sys.lifetime = 2.5
		sys.one_shot = false
		sys.explosiveness = 0.0
		sys.local_coords = false
		sys.direction = Vector3.UP
		sys.spread = 18.0
		sys.initial_velocity_min = 0.4
		sys.initial_velocity_max = 0.8
		sys.gravity = Vector3(0.0, 0.3, 0.0)
		sys.scale_amount_min = 0.12
		sys.scale_amount_max = 0.22
		sys.color = Color(0.3, 0.3, 0.35, 0.6)
		sys.emitting = true
		return sys

	## Footstep dust puff (brief ground burst).
	func footstep_dust(pos: Vector3, parent: Node3D) -> void:
		var sys := _get_system(parent)
		sys.position = pos
		sys.amount = 4
		sys.lifetime = 0.5
		sys.one_shot = true
		sys.explosiveness = 0.8
		sys.direction = Vector3(0.0, 0.3, 1.0).normalized()
		sys.spread = 40.0
		sys.initial_velocity_min = 0.8
		sys.initial_velocity_max = 1.5
		sys.gravity = Vector3(0.0, -2.0, 0.0)
		sys.scale_amount_min = 0.1
		sys.scale_amount_max = 0.18
		sys.color = Color(0.5, 0.48, 0.45, 0.4)
		sys.emitting = true

	## Drifting leaves near trees (continuous ambient).
	func drifting_leaves(pos: Vector3, parent: Node3D) -> CPUParticles3D:
		var sys := _get_system(parent)
		sys.position = pos + Vector3(0.0, 2.5, 0.0)
		sys.amount = 6
		sys.lifetime = 4.0
		sys.one_shot = false
		sys.explosiveness = 0.0
		sys.local_coords = false
		sys.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		sys.emission_sphere_radius = 1.5
		sys.direction = Vector3(0.5, -0.3, 0.2).normalized()
		sys.spread = 25.0
		sys.initial_velocity_min = 0.3
		sys.initial_velocity_max = 0.6
		sys.gravity = Vector3(0.0, -0.4, 0.0)
		sys.scale_amount_min = 0.08
		sys.scale_amount_max = 0.14
		sys.color = Color(0.4, 0.6, 0.3, 0.7)
		sys.emitting = true
		return sys

	## Level-up burst (radial explosion, cyan/gold mix).
	func levelup_burst(pos: Vector3, parent: Node3D) -> void:
		var sys := _get_system(parent)
		sys.position = pos
		sys.amount = 20
		sys.lifetime = 1.0
		sys.one_shot = true
		sys.explosiveness = 0.95
		sys.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		sys.emission_sphere_radius = 0.3
		sys.direction = Vector3.UP
		sys.spread = 180.0
		sys.initial_velocity_min = 2.0
		sys.initial_velocity_max = 4.5
		sys.gravity = Vector3(0.0, -3.0, 0.0)
		sys.scale_amount_min = 0.1
		sys.scale_amount_max = 0.2
		sys.color = Color(0.5, 0.9, 1.0, 0.95)
		sys.emitting = true

	## Gets a system from the pool (recycles the oldest when at cap).
	func _get_system(parent: Node3D) -> CPUParticles3D:
		# ponytail: no mesh billboard particles; upgrade when needed
		for sys in _pool:
			if not sys.emitting:
				return sys
		if _pool.size() < MAX_SYSTEMS:
			var sys := CPUParticles3D.new()
			sys.name = "FXParticles"
			sys.amount = PARTICLES_PER_SYSTEM
			sys.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(sys)
			_pool.append(sys)
			return sys
		var oldest: CPUParticles3D = _pool[0]
		oldest.emitting = false
		return oldest

## Floating combat text (Task 38): pooled Label3D that rises and fades.
class FloatingText:
	const RISE_SPEED := 1.2
	const FADE_SECS := 1.5
	const MAX_LABELS := 20

	class Entry:
		var label: Label3D
		var life: float
		func _init(p_label: Label3D, p_life: float) -> void:
			label = p_label
			life = p_life

	var _pool: Array = []  # Array of Label3D
	var _active: Array = []  # Array of Entry

	## Spawns `text` at `pos` with `color`, rising and fading out.
	func spawn(pos: Vector3, text: String, color: Color, parent: Node3D) -> void:
		var label := _get_label(parent)
		label.text = text
		label.modulate = color
		label.position = pos
		label.visible = true
		_active.append(Entry.new(label, FADE_SECS))

	## Ages entries, fades alpha, rises labels; expired ones go back to pool.
	func update(dt: float) -> void:
		var still_alive: Array = []
		for e in _active:
			var entry: Entry = e
			entry.life -= dt
			if entry.life <= 0.0:
				entry.label.visible = false
				continue
			entry.label.position.y += RISE_SPEED * dt
			var alpha := clampf(entry.life / FADE_SECS, 0.0, 1.0)
			entry.label.modulate.a = alpha
			still_alive.append(entry)
		_active = still_alive

	func _get_label(parent: Node3D) -> Label3D:
		for lbl in _pool:
			if not (lbl as Label3D).visible:
				return lbl
		if _pool.size() < MAX_LABELS:
			var label := Label3D.new()
			label.name = "FloatingText"
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.no_depth_test = true
			label.fixed_size = true
			label.pixel_size = 0.01
			label.font_size = 48
			label.outline_size = 8
			label.outline_modulate = Color(0.0, 0.0, 0.0, 0.8)
			label.visible = false
			parent.add_child(label)
			_pool.append(label)
			return label
		var oldest: Label3D = _pool[0]
		oldest.visible = false
		for e in _active:
			if (e as Entry).label == oldest:
				_active.erase(e)
				break
		return oldest
