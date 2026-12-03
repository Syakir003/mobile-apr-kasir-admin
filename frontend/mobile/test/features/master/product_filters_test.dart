import 'package:epos_ac/data/models/product.dart';
import 'package:epos_ac/features/master/product/product_filters.dart';
import 'package:flutter_test/flutter_test.dart';

// Aturan daftar Produk AC sama dengan web (master/produk/page.tsx): status, pencarian multi-kata,
// merek, pasangan Indoor+Outdoor jadi satu baris, 25 produk per halaman.

Product _p(
  String id,
  String name, {
  String brand = 'Daikin',
  String type = 'split',
  String category = 'AC 1 PK',
  String? sku,
  String? model,
  bool active = true,
  bool pending = false,
  String? role,
  String? pairedId,
  String? pairedName,
  int stock = 1,
}) =>
    Product(
      id: id,
      name: name,
      brand: brand,
      type: type,
      pk: 1,
      inverter: false,
      buyPrice: 0,
      sellPrice: 1000,
      stock: stock,
      category: category,
      active: active,
      pendingPrice: pending,
      sku: sku,
      model: model,
      acRole: role,
      pairedProductId: pairedId,
      pairedProductName: pairedName,
    );

List<String> _names(ProductPage page) => [for (final r in page.rows) r.product.name];

void main() {
  _warningTests();

  group('status', () {
    final list = [
      _p('a', 'Aktif biasa'),
      _p('b', 'Menunggu harga', active: false, pending: true),
      _p('c', 'Nonaktif biasa', active: false),
    ];

    test('Aktif ikut menampilkan yang menunggu harga, bukan yang nonaktif biasa', () {
      final page = buildProductPage(all: list, status: ProductStatusFilter.aktif);
      expect(_names(page), ['Aktif biasa', 'Menunggu harga']);
    });

    test('Nonaktif = semua yang tidak aktif (termasuk menunggu harga)', () {
      final page = buildProductPage(all: list, status: ProductStatusFilter.nonaktif);
      expect(_names(page), ['Menunggu harga', 'Nonaktif biasa']);
    });

    test('Semua memuat semuanya', () {
      expect(buildProductPage(all: list, status: ProductStatusFilter.semua).total, 3);
    });

    test('label pilihan sama dengan web', () {
      expect([for (final s in ProductStatusFilter.values) s.label], ['Aktif', 'Nonaktif', 'Semua']);
    });
  });

  group('merek', () {
    test('unik, dipangkas, tanpa yang kosong, urut abjad tanpa membedakan huruf besar kecil', () {
      final brands = productBrands([
        _p('1', 'a', brand: 'sharp'),
        _p('2', 'b', brand: ' Daikin '),
        _p('3', 'c', brand: 'Daikin'),
        _p('4', 'd', brand: ''),
        _p('5', 'e', brand: 'Aux'),
      ]);
      expect(brands, ['Aux', 'Daikin', 'sharp']);
    });
  });

  group('pencarian', () {
    final list = [
      _p('1', 'Daikin FTKQ25', sku: 'PRD-0002', model: 'FTKQ25', type: 'split', category: 'AC 1 PK'),
      _p('2', 'Sharp AH-A9', brand: 'Sharp', sku: 'PRD-0003', model: 'AH-A9', type: 'cassette', category: 'AC 1 PK'),
    ];

    test('semua kata harus ada, urutan bebas, huruf besar kecil diabaikan', () {
      expect(_names(buildProductPage(all: list, status: ProductStatusFilter.semua, query: 'ac 1 pk sharp')), ['Sharp AH-A9']);
      expect(_names(buildProductPage(all: list, status: ProductStatusFilter.semua, query: 'SHARP   cassette')), ['Sharp AH-A9']);
    });

    test('mencari di SKU, model, tipe, dan kategori', () {
      for (final q in ['prd-0002', 'ftkq25', 'split', 'ac 1 pk']) {
        expect(buildProductPage(all: list, status: ProductStatusFilter.semua, query: q).total, greaterThan(0), reason: q);
      }
      expect(buildProductPage(all: list, status: ProductStatusFilter.semua, query: 'tidakada').total, 0);
    });

    test('kolom kosong tidak merusak (SKU dan model boleh null)', () {
      final tanpa = [_p('1', 'Produk polos')];
      expect(buildProductPage(all: tanpa, status: ProductStatusFilter.semua, query: 'polos').total, 1);
    });

    test('filter merek: sama persis setelah dipangkas', () {
      final page = buildProductPage(all: list, status: ProductStatusFilter.semua, brand: 'Sharp');
      expect(_names(page), ['Sharp AH-A9']);
    });
  });

  group('pasangan Indoor dan Outdoor', () {
    final outdoor = _p('o1', 'Daikin RKQ25 Outdoor', brand: 'Merek Outdoor', role: 'outdoor', stock: 2);
    final indoor = _p('i1', 'Daikin FTKQ25 Split', role: 'indoor', pairedId: 'o1', pairedName: 'Daikin RKQ25 Outdoor');
    final single = _p('s1', 'Sharp Tunggal', brand: 'Sharp');

    test('Outdoor yang sudah berpasangan tidak punya baris sendiri; Indoor membawa Outdoor-nya', () {
      final page = buildProductPage(all: [outdoor, indoor, single], status: ProductStatusFilter.semua);
      expect(_names(page), ['Daikin FTKQ25 Split', 'Sharp Tunggal']);
      expect(page.rows.first.outdoor?.id, 'o1');
      expect(page.rows.first.outdoorFiltered, isFalse);
      expect(page.rows.last.outdoor, isNull);
      expect(page.rows.last.outdoorFiltered, isFalse);
    });

    test('baris tampil bila Indoor ATAU Outdoor-nya cocok dengan pencarian', () {
      final page = buildProductPage(all: [outdoor, indoor, single], status: ProductStatusFilter.semua, query: 'rkq25');
      expect(_names(page), ['Daikin FTKQ25 Split']);
    });

    test('filter merek juga melihat merek Outdoor-nya', () {
      final page = buildProductPage(all: [outdoor, indoor, single], status: ProductStatusFilter.semua, brand: 'Merek Outdoor');
      expect(_names(page), ['Daikin FTKQ25 Split']);
    });

    test('Outdoor tersaring status: Indoor tetap tampil, ditandai outdoorFiltered, Outdoor tidak jadi baris sendiri', () {
      final inactiveOutdoor = _p('o1', 'Daikin RKQ25 Outdoor', role: 'outdoor', active: false);
      final page = buildProductPage(all: [inactiveOutdoor, indoor], status: ProductStatusFilter.aktif);
      expect(_names(page), ['Daikin FTKQ25 Split']);
      expect(page.rows.single.outdoor, isNull);
      expect(page.rows.single.outdoorFiltered, isTrue);
    });
  });

  group('halaman', () {
    final sixty = [for (var i = 1; i <= 60; i++) _p('p$i', 'Produk ${i.toString().padLeft(2, '0')}')];

    test('25 produk per halaman, dihitung dari produk tingkat atas', () {
      final p1 = buildProductPage(all: sixty, status: ProductStatusFilter.semua);
      expect(kProductPageSize, 25);
      expect(p1.total, 60);
      expect(p1.totalPages, 3);
      expect(p1.rows.length, 25);
      expect(buildProductPage(all: sixty, status: ProductStatusFilter.semua, page: 2).rows.length, 25);
      final p3 = buildProductPage(all: sixty, status: ProductStatusFilter.semua, page: 3);
      expect(p3.rows.length, 10);
      expect(_names(p3).first, 'Produk 51');
    });

    test('halaman di luar batas dijepit', () {
      expect(buildProductPage(all: sixty, status: ProductStatusFilter.semua, page: 9).page, 3);
      expect(buildProductPage(all: sixty, status: ProductStatusFilter.semua, page: 0).page, 1);
    });

    test('Outdoor berpasangan tidak dihitung sebagai produk tersendiri', () {
      final page = buildProductPage(
        all: [_p('o', 'Out', role: 'outdoor'), _p('i', 'In', role: 'indoor', pairedId: 'o', pairedName: 'Out')],
        status: ProductStatusFilter.semua,
      );
      expect(page.total, 1);
    });
  });

  group('keadaan kosong', () {
    test('tidak ada produk sama sekali pada status itu: noProducts', () {
      final page = buildProductPage(all: [_p('1', 'Nonaktif', active: false)], status: ProductStatusFilter.aktif);
      expect(page.noProducts, isTrue);
      expect(page.total, 0);
      expect(page.page, 1);
      expect(page.totalPages, 1);
    });

    test('ada produk tetapi tidak cocok dengan pencarian: bukan noProducts, total 0', () {
      final page = buildProductPage(all: [_p('1', 'AC')], status: ProductStatusFilter.semua, query: 'zzz');
      expect(page.noProducts, isFalse);
      expect(page.total, 0);
    });
  });
}

