extends SceneTree
## Headless test runner:
##   godot --headless --path . -s res://tests/run_tests.gd
## Loads every tests/*_test.gd, runs its test_* methods and exits non-zero
## when any check failed.

func _init() -> void:
	var total := 0
	var failed := 0
	var dir := DirAccess.open("res://tests")
	for f in dir.get_files():
		if not f.ends_with("_test.gd"):
			continue
		var script: Script = load("res://tests/" + f)
		var instance = script.new()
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
	print("---")
	print(total, " tests, ", failed, " failed")
	quit(1 if failed > 0 else 0)
