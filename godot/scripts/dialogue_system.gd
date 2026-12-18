class_name DialogueSystem
extends RefCounted
## Witcher-style branching dialogue system, headless: plain data in, plain
## data out.
##
## Trees are plain data: a Dictionary per tree with a "nodes" Dictionary
## mapping node id -> node. A node has:
##   "speaker": String, "text": String (Indonesian player-facing),
##   "choices": Array of {text, next, requires}, and optionally
##   "effect": String for a terminal node.
##
## `requires` is either a Dictionary condition evaluated against the context
## injected with set_context() ({"affinity": 30.0} means affinity >= 30,
## {"active_contract": "id"} means the active contract id matches) or a
## Callable taking the context and returning bool. No condition = always shown.
##
## Effects are returned by choose() exactly once, on the transition into a
## node that carries one: "accept_contract:<id>", "give_affinity:<n>" or
## "end". Such a node is consumed by that transition, so the effect can never
## be paid twice.

## Authored trees, keyed by tree id. Each value is {"nodes": {id: node}}.
## A static var rather than a const so callers can register their own trees
## (and tests can exercise Callable conditions).
static var TREES: Dictionary = {
	"contract_giver": {
		"nodes": {
			"start": {
				"speaker": "Gregor",
				"text": "Mau kontrak? Bayangan makin tua di hutan barat. Ambil parang, jangan akhir-akhirnya jadi makanannya.",
				"choices": [
					{"text": "Ya, berikan saya kontrak.", "next": "offer"},
					{"text": "Tidak, terima kasih.", "next": "reject"},
				],
			},
			"offer": {
				"speaker": "Gregor",
				"text": "Bayangan mengambil anak-anak di sekitar jembatan Keling. Bayar 50 essence bila mati. Tepat waktu.",
				"choices": [
					{"text": "Baik, saya terima.", "next": "accepted"},
					{"text": "Saya pikir lagi.", "next": "start"},
				],
			},
			"accepted": {
				"speaker": "Gregor",
				"text": "Bagus. Lima bayangan, tidak kurang. Kembalilah dengan kepala mereka atau jangan kembali sama sekali.",
				"effect": "accept_contract:bayangan_keling",
			},
			"reject": {
				"speaker": "Gregor",
				"text": "Sayang. Bayangan tidak menunggu.",
				"effect": "end",
			},
		},
	},
	"eleri": {
		"nodes": {
			"start": {
				"speaker": "Eleri",
				"text": "Ada yang ingin kau tanyakan? Aku sedang mengecek jejak sihir.",
				"choices": [
					{"text": "Apa kabar?", "next": "how_are_you"},
					{"text": "Ceritakan soal bayangan.", "next": "bayangan_topic"},
				],
			},
			"how_are_you": {
				"speaker": "Eleri",
				"text": "Aku baik-baik saja. Kadang aku merindukan menara.",
				"choices": [
					{"text": "Ceritakan lebih lanjut.", "next": "more_story"},
					{"text": "Sampai jumpa.", "next": "farewell"},
				],
			},
			"bayangan_topic": {
				"speaker": "Eleri",
				"text": "Bayangan ini mematikan tanpa jejak. Hati-hati di malam hari.",
				"choices": [
					{"text": "Aku akan waspada.", "next": "farewell"},
					{"text": "Lihatlah hatinya.", "next": "see_heart", "requires": {"affinity": 30.0}},
					{"text": "Bagaimana kontrakku?", "next": "contract_detail", "requires": {"active_contract": "bayangan_keling"}},
				],
			},
			"see_heart": {
				"speaker": "Eleri",
				"text": "Hatinya menggaung biru. Itu tanda ia belum pernah terbunuh. Satu pukulan tepat, dan ia padam.",
				"effect": "end",
			},
			"contract_detail": {
				"speaker": "Eleri",
				"text": "Kontrakmu di jembatan Keling? Bayangan itu sensitif pada api. Bawa osumu, jangan hanya parangmu.",
				"effect": "give_affinity:5",
			},
			"more_story": {
				"speaker": "Eleri",
				"text": "Setahun lalu aku menghabisi bayangan yang membakar perpustakaan menara. Aku tidak ingin mengulanginya.",
				"effect": "give_affinity:2",
			},
			"farewell": {
				"speaker": "Eleri",
				"text": "Hati-hati di luar. Aku di sini bila kau butuh.",
				"effect": "end",
			},
		},
	},
	"village_guard": {
		"nodes": {
			"start": {
				"speaker": "Wartawan",
				"text": "Hentikan! Siapa yang lewat di gerbang desa ini?",
				"choices": [
					{"text": "Saya berniat tinggal di desa.", "next": "traveler"},
					{"text": "Saya penjelajah yang lewat.", "next": "explorer"},
				],
			},
			"traveler": {
				"speaker": "Wartawan",
				"text": "Tinggal? Maka kau harus membayar cukai bulanan di pos gerbang.",
				"choices": [
					{"text": "Baik, saya bayar.", "next": "paid"},
					{"text": "Saya tidak punya uang.", "next": "broke"},
				],
			},
			"explorer": {
				"speaker": "Wartawan",
				"text": "Penjelajah? Jaga dirimu di hutan. Bayangan menyerbu sejak bulan lalu.",
				"choices": [
					{"text": "Apa yang kau ketahui?", "next": "secrets"},
					{"text": "Terima kasih peringatannya.", "next": "thanks"},
				],
			},
			"paid": {
				"speaker": "Wartawan",
				"text": "Tercatat. Selamat lewat, dan jangan bikin masalah.",
				"effect": "end",
			},
			"broke": {
				"speaker": "Wartawan",
				"text": "Tidak punya uang? Jalan jauh lagi sampai kau punya. Pergi!",
				"effect": "end",
			},
			"secrets": {
				"speaker": "Wartawan",
				"text": "Bayangan terakhir terlihat mengarah ke hutan barat. Orang-orang kecil berani lewat sana.",
				"choices": [
					{"text": "Aku akan mencari.", "next": "hunt"},
					{"text": "Terima kasih.", "next": "thanks"},
				],
			},
			"hunt": {
				"speaker": "Wartawan",
				"text": "Jangan sampai kau jadi korban berikutnya.",
				"effect": "end",
			},
			"thanks": {
				"speaker": "Wartawan",
				"text": "Pergilah dengan hati-hati.",
				"effect": "end",
			},
		},
	},
	"village_witch": {
		"nodes": {
			"start": {
				"speaker": "Nyai Sukma",
				"text": "Ramuan penyembuh, atau kabar buruk? Jejak bayangan masih hangat di desa ini.",
				"choices": [
					{"text": "Apa yang kau tahu tentang Jejak Bayangan?", "next": "hint"},
					{"text": "Aku butuh ramuan penyembuh.", "next": "potion"},
					{"text": "Sampai jumpa.", "next": "farewell"},
				],
			},
			"hint": {
				"speaker": "Nyai Sukma",
				"text": "Jejak itu tidak lurus: kumpulkan bekal, tebas bayangan, bangun titik aman. Malamlah yang menguji semuanya.",
				"choices": [
					{"text": "Katakan lebih jelas.", "next": "hint_more"},
					{"text": "Cukup, terima kasih.", "next": "farewell"},
				],
			},
			"hint_more": {
				"speaker": "Nyai Sukma",
				"text": "Tahap berikutnya selalu yang paling dekat: lihat tugas aktif di buku catatanmu, jangan mengejar yang jauh.",
				"choices": [
					{"text": "Kau melihat sesuatu di mataku?", "next": "hint_deep", "requires": {"affinity": 20.0}},
					{"text": "Aku akan mengikuti jejaknya.", "next": "farewell"},
				],
			},
			"hint_deep": {
				"speaker": "Nyai Sukma",
				"text": "Matamu sayu: darah bayangan menempel. Empat langkah sampai akhir, dan langkah terakhir selalu diambil dalam gelap.",
				"effect": "give_affinity:2",
			},
			"potion": {
				"speaker": "Nyai Sukma",
				"text": "Ambil ini. Jangan minum saat perut kosong, kecuali kau ingin bertemu leluhurku.",
				"effect": "give_affinity:1",
			},
			"farewell": {
				"speaker": "Nyai Sukma",
				"text": "Pergilah. Kalau lukamu membiru, aku masih di sini.",
				"effect": "end",
			},
		},
	},
	"guard_captain": {
		"nodes": {
			"start": {
				"speaker": "Kapten Wira",
				"text": "Gerbang desa bukan tempat bersantai. Ada urusan, pemburu?",
				"choices": [
					{"text": "Aku membawa kontrak.", "next": "contract",
						"requires": func(ctx: Dictionary) -> bool: return not str(ctx.get("active_contract", "")).is_empty()},
					{"text": "Ada kabar dari hutan?", "next": "rumors"},
					{"text": "Aku hanya lewat.", "next": "dismissed"},
				],
			},
			"contract": {
				"speaker": "Kapten Wira",
				"text": "Kontrak? Tunjukkan. Jembatan Keling masih punya bayangan yang lapar.",
				"choices": [
					{"text": "Bayangan di Jembatan Keling.", "next": "contract_keling", "requires": {"active_contract": "bayangan_keling"}},
					{"text": "Jipang di ladang basah.", "next": "contract_jipang", "requires": {"active_contract": "jipang_ladang"}},
					{"text": "Bukan salah satu itu.", "next": "contract_other"},
				],
			},
			"contract_keling": {
				"speaker": "Kapten Wira",
				"text": "Gregor mengirimmu ke jembatan? Bagus. Lima bayangan, dan jangan pulang dengan tangan kosong.",
				"effect": "give_affinity:2",
			},
			"contract_jipang": {
				"speaker": "Kapten Wira",
				"text": "Jipang cepat. Jangan kejar; biarkan ia menabrak dinding.",
				"effect": "give_affinity:2",
			},
			"contract_other": {
				"speaker": "Kapten Wira",
				"text": "Kalau bukan dari papan kontrak desa, urus sendiri dengan Gregor.",
				"effect": "end",
			},
			"rumors": {
				"speaker": "Kapten Wira",
				"text": "Penjaga bilang bayangan bergerak seperti punya tujuan. Jejak Bayangan, kata dukun. Aku tidak percaya dongeng, tapi aku juga tidak keluar malam-malam.",
				"choices": [
					{"text": "Apa itu Jejak Bayangan?", "next": "rumor_deep", "requires": {"affinity": 10.0}},
					{"text": "Terima kasih.", "next": "dismissed"},
				],
			},
			"rumor_deep": {
				"speaker": "Kapten Wira",
				"text": "Empat tahap, kata Sukma. Bekal, darah, api, dan malam. Selesaikan satu per satu, jangan melompat.",
				"effect": "give_affinity:1",
			},
			"dismissed": {
				"speaker": "Kapten Wira",
				"text": "Hati-hati di luar gerbang.",
				"effect": "end",
			},
		},
	},
}

