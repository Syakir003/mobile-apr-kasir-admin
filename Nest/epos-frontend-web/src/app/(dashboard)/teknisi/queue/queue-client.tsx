'use client';

import { unitPartsText, type UnitPartProduct } from '@/components/ac-unit-parts';
import * as React from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useUrlFilters, type FilterRules } from '@/lib/use-url-filters';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  CalendarCheck,
  CalendarX,
  ChevronRight,
  ClipboardList,
  Clock,
  Droplets,
  Hammer,
  Info,
  MapPin,
  Navigation,
  Printer,
  RefreshCw,
  Search,
  SlidersHorizontal,
  UserRound,
  Wrench,
  X,
  type LucideIcon,
} from 'lucide-react';

import { apiClient } from '@/lib/api-client';
import { formatDate, formatDateTime, statusLabel } from '@/lib/format';
import { cn } from '@/lib/utils';
import { wibDateKey } from '@/lib/wib-date';
import type { Role } from '@/lib/session';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { Checkbox } from '@/components/ui/checkbox';
import { Input } from '@/components/ui/input';
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select';
import { TechnicianAssignDialog, technicianNames } from '@/components/technician-multi-picker';
import { panelClass } from '@/components/ui/panel';
import { ErrorBlock, LoadingBlock } from '@/components/query-state';

// Menu "Servis & Teknisi" dipakai admin DAN teknisi lewat rute yang sama
// (nav-config.ts), tapi datanya beda: teknisi cuma lihat job miliknya
// (GET /technician-jobs/queue, sudah difilter status aktif oleh server),
// admin lihat SEMUA job (GET /technician-jobs, findAll — endpoint tambahan
// yang gak ada di RPC asli, lihat komentar TechnicianJobsService.findAll).

interface JobMember {
  id: string;
  name: string;
  phone: string | null;
  // Alamat utama member (findAll/queue memakai `include: { member: true }`, jadi semua kolomnya ikut terkirim).
  address?: string | null;
}
interface JobUnit {
  id: string;
  brand: string | null;
  model: string | null;
  roomLocation: string | null;
  barcodeValue: string;
  indoorProduct?: UnitPartProduct | null;
  outdoorProduct?: UnitPartProduct | null;
}
interface JobTechnician {
  id: string;
  displayName: string;
  email: string;
}
export interface TechnicianJob {
  id: string;
  type: string;
  status: string;
  scheduledDate: string | null;
  notes: string | null;
  // Kapan job ini DIBUAT (bukan dijadwalkan) — ditambah biar admin bisa
  // ngurutin/mbedain job yang keliatan mirip (unit sama, teknisi sama) tapi
  // sebenernya beda urutan masuk. Field-nya udah lama ada di response
  // backend (findAll/queue gak pakai `select`, jadi semua kolom scalar ikut
  // kebawa) — sebelumnya cuma belum dipetakan & ditampilin di sini.
  createdAt: string;
  member: JobMember | null;
  unit: JobUnit | null;
  technician: JobTechnician | null;
  // Semua teknisi job (setara); technician di atas = teknisi pertama.
  technicianIds?: string[];
  technicians?: { id: string; displayName: string }[];
  // Titik lokasi kerja job ini bila berbeda dari alamat member (kosong = ikut alamat member).
  workAddress?: string | null;
  workMapsUrl?: string | null;
  // Cuma keisi dari GET /technician-jobs/queue (myQueue) — dipakai dashboard
  // teknisi buat nandain job 'assigned' yang masih kena gate "foto sebelum"
  // sebelum bisa start(). findAll() (dipakai admin) gak ngirim field ini.
  hasBeforePhoto?: boolean;
  // Teknisi sudah menekan "Kirim Temuan" (kasir/admin perlu menetapkan harga jasa).
  findingsSentAt?: string | null;
  order?: { invoiceId: string | null } | null;
  // Order tempat job ini bernaung. Servis banyak AC = beberapa job (satu per unit) di order yang sama.
  orderId?: string;
  // Harga jasa JOB INI sudah ditetapkan (pada servis banyak AC invoice order dipakai bersama).
  billingDerived?: boolean;
  // Job komplain (pengerjaan ulang atas keluhan pelanggan): menunjuk pekerjaan awal yang selesai.
  complaintOfJobId?: string | null;
  // Catatan admin saat mengembalikan job; dikosongkan lagi saat teknisi mengajukan ulang.
  reviewNote?: string | null;
}

// Satu baris = satu order (beberapa job, satu per unit). Generik supaya Performa Teknisi memakai aturan pengelompokan
// dan status yang SAMA dengan antrean ini, dengan tipe job-nya sendiri.
export interface OrderRow<J> {
  key: string;
  jobs: J[];
}
export type QueueRow = OrderRow<TechnicianJob>;

// Servis banyak AC (satu order, satu job per unit) tampil sebagai SATU baris; halaman jobnya memuat section tiap
// unit. Pemasangan dari POS tetap per job (alurnya tidak diubah).
export function groupByOrder<J extends { id: string; type: string; orderId?: string }>(jobs: J[]): OrderRow<J>[] {
  const rows: OrderRow<J>[] = [];
  const byOrder = new Map<string, OrderRow<J>>();
  for (const j of jobs) {
    if (j.orderId && j.type !== 'pemasangan') {
      const existing = byOrder.get(j.orderId);
      if (existing) {
        existing.jobs.push(j);
        continue;
      }
      const row: OrderRow<J> = { key: j.orderId, jobs: [j] };
      byOrder.set(j.orderId, row);
      rows.push(row);
      continue;
    }
    rows.push({ key: j.id, jobs: [j] });
  }
  return rows;
}

// Unit AC tiap baris (satu baris servis banyak AC = beberapa unit); dipakai cetak QR massal. Job tanpa unit tidak ada QR-nya.
const rowUnitIds = (row: QueueRow) => [...new Set(row.jobs.flatMap((j) => (j.unit ? [j.unit.id] : [])))];
// Sama dengan batas cetak label di backend (GET /unit-labels/data).
const MAX_PRINT_UNITS = 100;

const STATUS_ORDER = ['menunggu_penugasan', 'assigned', 'sedang_dikerjakan', 'menunggu_review', 'selesai', 'dibatalkan'];
// Status satu baris antrean. Servis banyak AC: tahap paling awal di antara unitnya, KECUALI bila sudah ada unit yang
// sedang dikerjakan. Teknisi tidak memindai semua unit dulu baru bekerja (Mulai Job per unit, unit lain menyusul), jadi
// satu unit saja yang sudah jalan membuat seluruh baris "Sedang dikerjakan", bukan menunggu semua unit discan.
export function rowStatusOf(row: { jobs: { status: string }[] }): string {
  const statuses = row.jobs.map((j) => j.status);
  const earliest = [...statuses].sort((a, b) => STATUS_ORDER.indexOf(a) - STATUS_ORDER.indexOf(b))[0];
  const working = 'sedang_dikerjakan';
  return statuses.includes(working) && STATUS_ORDER.indexOf(earliest) < STATUS_ORDER.indexOf(working)
    ? working
    : earliest;
}
const ASSIGNABLE_STATUSES = ['menunggu_penugasan', 'assigned'];
// Job tanpa unit = slot "unit belum diketahui" (Terima Servis dengan jumlah unit yang discan teknisi): unitnya baru terisi
// saat teknisi memindai barcode di lokasi.
export const SLOT_TEXT = 'Unit menunggu discan';
// Job dibatalkan tanpa unit: slot yang tidak dipakai, atau unit "QR dulu" yang belum terisi dan ikut terhapus saat dibatalkan.
export const unitName = (j: TechnicianJob) =>
  j.unit
    ? [j.unit.brand, j.unit.model].filter(Boolean).join(' ') || 'Unit AC'
    : j.status === 'dibatalkan'
      ? 'Unit dihapus (belum terdata)'
      : SLOT_TEXT;
