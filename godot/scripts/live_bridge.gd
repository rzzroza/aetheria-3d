class_name LiveBridge
extends RefCounted
## WebSocket client for the TikTok relay (tools/tiktok_relay/relay.py).
## Disabled until enable(); the caller drives poll(dt) every frame - no
## _process, no autoload - so it is testable without a SceneTree. Never
## blocks the frame: the socket is non-blocking and the queue is bounded,
## dropping the oldest event when the consumer lags. Auto-reconnects with
## capped exponential backoff.

enum Status { DISABLED, CONNECTING, CONNECTED, ERROR }

const DEFAULT_URL := "ws://127.0.0.1:8765"
## Bounded queue size; the oldest event is dropped when the consumer lags.
const MAX_QUEUE := 64
const BACKOFF_BASE := 0.5
const BACKOFF_MAX := 10.0
const KINDS := ["comment", "gift", "like", "follow", "share", "join"]

var url := DEFAULT_URL
var status: Status = Status.DISABLED
## Parsed events waiting for the game to drain() them.
var queue: Array[Dictionary] = []

var _socket := WebSocketPeer.new()
var _attempt := 0
var _retry_in := 0.0


func enable(target_url := "") -> void:
	if target_url != "":
		url = target_url
	status = Status.CONNECTING
	_attempt = 0
	_retry_in = 0.0


func disable() -> void:
	status = Status.DISABLED
	if _socket.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_socket.close()
	queue.clear()


## Advances the connection by `dt` seconds. Call once per frame; cheap when
## disabled. Reconnects when the backoff timer expires.
func poll(dt: float) -> void:
	if status == Status.DISABLED:
		return
	if _socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		_retry_in -= dt
		if _retry_in <= 0.0:
			_connect()
		return
	_socket.poll()
	match _socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			status = Status.CONNECTED
			_attempt = 0
			while _socket.get_available_packet_count() > 0:
				push_line(_socket.get_packet().get_string_from_utf8())
		WebSocketPeer.STATE_CLOSED:
			status = Status.ERROR
			_retry_in = backoff_delay(_attempt)
			_attempt += 1


## Returns the queued events and empties the queue.
func drain() -> Array[Dictionary]:
	var events := queue
	queue = []
	return events


## Parses one relay line and queues it; malformed lines are ignored.
func push_line(line: String) -> void:
	var event := parse_line(line)
	if event.is_empty():
		return
	if queue.size() >= MAX_QUEUE:
		queue.pop_front()
	queue.append(event)


## Pure parser: one JSON line -> {kind, user, text, gift_count}, or {} when
## the line is malformed or the kind is unknown.
static func parse_line(line: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(line) != OK:
		return {}
	var data = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return {}
	var kind := str(data.get("kind", ""))
	if not KINDS.has(kind):
		return {}
	var raw_count = data.get("gift_count", 0)
	return {
		"kind": kind,
		"user": str(data.get("user", "")),
		"text": str(data.get("text", "")),
		"gift_count": int(raw_count) if raw_count is int or raw_count is float else 0,
	}


## Pure backoff math: 0.5 s, 1 s, 2 s ... capped at 10 s.
static func backoff_delay(attempt: int) -> float:
	return minf(BACKOFF_BASE * pow(2.0, maxi(attempt, 0)), BACKOFF_MAX)


func _connect() -> void:
	_socket = WebSocketPeer.new()
	if _socket.connect_to_url(url) != OK:
		status = Status.ERROR
		_retry_in = backoff_delay(_attempt)
		_attempt += 1
		return
	status = Status.CONNECTING
	_retry_in = 0.0
