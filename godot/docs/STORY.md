# Aetheria - Alur Cerita

Dokumen narasi untuk Task 43 (`story.gd`). Semua teks di bawah ini adalah
teks pemain (Bahasa Indonesia, pendek untuk layar ponsel). Rune adalah kristal
cahaya di hutan; dunia Aetheria bangun saat malam dan tidur saat fajar.

Chapter berjalan berurutan: goal hanya dihitung untuk chapter aktif. Progres
disimpan di field opsional `story_chapter` (save lama mulai dari chapter 1).

---

## Bab 1: Hutan Senja

Kamu terbangun di bawah kanopi yang tak pernah terang. Kristal rune di antara
akar berpendar pelan, seperti napas. Malam ini hutan akan bangun - dan kamu
belum punya apa-apa. Ambil kayu. Tetap hidup.

**Goal:**
1. Kumpulkan 8 kayu
2. Bertahan sampai malam pertama berakhir

**Toast selesai:** `Bab 1 selesai - fajar pertama.`

---

## Bab 2: Api Pertama

Bayangan takut pada cahaya, tapi mereka tidak takut padamu. Ukir kayu menjadi
senjata, susun api unggun. Malam lebih mudah dilewati dengan sesuatu di
tanganmu.

**Goal:**
1. Craft senjata pertamamu
2. Buat api unggun

**Toast selesai:** `Bab 2 selesai - api menyala.`

---

## Bab 3: Bayangan Berat

Tidak semua bayangan tipis. Ada yang berjalan berat dan mematahkan semak saat
lewat: Brute. Ia mulai muncul di malam-malam berikutnya. Satu saja sudah
cukup untuk mengubah hutan.

**Goal:**
1. Kalahkan satu Brute

**Toast selesai:** `Bab 3 selesai - Brute tumbang.`

---

## Bab 4: Titik Aman

Malam makin panjang, dan api unggun tidak menahan hujan. Bangun dinding,
pasang lantai, siapkan kasur gulung. Tempat pulang membuatmu berani pergi.

**Goal:**
1. Bangun tempat berlindung (dinding dan lantai)
2. Tidur di kasur gulung sampai pagi

**Toast selesai:** `Bab 4 selesai - rumah kecil.`

---

## Bab 5: Wraith di Malam Ketiga

Setiap malam ketiga, langit retak dan Wraith turun. Rune yang menuntunmu
selama ini kini menunggu di tengah reruntuhan. Akhiri siklus ini - atau jadi
bagian dari hutan.

**Goal:**
1. Kalahkan Wraith

**Toast selesai:** `Bab 5 selesai - Wraith luruh.`

---

## Ending

Rune padam satu per satu, dan hutan menarik napas panjang. Untuk pertama
kalinya, malam tidak menatap balik. Aetheria tertidur - dan kamu bebas
berjalan pulang.

---

## Kredit

```
Aetheria 3D - Tim Aetheria
Mesin: Godot Engine
Aset HD: Poly Haven (CC0) - lihat godot/assets/CREDITS.md
Terima kasih sudah bermain.
```

---

## Pemetaan Goal ke Mekanik

Id goal di kolom kedua adalah id string yang disarankan untuk `story.gd`.
Quest yang ada sekarang diidentifikasi lewat indeks (`Progression.QuestLog`).

| Bab | Goal id | Teks goal | Hook / mekanik | Status |
|-----|---------|-----------|----------------|--------|
| 1 | `ch1_gather_wood` | Kumpulkan 8 kayu | `quests.on_event(GATHERED, WOOD, n)`; quest #0 "Langkah Pertama" (8 kayu) | ada |
| 1 | `ch1_night_1` | Bertahan sampai malam pertama berakhir | transisi fajar di `game.gd`: `on_event(NIGHT_SURVIVED, -1, time.day - 1)` dengan `n >= 1` | ada (event); quest #4 "Melewati Malam" baru selesai setelah 2 malam |
| 2 | `ch2_craft_weapon` | Craft senjata pertamamu | `on_event(CRAFTED, AXE)` (quest #1 "Bekal Bertahan") atau `SWORD` | ada |
| 2 | `ch2_campfire` | Buat api unggun | `on_event(CRAFTED, CAMPFIRE)`; quest #3 "Titik Aman" | ada |
| 3 | `ch3_kill_brute` | Kalahkan satu Brute | `EnemyKind.BRUTE` (muncul sejak day >= 2); `game._attack()` mengirim `KILLED` tanpa jenis musuh | rencana Task 43: tambah `kind` ke event `KILLED` |
| 4 | `ch4_shelter` | Bangun tempat berlindung | `game.place_item(WALL)` + `place_item(FLOOR)`; belum ada event quest untuk penempatan | rencana Task 43: event `PLACED` |
| 4 | `ch4_sleep` | Tidur di kasur gulung | `game._sleep()` (kasur gulung < 2.5 m, lewati sisa malam) | mekanik ada; event belum ada -> rencana Task 43 |
| 5 | `ch5_boss` | Kalahkan Wraith | Wraith boss tiap malam ke-3 (Task 42, `enemies.gd`); butuh event `BOSS_KILLED` | rencana Task 42 + 43 |
