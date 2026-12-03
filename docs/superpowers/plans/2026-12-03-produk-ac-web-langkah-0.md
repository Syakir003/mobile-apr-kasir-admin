# Produk AC Langkah 0 (web): gudang sama dengan admin dan tampilan HP rapi, Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Di halaman Produk AC web, gudang melihat dan melakukan semua yang dilakukan admin (termasuk modal), dan tampilan HP (di bawah 768 px) bebas tiga kejanggalan.

**Architecture:** Backend: penanda metadata `@ShowPricesToGudang()` membuat `HidePricesInterceptor` (global) tidak membuang harga untuk gudang di endpoint tertentu; `PATCH`/`POST /products` gudang lewat jalur admin; Ubah modal dibuka untuk gudang dengan batas hanya batch produk di `StockCostService`. Web: percabangan `isGudang` dibuang dari halaman produk; komponen `Table` memetakan label kartu HP menurut kolom sebenarnya (memperhitungkan `rowSpan`) dan CSS menyembunyikan sel kosong.

**Tech Stack:** NestJS 11 + Jest 30 (backend, `Nest/epos-backend`), Next.js 16 + React 19 + Tailwind v4 (web, `Nest/epos-frontend-web`), harness Chrome CDP untuk uji tampilan.

**Spec:** `docs/superpowers/specs/2026-12-03-produk-ac-flutter-samakan-web-design.md` (bagian 4 dan 5).

---

## Aturan kerja untuk semua task

- Jalankan perintah backend dari `Nest/epos-backend` dan web dari `Nest/epos-frontend-web` (path penuh: `c:/DENNIS/Proyek E-POS/Ayub-EPOS/mobile-apr-kasir-admin-production/Nest/...`).
- Banyak berkas berakhiran baris **CRLF**. Edit multi-baris memakai pembantu Python di Lampiran A (`edit(path, [(lama, baru), ...])`; tiap pola harus cocok TEPAT satu kali, kalau tidak berhenti). Tool Edit biasa hanya aman untuk berkas LF (berkas baru). Skrip Python ditulis dengan tool Write (jangan lewat heredoc: `\\` ikut berubah).
- **Jangan commit atau push** sebelum Dennis memintanya (aturan CLAUDE.md). Setiap task punya "Titik commit" berisi perintah yang dijalankan HANYA bila Dennis sudah meminta commit; pesan commit tanpa baris Co-Authored-By.
- Jangan membuka atau mengubah `.env`. Database uji hanya salinan sementara (`epos_kembali_tmp`).
- Berkas yang tidak boleh ikut commit: `Nest/epos-frontend-web/next.config.ts`, `Nest/epos-backend/prisma/seed-ac-products.ts`, `.codex/`, `docs/superpowers/specs/2026-11-25-offline-teknisi-design.md`. Tambahkan berkas dengan `git add <path>` eksplisit, jangan `git add -A`.

## Peta berkas

| Berkas | Perubahan |
|---|---|
| `Nest/epos-backend/src/common/interceptors/hide-prices.interceptor.ts` | `ShowPricesToGudang`, `SHOW_PRICES_KEY`, interceptor memakai `Reflector` |
| `Nest/epos-backend/src/common/interceptors/hide-prices.interceptor.spec.ts` | helper `run` baru dan tes penanda |
| `Nest/epos-backend/src/products/products.controller.ts` | kelas bertanda, `create`/`update`/`findBatches` untuk gudang |
| `Nest/epos-backend/src/products/products.controller.spec.ts` | ditulis ulang |
| `Nest/epos-backend/src/products/products.service.ts` | hapus `editIdentity` |
| `Nest/epos-backend/src/products/products.edit-identity.spec.ts` | dihapus |
| `Nest/epos-backend/src/stock/stock.controller.ts` | `listCosts`, `setCost`, `stockIn` bertanda; role admin+gudang |
| `Nest/epos-backend/src/stock/stock-cost.service.ts` | opsi `onlyProducts` pada `list` dan `setCost` |
| `Nest/epos-backend/src/stock/stock-cost.service.spec.ts` | tes opsi dan tes endpoint |
| `Nest/epos-frontend-web/src/app/(dashboard)/master/produk/page.tsx` | buang `isGudang`, `hidePrice`, `onFix`, `FixPendingDialog`; rapikan sel harga dan teks Outdoor |
| `Nest/epos-frontend-web/src/app/(dashboard)/master/produk/[id]/page.tsx` | `isAdmin` untuk admin dan gudang |
| `Nest/epos-frontend-web/src/app/(dashboard)/master/produk/[id]/product-detail-client.tsx` | bungkus isi sel Modal |
| `Nest/epos-frontend-web/src/proxy.ts` | hapus aturan `/stock/modal` khusus admin |
| `Nest/epos-frontend-web/src/app/(dashboard)/stock/modal/page.tsx` | komentar |
| `Nest/epos-frontend-web/src/components/ui/table.tsx` | label menurut kolom dengan `rowSpan` |
| `Nest/epos-frontend-web/src/app/globals.css` | sel kosong disembunyikan di kartu HP |
| `Nest/CLAUDE.md` (di-git-ignore) | catat pengecualian harga gudang |

---

## Task 1: Penanda `ShowPricesToGudang` pada penyaring harga

**Files:**
- Modify: `Nest/epos-backend/src/common/interceptors/hide-prices.interceptor.ts`
- Test: `Nest/epos-backend/src/common/interceptors/hide-prices.interceptor.spec.ts`

- [ ] **Step 1: Tulis tes yang gagal.** Ganti baris impor dan helper `run` di awal berkas spec (baris 1 sampai 11) dengan:

```ts
import { Reflector } from '@nestjs/core';
import { Prisma } from '@prisma/client';
import { readFileSync } from 'fs';
import { firstValueFrom, of } from 'rxjs';
import { HidePricesInterceptor, PRICE_KEYS, ShowPricesToGudang, hidePrices } from './hide-prices.interceptor';

class PlainController {
  plain() {}
}
@ShowPricesToGudang()
class OpenController {
  open() {}
}
class MixedController {
  @ShowPricesToGudang()
  open() {}
  closed() {}
}

type Target = { cls: new () => object; handler: string };
const PLAIN: Target = { cls: PlainController, handler: 'plain' };

const run = (role: string, body: unknown, target: Target = PLAIN) => {
  const context = {
    getType: () => 'http',
    getClass: () => target.cls,
    getHandler: () => (target.cls.prototype as Record<string, () => void>)[target.handler],
    switchToHttp: () => ({ getRequest: () => ({ user: { role } }) }),
  };
  return firstValueFrom(
    new HidePricesInterceptor(new Reflector()).intercept(context as never, { handle: () => of(body) }),
  );
};
```

Lalu tambahkan dua tes ini di dalam `describe('HidePricesInterceptor: gudang tidak boleh menerima harga', ...)`, sebelum tes `'admin, kasir, teknisi: apa adanya'`:

```ts
  it('gudang di endpoint (atau kelas) bertanda ShowPricesToGudang: harga apa adanya', async () => {
    await expect(run('gudang', sparepart, { cls: MixedController, handler: 'open' })).resolves.toBe(sparepart);
    await expect(run('gudang', sparepart, { cls: OpenController, handler: 'open' })).resolves.toBe(sparepart);
  });

  it('penanda hanya berlaku di endpoint yang ditandai', async () => {
    const out = (await run('gudang', sparepart, { cls: MixedController, handler: 'closed' })) as Record<string, unknown>;
    expect(out.sellPrice).toBeUndefined();
    expect(out.pendingPrice).toBe(true);
  });
```

- [ ] **Step 2: Jalankan, pastikan gagal.**

Run: `cd "c:/DENNIS/Proyek E-POS/Ayub-EPOS/mobile-apr-kasir-admin-production/Nest/epos-backend" && npx jest src/common/interceptors/hide-prices.interceptor.spec.ts`
Expected: FAIL, galat TypeScript `Module ... has no exported member 'ShowPricesToGudang'`.

