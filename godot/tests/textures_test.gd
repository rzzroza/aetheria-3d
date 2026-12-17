extends TestCase
## HD texture set tests (Task 30): every accessor returns a texture, a missing
## PNG falls back to the procedural painter, the procedural images are HD,
## varied and tile seamlessly, and the terrain material references its
## texture.

## Every texture name, matching its PNG stem in res://assets/textures/.
const NAMES := ["terrain_grass", "bark", "rock", "leaves", "ui_panel"]

## Pixel stride used when measuring variation and seams.
const STEP := 4


## The public accessor for a texture name.
func _accessor(name: String) -> Texture2D:
	match name:
		"terrain_grass":
			return Textures.terrain_albedo()
		"bark":
			return Textures.bark()
		"rock":
			return Textures.rock()
		"leaves":
			return Textures.leaves()
		_:
			return Textures.ui_panel()


## Mean absolute RGB difference between two colors.
func _diff(a: Color, b: Color) -> float:
	return (absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)) / 3.0


func test_every_accessor_returns_texture() -> void:
	check(Textures.terrain_albedo() != null, "terrain_albedo() returned null")
	check(Textures.bark() != null, "bark() returned null")
	check(Textures.rock() != null, "rock() returned null")
	check(Textures.leaves() != null, "leaves() returned null")
	check(Textures.ui_panel() != null, "ui_panel() returned null")


func test_fallback_when_png_missing() -> void:
	# No generated PNGs exist yet: each accessor must still serve a texture
	# (the user:// cache or a fresh paint), never null.
	for name in NAMES:
		if FileAccess.file_exists(Textures.DIR + name + ".png"):
			continue
		check(Textures.procedural_texture(name) != null, "no procedural fallback for " + name)
		check(_accessor(name) != null, "%s returned null with no PNG" % name)


func test_disk_cache_written_then_read_back() -> void:
	# A real generated PNG takes priority over the cache, so only exercise
	# the cache path when none was dropped in. The runner points cache_dir at
	# a scratch dir for the whole suite, so the real user:// cache is untouched.
	if FileAccess.file_exists(Textures.DIR + "bark.png"):
		return
	_remove_cache_files()
	Textures._cache.clear()
	var first := Textures.bark()
	check(first != null, "first access returns a texture")
	var cached_path: String = Textures.cache_dir + "bark.png"
	check(FileAccess.file_exists(cached_path), "first access must write the disk cache")
	# The write is atomic: the PNG is renamed into place, nothing else remains.
	for file in _cache_files():
		check(not file.ends_with(".tmp"), "cache write left a temp file: " + file)
	# Recolour the cached file: a cache hit has to serve these pixels.
	var marker := Image.create(Textures.SIZE, Textures.SIZE, false, Image.FORMAT_RGBA8)
	marker.fill(Color(1.0, 0.0, 0.0))
	marker.save_png(cached_path)
	Textures._cache.clear()
	var second := Textures.bark()
	check(second != null, "second access returns a texture")
	if second != null:
		check_almost(second.get_image().get_pixel(0, 0).r, 1.0, 1e-6,
				"second access must read the disk cache, not repaint")
	_remove_cache_files()


func test_cache_ignores_wrong_size_png() -> void:
	# A stale or hand-edited cache file of the wrong size must be ignored and
	# repainted (then overwritten), never served as a broken texture.
	_remove_cache_files()
	DirAccess.make_dir_recursive_absolute(Textures.cache_dir)
	var bad := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	bad.fill(Color(1.0, 0.0, 0.0))
	check_eq(bad.save_png(Textures.cache_dir + "leaves.png"), OK, "fixture PNG saved")
	Textures._cache.clear()
	var texture := Textures.leaves()
	check(texture != null, "leaves() falls back to painting")
	if texture != null:
		check_eq(texture.get_width(), Textures.SIZE, "wrong-size cache must not be served")
		check_eq(texture.get_height(), Textures.SIZE, "wrong-size cache must not be served")
	_remove_cache_files()


