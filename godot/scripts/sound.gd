class_name SoundBank
extends RefCounted
## Procedural sound effects ported from src/sound.rs: short synthesized
## one-shots (decaying sine sweeps and enveloped noise) packed into
## 16-bit mono AudioStreamWAV buffers. No audio assets are shipped.

## Samples per second of every generated effect.
const SAMPLE_RATE := 44100

## One-shot effects the game can play.
enum Sfx { CHOP, HIT, PICKUP, HURT, LEVELUP, CRAFT, DIALOGUE_OPEN, DIALOGUE_CHOICE, UPGRADE }

## Seed the Rust `noise` uses (Rand::new(7)); each noise burst restarts it.
const NOISE_SEED := 7

## One PCM16 stream per Sfx, in enum order. Filled by build().
var streams: Array[AudioStreamWAV] = []


## Decaying envelope in [0, 1]: 1 at t = 0, 0 from t = dur onward.
static func envelope(t: float, dur: float, curve: float) -> float:
	var x := clampf(t / dur, 0.0, 1.0)
	return pow(1.0 - x, curve)


## A decaying sine sweep from from_hz to to_hz; the phase is accumulated
## per sample so the frequency may change without clicks.
static func sweep(from_hz: float, to_hz: float, dur: float, curve: float, gain: float) -> PackedFloat32Array:
	var n := int(dur * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / SAMPLE_RATE
		var freq := from_hz + (to_hz - from_hz) * (t / dur)
		phase += freq / SAMPLE_RATE * TAU
		out[i] = sin(phase) * envelope(t, dur, curve) * gain
	return out


## Decaying uniform noise, for chops and thuds.
static func noise(dur: float, curve: float, gain: float, rng: GameRng) -> PackedFloat32Array:
	var n := int(dur * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / SAMPLE_RATE
		out[i] = rng.range_f32(-1.0, 1.0) * envelope(t, dur, curve) * gain
	return out


## Sums parts sample-wise; the result is as long as the longest part and
## shorter parts are zero-padded.
static func mix(parts: Array) -> PackedFloat32Array:
	var longest := 0
	for p in parts:
		longest = maxi(longest, (p as PackedFloat32Array).size())
	var out := PackedFloat32Array()
	out.resize(longest)
	for p in parts:
		var part: PackedFloat32Array = p
		for i in part.size():
			out[i] += part[i]
	return out


## Joins parts end to end.
static func concat(parts: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for p in parts:
		out.append_array(p)
	return out


## Packs samples into a PCM16 little-endian mono AudioStreamWAV. Samples
## are clamped to [-1, 1] first so loud mixes distort instead of wrapping.
static func to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	return wav


## Synthesizes the one-shots with the same recipes as the Rust build().
func build() -> SoundBank:
	streams = [
		to_wav(mix([
			noise(0.14, 2.5, 0.8, GameRng.new_seeded(NOISE_SEED)),
			sweep(180.0, 90.0, 0.14, 3.0, 0.4),
		])),
		to_wav(sweep(320.0, 110.0, 0.12, 2.0, 0.7)),
		to_wav(concat([
			sweep(660.0, 660.0, 0.07, 1.0, 0.5),
			sweep(990.0, 990.0, 0.1, 1.5, 0.5),
		])),
		to_wav(mix([
			sweep(300.0, 90.0, 0.25, 1.5, 0.8),
			noise(0.12, 3.0, 0.4, GameRng.new_seeded(NOISE_SEED)),
		])),
		to_wav(concat([
			sweep(523.0, 523.0, 0.09, 1.0, 0.5),
			sweep(659.0, 659.0, 0.09, 1.0, 0.5),
			sweep(784.0, 784.0, 0.09, 1.0, 0.5),
			sweep(1046.0, 1046.0, 0.18, 2.0, 0.5),
		])),
		to_wav(mix([
			noise(0.05, 3.0, 0.5, GameRng.new_seeded(NOISE_SEED)),
			sweep(880.0, 1320.0, 0.12, 2.0, 0.5),
		])),
		# Dialogue open: a soft rising two-note chime.
		to_wav(concat([
			sweep(440.0, 520.0, 0.07, 1.5, 0.35),
			sweep(660.0, 660.0, 0.1, 2.0, 0.3),
		])),
		# Dialogue choice: a short wooden click.
		to_wav(mix([
			noise(0.03, 3.0, 0.25, GameRng.new_seeded(NOISE_SEED)),
			sweep(620.0, 780.0, 0.06, 1.5, 0.4),
		])),
		# Gear upgrade: an anvil ping over a low thud.
		to_wav(mix([
			noise(0.06, 2.5, 0.5, GameRng.new_seeded(NOISE_SEED)),
			sweep(1400.0, 700.0, 0.18, 2.5, 0.45),
			sweep(160.0, 90.0, 0.12, 2.0, 0.3),
		])),
	]
	return self


## Plays a one-shot from its start (repeatable) as a 2D sound under
## parent. Does nothing without a parent; safe with the headless dummy
## audio driver. The player frees itself when the stream finishes.
func play(sfx: int, parent: Node) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	if sfx < 0 or sfx >= streams.size():
		return
	var player := AudioStreamPlayer.new()
	player.stream = streams[sfx]
	parent.add_child(player)
	# AudioStreamPlayer.play() refuses to run outside the tree, so a parent
	# that is not in the tree (unit tests) only gets the prepared player.
	if parent.is_inside_tree():
		player.finished.connect(player.queue_free)
		player.play()