- [ ] **Step 3: Implementasi.** Di `hide-prices.interceptor.ts`, ganti baris impor pertama dan kelas `HidePricesInterceptor` (baris 1 dan 48 sampai akhir) dengan berikut. Bagian lain berkas tidak berubah.

Impor (ganti baris 1):

```ts
import { CallHandler, ExecutionContext, Injectable, NestInterceptor, SetMetadata, StreamableFile } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
```

Kelas (ganti dari komentar `/** Keputusan 2026-11-28` sampai akhir berkas):

```ts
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
```

- [ ] **Step 4: Jalankan, pastikan lulus.**

Run: `npx jest src/common/interceptors/hide-prices.interceptor.spec.ts`
Expected: PASS, semua tes (4 lama + 2 baru = 6) hijau.

- [ ] **Step 5: Titik commit (hanya bila Dennis meminta).**

```bash
git add Nest/epos-backend/src/common/interceptors/hide-prices.interceptor.ts Nest/epos-backend/src/common/interceptors/hide-prices.interceptor.spec.ts
git commit -m "feat(harga): penanda ShowPricesToGudang pada penyaring harga"
```

---

## Task 2: ProductsController: gudang sama dengan admin

**Files:**
- Modify: `Nest/epos-backend/src/products/products.controller.ts`
- Modify: `Nest/epos-backend/src/products/products.service.ts` (hapus `editIdentity`)
- Delete: `Nest/epos-backend/src/products/products.edit-identity.spec.ts`
- Test: `Nest/epos-backend/src/products/products.controller.spec.ts` (ditulis ulang)

- [ ] **Step 1: Tulis tes yang gagal.** Ganti SELURUH isi `products.controller.spec.ts` dengan:

```ts
import { ROLES_KEY } from '../auth/decorators/roles.decorator';
import { SHOW_PRICES_KEY } from '../common/interceptors/hide-prices.interceptor';
import { ProductsController } from './products.controller';

// Keputusan 2026-12-03: gudang sama dengan admin di halaman Produk AC (harga, ubah, nonaktifkan).

function setup() {
  const products = {
    create: jest.fn(async (d) => ({ id: 'p1', name: d.name })),
    update: jest.fn(async (id) => ({ id })),
    findBatches: jest.fn(async () => []),
  };
  const notifications = { notifyRoles: jest.fn() };
  const controller = new ProductsController(products as any, notifications as any);
  return { controller, products, notifications };
}

const admin = { sub: 'a1', role: 'admin' } as any;
const gudang = { sub: 'g1', role: 'gudang' } as any;
const kasir = { sub: 'k1', role: 'kasir' } as any;
const dto = { name: 'AC Sharp 1 PK', sellPrice: 4000000, priceInstaller: 1, priceReseller: 2 };

describe('ProductsController: gudang sama dengan admin', () => {
  it('admin & gudang boleh menambah & mengubah; seluruh controller menerima harga untuk gudang', () => {
    expect(Reflect.getMetadata(ROLES_KEY, ProductsController.prototype.create)).toEqual(['admin', 'gudang']);
    expect(Reflect.getMetadata(ROLES_KEY, ProductsController.prototype.update)).toEqual(['admin', 'gudang']);
    expect(Reflect.getMetadata(SHOW_PRICES_KEY, ProductsController)).toBe(true);
  });

  it('gudang: create lewat jalur admin (harga ikut), admin diberi tahu', async () => {
    const { controller, products, notifications } = setup();
    await controller.create({ ...dto, priceSingle: 3000000 }, gudang);
    expect(products.create).toHaveBeenCalledWith({ ...dto, priceSingle: 3000000 }, 'g1');
    expect(notifications.notifyRoles).toHaveBeenCalledWith(['admin'], {
      title: 'Produk Baru dari Gudang',
      body: 'AC Sharp 1 PK ditambahkan oleh gudang.',
      type: 'produk_baru',
    });
  });

  it('admin: apa adanya, tanpa notifikasi', async () => {
    const { controller, products, notifications } = setup();
    await controller.create({ ...dto }, admin);
    expect(products.create).toHaveBeenCalledWith(dto, 'a1');
    expect(notifications.notifyRoles).not.toHaveBeenCalled();
  });

  it('update: gudang dan admin sama-sama lewat update penuh', async () => {
    const { controller, products } = setup();
    await controller.update('p1', { sellPrice: 5000000, active: false }, gudang);
    await controller.update('p1', { sellPrice: 5000000, active: false }, admin);
    expect(products.update).toHaveBeenNthCalledWith(1, 'p1', { sellPrice: 5000000, active: false }, 'g1');
    expect(products.update).toHaveBeenNthCalledWith(2, 'p1', { sellPrice: 5000000, active: false }, 'a1');
  });

  it('findBatches: harga beli untuk admin dan gudang, tidak untuk kasir', async () => {
    const { controller, products } = setup();
    for (const [user, expected] of [[admin, true], [gudang, true], [kasir, false]] as const) {
      products.findBatches.mockClear();
      await controller.findBatches('p1', user, '1');
      expect(products.findBatches).toHaveBeenCalledWith('p1', true, expected);
    }
  });
});
```

- [ ] **Step 2: Jalankan, pastikan gagal.**

Run: `npx jest src/products/products.controller.spec.ts`
Expected: FAIL (`SHOW_PRICES_KEY` metadata `undefined`, `create` tidak dipanggil dengan dto utuh, `findBatches` untuk gudang `false`).

- [ ] **Step 3: Implementasi controller.** Di `products.controller.ts`:

(a) Tambah impor setelah impor `ListStatusQueryDto`:

```ts
import { ShowPricesToGudang } from '../common/interceptors/hide-prices.interceptor';
```

(b) Pasang penanda pada kelas (baris `@Controller('products')`):

```ts
@UseGuards(JwtAuthGuard, RolesGuard)
@ShowPricesToGudang()
@Controller('products')
export class ProductsController {
```

(c) Ganti metode `create` (dari komentar `// Gudang hanya mendaftarkan AC` sampai `}` penutupnya) dengan:

```ts
  // Gudang sama dengan admin (2026-12-03): harga ikut dan produk langsung aktif. Admin tetap dikabari sebagai info.
  @Roles('admin', 'gudang')
  @Post()
  async create(@Body() dto: CreateProductDto, @CurrentUser() user: CurrentUserPayload) {
    const created = await this.products.create(dto, user.sub);
    if (user.role !== 'admin') {
      void this.notifications.notifyRoles(['admin'], {
        title: 'Produk Baru dari Gudang',
        body: `${created.name} ditambahkan oleh gudang.`,
        type: 'produk_baru',
      });
    }
    return created;
  }
```

(d) Ganti `findBatches`: komentar dan pemanggilan menjadi

```ts
    // buyPrice (harga modal) untuk admin dan gudang (2026-12-03). Kasir juga manggil ini dari
    // dialog pilih batch di POS, margin gak boleh bocor ke kasir/teknisi.
    return this.products.findBatches(
      id,
      includePair === '1' || includePair === 'true',
      user.role === 'admin' || user.role === 'gudang',
    );
```

(e) Ganti metode `update` dan komentarnya (dari `// Gudang hanya mengubah identitas barang` sampai akhir kelas) dengan:

```ts
  // Gudang sama dengan admin (2026-12-03): semua isian, harga, dan status.
  @Roles('admin', 'gudang')
  @Patch(':id')
  update(
    @Param('id') id: string,
    @Body() dto: UpdateProductDto,
    @CurrentUser() user: CurrentUserPayload,
  ) {
    return this.products.update(id, dto, user.sub);
  }
}
```

- [ ] **Step 4: Hapus kode mati.** Di `products.service.ts` hapus seluruh blok dari komentar `/** Sama dengan SparepartsService.editIdentity.` sampai `}` penutup metode `editIdentity` (akhir kelas tetap ditutup `}`). Lalu:

