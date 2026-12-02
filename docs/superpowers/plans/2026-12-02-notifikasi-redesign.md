# Notifikasi: panel bel dan halaman Semua Notifikasi (rencana kerja)

> Spec: [2026-12-02-notifikasi-redesign-design.md](../specs/2026-12-02-notifikasi-redesign-design.md). Pratinjau visual:
> `C:\DENNIS\Foto\ac\mockup-notifikasi\`. Dikerjakan inline di satu sesi (tanpa sub-agen). Antislop mode "selama
> mengerjakan". **Commit/push hanya bila Dennis meminta** (push ke `origin/production` = rilis).

**Status (2026-12-02):** Task 1 sampai 7 selesai dan terverifikasi (backend 839 tes lulus + `tsc` bersih; web lint berkas
sendiri bersih, `tsc` dan `build` lulus; 72 butir uji browser nyata lulus). **Belum di-commit.**

**Tujuan:** panel bel baru (Popover, tab, ikon, tombol aksi), halaman `/notifikasi`, dan filter `types` di backend.

**Arsitektur:** satu berkas meta (`notification-meta.ts`) memegang ikon, label aksi, tujuan, dan grup tab per peran;
satu berkas daftar (`notification-list.tsx`) memegang baris dan keadaan memuat/kosong/error; bel dan halaman memakai
keduanya. Backend hanya menambah parameter `types` (aditif).

**Teknologi:** NestJS 11 + Prisma + Jest (backend); Next.js 16, React 19, TanStack Query, Radix Tabs/Popover, Tailwind v4,
lucide-react (web).

---

## Peta berkas

Backend (`Nest/epos-backend/src/`):
- Ubah `notifications/dto/notifications-query.dto.ts`: tambah `types`.
- Ubah `notifications/notifications.service.ts`: `findAll` memakai `types`.
- Baru `notifications/notifications.service.spec.ts`: tes filter dan validasi DTO.
- Ubah `pos/pos.controller.ts:36`: judul tanpa em dash.

Web (`Nest/epos-frontend-web/`):
- Ubah `package.json`, `package-lock.json`: `@radix-ui/react-popover`.
- Baru `src/components/ui/popover.tsx`.
- Baru `src/app/(dashboard)/_components/notification-meta.ts`.
- Baru `src/app/(dashboard)/_components/notification-queries.ts`: hook data bersama (`useUnreadCount`,
  `useNotificationList`, `useMarkRead`) yang dipakai bel dan halaman; ditambahkan saat pengerjaan supaya kunci query
  dan mutasi tidak digandakan.
- Baru `src/app/(dashboard)/_components/notification-list.tsx`.
- Tulis ulang `src/app/(dashboard)/_components/notification-bell.tsx`.
- Ubah `src/app/(dashboard)/_components/dashboard-shell.tsx`: teruskan `role`.
- Baru `src/app/(dashboard)/notifikasi/page.tsx` dan `notifikasi-client.tsx`.

---

## Task 1: Backend, filter `types` (TDD)

**Files:** `notifications-query.dto.ts`, `notifications.service.ts`, `notifications.service.spec.ts` (baru).

- [ ] **Step 1: Tulis tes yang gagal.** Buat `notifications.service.spec.ts`:

```ts
import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { NotificationsService } from './notifications.service';
import { NotificationsQueryDto } from './dto/notifications-query.dto';

function harness() {
  const findMany = jest.fn(async () => []);
  const count = jest.fn(async () => 0);
  const prisma: any = {
    notification: { findMany, count },
    $transaction: jest.fn(async (ops: Promise<unknown>[]) => Promise.all(ops)),
  };
  const svc = new NotificationsService(prisma, {} as any, {} as any);
  return { svc, findMany, count };
}

