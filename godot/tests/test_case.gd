class_name TestCase
extends RefCounted
## Base class for headless tests. A test method is any `test_*` function;
## the runner clears `failures` before each one and reports it as failed
## when anything was recorded.

var failures: Array[String] = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)


func check_eq(a, b, msg: String) -> void:
	if a != b:
		failures.append("%s (expected %s, got %s)" % [msg, b, a])


func check_almost(a: float, b: float, tol: float, msg: String) -> void:
	if absf(a - b) > tol:
		failures.append("%s (expected %f +/- %f, got %f)" % [msg, b, tol, a])
