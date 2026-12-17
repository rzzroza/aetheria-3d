extends SceneTree
# Capture N frames of res://scenes/main.tscn to PNGs.
# Run (no --headless; needs renderer):
#   xvfb-run -a -s "-screen 0 1280x720x24" godot --path <proj> --rendering-driver vulkan -s capture.gd -- --out DIR --frames 10,60,120,240
# Defaults: --out /tmp/visual_check_shots --frames 10,60,120,240

const DEFAULT_OUT := "/tmp/visual_check_shots"
const DEFAULT_FRAMES := [10, 60, 120, 240]
const SCENE_PATH := "res://scenes/main.tscn"
const MAX_FRAME := 2000

var _out_dir := DEFAULT_OUT
var _frames: Array[int] = []

func _initialize() -> void:
	_parse_args()
	_frames.sort()
	if _frames.is_empty():
		push_error("CAPTURE: no frames requested")
		quit(2)
		return
	var mk := DirAccess.make_dir_recursive_absolute(_out_dir)
	if mk != OK and not DirAccess.dir_exists_absolute(_out_dir):
		push_error("CAPTURE: cannot create out dir %s err=%d" % [_out_dir, mk])
		quit(2)
		return

	var packed: PackedScene = load(SCENE_PATH)
	if packed == null:
		push_error("CAPTURE: failed to load %s" % SCENE_PATH)
		quit(2)
		return
	var main := packed.instantiate()
	root.add_child(main)
	print("CAPTURE: scene=%s out=%s frames=%s" % [SCENE_PATH, _out_dir, str(_frames)])

	var next_idx := 0
	var frame := 0
	var limit: int = maxi(_frames[_frames.size() - 1] + 120, MAX_FRAME)
	while next_idx < _frames.size() and frame <= limit:
		await process_frame
		frame += 1
		if frame == _frames[next_idx]:
			# one extra frame so the rendered image is settled
			await process_frame
			frame += 1
			_save_shot(frame - 1, _frames[next_idx])
			next_idx += 1
		if frame % 120 == 0:
			print("CAPTURE: tick frame=%d next=%s" % [frame, str(_frames[next_idx]) if next_idx < _frames.size() else "done"])

	if next_idx < _frames.size():
		push_error("CAPTURE: timed out at frame %d, missing %s" % [frame, str(_frames.slice(next_idx))])
		print("CAPTURE: done frames=%d saved=%d missing=%d" % [frame, next_idx, _frames.size() - next_idx])
		quit(1)
		return
	print("CAPTURE: done frames=%d saved=%d" % [frame, next_idx])
	quit(0)

func _save_shot(actual_frame: int, target_frame: int) -> void:
	var tex := root.get_texture()
	if tex == null:
		push_error("CAPTURE: null texture at frame %d" % actual_frame)
		return
	var img: Image = tex.get_image()
	if img == null:
		push_error("CAPTURE: null image at frame %d" % actual_frame)
		return
	var path := "%s/shot_%03d.png" % [_out_dir, target_frame]
	var err := img.save_png(path)
	print("CAPTURE: saved %s err=%d size=%dx%d target=%d actual=%d" % [path, err, img.get_width(), img.get_height(), target_frame, actual_frame])
	if err != OK:
		push_error("CAPTURE: save_png failed %s err=%d" % [path, err])

func _parse_args() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a: String = args[i]
		if a == "--out" and i + 1 < args.size():
			_out_dir = args[i + 1]
			i += 2
			continue
		if a == "--frames" and i + 1 < args.size():
			_frames = _parse_frames(args[i + 1])
			i += 2
			continue
		# also accept --out=... / --frames=...
		if a.begins_with("--out="):
			_out_dir = a.substr(6)
			i += 1
			continue
		if a.begins_with("--frames="):
			_frames = _parse_frames(a.substr(9))
			i += 1
			continue
		i += 1
	if _frames.is_empty():
		_frames = DEFAULT_FRAMES.duplicate()

func _parse_frames(s: String) -> Array[int]:
	var out: Array[int] = []
	for part in s.split(",", false):
		var t := part.strip_edges()
		if t.is_valid_int():
			var v := int(t)
			if v >= 0:
				out.append(v)
	return out