describe('NotificationsService.findAll: filter jenis', () => {
  it('tanpa types: tidak ada filter type (perilaku lama, aman untuk app Flutter)', async () => {
    const { svc, findMany } = harness();
    await svc.findAll('u1', plainToInstance(NotificationsQueryDto, {}));
    expect(findMany.mock.calls[0][0].where).toEqual({ userId: 'u1' });
  });

  it('types: memfilter type IN (...)', async () => {
    const { svc, findMany, count } = harness();
    await svc.findAll('u1', plainToInstance(NotificationsQueryDto, { types: 'job_review,findings_sent' }));
    expect(findMany.mock.calls[0][0].where).toEqual({ userId: 'u1', type: { in: ['job_review', 'findings_sent'] } });
    expect(count.mock.calls[0][0].where).toEqual({ userId: 'u1', type: { in: ['job_review', 'findings_sent'] } });
  });

  it('types digabung unreadOnly', async () => {
    const { svc, findMany } = harness();
    await svc.findAll('u1', plainToInstance(NotificationsQueryDto, { types: 'job_review', unreadOnly: 'true' }));
    expect(findMany.mock.calls[0][0].where).toEqual({ userId: 'u1', read: false, type: { in: ['job_review'] } });
  });

  it('types kosong atau hanya koma: dianggap tanpa filter', async () => {
    const { svc, findMany } = harness();
    await svc.findAll('u1', plainToInstance(NotificationsQueryDto, { types: ' , ,' }));
    expect(findMany.mock.calls[0][0].where).toEqual({ userId: 'u1' });
  });
});

describe('NotificationsQueryDto.types: validasi', () => {
  const errorsFor = (plain: Record<string, unknown>) => validate(plainToInstance(NotificationsQueryDto, plain));

  it('menerima daftar jenis huruf kecil dan garis bawah', async () => {
    expect(await errorsFor({ types: 'job_review,unit_added' })).toHaveLength(0);
  });
  it('menolak karakter tak sah', async () => {
    expect((await errorsFor({ types: "job_review,x'; DROP" })).length).toBeGreaterThan(0);
    expect((await errorsFor({ types: 'Job-Review' })).length).toBeGreaterThan(0);
  });
  it('menolak lebih dari 20 jenis', async () => {
    const many = Array.from({ length: 21 }, (_, i) => `jenis_${String.fromCharCode(97 + (i % 26))}`).join(',');
    expect((await errorsFor({ types: many })).length).toBeGreaterThan(0);
  });
});
```

- [ ] **Step 2: Jalankan, harus gagal.**
  Run (cwd `Nest/epos-backend`): `npx jest src/notifications/notifications.service.spec.ts`
  Expected: gagal (filter belum ada: `where` tanpa `type`).

- [ ] **Step 3: Implementasi.** Di `notifications-query.dto.ts` ganti impor dan tambah properti:

```ts
import { Transform, Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsBoolean, IsInt, IsOptional, Matches, Max, Min } from 'class-validator';
// ... (properti page, pageSize, unreadOnly tetap)

  // ?types=job_review,findings_sent : saring menurut jenis (tab "Tinjauan Job"). Boleh juga diulang (?types=a&types=b).
  // Kosong/tanpa nilai = tanpa filter. Hanya huruf kecil dan garis bawah (nilai masuk ke query Prisma).
  @IsOptional()
  @Transform(({ value }) => {
    const parts = (Array.isArray(value) ? value : [value]).flatMap((v) => String(v).split(','));
    return parts.map((p) => p.trim()).filter(Boolean);
  })
  @IsArray()
  @ArrayMaxSize(20, { message: 'Maksimal 20 jenis notifikasi' })
  @Matches(/^[a-z_]+$/, { each: true, message: 'Jenis notifikasi tidak valid' })
  types?: string[];
```

  Di `notifications.service.ts` `findAll`:

```ts
    const where = {
      userId,
      ...(query.unreadOnly ? { read: false } : {}),
      ...(query.types?.length ? { type: { in: query.types } } : {}),
    };
