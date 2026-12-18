class_name Signs
extends RefCounted
## Witcher-style signs: Igni (fire cone), Aard (force push), Quen (shield),
## Yrden (slow field) and Axii (stun). Owns the cooldowns and the timed
## windows; the effects themselves go through EnemyManager so no sign needs
## its own copy of the enemy list.

enum Sign { IGNI, AARD, QUEN, YRDEN, AXII }

## Seconds before the same sign can be cast again.
const COOLDOWN := {
	Sign.IGNI: 4.0,
	Sign.AARD: 6.0,
	Sign.QUEN: 12.0,
	Sign.YRDEN: 10.0,
	Sign.AXII: 8.0,
}
## Stamina spent by every cast.
const STAMINA_COST := 25.0
const IGNI_RANGE := 4.0
const IGNI_DAMAGE := 14.0
const AARD_RANGE := 3.5
const AARD_DAMAGE := 4.0
## Meters the Aard blast pushes a shade away from the caster.
const AARD_PUSH := 2.0
## Seconds the Quen shield lasts, and the fraction of damage it absorbs.
const QUEN_SECS := 8.0
const QUEN_REDUCTION := 0.6
const YRDEN_RADIUS := 4.5
const YRDEN_SECS := 8.0
const AXII_RANGE := 6.0
const AXII_STUN := 2.5

## Remaining cooldown per sign.
var cooldowns := {}
## Remaining seconds of the active Quen shield.
var quen_timer := 0.0
## Remaining seconds of the placed Yrden field, and where it was placed.
var yrden_timer := 0.0
var yrden_pos := Vector3.ZERO


func _init() -> void:
	for sign in COOLDOWN:
		cooldowns[sign] = 0.0


## Ages every cooldown and timed window by `dt` seconds.
func tick(dt: float) -> void:
	for sign in cooldowns:
		cooldowns[sign] = maxf(cooldowns[sign] - dt, 0.0)
	quen_timer = maxf(quen_timer - dt, 0.0)
	yrden_timer = maxf(yrden_timer - dt, 0.0)


## Whether `sign` is a real sign that is off cooldown.
func ready(sign: int) -> bool:
	return cooldowns.has(sign) and cooldowns[sign] <= 0.0


## Casts `sign` from `player_pos` facing `yaw`. Returns
## {"ok": bool, "deaths": [...]} where deaths are the shades Igni/Aard slew
## (already removed from the manager) so the caller can grant XP and drops.
func cast(sign: int, player_pos: Vector3, yaw: float, enemies: EnemyManager) -> Dictionary:
	if not ready(sign):
		return {"ok": false, "deaths": []}
	cooldowns[sign] = COOLDOWN[sign]
	var deaths: Array = []
	match sign:
		Sign.IGNI:
			deaths = enemies.damage_in_cone(player_pos, yaw, IGNI_RANGE, IGNI_DAMAGE)
		Sign.AARD:
			deaths = enemies.damage_in_cone(player_pos, yaw, AARD_RANGE, AARD_DAMAGE)
			var forward := Vector3(sin(yaw), 0.0, cos(yaw))
			for enemy: EnemyManager.Enemy in enemies.enemies:
				if EnemyManager.cone_contains(player_pos, yaw, AARD_RANGE,
						EnemyManager.ATTACK_HALF_ANGLE, enemy.pos):
					enemy.pos += forward * AARD_PUSH
		Sign.QUEN:
			quen_timer = QUEN_SECS
		Sign.YRDEN:
			yrden_timer = YRDEN_SECS
			yrden_pos = player_pos
		Sign.AXII:
			enemies.apply_area(player_pos, AXII_RANGE, 0.0, AXII_STUN)
	return {"ok": true, "deaths": deaths}
