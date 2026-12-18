class_name ContractSystem
extends RefCounted
## Monster contracts (Witcher-style): a rotating board of three notices, one
## accepted contract at a time, kill progress per monster kind and a reward
## when the contract is done. Headless: plain data in, plain data out, no UI.
##
## The board is deterministic: `board_offset` indexes into POOL and a
## completed contract advances it by one, so the same offset always shows the
## same three notices. Board entries are shared read-only data; journal()
## returns HUD-ready copies.

## How many notices the board shows at once.
const BOARD_SIZE := 3

## Every contract, in board order. `monster_kind` values are
## EnemyManager.EnemyKind; the notice text is Indonesian like the rest of the
## player-facing strings.
const POOL := [
	{
		"id": "bayangan_keling",
		"title": "Bayangan di Jembatan Keling",
		"monster_kind": EnemyManager.EnemyKind.SHADE,
		"needed": 5,
		"reward_xp": 120.0,
		"reward_item": Inventory.ItemId.ESSENCE,
		"reward_item_count": 3,
		"notice": "Bayangan mengambil anak-anak di sekitar jembatan sejak tiga malam. Korban ditinggal tanpa luka, dan warga hanya berani menutup pintu.",
	},
	{
		"id": "jipang_ladang",
		"title": "Jipang Cepat di Ladang Basah",
		"monster_kind": EnemyManager.EnemyKind.SWIFT,
		"needed": 4,
		"reward_xp": 80.0,
		"reward_item": Inventory.ItemId.POTION,
		"reward_item_count": 1,
		"notice": "Sesuatu yang cepat merobek jaring ikan di ladang basah. Sari minta bayarannya dibayar dengan darah, bukan ikan.",
	},
	{
		"id": "kubur_tambang",
		"title": "Kubur di Gerbang Tambang",
		"monster_kind": EnemyManager.EnemyKind.BRUTE,
		"needed": 2,
		"reward_xp": 90.0,
		"reward_item": Inventory.ItemId.LANTERN,
		"reward_item_count": 1,
		"notice": "Makhluk bertubuh kubur menahan gerbang tambang sejak subuh. Tak ada yang berani mengangkat beliung lagi.",
	},
	{
		"id": "kabut_timur",
		"title": "Kabut di Ladang Timur",
		"monster_kind": EnemyManager.EnemyKind.SHADE,
		"needed": 3,
		"reward_xp": 60.0,
		"reward_item": Inventory.ItemId.ESSENCE,
		"reward_item_count": 2,
		"notice": "Kabut tebal turun di ladang timur dan ternak menghilang satu per satu. Jejaknya berhenti di pohon tua.",
	},
	{
		"id": "pelari_eleri",
		"title": "Pelari dari Pondok Eleri",
		"monster_kind": EnemyManager.EnemyKind.SWIFT,
		"needed": 6,
		"reward_xp": 100.0,
		"reward_item": Inventory.ItemId.POTION,
		"reward_item_count": 2,
		"notice": "Pelari kecil mencuri ramuan dari pondok Eleri. Ia meninggalkan bau besi dan tawa yang tidak manusiawi.",
	},
	{
		"id": "gua_utara",
		"title": "Getaran Gua Utara",
		"monster_kind": EnemyManager.EnemyKind.BRUTE,
		"needed": 3,
		"reward_xp": 110.0,
		"reward_item": Inventory.ItemId.ESSENCE,
		"reward_item_count": 4,
		"notice": "Gua utara bergetar tiap malam. Penambang mendengar sesuatu menghitung langkah mereka dari dalam.",
	},
	{
		"id": "kuburan_lama",
		"title": "Hantu di Kuburan Lama",
		"monster_kind": EnemyManager.EnemyKind.WRAITH,
		"needed": 4,
		"reward_xp": 130.0,
		"reward_item": Inventory.ItemId.ESSENCE,
		"reward_item_count": 3,
		"notice": "Kuburan lama dingin sampai ke tulang sejak sebulan ini. Yang berani lewat malam-malam mendengar bisikan memanggil nama mereka.",
	},
	{
		"id": "kandang_bangkai",
		"title": "Pemakan Bangkai di Kandang",
		"monster_kind": EnemyManager.EnemyKind.GHOUL,
		"needed": 3,
		"reward_xp": 95.0,
		"reward_item": Inventory.ItemId.POTION,
		"reward_item_count": 1,
		"notice": "Kambing hilang dan kandang berlumur sesuatu yang bukan darah hewan. Sesuatu mengunyah di sana tiap gelap.",
	},
]