// Unit tanpa tipe (merk/model kosong, mis. unit "QR dulu"): baris info AC memberi tahu, bukan dikosongkan.
export const NO_TYPE_TEXT = '(Unit AC belum ada Tipe)';
const hasBrandModel = (j: TechnicianJob) => !!j.unit && [j.unit.brand, j.unit.model].some(Boolean);
// Keterangan tipe satu unit untuk daftar unit servis banyak AC: merk + model, atau Indoor/Outdoor, atau tulisan belum ada tipe.
export const unitTypeText = (j: TechnicianJob) =>
  j.unit
    ? [j.unit.brand, j.unit.model].filter(Boolean).join(' ') || unitPartsText(j.unit) || NO_TYPE_TEXT
    : unitName(j);
interface UserRow {
  id: string;
  email: string;
  displayName: string;
  role: Role;
  active: boolean;
  // "/uploads/avatars/..." (GET /users); kosong = inisial nama.
  avatarPath?: string | null;
}

// Vokabuler status (lihat komentar di schema.prisma model TechnicianJob) —
// selain dua ini, sisanya ('selesai', 'dibatalkan') dianggap "Selesai".
export const ACTIVE_JOB_STATUSES = [
  'menunggu_penugasan',
  'assigned',
  'sedang_dikerjakan',
  'menunggu_review',
];

export function statusBadgeVariant(status: string): 'secondary' | 'progress' | 'warning' | 'success' {
  if (status === 'selesai') return 'success';
  if (status === 'sedang_dikerjakan') return 'progress'; // kuning
  if (status === 'menunggu_review') return 'warning';
  return 'secondary';
}

// ---- Tampilan kartu job: jenis pekerjaan, lokasi, pencarian, dan filter hari ----

// Lencana jenis pekerjaan (warna dari token tema, bukan warna baru).
const TYPE_META: Record<string, { label: string; icon: LucideIcon; className: string }> = {
  perbaikan: { label: 'Perbaikan', icon: Wrench, className: 'border-primary/25 bg-primary/10 text-primary' },
  cuci: { label: 'Cuci AC', icon: Droplets, className: 'border-primary/25 bg-primary/10 text-primary' },
  maintenance: { label: 'Maintenance', icon: SlidersHorizontal, className: 'border bg-muted text-foreground' },
  pemasangan: { label: 'Pemasangan', icon: Hammer, className: 'border bg-secondary text-secondary-foreground' },
  bongkar: { label: 'Bongkar AC', icon: Hammer, className: 'border bg-secondary text-secondary-foreground' },
  pasang: { label: 'Pasang AC', icon: Hammer, className: 'border bg-secondary text-secondary-foreground' },
  bongkar_pasang: { label: 'Bongkar Pasang AC', icon: Hammer, className: 'border bg-secondary text-secondary-foreground' },
};
export const typeMeta = (type: string) =>
  TYPE_META[type] ?? { label: type, icon: Wrench, className: 'border bg-muted text-foreground' };

// Lokasi kerja job: titik lokasi kerja bila diisi, kalau tidak alamat utama member.
export const jobLocation = (j: TechnicianJob) => j.workAddress?.trim() || j.member?.address?.trim() || '';
// Tempat memperbaiki alamat sebuah job: titik lokasi kerja job itu diubah lewat "Ubah detail order" di halaman job; bila
// job memakai alamat utama pelanggan, lewat "Ubah Data Member".
const addressFixHref = (j: TechnicianJob) =>
  j.workAddress?.trim() || j.workMapsUrl?.trim() ? `/teknisi/jobs/${j.id}` : j.member ? `/members/${j.member.id}` : undefined;
export const rowLocations = (row: QueueRow) => [...new Set(row.jobs.map(jobLocation).filter(Boolean))];

// ---- Filter status dan teknisi (admin & kasir) ----

// 'aktif' = belum selesai dan BELUM diajukan (penugasan, sedang dikerjakan); 'review' = hanya yang menunggu review
// admin; 'selesai' = sisanya (selesai/dibatalkan). Tiga tab ini tidak saling tumpang tindih.
export type StatusTab = 'aktif' | 'review' | 'selesai';
export const STATUS_TAB_LABEL: Record<StatusTab, string> = {
  aktif: 'Aktif',
  review: 'Menunggu Review',
  selesai: 'Selesai',
};
export function matchesStatusTab(j: TechnicianJob, tab: StatusTab): boolean {
  if (tab === 'review') return j.status === 'menunggu_review';
  const active = ACTIVE_JOB_STATUSES.includes(j.status);
  return tab === 'aktif' ? active && j.status !== 'menunggu_review' : !active;
}

// ---- Tab Job Saya (teknisi): Aktif (ditugaskan + sedang dikerjakan) | Menunggu Review ----

export type TeknisiTab = 'aktif' | 'review';
export const TEKNISI_TAB_LABEL: Record<TeknisiTab, string> = {
  aktif: 'Aktif',
  review: 'Menunggu Review',
};
const TEKNISI_TAB_EMPTY: Record<TeknisiTab, string> = {
  aktif: 'Belum ada job aktif.',
  review: 'Tidak ada job yang menunggu review.',
};
/** Tab tempat sebuah baris tampil (dari status barisnya, lihat rowStatusOf); null = bukan job aktif. */
export function teknisiTabOf(row: { jobs: { status: string }[] }): TeknisiTab | null {
  switch (rowStatusOf(row)) {
    case 'menunggu_penugasan':
    case 'assigned':
    case 'sedang_dikerjakan':
      return 'aktif';
    case 'menunggu_review':
      return 'review';
    default:
      return null;
  }
}

/** Nilai filter untuk job yang belum punya teknisi. 'all' = semua teknisi. Selain itu = id teknisi. */
export const NO_TECHNICIAN = '__none__';
/** Semua teknisi sebuah job (satu job bisa dipegang beberapa teknisi setara). */
export function jobTechnicians(j: TechnicianJob): { id: string; displayName: string }[] {
  if (j.technicians?.length) return j.technicians;
  return j.technician ? [{ id: j.technician.id, displayName: j.technician.displayName }] : [];
}
export function jobMatchesTechnician(j: TechnicianJob, filter: string): boolean {
  if (filter === 'all') return true;
  const ts = jobTechnicians(j);
  return filter === NO_TECHNICIAN ? ts.length === 0 : ts.some((t) => t.id === filter);
}
/**
 * Pilihan teknisi: semua teknisi yang pernah muncul di daftar job (stabil walau tab/hari berganti), beserta jumlah BARIS
 * (order) pada `rows`, dan jumlah baris yang belum ditugaskan. Diambil dari data job, jadi tersedia juga untuk kasir
 * (GET /users hanya untuk admin).
 */
export function technicianOptions(allJobs: TechnicianJob[], rows: QueueRow[]) {
  const names = new Map<string, string>();
  for (const j of allJobs) for (const t of jobTechnicians(j)) names.set(t.id, t.displayName);
  const counts = new Map<string, number>();
  let none = 0;
  for (const r of rows) {
    const ids = new Set(r.jobs.flatMap((j) => jobTechnicians(j).map((t) => t.id)));
    if (ids.size === 0) none += 1;
    for (const id of ids) counts.set(id, (counts.get(id) ?? 0) + 1);
  }
  const options = [...names.entries()]
    .map(([id, name]) => ({ id, name, count: counts.get(id) ?? 0 }))
    .sort((a, b) => a.name.localeCompare(b.name, 'id'));
  return { options, none };
}

