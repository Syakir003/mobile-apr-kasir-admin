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
