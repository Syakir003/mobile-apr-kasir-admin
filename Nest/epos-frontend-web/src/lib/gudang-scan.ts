// Saklar "Scan gudang saat penjualan" (Pengaturan Sistem, admin). Padanan
// GUDANG_SCAN_KEY di backend (src/app-config/gudang-scan.ts). Nilai 'false'
// = checkout langsung mengeluarkan unit AC, menu Keluar Gudang disembunyikan.
// Belum pernah diisi / gagal dimuat = aktif (alur lama).
export const GUDANG_SCAN_KEY = 'gudang_scan_enabled';

export const KELUAR_GUDANG_HREF = '/kasir-scan';

export function gudangScanOn(config: Record<string, string> | null | undefined): boolean {
  return config?.[GUDANG_SCAN_KEY] !== 'false';
}