// Teks yang dicari di kotak pencarian (nama pelanggan, unit, lokasi, catatan, nomor HP, jenis, dan teknisi bagi admin).
export function rowSearchText(row: QueueRow, includeTechnician: boolean): string {
  return row.jobs
    .flatMap((j) => [
      j.member?.name,
      j.member?.phone,
      unitName(j),
      j.unit?.roomLocation,
      j.unit?.barcodeValue,
      jobLocation(j),
      j.notes,
      typeMeta(j.type).label,
      includeTechnician ? technicianNames(j) : undefined,
    ])
    .filter(Boolean)
    .join(' ')
    .toLowerCase();
}

// Kunci tanggal 'YYYY-MM-DD' (WIB, lihat lib/wib-date); aritmetikanya kalender murni lewat UTC.
const keyToUtc = (key: string) => {
  const [y, m, d] = key.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d));
};
function addDaysKey(key: string, days: number): string {
  const d = keyToUtc(key);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}
// Pekan berjalan Senin-Minggu yang memuat tanggal itu.
function weekRange(key: string): [string, string] {
  const start = addDaysKey(key, -((keyToUtc(key).getUTCDay() + 6) % 7));
  return [start, addDaysKey(start, 6)];
}
const shortDay = (key: string) =>
  new Intl.DateTimeFormat('id-ID', { timeZone: 'UTC', day: '2-digit', month: 'short' }).format(keyToUtc(key));

/** Jadwal ringkas di baris Job Saya: "Hari ini", "Besok", "Kemarin", atau tanggal (tahun hanya bila beda tahun). */
function scheduleText(date: string | null | undefined, todayKey: string): string {
  if (!date) return 'Tanpa jadwal';
  const key = wibDateKey(date);
  if (key === todayKey) return 'Hari ini';
  if (key === addDaysKey(todayKey, 1)) return 'Besok';
  if (key === addDaysKey(todayKey, -1)) return 'Kemarin';
  return key.slice(0, 4) === todayKey.slice(0, 4) ? shortDay(key) : formatDate(date);
}

// Kolom baris Job Saya (>= sm): pelanggan | unit · pekerjaan | lokasi | jadwal | tanda | panah. Di layar sempit baris
// bertumpuk seperti app mobile.
const TEKNISI_GRID =
  'sm:grid sm:grid-cols-[minmax(0,1fr)_minmax(0,1.1fr)_minmax(0,1.4fr)_6.5rem_minmax(0,7rem)_1rem] sm:items-center sm:gap-4';
const TAG_CLASS = 'rounded-md px-1.5 py-0.5 text-[11px] font-semibold leading-4';

function TeknisiJobRowsHeader() {
  return (
    <div className={cn('hidden border-b bg-muted/40 px-5 py-2 text-xs font-medium text-muted-foreground', TEKNISI_GRID)}>
      <span>Pelanggan</span>
      <span>Unit · Pekerjaan</span>
      <span>Lokasi</span>
      <span>Jadwal</span>
      <span aria-hidden />
      <span aria-hidden />
    </div>
  );
}

/** Baris ringkas Job Saya (teknisi, tab Aktif = ditugaskan + sedang dikerjakan): satu baris = satu order (servis banyak AC = satu baris untuk seluruh unit). */
function TeknisiJobRow({
  row,
  todayKey,
  distance,
  distanceLoading,
}: {
  row: QueueRow;
  todayKey: string;
  /** Jarak ke toko (hanya saat urutan "Terdekat dari Toko"). */
  distance?: RowDistance;
  distanceLoading: boolean;
}) {
  const job = row.jobs[0];
  const many = row.jobs.length > 1;
  const customer = job.member?.name || 'Order servis';
  const unit = many ? `${row.jobs.length} unit AC` : unitName(job);
  const locations = rowLocations(row);
  const location = locations.length
    ? `${locations[0]}${locations.length > 1 ? ` (+${locations.length - 1} lokasi lain)` : ''}`
    : '';
  const scheduled = row.jobs.find((j) => j.scheduledDate)?.scheduledDate ?? null;
  const today = !!scheduled && wibDateKey(scheduled) === todayKey;
  // Dikembalikan admin: catatan review masih ada dan job belum diajukan ulang (pengajuan ulang mengosongkannya).
  const sentBack = row.jobs.some((j) => !!j.reviewNote?.trim() && j.status !== 'menunggu_review');
  const complaint = row.jobs.some((j) => j.complaintOfJobId);
  const working = rowStatusOf(row) === 'sedang_dikerjakan';
  return (
    <li>
      <Link
        href={`/teknisi/jobs/${job.id}`}
        className={cn(
          'flex items-start gap-3 px-4 py-2.5 transition-colors hover:bg-muted/50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring sm:px-5',
          TEKNISI_GRID,
        )}
      >
        <div className="min-w-0 flex-1 space-y-0.5 sm:contents">
          <p className="truncate text-sm font-semibold">{customer}</p>
          <p className="truncate text-xs text-muted-foreground sm:text-sm">
            {unit} · {typeMeta(job.type).label}
          </p>
          <p
            className={cn(
              'flex min-w-0 items-center gap-1 text-xs text-muted-foreground sm:text-sm',
              !location && 'hidden sm:flex',
            )}
          >
            {location && (
              <>
                <MapPin className="size-3.5 shrink-0 text-primary" aria-hidden="true" />
                <span className="truncate">{location}</span>
              </>
            )}
          </p>
        </div>
        <div className="flex shrink-0 flex-col items-end gap-1 sm:contents">
          <span className={cn('text-xs font-semibold sm:text-sm', today ? 'text-primary' : 'text-foreground')}>
            {scheduleText(scheduled, todayKey)}
          </span>
          <span className="flex flex-wrap items-center justify-end gap-1 sm:justify-start">
            {working && (
              <span
                className={cn(
                  TAG_CLASS,
                  'bg-status-warning/15 text-status-warning-foreground dark:text-status-warning',
                )}
              >
                Dikerjakan
              </span>
            )}
            {sentBack && <span className={cn(TAG_CLASS, 'bg-destructive/10 text-destructive')}>Dikembalikan</span>}
            {complaint && (
              <span
                className={cn(
                  TAG_CLASS,
                  'bg-status-warning/15 text-status-warning-foreground dark:text-status-warning',
                )}
              >
                Komplain
              </span>
            )}
            {distance && <DistanceBadge d={distance} loading={distanceLoading} />}
          </span>
        </div>
        <ChevronRight className="mt-0.5 size-4 shrink-0 text-muted-foreground sm:mt-0" aria-hidden="true" />
      </Link>
    </li>
  );
}

// 'all' | 'today' | 'tomorrow' | 'week' | tanggal tertentu (YYYY-MM-DD) dari pemilih tanggal. Yang disaring: jadwal job.
type DayFilter = string;
function matchesDay(job: TechnicianJob, filter: DayFilter, todayKey: string): boolean {
  if (filter === 'all') return true;
  if (!job.scheduledDate) return false;
  const key = wibDateKey(job.scheduledDate);
  if (filter === 'today') return key === todayKey;
  if (filter === 'tomorrow') return key === addDaysKey(todayKey, 1);
  if (filter === 'week') {
    const [start, end] = weekRange(todayKey);
    return key >= start && key <= end;
  }
  return key === filter;
}

