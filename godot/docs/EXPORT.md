# Menjalankan, Test & Export Aetheria 3D (Godot)

Panduan singkat untuk port mobile Aetheria 3D di `game3d/godot/`: cara menjalankan di
lokal, menjalankan test headless, dan mengekspor ke Android / iOS. Versi desktop Rust
ada di root `game3d/` dan tetap berjalan seperti biasa.

## Ringkasan

| Item | Nilai |
|---|---|
| Engine | Godot 4.7.2 stable (GDScript saja, tanpa C#/.NET) |
| Nama aplikasi | Aetheria 3D |
| Versi | 0.1.0 (version code / build 1) |
| Package / bundle id | `com.rzzroza.aetheria3d` (Android dan iOS) |
| Orientasi | Landscape |
| Renderer | Mobile (VRAM compression ETC2/ASTC) |
| Save | `user://save.json` (autosave tiap 30 detik + saat aplikasi di-pause/ditutup, bukan tombol Jeda) |
| Preset export | `Android` dan `iOS` di `godot/export_presets.cfg` |

## Menjalankan di lokal

```bash
cd game3d
godot --path godot
```

- Butuh Godot 4.7.2 dan layar (desktop atau VNC).
- Di mesin dev ini binary Godot arm64 ada di `/root/.local/bin/godot` (Linux aarch64).
- Game langsung dimainkan bot; pemain hanya mengatur kontrol meta (lihat di bawah).
- Progress tersimpan di `user://save.json` (di Linux: `~/.local/share/godot/app_userdata/Aetheria 3D/save.json`).

## Menjalankan test

```bash
cd game3d
godot --headless --path godot -s res://tests/run_tests.gd
```

Test runner memuat semua `godot/tests/*_test.gd`, mencetak `PASS` per test dan keluar
dengan kode non-zero bila ada yang gagal (dipakai sebagai gate CI). Baris terakhir harus
`N tests, 0 failed`. Durasi ±3 menit karena `bot_sim_test` memainkan 10 menit waktu game
pada beberapa seed.

Pemeriksaan tambahan yang murah:

```bash
godot --headless --path godot --import          # scan & import resource, lalu keluar
godot --headless --path godot --quit-after 300  # smoke: jalan 300 frame tanpa error
```

## Export Android

CI: `.github/workflows/android.yml` (workflow `build-android`) jalan di setiap push dan
`workflow_dispatch`. Isinya: test headless, lalu export APK. Unduh artifact `apk`
(berisi `build/aetheria3d.apk`) dari halaman run GitHub Actions.

Export lokal butuh Android SDK (`platform-tools`, `build-tools;35.0.0`,
`platforms;android-35`), JDK 17, dan Godot export templates untuk Android:

```bash
cd game3d/godot
mkdir -p ../build
godot --headless --export-debug "Android" ../build/aetheria3d.apk
```

Preset Android hanya membangun `arm64-v8a`. `--export-debug` menghasilkan APK debug
yang bisa langsung dipasang; untuk rilis pakai `--export-release` dengan keystore
sendiri (kredensial tidak disimpan di repo).

## Export iOS

iOS hanya bisa di-build dari **macOS + Xcode**: Godot mengekspor project Xcode, lalu
Xcode yang menandatangani dan membungkusnya menjadi `.ipa`. Preset `iOS` sudah
disiapkan di `godot/export_presets.cfg` dengan parameter yang sama dengan Android:

- `application/app_store_team_id=""` - placeholder; isi dengan Team ID 10 karakter
  dari akun Apple Developer.
- `application/bundle_identifier="com.rzzroza.aetheria3d"`.
- `application/short_version="0.1.0"`, `application/version="1"`.
- `application/min_ios_version="14.0"` (renderer Metal butuh iOS 14+).
- `architectures/arm64=true`, `exclude_filter="tests/*"`.

Langkah di Mac:

1. Install Godot 4.7.2 + export templates (termasuk `ios.zip`), Xcode, dan Command
   Line Tools.
2. Isi Team ID dan (bila perlu) provisioning profile di preset iOS - lewat editor
   (Project > Export) atau langsung di `export_presets.cfg`.
3. Export:

```bash
cd game3d/godot
mkdir -p ../build
godot --headless --export-release "iOS" ../build/aetheria3d.ipa
```

Alternatif: set `application/export_project_only=true` untuk hanya menghasilkan
project Xcode, lalu buka di Xcode untuk mengatur signing dan arsip manual.

Belum ada build iOS di CI karena butuh runner macOS (dan Xcode).

## Kontrol meta

Yang bisa dilakukan pemain hanya mengatur meta - bot yang memainkan game:

| Kontrol | Aksi |
|---|---|
| Jeda / Lanjut (Esc) | pause / resume simulasi; UI tetap responsif saat pause |
| 1× / 2× / 4× (F) | kecepatan simulasi (waktu game), UI dan kamera tetap real-time |
| Suara / Bisu (M) | mute / unmute bus Master |
| Drag layar (atau klik kanan + geser mouse) | orbit kamera; pitch dibatasi; kamera kembali ke belakang player setelah 4 detik tanpa drag |

- Safe area (notch / gesture bar) diterapkan ke HUD dan tombol meta.
- Saat aplikasi ke background atau ditutup: game menyimpan lalu pause (event lifecycle
  `NOTIFICATION_APPLICATION_PAUSED` / quit); kembali ke foreground melanjutkan, kecuali
  pemain sendiri yang menekan Jeda. Tombol Jeda manual tidak menyimpan.
- Shortcut keyboard (Esc / F / M) hanya untuk development desktop; tombolnya tetap
  bisa ditekan di layar sentuh.

## Bot

Bot memainkan seluruh loop survival-crafting secara otomatis. Tiap 0,2 detik ia memilih
satu aksi dengan prioritas (dari `scripts/bot.gd`):

1. Tumbang -> bangkit (respawn).
2. HP kritis -> makan makanan terbaik, atau lari bila tidak punya makanan.
3. Lapar dan punya makanan -> makan cepat.
4. Malam dan ada musuh dekat -> kejar dan serang; kabur bila nyaris mati tanpa makanan.
5. Bisa craft upgrade berikutnya atau target quest -> craft.
6. Butuh bangunan (campfire, workbench, kasur gulung) -> tempatkan.
7. Ada resource dalam 40 m -> dekati dan gathering.
8. Malam, HP rendah, kasur gulung sudah ada -> tidur.
9. Selain itu -> jelajah ke waypoint acak.

Bot bergerak dengan steering ke target, sprint saat mengejar musuh, dan punya anti-stuck:
setelah 1 detik tidak bergerak, ia menyamping ±60 derajat selama 0,5 detik. Bot tidak
menyentuh state game langsung: ia menghasilkan `IntentFrame` yang dieksekusi `game.gd`
lewat jalur yang sama dengan aksi UI (mis. tombol craft).

## Struktur

```text
godot/
├── project.godot        # konfigurasi project (resolusi 1280x720, landscape, mobile)
├── export_presets.cfg   # preset Android dan iOS
├── icon.svg             # satu-satunya file aset (ikon aplikasi)
├── scenes/main.tscn     # scene utama: kamera + layer UI
├── scripts/             # game (simulasi), world, player, inventory, enemies, progression,
│                        # save, fx, sound, ui, bot, main
├── tests/               # test runner headless + suite per sistem
└── docs/EXPORT.md       # dokumen ini
```

## Ukuran & performa

Diukur 2026-12-17 di mesin dev (aarch64 Linux). Satuan MB/KB di sini desimal
(1 MB = 1.000.000 byte), bukan MiB. Angka fps lokal memakai rasterizer
software, jadi bukan acuan HP; fps nyata harus diukur di device.

| Item | Nilai |
|---|---|
| Ukuran project `godot/` (tanpa `.godot/` dan `build/`) | 378 KB (377.933 byte; ±0,7 MB di disk) |
| Import cache `godot/.godot/` (di-ignore) | 11 KB |
| Aset committed | `icon.svg` 367 B + placeholder README (tidak ada PNG/GLB) |
| APK CI terakhir (sebelum art pass) | 28,4 MB (28.396.188 byte) |
| APK CI final (commit `41515be`, semua art pass + hardening) | 28,4 MB (28.417.117 byte) |
| - isi project di dalam APK (`assets/`) | 95 KB |
| - library native Godot arm64 (uncompressed) | 77,6 MB (2 file) |

- Budget ukuran aplikasi 5 GB: APK 28,4 MB sekitar 0,6% budget, source project di
  bawah 1 MB. Masih sangat jauh di bawah batas.
- Working tree repo sekitar 6,5 GB hampir seluruhnya `target/` (cache build Rust,
  di-ignore) - bukan bagian aplikasi Godot yang dikirim.
- Cache `user://` tidak tumbuh tanpa batas: `texture_cache/v1/` maksimal 5 PNG
  512x512 (755 KB total: `ui_panel` 84 KB, `leaves` 146 KB, `bark` 153 KB,
  `terrain_grass` 171 KB, `rock` 180 KB); nama file tetap dan ditimpa, versi
  direktori bisa di-bump bila painter berubah. `shader_cache/` sekitar 4 MB
  dikelola engine.
- Performa lokal di Xvfb 1280x720 (Vulkan lavapipe, software): 1,4 fps,
  640 draw call, 257.924 primitive, 848 object. Target 60 fps di HP mid-range
  (Mobile renderer), jadi angka fps final wajib diukur di device.
- Test: `262 tests, 0 failed`; smoke 300 frame (`--quit-after 300`) tanpa error.
- APK final setelah art pass: ukurannya dicatat setelah run GitHub Actions pada push
  selesai; workflow `build-android` harus hijau dan artifact `apk` berisi
  `build/aetheria3d.apk`. Angka di tabel di atas berasal dari APK CI terakhir
  sebelum art pass, jadi bukan ukuran final.

## iOS via CI

Workflow `.github/workflows/ios.yml` (`build-ios`) berjalan di `workflow_dispatch` dan
push ke `main` yang menyentuh `godot/**` (runner macOS, timeout 20 menit). Ia menjalankan
test headless, lalu mengekspor preset `iOS` secara `--export-debug` dengan tweak
workspace-only `application/export_project_only=true` (tanpa codesign/Team ID), lalu
mengunggah artifact `ios-xcode-project` berisi `aetheria3d-ios-xcode.zip` (project Xcode).
Artifact ini bukti build iOS terkompilasi, tapi **tidak ditandatangani** dan **belum
terverifikasi sampai workflow benar-benar jalan di GitHub Actions**.

Untuk install di device / TestFlight / App Store tetap butuh Mac + Xcode + akun Apple
Developer: isi Team ID & provisioning profile di preset `iOS`, kembalikan
`export_project_only=false` (atau arsip manual dari project Xcode), lalu signing dan
export `.ipa` rilis.
