class_name Graphics
extends RefCounted
## Rendering quality pass: one place that builds the WorldEnvironment
## (procedural sky, depth fog, cheap glow, ACES tonemap) and the
## shadow-casting sun, then refreshes both from the day/night elevation.
##
## Only what the Mobile renderer supports is enabled here; SSAO, SSIL, SSR
## and volumetric fog are desktop-only and stay off. The configuration is
## exposed as plain dictionaries plus the node builders, so it is testable
## headless without a display.

## Max distance of the sun shadow cascade, in meters: covers the play area
## around the camera while keeping the 2048 shadow atlas sharp on Android.
const SUN_SHADOW_DISTANCE := 45.0
## Exponential depth fog density (about 18% at 25 m, 86% at 250 m). Slightly
## increased for a richer atmosphere without impacting mobile performance.
const FOG_DENSITY := 0.012
## How often (seconds) the sky/sun are refreshed from the clock.
const UPDATE_INTERVAL := 0.25
## Fixed sun yaw: stable shadow direction in the orbit camera.
const SUN_YAW_DEG := -30.0


## Environment configuration applied by apply_environment(). The keys the
## Mobile renderer ignores are listed as false so the intent is explicit.
static func environment_settings() -> Dictionary:
	return {
		"background_mode": Environment.BG_SKY,
		"ambient_source": Environment.AMBIENT_SOURCE_COLOR,
		"ambient_energy": 0.95,
		"tonemap_mode": Environment.TONE_MAPPER_ACES,
		"tonemap_exposure": 1.0,
		"glow_enabled": true,
		"glow_intensity": 0.4,
		"glow_bloom": 0.05,
		"glow_hdr_threshold": 1.0,
		"glow_level_4": 1.0,  # Task 38: pin glow to level 4 (single mip)
		"fog_enabled": true,
		"fog_density": FOG_DENSITY,
		"fog_sky_affect": 0.35,
		"adjustment_enabled": true,  # Task 38: vignette + grading
		"adjustment_brightness": 0.98,
		"adjustment_contrast": 1.12,
		"adjustment_saturation": 1.08,
		# Not supported by the Mobile renderer.
		"ssao_enabled": false,
		"ssr_enabled": false,
		"volumetric_fog_enabled": false,
	}


## Sun configuration applied by apply_sun(): two shadow splits and a short
## cascade keep the mobile shadow pass cheap.
static func sun_settings() -> Dictionary:
	return {
		"shadow_enabled": true,
		"shadow_mode": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		"max_distance": SUN_SHADOW_DISTANCE,
		"split_1": 0.15,
		"shadow_bias": 0.02,
		"shadow_normal_bias": 1.2,
	}


## Moon light configuration (Task 38): dimmer, cooler tint.
static func moon_settings() -> Dictionary:
	return {
		"shadow_enabled": false,
		"energy": 0.15,
		"color": Color(0.7, 0.75, 0.9),
	}

## Cheap star field (Task 38): 40 small unshaded dots on upper dome.
static func _apply_stars(root: Node) -> void:
	# ponytail: fixed dots, not a real skybox; upgrade when needed
	var mm := MultiMesh.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.6
	mesh.height = 1.2
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 1.0, 0.95)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 1.0, 0.9)
	mat.emission_energy_multiplier = 2.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	mm.mesh = mesh
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = 40
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in 40:
		var theta := rng.randf_range(0.0, TAU)
		var phi := rng.randf_range(0.1, PI * 0.45)
		var r := 180.0
		var pos := Vector3(r * sin(phi) * cos(theta), r * cos(phi), r * sin(phi) * sin(theta))
		mm.set_instance_transform(i, Transform3D(Basis(), pos))
	var inst := MultiMeshInstance3D.new()
	inst.name = "Stars"
	inst.multimesh = mm
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inst.visible = false
	root.add_child(inst)


## Builds the WorldEnvironment under `root` and returns it. The sky material
## colors are set by update() from the clock.
static func apply_environment(root: Node) -> WorldEnvironment:
	var settings := environment_settings()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_curve = 0.12
	sky_material.ground_curve = 0.02
	sky_material.sun_angle_max = 20.0
	sky_material.sun_curve = 0.2
	var sky := Sky.new()
	sky.sky_material = sky_material
	# The sky is a background here, not an ambient/reflection source.
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var environment := Environment.new()
	environment.background_mode = settings["background_mode"]
	environment.sky = sky
	environment.ambient_light_source = settings["ambient_source"]
	environment.ambient_light_energy = settings["ambient_energy"]
	environment.tonemap_mode = settings["tonemap_mode"]
	environment.tonemap_exposure = settings["tonemap_exposure"]
	environment.glow_enabled = settings["glow_enabled"]
	environment.glow_intensity = settings["glow_intensity"]
	environment.glow_bloom = settings["glow_bloom"]
	environment.glow_hdr_threshold = settings["glow_hdr_threshold"]
	# Task 38: pin glow to level 4 (disable other levels for single-mip cheap glow)
	for i in range(1, 7):
		environment.set_glow_level(i, 1.0 if i == 4 else 0.0)
	environment.fog_enabled = settings["fog_enabled"]
	environment.fog_density = settings["fog_density"]
	environment.fog_sky_affect = settings["fog_sky_affect"]
	environment.fog_sun_scatter = 0.2
	# Task 38: vignette + subtle color grading
	environment.adjustment_enabled = settings["adjustment_enabled"]
	environment.adjustment_brightness = settings["adjustment_brightness"]
	environment.adjustment_contrast = settings["adjustment_contrast"]
	environment.adjustment_saturation = settings["adjustment_saturation"]
	var node := WorldEnvironment.new()
	node.name = "WorldEnvironment"
	node.environment = environment
	root.add_child(node)
	# Task 38: cheap star field (small unshaded dots, toggled at night).
	_apply_stars(root)
	return node