Run: `git rm Nest/epos-backend/src/products/products.edit-identity.spec.ts` (dari root repo) dan
`cd Nest/epos-backend && npx tsc --noEmit`
Expected: tanpa galat (bila ada impor tak terpakai di `products.service.ts`, hapus; `BadRequestException` dan `NotFoundException` masih dipakai metode lain).

- [ ] **Step 5: Jalankan, pastikan lulus.**

Run: `npx jest src/products`
Expected: PASS (suite produk lain tetap hijau, `products.controller.spec.ts` 5 tes hijau).

- [ ] **Step 6: Titik commit (hanya bila Dennis meminta).**

```bash
git add Nest/epos-backend/src/products
git commit -m "feat(produk): gudang sama dengan admin di endpoint produk (harga, ubah, buat)"
```

---

## Task 3: Ubah modal untuk gudang (hanya batch produk)

**Files:**
- Modify: `Nest/epos-backend/src/stock/stock-cost.service.ts`
- Modify: `Nest/epos-backend/src/stock/stock.controller.ts`
- Test: `Nest/epos-backend/src/stock/stock-cost.service.spec.ts`

- [ ] **Step 1: Tulis tes yang gagal.** Di `stock-cost.service.spec.ts`:

(a) Ubah baris impor di awal berkas:

```ts
import { BadRequestException, ForbiddenException } from '@nestjs/common';
import { ROLES_KEY } from '../auth/decorators/roles.decorator';
import { SHOW_PRICES_KEY } from '../common/interceptors/hide-prices.interceptor';
import { StockController } from './stock.controller';
import { StockCostService } from './stock-cost.service';
```

(b) Ganti blok `describe('Endpoint modal', ...)` (3 baris isi tes) dengan:

```ts
describe('Endpoint modal', () => {
  it('admin dan gudang (gudang hanya produk, ditegakkan di service); harga tidak dibuang untuk gudang', () => {
    expect(Reflect.getMetadata(ROLES_KEY, StockController)).toEqual(['admin', 'gudang']);
    for (const handler of [
      StockController.prototype.listCosts,
      StockController.prototype.setCost,
      StockController.prototype.stockIn,
    ]) {
      expect(Reflect.getMetadata(ROLES_KEY, handler)).toBeUndefined();
      expect(Reflect.getMetadata(SHOW_PRICES_KEY, handler)).toBe(true);
    }
  });
});

describe('StockCostService: batas gudang (onlyProducts)', () => {
  it('list: sparepart tidak ikut, produk tetap', async () => {
    const { service } = fakeDb({
      sparepart: [{ id: 'sp', name: 'Pipa', unit: 'm', sellPrice: 1, batchTracked: true }],
      product: [ac],
      itemCost: [cost('s1', null, { kind: 'sparepart', refId: 'sp' }), cost('p1', null)],
    });
    const rows = await service.list({ filter: 'pending' }, { onlyProducts: true });
    expect(rows.map((r) => [r.kind, r.name])).toEqual([['product', 'AC Sharp']]);
  });

  it('list tanpa opsi: produk dan sparepart sama-sama ikut (perilaku admin tidak berubah)', async () => {
    const { service } = fakeDb({
      sparepart: [{ id: 'sp', name: 'Pipa', unit: 'm', sellPrice: 1, batchTracked: true }],
      product: [ac],
      itemCost: [cost('s1', null, { kind: 'sparepart', refId: 'sp' }), cost('p1', null)],
    });
    const rows = await service.list({ filter: 'pending' });
    expect(rows.map((r) => r.kind).sort()).toEqual(['product', 'sparepart']);
  });

  it('setCost: batch sparepart ditolak (403), tidak ada perubahan', async () => {
    const { service, data } = fakeDb({
      sparepart: [{ id: 'sp', name: 'Pipa', sellPrice: 100000, batchTracked: true }],
      itemCost: [cost('s1', null, { kind: 'sparepart', refId: 'sp' })],
    });
    await expect(service.setCost('s1', { buyPrice: 5000 }, 'g1', { onlyProducts: true })).rejects.toThrow(
      ForbiddenException,
    );
    expect(data.itemCost[0].buyPrice).toBeNull();
  });

  it('setCost: batch produk lolos dan tersimpan', async () => {
    const { service, data } = fakeDb({ product: [ac], itemCost: [cost('c1', null)] });
    const result = await service.setCost('c1', { buyPrice: 3000000 }, 'g1', { onlyProducts: true });
    expect(result).toMatchObject({ status: 'ok' });
    expect(data.itemCost[0].buyPrice).toBe(3000000);
  });
});
```

- [ ] **Step 2: Jalankan, pastikan gagal.**

Run: `npx jest src/stock/stock-cost.service.spec.ts`
Expected: FAIL (galat tipe: `list`/`setCost` belum menerima argumen opsi; metadata `StockController` salah).

- [ ] **Step 3: Implementasi service.** Di `stock-cost.service.ts`:

(a) Impor: `import { BadRequestException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';`

(b) Setelah `const SALE_REASONS = ...` tambahkan:

```ts
/** Gudang hanya mengurus modal produk AC (keputusan 2026-12-03); sparepart tetap admin saja. */
export interface CostScope {
  onlyProducts?: boolean;
}
```

(c) Tanda tangan dan `where` pada `list`:

```ts
  async list(query: CostListQueryDto, scope: CostScope = {}): Promise<CostRow[]> {
```

dan di dalam `findMany` pertama pada `itemCost`, ubah `where` menjadi:

```ts
      where: {
        ...(query.filter === 'all' ? {} : { buyPrice: null }),
        ...(query.refId ? { refId: query.refId } : {}),
        ...(scope.onlyProducts ? { kind: 'product' } : {}),
        NOT: { kind: 'product', refId: { in: outdoorIds } },
      },
```

(d) Tanda tangan `setCost` dan pemeriksaan:

```ts
  async setCost(itemCostId: string, dto: SetCostDto, actorId: string, scope: CostScope = {}) {
```

dan tepat setelah baris `if (!target) throw new NotFoundException('Batch tidak ditemukan');` tambahkan:

```ts
        if (scope.onlyProducts && target.kind !== 'product') {
          throw new ForbiddenException('Gudang hanya boleh mengisi modal produk AC');
        }
```

- [ ] **Step 4: Implementasi controller.** Di `stock.controller.ts`:

(a) Impor: `import { ShowPricesToGudang } from '../common/interceptors/hide-prices.interceptor';` setelah impor `RolesGuard`.

(b) Ganti dari komentar `// Harga modal: admin saja` sampai baris `async stockIn(@Body() dto: StockInDto, @CurrentUser() user: CurrentUserPayload) {` (keduanya inklusif) dengan kode di bawah. Badan `stockIn` sesudahnya (pemanggilan service dan notifikasi "Modal Belum Diisi") TIDAK diubah:

```ts
  // Harga modal: admin dan gudang (2026-12-03). Gudang hanya melihat dan mengubah batch PRODUK AC
  // (ditegakkan di StockCostService lewat onlyProducts). Role mengikuti @Roles kelas.
  @ShowPricesToGudang()
  @Get('costs')
  listCosts(@Query() query: CostListQueryDto, @CurrentUser() user: CurrentUserPayload) {
    return this.costs.list(query, { onlyProducts: user.role === 'gudang' });
  }

  @ShowPricesToGudang()
  @Put('batches/:itemCostId/cost')
  setCost(
    @Param('itemCostId') itemCostId: string,
    @Body() dto: SetCostDto,
    @CurrentUser() user: CurrentUserPayload,
  ) {
    return this.costs.setCost(itemCostId, dto, user.sub, { onlyProducts: user.role === 'gudang' });
  }

  // Barang masuk menyertakan modal (dan peringatan "jual di bawah modal") untuk gudang juga.
  @ShowPricesToGudang()
  @Post('in')
  async stockIn(@Body() dto: StockInDto, @CurrentUser() user: CurrentUserPayload) {
```

Badan `stockIn` (pemanggilan service dan notifikasi "Modal Belum Diisi") tidak berubah.

- [ ] **Step 5: Jalankan, pastikan lulus.**

