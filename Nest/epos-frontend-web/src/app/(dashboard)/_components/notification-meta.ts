import {
  AlarmClock,
  ArrowLeftRight,
  Banknote,
  Bell,
  CalendarClock,
  CircleX,
  ClipboardCheck,
  FileSearch,
  ListChecks,
  PackageCheck,
  PackageMinus,
  PackagePlus,
  PencilLine,
  ShoppingCart,
  SquarePlus,
  Undo2,
  Wrench,
  type LucideIcon,
} from 'lucide-react';

import type { Role } from '@/lib/session';

// Satu sumber untuk bel notifikasi dan halaman /notifikasi: ikon, label tombol aksi, tujuan, dan grup tab per peran.
// Spec: docs/superpowers/specs/2026-12-02-notifikasi-redesign-design.md (bagian 7 dan 8).

export interface NotificationItem {
  id: string;
  title: string;
  body: string | null;
  type: string;
  target: string | null;
  read: boolean;
  createdAt: string;
}

export interface NotificationsPage {
  items: NotificationItem[];
  total?: number;
  page?: number;
  pageSize?: number;
  totalPages?: number;
}

export type NotificationTab = 'semua' | 'belum-dibaca' | 'job';

export interface NotificationMeta {
  Icon: LucideIcon;
  /** Menunggu keputusan penerima: kotak ikon berlatar amber selama belum dibaca. */
  needsDecision: boolean;
  /** Label tombol aksi; hanya tampil bila notifikasi punya tujuan. */
  action: string | null;
}

const META: Record<string, NotificationMeta> = {
  job_review: { Icon: ClipboardCheck, needsDecision: true, action: 'Tinjau Job' },
  findings_sent: { Icon: FileSearch, needsDecision: true, action: 'Tinjau Temuan' },
  unit_added: { Icon: SquarePlus, needsDecision: true, action: 'Cek Harga Jasa' },
  request_submitted: { Icon: PackagePlus, needsDecision: true, action: 'Tinjau Pengajuan' },
  unit_correction: { Icon: PencilLine, needsDecision: true, action: 'Tinjau Koreksi' },
  unit_data_completed: { Icon: CalendarClock, needsDecision: false, action: 'Atur Jadwal' },
  service_due: { Icon: AlarmClock, needsDecision: false, action: 'Buat Job Servis' },
  penjualan_baru: { Icon: ShoppingCart, needsDecision: false, action: 'Siapkan Unit' },
  stok_menipis: { Icon: PackageMinus, needsDecision: false, action: 'Lihat Stok' },
  opname_selesai: { Icon: ListChecks, needsDecision: false, action: 'Lihat Hasil' },
  job_assigned: { Icon: Wrench, needsDecision: false, action: 'Buka Job' },
  job_returned: { Icon: Undo2, needsDecision: false, action: 'Perbaiki Job' },
  job_cancelled: { Icon: CircleX, needsDecision: false, action: 'Lihat Job' },
  job_handover: { Icon: ArrowLeftRight, needsDecision: false, action: 'Lihat Antrian' },
  service_priced: { Icon: Banknote, needsDecision: false, action: 'Buka Job' },
  request_decided: { Icon: PackageCheck, needsDecision: false, action: 'Lihat Antrian' },
};

const FALLBACK: NotificationMeta = { Icon: Bell, needsDecision: false, action: null };

/** Jenis tak dikenal tetap tampil (ikon bel, tanpa tombol aksi). */
export function getNotificationMeta(type: string): NotificationMeta {
  return META[type] ?? FALLBACK;
}

// Halaman yang dibuka saat notifikasi diklik, berdasarkan jenisnya (dipindah apa adanya dari notification-bell.tsx).
export function notificationHref(n: { type: string; target: string | null }): string | null {
  switch (n.type) {
    case 'job_review':
    case 'job_assigned':
    case 'job_returned':
    case 'job_cancelled':
    case 'findings_sent':
    case 'service_priced':
    case 'unit_added': // teknisi menambah unit AC di tengah servis: buka job untuk meninjau harga jasa
      return n.target ? `/teknisi/jobs/${n.target}` : '/teknisi/queue';
    case 'request_submitted':
      return '/material-requests';
    case 'request_decided':
    case 'job_handover': // job dialihkan dari teknisi ini: sudah bukan miliknya, buka antrian
      return '/teknisi/queue';
    case 'penjualan_baru':
      return '/kasir-scan';
    case 'stok_menipis':
      return '/master/sparepart';
    case 'opname_selesai':
      return '/stock/opname';
    case 'unit_correction':
      return '/administrasi/data-lampau?tab=koreksi';
    case 'service_due':
      // target = id pelanggan: form Terima Servis terisi otomatis (unit yang jatuh tempo tercentang, jenis Cuci AC).
      return n.target ? `/service-orders/intake?memberId=${n.target}&jatuhTempo=1` : '/service-orders/intake';
    case 'unit_data_completed':
      // target = id pelanggan: halaman AC pelanggan di Monitoring Jadwal, tempat siklus pengingat diatur.
      return n.target ? `/reminder-wa/member/${n.target}` : '/reminder-wa';
    default:
      return null;
  }
}

// Isi tab ke-3 per peran. Gudang tidak menerima notifikasi job, jadi tab itu tidak ada untuknya.
// Admin/kasir: antrean "yang harus kamu tinjau". Teknisi: semua notifikasi pekerjaannya.
const JOB_TYPES: Partial<Record<Role, string[]>> = {
  admin: ['job_review', 'findings_sent', 'unit_added'],
  kasir: ['job_review', 'findings_sent', 'unit_added'],
  teknisi: ['job_assigned', 'job_returned', 'job_cancelled', 'job_handover', 'service_priced'],
};

export function tabsForRole(role: Role): { key: NotificationTab; label: string }[] {
  const base: { key: NotificationTab; label: string }[] = [
    { key: 'semua', label: 'Semua' },
    { key: 'belum-dibaca', label: 'Belum dibaca' },
  ];
  if (!JOB_TYPES[role]) return base;
  return [...base, { key: 'job', label: role === 'teknisi' ? 'Job' : 'Tinjauan Job' }];
}

export function isTabForRole(role: Role, tab: string): tab is NotificationTab {
  return tabsForRole(role).some((t) => t.key === tab);
}

/** Jenis yang disaring server untuk tab itu; undefined = tanpa filter jenis. */
export function typesForTab(role: Role, tab: NotificationTab): string[] | undefined {
  return tab === 'job' ? JOB_TYPES[role] : undefined;
}

export function emptyCopy(role: Role, tab: NotificationTab): { title: string; hint: string } {
  if (tab === 'belum-dibaca') {
    return { title: 'Semua notifikasi sudah dibaca.', hint: 'Notifikasi baru akan muncul di sini.' };
  }
  if (tab === 'job') {
    return role === 'teknisi'
      ? { title: 'Belum ada notifikasi job.', hint: 'Job yang ditugaskan kepadamu akan muncul di sini.' }
      : { title: 'Tidak ada job yang menunggu tinjauanmu.', hint: 'Job yang diajukan teknisi akan muncul di sini.' };
  }
  return { title: 'Belum ada notifikasi.', hint: 'Notifikasi baru akan muncul di sini.' };
}
