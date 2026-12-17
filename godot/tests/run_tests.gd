extends SceneTree
## Headless test runner:
##   godot --headless --path . -s res://tests/run_tests.gd
## Loads every tests/*_test.gd, runs its test_* methods and exits non-zero
## when any check failed.
##
## The runner re-executes itself once (as a --child process) and scans the
## child's output for SCRIPT ERROR lines. A runtime error aborts only the test
## method it happens in, so the in-process summary alone could print a false
## PASS; the parent turns any logged SCRIPT ERROR into a non-zero exit. A test
## file that fails to parse is reported as a failed file instead of hanging.
##
## Options (after `--`): --only=<file>_test.gd runs a single test file.
## `--child` is internal.

## Scratch folder the suite writes texture-cache files to, so tests never
## touch the real user://texture_cache/v1/.
const TEST_CACHE_DIR := "user://test_texture_cache/"


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.has("--child"):
		_run_guarded(args)
		return
	var only := ""
	for arg in args:
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=")
	Textures.cache_dir = TEST_CACHE_DIR
	_clean_cache()
	var failed := _run_tests(only)
	_clean_cache()
	quit(1 if failed > 0 else 0)


## Re-runs this script in a child process (so stderr can be captured) and
## fails the run when the engine logged a SCRIPT ERROR anywhere in its output.
func _run_guarded(args: Array) -> void:
	var child_args := [
		"--headless",
		"--path", ProjectSettings.globalize_path("res://"),
		"-s", "res://tests/run_tests.gd",
		"--",
	]
	child_args.append_array(args)
	child_args.append("--child")
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), child_args, output, true)
	var text: String = output[0] if not output.is_empty() else ""
	if not text.is_empty():
		print(text.trim_suffix("\n"))
	if text.contains("SCRIPT ERROR"):
		print("---")
		print("FAIL: the engine logged SCRIPT ERROR (see above); run failed")
		quit(1)
		return
	quit(code)


## Runs every tests/*_test.gd (or just `only` when set) and returns the number
## of failed tests. A file that cannot be loaded or instantiated counts as one
## failure and the run continues with the next file.
func _run_tests(only: String) -> int:
	var total := 0
	var failed := 0
	var dir := DirAccess.open("res://tests")
	if dir == null:
		print("FAIL: cannot open res://tests")
		return 1
	for f in dir.get_files():
		if not f.ends_with("_test.gd"):
			continue
		if not only.is_empty() and f != only:
			continue
		var script: Script = load("res://tests/" + f)
		if script == null or not script.can_instantiate():
			total += 1
			failed += 1
			print("FAIL ", f, "  (script failed to load)")
			continue
		var instance = script.new()
		if instance == null or not instance is TestCase:
			total += 1
			failed += 1
			print("FAIL ", f, "  (not an instantiable TestCase)")
			continue
		if instance.has_method("before_all"):
			instance.before_all()
		for m in instance.get_method_list():
			if not m.name.begins_with("test_"):
				continue
			total += 1
			instance.failures.clear()
			instance.call(m.name)
			if instance.failures.is_empty():
				print("PASS ", m.name, "  (", f, ")")
			else:
				failed += 1
				print("FAIL ", m.name, "  (", f, ")")
				for msg in instance.failures:
					print("     ", msg)
		if instance.has_method("after_all"):
			instance.after_all()
	print("---")
	print(total, " tests, ", failed, " failed")
	return failed


## Empties the scratch texture cache (a no-op before it exists).
func _clean_cache() -> void:
	var dir := DirAccess.open(Textures.cache_dir)
	if dir == null:
		return
	for file in dir.get_files():
		dir.remove(file)