Run: `npx jest src/stock`
Expected: PASS. (Tes "Endpoint modal" lama yang menuntut `['admin']` sudah diganti di Step 1.)

- [ ] **Step 6: Titik commit (hanya bila Dennis meminta).**

```bash
git add Nest/epos-backend/src/stock
git commit -m "feat(modal): gudang boleh melihat dan mengubah modal batch produk AC"
```

---

## Task 4: Verifikasi penuh backend

- [ ] **Step 1: Typecheck.** Run: `cd Nest/epos-backend && npx tsc --noEmit` Expected: tanpa keluaran.
- [ ] **Step 2: Seluruh tes.** Run: `npx jest` Expected: semua suite lulus (sebelumnya 844 tes; jumlah berubah karena tes produk ditulis ulang dan spec `editIdentity` produk dihapus; catat angka barunya).
- [ ] **Step 3: Build.** Run: `npm run build` Expected: selesai tanpa galat. (Perlu karena server uji browser menjalankan `dist/src/main.js`.)
- [ ] **Step 4: Pastikan tidak ada pemakai `editIdentity` produk.** Run: `grep -rn "editIdentity" src --include=*.ts | grep -v spareparts` Expected: tanpa keluaran.

---

## Task 5: Web: halaman Produk AC, gudang sama dengan admin

**Files:**
- Modify: `Nest/epos-frontend-web/src/app/(dashboard)/master/produk/page.tsx`

Berkas ini CRLF: pakai pembantu Lampiran A. Tulis skrip `edit_produk_gudang.py` (tool Write) berisi pasangan di bawah, jalankan sekali. Semua pola harus cocok tepat satu kali.

- [ ] **Step 1: Tulis skrip.** `P` = path penuh `page.tsx`. Pasangan `(lama, baru)`:

```python
EDITS = [
# E1 peran
("""export default function ProdukPage() {
  // Gudang boleh menambah (harga Ritel saja); ubah & hapus admin saja.
  const role = useRole();
  const isAdmin = role === 'admin';
  const isGudang = role === 'gudang';
""",
"""export default function ProdukPage() {
  // Gudang punya hak yang sama dengan admin di halaman ini (keputusan 2026-12-03).
  const role = useRole();
  const isAdmin = role === 'admin' || role === 'gudang';
"""),
# E2 state dialog gudang
("  const [fixing, setFixing] = React.useState<Product | null>(null);\n", ""),
# E3 skema form
("""  const form = useForm<ProductFormValues>({
    // Gudang boleh mengosongkan harga jual (disimpan "menunggu harga").
    resolver: zodResolver(
      isGudang
        ? productSchema.extend({
            sellPrice: z.string().refine((v) => v.trim() === '' || !Number.isNaN(Number(v)), 'Harus berupa angka'),
          })
        : productSchema,
    ),
    defaultValues: emptyValues,
  });
""",
"""  const form = useForm<ProductFormValues>({
    resolver: zodResolver(productSchema),
    defaultValues: emptyValues,
  });
"""),
# E4 modal stok awal (paket dan tunggal)
("""          outdoorRefId: outdoorId,
          ...(isGudang ? {} : { buyPrice: Number(initialStock.buyPrice) }),
""",
"""          outdoorRefId: outdoorId,
          buyPrice: Number(initialStock.buyPrice),
"""),
("""          qty: initialIndoorQty,
          ...(isGudang ? {} : { buyPrice: Number(initialStock.buyPrice) }),
""",
"""          qty: initialIndoorQty,
          buyPrice: Number(initialStock.buyPrice),
"""),
# E5 validasi modal
("    if (!isGudang && initialTotalQty > 0 && !(Number(initialStock.buyPrice) > 0)) {\n",
 "    if (initialTotalQty > 0 && !(Number(initialStock.buyPrice) > 0)) {\n"),
# E6 tombol Tambah
("          {(isAdmin || isGudang) && (\n            <Button onClick={openCreate}>",
 "          {isAdmin && (\n            <Button onClick={openCreate}>"),
# E7 props tabel
("""        onDeactivate={setDeactivating}
        onFix={isGudang ? setFixing : undefined}
        hidePrice={isGudang}
""",
"""        onDeactivate={setDeactivating}
"""),
# E8 isian harga jual: buka bungkus
("""              {!isGudang && (
                <FormField
                  control={form.control}
                  name="sellPrice"
""",
"""              <FormField
                  control={form.control}
                  name="sellPrice"
"""),
("""                />
              )}
              {/* Harga per tipe pembeli (2026-10-13)""",
"""                />
              {/* Harga per tipe pembeli (2026-10-13)"""),
# E9 petunjuk tarif dan kotak Installer/Reseller
("""              {isGudang ? (
                <p className="text-sm text-muted-foreground">
                  Harga diisi admin. Barang belum bisa dijual sampai admin mengisinya.
                </p>
              ) : (
                <p className="-mb-2 text-xs text-muted-foreground">
                  Harga khusus untuk pembeli bertipe Installer atau Reseller. Kosongkan kalau tidak ada - kasir
                  lalu mengisi harganya sendiri saat checkout.
                </p>
              )}
              {!isGudang && (
              <div className="grid grid-cols-2 gap-4">
""",
"""              <p className="-mb-2 text-xs text-muted-foreground">
                Harga khusus untuk pembeli bertipe Installer atau Reseller. Kosongkan kalau tidak ada - kasir
                lalu mengisi harganya sendiri saat checkout.
              </p>
              <div className="grid grid-cols-2 gap-4">
"""),
("""              </div>
              )}
              {/* Harga satuan (opsional): Indoor yang berpasangan""",
"""              </div>
              {/* Harga satuan (opsional): Indoor yang berpasangan"""),
# E10 harga satuan
("""              {!isGudang &&
                ((!editing && mode === 'split') ||
                  editing?.pairedProductId ||
                  (pairPick && roleDraft !== 'outdoor') ||
                  editingIsPairTarget) && (
""",
"""              {((!editing && mode === 'split') ||
                  editing?.pairedProductId ||
                  (pairPick && roleDraft !== 'outdoor') ||
                  editingIsPairTarget) && (
"""),
# E11 harga Outdoor satuan
("""                      {!isGudang && (
                        <>
                        <Label htmlFor="outdoor-single-price">Harga Outdoor Satuan - Ritel (opsional)</Label>
                        <CurrencyInput
                          id="outdoor-single-price"
                          placeholder="Belum diisi"
                          value={outdoorDraft.priceSingle}
                          onChange={(v) => setOutdoorDraft((prev) => ({ ...prev, priceSingle: v }))}
                        />
                        </>
                      )}
""",
"""                      <Label htmlFor="outdoor-single-price">Harga Outdoor Satuan - Ritel (opsional)</Label>
                      <CurrencyInput
                        id="outdoor-single-price"
                        placeholder="Belum diisi"
                        value={outdoorDraft.priceSingle}
                        onChange={(v) => setOutdoorDraft((prev) => ({ ...prev, priceSingle: v }))}
                      />
"""),
# E12 isian modal stok awal
("                  {!isGudang && initialTotalQty > 0 && (\n",
 "                  {initialTotalQty > 0 && (\n"),
# E13 dialog khusus gudang dan impornya
("""      {fixing && (
        <FixPendingDialog
          path={`/products/${fixing.id}`}
          item={{ name: fixing.name, category: fixing.category }}
          onClose={() => setFixing(null)}
          onSaved={() => queryClient.invalidateQueries({ queryKey: ['products'] })}
        />
      )}

""", ""),
("import { FixPendingDialog } from '@/components/fix-pending-dialog';\n", ""),
# E14 tabel: props, kolom harga, tombol gudang, colSpan, teks Outdoor, impor tak terpakai
("""  onRowClick,
  onFix,
  hidePrice,
}: {
  /** Gudang tidak melihat harga (server juga tidak mengirimnya). */
  hidePrice?: boolean;
  /** Diisi untuk gudang: tombol "Edit" (nama & kategori). */
  onFix?: (p: Product) => void;
  isAdmin: boolean;
""",
"""  onRowClick,
}: {
  isAdmin: boolean;
"""),
("            {!hidePrice && <TableHead>Harga Jual</TableHead>}\n",
 "            <TableHead>Harga Jual</TableHead>\n"),
("""                  {!hidePrice && (
                    <TableCell>
                      {formatRupiah(p.sellPrice)}
                      {(p.priceInstaller !== null || p.priceReseller !== null) && (
                        <p className="whitespace-nowrap text-xs text-muted-foreground">
                          {[
                            p.priceInstaller !== null && `Installer ${formatRupiah(p.priceInstaller)}`,
                            p.priceReseller !== null && `Reseller ${formatRupiah(p.priceReseller)}`,
                          ]
                            .filter(Boolean)
                            .join(' • ')}
                        </p>
                      )}
                    </TableCell>
                  )}
""",
"""                  <TableCell>
                    {formatRupiah(p.sellPrice)}
                    {(p.priceInstaller !== null || p.priceReseller !== null) && (
                      <p className="whitespace-nowrap text-xs text-muted-foreground">
                        {[
                          p.priceInstaller !== null && `Installer ${formatRupiah(p.priceInstaller)}`,
                          p.priceReseller !== null && `Reseller ${formatRupiah(p.priceReseller)}`,
                        ]
                          .filter(Boolean)
                          .join(' • ')}
                      </p>
                    )}
                  </TableCell>
"""),
("""                      {onFix && (
                        <Button variant="ghost" size="icon" title="Koreksi stok" asChild>
                          <Link href={`/stock/opname?produk=${p.id}`} onClick={(e) => e.stopPropagation()}>
                            <ClipboardCheck className="size-4" />
                          </Link>
                        </Button>
                      )}
                      {onFix && (
                        <Button
                          variant="ghost"
                          size="icon"
                          title="Edit"
                          onClick={(e) => {
                            e.stopPropagation();
                            onFix(p);
                          }}
                        >
                          <Pencil className="size-4" />
                        </Button>
                      )}
""", ""),
("                    <TableCell colSpan={hidePrice ? 4 : 5}>\n",
 "                    <TableCell colSpan={5}>\n"),
("                              {!hidePrice && ` • ${formatRupiah(outdoor.sellPrice)}`}\n",
 "                              {` • ${formatRupiah(outdoor.sellPrice)}`}\n"),
("import { ClipboardCheck, Boxes,", "import { Boxes,"),
("import Link from 'next/link';\n", ""),
]
```

