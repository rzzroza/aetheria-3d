# Aetheria 3D Mobile (Godot) — Bot Auto-Play Port

Status: menunggu approval
Tanggal: 2026-12-16

## Intent

Aetheria 3D sekarang adalah game survival-crafting desktop (Rust + Fyrox, 10 modul,
±4.650 baris) di `game3d/`. Tujuannya: membuat **aplikasi HP (Android dulu, iOS siap)**
dari game yang sama, di mana **bot memainkan seluruh loop permainan secara otomatis**.
Pemain hanya mengawasi dan mengatur kontrol meta (kecepatan, jeda, suara, kamera).

Versi Godot ditulis sebagai project baru di `game3d/godot/` (satu repo dengan versi
Rust). Versi Rust tidak diubah.

## Goals

- Port 1:1 semua sistem gameplay dari Rust ke Godot 4 + GDScript: dunia & terrain
  prosedural, player & avatar, stats survival, inventory/crafting/hotbar/placement,
  musuh malam & combat, progression (level/XP + quest chain), save/load, FX
  (trauma shake, hit-stop, partikel), SFX prosedural, siklus siang-malam.
- Bot memainkan game tanpa henti dengan priority picker (lihat bawah).
- UI ramah HP: landscape, HUD dengan safe area, tombol meta.
- APK Android dibangun lewat GitHub Actions (runner x86_64) dari project yang sama;
  export preset iOS disiapkan. (Mesin ini aarch64 di dalam proot Termux/Android,
  jadi build-tools Android SDK resmi yang x86_64 tidak bisa dijalankan langsung.)

## Non-Goals

- Bukan redesign mekanik: angka dan aturan harus sama dengan versi Rust.
- Bukan multiplayer, bukan cloud save, bukan akun.
- Bukan kontrol sentuh gameplay manual (bot yang main); sentuh hanya untuk meta + kamera.
- Build iOS tidak dihasilkan di sini (butuh macOS + Xcode).

> **Revisi 2026-12-16 (keputusan pemilik):** non-goal "tetap primitif prosedural"
> dicabut. Budget ukuran aplikasi sampai **5 GB**, target visual **sebagus dan se-HD
> mungkin, semirip game realistis pada umumnya**. Aset boleh digenerate dengan tool
> yang tersedia di environment (`generate_image`, `craft-anything.assets_image_generate`
> untuk tekstur/PNG HD, `craft-anything.assets_model_generate` untuk model GLB
> game-ready) dan diimpor ke Godot. Primitif prosedural tetap dipakai sebagai
> placeholder sampai art pass, dan sebagai fallback bila tool aset gagal.
> Batas jujur: hasilnya akan jauh lebih bagus dari primitif, tapi bukan fotoreal
> AAA - kualitas dibatasi tool generasi aset dan renderer mobile.

## Anti-Goals

- Bot yang tidak benar-benar maju (jalan-jalan tanpa gather/craft) — aplikasinya jadi
  tidak ada gunanya.
- Port yang diam-diam mengubah angka Rust tanpa alasan.
- Aplikasi yang bocor memori/akumulasi node saat ditinggal berjam-jam.

## Constraints

- Godot 4.x, **GDScript saja** (export mobile paling sederhana, tanpa .NET runtime).
- Target 60 fps di HP mid-range: Mobile renderer, 320 prop low-poly, bayangan prop mati
  (seperti aslinya), satu directional light + point light obor.
- Semua aset prosedural, tanpa file gambar/model/audio eksternal.
- Mesin ini belum punya Godot, JDK, Android SDK: instalasi toolchain perlu approval
  pengguna saat fase build.

## Approaches

1. **Cara port** — (A) port penuh 1:1 ke Godot, bot menggantikan lapisan input
   [DIPILIH]; (B) port tipis hanya dunia+musuh+HUD+bot; (C) tetap Fyrox [ditolak:
   Fyrox hanya desktop, tidak bisa ke HP].
