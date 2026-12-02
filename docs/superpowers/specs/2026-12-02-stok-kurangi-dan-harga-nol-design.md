# Opname "Kurangi sebanyak" dan harga sparepart boleh 0 (keputusan Dennis, 2026-12-02)

## 1. Latar

Dennis ingin mengurangi stok sparepart gulungan per tabung (kg) dengan cara sederhana, dan tidak mau form sparepart
mengunci pengisian harga. Temuan di kode saat itu:
- Sparepart gulungan hanya bisa dikoreksi lewat Opname (isi sisa fisik). `POST /stock/adjust` sengaja menolak gulungan
  ("koreksi stok per-gulungan belum didukung lewat adjust"). Tidak ada fitur hapus tabung; opname ke 0 sudah
  menyingkirkannya dari daftar (daftar gulungan hanya menampilkan sisa lebih dari 0), tetapi tidak jelas bagi pengguna.
- Kunci harga: form sparepart mewajibkan harga utuh dan modal awal lebih dari 0 (untuk mode per tabung/kg), server menolak
  harga utuh 0, dan server menolak mengaktifkan sparepart "menunggu harga" dari gudang kecuali harga lebih dari 0.

## 2. Keputusan

1. Pengurangan stok ditaruh di halaman **Opname** (bukan tombol baru di detail sparepart). Tanpa alasan: pengurangan stok
   tidak terikat ke keuangan (laba-rugi tidak membaca `stock_movements`, hanya laporan stok dan Riwayat).
2. Harga sparepart boleh **0 atau kosong**: harga jual, harga utuh, dan modal awal; juga boleh mengaktifkan sparepart
   "menunggu harga" tanpa harga. Hanya untuk sparepart; persetujuan job (Harga Jasa), Produk AC, dan master Jasa tidak diubah.

## 3. Yang dibangun

- **Opname** (`stock/opname/opname-tab.tsx`, hanya `SparepartOpname`, backend tidak berubah; untuk sparepart per gulungan/tabung
  "Kurangi sebanyak" kemudian diganti "Hapus tabung", lihat bagian 7): pilihan "Sisa fisik" (lama)
  atau "Kurangi sebanyak"; sisa baru dihitung dan ditampilkan sebelum simpan; tombol "Habiskan semua"; validasi masukan
  (tidak minus, maksimal 2 desimal, di mode kurangi lebih dari 0 dan tidak melebihi stok sistem). Yang dikirim ke server tetap
  `physicalQty`, jadi tercatat sebagai pergerakan "Opname" (dan admin menerima notifikasi "Hasil Opname Stok" bila yang
  mengisi gudang, seperti opname biasa).
- **Server** (`spareparts/spareparts.service.ts`): `create` dan `update` memanggil `resolveSparepartMode` dengan
  `allowNoPrice: true` (harga utuh kosong atau 0 disimpan `null`); gerbang aktivasi "Isi harga jual dulu sebelum mengaktifkan"
  dihapus. `resolveSparepartMode` sendiri tidak berubah (bawaannya tetap menuntut harga utuh).
- **Form sparepart** (`master/sparepart/page.tsx`): aturan "wajib" untuk harga jual, harga utuh, dan modal awal dibuang
  (angka tetap divalidasi bila diisi); harga utuh kosong dikirim 0; **modal kosong tidak dikirim** (barang masuk tercatat
  "modal belum diisi", muncul di Stok & Gudang > Modal Barang) sedangkan 0 dikirim sebagai 0 ("memang nol"); petunjuk singkat
  di tiap field.

## 4. Perilaku kasir (penting, diverifikasi di browser)

- **Sparepart berharga 0 terjual Rp 0.** Di keranjang POS, baris produk punya kolom "Harga:" yang bisa diketik dan menahan
  checkout bila belum diisi, tetapi baris **sparepart tidak punya isian harga**: harganya dibaca server dari katalog. Jadi
  barang berharga 0 masuk keranjang sebagai Rp 0 tanpa peringatan dan transaksi bisa dibuat. Dulu barang menunggu harga
  tidak bisa dijual sama sekali karena nonaktif; sekarang admin yang bertanggung jawab mengisi harganya.
- **Harga utuh kosong atau 0**: kasir hanya menawarkan penjualan eceran (kartu "utuh" tidak muncul).

## 5. Batasan yang diketahui

- "Menunggu harga" adalah status turunan (nonaktif dan harga belum lebih dari 0). Sparepart berharga 0 yang sengaja
  **dinonaktifkan** admin terbaca "menunggu harga" (juga di tampilan gudang), dan form edit-nya menyalakan saklar Aktif
  otomatis. Penanda khusus belum ada.