// ---- Urutan "Terdekat dari toko" ----
// Jarak dihitung server (POST /technician-jobs/distances): garis lurus dari toko ke lokasi kerja job. Alamat yang
// koordinatnya belum/tidak bisa didapat ('unknown' / 'pending') ditaruh paling bawah.
type SortMode = 'default' | 'nearest';
// Sebab jarak tidak diketahui: tanpa alamat / alamat tanpa kabupaten-kota (tidak dicari) / tidak ditemukan di peta /
// layanan peta menolak (bisa dicoba lagi).
type DistanceReason = 'no_address' | 'incomplete' | 'not_found' | 'service_error';
// Ketelitian jarak: titik pasti (link Maps) > jalan > desa > kecamatan > perkiraan (nama kompleks/daerah) > wilayah
// (pusat kota/kabupaten: cadangan terakhir bila tidak ada bagian alamat yang ketemu di peta).
type DistancePrecision = 'titik' | 'jalan' | 'desa' | 'kecamatan' | 'perkiraan' | 'wilayah';
const PRECISION_LABEL: Record<DistancePrecision, string> = {
  titik: 'titik pasti',
  jalan: 'sampai jalan',
  desa: 'level desa',
  kecamatan: 'level kecamatan',
  perkiraan: 'perkiraan daerah',
  wilayah: 'pusat kota/kabupaten',
};
interface JobDistance {
  jobId: string;
  km: number | null;
  state: 'ok' | 'unknown' | 'pending';
  reason?: DistanceReason;
  precision?: DistancePrecision;
}
interface DistancesResponse {
  shop: { lat: number; lng: number; label: string };
  items: JobDistance[];
  pending: number;
}
const MAX_DISTANCE_JOBS = 300; // batas backend per permintaan
// Server menjawab tiap ~4 detik dengan apa yang sudah selesai; 'pending' dilanjutkan tiap 2 detik sampai batas ini,
// lalu berhenti dan menawarkan "Coba lagi" (mis. layanan peta sedang membatasi permintaan).
const DISTANCE_POLL_MS = 2000;
const MAX_DISTANCE_POLLS = 45;

type RowDistance =
  | { state: 'ok'; km: number; precision?: DistancePrecision }
  | { state: 'pending' }
  | { state: 'unknown'; reason: DistanceReason };
function rowDistance(row: QueueRow, byJob: Map<string, JobDistance>): RowDistance {
  let best: number | null = null;
  let bestPrecision: DistancePrecision | undefined;
  let pending = false;
  let reason: DistanceReason = 'no_address';
  for (const j of row.jobs) {
    const d = byJob.get(j.id);
    if (d?.state === 'ok' && d.km !== null) {
      if (best === null || d.km < best) {
        best = d.km;
        bestPrecision = d.precision;
      }
    }
    else if (d?.state === 'pending') pending = true;
    else if (d?.state === 'unknown' && d.reason) reason = d.reason;
  }
  if (best !== null) return { state: 'ok', km: best, precision: bestPrecision };
  return pending ? { state: 'pending' } : { state: 'unknown', reason };
}
const REASON_LABEL: Record<DistanceReason, string> = {
  no_address: 'Tanpa alamat',
  incomplete: 'Alamat kurang lengkap (tulis kabupaten/kota)',
  not_found: 'Alamat tidak ditemukan',
  service_error: 'Gagal dicari (layanan peta menolak)',
};
const kmText = (km: number) => `${km.toLocaleString('id-ID', { maximumFractionDigits: 1 })} km`;

function DistanceBadge({
  d,
  loading,
  fixHref,
}: {
  d: RowDistance;
  loading: boolean;
  /** Halaman untuk memperbaiki alamat (hanya admin/kasir); tampil untuk alamat yang perlu diperbaiki. */
  fixHref?: string;
}) {
  const base = 'inline-flex items-center gap-1 rounded-md border px-2 py-0.5 text-xs font-semibold';
  if (d.state === 'ok') {
    const wilayah = d.precision === 'wilayah';
    return (
      <span
        title={
          wilayah
            ? 'Alamat tidak ditemukan di peta: jarak ini ke pusat kota/kabupatennya, bukan ke lokasi sebenarnya.'
            : undefined
        }
        className={cn(
          base,
          wilayah
            ? 'border-status-warning/40 bg-status-warning/15 text-status-warning-foreground dark:text-status-warning'
            : 'border-primary/25 bg-primary/10 text-primary',
        )}
      >
        <Navigation className="size-3" />± {kmText(d.km)} dari toko
        {d.precision && d.precision !== 'titik' && (
          <span className="font-normal opacity-80">· {PRECISION_LABEL[d.precision]}</span>
        )}
      </span>
    );
  }
  const done = d.state === 'unknown' && !loading;
  return (
    <>
      <span className={cn(base, 'bg-muted text-muted-foreground')}>
        <Navigation className="size-3" />
        {d.state === 'pending' || loading
          ? 'Menghitung jarak...'
          : `Jarak tidak diketahui: ${REASON_LABEL[d.state === 'unknown' ? d.reason : 'not_found'].toLowerCase()}`}
      </span>
      {done && fixHref && (d.reason === 'incomplete' || d.reason === 'not_found') && (
        <Link href={fixHref} className="text-xs font-semibold text-primary underline underline-offset-2">
          Perbaiki alamat
        </Link>
      )}
    </>
  );
}

// Kunci URL tab dan filter (nilai bawaan tidak ditulis ke alamat). Spec: docs/superpowers/specs/2026-12-02-kembali-mengingat-filter-design.md
// `tab` = tab status admin/kasir; `tugas` = tab status Job Saya (teknisi).
const QUEUE_FILTER_DEFAULTS = { tab: 'aktif', tugas: 'aktif', teknisi: 'all', q: '', hari: 'all', urut: 'default' };
const QUEUE_FILTER_RULES: FilterRules<typeof QUEUE_FILTER_DEFAULTS> = {
  tab: ['aktif', 'review', 'selesai'],
  tugas: ['aktif', 'review'],
  urut: ['default', 'nearest'],
  hari: (v) => ['all', 'today', 'tomorrow', 'week'].includes(v) || /^\d{4}-\d{2}-\d{2}$/.test(v),
};

