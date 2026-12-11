import { BadRequestException, Injectable } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { autoFulfillReservedUnits, GUDANG_SCAN_KEY } from './gudang-scan';

/** Key standar yang dipakai aplikasi — kalau row-nya belum pernah diisi
 * admin di DB, `getAll()` fallback ke nilai default di sini (bukan error/
 * undefined), biar frontend gak perlu handling kosong-vs-belum-ada. */
const DEFAULT_CONFIG: Record<string, string> = {
  default_tax_percent: '0',
  invoice_footer_note: '',
  printer_name: '',
  invoice_number_format: 'INV-{YYYYMMDD}-{SEQ}',
  // Saklar Scan Gudang, lihat gudang-scan.ts. 'true' | 'false'.
  [GUDANG_SCAN_KEY]: 'true',
};

@Injectable()
export class AppConfigService {
  constructor(private readonly prisma: PrismaService) {}

  /** Balikin semua config sebagai map key->value, di-fallback ke default
   * kalau row belum pernah diisi admin. */
  async getAll(): Promise<Record<string, string>> {
    const rows = await this.prisma.appConfig.findMany();
    const map: Record<string, string> = { ...DEFAULT_CONFIG };
    for (const row of rows) {
      if (row.value !== null) map[row.key] = row.value;
    }
    return map;
  }

  /**
   * Fix dari audit: sebelumnya `key` dari URL param diterima MENTAH tanpa
   * validasi terhadap daftar key yang dikenal — admin salah ketik (mis.
   * `defaul_tax_percent`) bikin row baru yang gak pernah kebaca `getAll()`
   * (cuma key yang match DEFAULT_CONFIG yang di-override), silent data
   * pollution tanpa error/warning sama sekali.
   */
  async upsert(key: string, value: string, actorId: string) {
    if (!(key in DEFAULT_CONFIG)) {
      throw new BadRequestException(
        `Key config tidak dikenal: "${key}". Key yang valid: ${Object.keys(DEFAULT_CONFIG).join(', ')}`,
      );
    }
    if (key === GUDANG_SCAN_KEY) return this.setGudangScan(value, actorId);
    return this.prisma.appConfig.upsert({
      where: { key },
      update: { value },
      create: { key, value },
    });
  }

  /**
   * Mematikan scan gudang sekaligus menyelesaikan antrean yang tersisa:
   * semua unit yang masih 'reserved' untuk sebuah invoice langsung 'keluar'
   * (keputusan Dennis 2026-12-11), supaya tidak ada unit yang tertahan tanpa
   * menu untuk mengeluarkannya. Satu transaksi dengan perubahan saklarnya.
   */
  private async setGudangScan(value: string, actorId: string) {
    if (value !== 'true' && value !== 'false') {
      throw new BadRequestException(`Nilai ${GUDANG_SCAN_KEY} harus 'true' atau 'false'`);
    }
    return this.prisma.$transaction(async (tx) => {
      const row = await tx.appConfig.upsert({
        where: { key: GUDANG_SCAN_KEY },
        update: { value },
        create: { key: GUDANG_SCAN_KEY, value },
      });
      const autoFulfilledUnits =
        value === 'false'
          ? await autoFulfillReservedUnits(tx, { actorId, reason: 'scan_dinonaktifkan' })
          : 0;
      await tx.auditLog.create({
        data: {
          actorUid: actorId,
          action: 'app_config.update',
          target: GUDANG_SCAN_KEY,
          detail: { value, autoFulfilledUnits },
        },
      });
      return { ...row, autoFulfilledUnits };
    });
  }
}
