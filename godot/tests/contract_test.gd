extends TestCase
## Contract system tests: the rotating board, accept rules, kill progress per
## monster kind, reward-once completion, save round-trip and the Game
## integration (kill feed, reward grant, persistence in the save file).

const Kind := EnemyManager.EnemyKind
const TEST_PATH := "user://contract_test_save.json"

var _parent: Node3D


func _new_system() -> ContractSystem:
	return ContractSystem.new()


## First contract of `kind` on the default board, or {}.
func _contract_of_kind(system: ContractSystem, kind: int) -> Dictionary:
	for c in system.board():
		if c["monster_kind"] == kind:
			return c
	return {}


func _make_game() -> Game:
	_parent = Node3D.new()
	var game := Game.new_game(_parent, false)
	game.save_path = TEST_PATH
	game.rng = GameRng.new_seeded(12345)
	return game


func _free_world() -> void:
	if _parent != null:
		_parent.free()
		_parent = null


func _cleanup() -> void:
	_free_world()
	var dir := DirAccess.open("user://")
	if dir != null and dir.file_exists(TEST_PATH.get_file()):
		dir.remove(TEST_PATH.get_file())


func test_board_rotates_deterministically() -> void:
	var system := _new_system()
	var start := system.board()
	check_eq(start.size(), ContractSystem.BOARD_SIZE, "three notices on the board")
	var unique := {}
	for c in start:
		unique[c["id"]] = true
	check_eq(unique.size(), 3, "the three notices differ")
	system.rotate_board()
	check_eq(system.board()[0]["id"], start[1]["id"], "one rotation slides the board")
	var rotated_first: String = system.board()[0]["id"]
	for i in ContractSystem.POOL.size():
		system.rotate_board()
	check_eq(system.board()[0]["id"], rotated_first, "a full cycle returns to the same board")


func test_accept_allows_one_active_contract() -> void:
	var system := _new_system()
	var first := system.board()[0]
	var second := system.board()[1]
	check(not system.accept("tidak_ada"), "unknown contract rejected")
	check(system.accept(first["id"]), "a board contract is accepted")
	check_eq(system.active_id, first["id"], "active id kept")
	check_eq(system.progress, 0, "progress starts at zero")
	check(not system.accept(second["id"]), "only one contract at a time")
	check_eq(system.active_contract()["id"], first["id"], "active contract lookup")
	var journal := system.journal()
	check_eq(journal.size(), 3, "journal lists the board")
	check(journal[0]["active"], "journal marks the active contract")
	check(not journal[1]["active"], "journal marks the rest as inactive")


func test_progress_only_counts_the_contract_kind() -> void:
	var system := _new_system()
	var c := _contract_of_kind(system, Kind.SHADE)
	check(not c.is_empty(), "the default board has a shade contract")
	if c.is_empty():
		return
	check(int(c["needed"]) > 1, "the shade contract needs several kills")
	system.accept(c["id"])
	var other := Kind.SWIFT if int(c["monster_kind"]) != Kind.SWIFT else Kind.BRUTE
	check(system.on_kill(other).is_empty(), "another kind gives no reward")
	check_eq(system.progress, 0, "another kind gives no progress")
	check(system.on_kill(Kind.SHADE).is_empty(), "one of several kills is no reward")
	check_eq(system.progress, 1, "the matching kind counts")
	var entry: Dictionary = {}
	for e in system.journal():
		if e["id"] == c["id"]:
			entry = e
	check_eq(entry.get("progress", -1), 1, "journal shows the progress")


func test_completion_rewards_exactly_once() -> void:
	var system := _new_system()
	var c := _contract_of_kind(system, Kind.SHADE)
	check(not c.is_empty(), "the default board has a shade contract")
	if c.is_empty():
		return
	system.accept(c["id"])
	var reward: Dictionary = {}
	for i in int(c["needed"]):
		reward = system.on_kill(Kind.SHADE)
	check_eq(reward.get("xp"), c["reward_xp"], "contract xp paid")
	check_eq(reward.get("item"), c["reward_item"], "contract item paid")
	check_eq(reward.get("item_count"), c["reward_item_count"], "contract item count paid")
	check_eq(system.active_id, "", "the contract closes")
	check(system.on_kill(Kind.SHADE).is_empty(), "no second reward")
	check_eq(system.progress, 0, "progress resets")


