# Notifikasi: panel bel dan halaman Semua Notifikasi (rancangan)

Tanggal: 2026-12-02. Status: draf, menunggu tinjauan Dennis. Dibuat dengan skill antislop mode **selama mengerjakan**
(pilihan sesi ini). Rancangan ini mengikuti gambar contoh dari Dennis (tangkapan layar panel notifikasi), disesuaikan
dengan aturan antislop dan sistem desain yang sudah dipakai aplikasi.

Pratinjau visual (HTML statis dengan CSS, font, dan ikon aplikasi yang asli, data karangan):
`C:\DENNIS\Foto\ac\mockup-notifikasi\` (lima gambar PNG; sumber HTML dan skrip pembuatnya di subfolder `sumber`).
Rancangan di bawah sudah memuat koreksi yang muncul saat pratinjau diperiksa.

## 1. Latar dan tujuan

Bel notifikasi di header web ([notification-bell.tsx](../../../Nest/epos-frontend-web/src/app/(dashboard)/_components/notification-bell.tsx))
sekarang:
- Menu Radix yang berisi 10 notifikasi terakhir (judul, isi, waktu). Tidak ada tab, ikon per jenis, tombol aksi, atau
  halaman penuh. Komentar di kodenya menunda halaman "semua notifikasi" dengan alasan YAGNI.
- **Tidak bisa dijangkau keyboard.** `@radix-ui/react-menu` memanggil `event.preventDefault()` pada tombol Tab di dalam
  menu, sedangkan baris notifikasinya tombol biasa (bukan `menuitem`). Ini melanggar R-32 (aturan keyboard antislop).
- Tidak punya keadaan error saat daftar gagal dimuat (R-27).

Tujuan: panel seperti gambar contoh (judul, "Tandai semua dibaca", tab Semua / Belum dibaca / Tinjauan Job, ikon per
jenis, tombol aksi per jenis, tautan "Lihat semua notifikasi") plus halaman penuh `/notifikasi`, tanpa mewarisi kerusakan
keyboard di atas.

## 2. Ruang lingkup

Masuk:
- Panel bel baru berbasis Popover.
- Halaman `/notifikasi` (semua peran login).
- Filter `types` di `GET /notifications` (backend, aditif).
- Satu berkas meta bersama (ikon, label aksi, tujuan, grup tab) yang dipakai bel dan halaman.
- Judul notifikasi penjualan baru di backend (`pos.controller.ts`) memuat tanda em dash (R-02): diganti menjadi
  "Penjualan Baru: Siapkan Unit".
  Notifikasi lama yang sudah tersimpan tetap berjudul lama.

Tidak masuk:
- Aplikasi Flutter (tidak disentuh; perubahan API hanya aditif).
- Menebalkan nama di isi notifikasi seperti di gambar. Isi dari backend berupa teks polos; mengurainya lewat pola teks
  mudah salah. Isi tampil apa adanya.
- Entri baru di sidebar, push notifikasi browser, hapus notifikasi.

## 3. Design Read dan dial

Reading this as: panel notifikasi dalam aplikasi untuk tim toko AC (admin, kasir, teknisi, gudang), dalam gaya teal
"Corporate Modernism" yang sudah ada, dial **ENERGY 1 / RHYTHM 1 / MOTION 1**.

Arah desain ada (R-37): token warna dan font di `epos-frontend-web/src/app/globals.css` (primary `#0b6b62`, secondary
`#eaf6f4`, `status-warning` amber, font Plus Jakarta Sans untuk judul dan Inter untuk isi). Tidak memakai palet atau
font baru. RHYTHM 1 benar untuk daftar: baris sengaja seragam, karena perbedaannya ada pada isi dan status.

## 4. Keputusan dan alasannya (R-31)

