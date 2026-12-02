# Tombol Kembali yang mengembalikan tampilan (filter diingat lewat URL)

Tanggal: 2026-12-02. Status: rancangan disetujui Dennis (cakupan: semua pasangan daftar-detail; perilaku: filter diingat
hanya saat kembali). Dibuat dengan skill antislop mode "selama mengerjakan".

## 1. Masalah

Contoh dari Dennis: di Antrian Servis ia memilih tab "Menunggu Review", filter teknisi, dan filter lain, membuka sebuah
job untuk dicek, menekan Kembali, lalu semua pilihannya hilang seperti membuka halaman baru.

Dua penyebab, keduanya ada di kode:
- Filter daftar disimpan di `useState` (memori halaman). Halaman daftar dimuat ulang dari nol saat dikunjungi lagi,
  jadi state itu hilang. Mengganti Kembali menjadi `router.back()` saja TIDAK memperbaikinya.
- "Kembali" di halaman detail adalah `<Link href="...">` ke alamat tetap (mis. `/teknisi/queue`), apa pun halaman
  asalnya. Dari dashboard, bel notifikasi, atau permintaan material pun Kembali selalu melempar ke daftar yang direset.

Pola yang benar sudah ada di aplikasi: Monitoring Pengingat (`reminder-wa/monitoring-tab.tsx`) menyimpan filter di URL
lewat `replaceState`, dan `reminder-wa/member/[id]` memakai `router.back()`.

## 2. Keputusan

| Keputusan | Alasan |
|---|---|
| Filter pindah ke query string URL, ditulis dengan `window.history.replaceState` | Kembali (tombol atau Back browser) memuat ulang halaman dari URL, jadi hanya state yang ada di URL yang selamat. `replaceState` tidak menambah entri riwayat, jadi Back tidak menelusuri tiap perubahan filter. |
| Filter diingat hanya saat kembali, bukan lewat menu sidebar | Keputusan Dennis. Klik menu membuka tampilan segar berfilter bawaan; filter yang menyala diam-diam membuat daftar tampak kosong. |
| Nilai bawaan tidak ditulis ke URL | Alamat tetap bersih (`/teknisi/queue` tanpa buntut). |
| Nilai URL tidak sah jatuh ke bawaan | Alamat bisa diketik atau basi; tidak boleh jadi error atau daftar kosong. |
| Satu komponen `BackLink` berbentuk `<a href>` | Klik biasa memakai riwayat; klik tengah / Ctrl+klik membuka tujuan cadangan di tab baru; tetap tautan sah untuk pembaca layar (R-39). |
| `BackLink` memakai riwayat hanya bila pengguna datang dari dalam aplikasi | Dua syarat: pernah berpindah halaman di tab ini (penghitung di `sessionStorage`) DAN `history.length > 1`. Tanpa itu, halaman yang dibuka langsung atau di tab baru akan punya tombol yang tidak berbuat apa-apa atau malah keluar dari aplikasi. |
| `useListView` memakai URL secara opt-in | Hook itu juga dipakai halaman detail produk; otomatis menulis ke URL akan mencemari alamat detail. |

## 3. Komponen bersama

- `src/lib/nav-history.ts`: `useTrackNavigation()` (menaikkan penghitung `epos:nav-count` di `sessionStorage` setiap
  `pathname` berubah; dipasang di `DashboardShell`; jalur terakhir disimpan di ref supaya render ganda Strict Mode tidak
  menghitung palsu) dan `canGoBackInApp()` (`penghitung > 0 && history.length > 1`).
- `src/lib/use-url-filters.ts`: `useUrlFilters(defaults, rules?)` mengembalikan `[nilai, ubah]`. **State lokal tetap sumber
  kebenaran dan URL hanya cermin** (pola yang sama dengan Monitoring Pengingat): nilai awal dibaca sekali dari
  `useSearchParams()`, lalu sebuah efek menulis state ke URL lewat `replaceState`. Alasan: input yang dikendalikan langsung
  dari URL bisa menimpa karakter yang sedang diketik, karena pembaruan URL di Next.js berjalan sebagai transisi dan
  tampil satu langkah terlambat. Efek yang sama juga menulis ulang URL bila diubah dari luar (mis. klik menu sidebar ke
  halaman yang sama menghapus query), supaya URL selalu sesuai dengan yang tampil. Ada juga `isPageNumber` (aturan siap
  pakai untuk kunci `hal`). `defaults` dan `rules` wajib konstanta tingkat modul.
- `src/components/back-link.tsx`: `BackLink({ fallbackHref, children = 'Kembali', className })`: tampilan sama dengan
  tautan Kembali yang ada (ikon panah, `text-sm text-muted-foreground`).
- `src/components/master-data/list-controls.tsx`: `useUrlListView` (pencarian + halaman di URL) sebagai varian TERPISAH
  dari `useListView`, yang tidak berubah. Dipakai hanya oleh Sparepart; Jasa, Paket, dan halaman detail produk tetap
  memakai `useListView` lokal supaya alamatnya tidak tercemar.