- [ ] **Step 2: Jalankan skrip.** Run: `python edit_produk_gudang.py` (di folder yang memuat `edit_helper.py`). Expected: `OK`. Bila ada pola gagal (`GAGAL ... cocok N kali`), berhenti, baca bagian itu di berkas, perbaiki pola, ulangi dari awal (skrip menulis berkas hanya bila semua pola cocok).

- [ ] **Step 3: Periksa sisa.**

Run: `grep -nE "isGudang|hidePrice|onFix|FixPendingDialog|ClipboardCheck|fixing" "src/app/(dashboard)/master/produk/page.tsx"`
Expected: tanpa keluaran.

- [ ] **Step 4: Typecheck dan lint.**

Run: `cd Nest/epos-frontend-web && npx tsc --noEmit && npx eslint "src/app/(dashboard)/master/produk"`
Expected: tanpa galat. Bila eslint melaporkan impor tak terpakai lain (mis. `z`), hapus yang dilaporkan saja.

- [ ] **Step 5: Titik commit (hanya bila Dennis meminta).**

```bash
git add "Nest/epos-frontend-web/src/app/(dashboard)/master/produk/page.tsx"
git commit -m "feat(web): gudang sama dengan admin di daftar Produk AC"
```

---

## Task 6: Web: halaman detail, proxy, komentar

**Files:**
- Modify: `Nest/epos-frontend-web/src/app/(dashboard)/master/produk/[id]/page.tsx`
- Modify: `Nest/epos-frontend-web/src/proxy.ts`
- Modify: `Nest/epos-frontend-web/src/app/(dashboard)/stock/modal/page.tsx`

- [ ] **Step 1: Halaman detail.** Di `[id]/page.tsx` ganti baris `return` menjadi:

```tsx
  // Gudang sama dengan admin di halaman produk (keputusan 2026-12-03).
  const canManage = user.role === 'admin' || user.role === 'gudang';
  return <ProductDetailClient productId={id} isAdmin={canManage} />;
```

(`product-detail-client.tsx` tidak berubah: prop `isAdmin` kini true untuk gudang, jadi modal, Ubah modal, dan isian modal pada Barang Masuk muncul.)

- [ ] **Step 2: Proxy.** Di `proxy.ts` hapus dua baris aturan `/stock/modal` dan komentarnya (aturan `/stock` untuk `admin` dan `gudang` di bawahnya sudah mencakup):

```ts
  // Harga modal admin saja — harus di atas '/stock' (match pertama menang).
  { prefix: '/stock/modal', roles: ['admin'] },
```

Gunakan pembantu Lampiran A bila berkas CRLF (`edit(P, [(teks_dua_baris_di_atas + "\n", "")])`).

- [ ] **Step 3: Komentar Modal Barang.** Di `stock/modal/page.tsx` ganti komentar di atas `function ModalBarang()`:

```tsx
// Admin dan gudang (lihat proxy.ts & StockController): harga modal batch yang belum diisi, dan koreksi yang salah
// ketik. Gudang hanya mendapat batch produk AC (disaring server di StockCostService).
```

- [ ] **Step 4: Typecheck dan lint.** Run: `npx tsc --noEmit && npx eslint "src/app/(dashboard)/master/produk" src/proxy.ts "src/app/(dashboard)/stock/modal"` Expected: tanpa galat.

- [ ] **Step 5: Titik commit (hanya bila Dennis meminta).**

```bash
git add "Nest/epos-frontend-web/src/app/(dashboard)/master/produk/[id]/page.tsx" Nest/epos-frontend-web/src/proxy.ts "Nest/epos-frontend-web/src/app/(dashboard)/stock/modal/page.tsx"
git commit -m "feat(web): detail produk dan Modal Barang terbuka untuk gudang"
```

---

## Task 7: Web: label kartu HP menurut kolom, sel kosong disembunyikan

**Files:**
- Modify: `Nest/epos-frontend-web/src/components/ui/table.tsx`
- Modify: `Nest/epos-frontend-web/src/app/globals.css`

- [ ] **Step 1: `table.tsx`.** Ganti fungsi `apply` di dalam `React.useEffect` (dari `const apply = () => {` sampai `};` penutupnya) dengan:

```tsx
    const apply = () => {
      const heads = Array.from(table.querySelectorAll('thead th')).map(
        (th) => th.textContent?.trim() ?? '',
      );
      // held[c] = berapa baris lagi kolom c masih ditempati sel rowSpan dari baris di atasnya. Tanpa ini, baris
      // yang selnya "hilang" karena rowSpan memetakan label menurut urutan sel, bukan menurut kolom sebenarnya.
      let held: number[] = [];
      table.querySelectorAll('tbody tr').forEach((tr) => {
        const nextHeld = Array.from(held, (n) => Math.max(0, (n ?? 0) - 1));
        let col = 0;
        Array.from(tr.children).forEach((cell) => {
          while ((held[col] ?? 0) > 0) col += 1;
          const { colSpan, rowSpan } = cell as HTMLTableCellElement;
          const label = heads[col];
          if (cell.getAttribute('colspan') || !label) cell.removeAttribute('data-label');
          else if (cell.getAttribute('data-label') !== label) cell.setAttribute('data-label', label);
          if (rowSpan > 1) for (let c = col; c < col + colSpan; c += 1) nextHeld[c] = rowSpan - 1;
          col += colSpan;
        });
        held = nextHeld;
      });
    };
```

Perbarui juga komentar KDoc di atas `Table`: tambahkan kalimat "Label dipetakan menurut kolom sebenarnya, jadi sel rowSpan tidak menggeser label baris berikutnya."

