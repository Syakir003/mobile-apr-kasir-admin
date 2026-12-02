import { requireSession } from '@/lib/server-api';
import { isTabForRole, type NotificationTab } from '../_components/notification-meta';
import { NotifikasiClient } from './notifikasi-client';

// Server Component tipis: baca role dari session (httpOnly cookie) dan tab awal dari ?tab= (dibawa oleh tautan
// "Lihat semua notifikasi" di bel). Tab yang tidak berlaku untuk peran itu (mis. "job" untuk gudang) jatuh ke "semua".
// Di Next.js 16 searchParams berupa Promise.
export default async function NotifikasiPage({
  searchParams,
}: {
  searchParams: Promise<{ tab?: string | string[] }>;
}) {
  const session = await requireSession();
  const raw = (await searchParams).tab;
  const asked = Array.isArray(raw) ? raw[0] : raw;
  const role = session.user.role;
  const initialTab: NotificationTab = asked && isTabForRole(role, asked) ? asked : 'semua';
  // key: tautan "Lihat semua notifikasi" di bel membawa ?tab= berbeda saat halaman ini sudah terbuka (navigasi
  // sungguhan, server merender ulang), dan klien perlu dimuat ulang dari URL baru. Tulisan klien ke URL (replaceState)
  // tidak memicu render ulang server, jadi tab yang diklik tidak ikut mengganti key.
  return <NotifikasiClient key={initialTab} role={role} />;
}
