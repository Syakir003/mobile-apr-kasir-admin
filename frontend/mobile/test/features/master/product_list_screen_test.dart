import 'package:epos_ac/core/router/app_router.dart';
import 'package:epos_ac/data/models/app_user.dart';
import 'package:epos_ac/data/models/product.dart';
import 'package:epos_ac/data/repositories/crud_repository.dart';
import 'package:epos_ac/features/master/master_providers.dart';
import 'package:epos_ac/features/master/product/product_list_screen.dart';
import 'package:epos_ac/features/stock/stock_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/fake_crud_repository.dart';

// Daftar Produk AC: isi dan fungsi sama dengan web (halaman master/produk), bentuk kartu ringkas untuk HP
// (keputusan 2026-12-03, usulan A). Admin dan gudang sama persis.

Product _p(
  String id,
  String name, {
  String brand = 'Sharp',
  String type = 'split',
  String category = 'AC 1 PK',
  String? sku,
  String? model,
  int sellPrice = 5500000,
  int stock = 5,
  bool active = true,
  bool pending = false,
  String? role,
  String? pairedId,
  String? pairedName,
  int? installer,
  int? reseller,
}) =>
    Product(
      id: id,
      name: name,
      brand: brand,
      type: type,
      pk: 1,
      inverter: false,
      buyPrice: 0,
      sellPrice: sellPrice,
      stock: stock,
      category: category,
      active: active,
      pendingPrice: pending,
      sku: sku,
      model: model,
      acRole: role,
      pairedProductId: pairedId,
      pairedProductName: pairedName,
      priceInstaller: installer,
      priceReseller: reseller,
    );

const _admin = AppUser(uid: 'a', email: 'a@x', displayName: 'Admin', role: UserRole.admin);
const _gudang = AppUser(uid: 'g', email: 'g@x', displayName: 'Gudang', role: UserRole.gudang);

class _Patch {
  _Patch(this.path, this.body);
  final String path;
  final Map<String, dynamic> body;
}

class _Harness {
  _Harness(this.repo, this.patches);
  final CrudRepository<Product> repo;
  final List<_Patch> patches;
}

