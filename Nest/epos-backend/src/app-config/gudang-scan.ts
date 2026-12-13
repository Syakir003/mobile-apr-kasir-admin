import { Prisma } from '@prisma/client';

/**
 * Saklar "Scan gudang saat penjualan" (Pengaturan Sistem, admin).
 *
 * - 'true' (bawaan, juga bila belum pernah diisi): alur lama. Checkout
 *   mereservasi unit AC, gudang dikabari, lalu gudang scan QR / centang manual
 *   di Keluar Gudang sampai unit berstatus 'keluar'.
 * - 'false': checkout langsung mengeluarkan unit yang dijatah FIFO (sama
 *   persis dengan hasil centang manual di Keluar Gudang), tanpa notifikasi ke
 *   gudang dan tanpa antrean. Unit yang keluar di catatan = unit tertua
 *   setipe; unit fisiknya memang tidak dilacak (keputusan Dennis 2026-12-11).
 */
export const GUDANG_SCAN_KEY = 'gudang_scan_enabled';

type ConfigClient = Pick<Prisma.TransactionClient, 'appConfig'>;

export async function isGudangScanEnabled(client: ConfigClient): Promise<boolean> {
  const row = await client.appConfig.findUnique({ where: { key: GUDANG_SCAN_KEY } });
  return row?.value !== 'false';
}

/**
 * Keluarkan unit yang masih 'reserved' untuk sebuah invoice (atau SEMUA
 * invoice bila `invoiceId` kosong), lalu catat satu audit per invoice.
 * Mengembalikan jumlah unit yang dikeluarkan.
 */
export async function autoFulfillReservedUnits(
  tx: Prisma.TransactionClient,
  opts: { invoiceId?: string; actorId: string; reason: 'checkout' | 'scan_dinonaktifkan' },
): Promise<number> {
  const units = await tx.$queryRawUnsafe<{ id: string; reserved_for_invoice_id: string }[]>(
    `SELECT id, reserved_for_invoice_id FROM stock_units
      WHERE status = 'reserved' AND reserved_for_invoice_id IS NOT NULL
        ${opts.invoiceId ? 'AND reserved_for_invoice_id = $1' : ''}
      FOR UPDATE`,
    ...(opts.invoiceId ? [opts.invoiceId] : []),
  );
  if (units.length === 0) return 0;

  await tx.stockUnit.updateMany({
    where: { id: { in: units.map((u) => u.id) } },
    data: { status: 'keluar', soldAt: new Date() },
  });

  const perInvoice = new Map<string, string[]>();
  for (const u of units) {
    const list = perInvoice.get(u.reserved_for_invoice_id) ?? [];
    list.push(u.id);
    perInvoice.set(u.reserved_for_invoice_id, list);
  }
  for (const [invoiceId, unitIds] of perInvoice) {
    await tx.auditLog.create({
      data: {
        actorUid: opts.actorId,
        action: 'kasir_scan.fulfill',
        target: invoiceId,
        detail: { invoiceId, method: 'auto', reason: opts.reason, unitIds },
      },
    });
  }
  return units.length;
}
