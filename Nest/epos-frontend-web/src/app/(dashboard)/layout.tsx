import type { ReactNode } from 'react';
import { currentUser, serverFetch } from '@/lib/server-api';
import { gudangScanOn, KELUAR_GUDANG_HREF } from '@/lib/gudang-scan';
import { DashboardShell } from './_components/dashboard-shell';

// Menu Keluar Gudang hanya tampil selama scan gudang aktif (Pengaturan Sistem).
// Gagal memuat pengaturan = anggap aktif, supaya menu tidak hilang diam-diam.
async function hiddenNavHrefs(): Promise<string[]> {
  try {
    const config = await serverFetch<Record<string, string>>('/app-config');
    return gudangScanOn(config) ? [] : [KELUAR_GUDANG_HREF];
  } catch {
    return [];
  }
}

export default async function DashboardLayout({ children }: { children: ReactNode }) {
  const [user, hiddenHrefs] = await Promise.all([currentUser(), hiddenNavHrefs()]);
  return (
    <DashboardShell user={user} hiddenHrefs={hiddenHrefs}>
      {children}
    </DashboardShell>
  );
}
