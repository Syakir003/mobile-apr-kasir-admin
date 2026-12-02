# Catatan untuk Mobile (Syakir): waktu "diselesaikan teknisi" dan Kirim Pengingat banyak unit

Tanggal: 2026-12-02. Dibuat dari pekerjaan di folder Skenario 1 (branch `production`) oleh Dennis + Claude.
Status saat ditulis: `e4ca79c` (Kirim Pengingat banyak unit) dan `973168a` (waktu teknisi mengajukan selesai) sudah di-push ke
`origin/production`. Perbaikan tanggal pasang (bagian 1.3) **belum di-commit/di-push**. Semuanya baru berlaku di VPS setelah
deploy berikutnya, dan **belum diuji di APK**. Isi catatan ini dari kode backend dan web; Flutter hanya dibaca, tidak diubah.

Singkatnya: **tidak ada yang merusak APK saat ini.** Semua butir di bawah bersifat penyesuaian tampilan atau fitur tambahan.
Perhitungan tanggal sudah benar karena dikerjakan di server.

---

## 1. Waktu teknisi mengajukan selesai (`submittedAt`)

### 1.1 Apa yang berubah di backend
Admin sering menyetujui job berhari-hari setelah teknisi menekan Ajukan Selesai. Dulu "servis terakhir" dan jadwal pengingat
berikutnya dihitung dari hari admin menyetujui (`completedAt`), jadi jadwalnya ikut mundur. Sekarang:
- Kolom baru `technician_jobs.submitted_at` (migrasi `20261202000000_job_submitted_at`). Diisi server saat
  `PATCH /technician-jobs/:id/submit-for-review` (termasuk `allInOrder: true`: semua unit satu order memakai SATU waktu yang
  sama). **APK sudah memanggil endpoint ini, jadi pengajuan dari HP otomatis tercatat tanpa perubahan apa pun.**
- Dikosongkan lagi (`null`) bila admin mengembalikan job (`send-back`). Diajukan ulang = waktu baru.
- `approve-complete` memakai `submittedAt` (bukan waktu persetujuan) untuk `lastServiceDate`, `nextServiceDate`, dan, khusus
  job `pemasangan`, `installationDate`. `completedAt` tetap = saat admin menyetujui.
- Job lama tanpa `submittedAt` (mis. diajukan sebelum fitur ini) jatuh ke waktu persetujuan seperti dulu. Jadwal berikutnya
  yang hasilnya sudah lewat disimpan apa adanya (tampil "Terlambat" di Monitoring Jadwal; cron tetap hanya H-3 dan H+7).
- Respons job membawa `submittedAt` (ISO string atau `null`), di tempat yang sama dengan `completedAt` (kolom biasa tabel job).

### 1.2 Yang perlu/ bisa dikerjakan di Flutter (opsional, tampilan)
Hanya agar teknisi/admin yang membuka detail job di HP melihat dua waktu yang berbeda, seperti web. Titik kode:
- `data/repositories/job_repository.dart`, `technicianJobRowFromNest` (~baris 111): **pemetaan field di sini eksplisit**, jadi
  `submittedAt` tidak akan sampai ke model kalau tidak ditambahkan: `'submitted_at': j['submittedAt'],`.
- `data/models/technician_job.dart`: tambah field `DateTime? submittedAt` (konstruktor ~106, deklarasi ~161) dan di
  `fromMap` (~265): `submittedAt: _toDate(data['submitted_at'])`.
- `features/jobs/job_detail_screen.dart` (~1396-1397, kartu rincian): tambahkan baris
  `if (showUnit && job.submittedAt != null) _row('Diselesaikan teknisi', _formatDate(job.submittedAt!))` sebelum baris
  `Selesai`, dan ganti label baris `Selesai` (yang memakai `completedAt`) menjadi `Disetujui`, sama dengan web. Dua baris
  berlabel "selesai" yang artinya beda akan membingungkan. Jangan ubah segmen "Selesai" di timeline status (~1276); itu
  tahap job, bukan waktu.

