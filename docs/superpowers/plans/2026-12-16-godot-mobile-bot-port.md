# Godot Mobile Bot Port Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Port Aetheria 3D (Rust + Fyrox) 1:1 ke Godot 4 + GDScript sebagai aplikasi HP Android di mana bot memainkan seluruh loop survival-crafting secara otomatis.

**Architecture:** Satu project Godot di `game3d/godot/`. Lapisan simulasi murni (`game.gd`) terpisah dari presentasi (`main.gd`, UI, kamera) supaya bisa diuji headless. Bot menghasilkan `IntentFrame` yang dieksekusi `game.gd` lewat jalur kode yang sama dengan aksi UI. Semua aset prosedural, angka gameplay identik dengan versi Rust.

**Tech Stack:** Godot 4.7.2 (GDScript), Android export via GitHub Actions, unit test headless buatan sendiri.

**Spec:** `docs/superpowers/specs/2026-12-16-godot-mobile-bot-design.md`

## Global Constraints

- Godot **4.7.2 stable**, **GDScript saja** (tanpa C#/.NET).
- Semua angka gameplay mengikuti bagian "Spesifikasi gameplay" di spec: world, player, stats, inventory, musuh, progression, FX, suara.
- Aset 100% prosedural; satu-satunya file aset adalah ikon aplikasi SVG sederhana.
- UI tanpa emoji (Android tidak merender emoji di font default).
- Save: `user://save.json`, `version: 1`, field Rust + field opsional baru (`stamina`, `max_hp`, `bonus_damage`, `quest_progress`); save lama tanpa field itu tetap valid, save Rust tetap bisa dibaca.
- IntentFrame adalah satu-satunya jalur bot→game (detail di Task 23).
- Noise hash wajib identik 32-bit wrapping (`& 0xFFFFFFFF` setelah setiap operasi).
- Test selalu dijalankan headless: `godot --headless --path . -s res://tests/run_tests.gd`.
- Commit setiap task selesai (repo git ada di `game3d/`).

## Review Focus

1. Save lama / item id tak dikenal / field asing saat load → diabaikan tanpa crash (Task 10).
2. dt besar (lag spike, speed 4×) → player tidak menembus terrain, stats tidak negatif (Task 4, 17, 19).
3. Hit-stop bertumpuk dari dua kill beruntun → beku tidak lebih lama dari maksimum yang wajar (Task 12; test hitstop yang sudah rusak di versi Rust akan diperbaiki).
4. Siklus siang-malam berulang puluhan kali → hari terus bertambah tanpa overflow/wrap salah (Task 3).
5. Bot di tepi dunia → tetap di dalam ±78 m dan tidak macet (Task 24).

---

## File Structure

```
game3d/godot/
├── project.godot
├── export_presets.cfg
├── icon.svg
├── scenes/main.tscn
├── scripts/
│   ├── main.gd            # scene root: kamera, UI, meta controls, lifecycle, bot wiring
│   ├── game.gd            # simulasi: update loop, eksekusi intent, gather/combat/progres, save timer
│   ├── world.gd           # height field, terrain mesh, prop/resource, building
│   ├── game_rng.gd        # RNG xorshift64 deterministik
│   ├── time_of_day.gd     # clock siang-malam + sky/ambient
│   ├── player.gd          # avatar, gerak, stats, attack
│   ├── inventory.gd       # ItemId, Inventory, resep, hotbar
│   ├── enemies.gd         # EnemyManager, jenis musuh, combat math
│   ├── progression.gd     # Level, QuestLog
│   ├── save_system.gd     # JSON save/load
│   ├── fx.gd              # Trauma, HitStop, Particles
│   ├── sound.gd           # sintesis SFX
│   ├── ui.gd              # HUD, craft panel, hotbar, tombol meta
│   └── bot.gd             # priority picker + IntentFrame
├── tests/
│   ├── run_tests.gd       # SceneTree runner
│   ├── test_case.gd       # base class dengan check/check_eq/check_almost
│   ├── world_test.gd, time_test.gd, player_math_test.gd, stats_test.gd,
│   ├── inventory_test.gd, crafting_test.gd, progression_test.gd,
│   ├── quests_test.gd, save_test.gd, enemies_test.gd, fx_test.gd,
│   ├── sound_test.gd, buildings_test.gd, bot_sim_test.gd
└── docs/EXPORT.md
```

Workflow CI: `game3d/.github/workflows/android.yml`.

---

### Task 1: Bootstrap Godot, test harness, repo hygiene

**Files:**
- Create: `godot/project.godot`, `godot/scenes/main.tscn`, `godot/scripts/main.gd`, `godot/tests/run_tests.gd`, `godot/tests/test_case.gd`, `godot/tests/sanity_test.gd`, `godot/icon.svg`
- Modify: `game3d/.gitignore`
- Commit juga: `docs/superpowers/specs/2026-12-16-godot-mobile-bot-design.md`, plan ini

**Interfaces:**
- Produces: binary `godot` di PATH (`/root/.local/bin/godot`), harness test yang dipakai semua task berikutnya.
- `TestCase` (tests/test_case.gd, extends RefCounted): `var failures: Array[String]`, `func check(cond: bool, msg: String) -> void`, `func check_eq(a, b, msg: String) -> void`, `func check_almost(a: float, b: float, tol: float, msg: String) -> void`.

- [ ] **Step 1: Install Godot ARM64**

```bash
mkdir -p /root/.local/bin
curl -L -o /tmp/godot.zip https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.arm64.zip
unzip -o /tmp/godot.zip -d /root/.local/bin
mv /root/.local/bin/Godot_v4.7.2-stable_linux.arm64 /root/.local/bin/godot
chmod +x /root/.local/bin/godot
godot --version
```
Expected: `4.7.2.stable...`. Jika URL 404, ambil zip arm64 dari https://godotengine.org/download/linux dan sesuaikan nama file.

- [ ] **Step 2: Tulis project.godot, scene kosong, main.gd placeholder**

`project.godot` minimal: `config_version=5`; `[application] config/name="Aetheria 3D"`, `run/main_scene="res://scenes/main.tscn"`, `config/features=PackedStringArray("4.7", "Mobile")`; `[display] window/size/viewport_width=1280`, `viewport_height=720`, `handheld/orientation="landscape"`, `window/energy_saving/keep_screen_on=true`; `[rendering] renderer/rendering_method="mobile"`.
`scenes/main.tscn`: satu node `Node3D` bernama Main dengan script `res://scripts/main.gd`.
`scripts/main.gd`: `extends Node3D` dengan komentar tujuan.

- [ ] **Step 3: Tulis harness test**

`tests/test_case.gd` sesuai Interfaces di atas (check_* mencatat pesan ke `failures`).
`tests/run_tests.gd`:

```gdscript
extends SceneTree

func _init() -> void:
	var total := 0
	var failed := 0
	var dir := DirAccess.open("res://tests")
	for f in dir.get_files():
		if not f.ends_with("_test.gd"):
			continue
		var script: Script = load("res://tests/" + f)
		var instance = script.new()
		for m in instance.get_method_list():
			if not m.name.begins_with("test_"):
				continue
			total += 1
			instance.failures.clear()
			instance.call(m.name)
			if instance.failures.is_empty():
				print("PASS ", m.name, "  (", f, ")")
			else:
				failed += 1
				print("FAIL ", m.name, "  (", f, ")")
				for msg in instance.failures:
					print("     ", msg)
	print("---")
	print(total, " tests, ", failed, " failed")
	quit(1 if failed > 0 else 0)
```

`sanity_test.gd`: satu test `test_true` yang memakai `check(true, "harness works")`.

- [ ] **Step 4: Import project dan jalankan harness**

```bash
cd godot && godot --headless --editor --quit && godot --headless -s res://tests/run_tests.gd
```
Expected: `1 tests, 0 failed`, exit code 0.

- [ ] **Step 5: Update .gitignore (di repo root game3d) dan commit**

Tambahkan: `godot/.godot/`, `godot/build/`, `*.apk`, `*.aab`, `godot/android/`.
```bash
cd /root/rzzroza/1vs1/game3d
git add .gitignore godot/ docs/superpowers/
git commit -m "feat: bootstrap Godot project and headless test harness"
```

---

### Task 2: RNG + height field

**Files:**
- Create: `godot/scripts/world.gd`, `godot/scripts/game_rng.gd`, `godot/tests/world_test.gd`

**Interfaces:**
- Produces (dipakai semua modul lain):
  - `class_name GameRng` (di game_rng.gd): `static func new_seeded(seed: int) -> GameRng`, `func next_u32() -> int`, `func unit() -> float`, `func range_i(minv: int, maxv: int) -> int`, `func range_f32(minv: float, maxv: float) -> float`
  - `class_name World` (di world.gd): `const WORLD_HALF := 80.0`, `static func hash2(x: int, z: int) -> float`, `static func value_noise(x: float, z: float) -> float`, `static func raw_height(x: float, z: float) -> float`, `static func terrain_height(x: float, z: float) -> float`, `static func terrain_normal(x: float, z: float) -> Vector3`

- [ ] **Step 1: Tulis test yang gagal** di `world_test.gd` (extends TestCase): `test_rng_range_within_bounds`, `test_rng_deterministic_per_seed`, `test_height_deterministic`, `test_height_finite_everywhere` (termasuk `Vector2(1e6, -1e6)` dan nilai ekstrem), `test_spawn_area_flat` (`abs(terrain_height(0,0)) < 0.01`), `test_height_continuous` (langkah diagonal 0.1 m, selisih < 0.5), `test_height_varies` (min-max > 1.0 di ±60), `test_normal_unit_upward`.
- [ ] **Step 2: Jalankan** `godot --headless -s res://tests/run_tests.gd` → FAIL (`World` belum ada).
- [ ] **Step 3: Implementasikan** xorshift64 (state awal `seed` atau `0x9E3779B97F4A7C15` bila 0; `unit() = next_u32() / float(0xFFFFFFFF)`) dan height field. Hash wajib memakai mask 32-bit:

```gdscript
static func hash2(x: int, z: int) -> float:
	var h := ((x & 0xFFFFFFFF) * 374761393 + (z & 0xFFFFFFFF) * 668265263) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	return float((h ^ (h >> 16)) & 0xFFFF) / 65535.0
```
`raw_height = value_noise(x*0.02+10, z*0.02+10)*5.0 + value_noise(x*0.06+40, z*0.06+40)*1.8 + value_noise(x*0.15, z*0.15)*0.5`.
`terrain_height`: kurangi `raw_height(0,0)`, flatten radius 16 (`flat = clamp(1 - dist/16, 0, 1)`), lerp ke 0; input non-finite → 0.
`terrain_normal`: beda terpusat d = 0.5, `Vector3(-dx, 2*d, -dz).normalized()`.
- [ ] **Step 4: Jalankan test** → semua PASS.
- [ ] **Step 5: Commit** `feat: port RNG and terrain height field`.

---

### Task 3: TimeOfDay + sky/ambient

**Files:**
- Create: `godot/scripts/time_of_day.gd`, `godot/tests/time_test.gd`

**Interfaces:**
- Produces: `class_name TimeOfDay extends RefCounted`; `const DAY_LENGTH_SECS := 300.0`, `NIGHT_LENGTH_SECS := 180.0`, `CYCLE_SECS := 480.0`; `var time := 0.0`, `var day := 1`; `func advance(dt: float)`, `func is_night() -> bool`, `func sun_elevation() -> float`, `func sleep_until_morning() -> void`, `func clock_text() -> String`, `static func sky_and_ambient(elevation: float) -> Array[Color]` (index 0 = sky, 1 = ambient).

- [ ] **Step 1: Tulis test gagal**: `test_cycle_wraps_and_counts_days`, `test_night_boundaries`, `test_sky_bright_at_day_dark_at_night`, `test_sleep_skips_night_only`, `test_sun_elevation_peaks_midday_dips_midnight`, `test_many_cycles_keep_day_increasing` (advance 10 × CYCLE, day == 11, time < CYCLE).
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** persis rumus Rust: night bila `time >= 300`; elevasi siang `sin(time/300*PI)`, malam `-sin(p*PI)*0.8`; warna lerp day/sunset/night `Color(140,190,235)`, `(235,160,110)`, `(12,16,34)`; ambient `(110,110,115)` ↔ `(28,32,60)`.
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: port day/night clock and sky colors`.

---

### Task 4: Player movement math

**Files:**
- Create: `godot/scripts/player.gd` (bagian math dulu), `godot/tests/player_math_test.gd`

**Interfaces:**
- Produces (static funcs di Player):
  - `static func move_dir(yaw: float, forward: float, right: float) -> Vector3` (camera-relative; `forward = (sin yaw, 0, cos yaw)`, `right = (-cos yaw, 0, sin yaw)`, normalisasi bila panjang > 1)
  - `static func clamp_to_world(pos: Vector3) -> Vector3` (x/z clamp ±78, y tetap)
  - `static func camera_pose(target: Vector3, yaw: float, pitch: float, dist: float) -> Array` → `[eye: Vector3, basis-look: Vector3]` (forward hasil rotasi yaw lalu pitch x)
  - `static func lerp_angle(a: float, b: float, t: float) -> float` (jalur terpendek)

- [ ] **Step 1: Tulis test gagal**: forward input → +Z; right input → −X; diagonal dinormalisasi; tanpa input → nol; clamp x/z tapi y tetap; camera forward menunjuk target; kamera di belakang & atas target; lerp_angle jalur terpendek (3.0 → −3.0 berakhir −3.0+TAU).
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** sesuai rumus Rust (port langsung).
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: port player movement math`.

---

### Task 5: Player.Stats

**Files:**
- Create: lanjutan `godot/scripts/player.gd`, `godot/tests/stats_test.gd`

**Interfaces:**
- Produces: `class Stats` (inner Player): konstanta `MAX_HP/MAX_HUNGER/MAX_STAMINA := 100.0`, `HUNGER_DRAIN := 0.25`, `STARVE_DAMAGE := 2.0`, `STAMINA_DRAIN := 18.0`, `STAMINA_REGEN := 12.0`; field `hp, max_hp, hunger, stamina`; `func damage(amount)`, `func is_dead() -> bool`, `func update(dt: float, sprinting: bool)`.

- [ ] **Step 1: Tulis test gagal**: damage tidak pernah membuat HP negatif dan damage negatif diabaikan; hunger mencapai 0 dan tetap; HP hanya terkuras saat kelaparan; stamina turun saat sprint, regen sebaliknya, tidak melebihi cap.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** port langsung.
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: port survival stats`.

---

### Task 6: Inventory + ItemId

**Files:**
- Create: `godot/scripts/inventory.gd`, `godot/tests/inventory_test.gd`

**Interfaces:**
- Produces: `class_name Inventory extends RefCounted`; `enum ItemId { WOOD, STONE, BERRY, FIBER, ESSENCE, AXE, PICKAXE, SWORD, SPEAR, TORCH, LANTERN, CAMPFIRE, WORKBENCH, WALL, FLOOR, BEDROLL, STEW, POTION }`; `const ALL_ITEMS: Array[int]` (18, urutan enum); `const HOTBAR_ORDER: Array[int]` (11: AXE, PICKAXE, SWORD, SPEAR, TORCH, LANTERN, CAMPFIRE, WORKBENCH, WALL, FLOOR, BEDROLL); `const ITEM_INFO: Dictionary` (id → `{"name": String, "id_str": String, "label": String}`; label singkat untuk UI, mis. "Kapak"); `func add(id: int, n: int)`, `func remove(id: int, n: int) -> bool`, `func count(id: int) -> int`, `func iter() -> Array` (`[[id, n], ...]`), `func restore(id: int, n: int)`; `static func item_name(id) -> String`, `static func item_id_str(id) -> String`, `static func item_from_str(s: String) -> int` (‑1 bila tak dikenal), `static func is_placeable(id) -> bool` (CAMPFIRE, WORKBENCH, WALL, FLOOR, BEDROLL), `static func hotbar_items(inv) -> Array[int]` (maks 10), `static func best_weapon_damage(inv) -> float` (fists 6, axe 10, pickaxe 8, sword 15, spear 20).

- [ ] **Step 1: Tulis test gagal**: add/remove/count roundtrip; remove melebihi stok gagal tanpa efek; hapus semua tidak underflow; semua id roundtrip string save; hotbar hanya item dimiliki sesuai urutan; best weapon naik sesuai gear.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** (HashMap Godot `Dictionary`).
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: port inventory and item database`.

---

### Task 7: Crafting

**Files:**
- Modify: `godot/scripts/inventory.gd`; `godot/tests/crafting_test.gd`

**Interfaces:**
- Produces: `class Recipe` (inner Inventory): `var output: int`, `var cost: Array` (`[[id, n], ...]`), `var needs_workbench: bool`, `var needs_campfire: bool`, `func cost_text() -> String`. `const RECIPES: Array[Recipe]` (13 resep persis spec). `static func recipe_for(output: int) -> Recipe` (null bila tidak ada), `static func can_craft(recipe, inv, near_workbench: bool, near_campfire: bool) -> bool`, `static func craft(recipe, inv, near_workbench, near_campfire) -> bool` (atomik).

- [ ] **Step 1: Tulis test gagal**: craft dengan bahan pas berhasil; tanpa bahan gagal tanpa efek; resep ber-stasiun butuh stasiun; setiap bahan resep bisa diperoleh (raw atau hasil resep lain).
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** 13 resep persis spec.
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: port crafting recipes`.

---

### Task 8: Progression.Level

**Files:**
- Create: `godot/scripts/progression.gd`, `godot/tests/progression_test.gd`

**Interfaces:**
- Produces: `class_name Progression`; `class Level` (inner): `var level := 1`, `var xp := 0.0`; `static func xp_to_next(level: int) -> float` (`60.0 * pow(level, 1.35)`), `func add_xp(amount: float) -> int` (jumlah level naik), `func fraction() -> float`.

- [ ] **Step 1: Tulis test gagal**: kurva XP naik; add_xp naik level dan menyimpan sisa; XP besar memberi banyak level dan fraction < 1.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan.**
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: port level progression`.

---

### Task 9: QuestLog (dengan perbaikan bug malam ke-2)

**Files:**
- Modify: `godot/scripts/progression.gd`; `godot/tests/quests_test.gd`

**Interfaces:**
- Produces: `class QuestLog` (inner): `enum QuestGoalType { GATHER, CRAFT, KILL, SURVIVE_NIGHT }`; `enum QuestEventType { GATHERED, CRAFTED, KILLED, NIGHT_SURVIVED }`; `var quests: Array`, `var index := 0`; `func current()`, `func on_event(type: int, item: int, n: int) -> Dictionary` (kosong bila tidak ada reward, `{xp, item, item_count}` bila ada), `func tracker_text() -> String`; 5 quest persis spec. NIGHT_SURVIVED menerima jumlah malam yang **sudah dilalui** (bukan nomor hari) sehingga quest target 2 baru selesai setelah malam kedua.

- [ ] **Step 1: Tulis test gagal**: gather progress dan selesai sekali; craft butuh item yang benar; kill menghitung tiap kill; `test_night_quest_needs_second_night` (malam 1 → belum selesai, malam 2 → selesai); tracker menampilkan "3/8".
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan.**
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: port quest chain with fixed night counting`.

---

### Task 10: SaveSystem

**Files:**
- Create: `godot/scripts/save_system.gd`, `godot/tests/save_test.gd`

**Interfaces:**
- Produces: `class_name SaveSystem`; `const SAVE_VERSION := 1`, `const SAVE_PATH := "user://save.json"`; `static func save_data(data: Dictionary, path: String = SAVE_PATH) -> Error`, `static func load_data(path: String = SAVE_PATH) -> Dictionary` (kosong bila tidak ada/korup/versi salah). Skema dictionary: `version, player_pos, hp, hunger, inventory, day, time, level, xp, quest_index, buildings` + opsional `stamina, max_hp, bonus_damage, quest_progress`. `load_data` wajib mengisi default untuk field yang hilang dan mengabaikan field asing.

- [ ] **Step 1: Tulis test gagal**: roundtrip; file tidak ada → kosong; korup → kosong; versi salah → kosong; **save gaya Rust tanpa field baru tetap load dengan default**; **field asing tidak membuat error**; **item id tak dikenal dalam inventory diabaikan saat diterapkan** (lihat Task 19 untuk apply; di sini uji parsing).
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** dengan `FileAccess` + `JSON`.
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: port JSON save system with backward compatibility`.

---

### Task 11: Enemy math

**Files:**
- Create: `godot/scripts/enemies.gd`, `godot/tests/enemies_test.gd`

**Interfaces:**
- Produces: `class_name EnemyManager extends RefCounted`; `const ATTACK_HALF_ANGLE := 60.0`; `enum EnemyKind { SHADE, SWIFT, BRUTE }`; `static func cone_contains(origin: Vector3, yaw: float, range_m: float, half_angle_deg: float, target: Vector3) -> bool`; `static func kind_stats(kind: int, day: int) -> Dictionary` (`hp, speed, damage, scale, body: Color, eye: Color, xp`); `static func pick_kind(rng: GameRng, day: int) -> int`; `static func drops_for_kills(kills: int) -> Array` (`[[ItemId.ESSENCE, kills]]`).

- [ ] **Step 1: Tulis test gagal**: target di depan di dalam cone; di belakang tidak; di luar jangkauan tidak; tepi cone dan rotasi; target overlap dihitung kena; hari 1 hanya Shade, hari 2 lebih bervariasi; stats tumbuh dengan hari; brute lebih kuat dari swift; drop essence.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan.**
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: port enemy kinds and cone combat math`.

---

### Task 12: FX (Trauma, HitStop, Particles)

**Files:**
- Create: `godot/scripts/fx.gd`, `godot/tests/fx_test.gd`

**Interfaces:**
- Produces: `class_name Fx`; `class Trauma` (inner): `func add(amount)`, `func update(dt)`, `func offset() -> Vector3`, `func value() -> float` (decay 1.4, max offset 0.35, skala kuadratik); `class HitStop`: `func trigger(seconds)`, `func tick(dt: float) -> bool` (true selama beku; **mengembalikan false pada tick yang menghabiskan sisa waktu**, sehingga durasi beku ≈ durasi yang diminta), `func is_active() -> bool`; `class Particles`: `func burst(pos, color, count, rng, parent)`, `func update(dt, parent)` (umur 0.45 s).

- [ ] **Step 1: Tulis test gagal**: trauma clamp 1.0 lalu decay ke 0 dan offset nol; offset terbatas; **`test_overlapping_hit_stops_keep_the_longest_freeze` versi benar**: trigger 0.08 → tick 0.05 true → trigger 0.08 → tick 0.05 true → tick 0.1 false dan tidak aktif. (Versi Rust test ini gagal; sekarang semantiknya dikunci.)
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** `tick`: jika `remaining <= 0` → false; kurangi; return `remaining > 0.0`.
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: port trauma shake and hit-stop`.

---

### Task 13: Sound synthesis

**Files:**
- Create: `godot/scripts/sound.gd`, `godot/tests/sound_test.gd`

**Interfaces:**
- Produces: `class_name SoundBank extends RefCounted`; `const SAMPLE_RATE := 44100`; `enum Sfx { CHOP, HIT, PICKUP, HURT, LEVELUP, CRAFT }`; `static func envelope(t, dur, curve) -> float`, `static func sweep(from_hz, to_hz, dur, curve, gain) -> PackedFloat32Array`, `static func noise(dur, curve, gain, rng: GameRng) -> PackedFloat32Array`, `static func mix(parts: Array) -> PackedFloat32Array`, `static func to_wav(samples: PackedFloat32Array) -> AudioStreamWAV` (PCM16 mono); `func build() -> SoundBank` (6 SFX seperti spec), `func play(sfx: int, parent: Node)`.

- [ ] **Step 1: Tulis test gagal**: efek tidak kosong, semua sample finite, ada sample `> 0.01` (terdengar), tidak clipping liar (`<= 2.0`); envelope turun ke nol.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** sintesis yang sama dengan Rust (sweep sine + noise ber-envelope).
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: port procedural sound effects`.

---

### Task 14: Terrain rendering

**Files:**
- Modify: `godot/scripts/world.gd`; Create: `godot/tests/terrain_test.gd`

**Interfaces:**
- Produces (World): `static func make_terrain_texture() -> ImageTexture` (64×64, rumus warna sama dengan Rust); `static func build_terrain(parent: Node3D) -> MeshInstance3D` (ArrayMesh 128×128 segmen, UV `x/6, z/6`, normal dari terrain_normal, material albedo texture).

- [ ] **Step 1: Tulis test gagal** (headless): mesh dibangun dengan jumlah vertex `129*129` dan surface ada; tekstur 64×64 non-kosong; semua posisi vertex finite dan y == terrain_height(x,z).
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** `ArrayMesh` (PRIMITIVE_TRIANGLES, ARRAY_VERTEX/NORMAL/TEX_UV/INDEX) dengan urutan triangle CCW menghadap +Y.
- [ ] **Step 4: Jalankan** → PASS. Lalu cek visual di VNC: `./scripts/vnc-play.sh` belum relevan; gunakan `godot --path godot --rendering-method gl_compatibility` pada Xvfb + screenshot.
- [ ] **Step 5: Commit** `feat: render procedural terrain`.

---

### Task 15: World resources (prop, respawn, collision)

**Files:**
- Modify: `godot/scripts/world.gd`; Create: `godot/tests/resources_test.gd`

**Interfaces:**
- Produces (World): `enum ResourceKind { TREE, ROCK, BUSH }`; `class ResourceNode` (inner): `var kind: int`, `var node: Node3D`, `var position: Vector3`, `var depleted := false`, `var respawn := 0.0`; `static func resource_radius(kind) -> float`, `static func resource_respawn_secs(kind) -> float`, `static func resource_gather_speed(kind) -> float`, `static func resource_prompt(kind) -> String`, `static func resource_loot(kind: int, rng: GameRng) -> Array`; `static func spawn_resources(parent: Node3D) -> Array` (160/70/90); `static func update_resources(resources: Array, dt: float) -> void`; `static func collide_player(pos: Vector3, resources: Array) -> Vector3`.

- [ ] **Step 1: Tulis test gagal**: collision mendorong player keluar dari pohon; mengabaikan node jauh & depleted; respawn menyembunyikan lalu memunculkan lagi setelah waktu; loot sesuai rentang; jumlah spawn 320.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** prop dari primitif (pohon: silinder + 2 kerucut; batu: 2 bola; semak: bola + 3 beri) memakai `MeshInstance3D` + `StandardMaterial3D` warna.
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: spawn and manage world resources`.

---

### Task 16: Buildings

**Files:**
- Modify: `godot/scripts/world.gd`; Create: `godot/tests/buildings_test.gd`

**Interfaces:**
- Produces (World): `class Building` (inner): `var kind: int`, `var node: Node3D`, `var position: Vector3`, `var yaw: float`; `static func snap_rotation(yaw) -> float` (kuartal π/2); `static func placement_position(player_pos: Vector3, player_yaw: float) -> Vector3` (3 m ke depan di permukaan terrain); `static func spawn_building(kind: int, pos: Vector3, yaw: float, parent: Node3D) -> Node3D` (null untuk item non-placeable; api unggun menambah `OmniLight3D` radius 9).

- [ ] **Step 1: Tulis test gagal**: rotasi snap ke kuartal; placement 3 m ke depan dan y = terrain; spawn dinding menghasilkan node dengan mesh; item non-placeable → null.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** bentuk primitif yang sama (api unggun, meja kerja, dinding, lantai, kasur gulung).
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: placeable buildings`.

---

### Task 17: Player node (avatar + gerak)

**Files:**
- Modify: `godot/scripts/player.gd`

**Interfaces:**
- Produces: `class_name Player extends Node3D`; `const WALK_SPEED := 4.5`, `SPRINT_SPEED := 7.5`, `GRAVITY := 22.0`, `JUMP_SPEED := 8.0`; `var stats: Stats`, `var pos: Vector3`, `var yaw := 0.0`, `var vy := 0.0`, `var grounded := true`; `static func spawn(parent: Node3D) -> Player`; `func update(dt: float, move_world: Vector3, sprint: bool, jump: bool, resources: Array) -> float` (mengembalikan kecepatan); `func try_attack() -> bool` (cooldown 0.5).

- [ ] **Step 1: Tulis test gagal** (headless, node bisa dibuat): spawn di terrain; gerak horizontal sesuai arah world; clamp di tepi dunia; gravity menarik ke terrain; jump hanya saat grounded; cooldown attack; dt besar (0.1) tidak membuat posisi y di bawah terrain.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** avatar dari primitif (torso, kepala, 4 anggota badan yang berayun saat jalan, attack swing) + simulasi.
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: player avatar and simulation`.

---

### Task 18: EnemyManager runtime

**Files:**
- Modify: `godot/scripts/enemies.gd`

**Interfaces:**
- Produces: `class Enemy` (inner): `var node: Node3D`, `var pos: Vector3`, `var hp: float`, `var kind: int`, `var xp: float`; `var enemies: Array`, `var spawn_timer := 0.0`; `func update(dt, player_pos, night, day, rng, on_hit_player: Callable, parent: Node3D) -> void`; `func damage_in_cone(player_pos, player_yaw, range_m, damage) -> Array` (mengembalikan `[{pos, xp, color}]`).

- [ ] **Step 1: Tulis test gagal** (headless): spawn hanya malam dan tidak melebihi cap; musuh menghampiri player; despawn saat siang; cone attack mengurangi HP dan membunuh; flash color.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** sesuai AI Rust (kejar sampai 1.4, serang tiap 1.2, dorongan antar musuh, spawn clamp tidak menumpuk di atas player di tepi dunia).
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: enemy AI runtime`.

---

### Task 19: Game orchestrator (game.gd)

**Files:**
- Create: `godot/scripts/game.gd`; Create: `godot/tests/game_test.gd`

**Interfaces:**
- Produces: `class_name Game extends RefCounted`; bidang state (player, inventory, time, level, quests, enemies, buildings, resources, rng, dead, hurt_cd, vignette, banner, bonus_damage, was_night, save_timer); `const INTENT_KEYS`; `static func new_game(parent: Node3D, load_save: bool = true) -> Game`; `func update(dt: float, intent: IntentFrame) -> void`; `func snapshot() -> Dictionary` (untuk bot); `func save_game() -> void`; `func apply_save(data: Dictionary) -> void`; `func sky_ambient() -> Array[Color]`.
- IntentFrame didefinisikan di `bot.gd` (Task 23); untuk task ini gunakan `class IntentFrame` sementara di game.gd dengan field yang sama, lalu dipindah ke bot.gd di Task 23 (`bot.gd` yang menjadi pemilik final).

- [ ] **Step 1: Tulis test gagal**: new_game membuat dunia; gather menambah resource saat interact held; craft intent mengubah inventory; attack membunuh musuh di depan; kill memberi XP/essence; save→load memulihkan posisi/HP/inventory/level/quest/max_hp/bonus_damage; save gaya Rust lama tetap load (max_hp/bonus damage dipulihkan dari level); dt 0.1 tidak membuat stats negatif; hunger drain.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** urutan update persis main.rs: hitstop → time → move → camera target (tanpa kamera; posisi saja) → resource respawn/gather → building proximity (campfire heal, bed sleep) → placement → enemies + hurt → attack → death/respawn → banner → save timer.
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: game simulation orchestrator`.

---

### Task 20: HUD UI

**Files:**
- Create: `godot/scripts/ui.gd`; Modify: `godot/scenes/main.tscn`

**Interfaces:**
- Produces: `class_name GameUI extends Control`; `class Hud` (inner): bar HP/hunger/stamina/XP (220×14), prompt, clock, level, quest, vignette, gather bar; `func build(parent) -> GameUI`; `func update_hud(stats, level, quest_text, clock_text, prompt, gather_progress: float)`; `func set_vignette(visible: bool)`; `func show_banner(text: String)`.

- [ ] **Step 1: Tulis test gagal** (headless, UI node bisa dibuat): semua child ada setelah build; bar width mengikuti fraksi; prompt ter-update; vignette toggle.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** dengan `Control` + `ColorRect`/`Label` + anchors (safe area), tanpa emoji.
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: mobile HUD`.

---

### Task 21: Craft panel + hotbar UI

**Files:**
- Modify: `godot/scripts/ui.gd`

**Interfaces:**
- Produces: `class CraftPanel` (inner): `func build(parent)`, `func toggle() -> void`, `func is_open() -> bool`, `func refresh(inv, near_workbench, near_campfire)`, `signal craft_requested(item_id)`; `class Hotbar` (inner): `func build(parent)`, `func refresh(items: Array, selected: int, inv)`; tombol "Craft" membuka panel.

- [ ] **Step 1: Tulis test gagal**: 13 baris resep; label & warna sesuai availability; toggle buka/tutup; hotbar 10 slot terisi sesuai order.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** overlay panel (viewer untuk bot; klik hanya untuk manusia kalau ada).
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: crafting panel and hotbar UI`.

---

### Task 22: Meta controls, pause/speed, lifecycle, wiring di main.gd

**Files:**
- Modify: `godot/scripts/main.gd`, `godot/scenes/main.tscn`, `godot/project.godot`

**Interfaces:**
- Produces: `Main` (Node3D): kamera orbit follow bot + drag sentuh (reset ke belakang bot setelah 4 s), tombol meta (Jeda, 1×/2×/4×, Suara), `game: Game`, `bot: Bot`, `ui: GameUI`, `speed_multiplier: float`; `func _notification(what)` menangani `NOTIFICATION_APPLICATION_PAUSED` / `NOTIFICATION_WM_CLOSE_REQUEST` → save + pause.

- [ ] **Step 1: Tulis test gagal** (unit untuk helper murni saja, mis. `cycle_speed()` 1→2→4→1 dan `consume_dt(dt, speed)` clamp); scene integration dicek manual headless: `godot --headless --path godot --quit-after 120` tidak error.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan**; `game_dt = clamp(dt, 0, 0.1) * speed`; pause via `get_tree().paused` dengan UI `PROCESS_MODE_ALWAYS`.
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: meta controls, camera and lifecycle`.

---

### Task 23: Bot core

**Files:**
- Create: `godot/scripts/bot.gd`; Modify: `godot/scripts/game.gd` (hapus IntentFrame sementara, import dari bot.gd)

**Interfaces:**
- Produces: `class_name Bot extends RefCounted`; `class IntentFrame` (inner) dengan field default: `move: Vector2 = Vector2.ZERO` (world-space, held), `face_yaw: Variant = null`, `sprint := false`, `jump := false`, `interact := false`, `attack := false`, `quick_eat := false`, `respawn := false`, `sleep := false`, `craft: int = -1`, `place: int = -1`, `eat: int = -1` (semua edge di-reset tiap frame oleh Game setelah dieksekusi); `enum Action { IDLE, GATHER, FIGHT, EXPLORE, CRAFT, PLACE, EAT, FLEE, SLEEP, RESPAWN }`; `var action := Action.IDLE`, `var decision_timer := 0.0`, `var stuck_timer := 0.0`, `var last_pos := Vector3.ZERO`, `var waypoint := Vector3.ZERO`; `func decide(snapshot: Dictionary, dt: float) -> IntentFrame` (re-evaluasi 0.2 s); `func priority_choice(s: Dictionary) -> int` (fungsi murni yang mengembalikan Action prioritas tertinggi, mudah diuji).

- [ ] **Step 1: Tulis test gagal**: saat dead → RESPAWN; HP < 30% dengan sup → EAT sup; hunger < 35% → EAT cepat; malam + musuh dekat → FIGHT; ada resource dekat → GATHER; tidak ada apa-apa → EXPLORE; craftable upgrade → CRAFT.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** prioritas persis spec (urutan 1–9).
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: bot priority picker core`.

---

### Task 24: Bot gather/explore + anti-stuck

**Files:**
- Modify: `godot/scripts/bot.gd`

**Interfaces:**
- Produces: `func act_gather(s, frame: IntentFrame) -> void`, `func act_explore(s, frame) -> void`, `func steer_toward(target: Vector3, s, frame: IntentFrame) -> void`, `func detect_stuck(s, dt) -> bool` (posisi tidak berubah 1 s saat bergerak → geser tangensial ±60° selama 0.5 s).

- [ ] **Step 1: Tulis test gagal**: bot bergerak menuju resource terdekat dan interact true saat dekat; waypoint berubah saat tercapai; stuck detector aktif bila posisi diam; bot tetap di dalam dunia saat waypoint di tepi (waypoint selalu ±78).
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan.**
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: bot gathering, exploration and anti-stuck`.

---

### Task 25: Bot combat/survival/sleep

**Files:**
- Modify: `godot/scripts/bot.gd`

**Interfaces:**
- Produces: `func act_fight(s, frame)`, `func act_flee(s, frame)`, `func act_eat(s, frame)`, `func act_sleep(s, frame)`.

- [ ] **Step 1: Tulis test gagal**: mendekati musuh sampai 2.2 m lalu face_yaw = arah musuh dan attack saat cooldown; HP kritis tanpa makanan → menjauh; ada api unggun dekat saat kritis → tidak menjauh; malam + HP < 35% + kasur → sleep.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan.**
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: bot combat, survival and sleep`.

---

### Task 26: Bot crafting/placement

**Files:**
- Modify: `godot/scripts/bot.gd`

**Interfaces:**
- Produces: `func act_craft(s, frame)`, `func act_place(s, frame)`; urutan upgrade: AXE, PICKAXE, SWORD, CAMPFIRE, WORKBENCH, SPEAR, LANTERN, STEW, POTION, BEDROLL, WALL, FLOOR.

- [ ] **Step 1: Tulis test gagal**: dengan bahan kapak → craft kapak; setelah punya kapak → target berikutnya; malam tanpa api unggun dan punya item → place CAMPFIRE; resep ber-stasiun tidak dipilih sebelum meja kerja ada/ditempatkan.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan.**
- [ ] **Step 4: Jalankan** → PASS.
- [ ] **Step 5: Commit** `feat: bot crafting and placement`.

---

### Task 27: Bot headless simulation test

**Files:**
- Create: `godot/tests/bot_sim_test.gd`

**Interfaces:**
- Consumes: `Game.new_game`, `Bot.decide`, `Game.update`.

- [ ] **Step 1: Tulis test** `test_bot_plays_ten_minutes`: buat `Game.new_game(parent, false)` dengan RNG seeded, loop 10 menit game time dt 1/60, `intent = bot.decide(game.snapshot(), dt); game.update(dt, intent)`.
- [ ] **Step 2: Assert**: minimal 30 resource terkumpul (hitung dari inventory), minimal punya AXE dan SWORD, minimal 1 api unggun ditempatkan, minimal 3 musuh terbunuh, minimal 2 quest selesai, HP pernah di atas 0 (tidak mati permanen), tidak ada error.
- [ ] **Step 3: Jalankan** → mungkin FAIL; tuning konstanta bot sampai PASS stabil (jalankan 3 seed berbeda).
- [ ] **Step 4: Jalankan seluruh suite** → PASS.
- [ ] **Step 5: Commit** `test: bot plays a full session headless`.

---

### Task 28: Android export + CI

**Files:**
- Create: `godot/export_presets.cfg`, `game3d/.github/workflows/android.yml`, `godot/icon.svg`
- Modify: `godot/project.godot` (icon, package)

**Interfaces:**
- Produces: workflow `build-android` yang menghasilkan artifact `aetheria3d.apk`; preset "Android" package `com.rzzroza.aetheria3d`, version 0.1.0 (code 1), arsitektur `arm64-v8a`, `gradle_build/use_gradle_build=false`.

- [ ] **Step 1: Tulis export preset + workflow**

`android.yml` (ringkas):
```yaml
name: build-android
on: [workflow_dispatch, push]
jobs:
  apk:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with: { distribution: temurin, java-version: '17' }
      - uses: android-actions/setup-android@v3
      - run: sdkmanager "platform-tools" "build-tools;35.0.0" "platforms;android-35"
      - uses: chickensoft-games/setup-godot@v2
        with: { version: 4.7.2, use-dotnet: false, include-templates: true }
      - run: |
          cd godot
          godot --headless --editor --quit || true
          godot --headless --export-debug "Android" ../build/aetheria3d.apk
      - uses: actions/upload-artifact@v4
        with: { name: apk, path: build/aetheria3d.apk }
```

- [ ] **Step 2: Test lokal yang bisa**: `godot --headless --path godot --editor --quit` lalu pastikan preset terbaca: `godot --headless --path godot --export-debug "Android" /tmp/test.apk` → di mesin ini diharapkan GAGAL karena SDK x86_64 tidak ada; catat output bahwa kegagalan hanya soal SDK (bukan preset salah).
- [ ] **Step 3: Push dan jalankan CI** (push memakai kredensial sesi; token tidak pernah disimpan di repo atau remote URL)

```bash
git push origin main
curl -s -H "Authorization: Bearer $GITHUB_TOKEN" \
  "https://api.github.com/repos/rzzroza/aetheria-3d/actions/runs?per_page=1" | head -c 600
```
Expected: run `build-android` sukses dan artifact APK tersedia. Jika SDK tidak terdeteksi Godot, tambahkan env `ANDROID_HOME`/`ANDROID_SDK_ROOT` dan editor setting sesuai dokumentasi Godot, lalu push ulang.

- [ ] **Step 4: Unduh artifact** via GitHub API ke `game3d/build/aetheria3d.apk` dan verifikasi `unzip -l` berisi `AndroidManifest.xml` + `lib/arm64-v8a/libgodot_android.so`.
- [ ] **Step 5: Commit** `feat: Android export preset and CI workflow`.

---

### Task 29: iOS preset, docs, final verification

**Files:**
- Create: `godot/docs/EXPORT.md`; Modify: `godot/export_presets.cfg`, `README.md` (game3d)

**Interfaces:**
- Produces: preset iOS (placeholder team id, catatan butuh macOS + Xcode) dan dokumentasi: cara menjalankan lokal, cara test, cara export Android (CI), cara export iOS (Mac), kontrol meta.

- [ ] **Step 1: Tulis dokumentasi dan preset iOS.**
- [ ] **Step 2: Jalankan verifikasi penuh**: `godot --headless -s res://tests/run_tests.gd` (semua PASS), `godot --headless --path godot --quit-after 300` (tidak error), bot sim 3 seed.
- [ ] **Step 3: Cek visual akhir** di VNC + screenshot.
- [ ] **Step 4: Push final** dan pastikan CI hijau.
- [ ] **Step 5: Commit** `docs: mobile port usage and export guide`.

---

### Task 30: HD texture set

**Files:**
- Create: `godot/assets/textures/*.png` (generated), `godot/scripts/textures.gd`
- Modify: `godot/scripts/world.gd`, `godot/scripts/ui.gd`

**Interfaces:**
- Produces: `class_name Textures`: `static func terrain_albedo() -> Texture2D`, `wood() -> Texture2D`, `stone() -> Texture2D`, `leaf() -> Texture2D`, `ui_panel() -> Texture2D`; semua file PNG 1024/2048 di `godot/assets/textures/`, di-load dengan `preload`/`load`. Fallback ke tekstur prosedural lama bila file tidak ada.

- [ ] **Step 1: Generate tekstur** dengan `craft-anything.assets_image_generate` (atau `generate_image`): rumput tanah seamless, kulit kayu, batu abu-abu, dedaunan, panel UI gelap. Prompt menyebut "seamless tileable, game texture, PBR albedo, top-down, no shadows, no text".
- [ ] **Step 2: Tulis test gagal**: setiap texture tersedia, ukuran ≥ 1024, non-kosong.
- [ ] **Step 3: Pasang** ke material terrain/prop/UI (StandardMaterial3D albedo + roughness/metalness sesuai bahan).
- [ ] **Step 4: Jalankan test + cek visual** di VNC.
- [ ] **Step 5: Commit** `feat: HD generated textures`.

### Task 31: GLB models for props and enemies

**Files:**
- Create: `godot/assets/models/*.glb` (generated), `godot/scripts/models.gd`
- Modify: `godot/scripts/world.gd`, `godot/scripts/enemies.gd`, `godot/scripts/player.gd`

**Interfaces:**
- Produces: `class_name Models`: `static func tree() -> PackedScene`, `rock()`, `bush()`, `shade()`, `swift()`, `brute()`, `campfire()`, `workbench()`, `bedroll()`; tiap fungsi fallback ke mesh primitif bila GLB tidak ada.

- [ ] **Step 1: Generate model** dengan `craft-anything.assets_model_generate` untuk tiap prop/musuh (prompt gaya konsisten: "low-poly stylized-realistic, game-ready, single mesh, no rig").
- [ ] **Step 2: Tulis test gagal**: GLB terbaca `ResourceLoader.exists`, scene dapat diinstansiasi, fallback bekerja bila path salah.
- [ ] **Step 3: Pasang** sebagai ganti mesh primitif (skala disesuaikan collision radius yang sudah ada).
- [ ] **Step 4: Jalankan test + cek visual.**
- [ ] **Step 5: Commit** `feat: generated 3D models with primitive fallback`.

### Task 32: Rendering quality pass

**Files:**
- Modify: `godot/project.godot`, `godot/scripts/main.gd`, `godot/scripts/world.gd`

**Interfaces:**
- Produces: setting render Mobile dengan bayangan directional aktif, glow, fog, tone mapping ACES/Filmic, sky gradient prosedural, terrain 192×192 segmen (naik dari 128), material roughness/metalness yang benar.

- [ ] **Step 1: Tulis test gagal** untuk fungsi murni baru (mis. konversi elevasi → warna sky, konfigurasi environment yang dikembalikan sebagai Dictionary).
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** `WorldEnvironment` (fog, glow, tone map), `DirectionalLight3D` dengan shadow, `Sky` prosedural, dan naikkan resolusi terrain; jaga fps dengan mengecilkan shadow atlas bila perlu.
- [ ] **Step 4: Jalankan test + ukur fps di VNC** (target ≥ 30 fps software rendering, harus jauh lebih tinggi di GPU HP).
- [ ] **Step 5: Commit** `feat: rendering quality pass`.

### Task 33: Avatar and UI polish

**Files:**
- Modify: `godot/scripts/player.gd`, `godot/scripts/ui.gd`

**Interfaces:**
- Produces: avatar dengan material lebih halus (kulit, baju, rambut) + animasi jalan/serang tetap prosedural; HUD dengan panel semi-transparan, font lebih besar untuk HP, ikon tombol yang jelas.

- [ ] **Step 1: Tulis test gagal**: elemen UI baru ada, ukuran bar/tombol memenuhi minimum sentuh 48 px.
- [ ] **Step 2: Jalankan** → FAIL.
- [ ] **Step 3: Implementasikan** polish visual dan ukuran UI mobile.
- [ ] **Step 4: Jalankan test + cek visual.**
- [ ] **Step 5: Commit** `feat: avatar and mobile UI polish`.

### Task 34: Size and performance verification

**Files:**
- Modify: `godot/docs/EXPORT.md`

- [ ] **Step 1: Ukur** ukuran project dan APK; pastikan masih jauh di bawah 5 GB (catat angka).
- [ ] **Step 2: Ukur** fps di VNC dan jumlah draw call; catat di dokumentasi.
- [ ] **Step 3: Jalankan seluruh suite + bot sim** → PASS.
- [ ] **Step 4: Push** dan pastikan CI menghasilkan APK final.
- [ ] **Step 5: Commit** `docs: final size and performance numbers`.