/// Layar dibangun di dalam router supaya tujuan navigasi (detail stok, form) bisa diperiksa.
Future<_Harness> _pump(
  WidgetTester tester,
  List<Product> products, {
  AppUser user = _admin,
  CrudRepository<Product>? repoOverride,
  double height = 5000,
}) async {
  tester.view.physicalSize = Size(800, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final fake = FakeCrudRepository<Product>(seed: [for (final p in products) MapEntry(p.id, p)]);
  addTearDown(fake.dispose);
  final repo = repoOverride ?? fake;
  final patches = <_Patch>[];

  final router = GoRouter(
    initialLocation: '/products',
    routes: [
      GoRoute(path: '/products', builder: (_, __) => const ProductListScreen()),
      GoRoute(path: '/products/new', builder: (_, __) => const Scaffold(body: Text('halaman tambah'))),
      GoRoute(path: '/products/:id/edit', builder: (_, s) => Scaffold(body: Text('halaman edit ${s.pathParameters['id']}'))),
      GoRoute(
        path: '/stok/detail',
        builder: (_, s) {
          final row = s.extra as StockRow;
          return Scaffold(body: Text('detail stok ${row.kind} ${row.id} ${row.name}'));
        },
      ),
    ],
  );
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWith((ref) => Stream.value(user)),
      productRepositoryProvider.overrideWithValue(repo),
      editItemCallerProvider.overrideWithValue((path, body) async => patches.add(_Patch(path, body))),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return _Harness(repo, patches);
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Buka menu titik tiga kartu [id], lalu ketuk butir menu ber-key [itemKey].
Future<void> _menu(WidgetTester tester, String id, String itemKey) async {
  await _tap(tester, find.byKey(Key('produk-menu-$id')));
  await _tap(tester, find.byKey(Key(itemKey)));
}

void main() {
  group('isi kartu (sama untuk admin dan gudang)', () {
    for (final user in [_admin, _gudang]) {
      final who = user.role.name;

      testWidgets('$who: kartu ringkas memuat SKU, nama, merek/tipe, stok, harga, status', (tester) async {
        await _pump(tester, [_p('a', 'AC Sharp 1 PK', sku: 'PRD-0001', stock: 5)], user: user);
        expect(find.text('AC Sharp 1 PK'), findsOneWidget);
        expect(find.text('PRD-0001 • Sharp • split'), findsOneWidget);
        expect(find.text('5 unit'), findsOneWidget);
        expect(find.text('Rp 5.500.000'), findsOneWidget);
        expect(find.text('Aktif'), findsWidgets);
      });
    }

    testWidgets('SKU, merek, dan tipe kosong: baris info tampil "-"; yang ada saja yang dicetak', (tester) async {
      await _pump(tester, [_p('a', 'Polos', brand: '', type: ''), _p('b', 'Tanpa SKU', brand: 'LG', type: '')]);
      expect(find.text('-'), findsOneWidget);
      expect(find.text('LG'), findsOneWidget);
    });

    testWidgets('tarif Installer dan Reseller tampil di bawah harga jual', (tester) async {
      await _pump(tester, [_p('a', 'AC Tarif', installer: 5000000, reseller: 4800000)]);
      expect(find.text('Rp 5.500.000'), findsOneWidget);
      expect(find.textContaining('Installer Rp 5.000.000'), findsOneWidget);
      expect(find.textContaining('Reseller Rp 4.800.000'), findsOneWidget);
    });

    testWidgets('tanpa tarif: tidak ada baris tarif', (tester) async {
      await _pump(tester, [_p('a', 'AC Biasa')]);
      // Kata "Installer" juga ada di teks panduan, jadi yang dicari bentuk baris tarifnya.
      expect(find.textContaining('Installer Rp'), findsNothing);
      expect(find.textContaining('Reseller Rp'), findsNothing);
    });

    testWidgets('stok 0: lencana "Belum ada stok"', (tester) async {
      await _pump(tester, [_p('a', 'AC Kosong', stock: 0)]);
      expect(find.text('Belum ada stok'), findsOneWidget);
      expect(find.text('0 unit'), findsNothing);
    });

    testWidgets('status Menunggu harga untuk produk nonaktif tanpa harga (tampil di filter Aktif)', (tester) async {
      await _pump(tester, [_p('a', 'Titipan', active: false, pending: true, sellPrice: 0)]);
      expect(find.text('Menunggu harga'), findsOneWidget);
    });
  });

  group('paket Split', () {
    final outdoor = _p('o', 'Daikin RKQ25 Outdoor', brand: 'Daikin', type: '', role: 'outdoor', sellPrice: 0, stock: 2);
    final indoor = _p('i', 'Daikin FTKQ25 Split',
        brand: 'Daikin', role: 'indoor', pairedId: 'o', pairedName: 'Daikin RKQ25 Outdoor', stock: 3, sellPrice: 5850000);

    testWidgets('Outdoor berpasangan tidak punya kartu sendiri; stok "Indoor 3 • Outdoor 2"', (tester) async {
      await _pump(tester, [outdoor, indoor]);
      expect(find.text('Daikin FTKQ25 Split'), findsOneWidget);
      expect(find.text('Daikin RKQ25 Outdoor'), findsNothing); // hanya muncul sebagai "Outdoor: ..." di bawah nama
      expect(find.text('Outdoor: Daikin RKQ25 Outdoor'), findsOneWidget);
      expect(find.text('Indoor 3 • Outdoor 2'), findsOneWidget);
    });

    testWidgets('ketuk "Outdoor: ..." membuka blok dengan Lihat batch, Edit, Nonaktifkan; ketuk lagi menutup', (tester) async {
      await _pump(tester, [outdoor, indoor]);
      expect(find.text('Lihat batch'), findsNothing);
      await _tap(tester, find.byKey(const Key('produk-outdoor-toggle-i')));
      expect(find.text('Lihat batch'), findsOneWidget);
      expect(find.byKey(const Key('produk-outdoor-edit-o')), findsOneWidget);
      expect(find.byKey(const Key('produk-outdoor-toggle-active-o')), findsOneWidget);
      // Teks blok hanya memuat bagian yang ada: tipe kosong tidak dicetak sebagai "-".
      expect(find.textContaining('2 unit'), findsOneWidget);
      expect(find.textContaining('- •'), findsNothing);
      expect(find.textContaining('• -'), findsNothing);
      await _tap(tester, find.byKey(const Key('produk-outdoor-toggle-i')));
      expect(find.text('Lihat batch'), findsNothing);
    });

    testWidgets('blok Outdoor sama untuk gudang: Lihat batch, Edit, Nonaktifkan', (tester) async {
      await _pump(tester, [outdoor, indoor], user: _gudang);
      await _tap(tester, find.byKey(const Key('produk-outdoor-toggle-i')));
      expect(find.text('Lihat batch'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Nonaktifkan'), findsOneWidget);
    });

    testWidgets('Outdoor tersaring filter status: pesan "kesaring", tanpa tombol', (tester) async {
      final inactiveOutdoor = _p('o', 'Daikin RKQ25 Outdoor', role: 'outdoor', sellPrice: 0, active: false);
      await _pump(tester, [inactiveOutdoor, indoor]); // filter bawaan Aktif
      await _tap(tester, find.byKey(const Key('produk-outdoor-toggle-i')));
      expect(find.textContaining('kesaring filter status'), findsOneWidget);
      expect(find.text('Lihat batch'), findsNothing);
    });

    testWidgets('Lihat batch Outdoor membuka detail stok produk Outdoor', (tester) async {
      await _pump(tester, [outdoor, indoor]);
      await _tap(tester, find.byKey(const Key('produk-outdoor-toggle-i')));
      await _tap(tester, find.text('Lihat batch'));
      expect(find.text('detail stok product o Daikin RKQ25 Outdoor'), findsOneWidget);
    });
  });

  group('pencarian, merek, status', () {
    final list = [
      _p('a', 'Daikin FTKQ25', brand: 'Daikin', sku: 'PRD-0002', model: 'FTKQ25'),
      _p('b', 'Sharp AH-A9', brand: 'Sharp', sku: 'PRD-0003', model: 'AH-A9', type: 'cassette'),
      _p('c', 'Gree Lama', brand: 'Gree', active: false),
    ];

    testWidgets('pencarian: semua kata, urutan bebas, juga lewat SKU dan model', (tester) async {
      await _pump(tester, list);
      await tester.enterText(find.byKey(const Key('produk-search')), 'cassette sharp');
      await tester.pumpAndSettle();
      expect(find.text('Sharp AH-A9'), findsOneWidget);
      expect(find.text('Daikin FTKQ25'), findsNothing);
      await tester.enterText(find.byKey(const Key('produk-search')), 'prd-0002');
      await tester.pumpAndSettle();
      expect(find.text('Daikin FTKQ25'), findsOneWidget);
      expect(find.text('Sharp AH-A9'), findsNothing);
    });

    testWidgets('pencarian tanpa hasil: pesan seperti web', (tester) async {
      await _pump(tester, list);
      await tester.enterText(find.byKey(const Key('produk-search')), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('Tidak ada produk yang cocok dengan pencarian.'), findsOneWidget);
    });

    testWidgets('pilihan merek menyaring daftar; "Semua merek" mengembalikan', (tester) async {
      await _pump(tester, list);
      await _tap(tester, find.byKey(const Key('produk-merek')));
      await tester.tap(find.text('Sharp').last);
      await tester.pumpAndSettle();
      expect(find.text('Sharp AH-A9'), findsOneWidget);
      expect(find.text('Daikin FTKQ25'), findsNothing);
      await _tap(tester, find.byKey(const Key('produk-merek')));
      await tester.tap(find.text('Semua merek').last);
      await tester.pumpAndSettle();
      expect(find.text('Daikin FTKQ25'), findsOneWidget);
    });

    testWidgets('status bawaan Aktif menyembunyikan yang nonaktif; Nonaktif dan Semua menampilkannya', (tester) async {
      await _pump(tester, list);
      expect(find.text('Gree Lama'), findsNothing);
      await _tap(tester, find.byKey(const Key('produk-status')));
      await tester.tap(find.text('Nonaktif').last);
      await tester.pumpAndSettle();
      expect(find.text('Gree Lama'), findsOneWidget);
      expect(find.text('Daikin FTKQ25'), findsNothing);
      await _tap(tester, find.byKey(const Key('produk-status')));
      await tester.tap(find.text('Semua').last);
      await tester.pumpAndSettle();
      expect(find.text('Gree Lama'), findsOneWidget);
      expect(find.text('Daikin FTKQ25'), findsOneWidget);
    });

    testWidgets('jumlah di samping filter mengikuti hasil saringan', (tester) async {
      await _pump(tester, list);
      expect(tester.widget<Text>(find.byKey(const Key('produk-jumlah'))).data, '2 produk');
    });
  });

  group('halaman', () {
    final many = [for (var i = 1; i <= 60; i++) _p('p$i', 'Produk ${i.toString().padLeft(2, '0')}')];

    testWidgets('25 per halaman; berikutnya/sebelumnya; ganti pencarian kembali ke halaman 1', (tester) async {
      await _pump(tester, many, height: 12000);
      expect(find.text('Halaman 1 dari 3 (60 produk)'), findsOneWidget);
      expect(find.text('Produk 25'), findsOneWidget);
      expect(find.text('Produk 26'), findsNothing);
      expect(tester.widget<IconButton>(find.byKey(const Key('produk-prev'))).onPressed, isNull);

      await _tap(tester, find.byKey(const Key('produk-next')));
      expect(find.text('Halaman 2 dari 3 (60 produk)'), findsOneWidget);
      expect(find.text('Produk 26'), findsOneWidget);
      expect(find.text('Produk 25'), findsNothing);

      await _tap(tester, find.byKey(const Key('produk-next')));
      expect(find.text('Halaman 3 dari 3 (60 produk)'), findsOneWidget);
      expect(tester.widget<IconButton>(find.byKey(const Key('produk-next'))).onPressed, isNull);

      await _tap(tester, find.byKey(const Key('produk-prev')));
      expect(find.text('Halaman 2 dari 3 (60 produk)'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('produk-search')), 'Produk 05');
      await tester.pumpAndSettle();
      expect(find.text('Halaman 1 dari 1 (1 produk)'), findsOneWidget);
    });
  });

  group('panduan', () {
    testWidgets('tidak memakan tempat di atas daftar; "Cara kerja" membuka lembar panduan; Tutup menutupnya', (tester) async {
      await _pump(tester, [_p('a', 'AC')]);
      expect(find.text('Cara kerjanya'), findsNothing);
      await _tap(tester, find.byKey(const Key('produk-panduan')));
      expect(find.text('Cara kerjanya'), findsOneWidget);
      expect(find.text('1. Tambah produk'), findsOneWidget);
      expect(find.text('2. Isi harga'), findsOneWidget);
      expect(find.text('3. Isi stok'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('produk-panduan-tutup')));
      expect(find.text('Cara kerjanya'), findsNothing);
    });
  });

  group('aksi (admin dan gudang sama)', () {
    for (final user in [_admin, _gudang]) {
      final who = user.role.name;

      testWidgets('$who: Tambah Produk (FAB); menu titik tiga berisi Lihat batch, Edit, dan Nonaktifkan', (tester) async {
        await _pump(tester, [_p('a', 'AC')], user: user);
        expect(find.byKey(const Key('produk-tambah')), findsOneWidget);
        expect(find.byType(FloatingActionButton), findsOneWidget);
        expect(find.byKey(const Key('produk-edit-a')), findsNothing); // aksi tidak lagi berupa ikon di kartu
        await _tap(tester, find.byKey(const Key('produk-menu-a')));
        expect(find.byKey(const Key('produk-lihat-a')), findsOneWidget);
        expect(find.byKey(const Key('produk-edit-a')), findsOneWidget);
        expect(find.byKey(const Key('produk-toggle-a')), findsOneWidget);
        expect(find.byTooltip('Koreksi stok'), findsNothing);
      });

      testWidgets('$who: menu Lihat batch membuka detail stok produk itu', (tester) async {
        await _pump(tester, [_p('a', 'AC Sharp')], user: user);
        await _menu(tester, 'a', 'produk-lihat-a');
        expect(find.text('detail stok product a AC Sharp'), findsOneWidget);
      });

      testWidgets('$who: ketuk kartu membuka detail stok produk itu', (tester) async {
        await _pump(tester, [_p('a', 'AC Sharp')], user: user);
        await _tap(tester, find.byKey(const Key('produk-card-a')));
        expect(find.text('detail stok product a AC Sharp'), findsOneWidget);
      });

      testWidgets('$who: Edit membuka form edit', (tester) async {
        await _pump(tester, [_p('a', 'AC')], user: user);
        await _menu(tester, 'a', 'produk-edit-a');
        expect(find.text('halaman edit a'), findsOneWidget);
      });

      testWidgets('$who: Tambah Produk membuka form tambah', (tester) async {
        await _pump(tester, [_p('a', 'AC')], user: user);
        await _tap(tester, find.byKey(const Key('produk-tambah')));
        expect(find.text('halaman tambah'), findsOneWidget);
      });
    }

    testWidgets('Nonaktifkan: dialog memuat peringatan stok; Batal tidak mengubah apa pun', (tester) async {
      final h = await _pump(tester, [_p('a', 'AC Sharp', stock: 4)]);
      await _menu(tester, 'a', 'produk-toggle-a');
      expect(find.text('Nonaktifkan “AC Sharp”?'), findsOneWidget);
      expect(find.textContaining('Produk ini masih punya stok 4 unit.'), findsOneWidget);
      await _tap(tester, find.text('Batal'));
      expect(h.patches, isEmpty);
      expect(find.text('Nonaktifkan “AC Sharp”?'), findsNothing);
    });

    testWidgets('Nonaktifkan: konfirmasi memanggil PATCH active:false dan memberi kabar', (tester) async {
      final h = await _pump(tester, [_p('a', 'AC Sharp', stock: 0)]);
      await _menu(tester, 'a', 'produk-toggle-a');
      expect(find.textContaining('Produk ini masih punya stok'), findsNothing);
      await _tap(tester, find.text('Ya, Nonaktifkan'));
      expect(h.patches.single.path, '/products/a');
      expect(h.patches.single.body, {'active': false});
      expect(find.text('Produk dinonaktifkan.'), findsOneWidget);
    });

    testWidgets('Aktifkan kembali (filter Nonaktif): dialog dan PATCH active:true', (tester) async {
      final h = await _pump(tester, [_p('a', 'AC Lama', active: false)]);
      await _tap(tester, find.byKey(const Key('produk-status')));
      await tester.tap(find.text('Nonaktif').last);
      await tester.pumpAndSettle();
      await _menu(tester, 'a', 'produk-toggle-a');
      expect(find.text('Aktifkan kembali “AC Lama”?'), findsOneWidget);
      await _tap(tester, find.text('Ya, Aktifkan'));
      expect(h.patches.single.body, {'active': true});
      expect(find.text('Produk diaktifkan kembali.'), findsOneWidget);
    });

    testWidgets('Nonaktifkan Indoor berpasangan: peringatan bahwa Outdoor tetap aktif', (tester) async {
      final outdoor = _p('o', 'Out', role: 'outdoor', sellPrice: 0, stock: 0);
      final indoor = _p('i', 'In', role: 'indoor', pairedId: 'o', pairedName: 'Out', stock: 0);
      await _pump(tester, [outdoor, indoor]);
      await _menu(tester, 'i', 'produk-toggle-i');
      expect(find.textContaining('berpasangan sama Outdoor "Out"'), findsOneWidget);
      expect(find.textContaining('TETAP aktif'), findsOneWidget);
    });
  });

  group('keadaan', () {
    testWidgets('tidak ada produk: teks ajakan seperti web', (tester) async {
      await _pump(tester, const []);
      expect(find.text('Belum ada produk. Klik “Tambah Produk” untuk mulai isi katalog.'), findsOneWidget);
    });

    testWidgets('galat memuat: judul galat dan tombol coba lagi', (tester) async {
      await _pump(tester, const [], repoOverride: _FailingRepo());
      expect(find.text('Gagal memuat data produk'), findsOneWidget);
    });
  });
}

class _FailingRepo implements CrudRepository<Product> {
  @override
  Stream<List<Product>> watchAll() => Stream.error(Exception('jaringan putus'));
  @override
  Future<String> create(Product item) async => 'x';
  @override
  Future<void> update(String id, Product item) async {}
}
