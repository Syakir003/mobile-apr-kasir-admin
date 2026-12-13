import { BadRequestException } from '@nestjs/common';
import { AppConfigService } from './app-config.service';
import { autoFulfillReservedUnits, GUDANG_SCAN_KEY, isGudangScanEnabled } from './gudang-scan';

function fakeTx(units: { id: string; reserved_for_invoice_id: string }[]) {
  const calls = { sql: [] as unknown[][], updateMany: [] as any[], audit: [] as any[], upsert: [] as any[] };
  const tx: any = {
    $queryRawUnsafe: async (...args: unknown[]) => {
      calls.sql.push(args);
      return units;
    },
    stockUnit: { updateMany: async (a: any) => calls.updateMany.push(a) },
    auditLog: { create: async (a: any) => calls.audit.push(a) },
    appConfig: { upsert: async (a: any) => (calls.upsert.push(a), { key: a.where.key, value: a.update.value }) },
  };
  return { tx, calls };
}

describe('isGudangScanEnabled', () => {
  const client = (value: string | null | undefined) =>
    ({ appConfig: { findUnique: async () => (value === undefined ? null : { key: GUDANG_SCAN_KEY, value }) } }) as any;

  it('bawaan aktif bila belum pernah diisi', async () => {
    await expect(isGudangScanEnabled(client(undefined))).resolves.toBe(true);
  });
  it("hanya 'false' yang mematikan", async () => {
    await expect(isGudangScanEnabled(client('false'))).resolves.toBe(false);
    await expect(isGudangScanEnabled(client('true'))).resolves.toBe(true);
  });
});

describe('autoFulfillReservedUnits', () => {
  it('mengeluarkan unit reserved satu invoice dan mencatat audit', async () => {
    const { tx, calls } = fakeTx([
      { id: 'u1', reserved_for_invoice_id: 'inv1' },
      { id: 'u2', reserved_for_invoice_id: 'inv1' },
    ]);
    const n = await autoFulfillReservedUnits(tx, { invoiceId: 'inv1', actorId: 'kasir', reason: 'checkout' });
    expect(n).toBe(2);
    expect(calls.sql[0][1]).toBe('inv1');
    expect(calls.updateMany[0]).toMatchObject({
      where: { id: { in: ['u1', 'u2'] } },
      data: { status: 'keluar' },
    });
    expect(calls.audit).toHaveLength(1);
    expect(calls.audit[0].data.detail).toMatchObject({ invoiceId: 'inv1', method: 'auto', unitIds: ['u1', 'u2'] });
  });

  it('tanpa unit reserved: tidak mengubah apa pun', async () => {
    const { tx, calls } = fakeTx([]);
    await expect(autoFulfillReservedUnits(tx, { actorId: 'a', reason: 'scan_dinonaktifkan' })).resolves.toBe(0);
    expect(calls.updateMany).toHaveLength(0);
    expect(calls.audit).toHaveLength(0);
  });
});

describe('AppConfigService — saklar scan gudang', () => {
  const pending = [
    { id: 'u1', reserved_for_invoice_id: 'inv1' },
    { id: 'u2', reserved_for_invoice_id: 'inv2' },
  ];
  const service = (tx: any) => new AppConfigService({ $transaction: (fn: any) => fn(tx) } as any);

  it('dimatikan: antrean yang tersisa langsung diselesaikan', async () => {
    const { tx, calls } = fakeTx(pending);
    const res: any = await service(tx).upsert(GUDANG_SCAN_KEY, 'false', 'admin');
    expect(res.autoFulfilledUnits).toBe(2);
    expect(calls.sql[0]).toHaveLength(1); // semua invoice, tanpa filter
    expect(calls.audit.map((a) => a.data.action)).toEqual([
      'kasir_scan.fulfill',
      'kasir_scan.fulfill',
      'app_config.update',
    ]);
  });

  it('dinyalakan: antrean tidak disentuh', async () => {
    const { tx, calls } = fakeTx(pending);
    const res: any = await service(tx).upsert(GUDANG_SCAN_KEY, 'true', 'admin');
    expect(res.autoFulfilledUnits).toBe(0);
    expect(calls.updateMany).toHaveLength(0);
  });

  it('nilai selain true/false ditolak', async () => {
    const { tx } = fakeTx([]);
    await expect(service(tx).upsert(GUDANG_SCAN_KEY, 'nonaktif', 'admin')).rejects.toBeInstanceOf(BadRequestException);
  });
});