- `src/lib/scroll-restore.ts`: `useScrollRestoration(mainRef)`, dipasang di `DashboardShell` (lihat bagian 6).

## 4. Kunci URL per halaman

| Halaman | Kunci (bawaan) |
|---|---|
| Antrian Servis (`teknisi/queue`) | `tab` (`aktif`: aktif, review, selesai; hanya admin dan kasir yang punya tab), `teknisi` (`all`: all, `__none__`, id), `q` (kosong), `hari` (`all`: all, today, tomorrow, week, atau `YYYY-MM-DD`), `urut` (`default`: default, nearest) |
| Member (`members`) | `q`, `hal` (1) |
| Invoice (`invoices`) | `q`, `status` (`all`), `dari`, `sampai`, `hal` (1) |
| Produk (`master/produk`) | `status` (`active`), `q`, `merek` (`all`), `hal` (1) |
| Sparepart (`master/sparepart`) | `status` (`active`), `q`, `hal` (1) |
| Riwayat teknisi (`teknisi/riwayat`) | `hal` (1) |
| Semua Notifikasi (`notifikasi`) | `tab` (`semua`: semua, belum-dibaca, job), `hal` (1) |

Tidak disimpan di URL: mode pilih Cetak QR dan kotak centangnya, dialog yang terbuka, dan state sementara lain.

## 5. Tombol Kembali yang diganti

`BackLink` menggantikan tautan tetap di: detail job (dua tempat, cadangan `/teknisi/queue`), detail member (`/members`),
detail invoice (`/invoices`), detail produk (`/master/produk`), detail sparepart (`/master/sparepart`), tautan "Kembali ke
{member}" di detail unit AC, `goBack()` di `reminder-wa/member/[id]` (cadangan `/reminder-wa`), dan halaman baru
`/notifikasi` (cadangan = halaman utama perannya, `ROLE_HOME`).

## 6. Posisi gulir

Kontainer gulir aplikasi adalah `<main className="overflow-y-auto">` di `dashboard-shell.tsx`, bukan jendela, sehingga
pemulihan gulir bawaan Next.js tidak berlaku di sana. **Diukur dulu, hasilnya tidak dipulihkan** (uji di browser nyata:
digulir 300 px, buka detail, Kembali, hasilnya 0). Karena itu `useScrollRestoration` ditambahkan: menyimpan `scrollTop`
`<main>` per alamat (path + query) ke `sessionStorage` setiap kali digulir, dan memulihkannya HANYA pada navigasi
mundur/maju: `popstate` menandai alamat tujuan, dan setelah jalur halaman berubah posisinya dipulihkan lewat beberapa
`requestAnimationFrame` (sampai 40 frame) sampai isi cukup tinggi. Navigasi maju tidak disentuh (Next.js sudah menggulir
ke atas sendiri). Setelah ditambahkan: 300 menjadi 300.

## 7. Di luar cakupan

Halaman cetak (Kembali-nya tetap), Kasir Scan (berpindah daftar-detail di satu halaman tanpa navigasi), laporan, audit.

## 8. Pengujian

Browser nyata (database sementara, pola yang sama seperti notifikasi): untuk setiap pasangan, ubah filter, buka detail,
tekan Kembali dan tombol Back browser, pastikan tampilan identik; klik menu sidebar harus membuka tampilan bawaan; buka
langsung dan buka di tab baru harus jatuh ke tujuan cadangan; Kembali dari bel notifikasi harus ke halaman asal; nilai
URL tidak sah jatuh ke bawaan; lebar HP. Build web tidak boleh gagal karena `useSearchParams` (perlu Suspense bila build
memintanya).

## 9. Hasil implementasi dan pengujian (2026-12-02)

Semua halaman di bagian 4 dan 5 selesai, ditambah halaman `/notifikasi` (tab dan halaman ke URL). Dua halaman yang punya
jebakan khusus: daftar Member dan Invoice memanggil `setPage(1)` dari efek saat halaman dibuka, yang akan menimpa halaman
yang dipulihkan; efeknya kini hanya bertindak bila kata pencarian benar-benar berubah dan reset halaman dipindah ke
setter masing-masing filter (efek lama di Invoice juga galat lint `set-state-in-effect`, kini hilang). Di Produk, `page`
diangkat dari `ProductTable` ke induk dan blok reset-saat-render dihapus (memanggil `setState` induk saat render dilarang).

Pengujian di browser nyata (database sementara): 44 butir (admin) + 13 butir (teknisi, HP) lulus. Termasuk: Kembali dan
tombol Back browser mengembalikan tampilan identik; menu sidebar dari halaman lain membuka tampilan segar; URL tidak sah
jatuh ke bawaan; dibuka langsung jatuh ke tujuan cadangan; Kembali dari bel notifikasi ke halaman asal; posisi gulir
dipulihkan; halaman detail produk tidak tercemar query; HP 390 px. Dua temuan yang ternyata bukan cacat aplikasi:
kompilasi pertama `next dev` untuk halaman detail yang lambat, dan popup "scan unit dulu" milik teknisi yang menutupi
tautan Kembali sampai ditutup.
