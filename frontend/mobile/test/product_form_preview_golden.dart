// Harness sementara: merender form Tambah/Edit Produk AC (yang sesungguhnya) selebar HP (390 px, kerapatan 2x) jadi PNG
// untuk diperiksa Dennis. PNG tidak di-commit.
// Jalankan: flutter test --update-goldens test/product_form_preview_golden.dart
import 'package:epos_ac/core/theme/app_theme.dart';
import 'package:epos_ac/features/master/product/detail/product_detail_data.dart';
import 'package:epos_ac/features/master/product/product_form_screen.dart';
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

Map<String, dynamic> _p(String id, String name, {String? role, String? paired, String sell = '5850000'}) => {
      'id': id,
      'name': name,
      'brand': 'Daikin',
      'model': 'FTKQ25',
      'type': 'split',
      'category': null,
      'pk': '1',
      'inverter': true,
      'btu': 9000,
      'watt': 660,
      'warranty': '1 tahun unit, 5 tahun kompresor',
      'description': null,
      'sellPrice': sell,
      'priceInstaller': '5600000',
      'priceReseller': null,
      'priceSingle': role == 'outdoor' ? '2000000' : '4000000',
      'active': true,
      'acRole': role,
      'pairedProductId': paired,
      'pairedWithMe': <Map>[],
      'stock': 2,
    };

final _products = {
  'in': _p('in', 'Daikin FTKQ25 1 PK', role: 'indoor', paired: 'out'),
  'out': _p('out', 'Daikin RKQ25 Outdoor', role: 'outdoor', sell: '0'),
  'p1': _p('p1', 'Daikin FTKQ25 1 PK', role: 'indoor'),
  'o1': _p('o1', 'Daikin RKQ25 Outdoor', role: 'outdoor', sell: '0'),
  'o2': _p('o2', 'Aux Outdoor 1 PK', sell: '0'),
};

Future<dynamic> _api(String method, String path, [Object? body]) async {
  if (path == '/products?status=active') return _products.values.toList();
  return _products[path.split('/').last];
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

  Future<void> pump(WidgetTester tester, String location, {double height = 4400}) async {
    tester.view.physicalSize = Size(780, height);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(initialLocation: location, routes: [
      GoRoute(
        path: '/products',
        builder: (_, __) => const Scaffold(),
        routes: [
          GoRoute(path: 'new', builder: (_, __) => const ProductFormScreen()),
          GoRoute(path: ':id/edit', builder: (_, s) => ProductFormScreen(productId: s.pathParameters['id'])),
        ],
      ),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [productDetailApiProvider.overrideWithValue(_api)],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router, debugShowCheckedModeBanner: false),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String key, String text) async {
    await tester.enterText(find.descendant(of: find.byKey(Key(key)), matching: find.byType(EditableText)), text);
    await tester.pump();
  }

  Future<void> shot(WidgetTester tester, String name) =>
      expectLater(find.byType(MaterialApp), matchesGoldenFile('preview_form_$name.png'));

  testWidgets('tambah indoor', (tester) async {
    await pump(tester, '/products/new', height: 1520);
    await shot(tester, '1_tambah_layar_pertama');
  });

  testWidgets('tambah split dengan stok', (tester) async {
    await pump(tester, '/products/new');
    await tester.tap(find.byKey(const Key('mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Split - Indoor + Outdoor sekaligus').last);
    await tester.pumpAndSettle();
    await type(tester, 'brand', 'Daikin');
    await type(tester, 'model', 'FTKQ25');
    await type(tester, 'pk', '1');
    await type(tester, 'sellPrice', '5850000');
    await type(tester, 'outdoor-name', 'Daikin RKQ25 Outdoor');
    await type(tester, 'stock', '2');
    await type(tester, 'stock-outdoor', '3');
    await type(tester, 'buyPrice', '6000000');
    await shot(tester, '2_tambah_split_penuh');
    await tester.ensureVisible(find.byKey(const Key('buyPrice-warning')));
    await tester.pumpAndSettle();
    await shot(tester, '2b_tambah_split_stok_awal');
  });

  testWidgets('edit berpasangan', (tester) async {
    await pump(tester, '/products/in/edit');
    await shot(tester, '3_edit_berpasangan');
  });

  testWidgets('edit pilih outdoor', (tester) async {
    await pump(tester, '/products/p1/edit', height: 1520);
    await tester.ensureVisible(find.byKey(const Key('pair-buka')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pair-buka')));
    await tester.pumpAndSettle();
    await shot(tester, '4_lembar_pilih_outdoor');
  });
}
