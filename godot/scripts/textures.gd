class_name Textures
extends RefCounted
## HD texture set with a loader-first design: every accessor loads a real
## generated PNG from res://assets/textures/ when one exists, then a PNG
## cached in user:// from an earlier launch, and only otherwise paints a
## high-quality seamless texture in code and writes it to that cache.
## Results are cached in memory for the whole run, so each texture is built
## at most once per process and at most once per install.
##
## The procedural painters use tileable multi-octave value noise: each
## octave's lattice wraps at the texture edge, so every texture repeats
## without a seam. Noise rows are generated in one pass per row (row
## constants are computed once per octave); a 512x512 paint takes about a
## second in GDScript, which is why the result is cached on disk.


## Folder the generated PNGs live in (empty until real assets are dropped in).
const DIR := "res://assets/textures/"

## Edge length of the procedural fallbacks, in pixels. 512 keeps the paint
## time small while staying 8x the old 64x64 procedural map.
const SIZE := 512

## Where painted fallbacks are cached between launches. The version segment
## lets a future painter change invalidate old files by bumping it.
static var cache_dir := "user://texture_cache/v1/"

static var _cache: Dictionary = {}


## Terrain ground albedo from HD CC0 PBR set, falling back to procedural.
static func terrain_albedo() -> Texture2D:
	return _texture_hd("grass_ground_diff_1k", "terrain_grass")

## Terrain normal map from HD CC0 PBR set.
static func terrain_normal() -> Texture2D:
	return _texture_hd("grass_ground_nor_gl_1k", "terrain_grass")

## Terrain roughness from HD CC0 PBR set.
static func terrain_roughness() -> Texture2D:
	return _texture_hd("grass_ground_rough_1k", "terrain_grass")


## Tree bark.
static func bark() -> Texture2D:
	return _texture("bark")


## Grey stone.
static func rock() -> Texture2D:
	return _texture("rock")


## Foliage for canopies and bushes.
static func leaves() -> Texture2D:
	return _texture("leaves")


## Dark panel background for the craft panel.
static func ui_panel() -> Texture2D:
	return _texture("ui_panel")


## The procedural fallback for `name`, ignoring the PNG folder.
static func procedural_texture(name: String) -> Texture2D:
	var key := "procedural:" + name
	if _cache.has(key):
		return _cache[key]
	var image := _paint(name)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_cache[key] = texture
	return texture

## Load a texture from the HD CC0 PBR vault directory; when the file is
## missing, fall back to the procedural painter for `fallback_name`.
static func _texture_hd(name: String, fallback_name: String = "") -> Texture2D:
	var key := "hd:" + name
	if _cache.has(key):
		return _cache[key]
	var texture := _load_png("res://assets/textures/hd/" + name + ".jpg")
	if texture == null:
		texture = procedural_texture(fallback_name if not fallback_name.is_empty() else name)
	_cache[key] = texture
	return texture


## PNG from res:// first, then the user:// cache, then paint and cache.
static func _texture(name: String) -> Texture2D:
	if _cache.has(name):
		return _cache[name]
	var texture := _load_png(DIR + name + ".png")
	if texture == null:
		texture = _load_cached(name)
	if texture == null:
		texture = procedural_texture(name)
		_save_cached(name, texture.get_image())
	_cache[name] = texture
	return texture


## Loads res://assets/textures/<name>.png, or null when it is not there.
static func _load_png(path: String) -> Texture2D:
	if not FileAccess.file_exists(path):
		return null
	return load(path) as Texture2D


## Loads the user:// cache copy, or null when this is the first launch or the
## file is unusable (undecodable, or not the SIZE the painters produce).
## user:// files are not imported by Godot, so the PNG is decoded directly.
static func _load_cached(name: String) -> Texture2D:
	var path := cache_dir + name + ".png"
	if not FileAccess.file_exists(path):
		return null
	var image := Image.load_from_file(path)
	if image == null:
		return null
	if image.get_width() != SIZE or image.get_height() != SIZE:
		push_warning("texture cache %s ignored: %dx%d, expected %dx%d" % [
			path, image.get_width(), image.get_height(), SIZE, SIZE])
		return null
	if image.get_format() != Image.FORMAT_RGBA8:
		# A hand-dropped PNG can decode as another format; mipmap generation
		# and the material assume RGBA8.
		image.convert(Image.FORMAT_RGBA8)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## Writes a painted fallback to the user:// cache for the next launch. The PNG