- [ ] **Step 2: `globals.css`.** Di dalam blok `@media screen and (max-width: 767px)`, tepat setelah aturan `tbody td[colspan] { ... }`, tambahkan:

```css
  /* Sel kosong (tanpa teks dan tanpa elemen anak) tidak ditampilkan di kartu: labelnya saja tidak ada gunanya dibaca. */
  [data-slot="table-container"]:not([data-keep-table]) tbody td:empty {
    display: none;
  }
```

- [ ] **Step 3: Lint dan typecheck.** Run: `npx tsc --noEmit && npx eslint src/components/ui/table.tsx` Expected: tanpa galat.

- [ ] **Step 4: Titik commit (hanya bila Dennis meminta).**

```bash
git add Nest/epos-frontend-web/src/components/ui/table.tsx Nest/epos-frontend-web/src/app/globals.css
git commit -m "fix(web): label kartu HP menurut kolom (rowSpan) dan sel kosong disembunyikan"
```

---

## Task 8: Web: sel Harga Jual dan teks Outdoor di daftar

**Files:**
- Modify: `Nest/epos-frontend-web/src/app/(dashboard)/master/produk/page.tsx`

Teks "lama" di bawah adalah hasil Task 5.

- [ ] **Step 1: Skrip `edit_produk_hp.py`** (tool Write, pembantu Lampiran A):

```python
EDITS = [
# Harga Jual: satu elemen, harga di baris sendiri
("""                  <TableCell>
                    {formatRupiah(p.sellPrice)}
                    {(p.priceInstaller !== null || p.priceReseller !== null) && (
                      <p className="whitespace-nowrap text-xs text-muted-foreground">
                        {[
                          p.priceInstaller !== null && `Installer ${formatRupiah(p.priceInstaller)}`,
                          p.priceReseller !== null && `Reseller ${formatRupiah(p.priceReseller)}`,
                        ]
                          .filter(Boolean)
                          .join(' • ')}
                      </p>
                    )}
                  </TableCell>
""",
"""                  <TableCell>
                    {/* Satu elemen: di kartu HP isi sel jadi item flex, dan teks harga yang lepas ikut menyusut
                        sampai patah di tengah angka. */}
                    <div>
                      {formatRupiah(p.sellPrice)}
                      {(p.priceInstaller !== null || p.priceReseller !== null) && (
                        <p className="whitespace-nowrap text-xs text-muted-foreground">
                          {[
                            p.priceInstaller !== null && `Installer ${formatRupiah(p.priceInstaller)}`,
                            p.priceReseller !== null && `Reseller ${formatRupiah(p.priceReseller)}`,
                          ]
                            .filter(Boolean)
                            .join(' • ')}
                        </p>
                      )}
                    </div>
                  </TableCell>
"""),
# Blok Outdoor: hanya bagian yang ada
("""                            <span className="text-muted-foreground">
                              {' '}
                              • {[outdoor.brand, outdoor.type].filter(Boolean).join(' • ') || '-'} •{' '}
                              {outdoor.stock > 0 ? `${outdoor.stock} unit` : 'Belum ada stok'}
                              {` • ${formatRupiah(outdoor.sellPrice)}`}
                            </span>
""",
"""                            <span className="text-muted-foreground">
                              {' • '}
                              {[
                                [outdoor.brand, outdoor.type].filter(Boolean).join(' • '),
                                outdoor.stock > 0 ? `${outdoor.stock} unit` : 'Belum ada stok',
                                formatRupiah(outdoor.sellPrice),
                              ]
                                .filter(Boolean)
                                .join(' • ')}
                            </span>
"""),
]
```

- [ ] **Step 2: Jalankan.** Run: `python edit_produk_hp.py` Expected: `OK`.
- [ ] **Step 3: Lint.** Run: `npx tsc --noEmit && npx eslint "src/app/(dashboard)/master/produk"` Expected: tanpa galat.
- [ ] **Step 4: Titik commit (hanya bila Dennis meminta).**

```bash
git add "Nest/epos-frontend-web/src/app/(dashboard)/master/produk/page.tsx"
git commit -m "fix(web): harga jual satu baris dan teks Outdoor rapi di HP"
```

---

## Task 9: Web: sel Modal di halaman detail

**Files:**
- Modify: `Nest/epos-frontend-web/src/app/(dashboard)/master/produk/[id]/product-detail-client.tsx`

- [ ] **Step 1: Skrip `edit_produk_detail.py`:**

```python
EDITS = [
("""                              <TableCell className="align-top" rowSpan={group.length}>
                                {!isAdmin || (isPackageGroup && !group.some((x) => x.unitRole === 'indoor'))
""",
"""                              <TableCell className="align-top" rowSpan={group.length}>
                                <div>
                                {!isAdmin || (isPackageGroup && !group.some((x) => x.unitRole === 'indoor'))
"""),
("""                                      {modalBatch.buyPrice === null ? 'Isi modal' : 'Ubah modal'}
                                    </Link>
                                  )}
                              </TableCell>
""",
"""                                      {modalBatch.buyPrice === null ? 'Isi modal' : 'Ubah modal'}
                                    </Link>
                                  )}
                                </div>
                              </TableCell>
"""),
]
```

- [ ] **Step 2: Jalankan dan lint.** Run: `python edit_produk_detail.py && npx tsc --noEmit && npx eslint "src/app/(dashboard)/master/produk"` Expected: `OK` dan tanpa galat.
- [ ] **Step 3: Titik commit (hanya bila Dennis meminta).**

```bash
git add "Nest/epos-frontend-web/src/app/(dashboard)/master/produk/[id]/product-detail-client.tsx"
git commit -m "fix(web): sel Modal di detail produk tidak patah di HP"
```

---

## Task 10: Verifikasi di browser (admin dan gudang, 390 px dan 1280 px)

Memakai lab sementara di scratchpad (`kembali-verify`): `lab.cjs` (database `epos_kembali_tmp`), `servers.cjs` (backend :3199 dari `dist/src/main.js` dan web dev :3198), `shots-web-produk.cjs` (mengisi 31 produk contoh termasuk dua paket Split, lalu tangkapan layar), dan `verify-produk-web.cjs` di bawah.

- [ ] **Step 1: Siapkan lab.** Run (dari folder scratchpad `kembali-verify`):

```bash
rm -f ready.flag && node lab.cjs db-buat
node servers.cjs   # jalankan di latar belakang; tunggu berkas ready.flag muncul
node shots-web-produk.cjs admin   # mengisi data contoh sekali dan mengambil gambar admin
```

Expected: `data contoh dibuat: 31 produk`, lalu `selesai: admin`.

- [ ] **Step 2: Tulis `verify-produk-web.cjs`** (tool Write) dengan pola yang sama seperti `verify-hapus.cjs` (helper `ok`, `call`, `mclick`, `q`, harness `h.start`). Kerangka dan pengecekannya:

