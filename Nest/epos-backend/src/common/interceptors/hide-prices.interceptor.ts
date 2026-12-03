import { CallHandler, ExecutionContext, Injectable, NestInterceptor, SetMetadata, StreamableFile } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { Prisma } from '@prisma/client';
import { map } from 'rxjs';

/** Semua nama kolom uang di API. Kolom jumlah barang (qty, stock, total unit) TIDAK termasuk.
 * Menambah kolom uang baru = tambahkan namanya di sini. */
export const PRICE_KEYS = new Set([
  'amount', 'basePrice', 'buyPrice', 'buyPriceDipakai', 'buyPriceSnapshot', 'closingBalance', 'cogs',
  'discount', 'discountValue', 'effectivePrice', 'extraPricePerUnit', 'grandTotal', 'hpp', 'lineTotal',
  'maxDiscountCap', 'minPurchase', 'modal', 'modalTersisa', 'omzet', 'omzetTerjual', 'openingBalance',
  'packageCostRef', 'price', 'pricePack', 'pricePackInstaller', 'pricePackReseller', 'priceInstaller',
  'priceReseller', 'priceSingle', 'revenue', 'sellPrice', 'sellPricePack', 'subtotal', 'taxAmount',
  'total', 'totalPaid', 'transportFee', 'unitCost', 'unitPrice', 'untungTerjual',
]);

const keep = (v: unknown) =>
  v === null || typeof v !== 'object' || v instanceof Date || v instanceof StreamableFile ||
  Buffer.isBuffer(v) || Prisma.Decimal.isDecimal(v);

/** Salinan `value` tanpa kolom harga. Baris barang diberi `pendingPrice` supaya klien
 * tetap tahu mana yang "menunggu harga" tanpa melihat harganya. */
export function hidePrices(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(hidePrices);
  if (keep(value)) return value;
  const row = value as Record<string, unknown>;
  const out: Record<string, unknown> = {};
  for (const [key, v] of Object.entries(row)) {
    if (!PRICE_KEYS.has(key)) out[key] = hidePrices(v);
  }
  if ('sellPrice' in row && 'active' in row) {
    // "Menunggu harga": belum aktif dan harga jual (atau harga utuh) belum diisi.
    const packSale = row.trackingMode === 'konversi' || row.trackingMode === 'gabungan';
    out.pendingPrice =
      row.active === false &&
      row.acRole !== 'outdoor' &&
      (!(Number(row.sellPrice) > 0) || (packSale && !(Number(row.sellPricePack) > 0)));
  }
  return out;
}

export const SHOW_PRICES_KEY = 'showPricesToGudang';

/** Endpoint (atau kelas) yang mengirim harga APA ADANYA ke gudang. Keputusan 2026-12-03: gudang sama dengan admin di
 * halaman Produk AC, jadi dipasang di ProductsController dan endpoint stok yang dipakai halaman itu. */
export const ShowPricesToGudang = () => SetMetadata(SHOW_PRICES_KEY, true);

/** Keputusan 2026-11-28: harga hanya untuk admin (kasir & teknisi sesuai kebutuhan kerjanya);
 * GUDANG tidak menerima harga apa pun, KECUALI endpoint bertanda `@ShowPricesToGudang()` (2026-12-03).
 * Satu pintu untuk semua endpoint, termasuk yang baru. */
@Injectable()
export class HidePricesInterceptor implements NestInterceptor {
  constructor(private readonly reflector: Reflector) {}

  intercept(context: ExecutionContext, next: CallHandler) {
    if (context.getType() !== 'http') return next.handle();
    const role = context.switchToHttp().getRequest().user?.role;
    if (role !== 'gudang') return next.handle();
    const shown = this.reflector.getAllAndOverride<boolean | undefined>(SHOW_PRICES_KEY, [
      context.getHandler(),
      context.getClass(),
    ]);
    return shown ? next.handle() : next.handle().pipe(map(hidePrices));
  }
}
