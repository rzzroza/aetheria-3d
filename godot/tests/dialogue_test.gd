extends TestCase
## Dialogue system tests: the start/current/choose flow, conditional choice
## visibility, effects returned exactly once, terminal state, invalid tree ids
## and choice indexes, and a full playthrough of every authored tree.

const TEMP_TREE := "__test_temp_tree"


func _new_system(ctx: Dictionary = {}) -> DialogueSystem:
	var system := DialogueSystem.new()
	system.set_context(ctx)
	return system


func test_start_shows_the_first_node() -> void:
	var system := _new_system()
	system.start("contract_giver")
	var cur := system.current()
	check_eq(cur["speaker"], "Gregor", "contract giver opens with Gregor")
	check(not str(cur["text"]).is_empty(), "opening node has text")
	check_eq(cur["choices"].size(), 2, "opening node offers two choices")
	check(not system.is_finished(), "dialogue is running after start")


func test_choose_moves_to_the_next_node() -> void:
	var system := _new_system()
	system.start("contract_giver")
	var result := system.choose(0)
	check(result["ok"], "a valid choice is ok")
	check_eq(result["effect"], "", "a non-terminal transition has no effect")
	check_eq(system.current()["speaker"], "Gregor", "the next node keeps its speaker")
	check(str(system.current()["text"]).begins_with("Bayangan mengambil"), "the next node is the offer")


func test_terminal_effect_returned_exactly_once() -> void:
	var system := _new_system()
	system.start("contract_giver")
	system.choose(0)
	var result := system.choose(0)
	check(result["ok"], "the accepting choice is ok")
	check_eq(result["effect"], "accept_contract:bayangan_keling", "the terminal effect is returned")
	check_eq(result["node"].get("speaker"), "Gregor", "the terminal node's line is included")
	check(system.is_finished(), "the dialogue is finished after the terminal node")
	var again := system.choose(0)
	check(not again["ok"], "choosing after the end is rejected")
	check_eq(again["effect"], "", "the effect is not paid twice")


func test_choice_index_counts_visible_choices_only() -> void:
	var system := _new_system({"affinity": 40.0})
	system.start("eleri")
	system.choose(1)
	var cur := system.current()
	check_eq(cur["choices"].size(), 2, "affinity unlock shows the gated choice")
	var result := system.choose(1)
	check_eq(result["effect"], "end", "the gated choice is index 1 among the visible ones")


func test_affinity_gate_hides_and_shows() -> void:
	var low := _new_system({"affinity": 29.0})
	low.start("eleri")
	low.choose(1)
	check_eq(low.current()["choices"].size(), 1, "affinity 29 keeps the choice hidden")
	var high := _new_system({"affinity": 30.0})
	high.start("eleri")
	high.choose(1)
	check_eq(high.current()["choices"].size(), 2, "affinity 30 reveals the choice")


func test_contract_gate_hides_and_shows() -> void:
	var none := _new_system()
	none.start("eleri")
	none.choose(1)
	check_eq(none.current()["choices"].size(), 1, "no contract keeps the choice hidden")
	var other := _new_system({"active_contract": "jipang_ladang"})
	other.start("eleri")
	other.choose(1)
	check_eq(other.current()["choices"].size(), 1, "another contract keeps it hidden")
	var active := _new_system({"active_contract": "bayangan_keling"})
	active.start("eleri")
	active.choose(1)
	check_eq(active.current()["choices"].size(), 2, "the matching contract reveals it")


func test_multi_key_requires_must_meet_every_key() -> void:
	var system := _new_system({"affinity": 10.0, "active_contract": "wolf"})
	check(system._meets({"affinity": 5.0, "active_contract": "wolf"}), "both keys met passes")
	check(not system._meets({"affinity": 5.0, "active_contract": "boar"}),
		"wrong contract fails despite enough affinity")
	check(not system._meets({"affinity": 50.0, "active_contract": "wolf"}),
		"low affinity fails despite the contract")
	check(system._meets({}), "empty requires passes")
	check(not system._meets({"unknown": 1}), "unknown key fails")


func test_callable_condition() -> void:
	DialogueSystem.TREES[TEMP_TREE] = {"nodes": {
		"start": {
			"speaker": "Uji",
			"text": "Pilih.",
			"choices": [
				{"text": "Selalu.", "next": "done"},
				{"text": "Bila kuat.", "next": "done",
					"requires": func(ctx: Dictionary) -> bool: return float(ctx.get("power", 0.0)) > 5.0},
			],
		},
		"done": {"speaker": "Uji", "text": "Selesai.", "effect": "end"},
	}}
	var weak := _new_system({"power": 5.0})
	weak.start(TEMP_TREE)
	check_eq(weak.current()["choices"].size(), 1, "callable false hides the choice")
	var strong := _new_system({"power": 6.0})
	strong.start(TEMP_TREE)
	check_eq(strong.current()["choices"].size(), 2, "callable true shows the choice")
	var result := strong.choose(1)
	check_eq(result["effect"], "end", "the callable-gated choice runs to the terminal")
	DialogueSystem.TREES.erase(TEMP_TREE)


func test_unknown_tree_id_is_graceful() -> void:
	var system := _new_system()
	system.start("tidak_ada")
	check(system.is_finished(), "an unknown tree leaves the runner finished")
	check_eq(system.current(), {}, "an unknown tree has no current node")
	var result := system.choose(0)
	check(not result["ok"], "choosing without a tree is rejected")


