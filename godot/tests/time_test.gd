extends TestCase
## Day/night clock and sky color tests, mirroring the Rust unit tests in
## src/world.rs (time_tests) and adding exact palette checks.


func test_cycle_wraps_and_counts_days() -> void:
	var t := TimeOfDay.new()
	t.advance(TimeOfDay.CYCLE_SECS - 1.0)
	check_eq(t.day, 1, "day advanced before the cycle ended")
	t.advance(2.0)
	check_eq(t.day, 2, "day did not advance on wrap")
	check(t.time < TimeOfDay.CYCLE_SECS, "time not wrapped: %f" % t.time)


func test_night_boundaries() -> void:
	var t := TimeOfDay.new()
	t.advance(TimeOfDay.DAY_LENGTH_SECS - 0.5)
	check(not t.is_night(), "night started before day length")
	t.advance(1.0)
	check(t.is_night(), "night did not start at day length")
	t.advance(TimeOfDay.NIGHT_LENGTH_SECS)
	check(not t.is_night(), "night did not end at cycle end")


func test_sky_bright_at_day_dark_at_night() -> void:
	var day := TimeOfDay.sky_and_ambient(1.0)
	var night := TimeOfDay.sky_and_ambient(-0.8)
	var day_sky := _bright(day[0])
	var night_sky := _bright(night[0])
	var day_amb := _bright(day[1])
	var night_amb := _bright(night[1])
	check(day_sky > night_sky * 3.0, "day sky not 3x brighter: %f vs %f" % [day_sky, night_sky])
	check(day_amb > night_amb * 2.0, "day ambient not 2x brighter: %f vs %f" % [day_amb, night_amb])


func test_sleep_skips_night_only() -> void:
	var t := TimeOfDay.new()
	t.advance(TimeOfDay.DAY_LENGTH_SECS + 10.0)
	var d := t.day
	t.sleep_until_morning()
	check(not t.is_night(), "still night after sleeping")
	check_eq(t.day, d + 1, "sleeping did not advance the day")
	# Sleeping during the day changes nothing.
	var before := t.time
	t.sleep_until_morning()
	check_eq(t.time, before, "daytime sleep changed the time")


func test_sun_elevation_peaks_midday_dips_midnight() -> void:
	var t := TimeOfDay.new()
	t.advance(TimeOfDay.DAY_LENGTH_SECS / 2.0)
	check(t.sun_elevation() > 0.99, "midday sun too low: %f" % t.sun_elevation())
	t = TimeOfDay.new()
	t.advance(TimeOfDay.DAY_LENGTH_SECS + TimeOfDay.NIGHT_LENGTH_SECS / 2.0)
	check(t.sun_elevation() < -0.7, "midnight sun too high: %f" % t.sun_elevation())


func test_many_cycles_keep_day_increasing() -> void:
	var t := TimeOfDay.new()
	for i in 10:
		t.advance(TimeOfDay.CYCLE_SECS)
	check_eq(t.day, 11, "10 cycles did not add 10 days")
	check(t.time < TimeOfDay.CYCLE_SECS, "time not wrapped: %f" % t.time)
	check(t.time >= 0.0, "time went negative: %f" % t.time)


func test_sky_palette_and_branches() -> void:
	var day := TimeOfDay.sky_and_ambient(1.0)
	check_eq(day.size(), 2, "sky_and_ambient must return [sky, ambient]")
	_check_color(day[0], Color(140.0 / 255.0, 190.0 / 255.0, 235.0 / 255.0), "day sky")
	_check_color(day[1], Color(110.0 / 255.0, 110.0 / 255.0, 115.0 / 255.0), "day ambient")
	var horizon := TimeOfDay.sky_and_ambient(0.0)
	_check_color(horizon[0], Color(235.0 / 255.0, 160.0 / 255.0, 110.0 / 255.0), "sunset sky")
	_check_color(horizon[1], Color(28.0 / 255.0, 32.0 / 255.0, 60.0 / 255.0), "horizon ambient")
	var night := TimeOfDay.sky_and_ambient(-1.0)
	_check_color(night[0], Color(12.0 / 255.0, 16.0 / 255.0, 34.0 / 255.0), "night sky")
	_check_color(night[1], Color(28.0 / 255.0, 32.0 / 255.0, 60.0 / 255.0), "night ambient")
	# Both branches interpolate and the elevation is clamped.
	var half := TimeOfDay.sky_and_ambient(-0.5)
	_check_color(
		half[0],
		Color(235.0 / 255.0, 160.0 / 255.0, 110.0 / 255.0).lerp(
			Color(12.0 / 255.0, 16.0 / 255.0, 34.0 / 255.0), 0.5
		),
		"half night sky"
	)
	_check_color(
		half[1],
		Color(110.0 / 255.0, 110.0 / 255.0, 115.0 / 255.0).lerp(
			Color(28.0 / 255.0, 32.0 / 255.0, 60.0 / 255.0), 0.5
		),
		"half night ambient"
	)
	_check_color(TimeOfDay.sky_and_ambient(2.0)[0], day[0], "elevation clamp high")
	_check_color(TimeOfDay.sky_and_ambient(-2.0)[0], night[0], "elevation clamp low")


func test_clock_text_reports_day_and_phase() -> void:
	var t := TimeOfDay.new()
	check_eq(t.clock_text(), "Hari 1 · Siang", "day clock text")
	t.advance(TimeOfDay.DAY_LENGTH_SECS)
	check_eq(t.clock_text(), "Hari 1 · Malam", "night clock text")


func test_advance_ignores_non_finite_dt() -> void:
	# INF would otherwise loop forever in the day wrap.
	var t := TimeOfDay.new()
	t.advance(INF)
	t.advance(NAN)
	check_eq(t.day, 1, "non-finite dt changed the day")
	check_almost(t.time, 0.0, 0.0, "non-finite dt changed the time")


func _bright(c: Color) -> float:
	return c.r + c.g + c.b


func _check_color(actual: Color, expected: Color, msg: String) -> void:
	check_almost(actual.r, expected.r, 1e-6, msg + " r")
	check_almost(actual.g, expected.g, 1e-6, msg + " g")
	check_almost(actual.b, expected.b, 1e-6, msg + " b")
