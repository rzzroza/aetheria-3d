extends TestCase
## FX helpers: trauma shake, hit-stop, debris burst and Task 38 pooled
## particle systems + floating combat text.

func test_trauma_adds_and_clamps_to_one() -> void:
	var t := Fx.Trauma.new()
	check_almost(t.value(), 0.0, 1e-6, "starts at zero")
	t.add(0.5)
	check_almost(t.value(), 0.5, 1e-6, "half trauma")
	t.add(0.7)
	check_almost(t.value(), 1.0, 1e-6, "clamped at 1.0")
	t.add(-0.3)
	check_almost(t.value(), 1.0, 1e-6, "negative adds ignored")

func test_trauma_decays_over_time() -> void:
	var t := Fx.Trauma.new()
	t.add(1.0)
	t.update(0.5)
	check(t.value() < 1.0 and t.value() > 0.0, "decays after half second")
	for i in 10:
		t.update(1.0)
	check_almost(t.value(), 0.0, 1e-6, "fully decayed after many seconds")

func test_trauma_offset_scales_quadratically() -> void:
	var t := Fx.Trauma.new()
	check_eq(t.offset(), Vector3.ZERO, "zero trauma yields zero offset")
	t.add(1.0)
	t.update(0.05)  # advance the shake clock so sin(time) is not 0
	var full := t.offset()
	check(full.length() > 0.0, "full trauma yields nonzero offset")
	t.add(-0.5)  # ignored, stays at ~0.93
	t.update(0.4)  # decay to ~0.37
	var half := t.offset()
	check(half.length() < full.length() * 0.3, "half trauma shakes quadratically less")

func test_hit_stop_triggers_and_ticks_down() -> void:
	var h := Fx.HitStop.new()
	check(not h.is_active(), "starts inactive")
	h.trigger(0.1)
	check(h.is_active(), "active after trigger")
	check(h.tick(0.05), "frozen during the first half")
	check(not h.tick(0.06), "unfreezes when time runs out")
	check(not h.is_active(), "inactive again")

func test_hit_stop_keeps_the_longest_overlapping_freeze() -> void:
	var h := Fx.HitStop.new()
	h.trigger(0.1)
	h.trigger(0.05)
	check(h.tick(0.08), "longer freeze wins")
	check(not h.tick(0.03), "exhausted at 0.1 s total")

func test_particles_burst_spawns_colored_cubes() -> void:
	var parent := Node3D.new()
	var p := Fx.Particles.new()
	var rng := GameRng.new_seeded(42)
	p.burst(Vector3(1.0, 2.0, 3.0), Color.RED, 5, rng, parent)
	check_eq(p.items.size(), 5, "five debris spawned")
	check_eq(parent.get_child_count(), 5, "five nodes under parent")
	for particle in p.items:
		var part: Fx.Particle = particle
		check(is_instance_valid(part.node), "node exists")
		check(part.life > 0.0, "particle has life")
	parent.queue_free()

func test_particles_age_and_remove_expired() -> void:
	var parent := Node3D.new()
	var p := Fx.Particles.new()
	var rng := GameRng.new_seeded(42)
	p.burst(Vector3.ZERO, Color.BLUE, 3, rng, parent)
	check_eq(p.items.size(), 3, "three particles")
	p.update(0.1, parent)
	check_eq(p.items.size(), 3, "all alive after 0.1 s")
	for i in 10:
		p.update(0.1, parent)
	check_eq(p.items.size(), 0, "all expired after 1 s")
	check_eq(parent.get_child_count(), 0, "nodes removed from parent")
	parent.queue_free()

func test_particle_systems_pool_caps_at_max() -> void:
	var parent := Node3D.new()
	var ps := Fx.ParticleSystems.new()
	for i in Fx.ParticleSystems.MAX_SYSTEMS + 5:
		ps.gather_sparkle(Vector3(float(i), 0.0, 0.0), parent)
	check(ps._pool.size() <= Fx.ParticleSystems.MAX_SYSTEMS, "pool capped at MAX_SYSTEMS")
	check(parent.get_child_count() <= Fx.ParticleSystems.MAX_SYSTEMS, "parent has at most MAX_SYSTEMS nodes")
	parent.queue_free()