func test_invalid_choice_indexes() -> void:
	var system := _new_system()
	system.start("contract_giver")
	check(not system.choose(-1)["ok"], "a negative index is rejected")
	check(not system.choose(2)["ok"], "an index past the choices is rejected")
	check(not system.is_finished(), "invalid indexes leave the dialogue running")


func test_full_playthrough_contract_giver() -> void:
	var system := _new_system()
	system.start("contract_giver")
	system.choose(0)
	var result := system.choose(0)
	check_eq(result["effect"], "accept_contract:bayangan_keling", "contract giver: accept effect")
	check(system.is_finished(), "contract giver: accept path ends")
	var reject := _new_system()
	reject.start("contract_giver")
	var rejected := reject.choose(1)
	check_eq(rejected["effect"], "end", "contract giver: reject path ends")
	check(reject.is_finished(), "contract giver: reject path finishes")


func test_full_playthrough_eleri() -> void:
	var system := _new_system()
	system.start("eleri")
	system.choose(0)
	var result := system.choose(0)
	check_eq(result["effect"], "give_affinity:2", "eleri: the story choice grants affinity")
	check(system.is_finished(), "eleri: the story path ends")
	var gated := _new_system({"affinity": 30.0})
	gated.start("eleri")
	gated.choose(1)
	var seen := gated.choose(1)
	check_eq(seen["effect"], "end", "eleri: the affinity-gated path ends")
	check(gated.is_finished(), "eleri: the affinity-gated path finishes")


func test_full_playthrough_village_guard() -> void:
	var payer := _new_system()
	payer.start("village_guard")
	payer.choose(0)
	var paid := payer.choose(0)
	check_eq(paid["effect"], "end", "village guard: paying ends the talk")
	check(payer.is_finished(), "village guard: paying finishes")
	var explorer := _new_system()
	explorer.start("village_guard")
	explorer.choose(1)
	explorer.choose(0)
	var hunted := explorer.choose(0)
	check_eq(hunted["effect"], "end", "village guard: the hunt path ends")
	check(explorer.is_finished(), "village guard: the hunt path finishes")


func test_full_playthrough_village_witch() -> void:
	var trusted := _new_system({"affinity": 20.0})
	trusted.start("village_witch")
	check_eq(trusted.current()["speaker"], "Nyai Sukma", "village witch opens with Nyai Sukma")
	trusted.choose(0)
	trusted.choose(0)
	check_eq(trusted.current()["choices"].size(), 2, "affinity 20 unlocks the deep hint")
	var seen := trusted.choose(0)
	check_eq(seen["effect"], "give_affinity:2", "village witch: the deep hint earns affinity")
	check(trusted.is_finished(), "village witch: the deep hint ends the talk")
	var wary := _new_system({"affinity": 19.0})
	wary.start("village_witch")
	wary.choose(0)
	wary.choose(0)
	check_eq(wary.current()["choices"].size(), 1, "affinity 19 keeps the deep hint hidden")
	var closed := wary.choose(0)
	check_eq(closed["effect"], "end", "village witch: the low-affinity path ends")
	check(wary.is_finished(), "village witch: the low-affinity path finishes")
	var potion := _new_system()
	potion.start("village_witch")
	var drank := potion.choose(1)
	check_eq(drank["effect"], "give_affinity:1", "village witch: the potion path earns affinity")
	check(potion.is_finished(), "village witch: the potion path finishes")


func test_full_playthrough_guard_captain() -> void:
	var idle := _new_system()
	idle.start("guard_captain")
	check_eq(idle.current()["speaker"], "Kapten Wira", "guard captain opens with Kapten Wira")
	check_eq(idle.current()["choices"].size(), 2, "no contract hides the contract choice")
	idle.choose(0)
	check_eq(idle.current()["choices"].size(), 1, "low affinity hides the deep rumor")
	var left := idle.choose(0)
	check_eq(left["effect"], "end", "guard captain: the rumor path ends")
	check(idle.is_finished(), "guard captain: the rumor path finishes")
	var keling := _new_system({"active_contract": "bayangan_keling"})
	keling.start("guard_captain")
	check_eq(keling.current()["choices"].size(), 3, "an active contract shows the contract choice")
	keling.choose(0)
	check_eq(keling.current()["choices"].size(), 2, "the matching contract shows its detail")
	var reacted := keling.choose(0)
	check_eq(reacted["effect"], "give_affinity:2", "guard captain reacts to the Keling contract")
	check(keling.is_finished(), "guard captain: the contract path finishes")
	var other := _new_system({"active_contract": "kubur_tambang"})
	other.start("guard_captain")
	other.choose(0)
	check_eq(other.current()["choices"].size(), 1, "an unknown contract shows only the fallback")
	var fallback := other.choose(0)
	check_eq(fallback["effect"], "end", "guard captain: the fallback ends")
	var rumors := _new_system({"affinity": 10.0})
	rumors.start("guard_captain")
	rumors.choose(0)
	check_eq(rumors.current()["choices"].size(), 2, "affinity 10 unlocks the deep rumor")
	var deep := rumors.choose(0)
	check_eq(deep["effect"], "give_affinity:1", "guard captain: the deep rumor earns affinity")
