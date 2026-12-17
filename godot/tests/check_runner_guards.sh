#!/usr/bin/env bash
# Runnable check for the run_tests.gd guards (kept out of the suite itself):
#   - a test file with a parse error must fail fast instead of hanging
#   - a test that hits a runtime SCRIPT ERROR must fail the run, even though
#     the in-process summary would print a false PASS
# Usage: [GODOT=/path/to/godot] bash tests/check_runner_guards.sh
set -u
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
LOG="$(mktemp)"
PARSE="zz_runner_guard_parse_test.gd"
RUNTIME="zz_runner_guard_runtime_test.gd"
cleanup() { rm -f "$LOG" "tests/$PARSE" "tests/$RUNTIME" "tests/$PARSE.uid" "tests/$RUNTIME.uid"; }
trap cleanup EXIT

# expect_failure <label> <fixture file name> <fixture source>
expect_failure() {
	local label="$1" file="$2" source="$3"
	printf '%s\n' "$source" > "tests/$file"
	timeout 120 "$GODOT" --headless --path . -s res://tests/run_tests.gd -- "--only=$file" > "$LOG" 2>&1
	local status=$?
	if [ "$status" -eq 124 ]; then
		echo "FAIL: runner hung on $label"
		tail -n 20 "$LOG"
		exit 1
	fi
	if [ "$status" -eq 0 ]; then
		echo "FAIL: runner exited 0 on $label (expected a failing exit)"
		tail -n 20 "$LOG"
		exit 1
	fi
	echo "OK: $label exits $status"
}

expect_failure "parse error" "$PARSE" 'extends TestCase
func test_broken() -> void:
	this is not gdscript'

expect_failure "runtime SCRIPT ERROR" "$RUNTIME" 'extends TestCase
func test_runtime_error() -> void:
	var n = null
	n.foo()'
