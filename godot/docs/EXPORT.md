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
├── icon.svg             # ikon aplikasi
├── assets/              # aset HD CC0: models/ textures/ audio/ sky/ + CREDITS.md
├── scenes/main.tscn     # scene utama: kamera + layer UI
├── scripts/             # game (simulasi), world, player, inventory, enemies, progression,
│                        # save, fx, sound, ui, bot, main
├── tests/               # test runner headless + suite per sistem
└── docs/EXPORT.md       # dokumen ini (PROFILING.md untuk performa)
```

## Ukuran & performa

Diukur 2026-12-17 di mesin dev (aarch64 Linux). Satuan MB/KB di sini desimal
(1 MB = 1.000.000 byte), bukan MiB. Angka fps lokal memakai rasterizer
software, jadi bukan acuan HP; fps nyata harus diukur di device.

| Item | Nilai |
|---|---|
| Ukuran project `godot/` (tanpa `.godot/` dan `build/`) | 119 MB (118.969.286 byte) |
| Import cache `godot/.godot/` (di-ignore) | ±169 MB, dibangun ulang oleh `--import` |
| Aset committed di `godot/assets/` | 118,2 MB, 359 file: model 54,8 MB, tekstur 42,1 MB, audio 18,4 MB, sky 3,2 MB + CREDITS.md |
| Vault lokal `game3d/.vault/` (di-ignore, tidak dikirim) | 5,40 GB (5.396.283.828 byte), 547 file, 183 set tekstur 4k |
| APK terakhir yang di-build | 28,4 MB (28.417.117 byte, `build-final/aetheria3d.apk`) |

- APK di atas dibangun sebelum asset pass terakhir: ukuran final wajib diambil
  dari artifact CI setelah push. Workflow `build-android` harus hijau dan
  artifact `apk` berisi `build/aetheria3d.apk`.
- Vault 5-10 GB adalah budget perpustakaan lokal, bukan target APK: Play
  membatasi base APK sekitar 200 MB (total ±4 GB dengan asset delivery), jadi
  hanya aset yang di-wire ke `godot/assets/` yang ikut dikirim. Detail:
  `docs/vault.md` di root repo.
- Kredit aset CC0: `godot/assets/CREDITS.md`.
- Working tree repo besar karena `target/` (cache build Rust) dan `.vault/` -
  keduanya di-ignore, bukan bagian aplikasi Godot yang dikirim.
- Test: jalankan harness headless (lihat atas); baris terakhir harus
  `N tests, 0 failed`. Smoke 300 frame (`--quit-after 300`) tanpa error.
  Angka fps lokal Xvfb (rasterizer software) bukan acuan HP.

### Target fps 60 / 90 / 120

Preset kualitas di menu (`user://settings.cfg`, section `graphics`, key
`quality` = 0/1/2) memasang plafon `Engine.max_fps` 60/90/120:

| | Rendah (60) | Sedang (90) | Tinggi (120) |
|---|---|---|---|
| Shadow matahari | off | on, 2048, 2 split 45 m | on, 2048, 2 split 45 m |
| Glow | off | on, intensity 0.3 | on, intensity 0.4 |
| MSAA 3D | off | off | 2x |
| Terrain segmen | 96 | 128 | 192 |
| Cap partikel debris | 24 | 48 | 96 |
| 3D resolution scale | 0,75 | 1,0 | 1,0 |

Panel HP tetap penentu akhir (60 Hz menghentikan semua preset di 60 fps).
Tabel lengkap, cara mengukur fps/p95 di device, dan checklist profiling ada di
`godot/docs/PROFILING.md`.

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