### 1.3 Tanggal pasang job pemasangan (backend, belum di-push)
Sebelumnya `installationDate` memakai waktu persetujuan sementara servis terakhir sudah memakai waktu teknisi, sehingga
unit tampak "dipasang" setelah servis terakhirnya. Diperbaiki di backend: `installationDate` ikut `submittedAt`. Tidak ada
yang perlu diubah di Flutter; layar unit hanya menampilkan tanggal yang sudah benar.

### 1.4 Panel persetujuan di web tidak ada padanannya di HP
Web menampilkan "Diselesaikan teknisi pada <tanggal>" dan label "hari sejak diselesaikan teknisi" di panel Setujui (isian
siklus servis). **Dari penelusuran di kode, Flutter tidak punya layar Setujui/Kembalikan job**: `callUpdateJobStatus`
(`job_providers.dart` ~446) punya cabang `approve` dan `send_back`, tetapi aksi yang dikirim dari UI hanya `start`,
`submit_review`, dan `cancel`. Jadi tidak ada yang perlu dibuat untuk panel itu kecuali nanti HP diberi layar persetujuan
admin. Bila itu dikerjakan: `approve-complete` untuk job cuci/maintenance/pemasangan wajib membawa
`reminderEnabled` dan `serviceIntervalDays` (kalau tidak, 400 `Siklus servis berikutnya wajib diisi...` kecuali unit sudah
punya siklus), dan tampilkan `submittedAt` sebagai acuan hitungan jadwal.

---

## 2. Kirim Pengingat banyak unit (satu pesan WA dirangkum per pelanggan)

### 2.1 Endpoint baru (admin saja)
`POST /reminders/members/:memberId/send-now`, body `{ "unitIds": ["...", "..."] }` (1 sampai 50 id, unik).

Perilaku: unit dikelompokkan menurut (jenis `reminder_h3` / `reminder_h7`, tanggal jatuh tempo WIB) persis seperti cron; satu
kelompok = satu pesan WA berisi daftar unit. Beda tanggal atau jenis = pesan terpisah.

Respons:
```
{
  "phone": "62855...",
  "messages": [
    { "kind": "reminder_h3|reminder_h7", "dueDate": "2026-12-05", "unitIds": ["..."],
      "status": "terkirim|gagal|...", "error": null, "sentAt": "..." }
  ],
  "skipped": [ { "unitId": "...", "label": "Daikin 1PK (Ruang Rapat)", "lastSentAt": "..." } ]
}
```
- `skipped` = unit yang pengingatnya baru dikirim (pending/terkirim) dalam 24 jam terakhir. Unit itu DILEWATI dan unit lain
  tetap terkirim; bukan error. Bila semua unit terpilih terlewati, `messages` kosong.
- Satu `message` bisa `status: 'gagal'` (provider WA menolak) tanpa membatalkan pesan lain; tampilkan `error`-nya.
- Penolakan seluruh permintaan (HTTP 400, pesan diawali nama unit bila terkait satu unit): AC belum dipasang, data belum
  lengkap, pengingat dimatikan, belum ada jadwal berikutnya, ada unit milik pelanggan lain, pelanggan nonaktif/opt-out WA/
  tanpa HP valid. 404 bila ada id unit yang tidak ditemukan. Tampilkan pesan server apa adanya.
- Beda dengan endpoint per unit (`POST /reminders/units/:unitId/send-now`): yang itu menolak dengan 409 bila unit baru
  dikirimi (< 24 jam). **Endpoint per unit tidak diubah**, jadi tombol "Kirim sekarang" di APK tetap jalan seperti sekarang.
  Bedanya hanya: dari HP, pelanggan multi-AC menerima satu WA per unit; dari web, satu WA dirangkum.

