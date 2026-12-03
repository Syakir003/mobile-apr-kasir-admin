# Produk AC: web dirapikan, gudang disamakan dengan admin, lalu Flutter disamakan dengan web (keputusan Dennis, 2026-12-03)

## 1. Latar

Halaman Produk AC di app Flutter jauh lebih miskin informasi daripada web dan terpecah per role. Daftar Flutter
hanya menampilkan nama, merek, kategori, dan harga (admin); tidak ada stok, SKU, tipe, pasangan Indoor/Outdoor, filter
status/merek, atau halaman. Mengetuk baris membawa admin ke form edit, gudang ke layar detail stok khusus gudang
(`StockDetailScreen._warehouse()`, `GudangStockInScreen`, `GudangEditScreen`), dan role lain tidak melihat menunya.
Web memakai satu halaman daftar dan satu halaman detail untuk semua role; perbedaan role hanya menyembunyikan atau
menampilkan bagian, dan untuk gudang cukup banyak (14 baris memakai `isGudang` di daftar web).

Tujuan Dennis: halaman Produk AC di Flutter sama dengan web **seperti web dimuat di lebar HP** (bukan desktop):
fungsi, isi, dan letaknya sama, tidak kurang tidak lebih. Dan, supaya sama di semua role, **gudang diperlakukan persis
seperti admin di halaman Produk AC**.

## 2. Keputusan

1. Dikerjakan **bertahap**, tiap langkah punya spec dan rencana sendiri. Langkah 0 web (0a rapikan tampilan HP, 0b gudang
   sama dengan admin), Langkah 1 daftar di Flutter, Langkah 2 halaman detail, Langkah 3 form Tambah/Edit. Dokumen ini
   Langkah 0 dan 1.
2. Acuan tampilan HP di web punya tiga kejanggalan (bagian 4). Keputusan: **web dirapikan dulu, baru Flutter menyalin**
   hasil yang sudah rapi. Web dan Flutter pasti sama.
3. **Gudang = admin di halaman Produk AC** (bagian 5). Dennis memilih ini setelah diberi tahu bahwa ia (a) melanggar aturan
   CLAUDE.md "harga beli dan margin tidak bocor ke role non-admin" dan (b) membatalkan keputusan 2026-11-28 "gudang tidak
   mengisi dan tidak menerima harga". Berlaku hanya untuk Produk AC; Sparepart dan halaman lain tidak berubah.
4. Flutter SDK dipasang di laptop ini (3.50.1, `C:\src\flutter`) supaya kode bisa dianalisis, dites, dan dirender jadi
   gambar. APK dan rilis OTA tetap dikerjakan Syakir (kunci rilis ada di laptopnya).
5. Daftar Produk AC di Flutter ditulis sebagai **layar baru yang berdiri sendiri**, bukan memperluas `MasterListScaffold`
   yang dipakai bersama Sparepart, Jasa, dan Paket (fitur filter, halaman, dan pasangan hanya ada di Produk AC).
6. Akses menu tidak berubah: hanya admin dan gudang yang punya Produk AC.

## 3. Acuan

