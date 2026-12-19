extends TestCase
## Live director tests (no network): data-driven gift rewards, unknown events
## ignored, majority vote driving the TimeOfDay clock and the per-viewer
## cooldown. live_director.gd is loaded dynamically, like live_bridge_test, so
## a missing class fails these checks instead of breaking the runner.

const DIRECTOR_PATH := "res://scripts/live_director.gd"
const TEST_PATH := "user://live_director_test_save.json"

var _parent: Node3D
var _game: Game


func _script() -> Script:
	return load(DIRECTOR_PATH)


func _director(rules: Dictionary = {}) -> RefCounted:
	var script := _script()
	if script == null:
		return null
	return script.new(rules)


## The real rules table shipped with the game.
func _rules() -> Dictionary:
	var script := _script()
	if script == null:
		return {}
	return script.load_rules()


func _make_game() -> Game:
	_parent = Node3D.new()
	_game = Game.new_game(_parent, false)
	_game.save_path = TEST_PATH
	return _game


func _free_game() -> void:
	if _parent != null:
		_parent.free()
	_parent = null
	_game = null


func test_rules_load_from_json() -> void:
	var rules := _rules()
	check(not rules.is_empty(), "data/live_rules.json loads")
	check(rules.has("gifts"), "rules declare gifts")
	check(rules.has("votes"), "rules declare votes")
	check(float(rules.get("cooldown_secs", 0.0)) > 0.0, "rules declare a cooldown")


func test_known_gift_rewards_match_json() -> void:
	var rules := _rules()
	var director = _director(rules)
	check(director != null, "live_director.gd must load")
	if director == null or rules.is_empty():
		return
	var game := _make_game()
	var reward: Dictionary = rules["gifts"]["Rose"]
	var xp_before: float = game.level.xp
	var berries_before := game.inventory.count(Inventory.ItemId.BERRY)
	# gift_count is display data: one event pays the JSON reward once.
	var action: Dictionary = director.handle_event(
		{"kind": "gift", "user": "budi", "text": "Rose", "gift_count": 5}, game)
	check_eq(action.get("type"), "gift", "Rose is a recognized gift")
	check_eq(action.get("gift"), "Rose", "the action names the gift")
	check_eq(game.level.xp, xp_before + float(reward["xp"]), "Rose grants the JSON xp")
	check_eq(game.inventory.count(Inventory.ItemId.BERRY),
		berries_before + int(reward["item_count"]), "Rose grants the JSON item")
	check(director.last_event.contains("Rose"), "the last event is kept for the HUD")
	_free_game()


func test_unknown_gift_ignored() -> void:
	var director = _director(_rules())
	check(director != null, "live_director.gd must load")
	if director == null:
		return
	var game := _make_game()
	var xp_before: float = game.level.xp
	var action: Dictionary = director.handle_event(
		{"kind": "gift", "user": "budi", "text": "Meteor Jatuh"}, game)
	check_eq(action, {}, "an unknown gift does nothing")
	check_eq(game.level.xp, xp_before, "an unknown gift grants no xp")
	check_eq(director.last_event, "", "an ignored event is not shown")
	_free_game()


func test_unknown_comment_and_kind_ignored() -> void:
	var director = _director(_rules())
	check(director != null, "live_director.gd must load")
	if director == null:
		return
	var game := _make_game()
	for event in [
		{"kind": "comment", "user": "budi", "text": "keren banget"},
		{"kind": "follow", "user": "sari"},
		{"kind": "like", "user": "sari", "gift_count": 7},
	]:
		check_eq(director.handle_event(event, game), {}, "ignored: " + str(event))
	check_eq(director.tally, {}, "non-command comments never enter the tally")
	_free_game()


func test_vote_majority_sets_day_then_night() -> void:
	var director = _director(_rules())
	check(director != null, "live_director.gd must load")
	if director == null:
		return
	var game := _make_game()
	var needed: int = director.votes_needed
	# Start at night, then the viewers vote for day.
	game.time.time = TimeOfDay.DAY_LENGTH_SECS + 10.0
	check(game.time.is_night(), "the clock starts at night")
	for i in range(needed - 1):
		director.handle_event({"kind": "comment", "user": "u%d" % i, "text": "siang"}, game)
	check(game.time.is_night(), "a minority of votes does not switch the clock")
	director.handle_event({"kind": "comment", "user": "last", "text": "Siang"}, game)
	check(not game.time.is_night(), "the majority vote switches to day")
	check_almost(game.time.time, 0.0, 0.001, "day starts at sunrise")
	check_eq(director.tally, {}, "a winning vote resets the tally")
	# And back to night.
	for i in range(needed):
		director.handle_event({"kind": "comment", "user": "m%d" % i, "text": "malam"}, game)
	check(game.time.is_night(), "the majority vote switches to night")
	check_almost(game.time.time, TimeOfDay.DAY_LENGTH_SECS, 0.001, "night starts at dusk")
	_free_game()


func test_vote_tie_does_not_switch() -> void:
	var director = _director({"votes": {"siang": "day", "malam": "night"}, "votes_needed": 2})
	check(director != null, "live_director.gd must load")
	if director == null:
		return
	var game := _make_game()
	game.time.time = 0.0
	director.handle_event({"kind": "comment", "user": "a", "text": "malam"}, game)
	director.handle_event({"kind": "comment", "user": "b", "text": "siang"}, game)
	check_eq(director.tally, {"malam": 1, "siang": 1}, "both votes are tallied")
	check(not game.time.is_night(), "a tie never switches the clock")
	director.handle_event({"kind": "comment", "user": "c", "text": "malam"}, game)
	check(game.time.is_night(), "breaking the tie applies the winning option")
	_free_game()


func test_viewer_cooldown_blocks_then_expires() -> void:
	var director = _director({
		"gifts": {"Rose": {"xp": 10}},
		"cooldown_secs": 5.0,
	})
	check(director != null, "live_director.gd must load")
	if director == null:
		return
	var game := _make_game()
	var first: Dictionary = director.handle_event(
		{"kind": "gift", "user": "budi", "text": "Rose"}, game)
	check_eq(first.get("type"), "gift", "the first gift is accepted")
	var xp_after_first: float = game.level.xp
	check_eq(director.handle_event({"kind": "gift", "user": "budi", "text": "Rose"}, game),
		{}, "the same viewer is on cooldown")
	check_eq(game.level.xp, xp_after_first, "a cooled-down gift grants nothing")
	# Another viewer is not affected by budi's cooldown.
	check_eq(director.handle_event(
		{"kind": "gift", "user": "sari", "text": "Rose"}, game).get("type"),
		"gift", "the cooldown is per viewer")
	director.tick(4.9)
	check_eq(director.handle_event({"kind": "gift", "user": "budi", "text": "Rose"}, game),
		{}, "still cooling down just before the deadline")
	director.tick(0.2)
	check_eq(director.handle_event(
		{"kind": "gift", "user": "budi", "text": "Rose"}, game).get("type"),
		"gift", "the gift is accepted again once the cooldown expires")
	_free_game()


func test_bridge_stays_disabled_by_default() -> void:
	var director = _director(_rules())
	check(director != null, "live_director.gd must load")
	if director == null:
		return
	check(not director.is_active(), "the bridge starts disabled")
	check_eq(director.hud_text(), "", "no HUD line while LIVE mode is off")
	director.configure("")
	check(not director.is_active(), "an empty URL keeps the bridge off")
	# poll() on a disabled bridge must not touch the network or the game.
	var game := _make_game()
	director.poll(0.1, game)
	check(not director.is_active(), "polling a disabled bridge changes nothing")
	_free_game()