## is written to a temp file and renamed into place, so a crash mid-write can
## never leave a half-written cache file. Failures only warn: the cache is an
## optimization and the freshly painted texture is already in memory.
static func _save_cached(name: String, image: Image) -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(cache_dir)
	if dir_error != OK:
		push_warning("texture cache dir %s unavailable: %s" % [cache_dir, error_string(dir_error)])
		return
	var final_path := cache_dir + name + ".png"
	var tmp_path := "%s%d.tmp" % [final_path, OS.get_process_id()]
	var save_error := image.save_png(tmp_path)
	if save_error != OK:
		push_warning("texture cache write %s failed: %s" % [tmp_path, error_string(save_error)])
		return
	var rename_error := DirAccess.rename_absolute(tmp_path, final_path)
	if rename_error != OK:
		push_warning("texture cache rename %s -> %s failed: %s" % [
			tmp_path, final_path, error_string(rename_error)])
		DirAccess.remove_absolute(tmp_path)


# ---------------------------------------------------------------------------
# Procedural painters
# ---------------------------------------------------------------------------

## Paints the fallback for `name`. An unknown name is a programming error:
## log it and return an obvious magenta placeholder instead of a usable panel.
static func _paint(name: String) -> Image:
	match name:
		"terrain_grass":
			return _paint_terrain()
		"bark":
			return _paint_bark()
		"rock":
			return _paint_rock()
		"leaves":
			return _paint_leaves()
		"ui_panel":
			return _paint_ui_panel()
		_:
			push_error("Textures._paint: unknown texture '%s'" % name)
			return _paint_missing()


## Obvious placeholder for an unknown texture name: flat magenta.
static func _paint_missing() -> Image:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color.MAGENTA)
	return image


## Sets a speckle at (x, y) and, on the texture edge, its continuation on the
## opposite edge: a fleck that lands on the seam keeps going when tiled.
static func _set_fleck(image: Image, x: int, y: int, color: Color) -> void:
	var size := image.get_width()
	image.set_pixel(x, y, color)
	if x == size - 1:
		image.set_pixel(0, y, color)
	if y == size - 1:
		image.set_pixel(x, 0, color)


## Terrain ground: grass base, dirt patches, dark clumps and bright flecks.
static func _paint_terrain() -> Image:
	var size := SIZE
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var grass := Color(0.30, 0.46, 0.20)
	var light := Color(0.50, 0.64, 0.32)
	var dirt := Color(0.42, 0.31, 0.20)
	var dark := Color(0.16, 0.29, 0.13)
	var blades := _fbm_grids(8, 8, 4)
	var patches := _fbm_grids(3, 3, 3)
	var patch_shift := int(0.37 * size)
	for y in size:
		var v := float(y) / size
		var blade_row := _fbm_row(blades, 8, 8, v, size)
		var patch_row := _fbm_row(patches, 3, 3, v + 0.19, size)
		for x in size:
			var n := blade_row[x]
			var patch := patch_row[(x + patch_shift) % size]
			var c := grass.lerp(light, clampf(n * 1.6 - 0.3, 0.0, 1.0))
			c = c.lerp(dark, clampf((0.5 - n) * 1.8, 0.0, 0.55))
			c = c.lerp(dirt, smoothstep(0.55, 0.78, patch) * 0.8)
			if _hash(x, y) > 0.996:
				_set_fleck(image, x, y, c.lerp(Color(0.85, 0.82, 0.48), 0.55))
			else:
				image.set_pixel(x, y, c)
	return image


## Bark: vertical ridges with dark grooves and fine grain.
static func _paint_bark() -> Image:
	var size := SIZE
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var groove := Color(0.14, 0.09, 0.05)
	var base := Color(0.33, 0.23, 0.15)
	var light := Color(0.55, 0.40, 0.25)
	var ridges := _fbm_grids(10, 3, 4)
	var grain := _fbm_grids(32, 32, 3)
	for y in size:
		var v := float(y) / size
		var ridge_row := _fbm_row(ridges, 10, 3, v, size)
		var grain_row := _fbm_row(grain, 32, 32, v, size)
		for x in size:
			var r := ridge_row[x]
			var c := base.lerp(light, smoothstep(0.45, 0.75, r))
			c = c.lerp(groove, 1.0 - smoothstep(0.2, 0.45, r))
			c = c.lerp(light, grain_row[x] * 0.18)
			image.set_pixel(x, y, c)
	return image


## Stone: mottled grey granite with cracks and mineral speckles.
static func _paint_rock() -> Image:
	var size := SIZE
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var dark := Color(0.20, 0.20, 0.21)
	var base := Color(0.42, 0.42, 0.43)
	var light := Color(0.64, 0.63, 0.60)
	var veins := _fbm_grids(4, 4, 4)
	var detail := _fbm_grids(24, 24, 3)
	for y in size:
		var v := float(y) / size
		var vein_row := _fbm_row(veins, 4, 4, v, size)
		var detail_row := _fbm_row(detail, 24, 24, v, size)
		for x in size:
			var n := vein_row[x]
			var d := detail_row[x]
			var c := base.lerp(light, smoothstep(0.5, 0.8, n))
			var crack := 1.0 - smoothstep(0.0, 0.06, absf(n - 0.5))
			c = c.lerp(dark, crack * 0.8)
			c = c.lerp(light, d * 0.2)
			if _hash(x, y) > 0.99:
				_set_fleck(image, x, y, c.lerp(light, 0.5))
			else:
				image.set_pixel(x, y, c)
	return image


