# PetirBar

Animasi interaktif untuk Touch Bar MacBook Pro, digambar di GPU dengan Metal.

![Petir, Api, Air, Galaksi, dan Musik di Touch Bar](preview-touchbar.png)

## Efek

| Efek | Disentuh / digeser | Saat mengetik |
|---|---|---|
| **Petir** | Petir menyambar ke jari selama ditahan | Makin sering menyambar |
| **Api** | Berkobar di titik sentuhan, digeser = tertiup angin | Makin besar, bara beterbangan |
| **Air** | Permukaan tertekan dan ombaknya menyebar | Tiap ketikan jadi tetes hujan |
| **Galaksi** | Tahan jari = lubang hitam | Bintang jatuh, gerak makin cepat |
| **Musik** | Batang di titik sentuhan naik | Batang ikut bergetar |

Indikator baterai jalan di semua efek: meredup saat baterai di bawah 20%, dan ada aliran energi serta garis level saat dicas.

## Syarat

- MacBook Pro Apple Silicon yang punya Touch Bar
- macOS 14.2 atau lebih baru
- Xcode atau Command Line Tools (`xcode-select --install`)

## Pasang

```bash
./build.sh
cp -R PetirBar.app /Applications/
open /Applications/PetirBar.app
```

## Pakai

- Klik ikon PetirBar di menu bar untuk memilih efek, mengatur reaksi ketikan dan indikator baterai, serta menyalakan jalan otomatis saat login.
- **✕** di Touch Bar menghentikan animasi sepenuhnya dan mengembalikan Touch Bar bawaan app. Tombol PetirBar di Control Strip menyalakannya lagi.

Perintah Terminal (binary ada di `PetirBar.app/Contents/MacOS/PetirBar`):

| Perintah | Fungsi |
|---|---|
| `--efek petir\|api\|air\|galaksi\|musik` | Ganti efek di app yang sedang jalan |
| `--login-on`, `--login-status` | Nyalakan / cek jalan otomatis saat login |
| `--render file.png <efek> [cas\|lemah]` | Simpan preview efek ke PNG |

Kalau animasi tidak muncul karena terlalu lebar untuk susunan Control Strip kamu, kecilkan lebarnya lalu buka ulang app-nya:

```bash
defaults write com.petirbar.app lebar -float 520
```

## Izin dan privasi

- **Accessibility**: hanya untuk tombol `esc` di Touch Bar.
- **Rekaman audio sistem**: hanya untuk efek Musik. Suara dianalisis langsung di memori, tidak disimpan atau dikirim.
- **Ketikan**: yang dibaca hanya jumlah ketukan, bukan huruf yang diketik.

App ditandatangani ad-hoc, jadi macOS bisa meminta izin lagi setelah di-build ulang.

## Struktur kode

| File | Isi |
|---|---|
| `main.swift` | App, menu, Touch Bar |
| `efek.swift` | Gerakan dan interaksi tiap efek |
| `shader.swift` | Gambar semua efek (Metal) |
| `mesin.swift` | Renderer, analisis suara, baterai |

## Catatan

PetirBar memakai private API Apple (`DFRFoundation`) supaya bisa tampil di atas Touch Bar app lain. Karena itu app ini tidak bisa masuk Mac App Store dan bisa berhenti bekerja setelah pembaruan macOS.

## Lisensi

[MIT](LICENSE)
