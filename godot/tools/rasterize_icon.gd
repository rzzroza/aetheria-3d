extends SceneTree
## Rasterizes icon.svg into the committed launcher/store PNGs. Run headless:
##   godot --headless --path godot -s res://tools/rasterize_icon.gd
## The SVG is re-rendered at each target size (load_svg_from_string scale)
## instead of upscaling an imported 128 px texture, so the PNGs stay crisp.

const SVG_PATH := "res://icon.svg"
## viewBox size of icon.svg; the scale factor is target / BASE.
const BASE_SIZE := 128.0
const OUTPUTS := {
	"res://icon_192.png": 192,
	"res://icon_432.png": 432,
}


func _init() -> void:
	var svg := FileAccess.get_file_as_string(SVG_PATH)
	if svg.is_empty():
		push_error("cannot read %s" % SVG_PATH)
		quit(1)
		return
	for path in OUTPUTS:
		var size: int = OUTPUTS[path]
		var image := Image.new()
		var err := image.load_svg_from_string(svg, float(size) / BASE_SIZE)
		if err != OK:
			push_error("rasterizing %s failed: %s" % [path, error_string(err)])
			quit(1)
			return
		image.resize(size, size, Image.INTERPOLATE_LANCZOS)
		err = image.save_png(path)
		if err != OK:
			push_error("saving %s failed: %s" % [path, error_string(err)])
			quit(1)
			return
		print("%s (%dx%d)" % [path, size, size])
	quit()