Tangkapan layar web di lebar 390 px (admin dan gudang, data contoh dengan paket Split, produk tanpa stok, dan produk
menunggu harga): `C:\DENNIS\Foto\ac\acuan-produk-ac-web-hp\` (`admin-1-daftar.png`, `admin-2-daftar-outdoor-dibuka.png`,
`admin-3-dialog-tambah.png`, `admin-4-detail-paket.png`, dan padanannya `gudang-1` sampai `gudang-4`). Gambar gudang
menunjukkan keadaan SEBELUM Langkah 0b. Sumber kebenaran isi: `Nest/epos-frontend-web/src/app/(dashboard)/master/produk/page.tsx`
dan `[id]/product-detail-client.tsx`.

Kondisi awal Flutter (SDK 3.50.1, sebelum perubahan): `flutter test` 665 tes lulus semua; `flutter analyze` 162 isu, semuanya
info `deprecated_member_use` pada impor `package:flutter/material.dart` (artefak SDK yang lebih baru), 0 warning, 0 error.

## 4. Langkah 0a: rapikan web di lebar HP

Di bawah 768 px, `components/ui/table.tsx` memberi tiap sel label dari teks header kolomnya (berdasarkan urutan sel di baris)
dan `globals.css` mengubah baris jadi kartu dengan tiap sel berupa baris flex. Tiga kejanggalan, turunan mekanisme ini:

1. **Harga Jual patah** ("Rp 3.10" lalu "0.000") pada baris yang punya harga Installer/Reseller. Sebab: isi sel berupa teks
   polos dan `<p>` bersaudara, jadi dua item flex terpisah, dan teks harga ikut menyusut sampai patah di tengah angka.
   Perbaikan: bungkus harga dan baris tarif dalam satu elemen yang ditumpuk vertikal, harga di baris sendiri.
   Berlaku di `page.tsx` (kolom Harga Jual) dan di sel Modal pada halaman detail ("Rp 4.680.000" patah, ikut "per paket" dan
   tautan Ubah modal).
2. **Baris Outdoor yang dibuka berantakan:** label "SKU" tanpa isi (sel kosong pertama ikut diberi label) dan teks
   "- • - • 2 unit • Rp 0" saat merek dan tipe Outdoor kosong. Perbaikan: sel kosong tidak ditampilkan di kartu HP; bagian
   merek/tipe yang kosong tidak dicetak (bukan diganti "-"). Teks bagian itu hanya memuat yang ada.
3. **Label kartu batch di halaman detail bergeser** untuk baris kedua sebuah paket (Outdoor): "Tanggal" sejajar nama Outdoor,
   "Supplier" sejajar angka stok, "Modal" sejajar tombol Lihat/Cetak. Sebab: tiga sel pertama memakai `rowSpan` hanya di
   baris pertama kelompok, sehingga baris berikutnya punya lebih sedikit sel dan label dipetakan menurut urutan sel, bukan
   menurut kolom sebenarnya. Perbaikan: `table.tsx` menghitung kolom dengan memperhitungkan `rowSpan` dari baris di atasnya,
   sehingga label tiap sel sesuai kolomnya. Kartu Outdoor lalu berisi Unit, Stok, Label QR dengan label yang benar.

Perbaikan sel kosong dan penghitungan kolom berlaku untuk semua tabel yang memakai komponen `Table`, jadi pada rencana kerja
wajib dicek visual semua halaman bertabel yang punya `rowSpan` atau sel kosong (hasil `grep`), bukan hanya Produk AC.
Tampilan desktop tidak boleh berubah selain teks "- •" pada baris Outdoor yang dibuka.

Kriteria selesai: tangkapan layar ulang di 390 px dengan data contoh yang sama menunjukkan ketiganya rapi; `npm run lint`
dan `npm run build` bersih; tampilan desktop (1280 px) halaman Produk AC dan detail tidak berubah selain yang disebut di atas.

## 5. Langkah 0b: gudang sama dengan admin di halaman Produk AC

Hari ini gudang dibatasi di dua lapis: server membuang semua kolom harga dari setiap respons gudang (`HidePricesInterceptor`,
global) dan hanya boleh `editIdentity` (nama, kategori); web menyembunyikan harga dan memberi tombol khusus gudang.
Setelah Langkah 0b, di halaman Produk AC (`/master/produk` dan `/master/produk/[id]`) gudang melihat dan melakukan **semua
yang dilakukan admin**: semua harga termasuk modal, tambah produk dengan harga, ubah semua isian, nonaktifkan dan aktifkan,
barang masuk dengan modal, restock Outdoor, dan Ubah modal.

### 5.1 Backend (`Nest/epos-backend`)

- **Penyaring harga:** tambahkan penanda per-endpoint (dekorator metadata) yang membuat `HidePricesInterceptor` tidak membuang
  harga untuk gudang. Dipasang di `ProductsController` (seluruh kelas) dan `StockController.stockIn`. Endpoint lain
  (Sparepart, kasir-scan, laporan, dan seterusnya) tetap membuang harga untuk gudang.
- **`PATCH /products/:id`:** gudang memakai jalur `update` penuh yang sama dengan admin (cabang `editIdentity` dihapus dari
  controller). `ProductsService.editIdentity` dan `products.edit-identity.spec.ts` dihapus karena tidak lagi dipakai
  (`SparepartsService.editIdentity` tidak diubah).
- **`POST /products`:** gudang memakai jalur `create` admin (harga ikut, produk aktif; tanpa aturan "selalu menunggu harga").
  Admin tetap diberi notifikasi informatif "Produk Baru dari Gudang" ("<nama> ditambahkan oleh gudang.").
- **`GET /products/:id/batches`:** `includeBuyPrice` benar untuk admin dan gudang (sekarang hanya admin). Role lain (kasir,
  teknisi) tetap tanpa harga beli.
- **Ubah modal:** halaman `/stock/modal` dibuka untuk gudang tetapi hanya berisi batch produk AC. Daftar modal (`StockCostService.list`,
  yang sekarang mencampur produk dan sparepart dan tidak punya parameter jenis) menyaring `kind = 'product'` bila yang meminta
  gudang, dan harganya tidak dibuang (penanda di `StockController.listCosts`). `PUT /stock/batches/:itemCostId/cost` untuk
  gudang ditolak (403) bila batch-nya bukan produk. Modal Sparepart tetap admin saja. Tab "Belum Diisi" dan "Semua Batch"
  tidak berubah.
- `POST /stock/in`: tidak berubah (server sudah menerima `buyPrice` dari role mana pun). Notifikasi "Modal Belum Diisi" saat
  gudang menerima barang tanpa modal tetap berlaku.

### 5.2 Web (`Nest/epos-frontend-web`)

- `master/produk/page.tsx`: buang semua pemakaian `isGudang` (14 baris): `hidePrice`, `onFix` (ikon Koreksi stok dan dialog
  identitas khusus gudang di baris), teks "Harga diisi admin...", dan penghilangan `buyPrice`. Gudang memakai alur admin.
  Ikon Koreksi stok tidak ada lagi di baris (admin pun tidak punya); gudang tetap bisa membuka **Opname Stok** dari menunya.
- `master/produk/[id]`: halaman server memberi `isAdmin` untuk `admin` dan `gudang`; `product-detail-client.tsx` tidak berubah.
- `proxy.ts`: aturan `/stock/modal` menerima `gudang`. Halaman Modal Barang tidak berubah (penyaringan produk saja ada di server).
- Menu gudang tidak berubah (Ubah modal dicapai dari tautan di detail produk).
- `Nest/CLAUDE.md` (di-git-ignore) diperbarui: bagian 6 dan aturan 14 mencatat bahwa gudang melihat dan mengubah harga di Produk AC.

### 5.3 Dampak dan risiko yang diketahui

- **Gudang kini melihat harga beli (modal) dan margin produk AC.** Ini yang diputuskan Dennis. Sparepart tetap tanpa harga untuk
  gudang.
- **APK lama (1.0.23) di HP gudang** yang menambah produk lewat form lamanya mengirim harga 0. Dengan jalur admin produknya
  langsung aktif dengan harga Rp 0 (bukan "Menunggu harga" lagi); kasir harus mengetik harganya di POS (produk AC punya
  isian harga di keranjang dan menahan checkout bila kosong). Teratasi bila Flutter diperbarui di Langkah 1 sampai 3.
- Lencana "Menunggu harga" tidak muncul lagi untuk produk baru dari gudang; produk lama yang masih menunggu harga tetap
  tampil begitu dan diisi lewat Edit.

### 5.4 Pembuktian

Tes backend: spec penyaring harga (penanda membuat gudang menerima harga; tanpa penanda tetap dibuang), `products.controller.spec`
(gudang `create` aktif dan berharga, `update` penuh, `findBatches` menyertakan harga beli untuk gudang dan tidak untuk
kasir), tes baru `stock` untuk batasan Ubah modal gudang (produk lolos, sparepart 403). Seluruh suite backend tetap hijau,
`tsc` bersih. Web: tangkapan layar ulang sebagai gudang di 390 px: daftar dengan Harga Jual dan aksi Edit/Nonaktifkan,
dialog tambah dengan isian harga, detail dengan modal dan Ubah modal, dan Modal Barang yang hanya berisi baris produk; `npm run lint`
dan `build` bersih.

### 5.5 Aturan modal: boleh kosong, boleh 0 (keputusan Dennis, 2026-12-03)

Harga modal pada barang masuk **tidak wajib**. Dua keadaan yang berbeda:

- **Kosong** = modal belum diketahui. Tidak dikirim ke server; batch tersimpan dengan `buy_price` NULL ("modal belum diisi"),
  admin diberi notifikasi "Modal Belum Diisi" bila pengirimnya bukan admin, dan batch muncul di tab "Belum Diisi" pada Modal Barang.
- **0** = memang tanpa modal. Dikirim sebagai 0 dan tersimpan 0 (bukan dianggap kosong).

Berlaku di tiga tempat: dialog Tambah Produk web (isian stok awal), form Barang Masuk di halaman detail web, dan form Tambah
Produk Flutter. Peringatan "modal sama dengan atau di atas harga jual" hanya muncul bila modal diisi. Petunjuk di bawah isian:
"Boleh kosong atau 0. Kosong = modal diisi nanti di Modal Barang." Server tidak berubah (`buyPrice` sudah opsional, `@Min(0)`).
Alur Barang Masuk Flutter lama (`receive_screen`, `GudangStockInScreen`) belum disentuh; itu bagian Langkah 2.

## 6. Langkah 1: Daftar Produk AC di Flutter

### 6.1 Isi layar (dari atas ke bawah, persis urutan web di HP)

1. Judul **Produk AC**, subjudul "Katalog unit AC yang dijual di POS. Klik baris buat lihat batch & tambah stok."
2. Baris kontrol: pilihan status (**Aktif** bawaan, Nonaktif, Semua) dan tombol **Tambah Produk** (admin dan gudang).
3. Kartu **Cara kerjanya**: tiga langkah (1. Tambah produk, 2. Isi harga, 3. Isi stok) dan catatan abu-abu "Cara membaca
   tabel", dengan tombol **Sembunyikan**; bila disembunyikan muncul tombol **Tampilkan panduan**. Teksnya sama dengan web.
   Tidak disimpan antar pembukaan layar (web memakai `useState(true)`).
4. Kolom cari ("Cari nama, SKU, merek, atau model...") dan pilihan **Semua merek**. Pencarian: semua kata harus ada di
   salah satu dari nama, SKU, merek, model, tipe, kategori (huruf besar/kecil diabaikan, urutan bebas). Baris pasangan
   tampil bila Indoor ATAU Outdoor-nya cocok.
5. Panel **Daftar Produk AC** dengan jumlah. Hanya produk "tingkat atas" yang jadi kartu: Outdoor yang sudah menjadi pasangan
   sebuah Indoor tidak punya kartu sendiri. Isi tiap kartu, baris label dan nilai:
   - **SKU**, **Nama**, **Merek / Tipe** ("merek • tipe", "-" bila keduanya kosong), **Stok**, **Harga Jual**, **Status**.
   - Di bawah nama: "Outdoor: <nama>" bila berpasangan; mengetuknya membuka/menutup blok Outdoor di bawah kartu
     (merek • tipe yang ada, stok, harga, lalu Lihat batch, Edit, Nonaktifkan/Aktifkan). Bila Outdoor-nya tersaring oleh filter
     status, tampil pesan yang sama dengan web ("lagi kesaring filter status ... ganti ke Semua").
   - **Stok**: "N unit" bila lebih dari 0, lencana "Belum ada stok" bila 0, dan "Indoor X • Outdoor Y" bila berpasangan.
   - **Harga Jual**: harga jual dan, bila ada, baris "Installer Rp ... • Reseller Rp ..." (admin dan gudang sama).
   - **Status**: Aktif, Nonaktif, atau Menunggu harga (nonaktif dan harga belum lebih dari 0, bukan Outdoor pasangan).
   - **Aksi** (admin dan gudang sama): Edit dan Nonaktifkan/Aktifkan (dialog konfirmasi). Mengetuk kartu membuka detail.
6. Footer halaman: "Halaman X dari Y (N produk)" dengan tombol sebelumnya/berikutnya, 25 produk per halaman.
7. Keadaan: memuat, galat (judul dan petunjuk muat ulang), kosong (teks sama dengan web, termasuk saat filter tidak cocok).
8. Mengganti status, pencarian, atau merek mengembalikan ke halaman 1. Kembali dari detail memulihkan status, pencarian,
   merek, dan halaman (layar daftar tetap hidup di bawah halaman berikutnya, tidak dibangun ulang).

Penampilan mengikuti kartu web di HP (label kecil abu-abu di kiri, nilai rata kanan, baris aksi ikon di bawah) dengan tema
Flutter yang sudah ada. Kejanggalan di bagian 4 tidak ditiru karena web sudah dirapikan lebih dulu.

### 6.2 Data

- `Product` (Flutter) ditambah: `sku`, `model`, `acRole`, `pairedProductId`, `pairedProduct` (id dan nama), `priceInstaller`,
  `priceReseller`, `priceSingle`. Semua opsional; pembacaan mengikuti `fromMap` yang ada. Perubahan model tidak boleh merusak
  form lama (`toMap` dan `productToNestBody` tetap).
- Daftar tetap diambil sekali lewat `productListProvider` (`GET /products?status=all`, aktif dan nonaktif; ini sudah begitu
  sebelumnya, koreksi atas dugaan awal spec ini). Status disaring di sisi klien dengan aturan web (`listWithPending`):
  "Aktif" = aktif atau menunggu harga, "Nonaktif" = semua yang tidak aktif, "Semua" = semuanya.
- Server sudah mengirim semua yang dibutuhkan: `pairedProduct { id, name }`, harga tarif, `stock`, `sku`, `acRole`, dan
  (setelah Langkah 0b) semuanya juga untuk gudang. Tidak ada perubahan backend di Langkah 1.
- Aturan "menunggu harga" dan tersaring/pasangan mengikuti `lib/pending-price` dan `topLevelProducts` di web.

### 6.3 Navigasi dan aksi (sampai Langkah 2 dan 3 selesai)

Admin dan gudang sama:

| Aksi | Tujuan |
|---|---|
| Ketuk kartu, Lihat batch | layar detail stok yang ada (`/stok/detail`, batch dan unit; tata letaknya sementara masih menurut role) |
| Tambah Produk | form yang ada (`/products/new`) |
| Edit | form edit yang ada (`/products/:id/edit`) |
| Nonaktifkan/Aktifkan | `PATCH /products/:id { active }` setelah konfirmasi |

Dipilih `/stok/detail` (bukan form edit) untuk ketuk kartu karena teks halaman berbunyi "Klik baris buat lihat batch &
tambah stok" dan layar itulah yang paling dekat dengan detail web; Edit tetap lewat ikon pensil. Semua tujuan dibuka
dengan `push` supaya filter, halaman, dan posisi gulir daftar tidak hilang saat kembali.

Supaya gudang benar-benar sama dengan admin di Flutter, dua hal ikut berubah di Langkah 1:
- `core/router/redirect.dart`: seluruh `/products/*` terbuka untuk gudang (dulu hanya `/products` dan `/products/new`);
  ubah sparepart tetap admin saja.
- `product_form_screen.dart`: semua percabangan gudang dibuang (isian harga jual, modal, dan Produk Aktif tampil;
  stok awal membawa `buyPrice`; pesan "Produk tersimpan."). Tanpa ini, produk dari HP gudang tersimpan berharga Rp 0 karena
  server kini memakai jalur admin untuk gudang.

Langkah 2 mengganti tujuan "Ketuk kartu" menjadi halaman detail baru, Langkah 3 mengganti form.

### 6.4 Berkas

- Ubah: `lib/data/models/product.dart`, `lib/features/master/product/product_list_screen.dart` (ditulis ulang),
  `lib/features/master/product/product_form_screen.dart` (gudang sama dengan admin), `lib/core/router/redirect.dart`
  (izin gudang). Repositori dan provider tidak berubah (`productListProvider` dan `editItemCallerProvider` dipakai ulang).
- Baru (satu tanggung jawab per berkas): `product_filters.dart` (fungsi murni: status, pencarian, saring merek, kelompok
  pasangan, halaman, peringatan nonaktifkan; mudah dites), `product_card.dart` (kartu dan blok Outdoor),
  `product_guide_card.dart` (kartu panduan), `test/product_list_preview_golden.dart` (harness gambar pratinjau).
- Tes yang ikut berubah karena aturan gudang berubah: `test/core/redirect_test.dart`, `test/features/master/gudang_add_test.dart`.
- `MasterListScaffold` dan layar Sparepart, Jasa, Paket tidak diubah. Layar gudang khusus (`GudangEditScreen`,
  `_warehouse()`) tetap ada untuk Sparepart dan menu Stok.

### 6.5 Pembuktian

- Tes widget baru (`test/features/master/product_list_screen_test.dart` diperbarui): pencarian multi-kata, saring merek dan
  status, kelompok pasangan (Outdoor tidak jadi kartu sendiri, blok Outdoor bisa dibuka), tiga bentuk stok, harga tampil untuk
  admin dan gudang, aksi sama untuk dua role, halaman 25 per halaman, kembali memulihkan filter, keadaan memuat/galat/kosong.
- Tes golden: gambar layar 390 px (daftar, Outdoor dibuka, panduan disembunyikan), dibandingkan berdampingan dengan tangkapan
  layar web yang sudah dirapikan, dan diperiksa Dennis.
- `flutter analyze`: 0 warning dan 0 error; isu `deprecated_member_use` pada `material.dart` mengikuti pola berkas yang ada
  (info, tidak dihitung). `flutter test`: seluruh tes lulus seperti kondisi awal (665 tes lama tetap hijau).
- Tidak ada rilis APK dalam pekerjaan ini. Setelah selesai, Syakir menarik `production`, mengujinya, dan merilis.

## 7. Di luar cakupan

Dialog dan form Tambah/Edit Flutter (Langkah 3, lihat bagian 10), halaman detail Flutter (Langkah 2, lihat bagian 9), menu Stok, hak akses Sparepart dan halaman
lain, akses menu per role, daftar Sparepart/Jasa/Paket, dan perbaikan web selain yang disebut di bagian 4 dan 5.

Catatan untuk langkah berikutnya: karena gudang sama dengan admin, halaman detail (Langkah 2) dan form (Langkah 3) di Flutter
juga satu jalur untuk dua role, tanpa layar gudang khusus untuk Produk AC.

## 8. Risiko dan catatan kerja

- `flutter pub get` dengan SDK 3.50.1 mengubah `pubspec.lock` (8 dependensi transitif naik) dan menambah blok `exclude` di
  `analysis_options.yaml`. Dua berkas ini **tidak boleh ikut commit**; dikembalikan di akhir pekerjaan. Syakir memakai SDK
  sendiri dan `pubspec.lock` repo tetap yang lama.
- Perbedaan SDK: info `deprecated_member_use` pada `material.dart` ada di SDK 3.50 saja; jangan "memperbaikinya" dengan
  mengganti impor di berkas yang tidak terkait.
- Syakir aktif di folder yang sama (rilis terakhir 28 Nov, APK 1.0.23). Perubahan Flutter dikomit kecil-kecil dan hanya
  berkas yang disebut di bagian 6.4, supaya mudah digabung. Tidak ada push tanpa persetujuan Dennis.
- Langkah 0b mengubah backend yang dipakai VPS: setelah di-push ke `production` ia ikut naik pada deploy berikutnya
  (`deploy-vps.sh production`). Tidak ada migrasi baru.

## 9. Langkah 2: halaman detail Produk AC di Flutter (disetujui Dennis, 2026-12-03)

Acuan: `Nest/epos-frontend-web/src/app/(dashboard)/master/produk/[id]/product-detail-client.tsx`, dialog modal
`stock/modal/cost-dialog.tsx`, dan cetak label `stock/batches/[itemCostId]/print-labels/`. Keputusan Dennis: form Barang
Masuk dibuka dari tombol (bukan di bawah daftar seperti web), modal diubah lewat lembar kecil di tempat (Flutter tidak
punya halaman Modal Barang), label disamakan dengan web tetapi tulisan INDOOR/OUTDOOR tetap dicetak, dan menu Stok ikut
diarahkan ke detail baru.

### 9.1 Arsitektur dan data

- Layar baru `ProductDetailScreen` di rute `/products/:id` (gudang sudah diizinkan lewat prefiks `/products`). Berdiri
  sendiri, tidak memperluas `StockDetailScreen` (dipakai bersama Sparepart dan bercabang per peran). Satu jalur untuk admin
  dan gudang; peran lain tidak bisa membuka `/products`.
- Data sama dengan web, backend TIDAK berubah: `GET /products/:id` (termasuk `pairedProduct`, `pairedWithMe`),
  `GET /products/<id Outdoor>` untuk stok Outdoor paket, `GET /products/:id/batches?includePair=1`,
  `GET /products/:id/units?includePair=1&status=...`, `POST /stock/in`, `PUT /stock/batches/:id/cost`,
  `GET /stock/batches/:id/units`.

### 9.2 Isi layar (dari atas)

- Judul: nama produk; paket = "Indoor + Outdoor" (nama keduanya).
- Kepala: paket = badge "Indoor: N unit", "Outdoor: N unit", "Harga Paket (Split): Rp ..."; Outdoor milik paket = badge
  stok + "Harga satuan: diisi kasir saat dijual"; produk biasa = badge stok ("N unit" / "Belum ada stok"), Harga Jual, dan
  badge Indoor/Outdoor bila ada. Di bawahnya merek, lalu kalimat paket dengan tautan ke Outdoor-nya, atau (Outdoor milik
  paket) kalimat "Unit ini Outdoor dari paket ..." dengan tautan ke Indoor-nya.
- Pilihan Per Batch / Per Unit.
  - Per Batch: satu kartu per barang masuk (`pairGroupId` sama = satu kartu; aturan `groupBatches` web). Kartu: tanggal
    dan supplier, modal (`formatModal`: "Belum diisi" bila null; "per paket" untuk kelompok paket; "-" untuk kelompok paket
    tanpa batch Indoor), tautan "Isi modal"/"Ubah modal" (tidak ada di Outdoor milik paket dan di kelompok paket tanpa
    Indoor, sama dengan web), lalu satu baris per batch: badge Indoor/Outdoor/Unit, nama unit, stok, tombol "Label".
    Kosong: "Belum ada batch aktif - produk ini belum punya stok."
  - Per Unit: cari kode unit atau supplier, saring status (bawaan "Di gudang"; Dipesan invoice, Sudah keluar, Semua
    status), saring jenis (Indoor + Outdoor / Indoor saja / Outdoor saja, hanya untuk paket dan Outdoor milik paket), 25
    unit per halaman. Baris: kode unit, unit (bila paket), supplier, tanggal masuk, badge status, tombol "Cetak". Gambar QR
    kecil web tidak ditampilkan (app belum punya pustaka QR untuk layar; QR tetap ada di label).
- Tombol tetap di bawah: "Barang Masuk Paket" (paket) atau "Tambah Batch Baru" (biasa); Outdoor milik paket diganti
  "Restock lewat halaman paket" yang membuka detail Indoor-nya.
- Keadaan memuat, galat (dengan coba lagi), dan kosong ada untuk produk, batch, dan unit.

### 9.3 Layar Barang Masuk

- Isian sama dengan web: Supplier, Modal ("Modal Paket (Indoor + Outdoor)" untuk paket; boleh kosong atau 0 dengan
  keterangan web, aturan 5.5), Qty Masuk (biasa, minimal 1) atau Jumlah Indoor + Jumlah Outdoor (paket, masing-masing
  boleh 0, minimal salah satu; Indoor 0 = Outdoor susulan), Catatan.
- Kiriman `POST /stock/in` persis web: `kind: product`, `refId`, `qty`, `buyPrice` hanya bila diisi, `supplierName`,
  `note`, dan untuk paket `pairMode: lengkap`, `outdoorRefId`, `outdoorQty`.
- `confirm_required`: dialog "Harga jual di bawah/pas modal" (Harga Modal, Harga Jual, Harga Efektif, Rugi per Unit;
  Batal / Tetap Simpan dengan `confirmOverride: true`).
- Sesudah tersimpan: ringkasan dengan tombol Cetak Label untuk batch Indoor/unit (`batchId`) dan Outdoor
  (`outdoorBatchId`), lalu Selesai kembali ke detail; detail, daftar Produk AC, dan ringkasan stok dimuat ulang.

### 9.4 Lembar Ubah modal

- Lembar bawah seperti `cost-dialog.tsx`: judul "Isi harga modal"/"Ubah harga modal", nama produk, Harga modal (rupiah
  bulat), keterangan "Harga jual: Rp ..." (paket = harga paket), Pemasok (opsional), Batal / Simpan.
- Langkah konfirmasi: harga lama diganti = "Harga lama / Harga baru, Laporan penjualan lama ikut berubah." (Kembali / Ya,
  Ubah); server menjawab `confirm_required` = "Modal ini tidak di bawah harga jual ... Tetap simpan?" (Kembali / Tetap
  Simpan).
- `PUT /stock/batches/<id>/cost` dengan `buyPrice`, `supplierName` bila diisi. Kelompok paket: id batch Indoor (modal paket
  tercatat di situ, batch Outdoor Rp 0). Berhasil: pesan "Modal tersimpan." (ditambah nomor invoice yang diperbarui bila
  ada), lembar tertutup, batch dimuat ulang.

### 9.5 Label QR

- Layar pilih unit: `GET /stock/batches/:id/units`, semua tercentang, kecuali dibuka dari tombol Cetak satu unit (hanya unit
  itu). "Pilih unit yang dicetak (n dari m)", Pilih semua, Kosongkan; tombol "Cetak N Label" mati bila 0. Batch tanpa
  unit: "Batch ini tidak punya unit untuk dicetak labelnya."
- PDF baru 70 x 50 mm (margin 3 mm), satu label per halaman: QR dan kode unit seperti web, ditambah tulisan INDOOR/OUTDOOR
  di atas QR bila unit punya peran (keputusan Dennis: dipertahankan dari label Flutter lama supaya tidak tertukar saat
  menempel). Nama produk tidak dicetak. Label A6 lama (`buildStockLabelsPdf`) diganti untuk Produk AC.

### 9.6 Navigasi

- Daftar Produk AC: ketuk kartu dan menu "Lihat batch & tambah stok" membuka `/products/:id`; "Lihat batch" di blok Outdoor
  membuka `/products/<id Outdoor>`.
- Menu Stok: baris Produk AC membuka `/products/:id` (sparepart tetap ke `/stok/detail`).
- Terima Barang: memilih Produk AC membuka `/products/:id`; sparepart tidak berubah.
- Semua dengan `push`, jadi Kembali pulang ke asalnya. `StockDetailScreen`, `ReceiveScreen`, `GudangStockInScreen` tetap
  ada untuk sparepart; bagian khusus produk di dalamnya tidak dihapus di langkah ini.

### 9.7 Berkas

- Baru di `lib/features/master/product/detail/`: `product_detail_screen.dart` (layar), `product_detail_data.dart` (model
  batch/unit, `groupBatches`, provider), `product_stock_in_screen.dart`, `cost_sheet.dart`, `label_pick_screen.dart`;
  `lib/features/stock/stock_label_pdf.dart` diubah ke 70 x 50 mm.
- Ubah: `app_router.dart` (rute `:id`), `product_list_screen.dart`, `product_card.dart`, `stok_screen.dart`,
  `receive_screen.dart` (arah navigasi).

### 9.8 Pembuktian

- Tes widget: kepala tiga jenis produk; kelompok batch paket dan aturan tautan modal; Per Unit (cari, status, jenis,
  halaman); Barang Masuk (modal kosong tidak dikirim, 0 dikirim 0, terisi; Outdoor susulan; validasi jumlah; dialog
  konfirmasi); lembar modal (dua konfirmasi, id batch Indoor untuk paket); pilih unit dan PDF 70 x 50; tiga pintu masuk
  navigasi; admin dan gudang melihat hal yang sama.
- Golden layar 390 px (paket, biasa, Outdoor milik paket, Per Unit, Barang Masuk, lembar modal) diperiksa Dennis.
- `flutter analyze` tanpa warning/error baru; seluruh `flutter test` lulus. Tanpa rilis APK.

## 10. Langkah 3: form Tambah/Edit Produk AC di Flutter (disetujui Dennis, 2026-12-03)

Acuan: dialog Tambah/Edit di `Nest/epos-frontend-web/src/app/(dashboard)/master/produk/page.tsx` (`productSchema`,
`composeName`, `toFormValues`, `PairPicker`, `choosePair`, `saveMutation`, `recordInitialStock`, `validateInitialStock`,
`validateOutdoorDraft`, `withOrphanCleanup`) dan `src/lib/form-number.ts`. Backend TIDAK berubah. Admin dan gudang satu jalur.

### 10.1 Bentuk layar

- Tetap layar penuh di rute yang ada (`/products/new`, `/products/:id/edit`), bukan dialog: form ini panjang dan di HP
  dialog web pun sudah setinggi layar. Judul "Tambah Produk" / "Edit Produk", tombol Simpan tetap di bawah
  ("Menyimpan..." saat jalan).
- Form Edit memuat data sendiri lewat `GET /products/:id` (bukan objek dari daftar), supaya `priceSingle`, `pairedProductId`,
  dan `pairedWithMe` selalu terbaru dan rute edit tetap jalan tanpa `extra`. Bila berpasangan, `GET /products/<id Outdoor>`
  mengisi bagian Outdoor ("Memuat data Outdoor"; gagal = pesan "Gagal memuat data Outdoor pasangan."). Kandidat pasangan
  dari `GET /products?status=active`, hanya dimuat bila produk belum berpasangan (sama dengan web).
- Kotak keterangan di atas sama dengan web: "Yang diubah di sini" (edit) / "Langkahnya" (tambah).

### 10.2 Isian (urutan web)

1. Jenis Input (tambah saja): Indoor (unit tunggal) / Outdoor (unit tunggal) / Split - Indoor + Outdoor sekaligus, dengan
   keterangan web. Bawaan Indoor.
2. Nama (wajib, "Wajib diisi"). Label "Nama Unit Indoor" untuk Split atau Indoor berpasangan. Terisi otomatis
   Merek + Model + "<PK> PK" sampai diketik sendiri; di Edit, nama yang berbeda dari rakitan dianggap sudah diketik.
3. Merek, Model, Tipe, Kategori: semuanya opsional, teks bebas (placeholder web). Ini MENGUBAH form lama: Merek dan Tipe
   tidak wajib lagi, Kategori bukan pilihan tetap lagi, Model baru ada.
4. Harga Jual Ritel (wajib, "Harga jual wajib diisi"); label dan keterangan "Harga Jual Paket (Split) - Ritel" untuk Split,
   Indoor berpasangan, atau saat Outdoor dipilih di Edit.
5. Harga Installer, Harga Reseller (opsional, "Belum diisi"; kosong dikirim `null` = hapus). Di HP bertumpuk, bukan
   berdampingan seperti web, supaya "Belum diisi" tidak terpotong.
6. Harga Indoor Satuan / Harga Outdoor Satuan - Ritel (opsional): muncul untuk Split, Indoor berpasangan, Outdoor dipilih,
   atau produk yang jadi Outdoor pasangan (label Outdoor). Di Edit, nilai 0 tampil kosong (aturan web).
7. PK (opsional, koma jadi titik, `kPkHint`, satu baris penuh), BTU dan Watt (berdampingan) (opsional, "Harus berupa bilangan bulat"), Garansi, Deskripsi,
   Inverter (kotak centang). PK tetap melewati `confirmPk` seperti web.
8. Bagian Outdoor (lihat 10.3).
9. Stok Awal (opsional, tambah saja; lihat 10.4).
10. Peran Unit (edit, hanya produk yang tidak berpasangan): Indoor / Outdoor / Belum ditentukan, keterangan web.
11. "Produk aktif (tampil di POS)" (edit saja). Nilai awal = aktif, atau tercentang bila harga jual masih 0
    (produk menunggu harga langsung aktif begitu harganya diisi).

Galat isian tampil di bawah kolomnya sebagai teks yang dikendalikan state (pelajaran Langkah 2), dan layar menggulir ke
galat pertama.

### 10.3 Pasangan Indoor-Outdoor

- Tambah Split: kartu "Unit Outdoor Pasangan" berisi Nama Outdoor (wajib: "Nama unit Outdoor wajib diisi buat mode Split.")
  dan Harga Outdoor Satuan, plus catatan harga web.
- Edit Indoor berpasangan: Nama Outdoor dan Harga Outdoor Satuan terisi dan bisa diubah.
- Edit produk belum berpasangan (peran Indoor atau Belum ditentukan): "Pilih Outdoor yang sudah ada" ATAU ketik Nama Outdoor
  untuk membuat Outdoor baru. Nama kosong dan tidak memilih = pasangan tidak disentuh.
- Edit produk berperan Outdoor (belum berpasangan): kartu "Pasangkan dengan Indoor" dengan pemilih Indoor.
- Produk yang sudah jadi Outdoor pasangan: tidak ada bagian Outdoor dan Peran Unit (sama dengan web).
- Pemilih pasangan di HP: kolom yang bila diketuk membuka lembar bawah tinggi berisi kolom cari ("Cari produk Outdoor..." /
  "Cari produk Indoor...") dan daftar maks. 30 produk (nama, "Stok N", " • peran belum ditandai" bila perannya kosong);
  kosong = "Tidak ada produk yang cocok / belum berpasangan." Setelah dipilih, kolom menampilkan nama dengan tombol X
  "Batal pilih". Aturan kandidat sama dengan web: aktif, bukan produk ini, belum berpasangan dan belum diklaim, jenis lawan.
- Memilih Outdoor untuk Indoor yang sudah berharga: harga lama pindah ke Harga Indoor Satuan bila kosong, Harga Jual
  dikosongkan, dan pesan "Isi Harga Jual Paket (1 unit lengkap). Harga lama Indoor dipindah ke Harga Indoor Satuan.";
  Batal pilih mengembalikannya.

### 10.4 Stok awal (tambah saja)

- Split: Stok awal Indoor + Stok awal Outdoor; lainnya: Stok awal. Kolom Modal ("Modal Paket (Indoor + Outdoor)" / "Modal",
  keterangan "Boleh kosong atau 0. Kosong = modal diisi nanti di Modal Barang.") muncul hanya bila jumlah total > 0.
- Peringatan merah di bawah Modal, BUKAN dialog (sama dengan web): "Modal sama/lebih besar dari harga jual - tetap bisa
  disimpan, cek lagi angkanya." Ini MENGGANTI dialog konfirmasi form lama.
- Validasi web: bilangan bulat >= 0 ("Stok awal harus bilangan bulat (boleh kosong/0)."); Split dengan Outdoor > 0 wajib
  Indoor >= 1 ("Stok awal Indoor minimal 1 kalau ada stok awal Outdoor (modal paket nempel di Indoor).").

### 10.5 Simpan (urutan panggilan persis web)

- Isi dasar: `name`, `brand`/`model`/`type`/`category`/`warranty`/`description` (dibuang bila kosong), `pk`/`btu`/`watt`
  (dibuang bila kosong), `inverter`, `sellPrice`, `priceInstaller`/`priceSingle`/`priceReseller` (kosong = `null`).
- Tambah Indoor/Outdoor tunggal: `POST /products {...dasar, acRole}`. Tambah Split: `POST /products` Outdoor
  `{name, sellPrice: 0, priceSingle, acRole: 'outdoor'}`, lalu `POST /products {...dasar, pairedProductId}`. Gagal di
  langkah kedua: Outdoor dinonaktifkan (`PATCH {active:false}`) dengan dua pesan web (berhasil / gagal dinonaktifkan).
- Stok awal sesudah produk ada: `POST /stock/in` dengan `note: 'Stok awal'`, `confirmOverride: true`, `buyPrice` hanya bila
  diisi, Split memakai `pairMode: 'lengkap'`, `outdoorRefId`, `outdoorQty`. Gagal: "Produk kebuat, tapi stok awal gagal
  disimpan (...). Isi lewat halaman detail produk." dan form tetap ditutup (produk tidak dibuat dua kali).
- Edit: (a) Outdoor dipilih = `pairedProductId` ke Outdoor itu; (b) Nama Outdoor terisi + sudah berpasangan =
  `PATCH` Outdoor `{name, priceSingle}`; (c) Nama Outdoor terisi + belum berpasangan = `POST` Outdoor baru
  `{name, sellPrice: 0, priceSingle}` lalu dipasangkan; kemudian `PATCH /products/:id {...dasar, active, pairedProductId?,
  acRole?}` (`acRole` hanya untuk produk yang bisa diubah perannya dan tidak sedang dipasangkan; Belum ditentukan = `null`).
  Sisi Outdoor: sesudahnya `PATCH` Indoor terpilih `{pairedProductId: <produk ini>}`; gagal = "Perubahan produk tersimpan,
  tapi pairing gagal: ...". Outdoor baru di (c) yang tertinggal karena PATCH gagal ikut dinonaktifkan seperti di atas.
- Pesan berhasil web: "Produk ditambahkan." / "Produk diperbarui." / "Tersimpan, menunggu harga dari admin." (produk baru
  yang tersimpan nonaktif), "Stok awal tersimpan - QR tiap unit bisa dicetak dari halaman detail produk.", dan tanpa stok
  awal "Ketuk kartu "<nama>" di daftar buat isi stok pertamanya." (web: "Klik baris ... di tabel"; diganti karena di HP
  daftarnya kartu). Pesan yang muncul bersamaan digabung dalam satu SnackBar supaya tidak antre bergantian.
- Sesudah tersimpan: kembali ke layar asal (`pop`), daftar Produk AC, detail produk, dan ringkasan stok dimuat ulang.
  Gagal simpan: pesan galat server, form tetap terbuka.

### 10.6 Berkas

- Ditulis ulang: `lib/features/master/product/product_form_screen.dart` (layar dan state).
- Baru: `lib/features/master/product/form/product_form_logic.dart` (fungsi murni: `composeName`, isi dasar, validasi stok
  awal, kandidat pasangan, label; mudah dites), `lib/features/master/product/form/pair_picker.dart` (kolom + lembar pilih).
- Panggilan API lewat seam yang sudah ada `productDetailApiProvider` (method, path, body), sehingga tes cukup satu server
  palsu. `productRepositoryProvider`/`productToNestBody` tidak dipakai form lagi tetapi tidak dihapus (daftar masih memakai
  repositori untuk memuat).
- `app_router.dart`: rute edit memberi `productId` (tetap menerima `extra` lama tanpa memakainya).
- Tes: `test/features/master/product_form_screen_test.dart` ditulis ulang; kasus produk di `gudang_add_test.dart`
  disesuaikan; harness golden `test/product_form_preview_golden.dart` (PNG tidak di-commit).

### 10.7 Pembuktian

- Tes widget: nama otomatis dan berhenti setelah diketik; wajib Nama/Harga Jual; tiga Jenis Input dengan urutan dan isi
  kiriman persis 10.5; Outdoor tertinggal dinonaktifkan; stok awal (kosong, 0, terisi, Split, aturan Indoor >= 1,
  peringatan modal tanpa dialog, gagal tidak membuat produk ganda); Edit berpasangan (PATCH Outdoor), pilih Outdoor (harga
  pindah lalu kembali saat batal), buat Outdoor baru, sisi Outdoor memilih Indoor, Peran Unit, Produk aktif; admin dan
  gudang sama.
- Golden 390 px: Tambah Indoor, Tambah Split dengan stok awal, Edit berpasangan, Edit dengan lembar pilih pasangan; diperiksa
  Dennis.
- `flutter analyze` tanpa warning/error baru; seluruh `flutter test` lulus. Tanpa rilis APK.
