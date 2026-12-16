# Aetheria 3D

Game survival-crafting 3D offline berbasis Rust + [Fyrox](https://fyrox.rs) 1.0.
Ini adalah versi 3D dari Aetheria (game web 2D ada di `../web/`).

Semua aset dibuat secara prosedural dari primitif (tanpa file gambar/model
eksternal), jadi tidak ada dependensi aset dan semuanya gratis.

## Build & Jalankan

```bash
cd game3d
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
5. **Malam berbahaya** - bayangan (Shade) muncul saat malam, mengejar dan menyerang. Kalahkan dengan pedang untuk Esensi.
6. **Siklus siang-malam** - 5 menit siang, 3 menit malam; pencahayaan berubah dinamis.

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
- Musuh hanya satu tipe (Shade) dengan AI kejar-serang sederhana.
- Tidak ada crafting grid, chest, atau multiplayer.
- Terrain tanpa air; dunia berbatas kotak 160×160 m.
