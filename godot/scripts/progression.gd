class_name Progression
extends RefCounted
## Character progression (XP/levels) and the quest chain, ported 1:1 from
## src/progression.rs. This file currently holds the Level class; QuestLog
## is added by a later task.

# ---------------------------------------------------------------------------
# Levels
# ---------------------------------------------------------------------------

## Player level and XP toward the next level (Rust: progression::Level).
class Level:
	var level := 1
	var xp := 0.0

	## XP needed to go from `level` to `level + 1` (cubic-ish curve keeps
	## early levels fast and later ones longer).
	static func xp_to_next(level: int) -> float:
		return 60.0 * pow(level, 1.35)

	## Adds XP and returns how many levels were gained.
	func add_xp(amount: float) -> int:
		xp += maxf(amount, 0.0)
		var gained := 0
		while xp >= xp_to_next(level):
			xp -= xp_to_next(level)
			level += 1
			gained += 1
		return gained

	## Progress into the current level, 0..1.
	func fraction() -> float:
		return clampf(xp / xp_to_next(level), 0.0, 1.0)