## Foliage: layered leaf clumps from dark gaps to bright lit tips.
static func _paint_leaves() -> Image:
	var size := SIZE
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var gap := Color(0.05, 0.13, 0.04)
	var mid := Color(0.18, 0.38, 0.12)
	var light := Color(0.45, 0.65, 0.22)
	var clumps := _fbm_grids(6, 6, 4)
	var veins := _fbm_grids(20, 20, 3)
	for y in size:
		var v := float(y) / size
		var clump_row := _fbm_row(clumps, 6, 6, v, size)
		var vein_row := _fbm_row(veins, 20, 20, v, size)
		for x in size:
			var n := clump_row[x]
			var c := gap.lerp(mid, smoothstep(0.3, 0.55, n))
			c = c.lerp(light, smoothstep(0.55, 0.85, n * 0.65 + vein_row[x] * 0.35))
			image.set_pixel(x, y, c)
	return image


## Panel: near-black navy with a faint grain, low contrast on purpose.
static func _paint_ui_panel() -> Image:
	var size := SIZE
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var base := Color(0.05, 0.05, 0.09)
	var grain := _fbm_grids(32, 32, 3)
	var sheen := _fbm_grids(4, 4, 2)
	for y in size:
		var v := float(y) / size
		var grain_row := _fbm_row(grain, 32, 32, v, size)
		var sheen_row := _fbm_row(sheen, 4, 4, v, size)
		for x in size:
			var g := grain_row[x] - 0.5
			var c := base
			c.r = clampf(c.r + g * 0.03, 0.0, 1.0)
			c.g = clampf(c.g + g * 0.03, 0.0, 1.0)
			c.b = clampf(c.b + g * 0.04 + sheen_row[x] * 0.02, 0.0, 1.0)
			image.set_pixel(x, y, c)
	return image


# ---------------------------------------------------------------------------
# Seamless noise
# ---------------------------------------------------------------------------

## Deterministic 32-bit hash of a lattice point, in [0, 1]. Wraps after
## every step so it stays identical on every platform.
static func _hash(x: int, y: int) -> float:
	var h := ((x & 0xFFFFFFFF) * 374761393 + (y & 0xFFFFFFFF) * 668265263) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	return float((h ^ (h >> 16)) & 0xFFFF) / 65535.0


## One octave of seamless noise as a wrapped px x py lattice.
static func _lattice(px: int, py: int) -> PackedFloat32Array:
	var grid := PackedFloat32Array()
	grid.resize(px * py)
	for y in py:
		for x in px:
			grid[y * px + x] = _hash(x, y)
	return grid


## Octave lattices of a seamless fbm field, coarsest first.
static func _fbm_grids(px: int, py: int, octaves: int) -> Array:
	var grids: Array = []
	for o in octaves:
		grids.append(_lattice(px << o, py << o))
	return grids


## One row of seamless fbm: samples every octave at u = x / size across the
## row, wrapping the lattice at the texture edge.
static func _fbm_row(grids: Array, px: int, py: int, v: float, size: int) -> PackedFloat32Array:
	var row := PackedFloat32Array()
	row.resize(size)
	row.fill(0.0)
	var weight := 0.0
	var amplitude := 1.0
	for o in grids.size():
		var gx := px << o
		var gy := py << o
		var grid: PackedFloat32Array = grids[o]
		var fy := v * gy
		var yi := floorf(fy)
		var yf := fy - yi
		var sy := yf * yf * (3.0 - 2.0 * yf)
		var y0 := int(yi) % gy
		if y0 < 0:
			y0 += gy
		var y1 := y0 + 1
		if y1 == gy:
			y1 = 0
		var base0 := y0 * gx
		var base1 := y1 * gx
		var step := float(gx) / size
		var fx := 0.0
		for x in size:
			var xi := int(fx)
			var xf := fx - xi
			var sx := xf * xf * (3.0 - 2.0 * xf)
			var x0 := xi
			if x0 >= gx:
				x0 = 0
			var x1 := x0 + 1
			if x1 == gx:
				x1 = 0
			var a := grid[base0 + x0]
			var b := grid[base0 + x1]
			var c := grid[base1 + x0]
			var d := grid[base1 + x1]
			row[x] += lerpf(lerpf(a, b, sx), lerpf(c, d, sx), sy) * amplitude
			fx += step
		weight += amplitude
		amplitude *= 0.5
	for x in size:
		row[x] /= weight
	return row