func test_particle_systems_reuses_idle_systems() -> void:
	var parent := Node3D.new()
	var ps := Fx.ParticleSystems.new()
	ps.gather_sparkle(Vector3.ZERO, parent)
	var first_count := ps._pool.size()
	for sys in ps._pool:
		(sys as CPUParticles3D).emitting = false
	ps.gather_sparkle(Vector3(1.0, 0.0, 0.0), parent)
	check_eq(ps._pool.size(), first_count, "reuses idle system instead of allocating")
	parent.queue_free()

func test_particle_systems_campfire_returns_looping_system() -> void:
	var parent := Node3D.new()
	var ps := Fx.ParticleSystems.new()
	var sys := ps.campfire(Vector3(5.0, 0.0, 5.0), parent)
	check(is_instance_valid(sys), "campfire returns a system")
	check(sys.emitting, "campfire system emitting")
	check(not sys.one_shot, "campfire loops")
	parent.queue_free()

func test_floating_text_spawn_creates_visible_label() -> void:
	var parent := Node3D.new()
	var ft := Fx.FloatingText.new()
	ft.spawn(Vector3(1.0, 2.0, 3.0), "Test", Color.GREEN, parent)
	check_eq(ft._active.size(), 1, "one active entry")
	check_eq(ft._pool.size(), 1, "one label in pool")
	var entry: Fx.FloatingText.Entry = ft._active[0]
	check(entry.label.visible, "label visible")
	check_eq(entry.label.text, "Test", "text set")
	parent.queue_free()

func test_floating_text_rises_and_fades() -> void:
	var parent := Node3D.new()
	var ft := Fx.FloatingText.new()
	ft.spawn(Vector3(0.0, 1.0, 0.0), "Fade", Color.WHITE, parent)
	var entry: Fx.FloatingText.Entry = ft._active[0]
	var start_y := entry.label.position.y
	ft.update(0.5)
	check(entry.label.position.y > start_y, "label rises")
	check(entry.label.modulate.a < 1.0, "alpha fades")
	parent.queue_free()

func test_floating_text_expires_and_hides() -> void:
	var parent := Node3D.new()
	var ft := Fx.FloatingText.new()
	ft.spawn(Vector3(0.0, 0.0, 0.0), "Expire", Color.RED, parent)
	for i in 20:
		ft.update(0.1)
	check_eq(ft._active.size(), 0, "expired after 2 s")
	var label: Label3D = ft._pool[0]
	check(not label.visible, "label hidden")
	parent.queue_free()

func test_floating_text_pool_caps_at_max() -> void:
	var parent := Node3D.new()
	var ft := Fx.FloatingText.new()
	for i in Fx.FloatingText.MAX_LABELS + 5:
		ft.spawn(Vector3(float(i), 0.0, 0.0), "Spam", Color.YELLOW, parent)
	check(ft._pool.size() <= Fx.FloatingText.MAX_LABELS, "pool capped")
	check(parent.get_child_count() <= Fx.FloatingText.MAX_LABELS, "node count capped")
	parent.queue_free()

func test_floating_text_reuses_invisible_labels() -> void:
	var parent := Node3D.new()
	var ft := Fx.FloatingText.new()
	ft.spawn(Vector3.ZERO, "First", Color.WHITE, parent)
	var first: Fx.FloatingText.Entry = ft._active[0]
	first.label.visible = false
	ft._active.clear()
	ft.spawn(Vector3(1.0, 0.0, 0.0), "Second", Color.CYAN, parent)
	check_eq(ft._pool.size(), 1, "reuses label")
	check_eq(ft._active[0].label.text, "Second", "reused label has new text")
	parent.queue_free()
