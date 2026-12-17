extends TestCase
## Sound tests, mirroring the Rust tests in src/sound.rs: synthesized
## effects are non-silent, finite and bounded; envelopes decay to zero.
## Also covers the Godot-specific surface: PCM16 packing and the
## headless-safe one-shot player.


func test_generated_effects_are_non_silent_and_finite() -> void:
	var chop := SoundBank.mix([
		SoundBank.noise(0.05, 2.5, 0.8, GameRng.new_seeded(7)),
		SoundBank.sweep(180.0, 90.0, 0.05, 3.0, 0.4),
	])
	check(not chop.is_empty(), "chop is not empty")
	var all_finite := true
	var any_audible := false
	var any_wild := false
	for s in chop:
		if not is_finite(s):
			all_finite = false
		if absf(s) > 0.01:
			any_audible = true
		if absf(s) > 2.0:
			any_wild = true
	check(all_finite, "every sample is finite")
	check(any_audible, "sound must be audible")
	check(not any_wild, "mixed samples must not clip wildly")


func test_envelope_decays_to_zero() -> void:
	check_almost(SoundBank.envelope(0.0, 1.0, 2.0), 1.0, 1e-6, "envelope starts at full")
	check_almost(SoundBank.envelope(1.0, 1.0, 2.0), 0.0, 1e-6, "envelope ends at zero")
	check(SoundBank.envelope(0.5, 1.0, 2.0) < SoundBank.envelope(0.4, 1.0, 2.0),
		"envelope keeps decaying")


func test_envelope_clamps_past_the_end() -> void:
	check_almost(SoundBank.envelope(2.0, 1.0, 2.0), 0.0, 1e-6, "past the end stays at zero")


func test_sweep_has_the_expected_length_and_is_deterministic() -> void:
	var a := SoundBank.sweep(320.0, 110.0, 0.12, 2.0, 0.7)
	check_eq(a.size(), int(0.12 * SoundBank.SAMPLE_RATE), "one sample per 1/44100 s")
	var b := SoundBank.sweep(320.0, 110.0, 0.12, 2.0, 0.7)
	var same := a.size() == b.size()
	for i in a.size():
		if a[i] != b[i]:
			same = false
			break
	check(same, "sweep is deterministic")
	check_almost(a[0], 0.0, 0.1, "sweep starts near zero (sine phase)")


func test_noise_is_deterministic_per_seed() -> void:
	var a := SoundBank.noise(0.05, 2.0, 1.0, GameRng.new_seeded(7))
	var b := SoundBank.noise(0.05, 2.0, 1.0, GameRng.new_seeded(7))
	var c := SoundBank.noise(0.05, 2.0, 1.0, GameRng.new_seeded(8))
	check_eq(a, b, "same seed gives the same noise")
	check(a != c, "a different seed gives different noise")


func test_mix_sums_parts_and_pads_with_zero() -> void:
	var mixed := SoundBank.mix([
		PackedFloat32Array([0.5, 0.5]),
		PackedFloat32Array([0.25]),
	])
	check_eq(mixed.size(), 2, "mix length is the longest part")
	check_almost(mixed[0], 0.75, 1e-6, "parts are summed")
	check_almost(mixed[1], 0.5, 1e-6, "shorter parts are zero-padded")


func test_to_wav_is_pcm16_mono_at_44100() -> void:
	var samples := PackedFloat32Array([0.0, 0.5, -0.5, 2.0, -2.0])
	var wav := SoundBank.to_wav(samples)
	check_eq(wav.format, AudioStreamWAV.FORMAT_16_BITS, "PCM16")
	check_eq(wav.mix_rate, SoundBank.SAMPLE_RATE, "44.1 kHz")
	check(not wav.stereo, "mono")
	check_eq(wav.data.size(), samples.size() * 2, "two bytes per sample")
	check_eq(wav.data.decode_s16(0), 0, "0.0 -> 0")
	check_eq(wav.data.decode_s16(2), 16383, "0.5 -> half scale")
	check_eq(wav.data.decode_s16(4), -16383, "-0.5 -> minus half scale")
	check_eq(wav.data.decode_s16(6), 32767, "2.0 is clamped to 1.0")
	check_eq(wav.data.decode_s16(8), -32767, "-2.0 is clamped to -1.0")


func test_build_makes_one_non_silent_stream_per_sfx() -> void:
	var bank := SoundBank.new().build()
	check_eq(bank.streams.size(), SoundBank.Sfx.size(), "one stream per Sfx")
	for i in bank.streams.size():
		var wav: AudioStreamWAV = bank.streams[i]
		check(wav != null, "stream %d exists" % i)
		if wav == null:
			continue
		check_eq(wav.format, AudioStreamWAV.FORMAT_16_BITS, "sfx %d is PCM16" % i)
		check_eq(wav.mix_rate, SoundBank.SAMPLE_RATE, "sfx %d runs at 44.1 kHz" % i)
		check(not wav.stereo, "sfx %d is mono" % i)
		var non_silent := false
		for j in range(0, wav.data.size(), 2):
			if absi(wav.data.decode_s16(j)) > 100:
				non_silent = true
				break
		check(non_silent, "sfx %d is audible" % i)


func test_play_adds_a_player_with_the_right_stream() -> void:
	# The runner's SceneTree is still initializing while tests run, so the
	# parent is free-standing here; play() must not call play() on the
	# AudioStreamPlayer in that case (it would error off-tree).
	var bank := SoundBank.new().build()
	var parent := Node.new()
	bank.play(SoundBank.Sfx.CHOP, parent)
	bank.play(SoundBank.Sfx.CRAFT, parent)
	check_eq(parent.get_child_count(), 2, "one AudioStreamPlayer per play")
	var first := parent.get_child(0)
	check(first is AudioStreamPlayer, "play spawns AudioStreamPlayer")
	check_eq((first as AudioStreamPlayer).stream, bank.streams[SoundBank.Sfx.CHOP],
		"player uses the chop stream")
	check_eq((parent.get_child(1) as AudioStreamPlayer).stream, bank.streams[SoundBank.Sfx.CRAFT],
		"second player uses the craft stream")
	parent.free()


func test_play_tolerates_a_missing_parent() -> void:
	var bank := SoundBank.new().build()
	bank.play(SoundBank.Sfx.HIT, null)
	check(true, "playing without a parent must not error")


func test_play_ignores_unknown_sfx() -> void:
	var bank := SoundBank.new().build()
	var parent := Node.new()
	bank.play(99, parent)
	check_eq(parent.get_child_count(), 0, "unknown sfx is ignored")
	parent.free()
