# Tombol Kembali yang mengembalikan tampilan (rencana kerja)

> Spec: [2026-12-02-kembali-mengingat-filter-design.md](../specs/2026-12-02-kembali-mengingat-filter-design.md).
> Dikerjakan inline satu sesi. Antislop mode "selama mengerjakan". **Commit/push hanya bila Dennis meminta.**

**Status (2026-12-02):** Task 1 sampai 8 selesai dan terverifikasi (tsc, build, lint berkas sendiri bersih; 57 butir uji
browser nyata lulus). Tambahan di luar rencana awal: `/notifikasi` (tab dan halaman ke URL), `useUrlListView`, `isPageNumber`,
dan `scroll-restore.ts` (Task 7 terbukti perlu: gulir tidak dipulihkan tanpanya). **Belum di-commit.**

**Tujuan:** filter daftar diingat lewat URL dan tombol Kembali memakai riwayat, untuk semua pasangan daftar-detail.
**Teknologi:** Next.js 16 (`useSearchParams`, `window.history.replaceState`), React 19, TanStack Query.
**Cwd perintah web:** `Nest/epos-frontend-web`.

## Task 1: Fondasi (satu commit logis)

Berkas baru: `src/lib/nav-history.ts`, `src/lib/use-url-filters.ts`, `src/components/back-link.tsx`.
Berkas diubah: `src/app/(dashboard)/_components/dashboard-shell.tsx` (panggil `useTrackNavigation()`).

- [ ] `nav-history.ts`: `useTrackNavigation()` + `canGoBackInApp()` (spec bagian 3). Semua akses `sessionStorage` dibungkus
  try/catch (bisa melempar di jendela privat); tanpa penyimpanan, jatuh ke syarat `history.length > 1` saja.
- [ ] `use-url-filters.ts`: `useUrlFilters(defaults, validators?)` (spec bagian 3). `validators` per kunci menolak nilai tak sah.
- [ ] `back-link.tsx`: `<Link href={fallbackHref}>`; `onClick` biasa + `canGoBackInApp()` = `preventDefault()` lalu
  `router.back()`; klik dengan modifier (Ctrl/Meta/Shift/tengah) dibiarkan.
- [ ] Verifikasi: `npx tsc --noEmit`, `npx eslint` pada tiga berkas itu.

## Task 2: Antrian Servis dan detail job

- [ ] `teknisi/queue/queue-client.tsx`: lima `useState` (`statusTab`, `technicianFilter`, `query`, `dayFilter`,
  `sortMode`) diganti `useUrlFilters` (kunci: tab, teknisi, q, hari, urut). `resetFilters()` memakai `ubah`.
  Mode pilih Cetak QR tetap `useState`. Untuk peran teknisi kunci `teknisi` diabaikan.
- [ ] `teknisi/jobs/[id]/job-detail-client.tsx`: dua tautan `href="/teknisi/queue"` jadi `BackLink`.

## Task 3: Member

- [ ] `members/page.tsx`: `search` dan `page` ke `useUrlFilters` (q, hal); `debounced` diinisialisasi dari URL.
- [ ] `members/[id]/member-detail-client.tsx`: Kembali jadi `BackLink` (cadangan `/members`).

## Task 4: Invoice

- [ ] `invoices/page.tsx`: `search`, `status`, `from`, `to`, `page` ke `useUrlFilters` (q, status, dari, sampai, hal).
- [ ] `invoices/[id]/invoice-detail-client.tsx`: Kembali jadi `BackLink` (cadangan `/invoices`).

## Task 5: Produk dan Sparepart

- [ ] `master/produk/page.tsx`: `status`, `search`, `brand` ke `useUrlFilters` (status, q, merek); `page` di
  `ProductTable` ke URL (hal) dengan reset ke 1 saat pencarian/merek berubah yang sudah ada.
- [ ] `components/master-data/list-controls.tsx`: `useListView(items, searchText, { url: true })` opt-in; hanya
  `master/sparepart/page.tsx` yang mengaktifkannya (q, hal). `master/sparepart/page.tsx`: `status` ke URL.
- [ ] `master/produk/[id]/product-detail-client.tsx` dan `master/sparepart/[id]/sparepart-detail-client.tsx`: `BackLink`.

## Task 6: Riwayat teknisi, notifikasi, pengingat, unit AC

- [ ] `teknisi/riwayat/riwayat-client.tsx`: `page` ke URL (hal).
- [ ] `notifikasi/notifikasi-client.tsx`: tambah `BackLink` di atas judul (cadangan `ROLE_HOME[role]`).
- [ ] `reminder-wa/member/[id]/member-schedule-client.tsx`: `goBack()` dan tombolnya diganti `BackLink` (cadangan `/reminder-wa`).
- [ ] `components/ac-unit-detail-view.tsx`: "Kembali ke {member.name}" jadi `BackLink` (cadangan halaman member itu).

## Task 7: Posisi gulir (diuji dulu, boleh dibatalkan)

- [ ] Ukur: setelah Task 2, apakah Kembali memulihkan gulir `<main>`? Jika ya, lewati langkah ini.
- [ ] Jika tidak: `dashboard-shell.tsx` menyimpan `main.scrollTop` per `pathname+search` ke `sessionStorage` saat
  menggulir (didebounce) dan memulihkannya setelah navigasi mundur (`popstate`) lewat beberapa `requestAnimationFrame`
  sampai isi cukup tinggi. Jika hasilnya tidak andal, batalkan dan laporkan.

## Task 8: Verifikasi

- [ ] `npm run lint` (berkas sendiri bersih), `npx tsc --noEmit`, `npm run build` (waspada `useSearchParams` tanpa Suspense).
- [ ] Browser nyata (database sementara, skrip di scratchpad sesi): tiap pasangan, Kembali dan Back browser;
  menu sidebar membuka tampilan bawaan; buka langsung dan tab baru jatuh ke cadangan; Kembali dari bel ke halaman asal;
  nilai URL tidak sah jatuh ke bawaan; HP 390px; konsol bersih.
- [ ] Laporan Delivery Gate antislop.
