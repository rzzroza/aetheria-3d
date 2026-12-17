# Profiling Performa di Android

Cara mengukur fps Aetheria 3D di HP, spesifikasi preset kualitas, checklist
profiling, lever tuning dan resep uji. Angka fps hanya sah bila hasil ukur di
device; selain itu ditulis "belum diukur".

Konteks: renderer Mobile, 1280x720 landscape; shadow 2048, soft shadow 1,
anisotropic 4x (`project.godot`); sun 2 split/45 m, glow 0.4, fog 0.008, ACES
(`scripts/graphics.gd`); terrain 192x192 segmen (~37k vertex), 320 prop resource,
debris `Fx.Particles`. Belum ada `settings.cfg` atau `Label3D` di repo; fps lokal
Xvfb bukan acuan HP.

## 1. Mengukur fps di HP

Prasyarat: APK debug terpasang, USB debugging aktif, `adb devices` mendeteksi HP.

**Remote debugger dari editor.** Buka project di Godot 4.7.2, colok HP, jalankan
lewat "Run on Android device" (one-click deploy) atau pasang APK
`--export-debug` lalu buka manual, lalu pantau panel **Debugger > Monitors**:
fps (`Engine.get_frames_per_second()`), frame time (delta), process
(`Performance.TIME_PROCESS`), draw calls (`RENDER_TOTAL_DRAW_CALLS_IN_FRAME`),
primitives (`RENDER_TOTAL_PRIMITIVES_IN_FRAME`), video mem
(`RENDER_VIDEO_MEM_USED`).

GPU time (0 bila driver tidak mendukung timestamp query): aktifkan
`RenderingServer.viewport_set_measure_render_time(vp, true)`, baca
`viewport_get_measured_render_time_gpu(vp)` / `_cpu(vp)` dengan `vp` =
`get_viewport().get_viewport_rid()`.

**adb.**

```bash
adb shell getprop ro.product.model          # device
adb shell getprop ro.build.version.release  # Android
adb shell getprop ro.board.platform         # SoC family
adb logcat -s godot > run.log               # error, shader, OOM
adb shell dumpsys gfxinfo com.rzzroza.aetheria3d  # p50/p90/p95/p99 frame time
adb shell dumpsys thermalservice            # thermal tiap 10 detik
adb shell dumpsys battery                  # level, suhu, charging
```

GPU: cetak `RenderingServer.get_video_adapter_name()` sekali saat boot. `gfxinfo`
mengukur frame window aplikasi (termasuk kompositor UI): cocok untuk jank dan
p95; FPS internal tetap dari monitor/overlay.

**Overlay fps in-game** (bila nanti ditambahkan), aktif hanya dengan argumen
`--perf-overlay`; p95 = indeks 95% dari 600 delta terakhir setelah sort, buang
30 detik pertama (cold start, kompilasi shader):

```gdscript
func _process(delta: float) -> void:
	_samples.append(delta * 1000.0)
	if _samples.size() > 600:
		_samples.pop_front()
	var sorted := _samples.duplicate()
	sorted.sort()
	label.text = "%d fps | p95 %.1f ms" % [
		Engine.get_frames_per_second(), sorted[int(sorted.size() * 0.95)]]
```

## 2. Spesifikasi preset kualitas

Setting: `user://settings.cfg`, section `graphics`, key `quality` = 0 (Rendah) /
1 (Sedang) / 2 (Tinggi). Terapkan saat boot (sebelum world dibangun) dan saat
diubah. `Engine.max_fps` = target; vsync tetap mengikuti panel.

| Parameter | Rendah (60) | Sedang (90) | Tinggi (120) |
|---|---|---|---|
| `Engine.max_fps` (panel min) | 60 (60 Hz) | 90 (90 Hz) | 120 (120 Hz) |
| Sun shadow / map | off (1024 bila on) | on / 2048 | on / 2048 |
| Split / jarak / split_1 | 1 / 20 m / 1.0 | 2 / 45 m / 0.15 | 2 / 45 m / 0.15 |
| Soft shadow filter | 0 | 1 | 1 |
| Glow | off | on, intensity 0.3 | on, intensity 0.4 |
| MSAA 3D | off | off | 2x |
| Fog | on, sky_affect 0 | on, density 0.008 | on, density 0.008 |
| Terrain segments | 96 (~9,4k vertex) | 128 (~16,6k) | 192 (~37k) |
| Cap debris partikel hidup | 24 | 48 | 96 |
| Filter / anisotropy | linear + mipmap / off | linear + mipmap / 2x | linear + mipmap / 4x |
| 3D resolution scale | 0.75 | 1.0 | 1.0 |

