// Harness sementara: merender daftar Produk AC (yang sesungguhnya) selebar HP (390 px, kerapatan 2x) jadi PNG untuk
// dibandingkan dengan tampilan web di HP, untuk admin dan gudang (hasilnya harus identik).
// Jalankan: flutter test --update-goldens test/product_list_preview_golden.dart
import 'package:epos_ac/core/router/app_router.dart';
import 'package:epos_ac/core/theme/app_theme.dart';
import 'package:epos_ac/data/models/app_user.dart';
import 'package:epos_ac/data/models/product.dart';
import 'package:epos_ac/features/master/master_providers.dart';
import 'package:epos_ac/features/master/product/product_list_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/fake_crud_repository.dart';

Future<void> _loadFont(String family, List<String> assets) async {
  final loader = FontLoader(family);
  for (final a in assets) {
    loader.addFont(rootBundle.load(a));
  }
  await loader.load();
}

Product _p(
  String id,
  String name, {
  String brand = 'Aux',
  String type = 'split',
  String category = 'AC 1 PK',
  String? sku,
  String? model,
  int sellPrice = 3100000,
  int stock = 5,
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
      sku: sku,
      model: model,
      acRole: role,
      pairedProductId: pairedId,
      pairedProductName: pairedName,
      priceInstaller: installer,
      priceReseller: reseller,
    );

// Data contoh yang sama dengan yang dipakai untuk tangkapan layar web (shots-web-produk.cjs).
List<Product> _sample() => [
      _p('a1', 'Aux Seri 104 2 PK', sku: 'PRD-0008', installer: 2980000, reseller: 2860000),
      _p('a2', 'Aux Seri 110 1/2 PK', sku: 'PRD-0014', stock: 1, sellPrice: 3550000),
      _p('a3', 'Aux Seri 116 3/4 PK', sku: 'PRD-0020', stock: 2, sellPrice: 4000000, installer: 3820000, reseller: 3640000),
      _p('o1', 'Daikin RKQ25 Outdoor', brand: 'Daikin', type: '', sku: 'PRD-0001', role: 'outdoor', sellPrice: 0, stock: 2),
      _p('i1', 'Daikin FTKQ25 Split 1 PK Inverter',
          brand: 'Daikin',
          sku: 'PRD-0002',
          role: 'indoor',
          pairedId: 'o1',
          pairedName: 'Daikin RKQ25 Outdoor',
          stock: 3,
          sellPrice: 5850000,
          installer: 5500000,
          reseller: 5300000),
      _p('d1', 'Daikin Seri 106 3/4 PK', brand: 'Daikin', type: 'cassette', sku: 'PRD-0010', stock: 0, sellPrice: 3250000),
    ];

void main() {
  setUpAll(() async {
    await _loadFont('PlusJakartaSans', const [
      'assets/fonts/PlusJakartaSans-Medium.ttf',
      'assets/fonts/PlusJakartaSans-SemiBold.ttf',
      'assets/fonts/PlusJakartaSans-Bold.ttf',
    ]);
    await _loadFont('Inter', const [
      'assets/fonts/Inter-Regular.ttf',
      'assets/fonts/Inter-Medium.ttf',
      'assets/fonts/Inter-SemiBold.ttf',
    ]);
    await _loadFont('JetBrainsMono', const [
      'assets/fonts/JetBrainsMono-Medium.ttf',
      'assets/fonts/JetBrainsMono-Bold.ttf',
    ]);
    // Tanpa ini ikon Material tampil sebagai kotak di tes.
    await _loadFont('MaterialIcons', const ['fonts/MaterialIcons-Regular.otf']);
  });

  Future<void> pump(WidgetTester tester, AppUser user, {double height = 2400}) async {
    tester.view.physicalSize = Size(780, height);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final repo = FakeCrudRepository<Product>(seed: [for (final p in _sample()) MapEntry(p.id, p)]);
    addTearDown(repo.dispose);
    final router = GoRouter(
      initialLocation: '/products',
      routes: [GoRoute(path: '/products', builder: (_, __) => const ProductListScreen())],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserProvider.overrideWith((ref) => Stream.value(user)),
        productRepositoryProvider.overrideWithValue(repo),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  const admin = AppUser(uid: 'a', email: 'a@x', displayName: 'Admin', role: UserRole.admin);
  const gudang = AppUser(uid: 'g', email: 'g@x', displayName: 'Gudang', role: UserRole.gudang);

  for (final entry in {'admin': admin, 'gudang': gudang}.entries) {
    testWidgets('daftar Produk AC (${entry.key})', (tester) async {
      await pump(tester, entry.value);
      await expectLater(find.byType(ProductListScreen), matchesGoldenFile('preview_produk_${entry.key}_1_daftar.png'));
    });

    testWidgets('daftar Produk AC, Outdoor dibuka (${entry.key})', (tester) async {
      await pump(tester, entry.value);
      await tester.tap(find.byKey(const Key('produk-outdoor-toggle-i1')));
      await tester.pumpAndSettle();
      await expectLater(
          find.byType(ProductListScreen), matchesGoldenFile('preview_produk_${entry.key}_2_outdoor.png'));
    });
  }

  // Layar HP biasa (390 x 760): menu titik tiga dan lembar "Cara kerja".
  testWidgets('menu titik tiga', (tester) async {
    await pump(tester, admin, height: 1520);
    await tester.tap(find.byKey(const Key('produk-menu-i1')));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('preview_produk_3_menu.png'));
  });

  testWidgets('lembar Cara kerja', (tester) async {
    await pump(tester, admin, height: 1520);
    await tester.tap(find.byKey(const Key('produk-panduan')));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('preview_produk_4_panduan.png'));
  });

  testWidgets('layar pertama HP', (tester) async {
    await pump(tester, admin, height: 1520);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('preview_produk_0_layar_pertama.png'));
  });
}