## Context for requires conditions: {"affinity": float, "active_contract": String}.
var _context: Dictionary = {}
## Active tree id, "" when no dialogue is running.
var _tree_id := ""
## Current node id, "" when the dialogue finished.
var _node_id := ""


## Injects the condition context (affinity, active contract id, ...).
func set_context(ctx: Dictionary) -> void:
	_context = ctx


## Starts a tree; an unknown id leaves the runner finished instead of crashing.
func start(tree_id: String) -> void:
	_tree_id = ""
	_node_id = ""
	if not TREES.has(tree_id):
		return
	var nodes: Dictionary = TREES[tree_id]["nodes"]
	if nodes.is_empty():
		return
	_tree_id = tree_id
	_node_id = str(nodes.keys()[0])


## The current node as the UI needs it: speaker, text and only the choices
## whose requires condition holds against the context. {} when finished.
func current() -> Dictionary:
	if _node_id.is_empty():
		return {}
	return _view(_node())


## Picks a choice by index; the index counts only the visible choices, the
## same list current() returned. Returns {ok, node, effect}:
## `ok` is false for an invalid index, `effect` is the terminal effect paid
## out on this transition exactly once, and `node` is the new current() view
## ({} when the dialogue ended; the terminal node's line is still included
## when it has one, so the UI can show the closing text).
func choose(index: int) -> Dictionary:
	if _node_id.is_empty():
		return {"ok": false, "node": {}, "effect": ""}
	var node := _node()
	var visible := _visible_choices(node)
	if index < 0 or index >= visible.size():
		return {"ok": false, "node": {}, "effect": ""}
	var next := str(visible[index].get("next", ""))
	if next.is_empty() or not _nodes().has(next):
		# A choice without a valid next id ends the dialogue on this node.
		_node_id = ""
		return {"ok": true, "node": {}, "effect": str(node.get("effect", ""))}
	_node_id = next
	var moved := _node()
	var effect := str(moved.get("effect", ""))
	if not effect.is_empty():
		# Terminal effect: consumed by this transition, never paid twice.
		_node_id = ""
		return {"ok": true, "node": _view(moved), "effect": effect}
	return {"ok": true, "node": current(), "effect": ""}


