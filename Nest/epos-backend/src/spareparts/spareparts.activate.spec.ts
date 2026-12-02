import { BadRequestException } from '@nestjs/common';
import { SparepartsService } from './spareparts.service';
import { resolveSparepartMode } from './sparepart-mode.util';

// Harga boleh 0 (keputusan Dennis 2026-12-02): sparepart yang menunggu harga dari gudang bisa langsung diaktifkan
// admin tanpa mengisi harga, dan sparepart per tabung boleh tanpa harga utuh. Di kasir barang berharga 0 terjual
// Rp 0 (baris sparepart tidak punya isian harga), dan tanpa harga utuh yang dijual hanya eceran.

function setup(existing: Record<string, unknown>) {
  const row = {
    id: 's1', name: 'Freon', unit: 'kg', sku: null, active: false, trackingMode: 'biasa',
    batchTracked: false, packUnit: null, packSize: null, sellPricePack: null, sellPrice: 0, stock: 0,
    ...existing,
  };
  const tx = {
    sparepart: {
      update: jest.fn().mockResolvedValue(row),
      create: jest.fn().mockImplementation(({ data }: { data: Record<string, unknown> }) => Promise.resolve({ id: 's2', ...data })),
    },
    auditLog: { create: jest.fn() },
  };
  const prisma = {
    sparepart: { findUnique: jest.fn().mockResolvedValue(row), findFirst: jest.fn() },
    $transaction: (fn: (t: unknown) => unknown) => fn(tx),
    auditLog: { create: jest.fn() },
  };
  const service = new SparepartsService(prisma as any, { save: jest.fn() } as any);
  return { service, tx };
}

describe('mengaktifkan sparepart yang menunggu harga', () => {
  it('boleh diaktifkan tanpa harga jual (harga 0)', async () => {
    const { service, tx } = setup({});
    await service.update('s1', { active: true }, 'a');
    expect(tx.sparepart.update).toHaveBeenCalled();
    expect(tx.sparepart.update.mock.calls[0][0].data.active).toBe(true);
  });

  it('mode kemasan yang menunggu harga boleh diaktifkan tanpa harga utuh', async () => {
    const { service, tx } = setup({ trackingMode: 'gabungan', batchTracked: true, packUnit: 'tabung', packSize: 10 });
    await service.update('s1', { active: true }, 'a');
    expect(tx.sparepart.update).toHaveBeenCalled();
  });

  it('mengubah ke mode kemasan tanpa harga utuh juga diterima, harga utuh disimpan kosong', async () => {
    const { service, tx } = setup({ active: true });
    await service.update('s1', { trackingMode: 'konversi', packUnit: 'dus', packSize: 12, sellPricePack: 0 }, 'a');
    expect(tx.sparepart.update.mock.calls[0][0].data.sellPricePack).toBeNull();
  });

  it('boleh sekalian mengisi harga', async () => {
    const { service, tx } = setup({});
    await service.update('s1', { active: true, sellPrice: 90000 }, 'a');
    expect(tx.sparepart.update).toHaveBeenCalled();
  });

  it('menonaktifkan tetap bebas', async () => {
    const { service, tx } = setup({ active: true });
    await service.update('s1', { active: false }, 'a');
    expect(tx.sparepart.update).toHaveBeenCalled();
  });

  it('resolveSparepartMode menuntut harga utuh secara bawaan; pemanggil yang melonggarkan', () => {
    const input = { trackingMode: 'gabungan', packUnit: 'tabung', packSize: 10 };
    expect(() => resolveSparepartMode(input)).toThrow('Harga jual utuh');
    expect(resolveSparepartMode(input, undefined, { allowNoPrice: true }).sellPricePack).toBeNull();
  });
});

describe('admin membuat sparepart tanpa harga', () => {
  it('per tabung tanpa harga utuh: diterima, aktif, harga utuh kosong', async () => {
    const { service, tx } = setup({});
    const dto = { name: 'Freon R32', unit: 'kg', sellPrice: 0, stock: 0, trackingMode: 'gabungan', packUnit: 'tabung', packSize: 10 };
    await service.create(dto as any, 'a');
    const data = tx.sparepart.create.mock.calls[0][0].data;
    expect(data.active).toBe(true);
    expect(data.sellPricePack).toBeNull();
    expect(data.sellPrice).toBe(0);
  });

  it('harga utuh 0 diperlakukan sama dengan kosong', async () => {
    const { service, tx } = setup({});
    const dto = { name: 'Freon R32', unit: 'kg', sellPrice: 0, stock: 0, trackingMode: 'konversi', packUnit: 'tabung', packSize: 10, sellPricePack: 0 };
    await service.create(dto as any, 'a');
    expect(tx.sparepart.create.mock.calls[0][0].data.sellPricePack).toBeNull();
  });

  it('isi per tabung tetap wajib lebih dari 0 (hanya harga yang dilonggarkan)', async () => {
    const { service, tx } = setup({});
    const dto = { name: 'Freon R32', unit: 'kg', sellPrice: 0, stock: 0, trackingMode: 'gabungan', packUnit: 'tabung', packSize: 0 };
    await expect(service.create(dto as any, 'a')).rejects.toThrow(BadRequestException);
    expect(tx.sparepart.create).not.toHaveBeenCalled();
  });
});
