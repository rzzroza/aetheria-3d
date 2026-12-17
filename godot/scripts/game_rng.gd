class_name GameRng
extends RefCounted
## Deterministic xorshift64 RNG, ported 1:1 from the Rust `Rand` in
## src/world.rs: 64-bit state, `next_u32()` returns the top 32 bits.

## State used when seeded with 0: the xorshift64 golden-ratio constant
## 0x9E3779B97F4A7C15, written as a signed 64-bit literal because GDScript
## integers are signed.
const DEFAULT_SEED := -7046029254386353131

var _state: int


static func new_seeded(seed: int) -> GameRng:
	var rng := GameRng.new()
	rng._state = seed if seed != 0 else DEFAULT_SEED
	return rng


func next_u32() -> int:
	var x := _state
	x = x ^ (x << 13)
	x = x ^ _logical_shr(x, 7)
	x = x ^ (x << 17)
	_state = x
	return _logical_shr(x, 32)


func unit() -> float:
	return float(next_u32()) / 4294967295.0  # u32::MAX, same as Rust


## Uniform integer in [minv, maxv] (inclusive), like Rust `range`.
func range_i(minv: int, maxv: int) -> int:
	if maxv <= minv:
		return minv
	return minv + next_u32() % (maxv - minv + 1)


func range_f32(minv: float, maxv: float) -> float:
	return minv + unit() * (maxv - minv)


## Logical (zero-filling) right shift: GDScript `>>` sign-extends.
static func _logical_shr(value: int, bits: int) -> int:
	return (value >> bits) & ((1 << (64 - bits)) - 1)
