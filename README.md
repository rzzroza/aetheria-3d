# Aetheria 3D

<p align="center">
  <img src="screenshots/polish-2.png" width="720" alt="Gameplay Aetheria 3D">
</p>

<p align="center">
  <a href="https://github.com/rzzroza/aetheria-3d/actions/workflows/rust-ci.yml"><img src="https://github.com/rzzroza/aetheria-3d/actions/workflows/rust-ci.yml/badge.svg" alt="Rust CI"></a>
  <img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT">
  <img src="https://img.shields.io/badge/Rust-stable-000?logo=rust" alt="Rust">
  <img src="https://img.shields.io/badge/Godot-4.7-478cbf?logo=godotengine&logoColor=white" alt="Godot">
</p>

Game survival-crafting 3D offline berbasis Rust + [Fyrox](https://fyrox.rs) 1.0, dengan port mobile Godot 4.7. Versi 3D dari Aetheria.

Versi desktop Rust memakai aset prosedural dari primitif (tanpa file
gambar/model eksternal). Versi Godot (`godot/`) menyimpan aset HD CC0 dari
Poly Haven di `godot/assets/`, dengan fallback prosedural - lihat
[Aset & vault](#aset--vault).

## Build & Jalankan

```bash
cargo run --release
```

Saat pertama kali build, Fyrox butuh library sistem (di Ubuntu/Debian):

```bash
sudo apt install libasound2-dev libudev-dev
```

Di mesin multiarch (mis. aarch64) `pkg-config` kadang tidak menemukan library;
`game3d/.cargo/config.toml` sudah mengatur `PKG_CONFIG_PATH` untuk kasus itu.

## Kontrol

| Aksi | Input |
|---|---|
| Gerak | WASD / panah |
| Kamera orbit | Klik kanan + geser mouse |
| Lari | Shift (menghabiskan stamina) |
| Lompat | Spasi |
| Ambil/menebang/menambang | Tahan E dekat objek |
| Serang | Klik kiri (saat item placeable tidak dipilih) |
| Ganti slot hotbar | 1-9, 0 |
| Crafting | C |
| Makan cepat (beri → sup → ramuan) | Q |
| Bangkit setelah tumbang | R |

## Loop Permainan

1. **Gathering** - tebang pohon (Kayu), tambang batu (Batu), petik semak (Beri, Serat).
2. **Crafting** - buka panel (C): kapak, beliung, pedang, obor, api unggun, meja kerja, dinding, lantai, kasur gulung, sup, ramuan.
3. **Survival** - HP, hunger, stamina. Beri memulihkan hunger, api unggun memulihkan HP.
4. **Base building** - tempatkan api unggun/meja kerja/dinding/lantai/kasur gulung dari hotbar.
5. **Malam berbahaya** - tiga jenis bayangan muncul saat malam: Shade (seimbang), Swift (cepat & kecil), Brute (lambat & tebal), plus varian **Elite** mulai malam ke-3. Kalahkan dengan pedang untuk Esensi & XP.
6. **Level & quest** - XP dari kill, gathering, dan quest; naik level menambah HP maksimum dan damage. Rantai quest tampil di HUD.
7. **Siklus siang-malam** - 5 menit siang, 3 menit malam; pencahayaan berubah dinamis.

## Fitur Feel & Efek

- Karakter beranimasi (ayunan kaki/tangan saat jalan, animasi serangan).
- Screen shake, hit-stop singkat, partikel saat musuh hancur, flash putih saat kena pukul.
- I-frame 0,6 detik setelah kena serangan + vignette merah.
- Efek suara prosedural (tanpa file audio): tebang, pukul, ambil, terluka, level up, crafting.

Progres tersimpan otomatis ke `game3d/save.json` setiap 30 detik dan saat keluar.

## Struktur Kode

```text
game3d/
├── src/
│   ├── main.rs        # Plugin Fyrox: init scene, update loop, input, hotbar, placement
│   ├── world.rs       # Height field, terrain mesh, props, buildings, RNG, day/night clock
│   ├── player.rs      # Gerak kamera-relatif, kamera orbit, avatar primitif, stats, attack
│   ├── inventory.rs   # ItemId, Inventory, resep crafting, hotbar order
│   ├── enemies.rs     # Spawner malam, AI kejar-serang, cone attack
│   ├── fx.rs          # Efek visual: partikel, screen shake, hit-stop, flash
│   ├── sound.rs       # Efek suara prosedural
│   ├── progression.rs # XP, level, dan quest
│   ├── ui.rs          # HUD (bar, prompt, hotbar, panel crafting) dengan widget Fyrox
│   └── save.rs        # Serialisasi JSON save/load
└── Cargo.toml         # Standalone workspace (tidak mengganggu workspace root)
```

## Test

```bash
cargo test               # unit test logika (terrain, inventory, crafting, stats, save, ...)
```

Mode verifikasi headless (tanpa layar, butuh `xvfb`):

```bash
AETHERIA_AUTOTEST=1 xvfb-run -a cargo run    # jalan 2 detik lalu assert pergerakan player
AETHERIA_SMOKE=1 xvfb-run -a cargo run       # jalan 6 detik lalu keluar
```

## Keterbatasan (MVP)

- Belum ada model/animasi karakter 3D profesional (masih primitif).
- AI musuh masih sederhana: kejar-serang langsung tanpa pathfinding.
- Tidak ada crafting grid, chest, atau multiplayer.
- Terrain tanpa air; dunia berbatas kotak 160×160 m.

## Versi Mobile (Godot)

Port HP (Android; preset iOS ada tapi belum pernah di-build) ada di `godot/`: Godot 4.7.2 + GDScript, dengan bot yang
memainkan seluruh loop survival-crafting secara otomatis. APK dihasilkan CI
(`.github/workflows/android.yml`, artifact `apk`). Cara menjalankan, test, dan export
Android/iOS ada di `godot/docs/EXPORT.md`.

### Sistem Witcher-style (Godot)

- **Signs** - Igni (kerucut api), Aard (dorong), Quen (perisai), Yrden (medan pelambat), Axii (stun), dengan cooldown dan biaya stamina.
- **Kontrak monster** - papan kontrak berputar, satu kontrak aktif, progres per jenis monster, hadiah XP + item.
- **Companion** - Eleri, sorceress: meter affinity, perintah ikut/menunggu, heal/frost/ward, hadiah, dan romance yang hanya terbuka lewat konfesi pemain.
- **Upgrade gear** - pohon senjata dan armor bertingkat yang memakai material.
- **Guard desa** - netral sampai diprovokasi, lalu mengejar dan menyerang.
- **Dialog bercabang** - pohon dialog NPC (pemberi kontrak, Eleri, guard); pilihan tertentu hanya muncul bila affinity cukup atau ada kontrak aktif.
- Bot (`bot.gd`) memainkan semuanya otomatis: memilih sign, menerima kontrak, dan membeli upgrade.

## Aset & vault

- Aset yang dikirim: `godot/assets/` ±118 MB (359 file) - model glTF, tekstur
  1k JPG, audio OGG/WAV, dan HDRI 1k, semuanya CC0. Kredit lengkap:
  `godot/assets/CREDITS.md`.
- Vault lokal: `game3d/.vault/` 5,40 GB (548 file, di-ignore git, tidak pernah
  dikirim) berisi 183 set tekstur 4k Poly Haven. Isi/refill/cara wiring:
  [docs/vault.md](docs/vault.md).
- APK lokal terakhir 27,1 MB (`build-final/aetheria3d.apk`, di-ignore git);
  ukur ulang dari artifact CI setelah push.

## Target fps & preset kualitas

Menu pengaturan punya tiga preset kualitas, masing-masing memasang plafon fps
(panel HP tetap penentu akhir):

| Preset | Target | Yang berubah |
|---|---|---|
| Rendah | 60 fps | shadow off, glow off, MSAA off, fog tanpa sky, terrain 96 segmen, cap partikel 24, 3D scale 0,75 |
| Sedang | 90 fps | shadow on 2048/2 split 45 m, glow 0.3, fog 0.008, terrain 128 segmen, cap partikel 48, 3D scale 1,0 |
| Tinggi | 120 fps | seperti Sedang + glow 0.4, MSAA 3D 2x, terrain 192 segmen, cap partikel 96, anisotropic 4x |

Detail, cara mengukur di device, dan checklist profiling: `godot/docs/PROFILING.md`.

## Lisensi

[MIT](LICENSE) © 2026 rzzroza. Aset CC0 dari Poly Haven tetap CC0.

