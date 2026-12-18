extends TestCase
## Rendering quality pass (Task 32): the Environment/sun configuration the
## Graphics helper applies. graphics.gd is loaded dynamically so a missing
## or broken script fails these checks instead of breaking the runner.

const GRAPHICS_PATH := "res://scripts/graphics.gd"


## A Graphics script instance, or null (with a recorded failure) when
## graphics.gd is missing or does not parse.
func _graphics():
	var script: Script = load(GRAPHICS_PATH)
	if script == null:
		check(false, "graphics.gd must load")
		return null
	return script.new()


func test_environment_settings_are_mobile_friendly() -> void:
	var g = _graphics()
	if g == null:
		return
	var s: Dictionary = g.environment_settings()
	check_eq(s["background_mode"], Environment.BG_SKY, "background must be the procedural sky")
	check_eq(s["tonemap_mode"], Environment.TONE_MAPPER_ACES, "tonemap must be ACES")
	check_eq(s["glow_enabled"], true, "glow must be on (cheap)")
	check(float(s["glow_intensity"]) > 0.0 and float(s["glow_intensity"]) <= 0.5,
			"glow must stay cheap: %s" % s["glow_intensity"])
	check_eq(s["fog_enabled"], true, "depth fog must be on")
	check(float(s["fog_density"]) > 0.0 and float(s["fog_density"]) <= 0.02,
			"fog must be modest: %s" % s["fog_density"])
	check_eq(s["ssao_enabled"], false, "the mobile renderer does not support SSAO")
	check_eq(s["volumetric_fog_enabled"], false, "volumetric fog is desktop-only")
	check_eq(s["adjustment_enabled"], true, "Task 38: adjustment for vignette + grading")


func test_apply_environment_configures_world_environment() -> void:
	var g = _graphics()
	if g == null:
		return
	var root := Node3D.new()
	var node: WorldEnvironment = g.apply_environment(root)
	check(node != null, "apply_environment must return a WorldEnvironment")
	if node != null:
		check_eq(node.name, "WorldEnvironment", "node name")
		check_eq(node.get_parent(), root, "the environment must live under the given root")
		var env := node.environment
		check(env != null, "WorldEnvironment must carry an Environment")
		if env != null:
			check_eq(env.background_mode, Environment.BG_SKY, "background mode")
			check_eq(env.tonemap_mode, Environment.TONE_MAPPER_ACES, "tonemap mode")
			check_eq(env.ambient_light_source, Environment.AMBIENT_SOURCE_COLOR,
					"ambient must be the cheap color source")
			check(env.glow_enabled, "glow enabled")
			check(env.fog_enabled, "fog enabled")
			check(not env.volumetric_fog_enabled, "no volumetric fog on mobile")
			check(env.adjustment_enabled, "adjustment enabled for grading")
			check(env.sky != null, "the environment needs a Sky")
			if env.sky != null:
				check(env.sky.sky_material is ProceduralSkyMaterial,
						"the sky must be procedural")
			# Task 38: glow pinned to level 4
			check_almost(env.get_glow_level(4), 1.0, 1e-6, "glow level 4 enabled")
			check_almost(env.get_glow_level(1), 0.0, 1e-6, "glow level 1 disabled")
	root.free()


func test_apply_sun_casts_shadows_within_mobile_budget() -> void:
	var g = _graphics()
	if g == null:
		return
	var root := Node3D.new()
	var sun: DirectionalLight3D = g.apply_sun(root)
	check(sun != null, "apply_sun must return a DirectionalLight3D")
	if sun != null:
		check_eq(sun.get_parent(), root, "the sun must live under the given root")
		check(sun.shadow_enabled, "directional shadows must be on")
		check_eq(sun.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
				"two splits keep the mobile shadow pass cheap")
		check(sun.directional_shadow_max_distance > 10.0
				and sun.directional_shadow_max_distance <= 60.0,
				"shadow distance must cover the play area, not the whole world: %f"
				% sun.directional_shadow_max_distance)
		check(sun.shadow_bias >= 0.0 and sun.shadow_bias <= 0.2,
				"shadow bias must be small: %f" % sun.shadow_bias)
	root.free()


func test_apply_moon_builds_dim_shadowless_light() -> void:
	var g = _graphics()
	if g == null:
		return
	var root := Node3D.new()
	var moon: DirectionalLight3D = g.apply_moon(root)
	check(moon != null, "apply_moon must return a DirectionalLight3D")
	if moon != null:
		check_eq(moon.name, "Moon", "moon name")
		check_eq(moon.get_parent(), root, "moon under root")
		check(not moon.shadow_enabled, "moon casts no shadow (mobile budget)")
		check(moon.light_energy < 0.3, "moon is dimmer than sun: %f" % moon.light_energy)
		check(moon.light_color.b > moon.light_color.r, "moon has cool tint")
		# Task 38: moon disc child
		var disc := moon.get_node_or_null("MoonDisc")
		check(disc != null, "moon has MoonDisc child")
		if disc is MeshInstance3D:
			check((disc as MeshInstance3D).mesh is SphereMesh, "disc is a sphere")
	root.free()


