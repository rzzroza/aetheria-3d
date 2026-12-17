extends SceneTree
# Analyze captured PNGs for "not black / not flat / not frozen" signals.
# Run:
#   godot --headless -s analyze.gd -- <dir> [--expect-diff]
# Exits 0 on PASS, 1 on FAIL.
# "Vision-free" check: numbers, not looks.

const W := 64
const H := 36
const BLACK_MEAN := 0.03        # mean luminance (0-1) below this = near-black
const FLAT_VAR := 1.0           # variance of luma(0-255) below this = flat
const SAME_DIFF := 0.01         # mean abs RGB diff (0-1) below this = identical

var _dir := ""
var _expect_diff := true        # consecutive shots should differ

func _initialize() -> void:
	_parse_args()
	if _dir == "":
		printerr("ANALYZE: usage: godot --headless -s analyze.gd -- <dir>")
		quit(2)
		return
	if not DirAccess.dir_exists_absolute(_dir):
		printerr("ANALYZE: dir not found: %s" % _dir)
		quit(2)
		return

	var files := _list_pngs(_dir)
	if files.is_empty():
		printerr("ANALYZE: no png files in %s" % _dir)
		quit(2)
		return

	print("ANALYZE: dir=%s files=%d expect_diff=%s" % [_dir, files.size(), str(_expect_diff)])
	print("")
	print("%-24s %8s %10s %10s %8s %10s" % ["file", "mean", "var255", "std255", "colors", "diff_prev"])
	print("%-24s %8s %10s %10s %8s %10s" % ["----", "----", "------", "------", "------", "---------"])

	var failed := 0
	var prev_pixels: Array = []
	var prev_name := ""
	for f: String in files:
		var path := _dir.path_join(f)
		var img := Image.load_from_file(path)
		if img == null:
			print("%-24s %8s %10s %10s %8s %10s  FAIL(load)" % [f, "-", "-", "-", "-", "-"])
			failed += 1
			prev_pixels = []
			prev_name = f
			continue
		img.convert(Image.FORMAT_RGB8)
		img.resize(W, H, Image.INTERPOLATE_BILINEAR)
		var stats := _stats(img)
		var diff_str := "-"
		var diff_val := -1.0
		if not prev_pixels.is_empty():
			diff_val = _mean_abs_diff(prev_pixels, img)
			diff_str = "%.4f" % diff_val
		var reasons: Array[String] = []
		if stats.mean < BLACK_MEAN:
			reasons.append("black(mean<%.2f)" % BLACK_MEAN)
		if stats.variance < FLAT_VAR:
			reasons.append("flat(var<%.1f)" % FLAT_VAR)
		if diff_val >= 0.0 and _expect_diff and diff_val < SAME_DIFF:
			if _frames_differ(prev_name, f):
				reasons.append("frozen(diff<%.3f)" % SAME_DIFF)
		var status := "OK" if reasons.is_empty() else "FAIL(%s)" % ",".join(reasons)
		if not reasons.is_empty():
			failed += 1
		print("%-24s %8.4f %10.2f %10.2f %8d %10s  %s" % [f, stats.mean, stats.variance, sqrt(stats.variance), stats.unique_colors, diff_str, status])
		prev_pixels = _pixels(img)
		prev_name = f

	print("")
	print("ANALYZE: checked=%d failed=%d thresholds: mean>%.2f var>%.1f diff>%.3f" % [files.size(), failed, BLACK_MEAN, FLAT_VAR, SAME_DIFF])
	if failed > 0:
		print("ANALYZE: FAIL")
		quit(1)
	else:
		print("ANALYZE: PASS")
		quit(0)

func _parse_args() -> void:
	var args := OS.get_cmdline_user_args()
	for a: String in args:
		if a == "--no-expect-diff":
			_expect_diff = false
		elif a == "--expect-diff":
			_expect_diff = true
		elif not a.begins_with("-"):
			_dir = a
	# also accept positional as first non-flag
	if _dir == "" and args.size() > 0:
		for a: String in args:
			if not a.begins_with("-"):
				_dir = a
				break

func _list_pngs(dir: String) -> Array[String]:
	var out: Array[String] = []
	var da := DirAccess.open(dir)
	if da == null:
		return out
	da.list_dir_begin()
	var name := da.get_next()
	while name != "":
		if not da.current_is_dir() and name.to_lower().ends_with(".png"):
			out.append(name)
		name = da.get_next()
	da.list_dir_end()
	out.sort()
	return out

func _stats(img: Image) -> Dictionary:
	var n := img.get_width() * img.get_height()
	var sum := 0.0
	var sumsq := 0.0
	var seen := {}
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)
			var l := 0.2126 * c.r * 255.0 + 0.7152 * c.g * 255.0 + 0.0722 * c.b * 255.0
			sum += l
			sumsq += l * l
			var key := (int(c.r * 255.0) << 16) | (int(c.g * 255.0) << 8) | int(c.b * 255.0)
			seen[key] = true
	var mean255 := sum / float(n)
	var variance := (sumsq / float(n)) - (mean255 * mean255)
	if variance < 0.0:
		variance = 0.0
	return {
		"mean": mean255 / 255.0,
		"variance": variance,
		"unique_colors": seen.size(),
	}

func _pixels(img: Image) -> Array:
	var out: Array = []
	out.resize(img.get_width() * img.get_height())
	var i := 0
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			out[i] = img.get_pixel(x, y)
			i += 1
	return out

func _mean_abs_diff(prev: Array, img: Image) -> float:
	var n := img.get_width() * img.get_height()
	if prev.size() != n:
		return 1.0
	var total := 0.0
	var i := 0
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)
			var p: Color = prev[i]
			total += absf(c.r - p.r) + absf(c.g - p.g) + absf(c.b - p.b)
			i += 1
	return total / float(n * 3)

func _frames_differ(name_a: String, name_b: String) -> bool:
	# Extract frame number from names like shot_010.png; different numbers => should differ.
	var fa := _frame_num(name_a)
	var fb := _frame_num(name_b)
	if fa < 0 or fb < 0:
		return true
	return fa != fb

func _frame_num(name: String) -> int:
	var base := name.get_basename()
	# take trailing digits
	var digits := ""
	for i in range(base.length() - 1, -1, -1):
		var ch := base.substr(i, 1)
		if ch >= "0" and ch <= "9":
			digits = ch + digits
		elif digits != "":
			break
	if digits == "":
		return -1
	return int(digits)
