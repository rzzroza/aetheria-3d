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