func test_speckles_wrap_across_the_seam() -> void:
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(Color.BLACK)
	Textures._set_fleck(image, 3, 1, Color.RED)
	check_eq(image.get_pixel(3, 1), Color.RED, "fleck on the right edge")
	check_eq(image.get_pixel(0, 1), Color.RED, "fleck must continue on the left edge")
	Textures._set_fleck(image, 2, 3, Color.RED)
	check_eq(image.get_pixel(2, 3), Color.RED, "fleck on the bottom edge")
	check_eq(image.get_pixel(2, 0), Color.RED, "fleck must continue on the top edge")


func test_unknown_texture_name_is_loud() -> void:
	# Unknown names get an obvious magenta placeholder, never a usable panel;
	# the push_error it logs is expected in the harness output.
	var texture := Textures.procedural_texture("no_such_texture")
	check(texture != null, "unknown name still returns a placeholder texture")
	if texture == null:
		return
	check_eq(texture.get_width(), Textures.SIZE, "placeholder width")
	check_eq(texture.get_image().get_pixel(0, 0), Color.MAGENTA, "placeholder must be magenta")


## File names in the test cache dir (empty when it does not exist).
func _cache_files() -> Array:
	var dir := DirAccess.open(Textures.cache_dir)
	if dir == null:
		return []
	return dir.get_files()


## Deletes every file in the test cache dir (no-op when it does not exist).
func _remove_cache_files() -> void:
	var dir := DirAccess.open(Textures.cache_dir)
	if dir == null:
		return
	for file in dir.get_files():
		dir.remove(file)


func test_procedural_textures_are_hd() -> void:
	for name in NAMES:
		var texture := Textures.procedural_texture(name)
		check(texture != null, "procedural_texture(%s) is null" % name)
		if texture == null:
			continue
		var image := texture.get_image()
		check(image.get_width() >= Textures.SIZE, "%s is %d wide, expected >= %d" % [name, image.get_width(), Textures.SIZE])
		check(image.get_height() >= Textures.SIZE, "%s is %d tall, expected >= %d" % [name, image.get_height(), Textures.SIZE])


func test_procedural_textures_are_varied() -> void:
	for name in NAMES:
		var texture := Textures.procedural_texture(name)
		check(texture != null, "procedural_texture(%s) is null" % name)
		if texture == null:
			continue
		var image := texture.get_image()
		var colors := {}
		for y in range(0, image.get_height(), STEP):
			for x in range(0, image.get_width(), STEP):
				colors[image.get_pixel(x, y).to_rgba32()] = true
		check(colors.size() > 16, "%s is nearly flat: %d colors" % [name, colors.size()])


func test_procedural_textures_tile_seamlessly() -> void:
	for name in NAMES:
		var texture := Textures.procedural_texture(name)
		check(texture != null, "procedural_texture(%s) is null" % name)
		if texture == null:
			continue
		var image := texture.get_image()
		var w := image.get_width()
		var h := image.get_height()
		var column := 0.0
		var row := 0.0
		var samples := 0
		for y in range(0, h, STEP):
			column += _diff(image.get_pixel(0, y), image.get_pixel(w - 1, y))
			samples += 1
		for x in range(0, w, STEP):
			row += _diff(image.get_pixel(x, 0), image.get_pixel(x, h - 1))
		var mean := (column + row) / (2.0 * samples)
		check(mean < 0.1, "%s has a visible seam: mean edge difference %f" % [name, mean])


func test_terrain_material_references_texture() -> void:
	var parent := Node3D.new()
	var instance := World.build_terrain(parent)
	var mesh := instance.mesh as ArrayMesh
	check(mesh != null, "terrain mesh is not an ArrayMesh")
	if mesh != null:
		var material := mesh.surface_get_material(0) as StandardMaterial3D
		check(material != null, "terrain material is not a StandardMaterial3D")
		if material != null:
			check_eq(material.albedo_texture, Textures.terrain_albedo(),
					"terrain material must reference the HD terrain texture")
	parent.free()
