import { TechnicianJobsService } from './technician-jobs.service';

// @nestjs/schedule ESM-only; terseret lewat reminders. Cron tidak dipakai di test ini.
jest.mock('@nestjs/schedule', () => ({ Cron: () => () => undefined }));
jest.mock('./unit-maintenance.util', () => ({ releaseUnitMaintenanceTx: jest.fn(async () => undefined) }));

const DAY = 86400000;

function approveHarness(job: Record<string, unknown>) {
  const tx: any = {
    $executeRaw: jest.fn(async () => 1),
    technicianJob: { update: jest.fn(async () => ({ id: 'j1', status: 'selesai' })), count: jest.fn(async () => 0) },
    serviceOrderUnit: { updateMany: jest.fn(async () => ({})) },
    memberAcUnit: { update: jest.fn(async () => ({ memberId: 'm1' })) },
    serviceOrder: { update: jest.fn(async () => ({})) },
  };
  const prisma: any = {
    technicianJob: {
      findUnique: jest.fn(async () => ({
        id: 'j1', orderId: 'o1', unitId: 'u1', memberId: 'm1', type: 'cuci', status: 'menunggu_review',
        billingDerived: true, complaintOfJobId: null, submittedAt: null, ...job,
      })),
    },
    memberAcUnit: { findUnique: jest.fn(async () => ({ serviceIntervalDays: null })) },
    $transaction: jest.fn(async (fn: any) => fn(tx)),
  };
  const reminders: any = { enqueueJobCompleteMessageTx: jest.fn(), cancelPendingForUnitTx: jest.fn() };
  const svc = new TechnicianJobsService(prisma, reminders, { sendPendingLog: jest.fn() } as any, {} as any, {} as any, {} as any);
  jest.spyOn(svc as any, 'assertJobPriced').mockResolvedValue(undefined);
  return { svc, tx };
}

describe('Pengingat servis mengikuti waktu teknisi mengajukan selesai', () => {
  it('disetujui terlambat: servis terakhir dan jadwal berikutnya dihitung dari waktu pengajuan, bukan waktu persetujuan', async () => {
    const submittedAt = new Date('2026-09-01T03:00:00.000Z');
    const { svc, tx } = approveHarness({ submittedAt });

    await svc.approveComplete('j1', 'admin', { reminderEnabled: true, serviceIntervalDays: 90 });

    const data = tx.memberAcUnit.update.mock.calls[0][0].data;
    expect(data.lastServiceDate).toEqual(submittedAt);
    expect(data.nextServiceDate).toEqual(new Date(submittedAt.getTime() + 90 * DAY));
    expect(data.serviceIntervalDays).toBe(90);
    // completedAt tetap saat admin menyetujui.
    const completedAt: Date = tx.technicianJob.update.mock.calls[0][0].data.completedAt;
    expect(completedAt.getTime()).toBeGreaterThan(submittedAt.getTime() + 30 * DAY);
  });

  it('job lama tanpa catatan waktu pengajuan: memakai waktu persetujuan seperti sebelumnya', async () => {
    const { svc, tx } = approveHarness({ submittedAt: null });
    const before = Date.now();

    await svc.approveComplete('j1', 'admin', { reminderEnabled: true, serviceIntervalDays: 60 });

    const data = tx.memberAcUnit.update.mock.calls[0][0].data;
    expect((data.lastServiceDate as Date).getTime()).toBeGreaterThanOrEqual(before);
    expect((data.nextServiceDate as Date).getTime() - (data.lastServiceDate as Date).getTime()).toBe(60 * DAY);
  });

  it('jadwal berikutnya yang sudah lewat tetap disimpan apa adanya (tampil Terlambat di Monitoring)', async () => {
    const submittedAt = new Date(Date.now() - 200 * DAY);
    const { svc, tx } = approveHarness({ submittedAt });

    await svc.approveComplete('j1', 'admin', { reminderEnabled: true, serviceIntervalDays: 90 });

    const next: Date = tx.memberAcUnit.update.mock.calls[0][0].data.nextServiceDate;
    expect(next.getTime()).toBe(submittedAt.getTime() + 90 * DAY);
    expect(next.getTime()).toBeLessThan(Date.now());
  });

  it('pengingat dimatikan: servis terakhir tetap ikut waktu pengajuan, jadwal dikosongkan', async () => {
    const submittedAt = new Date('2026-10-10T02:00:00.000Z');
    const { svc, tx } = approveHarness({ submittedAt });

    await svc.approveComplete('j1', 'admin', { reminderEnabled: false });

    const data = tx.memberAcUnit.update.mock.calls[0][0].data;
    expect(data.lastServiceDate).toEqual(submittedAt);
    expect(data.nextServiceDate).toBeNull();
    expect(data.reminderEnabled).toBe(false);
  });
});