| Keputusan | Alasan satu baris |
|---|---|
| Bel memakai Popover (`@radix-ui/react-popover`), bukan menu | Daftar berisi tab dan tautan, bukan menu perintah; Popover tidak memblokir Tab dan menangani Escape, klik di luar, dan fokus kembali. |
| Baris = satu tautan `<a href>`; tombol aksi hanya bagian dari tautan itu | Navigasi harus `<a href>` ke tujuan nyata (R-39); tombol di dalam tautan jadi dua kontrol bersarang yang tidak sah dan dua kali Tab per notifikasi. |
| Garis hijau tebal di tepi kiri dibuang | Titik belum dibaca sudah menandai status; garis kedua cuma dekorasi (antislop: garis kiri harus membawa informasi). |
| Kapsul "3 Baru" di header dibuang | Angkanya sudah ada di lencana bel dan tab "Belum dibaca N"; kapsul yang menduplikasi bukan fungsi tambahan (R-09). |
| Ikon jam di samping waktu dibuang | Dekorasi; teks "2 jam lalu" sudah jelas. Waktu dibungkus `<time dateTime>`. |
| Ikon amber hanya untuk jenis "menunggu keputusanmu" | Warna amber memuat arti (butuh tindakan), bukan hiasan; sisanya teal pucat. Palet tetap teal + satu aksen amber (R-29). |
| Ikon Lucide dipertahankan | Seluruh aplikasi memakai Lucide; mencampur set ikon justru merusak konsistensi. Relevansi tiap ikon ada di tabel bagian 8. |
| Tab ke-3 berisi antrean "yang harus kamu tinjau", bukan semua hal berbau job | Keputusan Dennis: tab untuk yang butuh keputusan admin. |
| Tab ke-3 disembunyikan untuk gudang | Gudang tidak menerima jenis notifikasi job; tab kosong tetap adalah tab yang tidak berfungsi (R-26). |
| Filter jenis dikerjakan di server | Tab "Tinjauan Job" harus akurat di seluruh halaman, bukan hanya di 10 notifikasi yang termuat. |

## 5. Panel bel

Struktur:
```
Notifikasi                           [Tandai semua dibaca]
[Semua] [Belum dibaca 3] [Tinjauan Job]
 (ikon)  Judul                                     (titik)
         Isi, maksimal 2 baris
         18 jam lalu                      [Tombol aksi]
 ...
                    Lihat semua notifikasi
```

Perilaku:
- Pemicu: tombol bel dengan `aria-label="Notifikasi, N belum dibaca"` (tanpa angka bila 0). Lencana angka merah yang
  sekarang dipertahankan. Selama panel terbuka, tombol bel berlatar `accent` dengan bingkai tipis (terlihat di gambar
  contoh penuh) supaya jelas panel itu milik tombolnya.
- Posisi: menempel tepat di bawah bel, rata kanan, menimpa konten halaman (seperti gambar contoh penuh). Header dan
  footer tidak ikut bergulir; daftar yang terpotong di tengah baris menandakan masih bisa digulir.
- Konten Popover: `align="end"`, lebar `min(24rem, 100vw - 1.5rem)`, `collisionPadding`, daftar bergulir maksimal
  `min(60vh, 28rem)`, header dan footer di luar area gulir (selalu terlihat). Pada 26rem baris ke-4 cuma menyisakan
  seutas tipis yang tampak seperti cacat; 28rem memotongnya di tengah baris sehingga jelas daftar masih bisa digulir.
- Tab: Radix Tabs yang sudah ada di `components/ui/tabs.tsx`. Tab "Belum dibaca" menampilkan jumlah belum dibaca total
  (endpoint `unread-count`, sudah ada); **angka disembunyikan bila nol** (tab kosong yang masih bertuliskan "4" bertentangan
  dengan pesan "semua sudah dibaca"). Tab lain tanpa angka. Tab aktif dipilih per pembukaan (tidak disimpan).
- Baris: judul tebal + titik bila belum dibaca, ditambah teks tersembunyi "Belum dibaca" (bukan hanya warna). Latar tipis
  `secondary` untuk yang belum dibaca. **Yang sudah dibaca tampil lebih tenang**: kotak ikon abu-abu (`muted` dengan ikon
  `muted-foreground`, 4,88:1), judul bobot sedang, tanpa titik dan tanpa latar (kelihatan di baris ke-4 gambar contoh
  penuh; penanda status, bukan hiasan). Klik: menandai dibaca (hanya bila belum dibaca), lalu navigasi berjalan, popover
  menutup. Klik tengah atau Ctrl+klik membuka tab baru.
- Baris tanpa tujuan (jenis tak dikenal): `<button type="button">` yang hanya menandai dibaca; sudah dibaca = `<div>` biasa.
- Footer: tautan "Lihat semua notifikasi" ke `/notifikasi?tab=<tab aktif>`.
- Header: "Tandai semua dibaca" hanya bila ada yang belum dibaca; nonaktif selama permintaan berjalan. Tinggi baris header
  dikunci (`min-h-8`) supaya panel tidak bergeser 8px ketika tombol itu hilang.
- Realtime: handler socket `notification.new` dan toast tetap; `invalidateQueries(['notifications'])` tetap menyegarkan
  semua kunci (kunci daftar dibuat di bawah `['notifications', ...]`).
- Isi: `line-clamp-2` di panel, penuh di halaman.

Keyboard dan fokus: Tab menjangkau tab, baris, dan footer berurutan; panah kiri/kanan berpindah tab; Escape menutup dan
fokus kembali ke bel. Fokus awal ke tab aktif.

Responsif dan sentuh: target (tab, baris, header, footer) `pointer-coarse:min-h-11` (konvensi yang sudah ada di
`button.tsx`); tidak ada gulir horizontal; teks panjang `break-words` dengan `min-w-0` pada kolom isi.

