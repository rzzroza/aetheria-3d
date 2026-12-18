extends TestCase
## Live bridge tests (Task 50): pure relay-line parser for every event kind,
## malformed lines ignored, bounded queue dropping the oldest entry, capped
## exponential backoff and the disabled-by-default status machine.
## live_bridge.gd is loaded dynamically so a missing class fails these checks
## instead of breaking the runner.

const BRIDGE_PATH := "res://scripts/live_bridge.gd"


func _script() -> Script:
	return load(BRIDGE_PATH)


func _bridge():
	var script := _script()
	if script == null:
		return null
	return script.new()


func _status(bridge, name: String) -> int:
	return bridge.get_script().get_script_constant_map()["Status"][name]


func test_starts_disabled_and_poll_is_a_no_op() -> void:
	var bridge = _bridge()
	check(bridge != null, "live_bridge.gd must load")
	if bridge == null:
		return
	check_eq(bridge.status, _status(bridge, "DISABLED"), "bridge starts disabled")
	bridge.poll(1.0)
	check_eq(bridge.status, _status(bridge, "DISABLED"), "polling a disabled bridge changes nothing")
	check(bridge.queue.is_empty(), "disabled bridge queues nothing")
	bridge.enable()
	check_eq(bridge.status, _status(bridge, "CONNECTING"), "enable() starts connecting")
	bridge.disable()
	check_eq(bridge.status, _status(bridge, "DISABLED"), "disable() returns to disabled")
	check(bridge.queue.is_empty(), "no events without a socket")


func test_parse_every_event_kind() -> void:
	var script := _script()
	check(script != null, "live_bridge.gd must load")
	if script == null:
		return
	for kind in ["comment", "gift", "like", "follow", "share", "join"]:
		var line := JSON.stringify({"kind": kind, "user": "budi", "text": "halo " + kind, "gift_count": 3})
		var event: Dictionary = script.parse_line(line)
		check_eq(event.get("kind"), kind, "kind parsed for " + kind)
		check_eq(event.get("user"), "budi", "user parsed for " + kind)
		check_eq(event.get("text"), "halo " + kind, "text parsed for " + kind)
		check_eq(event.get("gift_count"), 3, "gift_count parsed for " + kind)


func test_missing_fields_get_defaults() -> void:
	var script := _script()
	check(script != null, "live_bridge.gd must load")
	if script == null:
		return
	var event: Dictionary = script.parse_line('{"kind":"join"}')
	check_eq(event.get("user"), "", "missing user defaults to empty")
	check_eq(event.get("text"), "", "missing text defaults to empty")
	check_eq(event.get("gift_count"), 0, "missing gift_count defaults to zero")
	event = script.parse_line('{"kind":"gift","gift_count":5.0}')
	check_eq(event.get("gift_count"), 5, "float gift_count becomes an int")
	event = script.parse_line('{"kind":"gift","gift_count":"abc"}')
	check_eq(event.get("gift_count"), 0, "non-numeric gift_count defaults to zero")
	event = script.parse_line('{"kind":"gift","gift_count":[1]}')
	check_eq(event.get("gift_count"), 0, "array gift_count defaults to zero")


func test_malformed_lines_ignored() -> void:
	var script := _script()
	check(script != null, "live_bridge.gd must load")
	if script == null:
		return
	for line in ["", "   ", "not json", "[1,2,3]", "null", '{"kind":"bogus"}', '{"user":"x"}']:
		check_eq(script.parse_line(line), {}, "ignored: " + line)


func test_queue_cap_drops_oldest() -> void:
	var bridge = _bridge()
	check(bridge != null, "live_bridge.gd must load")
	if bridge == null:
		return
	var cap: int = bridge.MAX_QUEUE
	var extra := 6
	for i in range(cap + extra):
		bridge.push_line(JSON.stringify({"kind": "comment", "user": "u%d" % i}))
	check_eq(bridge.queue.size(), cap, "queue is capped")
	check_eq(bridge.queue[0]["user"], "u%d" % extra, "oldest events dropped first")
	check_eq(bridge.queue[cap - 1]["user"], "u%d" % (cap + extra - 1), "newest event kept")
	bridge.push_line("garbage")
	check_eq(bridge.queue.size(), cap, "malformed lines do not enter the queue")
	var events: Array = bridge.drain()
	check_eq(events.size(), cap, "drain returns every queued event")
	check(bridge.queue.is_empty(), "drain empties the queue")


func test_backoff_doubles_then_caps() -> void:
	var script := _script()
	check(script != null, "live_bridge.gd must load")
	if script == null:
		return
	var base: float = script.backoff_delay(0)
	check(base > 0.0, "base delay is positive")
	check_almost(base * 2.0, script.backoff_delay(1), 0.001, "backoff doubles per attempt")
	check_almost(base * 4.0, script.backoff_delay(2), 0.001, "backoff keeps doubling")
	check_almost(10.0, script.backoff_delay(100), 0.001, "backoff caps at 10 s")
	check_almost(base, script.backoff_delay(-3), 0.001, "negative attempt clamps to the base delay")