## True once the runner has no current node.
func is_finished() -> bool:
	return _node_id.is_empty()


## The node rendered for the caller, with the choices filtered by conditions.
func _view(node: Dictionary) -> Dictionary:
	if node.is_empty():
		return {}
	return {
		"speaker": node.get("speaker", ""),
		"text": node.get("text", ""),
		"choices": _visible_choices(node),
	}


## Choices whose requires condition holds against the context.
func _visible_choices(node: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for choice: Dictionary in node.get("choices", []):
		if _meets(choice.get("requires", {})):
			out.append(choice)
	return out


## Evaluates one requires condition against the context.
func _meets(requires: Variant) -> bool:
	if requires is Callable:
		return bool(requires.call(_context))
	if requires is Dictionary:
		var cond: Dictionary = requires
		for key: String in cond:
			match key:
				"affinity":
					if float(_context.get("affinity", 0.0)) < float(cond[key]):
						return false
				"active_contract":
					if str(_context.get("active_contract", "")) != str(cond[key]):
						return false
				_:
					return false
		return true
	return true


func _nodes() -> Dictionary:
	if not TREES.has(_tree_id):
		return {}
	return TREES[_tree_id]["nodes"]


func _node() -> Dictionary:
	var nodes := _nodes()
	if not nodes.has(_node_id):
		return {}
	return nodes[_node_id]