Ukuran teks: judul `text-sm` (14px), isi dan waktu `text-xs` (12px) sebagai batas bawah. Teks di gambar contoh tampak lebih
kecil dari itu; di layar sungguhan terlalu kecil untuk dibaca nyaman.

Gerak (MOTION 1): tidak ada animasi baru. Animasi buka/tutup bawaan dimatikan di bawah `prefers-reduced-motion`.

Keadaan (R-27): memuat (`LoadingBlock`), kosong per tab dengan sebabnya (bagian 7), dan error dengan tombol "Coba lagi"
(`ErrorBlock`). Gagal menandai dibaca tetap lewat toast yang sudah ada.

## 6. Halaman `/notifikasi`

- Pola yang sudah dipakai: `page.tsx` (server, `requireSession`) + `notifikasi-client.tsx` (client, TanStack Query).
  Proxy tidak perlu diubah: rute di luar `ROLE_PREFIXES` terbuka untuk semua peran yang login.
- Isi: judul "Notifikasi", tab yang sama (tab dipilih lewat `?tab=semua|belum-dibaca|job`), daftar baris yang sama
  (komponen dipakai ulang, isi tidak dipotong), 20 per halaman dengan `PaginationButtons`, "Tandai semua dibaca".
- Tidak masuk sidebar; pintu masuknya footer bel.
- Keadaan memuat, kosong, dan error sama dengan panel.

## 7. Grup tab dan pesan kosong per peran

| Peran | Tab 3 | Jenis di tab 3 | Pesan kosong tab 3 |
|---|---|---|---|
| admin, kasir | Tinjauan Job | `job_review`, `findings_sent`, `unit_added` | "Tidak ada job yang menunggu tinjauanmu." |
| teknisi | Job | `job_assigned`, `job_returned`, `job_cancelled`, `job_handover`, `service_priced` | "Belum ada notifikasi job." |
| gudang | (disembunyikan) | - | - |

Catatan penerima (dari kode): `job_review` hanya dikirim ke admin; `findings_sent` dan `unit_added` ke admin dan kasir.
Jadi tab kasir otomatis hanya memuat dua jenis itu. Pesan kosong tab lain: Semua = "Belum ada notifikasi."; Belum dibaca =
"Semua notifikasi sudah dibaca."

## 8. Meta per jenis (ikon, keputusan, tombol, tujuan)

Tujuan memakai aturan yang sekarang di `notificationHref` (dipindah apa adanya ke berkas meta). Nama ikon Lucide
diverifikasi ada saat implementasi.

| Jenis | Ikon (relevansi) | Butuh keputusan | Tombol | Tujuan |
|---|---|---|---|---|
| `job_review` | ClipboardCheck (tinjau pekerjaan) | ya | Tinjau Job | `/teknisi/jobs/<id>` |
| `findings_sent` | FileSearch (temuan servis) | ya | Tinjau Temuan | `/teknisi/jobs/<id>` |
| `unit_added` | SquarePlus (unit ditambahkan) | ya | Cek Harga Jasa | `/teknisi/jobs/<id>` |
| `request_submitted` | PackagePlus (pengajuan material) | ya | Tinjau Pengajuan | `/material-requests` |
| `unit_correction` | PencilLine (koreksi data) | ya | Tinjau Koreksi | `/administrasi/data-lampau?tab=koreksi` |
| `unit_data_completed` | CalendarClock (atur siklus servis) | tidak | Atur Jadwal | `/reminder-wa/member/<id>` |
| `service_due` | AlarmClock (jatuh tempo) | tidak | Buat Job Servis | `/service-orders/intake?memberId=<id>&jatuhTempo=1` |
| `penjualan_baru` | ShoppingCart | tidak | Siapkan Unit | `/kasir-scan` |
| `stok_menipis` | PackageMinus | tidak | Lihat Stok | `/master/sparepart` |
| `opname_selesai` | ListChecks | tidak | Lihat Hasil | `/stock/opname` |
| `job_assigned` | Wrench (tugas pekerjaan) | tidak | Buka Job | `/teknisi/jobs/<id>` |
| `job_returned` | Undo2 (dikembalikan) | tidak | Perbaiki Job | `/teknisi/jobs/<id>` |
| `job_cancelled` | CircleX | tidak | Lihat Job | `/teknisi/jobs/<id>` |
| `job_handover` | ArrowLeftRight (dialihkan) | tidak | Lihat Antrian | `/teknisi/queue` |
| `service_priced` | Banknote (harga jasa) | tidak | Buka Job | `/teknisi/jobs/<id>` |
| `request_decided` | PackageCheck | tidak | Lihat Antrian | `/teknisi/queue` |
| (tak dikenal) | Bell | tidak | (tanpa tombol) | (tanpa tujuan) |