describe('Tanggal pasang job pemasangan ikut waktu teknisi mengajukan selesai', () => {
  it('pemasangan disetujui terlambat: tanggal pasang, servis terakhir, dan jadwal berikutnya satu acuan', async () => {
    const submittedAt = new Date('2026-11-23T03:00:00.000Z');
    const { svc, tx } = approveHarness({ type: 'pemasangan', submittedAt });

    await svc.approveComplete('j1', 'admin', { reminderEnabled: true, serviceIntervalDays: 90 });

    const data = tx.memberAcUnit.update.mock.calls[0][0].data;
    expect(data.status).toBe('aktif');
    expect(data.installationDate).toEqual(submittedAt);
    expect(data.lastServiceDate).toEqual(submittedAt);
    expect(data.nextServiceDate).toEqual(new Date(submittedAt.getTime() + 90 * DAY));
  });

  it('pemasangan tanpa catatan waktu pengajuan (job lama): tanggal pasang memakai waktu persetujuan', async () => {
    const { svc, tx } = approveHarness({ type: 'pemasangan', submittedAt: null });
    const before = Date.now();

    await svc.approveComplete('j1', 'admin', { reminderEnabled: true, serviceIntervalDays: 90 });

    const data = tx.memberAcUnit.update.mock.calls[0][0].data;
    expect((data.installationDate as Date).getTime()).toBeGreaterThanOrEqual(before);
    expect(data.installationDate).toEqual(data.lastServiceDate);
  });

  it('pemasangan dengan pengingat dimatikan: tanggal pasang tetap ikut waktu pengajuan', async () => {
    const submittedAt = new Date('2026-10-10T02:00:00.000Z');
    const { svc, tx } = approveHarness({ type: 'pemasangan', submittedAt });

    await svc.approveComplete('j1', 'admin', { reminderEnabled: false });

    const data = tx.memberAcUnit.update.mock.calls[0][0].data;
    expect(data.installationDate).toEqual(submittedAt);
    expect(data.nextServiceDate).toBeNull();
  });

  it('jenis job selain pemasangan tidak menyentuh tanggal pasang', async () => {
    const { svc, tx } = approveHarness({ type: 'cuci', submittedAt: new Date('2026-11-23T03:00:00.000Z') });

    await svc.approveComplete('j1', 'admin', { reminderEnabled: true, serviceIntervalDays: 90 });

    const data = tx.memberAcUnit.update.mock.calls[0][0].data;
    expect(data.installationDate).toBeUndefined();
    expect(data.status).toBeUndefined();
  });
});

describe('submittedAt dicatat saat pengajuan dan dikosongkan saat dikembalikan', () => {
  it('Ajukan Selesai mengisi submittedAt', async () => {
    const tx: any = {
      $executeRaw: jest.fn(async () => 1),
      technicianJob: {
        findUnique: jest.fn(async () => ({ id: 'j1', status: 'sedang_dikerjakan', unitId: 'u1' })),
        update: jest.fn(async (args: any) => ({ id: 'j1', ...args.data })),
      },
      jobFinding: {
        findMany: jest.fn(async () => [{ id: 'f1', title: 'Filter kotor', photos: [{ kind: 'sebelum' }, { kind: 'sesudah' }] }]),
      },
      materialRequest: { count: jest.fn(async () => 0) },
    };
    const prisma: any = { $transaction: jest.fn(async (fn: any) => fn(tx)) };
    const svc = new TechnicianJobsService(prisma, {} as any, {} as any, {} as any, {} as any, {} as any);
    const before = Date.now();

    // Peran admin: melewati cek kepemilikan dan tidak memicu notifikasi.
    await svc.submitForReview('j1', 'adm', 'admin');

    const data = tx.technicianJob.update.mock.calls[0][0].data;
    expect(data.status).toBe('menunggu_review');
    expect(data.submittedAt).toBeInstanceOf(Date);
    expect((data.submittedAt as Date).getTime()).toBeGreaterThanOrEqual(before);
  });

  it('dikembalikan admin: submittedAt dikosongkan (satu job)', async () => {
    const prisma: any = {
      technicianJob: {
        findUnique: jest.fn(async () => ({ id: 'j1', status: 'menunggu_review' })),
        update: jest.fn(async (args: any) => args.data),
      },
    };
    const svc = new TechnicianJobsService(prisma, {} as any, {} as any, {} as any, {} as any, {} as any);

    await svc.sendBack('j1', 'Foto kurang jelas', 'admin');

    expect(prisma.technicianJob.update.mock.calls[0][0].data).toMatchObject({
      status: 'sedang_dikerjakan',
      reviewNote: 'Foto kurang jelas',
      submittedAt: null,
    });
  });

  it('dikembalikan admin: submittedAt dikosongkan (seluruh order)', async () => {
    const prisma: any = {
      technicianJob: {
        findUnique: jest.fn(async () => ({ orderId: 'o1' })),
        updateMany: jest.fn(async () => ({ count: 2 })),
        findUniqueOrThrow: jest.fn(async () => ({ id: 'j1' })),
      },
    };
    const svc = new TechnicianJobsService(prisma, {} as any, {} as any, {} as any, {} as any, {} as any);

    await svc.sendBack('j1', 'Ada unit yang belum bersih', 'admin', { allInOrder: true });

    expect(prisma.technicianJob.updateMany.mock.calls[0][0].data).toMatchObject({ submittedAt: null });
  });
});
