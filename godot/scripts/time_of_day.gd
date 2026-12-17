class_name TimeOfDay
extends RefCounted
## Day/night clock and sky colors, ported 1:1 from the Rust `TimeOfDay`
## and `sky_and_ambient()` in src/world.rs.

## Seconds of daytime per cycle.
const DAY_LENGTH_SECS := 300.0
## Seconds of night per cycle.
const NIGHT_LENGTH_SECS := 180.0
const CYCLE_SECS := DAY_LENGTH_SECS + NIGHT_LENGTH_SECS

## Seconds into the current cycle.
var time := 0.0
var day := 1


## Adds `dt` seconds, wrapping into the next day(s) at the cycle end.
## Non-finite steps are ignored: INF would keep the wrap loop running
## forever (as it would in the Rust version).
func advance(dt: float) -> void:
	if not is_finite(dt):
		return
	time += dt
	while time >= CYCLE_SECS:
		time -= CYCLE_SECS
		day += 1


func is_night() -> bool:
	return time >= DAY_LENGTH_SECS


## Sun elevation in [-0.8, 1]: 0 at sunrise/sunset, 1 at midday,
## negative at night.
func sun_elevation() -> float:
	if not is_night():
		return sin(time / DAY_LENGTH_SECS * PI)
	var p := (time - DAY_LENGTH_SECS) / NIGHT_LENGTH_SECS
	return -sin(p * PI) * 0.8


## Skips the rest of the night (used by the bedroll).
func sleep_until_morning() -> void:
	if is_night():
		time = 0.0
		day += 1


## HUD clock, e.g. "Hari 3 · Malam". No emoji: the Android font lacks them.
func clock_text() -> String:
	return "Hari %d · %s" % [day, "Malam" if is_night() else "Siang"]


## Sky clear color (index 0) and ambient light color (index 1) for a sun
## elevation. The Rust u8 palette converted to Godot's 0..1 float colors.
static func sky_and_ambient(elevation: float) -> Array[Color]:
	var day_sky := Color(140.0 / 255.0, 190.0 / 255.0, 235.0 / 255.0)
	var sunset_sky := Color(235.0 / 255.0, 160.0 / 255.0, 110.0 / 255.0)
	var night_sky := Color(12.0 / 255.0, 16.0 / 255.0, 34.0 / 255.0)
	var day_ambient := Color(110.0 / 255.0, 110.0 / 255.0, 115.0 / 255.0)
	var night_ambient := Color(28.0 / 255.0, 32.0 / 255.0, 60.0 / 255.0)
	var sky: Color
	var ambient: Color
	var t: float
	if elevation >= 0.0:
		t = clampf(elevation, 0.0, 1.0)
		sky = sunset_sky.lerp(day_sky, t)
		ambient = night_ambient.lerp(day_ambient, minf(t * 2.0, 1.0))
	else:
		t = clampf(-elevation, 0.0, 1.0)
		sky = sunset_sky.lerp(night_sky, t)
		ambient = day_ambient.lerp(night_ambient, t)
	var result: Array[Color] = [sky, ambient]
	return result