2. **Otak bot** — (A) priority/utility picker sederhana [DIPILIH]; (B) behavior tree;
   (C) GOAP planner. Alasan memilih A: loop survival punya prioritas alami dan datar,
   mudah dibaca dan di-tuning; BT/GOAP menambah struktur yang belum dibutuhkan.

## Arsitektur

```
game3d/godot/
├── project.godot            # landscape, Mobile renderer, nama "Aetheria 3D"
├── export_presets.cfg       # Android (debug APK/AAB) + iOS (preset saja)
├── scenes/main.tscn         # root tunggal
├── scripts/
│   ├── main.gd              # controller: urutan update, dt, speed/pause, autosave, meta
│   ├── world.gd             # height field (math hash2/value_noise sama), terrain mesh,
│   │                        #   prop, RNG xorshift64, day/night clock, building
│   ├── player.gd            # gerak manual (bukan physics engine), avatar, stats, attack
│   ├── inventory.gd         # ItemId, Inventory, resep, hotbar order
│   ├── enemies.gd           # spawner malam, AI kejar-serang, cone attack, jenis musuh
│   ├── progression.gd       # Level, QuestLog
│   ├── save_system.gd       # JSON via FileAccess (user://)
│   ├── fx.gd                # trauma, hit-stop, particle burst
│   ├── ui.gd                # HUD, panel crafting, hotbar, tombol meta
│   ├── sound.gd             # bank SFX hasil sintesis (AudioStreamWAV)
│   └── bot.gd               # kontroler bot priority-based
└── tests/
    ├── run_tests.gd         # harness assert headless
    └── *_test.gd            # port test unit Rust
```

Keputusan teknis:

- **Simulasi manual**, bukan physics engine: player/musuh bergerak dengan math yang
  sama seperti Rust (terrain height, gravity manual, circle push prop, clamp dunia).
  Lebih deterministik dan setia ke aslinya.
- **Terrain**: `ArrayMesh` 128×128 segmen dari fungsi tinggi yang sama; material
  `StandardMaterial3D` dengan `ImageTexture` 64×64 hasil generate kode.
- **Noise 32-bit wrapping**: GDScript `int` 64-bit; setiap langkah hash di-mask
  `& 0xFFFFFFFF` agar hasil identik dengan Rust `u32` wrapping.
- **Fidelitas angka**: GDScript float f64 sedangkan Rust f32. Yang wajib identik
  hanya hash integer 32-bit; rumus dan konstanta sama, test memakai toleransi
  seperti test Rust (1e-4). Bit-for-bit float tidak dikejar.
- **Prop**: `MeshInstance3D` per objek (320 node, cukup untuk HP); optimasi MultiMesh
  hanya jika profiling menuntut.
- **Emoji tidak dipakai**: font default Godot/Android tidak merender emoji
  (🪵⚔️) → ikon hotbar diganti label singkat berwarna ("Kayu", "Kapak", dst).
- **Waktu**: `game_dt = clamp(dt) * speed` (1/2/4); UI memakai waktu nyata. Pause via
  `get_tree().paused` dengan UI `PROCESS_MODE_ALWAYS`. Hit-stop membekukan `game_dt`,
  trauma/UI tetap jalan (sama seperti aslinya).
- **Save**: `user://save.json`, skema JSON **sama** dengan versi Rust
  (`version:1`, `player_pos`, `hp`, `hunger`, `inventory`, `day`, `time`, `level`,
  `xp`, `quest_index`, `buildings[{kind,pos,yaw}]`) ditambah **field opsional baru**
  untuk perbaikan bug (`stamina`, `max_hp`, `bonus_damage`, `quest_progress`):
  pembaca lama mengabaikan field tak dikenal, dan save lama tetap valid karena
  field baru punya default. Autosave tiap 30 detik game time, plus saat app
  di-pause/keluar (lifecycle Android). File korup/versi salah → mulai baru.

## Spesifikasi gameplay yang harus diport (angka acuan dari versi Rust)