"Butuh keputusan" = ikon berlatar amber (`status-warning` dengan transparansi, ikon `status-warning-foreground`); lainnya
ikon `primary` di atas `secondary`. Warna ini hanya berlaku selama notifikasi belum dibaca; setelah dibaca, semua jenis
memakai kotak ikon abu-abu (bagian 5).

Kontras dihitung dengan alat antislop-human (bukan ditebak): `#0b6b62` di atas `#eaf6f4` 5,76:1; teks pudar `#606b69` di
atas `#eaf6f4` 4,99:1 dan di atas putih 5,52:1; `#0e1e1d` di atas `#eaf6f4` 15,54:1; `#422006` di atas amber pucat
`#fdf0da` 12,95:1. Semua lolos AA 4,5:1. Pasangan yang berubah saat implementasi dihitung ulang.

## 9. Backend

- `NotificationsQueryDto`: tambah `types?: string[]`. Parameter `types=a,b,c` dipecah koma, dipangkas, entri kosong
  dibuang; `@IsArray`, `@ArrayMaxSize(20)`, `@Matches(/^[a-z_]+$/, { each: true })`.
- `NotificationsService.findAll`: `where` ditambah `type: { in: types }` bila `types` terisi; kombinasi dengan
  `unreadOnly` tetap berlaku. `unread-count` dan `markRead` tidak berubah.
- Aditif: klien lama (app Flutter) tidak mengirim `types`, perilakunya sama.
- Tes baru `notifications.service.spec.ts` (belum ada spec notifikasi): filter jenis, kombinasi dengan `unreadOnly`, tanpa
  filter, dan validasi DTO (karakter tak sah ditolak, lebih dari 20 ditolak).
- Judul notifikasi penjualan baru di `pos.controller.ts`: tanda em dash diganti titik dua ("Penjualan Baru: Siapkan Unit").

## 10. Struktur kode web

Baru: `components/ui/popover.tsx` (pembungkus gaya shadcn di atas `@radix-ui/react-popover`),
`(dashboard)/_components/notification-meta.ts`, `(dashboard)/_components/notification-list.tsx` (baris + daftar + keadaan,
dipakai bel dan halaman), `(dashboard)/notifikasi/page.tsx` dan `notifikasi-client.tsx`.

Diubah: `notification-bell.tsx` (ditulis ulang), `dashboard-shell.tsx` (meneruskan `role` ke bel; `user.role` sudah ada
di sana), `package.json` dan `package-lock.json` (satu dependensi baru).

Kunci query: `['notifications', 'list', tab, page]`, `['notifications', 'unread-count']`. Semua di bawah `['notifications']`,
jadi `invalidateQueries` dari socket tetap menyegarkan semuanya.

## 11. Pengujian dan verifikasi

Backend: `npx tsc --noEmit`, `npm test`, `npm run build`.

Web: `npm run lint`, `npm run build` (tidak ada skrip tes). Verifikasi nyata di browser dengan database sementara
(pola yang sudah dipakai di sesi sebelumnya: database `epos_*_tmp`, backend di port lain, notifikasi diisi lewat API):
- Tiap kontrol diklik satu per satu dan hasilnya dicatat (bel, tiga tab, tiap jenis notifikasi, tombol aksi, tandai semua
  dibaca, footer, halaman `/notifikasi` dan paging).
- Hanya keyboard: urutan Tab, panah antar tab, Escape, fokus kembali ke bel.
- Lebar HP 390 px: tanpa gulir horizontal, target sentuh cukup, footer terlihat.
- Keadaan kosong per tab, memuat, dan error (API dimatikan).
- Tiga peran (admin, teknisi, gudang) untuk isi tab ke-3. Aplikasi tidak punya pengalih tema, jadi hanya tema terang
  yang dikirim (R-34).
- Konsol bebas galat. Laporan Delivery Gate antislop disertakan bersama hasil akhir.

## 12. Risiko dan catatan

- **Dependensi baru** `@radix-ui/react-popover`: `package.json` dan lockfile berubah; deploy VPS harus memasang paket baru
  (periksa langkah build web di `deploy-vps.sh` sebelum rilis).
- Next.js 16: baca `node_modules/next/dist/docs/` (sesuai `epos-frontend-web/AGENTS.md`) sebelum menulis `Link` dan halaman.
- Peran `gudang` ada di kode dan penjaga rute tetapi tidak disebut di CLAUDE.md (dokumen tertinggal; di luar cakupan).
- Teks tombol aksi (bagian 8) adalah usulan dan mudah diubah saat tinjauan.
- Tidak ada commit atau push tanpa aba-aba Dennis; push ke `origin/production` = rilis.