## Builds the shadow-casting sun under `root` and returns it.
static func apply_sun(root: Node) -> DirectionalLight3D:
	var settings := sun_settings()
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = settings["shadow_enabled"]
	sun.directional_shadow_mode = settings["shadow_mode"]
	sun.directional_shadow_max_distance = settings["max_distance"]
	sun.directional_shadow_split_1 = settings["split_1"]
	sun.shadow_bias = settings["shadow_bias"]
	sun.shadow_normal_bias = settings["shadow_normal_bias"]
	root.add_child(sun)
	return sun


## Builds the moon light under `root` and returns it (Task 38).
static func apply_moon(root: Node) -> DirectionalLight3D:
	var settings := moon_settings()
	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.shadow_enabled = settings["shadow_enabled"]
	moon.light_energy = settings["energy"]
	moon.light_color = settings["color"]
	# Small moon disc (unshaded) so the moon is visible in sky.
	var disc := MeshInstance3D.new()
	disc.name = "MoonDisc"
	var sphere := SphereMesh.new()
	sphere.radius = 3.0
	sphere.height = 6.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 0.92, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.85, 0.9, 1.0)
	mat.emission_energy_multiplier = 1.5
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sphere.material = mat
	disc.mesh = sphere
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.position = Vector3(0.0, 0.0, -200.0)  # far along light direction
	moon.add_child(disc)
	root.add_child(moon)
	return moon


## Sun pitch for an elevation: 0 at the horizon (light along -Z), -PI/2
## straight overhead at midday. Night clamps to the horizon; update() hides
## the light then.
static func sun_rotation(elevation: float) -> Vector3:
	var pitch := -PI / 2.0 * clampf(elevation, 0.0, 1.0)
	return Vector3(pitch, deg_to_rad(SUN_YAW_DEG), 0.0)


## Moon rotation: opposite the sun, visible at night (Task 38).
static func moon_rotation(elevation: float) -> Vector3:
	var sun_pitch := -PI / 2.0 * clampf(elevation, 0.0, 1.0)
	var moon_pitch := sun_pitch + PI
	return Vector3(moon_pitch, deg_to_rad(SUN_YAW_DEG + 180.0), 0.0)


## Directional light energy: full at midday, dimmer near the horizon.
static func sun_energy(elevation: float) -> float:
	return clampf(0.3 + 0.7 * elevation, 0.0, 1.0)


## Sun color: golden at the horizon, slightly warm white at midday.
static func sun_color(elevation: float) -> Color:
	# Golden hour boost: warm the midday sun slightly and enrich the horizon
	var base := Color(1.0, 0.85, 0.58).lerp(Color.WHITE, clampf(elevation, 0.0, 1.0))
	# Add a subtle golden tilt toward the horizon
	var t := clampf(elevation, 0.0, 1.0)
	return base.lerp(Color(1.0, 0.9, 0.5), t * 0.3)


## Procedural sky colors for an elevation, as [top, horizon, ground],
## derived from the same day/night palette as TimeOfDay.sky_and_ambient().
static func sky_palette(elevation: float) -> Array[Color]:
	var horizon := TimeOfDay.sky_and_ambient(elevation)[0]
	var top := horizon.darkened(0.3)
	var ground := horizon.darkened(0.55)
	return [top, horizon, ground]


## Points the sun and tints the sky, ambient and fog for an elevation.
## Null nodes are ignored, so callers can update a partially built scene.
## Task 38: dual sun/moon light, sun disc in sky, moon and stars at night.
static func update(environment_node: WorldEnvironment, sun: DirectionalLight3D,
		elevation: float, moon: DirectionalLight3D = null) -> void:
	var palette := sky_palette(elevation)
	var colors := TimeOfDay.sky_and_ambient(elevation)
	if environment_node != null and environment_node.environment != null:
		var environment := environment_node.environment
		environment.ambient_light_color = colors[1]
		environment.fog_light_color = palette[1]
		if environment.sky != null:
			var sky_material := environment.sky.sky_material as ProceduralSkyMaterial
			if sky_material != null:
				sky_material.sky_top_color = palette[0]
				sky_material.sky_horizon_color = palette[1]
				sky_material.ground_horizon_color = palette[1].darkened(0.25)
				sky_material.ground_bottom_color = palette[2]
		# Toggle stars at night.
		var stars := environment_node.get_parent().get_node_or_null("Stars") if environment_node.get_parent() != null else null
		if stars is Node3D:
			(stars as Node3D).visible = elevation < 0.0
	if sun != null:
		sun.visible = elevation >= 0.0
		sun.rotation = sun_rotation(elevation)
		sun.light_energy = sun_energy(elevation)
		sun.light_color = sun_color(elevation)
	if moon != null:
		moon.visible = elevation < 0.0
		moon.rotation = moon_rotation(elevation)