export function TeknisiQueueClient({ role }: { role: Role }) {
  const isTeknisi = role === 'teknisi';
  const isAdmin = role === 'admin';
  const router = useRouter();
  // Tab, filter, pencarian, dan urutan hidup di URL: tombol Kembali dari halaman job mengembalikan tampilan persis
  // seperti saat ditinggalkan. Mode pilih Cetak QR di bawah sengaja tetap state biasa (sementara).
  const [filters, setFilters] = useUrlFilters(QUEUE_FILTER_DEFAULTS, QUEUE_FILTER_RULES);
  const statusTab = filters.tab as StatusTab;
  const setStatusTab = (tab: StatusTab) => setFilters({ tab });
  const teknisiTab = filters.tugas as TeknisiTab;
  const setTeknisiTab = (tugas: TeknisiTab) => setFilters({ tugas });
  // Filter teknisi: 'all' | NO_TECHNICIAN | id teknisi. Hanya untuk admin & kasir (teknisi hanya melihat jobnya sendiri).
  const technicianFilter = filters.teknisi;
  const setTechnicianFilter = (value: string) => setFilters({ teknisi: value });
  // Pencarian + filter hari (jadwal). Tanggal "hari ini" dikunci saat halaman dibuka (WIB).
  const query = filters.q;
  const setQuery = (value: string) => setFilters({ q: value });
  const dayFilter: DayFilter = filters.hari;
  const setDayFilter = (value: DayFilter) => setFilters({ hari: value });
  const [todayKey] = React.useState(() => wibDateKey(new Date()));
  const sortMode = filters.urut as SortMode;
  const setSortMode = (value: SortMode) => setFilters({ urut: value });
  // Jumlah pembaruan data jarak saat pencarian ulang dimulai; batas MAX_DISTANCE_POLLS dihitung dari titik ini.
  const [pollBase, setPollBase] = React.useState(0);
  // Cetak QR massal: tombol "Cetak QR" di samping tombol muat ulang mengaktifkan mode pilih (kotak centang muncul di
  // tiap baris). `picked` = kunci baris yang dicentang; hanya baris yang sedang tampil yang dihitung.
  const [selecting, setSelecting] = React.useState(false);
  const [picked, setPicked] = React.useState<Set<string>>(new Set());

  // Teknisi memakai /mine (semua job miliknya, status apa pun) supaya tab Menunggu Review terisi; /queue hanya memuat
  // job ditugaskan dan sedang dikerjakan. Job selesai/dibatalkan dibuang di bawah (ada di halaman Riwayat).
  const jobsQuery = useQuery({
    queryKey: isTeknisi ? ['technician-jobs', 'mine'] : ['technician-jobs', 'all'],
    queryFn: () =>
      apiClient.get<TechnicianJob[]>(isTeknisi ? '/technician-jobs/mine' : '/technician-jobs'),
  });

  // Daftar teknisi buat dropdown assign — GET /users admin-only di backend,
  // jadi query ini SENGAJA cuma jalan (`enabled`) kalau role-nya admin.
  const techniciansQuery = useQuery({
    queryKey: ['users'],
    queryFn: () => apiClient.get<UserRow[]>('/users'),
    enabled: isAdmin,
  });
  const technicians = (techniciansQuery.data ?? []).filter(
    (u) => u.role === 'teknisi' && u.active,
  );

  const jobs = jobsQuery.data ?? [];
  // Admin/kasir: tab Aktif / Menunggu Review / Selesai. Teknisi: semua job aktif miliknya, urut jadwal terdekat dulu
  // (sama dengan urutan /queue sebelumnya; tanpa jadwal di bawah), lalu dibagi per tab di bawah.
  const filtered = !isTeknisi
    ? jobs.filter((j) => matchesStatusTab(j, statusTab))
    : jobs
        .filter((j) => ACTIVE_JOB_STATUSES.includes(j.status))
        .sort((a, b) =>
          a.scheduledDate && b.scheduledDate
            ? a.scheduledDate.localeCompare(b.scheduledDate)
            : Number(!a.scheduledDate) - Number(!b.scheduledDate),
        );
  const searchTerm = query.trim().toLowerCase();
  const filtersActive = searchTerm !== '' || dayFilter !== 'all' || technicianFilter !== 'all';
  // Penyaringan per BARIS (servis banyak AC tetap utuh): cocok bila salah satu unitnya cocok.
  const scopedRows = groupByOrder(filtered).filter(
    (row) =>
      (!searchTerm || rowSearchText(row, isAdmin).includes(searchTerm)) &&
      row.jobs.some((j) => matchesDay(j, dayFilter, todayKey)),
  );
  // Jumlah job per teknisi dihitung pada tab status + hari + pencarian yang sedang aktif (sebelum filter teknisi),
  // jadi tiap pilihan menunjukkan berapa job yang akan tampil bila dipilih.
  const techChoices = technicianOptions(jobs, scopedRows);
  // Teknisi: jumlah baris tiap tab pada pencarian + hari yang aktif.
  const teknisiCounts: Record<TeknisiTab, number> = { aktif: 0, review: 0 };
  if (isTeknisi) {
    for (const row of scopedRows) {
      const t = teknisiTabOf(row);
      if (t) teknisiCounts[t] += 1;
    }
  }
  const baseRows = isTeknisi
    ? scopedRows.filter((row) => teknisiTabOf(row) === teknisiTab)
    : technicianFilter === 'all'
      ? scopedRows
      : scopedRows.filter((row) => row.jobs.some((j) => jobMatchesTechnician(j, technicianFilter)));

  // Jarak dihitung untuk job pada daftar Aktif/Selesai yang sedang dibuka (bukan hanya yang lolos pencarian), jadi
  // mengetik di kolom cari tidak memicu perhitungan ulang. Kunci query memuat id-nya.
  const distanceJobIds = filtered.slice(0, MAX_DISTANCE_JOBS).map((j) => j.id);
  const queryClient = useQueryClient();
  const distancesKey = ['technician-jobs', 'distances', distanceJobIds.join(',')];
  const distancesQuery = useQuery({
    queryKey: distancesKey,
    queryFn: () => apiClient.post<DistancesResponse>('/technician-jobs/distances', { jobIds: distanceJobIds }),
    enabled: sortMode === 'nearest' && distanceJobIds.length > 0,
    staleTime: 5 * 60_000,
    refetchInterval: (q) =>
      q.state.data?.items.some((i) => i.state === 'pending') &&
      q.state.dataUpdateCount - pollBase < MAX_DISTANCE_POLLS
        ? DISTANCE_POLL_MS
        : false,
  });
  const distanceItems = distancesQuery.data?.items ?? [];
  const hasPending = distanceItems.some((i) => i.state === 'pending');
  const updateCount = queryClient.getQueryState(distancesKey)?.dataUpdateCount ?? 0;
  const pollsExhausted = hasPending && updateCount - pollBase >= MAX_DISTANCE_POLLS;
  const distanceDone = distanceItems.filter((i) => i.state !== 'pending').length;
  function retryDistances() {
    setPollBase(updateCount);
    void distancesQuery.refetch();
  }
  const distanceByJob = new Map((distancesQuery.data?.items ?? []).map((d) => [d.jobId, d]));
  const nearest = sortMode === 'nearest';
  const rowDistances = new Map(baseRows.map((r) => [r.key, rowDistance(r, distanceByJob)]));
  const rows = nearest
    ? [...baseRows].sort((a, b) => {
        const da = rowDistances.get(a.key)!;
        const db = rowDistances.get(b.key)!;
        if (da.state === 'ok' && db.state === 'ok') return da.km - db.km;
        return Number(db.state === 'ok') - Number(da.state === 'ok'); // yang jaraknya tahu lebih dulu; sisanya urutan asal
      })
    : baseRows;
  // "Menghitung" hanya selama benar-benar ada yang belum selesai (bukan tiap kali permintaan latar berjalan).
  const distancesLoading = nearest && (distancesQuery.isLoading || (hasPending && !pollsExhausted));
  const unknownCount = nearest ? rows.filter((r) => rowDistances.get(r.key)!.state !== 'ok').length : 0;
  // Baris yang jaraknya hanya sampai pusat kota/kabupaten (alamatnya tidak ketemu di peta).
  const wilayahCount = nearest
    ? rows.filter((r) => {
        const d = rowDistances.get(r.key)!;
        return d.state === 'ok' && d.precision === 'wilayah';
      }).length
    : 0;
  const wilayahNote =
    wilayahCount > 0
      ? ` ${wilayahCount} job hanya diketahui sampai kota/kabupaten (jarak ke pusat wilayahnya, bukan lokasi sebenarnya).`
      : '';
  // Rincian sebab untuk pesan di atas daftar: "3 tanpa alamat, 20 alamat tidak ditemukan, ...".
  const reasonCounts = { no_address: 0, incomplete: 0, not_found: 0, service_error: 0 };
  if (nearest) {
    for (const r of rows) {
      const d = rowDistances.get(r.key)!;
      if (d.state === 'unknown') reasonCounts[d.reason] += 1;
    }
  }
  const reasonSummary = (
    [
      ['no_address', 'tanpa alamat'],
      ['incomplete', 'alamat kurang lengkap (belum ada kabupaten/kota)'],
      ['not_found', 'alamat tidak ditemukan di peta'],
      ['service_error', 'gagal dicari karena layanan peta menolak'],
    ] as const
  )
    .filter(([k]) => reasonCounts[k] > 0)
    .map(([k, label]) => `${reasonCounts[k]} ${label}`)
    .join(', ');
  function resetFilters() {
    setQuery('');
    setDayFilter('all');
    setTechnicianFilter('all');
  }

  const dayPills: { key: DayFilter; label: string }[] = [
    { key: 'all', label: 'Semua Hari' },
    { key: 'today', label: `Hari Ini (${shortDay(todayKey)})` },
    { key: 'tomorrow', label: `Besok (${shortDay(addDaysKey(todayKey, 1))})` },
    { key: 'week', label: 'Minggu Ini' },
  ];
  const pickedDate = dayPills.some((p) => p.key === dayFilter) ? '' : dayFilter;

  const printable = rows.filter((r) => rowUnitIds(r).length > 0);
  const selectedRows = printable.filter((r) => picked.has(r.key));
  const selectedUnitIds = [...new Set(selectedRows.flatMap(rowUnitIds))];
  const allPicked = printable.length > 0 && selectedRows.length === printable.length;
  const tooMany = selectedUnitIds.length > MAX_PRINT_UNITS;
  function togglePicked(key: string) {
    setPicked((s) => {
      const n = new Set(s);
      if (n.has(key)) n.delete(key);
      else n.add(key);
      return n;
    });
  }
  function stopSelecting() {
    setSelecting(false);
    setPicked(new Set());
  }
  function printSelected() {
    router.push(`/teknisi/queue/print-labels?units=${encodeURIComponent(selectedUnitIds.join(','))}`);
  }
  // Cetak daftar pekerjaan: membawa filter yang sedang aktif (hari -> rentang tanggal, Aktif/Selesai, kata kunci) ke
  // halaman cetak, yang punya filter tanggalnya sendiri untuk diubah di sana.
  function printList() {
    let from = '';
    let to = '';
    if (dayFilter === 'today') from = to = todayKey;
    else if (dayFilter === 'tomorrow') from = to = addDaysKey(todayKey, 1);
    else if (dayFilter === 'week') [from, to] = weekRange(todayKey);
    else if (dayFilter !== 'all') from = to = dayFilter;
    const params = new URLSearchParams({ status: statusTab });
    if (technicianFilter !== 'all') params.set('teknisi', technicianFilter);
    if (from) params.set('from', from);
    if (to) params.set('to', to);
    if (query.trim()) params.set('q', query.trim());
    router.push(`/teknisi/queue/print-list?${params.toString()}`);
  }

  return (
    <div className="grid gap-6">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h1 className="text-2xl font-semibold tracking-tight">
            {isTeknisi ? 'Job Saya' : 'Job Teknisi'}
          </h1>
          <p className="mt-1 text-sm text-muted-foreground">
            {isTeknisi
              ? 'Job servis yang ditugaskan ke Anda.'
              : 'Semua job servis & pemasangan - kelola penugasan teknisi di sini.'}
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          {!isTeknisi && selecting && (
            <Button variant="ghost" onClick={stopSelecting}>
              Batal
            </Button>
          )}
          {!isTeknisi && !selecting && (
            <Button variant="outline" onClick={printList}>
              <ClipboardList className="size-4" />
              Cetak Daftar
            </Button>
          )}
          {!isTeknisi &&
            (selecting ? (
              <Button disabled={selectedUnitIds.length === 0 || tooMany} onClick={printSelected}>
                <Printer className="size-4" />
                Cetak QR ({selectedUnitIds.length})
              </Button>
            ) : (
              <Button variant="outline" disabled={printable.length === 0} onClick={() => setSelecting(true)}>
                <Printer className="size-4" />
                Cetak QR
              </Button>
            ))}
          <Button variant="outline" size="icon" aria-label="Muat ulang daftar job" onClick={() => jobsQuery.refetch()}>
            <RefreshCw className="size-4" />
          </Button>
        </div>
      </div>

      {/* Daftar job: satu panel (pita kontrol berlatar muted, baris dipisah garis tipis), warna dan gaya sama dengan
          tabel sebelumnya. Satu baris = satu job (servis banyak AC = satu baris untuk seluruh unit). */}
      <div className={panelClass}>
        <div className="grid gap-3 border-b bg-card px-4 py-4 sm:px-5">
          {/* Baris 1: judul + tab status (jumlah tampil di tab terpilih) dan pencarian, dipisah garis dari filter. */}
          <div className="flex flex-col gap-3 border-b pb-3 lg:flex-row lg:items-center lg:justify-between">
            <div className="flex flex-wrap items-center gap-x-2 gap-y-2">
              {!isTeknisi && <h2 className="mr-1 text-sm font-semibold tracking-tight">Daftar Job</h2>}
              {isTeknisi && (
                <div
                  role="tablist"
                  aria-label="Status job"
                  className="grid w-full grid-cols-2 gap-1 rounded-lg bg-muted p-1 sm:inline-flex sm:w-auto"
                >
                  {(Object.keys(TEKNISI_TAB_LABEL) as TeknisiTab[]).map((tab) => {
                    const selected = teknisiTab === tab;
                    return (
                      <button
                        key={tab}
                        type="button"
                        role="tab"
                        aria-selected={selected}
                        onClick={() => setTeknisiTab(tab)}
                        className={cn(
                          'inline-flex h-8 min-w-0 items-center justify-center gap-1.5 rounded-md px-2 text-xs font-semibold transition-colors sm:px-3 sm:text-sm',
                          selected
                            ? 'bg-card text-primary shadow-sm'
                            : 'text-muted-foreground hover:bg-card/60 hover:text-foreground',
                        )}
                      >
                        <span className="truncate">{TEKNISI_TAB_LABEL[tab]}</span>
                        {!jobsQuery.isLoading && !jobsQuery.isError && (
                          <span
                            className={cn(
                              'shrink-0 rounded-full px-1.5 text-[11px] font-semibold leading-[18px] tabular-nums',
                              selected ? 'bg-primary text-primary-foreground' : 'bg-border text-muted-foreground',
                            )}
                          >
                            {teknisiCounts[tab]}
                          </span>
                        )}
                      </button>
                    );
                  })}
                </div>
              )}
              {!isTeknisi && (
                <div role="tablist" aria-label="Status job" className="flex flex-wrap items-center gap-1">
                  {(Object.keys(STATUS_TAB_LABEL) as StatusTab[]).map((tab) => {
                    const selected = statusTab === tab;
                    return (
                      <button
                        key={tab}
                        type="button"
                        role="tab"
                        aria-selected={selected}
                        onClick={() => setStatusTab(tab)}
                        className={cn(
                          'inline-flex h-8 items-center gap-2 rounded-lg px-3 text-sm font-medium transition-colors',
                          selected
                            ? 'bg-primary text-primary-foreground shadow-sm'
                            : 'text-muted-foreground hover:bg-muted hover:text-foreground',
                        )}
                      >
                        {STATUS_TAB_LABEL[tab]}
                        {selected && !jobsQuery.isLoading && !jobsQuery.isError && (
                          <span className="rounded-full bg-primary-foreground/20 px-1.5 text-xs font-semibold leading-5 tabular-nums">
                            {rows.length}
                          </span>
                        )}
                      </button>
                    );
                  })}
                </div>
              )}
            </div>
            <div className="relative w-full lg:w-96">
              <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" />
              <Input
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="Cari nama pelanggan, unit, lokasi..."
                aria-label="Cari job"
                className="h-9 rounded-lg bg-muted/50 pl-9 text-sm"
              />
            </div>
          </div>

          {/* Baris 2: filter teknisi + filter hari + pilih tanggal; membungkus rapi di layar sempit. */}
          <div className="flex flex-wrap items-center gap-x-3 gap-y-2.5">
            {!isTeknisi && (
              <Select value={technicianFilter} onValueChange={setTechnicianFilter}>
                <SelectTrigger
                  aria-label="Filter teknisi"
                  className="h-8 w-auto min-w-44 max-w-full gap-2 rounded-lg bg-background text-xs"
                >
                  <UserRound className="size-3.5 shrink-0 text-muted-foreground" />
                  <SelectValue placeholder="Semua teknisi" />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="all">Semua teknisi ({scopedRows.length})</SelectItem>
                  {(techChoices.none > 0 || technicianFilter === NO_TECHNICIAN) && (
                    <SelectItem value={NO_TECHNICIAN}>Belum ditugaskan ({techChoices.none})</SelectItem>
                  )}
                  {techChoices.options.map((o) => (
                    <SelectItem key={o.id} value={o.id}>
                      {o.name} ({o.count})
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            )}
            {!isTeknisi && <span aria-hidden className="hidden h-5 w-px bg-border sm:block" />}
            <div className="flex flex-wrap items-center gap-2 text-xs">
              <span className="shrink-0 text-xs font-medium text-muted-foreground">
                Filter Hari:
              </span>
              {dayPills.map((pill) => (
                <Button
                  key={pill.key}
                  type="button"
                  size="sm"
                  variant={dayFilter === pill.key ? 'default' : 'outline'}
                  aria-pressed={dayFilter === pill.key}
                  onClick={() => setDayFilter(pill.key)}
                  className="whitespace-nowrap"
                >
                  {pill.label}
                </Button>
              ))}
              <label className="flex h-8 items-center gap-1.5 rounded-lg border bg-background px-2.5 focus-within:ring-2 focus-within:ring-ring/40">
                <span className="shrink-0 text-xs text-muted-foreground">Pilih Tgl:</span>
                <input
                  type="date"
                  value={pickedDate}
                  onChange={(e) => setDayFilter(e.target.value || 'all')}
                  aria-label="Pilih tanggal jadwal"
                  className="h-7 w-32 bg-transparent text-xs outline-none"
                />
              </label>
              {filtersActive && (
                <Button
                  type="button"
                  variant="ghost"
                  size="sm"
                  className="text-destructive hover:text-destructive"
                  onClick={resetFilters}
                >
                  <X className="size-3.5" />
                  Reset
                </Button>
              )}
            </div>
          </div>

          {/* Baris 3: urutan. */}
          <div className="flex flex-wrap items-center gap-2 text-xs">
            <span className="shrink-0 text-xs font-medium text-muted-foreground">
              Urutkan:
            </span>
            <Button
              type="button"
              size="sm"
              variant={nearest ? 'outline' : 'default'}
              aria-pressed={!nearest}
              onClick={() => setSortMode('default')}
            >
              Urutan Biasa
            </Button>
            <Button
              type="button"
              size="sm"
              variant={nearest ? 'default' : 'outline'}
              aria-pressed={nearest}
              onClick={() => setSortMode('nearest')}
            >
              Terdekat dari Toko
            </Button>
          </div>

          {nearest && (
            <div
              className={cn(
                'flex items-start gap-2 rounded-md border px-3 py-2 text-xs',
                distancesQuery.isError
                  ? 'border-destructive/30 bg-destructive/10 text-destructive'
                  : 'border-primary/25 bg-primary/10 text-primary',
              )}
            >
              <Info className="mt-0.5 size-3.5 shrink-0" />
              <span>
                {distancesQuery.isError
                  ? 'Gagal menghitung jarak. Daftar tetap tampil dengan urutan biasa.'
                  : distancesLoading
                    ? distanceItems.length > 0
                      ? `Menghitung jarak dari alamat... ${distanceDone} dari ${distanceItems.length} job selesai. Daftar terurut bertahap.`
                      : 'Menghitung jarak dari alamat...'
                    : pollsExhausted
                      ? 'Sebagian alamat belum selesai dihitung (layanan peta sedang sibuk). Job itu ada di paling bawah.'
                      : unknownCount > 0
                        ? `Jarak garis lurus dari toko. ${unknownCount} job belum terhitung dan ada di paling bawah: ${reasonSummary}.${wilayahNote}`
                        : `Jarak garis lurus dari toko.${wilayahNote}`}
              </span>
              {(distancesQuery.isError || pollsExhausted || (!distancesLoading && reasonCounts.service_error > 0)) && (
                <button
                  type="button"
                  onClick={retryDistances}
                  className="ml-auto shrink-0 font-semibold underline underline-offset-2"
                >
                  Coba lagi
                </button>
              )}
            </div>
          )}
        </div>

        {/* Mode Cetak QR: kotak "Pilih semua" + ringkasan pilihan ada di strip sendiri tepat di atas baris job, sejajar
            dengan kotak centang tiap baris (px-5 sama dengan baris). Muncul menggeser daftar ke bawah, tanpa
            mengubah tinggi header, tab, atau kolom cari. */}
        {!isTeknisi && selecting && (
          <div className="flex flex-wrap items-center gap-x-4 gap-y-1 border-b bg-muted/40 px-5 py-2.5">
            {printable.length > 0 && (
              <label className="flex cursor-pointer items-center gap-3 text-sm font-medium">
                <Checkbox
                  checked={allPicked}
                  onCheckedChange={() => setPicked(allPicked ? new Set() : new Set(printable.map((r) => r.key)))}
                  aria-label="Pilih semua job"
                />
                Pilih semua
              </label>
            )}
            <span role="status" className={tooMany ? 'text-sm text-destructive' : 'text-sm text-muted-foreground'}>
              {selectedRows.length === 0
                ? 'Centang job yang akan dicetak.'
                : tooMany
                  ? `${selectedUnitIds.length} unit - maksimal ${MAX_PRINT_UNITS} label sekali cetak.`
                  : `${selectedRows.length} job dipilih - ${selectedUnitIds.length} unit`}
            </span>
          </div>
        )}

        {jobsQuery.isLoading && <LoadingBlock label="Memuat job" className="px-5 py-6" />}
        {jobsQuery.isError && (
          <div className="flex flex-wrap items-center gap-3 px-5 py-6">
            <ErrorBlock title="Gagal memuat data job" detail="Periksa koneksi internet, lalu muat ulang halaman." />
            <Button variant="outline" size="sm" onClick={() => jobsQuery.refetch()}>
              Coba lagi
            </Button>
          </div>
        )}
        {!jobsQuery.isLoading && !jobsQuery.isError && rows.length === 0 && (
          <div className="flex flex-col items-center gap-2 px-5 py-10 text-center text-muted-foreground">
            {filtersActive && filtered.length > 0 ? (
              <>
                <CalendarX className="size-9" />
                <p className="font-semibold text-foreground">Tidak ada job ditemukan</p>
                <p className="text-xs">Coba sesuaikan tanggal, filter hari, atau kata kunci pencarian.</p>
                <Button variant="outline" size="sm" className="mt-2" onClick={resetFilters}>
                  Tampilkan semua job
                </Button>
              </>
            ) : (
              <>
                <Wrench className="size-8" />
                <p className="text-sm">
                  {isTeknisi
                    ? filtered.length === 0
                      ? 'Belum ada job aktif.'
                      : TEKNISI_TAB_EMPTY[teknisiTab]
                    : statusTab === 'aktif'
                    ? 'Belum ada job aktif.'
                    : statusTab === 'review'
                      ? 'Tidak ada job yang menunggu review.'
                      : 'Belum ada job selesai.'}
                </p>
              </>
            )}
          </div>
        )}

        {isTeknisi && rows.length > 0 && <TeknisiJobRowsHeader />}
        <ul className="divide-y">
          {rows.map((row) => {
            // Teknisi: baris ringkas (Job Saya); admin/kasir: baris lengkap di bawah.
            if (isTeknisi) {
              return (
                <TeknisiJobRow
                  key={row.key}
                  row={row}
                  todayKey={todayKey}
                  distance={nearest ? rowDistances.get(row.key) : undefined}
                  distanceLoading={distancesLoading}
                />
              );
            }
            const job = row.jobs[0];
            const many = row.jobs.length > 1;
            // Satu baris = satu order servis banyak AC (aturan statusnya: lihat rowStatusOf).
            const rowStatus = rowStatusOf(row);
            const assignTarget = row.jobs.find((j) => ASSIGNABLE_STATUSES.includes(j.status));
            // Perlu harga: temuan sudah dikirim ATAU sudah diajukan selesai (teknisi tidak perlu menunggu harga).
            const needsPrice = row.jobs.some(
              (j) =>
                !j.complaintOfJobId && // job komplain tidak ditagih, tidak pernah perlu harga
                (!!j.findingsSentAt || j.status === 'menunggu_review') &&
                (many ? !j.billingDerived : !j.order?.invoiceId),
            );
            const meta = typeMeta(job.type);
            const TypeIcon = meta.icon;
            const customer = job.member?.name || 'Order servis';
            const locations = rowLocations(row);
            const locationText = locations.length
              ? `${locations[0]}${locations.length > 1 ? ` (+${locations.length - 1} lokasi lain)` : ''}`
              : '';
            // Informasi AC: daftar unit (servis banyak AC) atau Indoor/Outdoor (satu unit); unit tanpa tipe diberi tulisan
            // pengisi supaya baris ini tidak kosong dan hanya memuat lokasi.
            // Slot yang belum discan dirangkum ("7 unit menunggu discan") supaya tidak diulang per slot; slot dibatalkan disembunyikan.
            const openSlots = row.jobs.filter((j) => !j.unit && j.status !== 'dibatalkan').length;
            const unitsText = many
              ? [
                  ...row.jobs.filter((j) => !!j.unit).map(unitTypeText),
                  ...(openSlots > 0 ? [`${openSlots} ${SLOT_TEXT.toLowerCase()}`] : []),
                ].join(' • ')
              : job.unit
                ? unitPartsText(job.unit) || (hasBrandModel(job) ? '' : NO_TYPE_TEXT)
                : '';
            const note = row.jobs.map((j) => j.notes?.trim()).find(Boolean);
            const scheduled = row.jobs.find((j) => j.scheduledDate)?.scheduledDate;
            const showAssign = isAdmin && !!assignTarget;
            const hasTechnician = !!(job.technicians?.length || job.technician);
            return (
              <li key={row.key} className="px-5 py-3.5 transition-colors hover:bg-muted/50">
                <div className="flex items-start gap-3">
                  {!isTeknisi && selecting && (
                    <Checkbox
                      className="mt-1"
                      checked={picked.has(row.key)}
                      disabled={rowUnitIds(row).length === 0}
                      onCheckedChange={() => togglePicked(row.key)}
                      aria-label={`Pilih job ${many ? `${customer} (${row.jobs.length} unit)` : unitName(job)} untuk cetak QR`}
                    />
                  )}
                  <div className="flex min-w-0 flex-1 flex-col gap-1.5">
                    <div className="flex flex-col gap-2 sm:flex-row sm:items-start sm:justify-between sm:gap-3">
                      <Link
                        href={`/teknisi/jobs/${job.id}`}
                        className="min-w-0 flex-1 space-y-1.5 rounded-sm focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2"
                      >
                        <p className="text-[15px] font-semibold leading-snug tracking-tight">
                          {customer} <span className="font-normal text-muted-foreground">·</span>{' '}
                          {many ? `${row.jobs.length} unit AC` : unitName(job)}
                        </p>
                        {/* Informasi AC dan lokasi dalam satu baris (membungkus bila sempit). */}
                        {(unitsText || locationText) && (
                          <div className="flex flex-wrap items-start gap-x-4 gap-y-1 text-xs text-muted-foreground">
                            {unitsText && <span>{unitsText}</span>}
                            {locationText && (
                              <span className="inline-flex items-start gap-1.5">
                                <MapPin className="mt-0.5 size-3.5 shrink-0 text-primary" />
                                <span className="font-medium">{locationText}</span>
                              </span>
                            )}
                          </div>
                        )}
                        {note && <p className="text-xs italic text-muted-foreground">Catatan: {note}</p>}
                      </Link>
                      <div className="flex max-w-full flex-col items-start gap-1.5 sm:shrink-0 sm:items-end">
                        <div className="flex max-w-full flex-wrap items-center gap-2 sm:justify-end">
                          {showAssign && (
                            <TechnicianAssignDialog
                              jobId={assignTarget.id}
                              allInOrder={many}
                              current={assignTarget.technicianIds ?? (assignTarget.technician ? [assignTarget.technician.id] : [])}
                              technicians={technicians}
                            />
                          )}
                          <Badge variant={statusBadgeVariant(rowStatus)} className="gap-1.5">
                            <span className="size-1.5 rounded-full bg-current" aria-hidden="true" />
                            {statusLabel(rowStatus)}
                          </Badge>
                        </div>
                        {/* Waktu masuk: kanan atas kartu (>= sm); di layar sempit ikut baris chip di bawah. */}
                        <span className="hidden items-center gap-1 text-xs text-muted-foreground sm:inline-flex">
                          <Clock className="size-3.5" />
                          Masuk {formatDateTime(job.createdAt)}
                        </span>
                      </div>
                    </div>

                    <div className="flex flex-wrap items-center gap-x-3 gap-y-1.5 text-xs text-muted-foreground">
                      <span
                        className={cn(
                          'inline-flex items-center gap-1 rounded-md border px-2 py-0.5 text-xs font-semibold',
                          meta.className,
                        )}
                      >
                        <TypeIcon className="size-3" />
                        {meta.label}
                      </span>
                      {nearest && (
                        <DistanceBadge
                          d={rowDistances.get(row.key)!}
                          loading={distancesLoading}
                          fixHref={isTeknisi ? undefined : addressFixHref(job)}
                        />
                      )}
                      {row.jobs.some((j) => j.complaintOfJobId) && <Badge variant="warning">Komplain</Badge>}
                      {scheduled && (
                        <span className="inline-flex items-center gap-1">
                          <CalendarCheck className="size-3.5 text-primary" />
                          <span>
                            Jadwal <strong className="font-semibold text-foreground">{formatDate(scheduled)}</strong>
                          </span>
                        </span>
                      )}
                      {/* Nama pemegang job selalu tampil bila sudah ada teknisi (juga saat tombol "Ubah teknisi" ada);
                          job yang belum ditugaskan dan punya tombol "Tugaskan teknisi" tidak perlu tulisan tambahan. */}
                      {!isTeknisi && (hasTechnician || !showAssign) && (
                        // Teks biasa (bukan chip berborder): baris sudah memuat chip jenis, jarak, dan harga.
                        <span className="inline-flex items-center gap-1 font-medium text-foreground">
                          <UserRound className="size-3.5 text-primary" aria-hidden="true" />
                          {technicianNames(job)}
                        </span>
                      )}
                      {!isTeknisi && needsPrice && (
                        <span className="rounded-md bg-status-warning/15 px-2 py-0.5 text-xs font-semibold text-status-warning-foreground dark:text-status-warning">
                          {many ? 'Tentukan harga jasa tiap unit' : 'Tentukan harga jasa'}
                        </span>
                      )}
                      <span className="inline-flex items-center gap-1 text-xs sm:hidden">
                        <Clock className="size-3.5" />
                        Masuk {formatDateTime(job.createdAt)}
                      </span>
                    </div>
                  </div>
                </div>
              </li>
            );
          })}
        </ul>
      </div>
    </div>
  );
}