- Form "Tambah Gulungan Baru" di halaman detail (barang masuk) tetap mewajibkan modal untuk admin (0 diterima).
- Lint backend untuk berkas spareparts sudah banyak galat gaya lama; perubahan mengikuti pola berkas itu.

## 6. Pengujian

Backend: 25 tes sparepart (tes baru: aktivasi tanpa harga, mode kemasan tanpa harga utuh, pembuatan per tabung tanpa harga,
harga utuh 0 = kosong, isi per tabung tetap wajib lebih dari 0) dan seluruh suite 844 tes lulus, `tsc` bersih. Browser nyata
(database sementara): 37 butir lulus: opname kurangi dan habiskan (stok tabung, total stok sparepart, pergerakan -3, tabung
0 hilang dari daftar), validasi masukan, cara lama tetap jalan, sparepart biasa, form tanpa harga/modal (modal kosong tersimpan
NULL, modal 0 tersimpan 0), dan aktivasi barang gudang lewat layar maupun API.

## 7. Hapus per tabung menggantikan "Kurangi sebanyak" untuk gulungan (keputusan Dennis, 2026-12-02)

**Latar.** Di layar Opname, sparepart per tabung (mis. freon dengan belasan tabung "Masuk 02 Des 2026, 1 kg") tetap harus
memilih satu tabung, mengetik kg, lalu menyimpan, berulang untuk tiap tabung. Yang diinginkan: menyingkirkan tabung apa
adanya, tanpa peduli sisa kg-nya.

**Keputusan.** Untuk sparepart per gulungan/tabung (`batchTracked`), mode "Kurangi sebanyak" dibuang dan diganti mode
**"Hapus tabung"**: kotak centang di tiap baris, boleh lebih dari satu, satu tombol "Hapus N tabung". "Sisa fisik" tetap
ada (koreksi sisa kg satu tabung) dan tetap menjadi pilihan awal. Sparepart biasa (per pcs) tidak berubah: "Sisa fisik" dan
"Kurangi sebanyak" (termasuk "Habiskan semua").

**Yang dibangun (hanya web, backend tidak berubah).**
- `stock/opname/opname-hapus-wadah.tsx` (baru): daftar tabung dengan kotak centang (baris utuh bisa diklik, tinggi minimal
  44 px), tombol "Pilih semua (N)" / "Lepas semua", ringkasan "N tabung dipilih, total X kg. Stok ... jadi Y kg (sekarang Z)",
  catatan opsional, tombol merah "Hapus N tabung" (nonaktif berlabel "Centang tabung dulu" saat belum ada yang dipilih), dan
  dialog konfirmasi (`ConfirmDialog`) yang mengulang ringkasan.
- Yang dikirim: SATU `POST /stock/opname` berisi satu item per tabung dengan `physicalQty: 0`. Server memprosesnya dalam satu
  transaksi, jadi atomik (id tabung palsu di tengah permintaan membuat semuanya ditolak, diuji). Tiap tabung tercatat sebagai
  pergerakan "Opname" minus dan satu audit `stock.opname`; admin menerima "Hasil Opname Stok" bila yang mengisi gudang.
- `opname-tab.tsx`: pilihan cara mengisi pindah ke atas kartu dan menyesuaikan jenis barang (gulungan: Sisa fisik / Hapus
  {wadah}; biasa: Sisa fisik / Kurangi sebanyak); berganti barang selalu kembali ke "Sisa fisik". Sebutan wadah memakai
  `packUnit` dari master sparepart (tabung, roll, dus); bila kosong jatuh ke "gulungan".

**Batasan.**
- Tidak ada tombol batalkan. Tabung bersisa 0 hilang dari semua daftar (daftar wadah hanya menampilkan sisa lebih dari 0)
  dan barisnya tetap di database; mengembalikan stok = catat sebagai barang masuk lagi. Dialog konfirmasi menyebut ini.
- Angka yang dikeluarkan dihitung server dari sisa saat disimpan; toast memakai angka server, bisa beda dari layar bila ada
  penjualan sesaat sebelumnya.
- Daftar tabung tidak dibatasi tinggi: untuk puluhan tabung, tombol hapus ada di bawah daftar ("Pilih semua" ada di atas).

**Pengujian.** Browser nyata (database sementara, 47 butir lulus): pilihan cara per jenis barang, centang lewat klik baris dan
tombol Spasi, pilih/lepas semua, ringkasan, Batal tidak mengubah apa pun, simpan (database, total stok, 3 pergerakan, 3 audit
berisi catatan, toast), atomik di server, cara lama tetap jalan, ganti barang menyetel ulang mode, sebutan wadah roll,
hapus semua sampai habis, dan tampilan HP 390 px (baris 44 px, tanpa gulir mendatar). `tsc`, lint, dan `npm run build` bersih.