### 2.2 Perilaku di web (acuan tampilan)
Di halaman jadwal pelanggan, tabel "Set AC milik pelanggan" punya kotak centang per unit dan tombol
`Kirim Pengingat (N unit)`:
- **Belum ada yang dicentang**: hanya peringatan `Belum ada unit yang ditandai. Centang dulu unit AC yang mau dikirimi pengingat.`
  Tidak mengirim apa pun dan tidak ada pintasan "semua jatuh tempo".
- **Yang dicentang sama persis dengan semua unit jatuh tempo**: langsung kirim, tanpa popup.
- **Dicentang tapi beda dari semua unit jatuh tempo**: popup dua pilihan (radio) `Unit yang dicentang (N unit)` atau
  `Semua unit yang jatuh tempo (M unit)`, ringkasan "Dikirim sebagai X pesan WA. Unit yang pengingatnya baru dikirim
  (kurang dari 24 jam) dilewati.", tombol Batal/Kirim. Bila tidak ada unit jatuh tempo, hanya pilihan "yang dicentang".
- Hasil: sukses `Pengingat untuk N unit terkirim dalam M pesan.`; ada yang dilewati ditambah keterangan
  `K unit dilewati karena pengingatnya baru dikirim dan belum lewat 24 jam: <daftar>`; tidak ada yang terkirim:
  peringatan `Tidak ada pengingat yang dikirim.`
- Jumlah pesan di ringkasan dihitung di klien dengan aturan pengelompokan yang sama (jenis + tanggal jatuh tempo); lihat
  `countMessages` di web.
Tombol "Kirim sekarang" per baris tetap ada.

### 2.3 Titik kode di Flutter (bila mau ikut)
- `features/reminders/reminder_schedule_screen.dart`: `sendReminderNowProvider` (~203) tetap untuk per unit. Tambahkan provider
  baru untuk endpoint di atas; sumber daftar unit pelanggan sudah ada di `memberUnitsScheduleProvider` (~197).
- Layar jadwal pelanggan perlu pemilihan unit (centang) dan tombol kirim banyak unit; dialog konfirmasi per unit ada di
  sekitar baris ~371-378.

Acuan perilaku web (`Nest/epos-frontend-web/src/app/(dashboard)/reminder-wa/member/[id]/member-schedule-client.tsx`):
`sendMany`, `KirimBanyakDialog`, `countMessages`. Acuan backend (`Nest/epos-backend/src/reminders/`):
`service-schedule.service.ts` (`sendNowForMember`), `reminders.controller.ts`, `dto/send-member-reminders.dto.ts`.
Tes yang menjelaskan perilakunya: `service-schedule.service.spec.ts`, `technician-jobs.submitted-at.spec.ts`.

---

## 3. Cara menguji di APK
1. Teknisi menekan Ajukan Selesai di HP; di web, buka job itu: baris "Diselesaikan teknisi" terisi waktu pengajuan.
2. Biarkan beberapa hari (atau ubah `submitted_at` di DB uji), lalu setujui di web: "Servis terakhir" unit = tanggal
   pengajuan, bukan tanggal setuju. Untuk job pemasangan, "Tanggal pasang" juga = tanggal pengajuan.
3. Admin mengembalikan job lalu teknisi mengajukan lagi: waktu pengajuan yang tampil adalah yang terbaru.
4. (Bila Flutter ikut 1.2) rincian job di HP memperlihatkan "Diselesaikan teknisi" dan "Disetujui".
5. (Bila Flutter ikut 2.3) pelanggan dengan beberapa AC jatuh tempo: kirim banyak unit menghasilkan satu WA per kelompok
   (jenis + tanggal jatuh tempo); kirim ulang dalam 24 jam: unit yang sama dilewati dan muncul di `skipped`.
6. Setelah mobile selesai, naikkan versi dan rilis APK lewat `GET /app-version` (`Nest/setup-apk-hosting.sh`) seperti rilis
   sebelumnya.