```js
// node verify-produk-web.cjs  (server sementara hidup, data contoh sudah ada)
const fs = require('fs');
const path = require('path');
const E = require('./env.cjs');
const h = require('C:/DENNIS/Foto/ac/sumber-panduan-admin/harness.cjs');
const sleep = h.sleep;
const results = [];
const ok = (name, cond, detail = '') => { results.push({ name, ok: !!cond, detail }); console.log((cond ? 'PASS ' : 'FAIL ') + name + (detail ? '  -> ' + detail : '')); };
const API = 'http://localhost:3199';
async function call(method, url, token, body) {
  const res = await fetch(API + url, { method, headers: { ...(token ? { authorization: `Bearer ${token}` } : {}), ...(body ? { 'content-type': 'application/json' } : {}) }, body: body ? JSON.stringify(body) : undefined });
  const text = await res.text();
  const json = text ? JSON.parse(text) : null;
  return { status: res.status, json };
}
const login = async (email, password) => (await call('POST', '/auth/login', null, { email, password })).json.accessToken;

async function backend() {
  const admin = await login('admin@toko.local', 'admin12345');
  const gudang = await login('kasir@toko.local', 'kasir12345'); // role gudang di lab
  const list = (await call('GET', '/products?status=all', gudang)).json;
  const split = list.find((p) => p.name.startsWith('Daikin FTKQ25'));
  ok('API gudang: GET /products memuat sellPrice dan tarif', split && split.sellPrice !== undefined && split.priceInstaller !== undefined, JSON.stringify({ s: split && split.sellPrice, i: split && split.priceInstaller }));
  const batches = (await call('GET', `/products/${split.id}/batches?includePair=1`, gudang)).json;
  ok('API gudang: batch menyertakan buyPrice', batches.some((b) => b.buyPrice !== null && b.buyPrice !== undefined));
  // Sparepart per gulungan dengan satu batch, untuk membuktikan Sparepart tetap tertutup bagi gudang.
  const spare = (await call('POST', '/spareparts', admin, { name: 'Pipa Uji ' + Date.now(), unit: 'meter', sellPrice: 5000, stock: 0, trackingMode: 'gulungan' })).json;
  await call('POST', '/stock/in', admin, { kind: 'sparepart', refId: spare.id, rolls: [{ length: 30 }], note: 'Stok awal' });
  const sp = (await call('GET', '/spareparts?status=all', gudang)).json;
  ok('API gudang: Sparepart tetap TANPA harga', sp.length > 0 && sp.every((s) => s.sellPrice === undefined));
  const created = await call('POST', '/products', gudang, { name: 'AC Gudang Uji ' + Date.now(), sellPrice: 3500000, acRole: 'indoor' });
  ok('API gudang: buat produk berharga langsung aktif', created.status === 201 && created.json.active === true && Number(created.json.sellPrice) === 3500000, JSON.stringify(created.json).slice(0, 160));
  const patched = await call('PATCH', `/products/${created.json.id}`, gudang, { sellPrice: 3600000, active: false });
  const after = (await call('GET', `/products/${created.json.id}`, admin)).json;
  ok('API gudang: PATCH ubah harga dan nonaktifkan tersimpan', patched.status === 200 && Number(after.sellPrice) === 3600000 && after.active === false);
  const costs = (await call('GET', '/stock/costs?filter=all', gudang)).json;
  ok('API gudang: daftar modal hanya produk', costs.length > 0 && costs.every((c) => c.kind === 'product'), costs.map((c) => c.kind).join(','));
  const spBatch = (await E.sql(`SELECT id FROM item_costs WHERE kind='sparepart' AND ref_id='${spare.id}' LIMIT 1`)).rows[0];
  ok('data uji: batch sparepart ada', !!spBatch);
  const put = await call('PUT', `/stock/batches/${spBatch.id}/cost`, gudang, { buyPrice: 100 });
  ok('API gudang: ubah modal sparepart ditolak 403', put.status === 403, 'status ' + put.status);
  const prodBatch = (await E.sql(`SELECT id FROM item_costs WHERE kind='product' AND buy_price IS NOT NULL AND buy_price > 0 LIMIT 1`)).rows[0];
  const putOk = await call('PUT', `/stock/batches/${prodBatch.id}/cost`, gudang, { buyPrice: 1234567, confirmOverride: true });
  ok('API gudang: ubah modal produk 200', putOk.status === 200 && putOk.json.status === 'ok', JSON.stringify(putOk.json).slice(0, 120));
  const kasirBatches = await call('GET', `/products/${split.id}/batches?includePair=1`, admin); // pembanding admin
  ok('API admin: batch menyertakan buyPrice (pembanding)', kasirBatches.json.some((b) => b.buyPrice !== null && b.buyPrice !== undefined));
}

async function ui(api, role, email, pass) {
  const q = (js) => api.ev(js);
  await api.viewport(390, 2600, 2, true);
  await api.goto('/login', 'Masuk', 600).catch(() => {});
  await q(`fetch('/api/auth/login',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({email:${JSON.stringify(email)},password:${JSON.stringify(pass)}})}).then(r=>r.status)`);
  await api.goto('/master/produk', 'Daftar Produk AC', 1800);
  // Harga Jual satu baris: pada baris yang punya tarif, teks harga hanya menempati satu baris visual.
  const oneLine = await q(`(()=>{ const td=[...document.querySelectorAll('main tbody td[data-label="Harga Jual"]')].find(t=>t.innerText.includes('Installer')); if(!td) return 'tidak ada baris bertarif'; const w=document.createTreeWalker(td, NodeFilter.SHOW_TEXT); let n; while((n=w.nextNode())){ if(/^Rp\\s?[\\d.]+$/.test(n.textContent.trim())){ const r=document.createRange(); r.selectNodeContents(n); return r.getClientRects().length; } } return 'teks harga tidak ditemukan'; })()`);
  ok(`${role} HP: Harga Jual bertarif tampil satu baris`, oneLine === 1, String(oneLine));
  ok(`${role}: kolom Harga Jual tampil di tiap kartu`, await q(`document.querySelectorAll('main tbody td[data-label="Harga Jual"]').length`) > 5);
  ok(`${role}: tombol Edit dan Nonaktifkan ada, Koreksi stok tidak`, await q(`!!document.querySelector('main tbody button[title="Edit"]') && !!document.querySelector('main tbody button[title="Nonaktifkan"]') && !document.querySelector('main tbody a[href*="/stock/opname?produk="]')`));
  // Outdoor dibuka
  await q(`(()=>{const b=[...document.querySelectorAll('main button')].find(x=>x.innerText.trim().startsWith('Outdoor:')); if(b) b.click(); return !!b;})()`);
  await sleep(600);
  const outdoorRow = await q(`(()=>{ const tr=[...document.querySelectorAll('main tbody tr')].find(r=>r.innerText.includes('Lihat batch')); if(!tr) return null; const emptyTd=[...tr.children].filter(td=>td.textContent.trim()===''&&td.children.length===0); return { emptyHidden: emptyTd.every(td=>getComputedStyle(td).display==='none'), text: tr.innerText.replace(/\\s+/g,' ') }; })()`);
  ok(`${role} HP: sel kosong baris Outdoor tersembunyi`, outdoorRow && outdoorRow.emptyHidden, JSON.stringify(outdoorRow));
  ok(`${role} HP: teks Outdoor tanpa "- •"`, outdoorRow && !/ - •/.test(outdoorRow.text) && !/• -/.test(outdoorRow.text), outdoorRow && outdoorRow.text);
  await api.shot(path.join(__dirname, 'shots-web-produk', `${role}-sesudah-1-daftar-outdoor.png`));
  // Detail paket
  const id = await q(`fetch('/api/proxy/products?status=all').then(r=>r.json()).then(a=>a.find(p=>p.name.startsWith('Daikin FTKQ25')).id)`);
  await api.goto('/master/produk/' + id, 'Daikin FTKQ25', 1800);
  const labels = await q(`[...document.querySelectorAll('main table tbody tr')].map(tr=>[...tr.children].map(td=>td.getAttribute('data-label')))`);
  ok(`${role} HP: label kartu batch Indoor (6 sel) dan Outdoor (Unit, Stok, Label QR)`, labels.length === 2 && JSON.stringify(labels[0]) === JSON.stringify(['Tanggal','Supplier','Modal','Unit','Stok','Label QR']) && JSON.stringify(labels[1]) === JSON.stringify(['Unit','Stok','Label QR']), JSON.stringify(labels));
  const modalOne = await q(`(()=>{ const td=document.querySelector('main table tbody td[data-label="Modal"]'); if(!td) return 'tidak ada'; const w=document.createTreeWalker(td, NodeFilter.SHOW_TEXT); let n; while((n=w.nextNode())){ if(/^Rp\\s?[\\d.]+$/.test(n.textContent.trim())){ const r=document.createRange(); r.selectNodeContents(n); return r.getClientRects().length; } } return 'tidak ada teks harga'; })()`);
  ok(`${role} HP: Modal tampil satu baris`, modalOne === 1, String(modalOne));
  ok(`${role}: Modal terlihat dan Ubah modal ada`, await q(`document.body.innerText.includes('Ubah modal') && !/Modal\\s*-\\s/.test(document.querySelector('main table tbody tr').innerText)`));
  ok(`${role}: form Barang Masuk punya isian Modal Paket, tanpa teks "diisi admin"`, await q(`document.body.innerText.includes('Modal Paket (Indoor + Outdoor)') && !document.body.innerText.includes('Harga modal diisi admin lewat Modal Barang')`));
  await api.shot(path.join(__dirname, 'shots-web-produk', `${role}-sesudah-2-detail.png`));
  // Modal Barang terbuka untuk gudang
  await api.goto('/stock/modal?tab=semua', 'Modal Barang', 1500);
  ok(`${role}: halaman Modal Barang terbuka`, await q(`document.body.innerText.includes('Modal Barang') && !document.body.innerText.includes('Gagal')`));
  // Desktop
  await api.viewport(1280, 1400, 1, false);
  await api.goto('/master/produk', 'Daftar Produk AC', 1500);
  await api.shot(path.join(__dirname, 'shots-web-produk', `${role}-sesudah-3-desktop.png`));
}

(async () => {
  let api = null;
  try {
    await backend();
    api = await h.start(9780, path.join(__dirname, 'profile8'));
    await ui(api, 'admin', 'admin@toko.local', 'admin12345');
    await ui(api, 'gudang', 'kasir@toko.local', 'kasir12345');
  } catch (e) { ok('skrip berjalan sampai selesai', false, String((e && e.message) || e).slice(0, 400)); }
  finally {
    try { if (api) await api.close(); } catch {}
    const fail = results.filter((r) => !r.ok);
    console.log(`\nRINGKASAN: ${results.length - fail.length} lulus, ${fail.length} gagal`);
    fail.forEach((f) => console.log('  GAGAL:', f.name, '->', f.detail));
    process.exit(0);
  }
})();
```