func test_sun_rotation_follows_elevation() -> void:
	var g = _graphics()
	if g == null:
		return
	var noon: Vector3 = g.sun_rotation(1.0)
	var horizon: Vector3 = g.sun_rotation(0.0)
	var night: Vector3 = g.sun_rotation(-0.8)
	check_almost(noon.x, -PI / 2.0, 1e-4, "midday sun points straight down")
	check_almost(horizon.x, 0.0, 1e-4, "sunrise/sunset sun lies on the horizon")
	check_almost(night.x, horizon.x, 1e-4, "night clamps the sun to the horizon")
	check(g.sun_rotation(0.25).x > g.sun_rotation(0.75).x,
			"the sun must descend as the elevation drops")
	check_almost(noon.z, 0.0, 1e-6, "no roll")


func test_moon_rotation_opposite_sun() -> void:
	var g = _graphics()
	if g == null:
		return
	var day_moon: Vector3 = g.moon_rotation(1.0)
	var night_moon: Vector3 = g.moon_rotation(-0.5)
	check(absf(day_moon.x - PI / 2.0) < 0.1, "moon overhead when sun is down")
	check(day_moon.y != g.sun_rotation(1.0).y, "moon yaw differs from sun")


func test_sun_energy_brightens_with_elevation() -> void:
	var g = _graphics()
	if g == null:
		return
	check_almost(g.sun_energy(1.0), 1.0, 1e-4, "midday sun at full energy")
	check(g.sun_energy(0.0) < g.sun_energy(1.0), "sunset is dimmer than midday")
	check(g.sun_energy(-0.8) >= 0.0 and g.sun_energy(-0.8) < g.sun_energy(0.0),
			"night is dimmest but not negative")
	for e in [-2.0, -0.8, 0.0, 0.5, 1.0, 2.0]:
		var energy: float = g.sun_energy(e)
		check(energy >= 0.0 and energy <= 1.0, "energy out of range at %f: %f" % [e, energy])


func test_sky_palette_is_a_gradient_that_darkens_at_night() -> void:
	var g = _graphics()
	if g == null:
		return
	var day: Array = g.sky_palette(1.0)
	var night: Array = g.sky_palette(-0.8)
	check_eq(day.size(), 3, "palette is [top, horizon, ground]")
	check_eq(night.size(), 3, "palette is [top, horizon, ground]")
	if day.size() != 3 or night.size() != 3:
		return
	check(day[1].get_luminance() > night[1].get_luminance(), "night horizon is darker")
	check(day[0].get_luminance() < day[1].get_luminance(), "the zenith is darker than the horizon")
	check(day[2].get_luminance() <= day[1].get_luminance(), "the ground is not brighter than the horizon")


func test_update_applies_day_and_night_to_the_nodes() -> void:
	var g = _graphics()
	if g == null:
		return
	var root := Node3D.new()
	var node: WorldEnvironment = g.apply_environment(root)
	var sun: DirectionalLight3D = g.apply_sun(root)
	var moon: DirectionalLight3D = g.apply_moon(root)
	if node == null or sun == null or moon == null:
		root.free()
		return
	g.update(node, sun, 1.0, moon)
	var day_ambient: Color = TimeOfDay.sky_and_ambient(1.0)[1]
	check(sun.visible, "the sun is visible at midday")
	check(not moon.visible, "the moon is hidden during day")
	check_almost(sun.light_energy, 1.0, 1e-4, "midday energy")
	check(node.environment.ambient_light_color.is_equal_approx(day_ambient),
			"ambient follows the day palette")
	var mat := node.environment.sky.sky_material as ProceduralSkyMaterial
	check(mat != null, "procedural sky material")
	var stars := root.get_node_or_null("Stars")
	check(stars != null, "stars exist")
	if stars is Node3D:
		check(not (stars as Node3D).visible, "stars hidden during day")
	if mat != null:
		var day_horizon := mat.sky_horizon_color
		g.update(node, sun, -0.8, moon)
		check(not sun.visible, "the sun is hidden at night")
		check(moon.visible, "the moon is visible at night")
		check(mat.sky_horizon_color.get_luminance() < day_horizon.get_luminance(),
				"the night sky is darker than the day sky")
		if stars is Node3D:
			check((stars as Node3D).visible, "stars visible at night")
	g.update(null, null, 0.5)  # must not crash without nodes
	root.free()


func test_project_settings_keep_mobile_renderer_and_shadow_budget() -> void:
	check_eq(ProjectSettings.get_setting("rendering/renderer/rendering_method"), "mobile",
			"the game must render with the mobile renderer")
	check_eq(int(ProjectSettings.get_setting(
			"rendering/lights_and_shadows/directional_shadow/size.mobile")), 2048,
			"the Android shadow atlas budget")
	check_eq(int(ProjectSettings.get_setting(
			"rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality.mobile")), 1,
			"low-cost PCF shadows on Android")