func test_save_round_trip_keeps_board_and_progress() -> void:
	var system := _new_system()
	system.rotate_board()
	var c := system.board()[0]
	system.accept(c["id"])
	system.on_kill(c["monster_kind"])
	var restored := ContractSystem.new()
	restored.from_save(system.to_save())
	check_eq(restored.board_offset, system.board_offset, "board offset restored")
	check_eq(restored.active_id, c["id"], "active contract restored")
	check_eq(restored.progress, 1, "progress restored")
	check_eq(restored.board()[0]["id"], c["id"], "board restored")
	restored.from_save({"board_offset": -1, "active_id": "tidak_ada", "progress": 99})
	check_eq(restored.active_id, "", "unknown contract dropped")
	check_eq(restored.progress, 0, "progress dropped with it")
	check_eq(restored.board_offset, ContractSystem.POOL.size() - 1, "negative offset wraps")


func test_game_feeds_kills_and_grants_the_contract_reward() -> void:
	var game := _make_game()
	# The second notice is the swift contract: its potion reward cannot be
	# confused with the essence every kill drops.
	var c: Dictionary = game.contracts.board()[1]
	check_eq(c["monster_kind"], Kind.SWIFT, "second notice is the swift contract")
	check(game.accept_contract(c["id"]), "game accepts a contract")
	var level_before := game.level.level
	var potions_before := game.inventory.count(c["reward_item"])
	for i in int(c["needed"]):
		game._handle_deaths([{
			"pos": game.player.pos,
			"color": Color.WHITE,
			"xp": 0.0,
			"kind": c["monster_kind"],
		}])
	check(game.level.level > level_before, "contract xp leveled the player")
	check_eq(game.inventory.count(c["reward_item"]), potions_before + int(c["reward_item_count"]),
		"contract item granted")
	check_eq(game.contracts.active_id, "", "contract closed")
	var snapshot: Dictionary = game.snapshot()
	check(snapshot.has("contracts"), "snapshot exposes the contract journal")
	check_eq(snapshot["contracts"].size(), 3, "journal has the rotating board")
	_free_world()


func test_game_save_round_trip_keeps_the_contract_state() -> void:
	var game := _make_game()
	var c: Dictionary = game.contracts.board()[0]
	game.accept_contract(c["id"])
	game.contracts.on_kill(c["monster_kind"])
	game.save_game()
	var loaded := SaveSystem.load_data(TEST_PATH)
	check(not loaded.is_empty(), "the game save reads back")
	_free_world()
	game = _make_game()
	game.apply_save(loaded)
	check_eq(game.contracts.active_id, c["id"], "contract restored from the save file")
	check_eq(game.contracts.progress, 1, "contract progress restored")
	_cleanup()


func test_restoring_a_finished_contract_drops_it() -> void:
	var c := ContractSystem.new()
	var id: String = c.board()[0]["id"]
	c.accept(id)
	var needed: int = c.active_contract()["needed"]
	var restored := ContractSystem.new()
	restored.from_save({"board_offset": 0, "active_id": id, "progress": needed})
	check_eq(restored.active_id, "", "an already-complete contract is dropped")
	check_eq(restored.progress, 0, "and its progress resets")
	check_eq(restored.on_kill(int(c.contract(id)["monster_kind"])), {},
		"so no reward is paid out on the next kill")


func test_a_giver_can_hand_over_a_contract_off_the_board() -> void:
	var c := _new_system()
	var on_board: Array = []
	for entry in c.board():
		on_board.append(entry["id"])
	var off_board := ""
	for entry in ContractSystem.POOL:
		if not on_board.has(entry["id"]):
			off_board = entry["id"]
			break
	check(not off_board.is_empty(), "the board shows only part of the pool")
	check(not c.accept(off_board), "the board path refuses an off-board id")
	check(c.accept(off_board, false), "a dialogue giver can hand it over")
	check_eq(c.active_id, off_board, "it becomes the active contract")