## Indonesian display name per EnemyKind.
const KIND_NAMES := {
	EnemyManager.EnemyKind.SHADE: "Bayangan",
	EnemyManager.EnemyKind.SWIFT: "Rubah Cepat",
	EnemyManager.EnemyKind.BRUTE: "Manusia Serigala",
	EnemyManager.EnemyKind.WRAITH: "Hantu Kabut",
	EnemyManager.EnemyKind.GHOUL: "Pemakan Bangkai",
}

## Index of the first notice on the board (rotates on completion or by hand).
var board_offset := 0
## Id of the accepted contract, or "" when none is active.
var active_id := ""
## Kills already counted toward the active contract.
var progress := 0


## `board_seed` only picks the starting rotation, so a seeded run replays the
## same board; 0 keeps the first contracts.
func _init(board_seed: int = 0) -> void:
	board_offset = posmod(board_seed, POOL.size())


## The three notices currently on the board (shared read-only data).
func board() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in BOARD_SIZE:
		var entry: Dictionary = POOL[(board_offset + i) % POOL.size()]
		out.append(entry)
	return out


## Advances the board by one notice (the completed contract slides away).
func rotate_board() -> void:
	board_offset = (board_offset + 1) % POOL.size()


## Looks a contract up by id; {} when the id is unknown.
func contract(contract_id: String) -> Dictionary:
	for entry in POOL:
		var c: Dictionary = entry
		if c["id"] == contract_id:
			return c
	return {}


## Accepts one contract. False when another is active or the id is unknown;
## with `from_board` (the default) the id must also be on the board, while a
## dialogue giver can hand over any known contract.
func accept(contract_id: String, from_board: bool = true) -> bool:
	if not active_id.is_empty():
		return false
	if from_board and not _on_board(contract_id):
		return false
	if contract(contract_id).is_empty():
		return false
	active_id = contract_id
	progress = 0
	return true


## Reports one slain monster of `kind`. Returns {} until the contract is done,
## then {xp, item, item_count} exactly once and clears the active contract.
func on_kill(kind: int) -> Dictionary:
	if active_id.is_empty():
		return {}
	var c := contract(active_id)
	if c.is_empty() or kind != int(c["monster_kind"]):
		return {}
	progress += 1
	if progress < int(c["needed"]):
		return {}
	var reward := {
		"xp": c["reward_xp"],
		"item": c["reward_item"],
		"item_count": c["reward_item_count"],
	}
	active_id = ""
	progress = 0
	rotate_board()
	return reward


## The accepted contract, or {} when none is active.
func active_contract() -> Dictionary:
	if active_id.is_empty():
		return {}
	return contract(active_id)


## Board plus the active contract as HUD-ready dictionaries. The active
## contract is appended when a rotation moved it off the board.
func journal() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c in board():
		out.append(_journal_entry(c))
	if not active_id.is_empty() and not _on_board(active_id):
		out.append(_journal_entry(contract(active_id)))
	return out


## JSON-safe board and active-contract state for the save file.
func to_save() -> Dictionary:
	return {
		"board_offset": board_offset,
		"active_id": active_id,
		"progress": progress,
	}


## Restores to_save() data; unknown ids and offsets are sanitized.
func from_save(data: Dictionary) -> void:
	board_offset = posmod(int(data.get("board_offset", 0)), POOL.size())
	active_id = ""
	progress = 0
	var saved_id := str(data.get("active_id", ""))
	var c := contract(saved_id)
	if c.is_empty():
		return
	progress = clampi(int(data.get("progress", 0)), 0, int(c["needed"]))
	# A save taken on the exact completing kill must not restore a contract
	# that is already done: drop it instead of paying out on the next kill.
	if progress < int(c["needed"]):
		active_id = saved_id
	else:
		progress = 0


func _on_board(contract_id: String) -> bool:
	for c in board():
		if c["id"] == contract_id:
			return true
	return false


func _journal_entry(c: Dictionary) -> Dictionary:
	var is_active: bool = c["id"] == active_id
	return {
		"id": c["id"],
		"title": c["title"],
		"monster_kind": c["monster_kind"],
		"monster_name": KIND_NAMES[c["monster_kind"]],
		"needed": c["needed"],
		"progress": progress if is_active else 0,
		"active": is_active,
		"notice": c["notice"],
		"reward_xp": c["reward_xp"],
		"reward_item": c["reward_item"],
		"reward_item_name": Inventory.item_name(c["reward_item"]),
		"reward_item_count": c["reward_item_count"],
	}
