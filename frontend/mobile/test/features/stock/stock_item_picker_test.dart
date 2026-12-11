import 'package:epos_ac/core/theme/app_theme.dart';
import 'package:epos_ac/features/stock/product_opname.dart';
import 'package:epos_ac/features/stock/stock_opname_screen.dart';
import 'package:epos_ac/features/stock/stock_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Stock Opname: pilih barang lewat lembar dengan kolom cari (seperti web), produk AC berlabel Indoor/Outdoor dari
// data sistem karena Indoor dan Outdoor bermodel sama bisa bernama persis sama.

const _in = StockRow(id: 'in', kind: 'product', name: 'Daikin FVC85AV14 3 PK', stock: 3, acRole: 'indoor');
const _out = StockRow(id: 'out', kind: 'product', name: 'Daikin FVC85AV14 3 PK', stock: 4, acRole: 'outdoor');
const _window = StockRow(id: 'win', kind: 'product', name: 'Sharp Window 1 PK', stock: 2);
const _freon = StockRow(id: 's1', kind: 'sparepart', name: 'Freon R32', stock: 10);
const _freon22 = StockRow(id: 's3', kind: 'sparepart', name: 'Freon R22', stock: 6);
const _pipa = StockRow(id: 's2', kind: 'sparepart', name: 'Pipa AC 1/4 - 3/8', stock: 30, batchTracked: true);

Future<void> _pump(WidgetTester t) async {
  t.view.physicalSize = const Size(400, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      stockOverviewProvider.overrideWith((ref) async =>
          (products: const [_in, _out, _window], spareparts: const [_freon, _freon22, _pipa], movements: const <MovementRow>[])),
      productReservedProvider.overrideWith((ref, id) async => 0),
    ],
    child: MaterialApp(theme: AppTheme.light(), home: const StockOpnameScreen()),
  ));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('sparepart: kolom cari menyaring daftar, ketuk baris memilih barangnya', (t) async {
    await _pump(t);
    await t.tap(find.byKey(const Key('opname-item')));
    await t.pumpAndSettle();
    expect(find.text('3 dari 3 barang'), findsOneWidget);
    expect(find.text('per gulungan'), findsOneWidget);

    await t.enterText(find.byKey(const Key('stock-picker-search')), 'freon');
    await t.pumpAndSettle();
    expect(find.text('2 dari 3 barang'), findsOneWidget);
    expect(find.text('Pipa AC 1/4 - 3/8'), findsNothing);

    await t.enterText(find.byKey(const Key('stock-picker-search')), 'r32');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('stock-pick-s1')));
    await t.pumpAndSettle();
    expect(find.text('Freon R32 · stok 10'), findsOneWidget);
  });

  testWidgets('produk AC: label Indoor/Outdoor dari data sistem, ikut tampil setelah dipilih', (t) async {
    await _pump(t);
    await t.tap(find.byKey(const Key('opname-tab-product')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('opname-product')));
    await t.pumpAndSettle();

    expect(find.text('Daikin FVC85AV14 3 PK'), findsNWidgets(2));
    expect(find.text('Indoor'), findsOneWidget);
    expect(find.text('Outdoor'), findsOneWidget);
    expect(find.text('stok 4 unit'), findsOneWidget);

    await t.tap(find.byKey(const Key('stock-pick-out')));
    await t.pumpAndSettle();
    expect(find.text('Daikin FVC85AV14 3 PK · Outdoor · stok 4 unit'), findsOneWidget);
    expect(find.textContaining('Tercatat tersedia: 4 unit'), findsOneWidget);
  });

  testWidgets('pencarian tanpa hasil', (t) async {
    await _pump(t);
    await t.tap(find.byKey(const Key('opname-item')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('stock-picker-search')), 'kompresor');
    await t.pumpAndSettle();
    expect(find.text('Barang tidak ditemukan.'), findsOneWidget);
  });
}