### Dunia
- `WORLD_HALF = 80` m; tinggi = value-noise 3 oktave (`×0.02 ×5.0`, `×0.06 ×1.8`,
  `×0.15 ×0.5`) dinormalisasi ke titik origin, rata (flatten) radius 16 m di sekitar
  spawn; normal dari selisih terpusat (d = 0.5).
- Prop: 160 pohon, 70 batu, 90 semak; jarak minimal dari spawn 8/6/5 m; spacing
  4.2/5.0/3.6 m; respawn 120/180/45 detik setelah habis.
- Gather (tahan E): progress/detik 0.5/0.15/0.8; dengan kapak/beliung kecepatan jadi
  tepat 1.2 (bukan perkalian). Loot: pohon → 2–4 kayu + 40% 1 serat; batu → 2–3 batu;
  semak → 1–2 beri + 1 serat.
- Collision prop: circle vs circle XZ, radius 0.45/0.85/0.25 + 0.35 pemain.
- Siklus: siang 300 detik, malam 180 detik. Elevasi matahari `sin(t/day·π)` di siang,
  `-sin(p·π)·0.8` di malam. Warna sky/ambient di-lerp (day/sunset/night) seperti aslinya.

### Player & stats
- Jalan 4.5, lari 7.5 (Shift), gravity 22, lompat 8; clamp dunia ±78 m.
- HP/hunger/stamina maks 100. Hunger −0.25/detik; saat 0 → HP −2/detik.
  Sprint: stamina −18/detik; regen +12/detik.
- Kamera orbit: jarak 6, pitch default 0.35 clamp [−0.25, 1.2], yaw 0.0025 per pixel;
  eye tidak boleh di bawah terrain + 0.4.
- Serang: cooldown 0.5 detik, cone setengah-sudut 60°, jangkauan 2.6 m.
- Senjata terbaik: tangan 6, kapak 10, beliung 8, pedang 15, tombak 20.

### Inventory & crafting
- 18 item; 13 resep (kapak, beliung, pedang, obor, api unggun, meja kerja, dinding,
  lantai, kasur gulung, sup, ramuan, tombak [butuh meja kerja], lentera [butuh meja
  kerja], sup [butuh api unggun]); hotbar order 11 item, maks 10 slot.
- Craft atomik: cek semua syarat dulu, lalu konsumsi + tambah hasil.

### Musuh malam ("Shade")
- Spawn: timer 4.5 detik, cap `4 + 2·hari`, jarak 18–30 m dari pemain, hanya malam.
- Jenis & stats per hari `d`: Shade hp 30+6d, speed 2.6+0.12d, dmg 8+d, xp 10+2d;
  Swift hp 18+4d, speed 4.4+0.15d, dmg 6+0.8d, xp 8+1.5d; Brute hp 60+10d,
  speed 1.8+0.08d, dmg 13+1.2d, xp 22+4d. Hari 1 hanya Shade; hari ≥2 peluang
  Brute 25%, Swift 35%. Elite (hari ≥3, 15%): hp ×2.2, xp ×3, skala ×1.35.
- AI: kejar pemain sampai 1.4 m, serang tiap 1.2 detik; despawn saat siang atau
  >60 m; dorongan antar-musuh agar tidak menumpuk.

### Progression
- XP ke level berikut: `60 · level^1.35`. Naik level: max HP +8, HP +20, bonus damage
  +1 per level.
- 5 quest berurutan: kumpulkan 8 kayu → craft kapak → kalahkan 5 bayangan →
  craft api unggun → bertahan sampai malam ke-2. Reward XP + item.

### FX & suara
- Trauma shake: decay 1.4/detik, offset maks 0.35, skala kuadratik; tambah saat kena
  hit (0.5) / kill (0.3) / level up (0.25).
