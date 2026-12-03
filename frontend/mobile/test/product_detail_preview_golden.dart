// Harness sementara: merender halaman detail Produk AC (yang sesungguhnya) selebar HP (390 px, kerapatan 2x) jadi PNG
// untuk diperiksa Dennis. PNG tidak di-commit.
// Jalankan: flutter test --update-goldens test/product_detail_preview_golden.dart
import 'package:epos_ac/core/theme/app_theme.dart';
import 'package:epos_ac/features/master/product/detail/label_pick_screen.dart';
import 'package:epos_ac/features/master/product/detail/product_detail_data.dart';
import 'package:epos_ac/features/master/product/detail/product_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<void> _loadFont(String family, List<String> assets) async {
  final loader = FontLoader(family);
  for (final a in assets) {
    loader.addFont(rootBundle.load(a));
  }
  await loader.load();
}

const _indoor = {
  'id': 'in',
  'name': 'Daikin FTKQ25 Split 1 PK Inverter',
  'brand': 'Daikin',
  'stock': 3,
  'sellPrice': '5850000',
  'acRole': 'indoor',
  'pairedProductId': 'out',
  'pairedProduct': {'id': 'out', 'name': 'Daikin RKQ25 Outdoor'},
  'pairedWithMe': <Map>[],
};
const _outdoor = {
  'id': 'out',
  'name': 'Daikin RKQ25 Outdoor',
  'brand': 'Daikin',
  'stock': 2,
  'sellPrice': '0',
  'acRole': 'outdoor',
  'pairedProductId': null,
  'pairedProduct': null,
  'pairedWithMe': [
    {'id': 'in', 'name': 'Daikin FTKQ25 Split 1 PK Inverter'},
  ],
};
const _single = {
  'id': 'p1',
  'name': 'Aux Seri 104 2 PK',
  'brand': 'Aux',
  'stock': 5,
  'sellPrice': '3100000',
  'acRole': null,
  'pairedProductId': null,
  'pairedProduct': null,
  'pairedWithMe': <Map>[],
};

Map<String, dynamic> _batch(String id, String ref, String name, String? role, String? group, String date,
        {String? buy, int stock = 1, String? supplier}) =>
    {
      'id': id,
      'refId': ref,
      'unitName': name,
      'unitRole': role,
      'pairGroupId': group,
      'supplierName': supplier,
      'buyPrice': buy,
      // Backend menyimpan harga jual batch produk 0 (paket); lembar modal memakai harga produk.
      'sellPrice': '0',
      'stock': stock,
      'createdAt': '${date}T03:00:00.000Z',
    };

final _pairBatches = [
  _batch('b1', 'in', 'Daikin FTKQ25 Split 1 PK Inverter', 'indoor', 'g1', '2026-11-20',
      buy: '4200000', stock: 2, supplier: 'PT Sinar Dingin'),
  _batch('b2', 'out', 'Daikin RKQ25 Outdoor', 'outdoor', 'g1', '2026-11-20',
      buy: '0', stock: 1, supplier: 'PT Sinar Dingin'),
  _batch('b3', 'out', 'Daikin RKQ25 Outdoor', 'outdoor', 'g2', '2026-11-28', stock: 1, supplier: 'PT Sinar Dingin'),
  _batch('b4', 'in', 'Daikin FTKQ25 Split 1 PK Inverter', 'indoor', 'g3', '2026-12-02', stock: 1),
];

final _singleBatches = [
  _batch('s1', 'p1', 'Aux Seri 104 2 PK', null, null, '2026-11-15', buy: '2700000', stock: 3, supplier: 'CV Aux'),
  _batch('s2', 'p1', 'Aux Seri 104 2 PK', null, null, '2026-12-01', stock: 2),
];

final _units = [
  for (var i = 1; i <= 5; i++)
    {
      'id': 'u$i',
      'unitCode': 'STK-20261120-000$i',
      'qrToken': 'qr$i',
      'status': i == 5 ? 'reserved' : 'di_gudang',
      'unitName': i.isOdd ? 'Daikin FTKQ25 Split 1 PK Inverter' : 'Daikin RKQ25 Outdoor',
      'unitRole': i.isOdd ? 'indoor' : 'outdoor',
      'batchId': i.isOdd ? 'b1' : 'b2',
      'supplierName': 'PT Sinar Dingin',
      'receivedAt': '2026-11-20T03:00:00.000Z',
    },
];

Future<dynamic> _api(String method, String path, [Object? body]) async {
  final uri = Uri.parse(path);
  return switch (uri.path) {
    '/products/in' => _indoor,
    '/products/out' => _outdoor,
    '/products/p1' => _single,
    '/products/p1/batches' => _singleBatches,
    '/products/in/batches' || '/products/out/batches' => _pairBatches,
    '/stock/batches/b1/units' => [
        for (var i = 1; i <= 2; i++) {'id': 'u$i', 'unitCode': 'STK-20261120-000$i', 'qrToken': 'qr$i'},
      ],
    _ => _units,
  };
}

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
    await _loadFont('MaterialIcons', const ['fonts/MaterialIcons-Regular.otf']);
  });

  Future<void> pump(WidgetTester tester, String id, {double height = 1520}) async {
    tester.view.physicalSize = Size(780, height);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(initialLocation: '/products/$id', routes: [
      GoRoute(
        path: '/products/:id',
        builder: (_, s) =>
            ProductDetailScreen(key: ValueKey(s.pathParameters['id']), productId: s.pathParameters['id']!),
      ),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        productDetailApiProvider.overrideWithValue(_api),
        stockLabelPrinterProvider.overrideWithValue((_) async {}),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router, debugShowCheckedModeBanner: false),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> shot(WidgetTester tester, String name) =>
      expectLater(find.byType(MaterialApp), matchesGoldenFile('preview_detail_$name.png'));

  testWidgets('paket per batch', (tester) async {
    await pump(tester, 'in', height: 2000);
    await shot(tester, '1_paket');
  });

  testWidgets('outdoor milik paket', (tester) async {
    await pump(tester, 'out', height: 2000);
    await shot(tester, '2_outdoor');
  });

  testWidgets('produk biasa', (tester) async {
    await pump(tester, 'p1');
    await shot(tester, '3_biasa');
  });

  testWidgets('per unit', (tester) async {
    await pump(tester, 'in', height: 2000);
    await tester.tap(find.byKey(const Key('detail-per-unit')));
    await tester.pumpAndSettle();
    await shot(tester, '4_per_unit');
  });

  testWidgets('barang masuk paket', (tester) async {
    await pump(tester, 'in');
    await tester.tap(find.byKey(const Key('detail-barang-masuk')));
    await tester.pumpAndSettle();
    await shot(tester, '5_barang_masuk');
  });

  testWidgets('lembar ubah modal', (tester) async {
    await pump(tester, 'in');
    await tester.tap(find.byKey(const Key('batch-ubah-modal-b1')));
    await tester.pumpAndSettle();
    await shot(tester, '6_ubah_modal');
  });

  testWidgets('pilih label', (tester) async {
    await pump(tester, 'in');
    await tester.tap(find.byKey(const Key('batch-label-b1')));
    await tester.pumpAndSettle();
    await shot(tester, '7_label');
  });
}
