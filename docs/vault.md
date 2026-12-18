# Asset Vault Lokal

Vault aset CC0 ada di `game3d/.vault/` - **lokal, di-ignore git**, bukan bagian
repo dan tidak pernah masuk APK. Isinya perpustakaan aset Poly Haven mentah
(resolusi penuh) untuk dipilih lalu di-wire ke `godot/assets/` sesuai kebutuhan.

## Isi (terverifikasi 2026-12-17)

| Item | Nilai |
|---|---|
| Ukuran | 5.396.283.828 byte = **5,40 GB** (5,03 GiB) |
| File | 547 aset + `MANIFEST.tsv` |
| Set tekstur | 183 set 4k JPG PBR (diffuse 181, normal 183, roughness 183) |
| Batas | target 5 GiB (`tools/fill_vault.py`), plafon keras 10 GB (arahan owner) |

Semua isi saat ini tekstur (`textures/<slug>/<slug>_*_4k.jpg`) karena target
5 GiB tercapai di tahap tekstur - tahap HDRI dan model di skrip belum sempat
jalan. Vault hanya berisi aset CC0 dari Poly Haven (https://polyhaven.com).

## MANIFEST.tsv

Satu baris per file, TSV: `jenis<TAB>path-relatif-terhadap-vault<TAB>ukuran-byte`.
Ditulis `tools/fill_vault.py` saat mengunduh. Verifikasi cepat:

```bash
cd game3d
python3 - <<'EOF'
import os
vault = ".vault"
missing = wrong = 0
with open(os.path.join(vault, "MANIFEST.tsv")) as f:
    for line in f:
        _kind, rel, size = line.rstrip("\n").split("\t")
        p = os.path.join(vault, rel)
        if not os.path.exists(p): missing += 1
        elif os.path.getsize(p) != int(size): wrong += 1
print("missing", missing, "wrong", wrong)
EOF
```

Hasil terakhir: `missing 0 wrong 0`.

## Mengisi ulang / menambah

```bash
cd game3d
python3 tools/fill_vault.py
```

Skrip melanjutkan unduhan yang sudah ada (file dengan ukuran sama dilewati),
menulis ke `MANIFEST.tsv`, dan berhenti di target 5 GiB. Ubah `TARGET` di
`tools/fill_vault.py` bila ingin lebih (plafon 10 GB); unduhan butuh internet.

## Cara me-wire aset vault ke repo

1. Pilih set dari manifest, mis. `textures/bark_brown_01/`.
2. Salin hanya file yang dibutuhkan ke `godot/assets/` (tekstur ke
   `godot/assets/textures/hd/`, model ke `godot/assets/models/hd/`, HDRI ke
   `godot/assets/sky/`). Jangan salin seluruh vault - APK harus tetap kecil.
3. Catat di `godot/assets/CREDITS.md` (nama, slug, URL Poly Haven) - wajib,
   semua CC0 tapi kredit tetap ditulis.
4. Import lalu jalankan test:

```bash
cd game3d/godot
godot --headless --import
godot --headless --path . -s res://tests/run_tests.gd
```

5. Wire lewat loader terkait (`godot/scripts/textures.gd`, `models.gd`,
   `graphics.gd`) - loader jatuh ke prosedural/primitif bila file tidak ada.

## Kenapa tidak dikirim

Budget pengiriman berbeda dengan budget vault: Play membatasi base APK sekitar
200 MB. Vault 5-10 GB adalah perpustakaan lokal untuk memilih aset; hanya aset
yang di-wire ke `godot/assets/` (saat ini ±118 MB) yang masuk build.