void _warningTests() {
  group('peringatan nonaktifkan', () {
    test('tanpa stok dan tanpa pasangan: tidak ada peringatan', () {
      expect(buildDeactivateWarning(_p('a', 'A', stock: 0), [_p('a', 'A', stock: 0)]), isNull);
    });

    test('stok tersisa disebut', () {
      expect(buildDeactivateWarning(_p('a', 'A', stock: 4), const []), 'Produk ini masih punya stok 4 unit.');
    });

    test('Indoor berpasangan: Outdoor-nya tetap aktif', () {
      final indoor = _p('i', 'In', stock: 0, role: 'indoor', pairedId: 'o', pairedName: 'Out');
      expect(buildDeactivateWarning(indoor, [indoor]),
          'Produk ini berpasangan sama Outdoor "Out" - pasangannya TETAP aktif, gak ikut kenonaktifin.');
    });

    test('Outdoor yang diklaim sebuah Indoor: Indoor-nya tetap aktif', () {
      final outdoor = _p('o', 'Out', stock: 0, role: 'outdoor');
      final indoor = _p('i', 'In', stock: 0, role: 'indoor', pairedId: 'o', pairedName: 'Out');
      expect(buildDeactivateWarning(outdoor, [outdoor, indoor]),
          'Produk ini adalah Outdoor pasangan "In" - Indoor-nya TETAP aktif, gak ikut kenonaktifin.');
    });

    test('stok dan pasangan digabung dengan satu spasi', () {
      final indoor = _p('i', 'In', stock: 2, role: 'indoor', pairedId: 'o', pairedName: 'Out');
      final text = buildDeactivateWarning(indoor, [indoor])!;
      expect(text.startsWith('Produk ini masih punya stok 2 unit. Produk ini berpasangan'), isTrue);
    });
  });
}