Catatan tentang skrip: akun `kasir@toko.local` berperan gudang karena `shots-web-produk.cjs` mengubah rolenya di database uji (jalankan skrip itu dulu, Step 1). Kasir dan teknisi tidak diuji lagi di sini karena jalur mereka tidak disentuh; pembatasan harga beli untuk kasir dijaga oleh tes unit `findBatches` di Task 2.

- [ ] **Step 3: Jalankan.** Run: `node verify-produk-web.cjs`
Expected: `RINGKASAN: N lulus, 0 gagal`. Bila ada yang gagal: cari akar penyebab (Task 5 sampai 9), perbaiki, bangun ulang backend bila perlu (`npm run build` di `Nest/epos-backend`), mulai ulang `servers.cjs`, ulangi.

- [ ] **Step 4: Periksa gambar.** Buka `shots-web-produk/admin-sesudah-*.png` dan `gudang-sesudah-*.png`. Bandingkan dengan `admin-1/2/4` dan `gudang-1/2/4` (sebelum): harga satu baris, blok Outdoor rapi, kartu batch berlabel benar, gambar desktop (`*-sesudah-3-desktop.png`) tidak berubah selain teks Outdoor. Salin gambar "sesudah" ke `C:\DENNIS\Foto\ac\acuan-produk-ac-web-hp\sesudah\` untuk Dennis.

- [ ] **Step 5: Cek acak halaman bertabel lain di 390 px** (dampak perbaikan sel kosong dan label): `/master/sparepart`, `/invoices`, `/members`, `/teknisi/queue`. Tangkap layar masing-masing dan pastikan tidak ada kartu dengan label tanpa isi atau label bergeser. Catat hasilnya.

- [ ] **Step 6: Bersihkan.** Hentikan server (`node servers.cjs stop`), hapus database (`node lab.cjs db-hapus`).

---

## Task 11: Perbarui CLAUDE.md lokal

**Files:**
- Modify: `Nest/CLAUDE.md` (di-git-ignore, tidak ikut commit)

- [ ] **Step 1: Skrip `edit_claude_md.py`** (pembantu Lampiran A; pola harus cocok tepat satu kali):

```python
EDITS = [
("Diskon manual saat checkout boleh oleh admin DAN kasir (keputusan produk final). Margin/harga beli seharusnya admin-only.",
 "Diskon manual saat checkout boleh oleh admin DAN kasir (keputusan produk final). Margin/harga beli seharusnya admin-only, KECUALI gudang di halaman Produk AC web (keputusan Dennis 2026-12-03: gudang sama dengan admin di sana, termasuk modal, ubah, nonaktifkan, dan Ubah modal untuk batch produk; Sparepart dan halaman lain tetap tanpa harga untuk gudang). Mekanisme: `@ShowPricesToGudang()` pada `HidePricesInterceptor`."),
("14. Sensitif: jangan bocorkan harga beli/margin ke role non-admin;",
 "14. Sensitif: jangan bocorkan harga beli/margin ke role non-admin (pengecualian gudang di Produk AC, lihat bagian 6);"),
]
```

- [ ] **Step 2: Jalankan dan periksa.** Run: `python edit_claude_md.py && grep -n "ShowPricesToGudang" Nest/CLAUDE.md` Expected: `OK` dan satu baris cocok.

---

## Task 12: Pemeriksaan akhir

- [ ] **Step 1: Backend.** `cd Nest/epos-backend && npx tsc --noEmit && npx jest && npm run build` Expected: semua hijau.
- [ ] **Step 2: Web.** `cd Nest/epos-frontend-web && npm run lint && npm run build` Expected: tanpa galat baru (peringatan lama boleh).
- [ ] **Step 3: Periksa diff.** Run (dari root repo): `git status --short && git diff --stat` Expected: hanya berkas di Peta berkas yang berubah (ditambah dua berkas `docs/...` yang memang baru); tidak ada `.env`, `next.config.ts`, `seed-ac-products.ts`.
- [ ] **Step 4: Laporan ke Dennis.** Sertakan: jumlah tes backend baru, daftar pengecekan browser yang lulus, gambar sebelum dan sesudah, dan pengingat bahwa backend perlu `deploy-vps.sh production` (tanpa migrasi) serta APK 1.0.23 gudang akan membuat produk aktif Rp 0 sampai Flutter diperbarui.
- [ ] **Step 5: Titik commit akhir (hanya bila Dennis meminta commit dan push).** Pastikan setiap task di atas sudah ter-stage dengan path eksplisit, lalu `git push origin production` HANYA dengan persetujuan eksplisit Dennis (branch `production` ditarik VPS, jadi push adalah rilis).

---

## Lampiran A: pembantu edit sadar CRLF

```python
"""Pembantu penyunting yang sadar CRLF/LF: setiap pola harus cocok TEPAT satu kali, atau berhenti."""
CR, LF = chr(13), chr(10)


def edit(path, reps):
    s = open(path, encoding="utf-8", newline="").read()
    nl = CR + LF if (CR + LF) in s else LF
    for old, new in reps:
        o, n = old.replace(LF, nl), new.replace(LF, nl)
        c = s.count(o)
        if c != 1:
            raise SystemExit("GAGAL %s: pola cocok %d kali: %r" % (path, c, old[:90]))
        s = s.replace(o, n)
    open(path, "w", encoding="utf-8", newline="").write(s)
    return s
```

Pemakaian di skrip: `import sys; sys.path.insert(0, "."); from edit_helper import edit; edit(P, EDITS); print("OK")`.

## Cakupan terhadap spec

| Spec | Task |
|---|---|
| 4.1 harga patah (daftar dan Modal) | 8, 9 |
| 4.2 blok Outdoor (sel kosong, teks) | 7, 8 |
| 4.3 label kartu batch | 7 |
| 5.1 penyaring harga per endpoint | 1, 2, 3 |
| 5.1 PATCH, POST, batches | 2 |
| 5.1 Ubah modal gudang hanya produk | 3 |
| 5.2 web halaman produk, detail, proxy | 5, 6 |
| 5.2 CLAUDE.md | 11 |
| 5.4 pembuktian backend dan browser | 4, 10, 12 |
