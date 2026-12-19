class_name LiveDirector
extends RefCounted
## Turns TikTok LIVE events from the LiveBridge into game actions through a
## data-driven rules table (res://data/live_rules.json by default), so the
## designers tune gifts and votes without touching code.
##
## Rules shape:
##   {
##     "cooldown_secs": 5.0,   # per viewer, on every accepted action
##     "votes_needed": 3,     # votes an option needs before it wins
##     "gifts": {"Rose": {"xp": 10, "item": 2, "item_count": 1}},
##     "votes": {"siang": "day", "malam": "night"}
##   }
## Gift rewards use the same XP/item vocabulary as a quest reward; a vote
## option maps to a TimeOfDay phase ("day"/"night", or "siang"/"malam").
##
## Unknown gifts, comments and event kinds are ignored. There is no network
## here: poll() only talks to the bridge, which stays disabled until
## configure() is given a URL, and tests drive handle_event() directly.
##
## The game clock is TimeOfDay (game.time) - this project has no WorldClock.

const DEFAULT_RULES_PATH := "res://data/live_rules.json"
const DEFAULT_COOLDOWN := 5.0
const DEFAULT_VOTES_NEEDED := 3

var bridge := LiveBridge.new()
## Parsed rules table; {} means every event is ignored (safe default).
var rules: Dictionary = {}
## Vote tally since the last winning vote: option -> count.
var tally: Dictionary = {}
## Last accepted event, HUD-ready ("" before the first one).
var last_event := ""
## Seconds a viewer waits between accepted actions.
var cooldown := DEFAULT_COOLDOWN
## Votes an option needs to win.
var votes_needed := DEFAULT_VOTES_NEEDED

## Viewer name -> seconds of cooldown left.
var _cooldowns: Dictionary = {}


func _init(rule_data: Dictionary = {}) -> void:
	rules = rule_data
	cooldown = float(rules.get("cooldown_secs", DEFAULT_COOLDOWN))
	votes_needed = maxi(int(rules.get("votes_needed", DEFAULT_VOTES_NEEDED)), 1)


## Reads a rules JSON file; {} when it is missing or malformed.
static func load_rules(path: String = DEFAULT_RULES_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return {}
	var data = json.data
	return data if typeof(data) == TYPE_DICTIONARY else {}


## Enables the bridge for `url`; an empty URL keeps it off, so headless tests
## and offline play never touch the network.
func configure(url: String) -> void:
	if url.is_empty():
		bridge.disable()
	else:
		bridge.enable(url)


func is_active() -> bool:
	return bridge.status != LiveBridge.Status.DISABLED


## Counts the per-viewer cooldowns down; poll() calls it every frame and
## tests call it directly to expire a cooldown without waiting in real time.
func tick(dt: float) -> void:
	for viewer in _cooldowns.keys():
		var left := float(_cooldowns[viewer]) - dt
		if left <= 0.0:
			_cooldowns.erase(viewer)
		else:
			_cooldowns[viewer] = left


## Advances the bridge and applies every queued event to `game`. A no-op
## while the bridge is disabled.
func poll(dt: float, game) -> void:
	if not is_active():
		return
	tick(dt)
	bridge.poll(dt)
	for event in bridge.drain():
		handle_event(event, game)


## Applies one parsed bridge event to `game` and returns what it did ({} when
## the event was ignored, unknown or still cooling down). Public so tests can
## drive it without a socket. `game` is untyped on purpose: game.gd already
## holds a LiveDirector, and a typed cycle between the two scripts would not
## parse.
func handle_event(event: Dictionary, game) -> Dictionary:
	var viewer := str(event.get("user", ""))
	if _cooldowns.has(viewer):
		return {}
	var kind := str(event.get("kind", ""))
	var text := str(event.get("text", "")).strip_edges()
	var action := {}
	match kind:
		"gift":
			action = _apply_gift(text, game)
		"comment":
			action = _apply_comment(text, game)
	if action.is_empty():
		return {}
	action["user"] = viewer
	_cooldowns[viewer] = cooldown
	last_event = _describe(action)
	return action


## One known gift pays its JSON reward (XP and/or item); an unknown gift is
## ignored, exactly like an unknown event kind.
func _apply_gift(gift_name: String, game) -> Dictionary:
	var gifts: Dictionary = rules.get("gifts", {})
	if not gifts.has(gift_name):
		return {}
	var reward: Dictionary = gifts[gift_name]
	var xp := float(reward.get("xp", 0.0))
	var item := int(reward.get("item", -1))
	var item_count := int(reward.get("item_count", 1))
	if xp > 0.0:
		game.add_xp(xp)
	if item >= 0 and item_count > 0:
		game.inventory.add(item, item_count)
	return {"type": "gift", "gift": gift_name, "xp": xp, "item": item, "item_count": item_count}


## One vote comment adds to the tally; when an option reaches votes_needed
## with strictly the most votes, it applies its phase and the tally resets.
func _apply_comment(text: String, game) -> Dictionary:
	var votes: Dictionary = rules.get("votes", {})
	var option := text.to_lower()
	if not votes.has(option):
		return {}
	tally[option] = int(tally.get(option, 0)) + 1
	var winner := _winner()
	if winner.is_empty():
		return {"type": "vote", "option": option}
	var phase := str(votes[winner])
	tally.clear()
	_apply_phase(phase, game)
	return {"type": "vote_result", "option": winner, "phase": phase}


## The option with strictly the most votes once it reaches votes_needed;
## "" while no option has won yet (a tie never wins).
func _winner() -> String:
	var best := ""
	var best_count := 0
	var tied := false
	for option in tally:
		var count := int(tally[option])
		if count > best_count:
			best = option
			best_count = count
			tied = false
		elif count == best_count:
			tied = true
	if tied or best_count < votes_needed:
		return ""
	return best


## Sets the TimeOfDay clock: "day" starts at sunrise, "night" at dusk. The
## Indonesian aliases are accepted so the JSON may say either.
func _apply_phase(phase: String, game) -> void:
	match phase:
		"day", "siang":
			game.time.time = 0.0
		"night", "malam":
			game.time.time = TimeOfDay.DAY_LENGTH_SECS


## Short HUD description of one accepted action.
func _describe(action: Dictionary) -> String:
	match str(action.get("type", "")):
		"gift":
			var reward := "+%d XP" % int(action["xp"])
			if int(action["item"]) >= 0:
				reward += " +%d item" % int(action["item_count"])
			return "%s: %s" % [action["gift"], reward]
		"vote":
			return "vote %s" % action["option"]
		"vote_result":
			return "vote %s menang: %s" % [action["option"], action["phase"]]
	return ""


## Connection status for the HUD ("" while LIVE mode is off).
func status_text() -> String:
	match bridge.status:
		LiveBridge.Status.CONNECTED:
			return "LIVE"
		LiveBridge.Status.CONNECTING:
			return "LIVE: menyambung"
		LiveBridge.Status.ERROR:
			return "LIVE: terputus"
	return ""


## Vote tally as "siang 3 | malam 1" ("" with no votes yet).
func tally_text() -> String:
	var parts: Array[String] = []
	for option in tally:
		parts.append("%s %d" % [option, int(tally[option])])
	return " | ".join(parts)


## One small HUD line: status, tally and the last event ("" while off).
func hud_text() -> String:
	var status := status_text()
	if status.is_empty():
		return ""
	var parts: Array[String] = [status]
	var votes_text := tally_text()
	if not votes_text.is_empty():
		parts.append(votes_text)
	if not last_event.is_empty():
		parts.append(last_event)
	return " | ".join(parts)