```

- [ ] **Step 4: Jalankan, harus lulus.** Sama seperti Step 2. Expected: semua tes di berkas itu PASS.

- [ ] **Step 5: Judul tanpa em dash.** `pos/pos.controller.ts:36`: `'Penjualan Baru — Siapkan Unit'` jadi `'Penjualan Baru: Siapkan Unit'`.

- [ ] **Step 6: Seluruh backend.** Run: `npx tsc --noEmit` (exit 0) dan `npx jest` (semua suite lulus; sebelumnya 831 tes).

---

## Task 2: Web, dependensi dan komponen Popover

**Files:** `package.json`, `package-lock.json`, `src/components/ui/popover.tsx`.

- [ ] **Step 1:** `npm install @radix-ui/react-popover` (cwd `Nest/epos-frontend-web`). Expected: hanya `package.json` dan
  `package-lock.json` berubah (`git diff --stat`), tanpa peringatan peer dependency React 19.
- [ ] **Step 2:** Buat `popover.tsx` bergaya `dropdown-menu.tsx` (Root, Trigger, Content dengan Portal). Kelas Content:
  `bg-popover text-popover-foreground z-50 rounded-xl border shadow-lg outline-hidden`, animasi buka/tutup yang sama
  dengan dropdown ditambah `motion-reduce:animate-none`, `origin-(--radix-popover-content-transform-origin)`.
- [ ] **Step 3:** `npx tsc --noEmit` tidak menambah galat baru.

---

## Task 3: Web, `notification-meta.ts`

**File:** `src/app/(dashboard)/_components/notification-meta.ts` (baru).

Antarmuka yang dipakai berkas lain (nama harus konsisten):

```ts
export interface NotificationItem { id: string; title: string; body: string | null; type: string; target: string | null; read: boolean; createdAt: string }
export type NotificationTab = 'semua' | 'belum-dibaca' | 'job';
export interface NotificationMeta { Icon: LucideIcon; needsDecision: boolean; action: string | null }
export function getNotificationMeta(type: string): NotificationMeta;            // tak dikenal: Bell, tanpa aksi
export function notificationHref(n: { type: string; target: string | null }): string | null;
export function tabsForRole(role: Role): { key: NotificationTab; label: string }[];
export function typesForTab(role: Role, tab: NotificationTab): string[] | undefined;  // 'job' -> daftar jenis, lainnya undefined
export function emptyCopy(role: Role, tab: NotificationTab): { title: string; hint: string };
```

- [ ] **Step 1:** `notificationHref` dipindah APA ADANYA dari `notification-bell.tsx` (16 jenis, tidak berubah).
- [ ] **Step 2:** `getNotificationMeta` memetakan ikon, "butuh keputusan", dan label aksi persis tabel bagian 8 spec
  (`job_review`, `findings_sent`, `unit_added`, `request_submitted`, `unit_correction` = butuh keputusan).
- [ ] **Step 3:** `tabsForRole`: admin/kasir = Semua, Belum dibaca, Tinjauan Job; teknisi = Semua, Belum dibaca, Job;
  gudang = Semua, Belum dibaca. `typesForTab`: admin/kasir `['job_review','findings_sent','unit_added']`; teknisi
  `['job_assigned','job_returned','job_cancelled','job_handover','service_priced']`.
- [ ] **Step 4:** `emptyCopy` memakai pesan bagian 7 spec (Semua "Belum ada notifikasi."; Belum dibaca "Semua notifikasi
  sudah dibaca."; Tinjauan Job "Tidak ada job yang menunggu tinjauanmu."; Job "Belum ada notifikasi job.").

---

## Task 4: Web, `notification-list.tsx`

**File:** `src/app/(dashboard)/_components/notification-list.tsx` (baru, `'use client'`).

- [ ] `NotificationRow({ n, clamp, onRead, onNavigate })`: `<Link>` bila ada tujuan; `<button type="button">` bila tanpa
  tujuan dan belum dibaca; `<div>` bila tanpa tujuan dan sudah dibaca. Kelas persis mockup
  (`build.cjs` di `C:\DENNIS\Foto\ac\mockup-notifikasi\sumber\`): kotak ikon `size-9 rounded-lg` (amber bila
  `needsDecision` dan belum dibaca, teal pucat bila belum dibaca, abu-abu bila sudah dibaca), judul `text-sm`
  (`font-semibold` belum dibaca, `font-medium` sudah), titik `bg-primary` + teks `sr-only` "Belum dibaca", isi
  `text-xs text-muted-foreground` (`line-clamp-2` bila `clamp`), baris bawah `<time dateTime title>` dan tombol aksi
  (bagian dari tautan, bukan kontrol kedua), `pointer-coarse:min-h-11`.
- [ ] `NotificationListBody({ isLoading, isError, items, onRetry, empty, clamp, onRead, onNavigate })`: `LoadingBlock`
  ("Memuat notifikasi"), `ErrorBlock` ("Notifikasi gagal dimuat." / "Periksa koneksi internet, lalu coba lagi." +
  `onRetry`), pesan kosong, atau `<ul>` baris dengan pemisah.

---

## Task 5: Web, tulis ulang `notification-bell.tsx`

- [ ] Props `{ role: Role }`. `Popover` + `Tabs` terkontrol. Kunci query `['notifications','list', tab]`; `types` dari
  `typesForTab`, `unreadOnly=true` untuk tab Belum dibaca; `pageSize=10`; `enabled: open`.
- [ ] Pemicu: `Button ghost icon` + `data-[state=open]:bg-accent` + `aria-label` "Notifikasi, N belum dibaca"; lencana
  angka (`9+`) `aria-hidden`.
- [ ] Header "Notifikasi" + "Tandai semua dibaca" (hanya bila belum dibaca > 0, nonaktif saat pending, baris `min-h-8`).
- [ ] Tab: angka hanya di "Belum dibaca" dan disembunyikan bila 0; `pointer-coarse:h-11`.
- [ ] Footer: `<Link href="/notifikasi?tab=<tab aktif>">Lihat semua notifikasi</Link>`, menutup panel saat diklik.
- [ ] Buka panel: reset tab ke Semua; fokus awal ke tab aktif (`onOpenAutoFocus`).
- [ ] Pertahankan efek socket `notification.new` + toast + `invalidateQueries(['notifications'])` dan invalidasi
  `unit-corrections`.
- [ ] `dashboard-shell.tsx`: `<NotificationBell role={user.role} />`.

---

## Task 6: Web, halaman `/notifikasi`

- [ ] `notifikasi/page.tsx` (server): `await requireSession()`, `await searchParams`, `initialTab` valid atau `semua`
  (tab `job` untuk gudang jatuh ke `semua`); render `<NotifikasiClient role initialTab />`.
- [ ] `notifikasi-client.tsx`: judul `h1`, tombol "Tandai semua dibaca" (outline sm), tab sama, daftar tanpa
  `line-clamp`, 20 per halaman, `PaginationButtons`, "Halaman X dari Y · N notifikasi". Ganti tab mereset ke halaman 1.
  Kunci query `['notifications','page', tab, page]`.

---

## Task 7: Verifikasi

- [ ] Web: `npm run lint`, `npm run build` (cwd `Nest/epos-frontend-web`), lalu `npx tsc --noEmit`.
- [ ] Browser nyata (database sementara `epos_notif_tmp`, backend port 3199, `next dev` port 3198, notifikasi diisi
  lewat SQL, tanpa WhatsApp/push): alat dari `C:\DENNIS\Foto\ac\sumber-panduan-admin\` (`lab.cjs`, `harness.cjs`).
  Catat hasil setiap butir:
  1. Panel terbuka/menutup (klik bel, Escape, klik di luar); fokus kembali ke bel.
  2. Tiga tab menampilkan isi yang benar; tab Belum dibaca menyembunyikan angka saat nol.
  3. Klik baris: menandai dibaca dan membuka tujuan yang benar; klik tengah membuka tab baru.
  4. "Tandai semua dibaca" dan footer "Lihat semua notifikasi" (membawa `?tab=`).
  5. Hanya keyboard: Tab menjangkau tab, baris, footer; panah antar tab; Escape.
  6. Lebar HP 390 px: tanpa gulir horizontal, panel muat.
  7. Keadaan kosong, memuat, dan error (backend dimatikan).
  8. Halaman `/notifikasi`: paging, ganti tab, `?tab=job`.
  9. Peran admin, teknisi (tab "Job"), gudang (tanpa tab ke-3).
  10. Konsol bebas galat.
- [ ] Laporan Delivery Gate antislop disertakan di hasil akhir.
- [ ] Bersihkan: hentikan server sementara, hapus database `epos_notif_tmp`.

---

## Pemeriksaan mandiri rencana terhadap spec

- Panel, tab per peran, ikon/aksi, keadaan, kunci query, Popover: Task 3 sampai 5.
- Halaman `/notifikasi`: Task 6. Filter `types` + judul tanpa em dash: Task 1.
- Dependensi baru dan catatan deploy: Task 2 (deploy VPS memasang paket baru, dicek sebelum rilis).
- Konsistensi nama: `NotificationItem`, `NotificationTab`, `getNotificationMeta`, `notificationHref`, `tabsForRole`,
  `typesForTab`, `emptyCopy` dipakai sama di Task 3, 4, 5, 6.