- Hit-stop 0.05–0.08 detik saat kill; partikel debris 0.45 detik umur.
- 6 SFX disintesis saat startup (chop, hit, pickup, hurt, levelup, craft): sine sweep
  ber-envelope + noise, PCM 16-bit mono 44100 → `AudioStreamWAV`.

## Bot (priority picker)

Tiap frame bot menghasilkan `IntentFrame` yang dieksekusi `main.gd` lewat jalur kode
yang sama dengan aksi UI/keyboard:

```
move: Vector2          # world-space, held
face_yaw: float|null   # hadapkan player (untuk cone attack)
sprint: bool, jump: bool            # held
interact: bool                     # held (gather)
attack, quick_eat, respawn          # edge, sekali per frame
craft: ItemId|null, place: ItemId|null, eat: ItemId|null   # edge
```

Bot tidak mengakses state game langsung: ia membaca snapshot state (posisi, stats,
inventory, musuh, waktu) dan menulis intent. Jalur manusia tetap ada: keyboard
dipetakan ke intent yang sama (camera-relative → world-space di lapisan input).
Re-evaluasi keputusan tiap 0.2 detik; aksi bertahan sampai kondisi berubah.

Catatan: hotbar tetap 10 slot persis seperti aslinya (11 item order, item terakhir
tidak tampil) dan hanya viewer; bot tidak bergantung padanya karena memakai intent
`place`/`attack` langsung. `move` bot adalah world-space, jadi drag kamera oleh user
tidak mengubah perilaku bot.

Prioritas (tertinggi dulu):

1. **Dead** → intent `respawn` segera.
2. **Kritis HP < 30%** → `eat(Sup)` jika ada, lalu `eat(Beri)`; jika tidak ada makanan,
   lari menjauh dari musuh terdekat; jika dekat api unggun, tetap di situ.
   (Aturan Q manusia tidak diubah: beri → sup → ramuan; bot punya intent `eat` sendiri.)
3. **Hunger < 35% dan punya makanan** → makan cepat (Q).
4. **Malam dan musuh ≤ 12 m** → kejar sampai 2.2 m, set `face_yaw` ke arah musuh,
   serang saat cooldown siap. Jika HP < 25% tanpa makanan → kabur.
5. **Craft upgrade yang bisa & belum punya** (urutan: Kapak, Beliung, Pedang,
   Api Unggun, Meja Kerja, Tombak, Lentera, Sup, Ramuan, Kasur Gulung, Dinding,
   Lantai). Resep yang butuh stasiun hanya dijadwalkan jika stasiunnya ada/akan ditempatkan.
6. **Tempatkan bangunan yang dibutuhkan**: api unggun saat malam dan tidak ada yang
   dekat (heal), meja kerja jika ada resep stasiun yang menunggu, kasur gulung jika mau tidur.
7. **Resource terdekat ≤ 40 m** → dekati, tahan E sampai habis. Prioritaskan semak
   saat hunger rendah.
8. **Tidur** jika malam, HP < 35%, dan ada kasur gulung yang ditempatkan.
9. **Jelajah** → waypoint acak di dalam dunia; ulangi.

Anti-stuck: jika posisi tidak berubah saat mencoba bergerak 1 detik, geser tangensial
±60° selama 0.5 detik sebelum lanjut.

## UI mobile

- Landscape (handheld orientation), safe-area aware.
- Kiri atas: bar HP/hunger/stamina/XP, jam "Hari N · Siang/Malam", tracker quest,
  prompt teks, progress gather, vignette merah saat kena hit, banner LEVEL UP.
- Bawah tengah: hotbar 10 slot (label singkat; jumlah item untuk placeable).
- Tombol meta kanan atas: ⏸ Jeda, ▶ Kecepatan 1×/2×/4×, 🔊 Suara.
- Panel crafting: tombol "Craft" membuka overlay daftar resep (warna tersedia/tidak),
  hanya viewer untuk bot (bot craft langsung via fungsi yang sama).
- Kamera: drag untuk orbit; kembali otomatis ke belakang bot setelah 4 detik diam.

