import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { NotificationsService } from './notifications.service';
import { NotificationsQueryDto } from './dto/notifications-query.dto';

function harness() {
  const findMany = jest.fn(async (_args: { where: Record<string, unknown> }) => []);
  const count = jest.fn(async (_args: { where: Record<string, unknown> }) => 0);
  const prisma: any = {
    notification: { findMany, count },
    $transaction: jest.fn(async (ops: Promise<unknown>[]) => Promise.all(ops)),
  };
  const svc = new NotificationsService(prisma, {} as any, {} as any);
  return { svc, findMany, count };
}

describe('NotificationsService.findAll: filter jenis', () => {
  it('tanpa types: tidak ada filter type (perilaku lama, aman untuk app Flutter)', async () => {
    const { svc, findMany } = harness();
    await svc.findAll('u1', plainToInstance(NotificationsQueryDto, {}));
    expect(findMany.mock.calls[0][0].where).toEqual({ userId: 'u1' });
  });

  it('types: memfilter type IN (...) pada daftar dan hitungan total', async () => {
    const { svc, findMany, count } = harness();
    await svc.findAll('u1', plainToInstance(NotificationsQueryDto, { types: 'job_review,findings_sent' }));
    const where = { userId: 'u1', type: { in: ['job_review', 'findings_sent'] } };
    expect(findMany.mock.calls[0][0].where).toEqual(where);
    expect(count.mock.calls[0][0].where).toEqual(where);
  });

  it('types diulang di query string (?types=a&types=b) juga diterima', async () => {
    const { svc, findMany } = harness();
    await svc.findAll('u1', plainToInstance(NotificationsQueryDto, { types: ['job_review', 'unit_added'] }));
    expect(findMany.mock.calls[0][0].where).toEqual({ userId: 'u1', type: { in: ['job_review', 'unit_added'] } });
  });

  it('types digabung unreadOnly', async () => {
    const { svc, findMany } = harness();
    await svc.findAll('u1', plainToInstance(NotificationsQueryDto, { types: 'job_review', unreadOnly: 'true' }));
    expect(findMany.mock.calls[0][0].where).toEqual({ userId: 'u1', read: false, type: { in: ['job_review'] } });
  });

  it('types kosong atau hanya koma: dianggap tanpa filter', async () => {
    const { svc, findMany } = harness();
    await svc.findAll('u1', plainToInstance(NotificationsQueryDto, { types: ' , ,' }));
    expect(findMany.mock.calls[0][0].where).toEqual({ userId: 'u1' });
  });
});

describe('NotificationsQueryDto.types: validasi', () => {
  const errorsFor = (plain: Record<string, unknown>) => validate(plainToInstance(NotificationsQueryDto, plain));

  it('menerima daftar jenis huruf kecil dan garis bawah', async () => {
    expect(await errorsFor({ types: 'job_review,unit_added' })).toHaveLength(0);
  });

  it('menolak karakter tak sah', async () => {
    expect((await errorsFor({ types: "job_review,x'; DROP" })).length).toBeGreaterThan(0);
    expect((await errorsFor({ types: 'Job-Review' })).length).toBeGreaterThan(0);
  });

  it('menolak lebih dari 20 jenis', async () => {
    const many = Array.from({ length: 21 }, (_, i) => `jenis_${String.fromCharCode(97 + i)}`).join(',');
    expect((await errorsFor({ types: many })).length).toBeGreaterThan(0);
  });
});