- Panel 60 Hz menghentikan semua preset di 60 fps; 90/120 butuh panel 90/120 Hz
  (`DisplayServer.screen_get_refresh_rate()`).
- Preset mengubah plafon, bukan janji angka: device dan suhu menentukan fps
  nyata. Di bawah target setelah 10 menit = turunkan preset.
- Setting project/import (shadow atlas, anisotropic) diterapkan sebelum scene
  pertama; terrain dibangun ulang hanya saat startup, bukan di tengah permainan.

## 3. Checklist profiling per device

| Field | Nilai |
|---|---|
| Model / SoC / GPU / RAM / Android / preset | belum diukur |
| fps min / avg (10 menit bot) / p95 | belum diukur |
| Suhu setelah 10 / 20 / 30 menit | belum diukur |
| Baterai turun (%) setelah 30 menit | belum diukur |
| Catatan (throttle, crash, jank) | belum diukur |

**CPU-bound vs GPU-bound.**

- fps tidak naik saat `scaling_3d/scale` diturunkan -> CPU-bound (draw call,
  script, fisika); fps naik -> GPU fill-bound.
- `TIME_PROCESS` tinggi -> CPU script (bot, AI musuh, update prop); draw call
  tinggi dengan process rendah -> CPU render; GPU time tinggi -> shadow/geometry.

**Tersangka khas game ini.**

1. Shadow directional: caster digambar ulang ke atlas 2048 + PCF.
2. Glow: pass blur fullscreen di 720p.
3. Partikel debris: tiap kubus punya `BoxMesh` + material sendiri
   (`scripts/fx.gd`) = satu draw call per partikel.
4. Draw call prop: 320 resource prop, node dan material masing-masing.
5. Terrain: satu mesh ~37k vertex (mahal di vertex, murah di draw call).
6. Label3D (belum ada): ~2 draw call per label, tidak ter-instance; wajib pool.
7. Bot dan spawn musuh malam (tiap 4,5 detik) di main thread.

## 4. Lever tuning

Urutan prioritas adalah perkiraan dari mekanisme render, bukan hasil ukur;
semua gain belum diukur sampai ada angka device.

| Prioritas | Lever | Lokasi | Gain |
|---|---|---|---|
| 1 | Matikan sun shadow (atau map 1024, 1 split) | `graphics.gd sun_settings()` | belum diukur |
| 2 | Turunkan 3D resolution scale | `rendering/scaling_3d/scale` | belum diukur |
| 3 | Matikan glow | `graphics.gd environment_settings()` | belum diukur |
| 4 | Cap partikel + share mesh/material | `scripts/fx.gd Particles.burst()` | belum diukur |
| 5 | Kurangi terrain segments | `scripts/world.gd TERRAIN_SEGMENTS` | belum diukur |
| 6 | Matikan anisotropy | `textures/default_filters/anisotropic_filtering_level` | belum diukur |
| 7 | Matikan MSAA / fog | `msaa_3d`, `fog_enabled` | belum diukur |

Lever 4 baru berguna setelah cap diterapkan: material bersama mengubah N draw
call menjadi 1 per burst.

## 5. Resep menguji satu preset

```bash
cd game3d/godot
godot --headless --export-debug "Android" ../build/aetheria3d.apk
adb install -r ../build/aetheria3d.apk
adb shell am start -n com.rzzroza.aetheria3d/com.godot.game.GodotApp
adb logcat -s godot > run.log &
```

1. Pilih preset di UI kualitas (atau tulis `quality=N` di `user://settings.cfg`
   lewat `adb shell run-as com.rzzroza.aetheria3d`), tutup lalu buka ulang app
   untuk memastikan setting terbaca dari `settings.cfg`.
2. Biarkan bot bermain 10 menit tanpa menyentuh layar (kondisi charge normal).
3. Tiap menit catat fps min/avg dan p95; tiap 10 detik `dumpsys thermalservice`;
   suhu dan baterai di menit 10/20/30.
4. Ulangi preset yang sama 2 kali (variasi < 10% baru valid), ganti preset dan
   device, lalu isi tabel checklist. Preset lolos bila p95 stabil di bawah
   budget (16,7 / 11,1 / 8,3 ms) selama menit 20-30, bukan hanya di awal.