## Testing & Verifikasi

- **Unit test** hasil port dari Rust (`--headless --script res://tests/run_tests.gd`):
  terrain (deterministik, finite, flat spawn, kontinuitas, variasi, normal unit),
  RNG, collision, inventory/crafting, stats, cone, stats musuh, progression/quest,
  save roundtrip + korup, trauma/hit-stop, sintesis suara tidak hening.
- **Bot smoke test headless**: simulasi ±10 menit game time → assert bot mengumpulkan
  resource, membuat minimal kapak + pedang, menempatkan api unggun, membunuh bayangan,
  menyelesaikan ≥2 quest, tanpa error.
- **Visual**: jalankan di VNC desktop (pola `scripts/vnc-play.sh`), screenshot
  dibandingkan dengan tampilan versi sekarang.
- **Android**: `godot --headless --export-debug` menghasilkan APK; jika ada device,
  install & buka via adb. Tanpa device: verifikasi APK terbentuk + jalan di desktop.

## Roadmap fase (bahan untuk plan)

1. Skeleton project Godot + modul math (world height, RNG, stats) + harness test.
2. Terrain, prop, kamera, player movement.
3. Inventory, crafting, placement, buildings.
4. Musuh, combat, progression, quest.
5. Bot priority picker + anti-stuck.
6. UI, meta controls, save, sound, FX.
7. Polish mobile: touch kamera, safe area, perf pass.
8. Toolchain Android (perlu approval install) → APK + verifikasi.

## Risiko

- Environment adalah Ubuntu 26.04 (proot-distro) di atas Termux/Android, aarch64:
  Godot Linux ARM64 resmi tersedia, tapi Android build-tools x86_64 tidak bisa
  dijalankan → APK dibangun via GitHub Actions.
- Tidak ada HP fisik/emulator terpisah di environment ini (host-nya sendiri HP) →
  verifikasi device mungkin hanya lewat APK hasil CI di perangkat pengguna.
- Emoji tidak render di Android → diganti label teks.
- Noise hash GDScript harus identik 32-bit wrapping.
- Bot bisa macet di prop → anti-stuck wajib diuji.

## Keputusan pemilik

- **Bug fidelity**: perbaiki quirk versi Rust, bukan direplikasi. Yang diperbaiki:
  (a) load save memulihkan max HP dan bonus damage (bukan hanya level),
  (b) progress quest berjalan dan stamina ikut tersimpan,
  (c) quest "malam ke-2" baru selesai setelah malam kedua benar-benar dilalui,
  (d) spawn musuh tidak lagi menumpuk tepat di atas pemain di tepi dunia.
  Save tetap version 1 + field opsional (lihat bagian Save).
- **Background**: layar tetap menyala selama app di foreground (`keep_screen_on`);
  saat app di-background atau layar mati → pause + autosave, lanjut saat dibuka
  lagi. Tidak ada foreground service.

## Keputusan builder (diputuskan di sini, bukan oleh pemilik)

- Kontrak intent bot (lihat bagian Bot): lengkap dengan `face_yaw`, `respawn`, `eat`,
  `craft`, `place`; edge vs held eksplisit; bot menulis intent, `main.gd` mengeksekusi
  lewat jalur kode yang sama dengan UI.
- Fidelitas angka: f64 GDScript, toleransi test; hanya hash integer yang diwajibkan
  identik 32-bit.
- Aturan quick-eat Q manusia tidak diubah; preferensi makanan bot lewat intent `eat`.
- Hotbar tetap 10 slot (fidelity); bot memakai intent langsung, bukan seleksi slot.
- Screenshot perbandingan = sanity check, bukan acceptance gate.
- Kontrol keyboard di desktop: hanya drag mouse untuk kamera (verifikasi dev);
  gameplay tetap 100% bot.

## Yang diserahkan ke builder

Struktur node persis, idiom GDScript, ukuran pixel UI, tuning konstanta bot, detail
export preset.
