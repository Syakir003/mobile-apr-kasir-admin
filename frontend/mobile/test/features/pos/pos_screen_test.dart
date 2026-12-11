import 'package:epos_ac/data/models/installation_package.dart';
import 'package:epos_ac/data/models/product.dart';
import 'package:epos_ac/data/models/service_item.dart';
import 'package:epos_ac/data/models/sparepart.dart';
import 'package:epos_ac/features/master/master_providers.dart';
import 'package:epos_ac/features/pos/pos_providers.dart';
import 'package:epos_ac/features/pos/pos_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:epos_ac/core/router/app_router.dart';
import 'package:epos_ac/data/models/app_user.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/fake_crud_repository.dart';

Widget _host({
  required FakeCrudRepository<Product> products,
  required FakeCrudRepository<Sparepart> spareparts,
  required FakeCrudRepository<ServiceItem> services,
}) {
  final router = GoRouter(
    initialLocation: '/pos',
    routes: [
      GoRoute(
        path: '/pos',
        builder: (_, __) => const PosScreen(),
        routes: [
          GoRoute(
            path: 'checkout',
            builder: (_, __) => const Scaffold(body: Text('checkout')),
          ),
        ],
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      currentUserProvider.overrideWith((ref) => Stream.value(_signedInKasir)),
      productRepositoryProvider.overrideWithValue(products),
      sparepartRepositoryProvider.overrideWithValue(spareparts),
      serviceRepositoryProvider.overrideWithValue(services),
      techniciansProvider.overrideWith((ref) => Stream.value(const [])),
      packageRepositoryProvider.overrideWithValue(FakeCrudRepository<InstallationPackage>()),
    ],
    child: MaterialApp.router(routerConfig: router),
  );
}

void _useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

const _product = Product(
  id: 'p1',
  name: 'AC Split 1 PK',
  brand: 'Daikin',
  type: 'FTV25',
  pk: 1,
  inverter: false,
  buyPrice: 3000000,
  sellPrice: 3500000,
  stock: 5,
  category: 'AC 1 PK',
);

/// POS ada di balik login; provider daftar master digerbangi
/// [streamWhenSignedIn] sehingga tanpa sesi stream-nya tak pernah terbuka.
const _signedInKasir = AppUser(
  uid: 'u-kasir',
  email: 'kasir@eposac.local',
  displayName: 'Kasir Dewi',
  role: UserRole.kasir,
);

void main() {
  testWidgets('buka picker & tap produk menambah baris dengan total benar',
      (tester) async {
    _useTallViewport(tester);
    final products = FakeCrudRepository<Product>(
      seed: [const MapEntry('p1', _product)],
    );
    final spareparts = FakeCrudRepository<Sparepart>();
    final services = FakeCrudRepository<ServiceItem>();
    addTearDown(products.dispose);
    addTearDown(spareparts.dispose);
    addTearDown(services.dispose);

    await tester.pumpWidget(
      _host(products: products, spareparts: spareparts, services: services),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('add-item')));
    await tester.pumpAndSettle();

    expect(find.text('AC Split 1 PK'), findsOneWidget);
    await tester.tap(find.text('AC Split 1 PK'));
    await tester.pumpAndSettle();
    // Lembar tetap terbuka untuk memilih barang lain; "Selesai" menutupnya.
    await tester.tap(find.byKey(const Key('picker-done')));
    await tester.pumpAndSettle();

    // Lembar ditutup lewat Selesai, baris muncul di keranjang.
    expect(find.text('AC Split 1 PK'), findsOneWidget);
    expect(find.text('Rp 3.500.000'), findsWidgets);
    // Subtotal = total (tanpa diskon/pajak/transport) = 3.500.000.
    expect(find.text('Rp 3.500.000'), findsAtLeastNWidgets(2));

    final toCheckout = find.byKey(const Key('to-checkout'));
    expect(tester.widget<FilledButton>(toCheckout).onPressed, isNotNull);
  });

  testWidgets('toggle pasang menampilkan field lokasi ruangan',
      (tester) async {
    _useTallViewport(tester);
    final products = FakeCrudRepository<Product>(
      seed: [const MapEntry('p1', _product)],
    );
    final spareparts = FakeCrudRepository<Sparepart>();
    final services = FakeCrudRepository<ServiceItem>();
    addTearDown(products.dispose);
    addTearDown(spareparts.dispose);
    addTearDown(services.dispose);

    await tester.pumpWidget(
      _host(products: products, spareparts: spareparts, services: services),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('add-item')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AC Split 1 PK'));
    await tester.pumpAndSettle();
    // Lembar tetap terbuka untuk memilih barang lain; "Selesai" menutupnya.
    await tester.tap(find.byKey(const Key('picker-done')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('room-location-0')), findsNothing);

    await tester.tap(find.byKey(const Key('install-switch-0')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('room-location-0')), findsOneWidget);
    expect(find.byKey(const Key('technician-0')), findsOneWidget);
  });

  testWidgets('pilihan A: rincian dilipat, jumlah 1 = tombol hapus, Kosongkan minta konfirmasi', (tester) async {
    _useTallViewport(tester);
    final products = FakeCrudRepository<Product>(seed: [const MapEntry('p1', _product)]);
    final spareparts = FakeCrudRepository<Sparepart>();
    final services = FakeCrudRepository<ServiceItem>();
    addTearDown(products.dispose);
    addTearDown(spareparts.dispose);
    addTearDown(services.dispose);
    await tester.pumpWidget(_host(products: products, spareparts: spareparts, services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-item')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AC Split 1 PK'));
    await tester.pumpAndSettle();
    // Lembar tetap terbuka untuk memilih barang lain; "Selesai" menutupnya.
    await tester.tap(find.byKey(const Key('picker-done')));
    await tester.pumpAndSettle();

    // Rincian biaya terlipat; Total selalu tampil.
    expect(find.text('Subtotal'), findsNothing);
    expect(find.byKey(const Key('cart-total')), findsOneWidget);
    await tester.tap(find.byKey(const Key('cart-detail-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Subtotal'), findsOneWidget);

    // Jumlah 1: tombol kiri = hapus; setelah ditambah jadi tombol kurang.
    expect(find.byKey(const Key('remove-0')), findsOneWidget);
    await tester.tap(find.byKey(const Key('qty-plus-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('qty-minus-0')), findsOneWidget);
    expect(find.byKey(const Key('remove-0')), findsNothing);

    // Kosongkan: batal tidak menghapus, konfirmasi menghapus semua.
    await tester.tap(find.byKey(const Key('clear-cart')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(find.text('AC Split 1 PK'), findsOneWidget);
    await tester.tap(find.byKey(const Key('clear-cart')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('clear-cart-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Keranjang masih kosong.'), findsOneWidget);
  });

  testWidgets('pilih barang: lembar tetap terbuka, jumlah diatur di tempat, stok habis tidak bisa dipilih, Rp 0 ditandai',
      (tester) async {
    _useTallViewport(tester);
    final products = FakeCrudRepository<Product>(seed: [
      const MapEntry('p1', _product),
      MapEntry('p2', _product.copyWith(id: 'p2', name: 'AC Habis', stock: 0)),
      MapEntry('p3', _product.copyWith(id: 'p3', name: 'AC Tanpa Harga', sellPrice: 0)),
    ]);
    final spareparts = FakeCrudRepository<Sparepart>();
    final services = FakeCrudRepository<ServiceItem>();
    addTearDown(products.dispose);
    addTearDown(spareparts.dispose);
    addTearDown(services.dispose);
    await tester.pumpWidget(_host(products: products, spareparts: spareparts, services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-item')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pick-habis-p2')), findsOneWidget);
    expect(find.textContaining('Belum ada harga (Rp 0)'), findsOneWidget);

    // Stok habis: diketuk tidak menambah apa pun.
    await tester.tap(find.text('AC Habis'));
    await tester.pumpAndSettle();
    expect(find.text('Keranjang masih kosong'), findsOneWidget);

    // Tambah: lembar tetap terbuka, tombol + jadi pengatur jumlah.
    await tester.tap(find.byKey(const Key('pick-add-p1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-done')), findsOneWidget);
    expect(find.byKey(const Key('pick-plus-p1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('pick-plus-p1')));
    await tester.pumpAndSettle();
    expect(find.text('1 barang di keranjang'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('picker-total'))).data, 'Rp 7.000.000');

    // Kurangi sampai habis = keluar dari keranjang.
    await tester.tap(find.byKey(const Key('pick-minus-p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick-minus-p1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pick-add-p1')), findsOneWidget);
  });

  testWidgets('Split: satu ketukan menambah Indoor + Outdoor (Outdoor Rp 0); Indoor saja untuk produk yang sama ditolak',
      (tester) async {
    _useTallViewport(tester);
    const indoor = Product(
      id: 'in1',
      name: 'Indoor Daikin 1PK',
      brand: 'Daikin',
      type: 'FTV25',
      pk: 1,
      inverter: false,
      buyPrice: 0,
      sellPrice: 4000000,
      stock: 3,
      category: 'AC 1 PK',
      acRole: 'indoor',
      pairedProductId: 'out1',
      pairedProductName: 'Outdoor Daikin 1PK',
    );
    const outdoor = Product(
      id: 'out1',
      name: 'Outdoor Daikin 1PK',
      brand: 'Daikin',
      type: 'RV25',
      pk: 1,
      inverter: false,
      buyPrice: 0,
      sellPrice: 0,
      stock: 2,
      category: 'AC 1 PK',
      acRole: 'outdoor',
    );
    final products = FakeCrudRepository<Product>(seed: [const MapEntry('in1', indoor), const MapEntry('out1', outdoor)]);
    final spareparts = FakeCrudRepository<Sparepart>();
    final services = FakeCrudRepository<ServiceItem>();
    addTearDown(products.dispose);
    addTearDown(spareparts.dispose);
    addTearDown(services.dispose);

    await tester.pumpWidget(_host(products: products, spareparts: spareparts, services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-item')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Paket siap 2 • Indoor 3 • Outdoor 2', findRichText: true), findsOneWidget);
    await tester.tap(find.byKey(const Key('pick-add-split-in1')));
    await tester.pumpAndSettle();
    expect(find.text('2 barang di keranjang'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('picker-total'))).data, 'Rp 4.000.000');
    // Jumlah Split dibatasi stok sisi terkecil (Outdoor 2).
    await tester.tap(find.byKey(const Key('pick-plus-split-in1')));
    await tester.tap(find.byKey(const Key('pick-plus-split-in1')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('picker-total'))).data, 'Rp 8.000.000');

    await tester.tap(find.text('Indoor'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick-add-unit-in1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('sudah ada di keranjang sebagai bagian Split'), findsOneWidget);
    expect(find.text('2 barang di keranjang'), findsOneWidget);

    await tester.tap(find.byKey(const Key('picker-done')));
    await tester.pumpAndSettle();
    expect(find.text('Rp 0 (ikut harga paket di Indoor)'), findsOneWidget);
    // Hapus satu sisi = pasangannya ikut terhapus.
    await tester.tap(find.byKey(const Key('qty-minus-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('remove-1')));
    await tester.pumpAndSettle();
    expect(find.text('Keranjang masih kosong.'), findsOneWidget);
  });
}
