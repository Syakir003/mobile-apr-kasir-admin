import 'package:epos_ac/core/router/app_router.dart';
import 'package:epos_ac/data/models/app_user.dart';
import 'package:epos_ac/data/models/sparepart.dart';
import 'package:epos_ac/features/master/master_providers.dart';
import 'package:epos_ac/features/master/sparepart/sparepart_filters.dart';
import 'package:epos_ac/features/master/sparepart/sparepart_list_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

// Daftar Sparepart disamakan dengan Produk AC (2026-12-10): kartu, lencana stok berwarna, filter status/kategori.

Sparepart _s(String id, String name,
        {String sku = '', String cat = '', String unit = 'pcs', int price = 10000, num stock = 10, num min = 0,
        bool active = true, bool pending = false, String mode = 'biasa', String pack = '', num? size, int pp = 0,
        int? installer}) =>
    Sparepart(
      id: id,
      name: name,
      sku: sku,
      category: cat,
      unit: unit,
      buyPrice: 0,
      sellPrice: price,
      stock: stock,
      minStock: min,
      active: active,
      pendingPrice: pending,
      trackingMode: mode,
      packUnit: pack,
      packSize: size,
      sellPricePack: pp,
      priceInstaller: installer,
    );

final _freon = _s('1', 'Freon R32', sku: 'SP-1', cat: 'Gas', unit: 'kg', price: 180000, stock: 18, min: 5,
    mode: 'gabungan', pack: 'tabung', size: 10, pp: 1600000, installer: 170000);
final _bracket = _s('2', 'Bracket Outdoor', cat: 'Aksesoris', unit: 'set', stock: 2, min: 5);
final _pipa = _s('3', 'Pipa AC', cat: 'Pipa', unit: 'meter', stock: 0, mode: 'gulungan', pack: 'roll');
final _kabel = _s('4', 'Kabel Eterna', cat: 'Elektrikal', active: false, pending: true, price: 0);
final _lama = _s('5', 'Kapasitor lama', cat: 'Elektrikal', active: false);

Future<void> _pump(WidgetTester tester, UserRole role) async {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider
          .overrideWith((ref) => Stream.value(AppUser(uid: 'u', email: 'e', displayName: 'U', role: role))),
      sparepartListProvider.overrideWith((ref) => Stream.value([_freon, _bracket, _pipa, _kabel, _lama])),
    ],
    child: MaterialApp.router(
      routerConfig: GoRouter(routes: [GoRoute(path: '/', builder: (_, __) => const SparepartListScreen())]),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('aturan daftar', () {
    test('teks stok: kemasan + eceran, menipis, habis', () {
      expect(sparepartStockText(_freon), '1 tabung + 8 kg');
      expect(stockLevelOf(_freon), SparepartStockLevel.aman);
      expect(sparepartStockText(_bracket), 'Menipis: 2 set');
      expect(sparepartStockText(_pipa), 'Habis');
      expect(packTag(_freon), 'Tabung 10 kg');
      expect(packTag(_pipa), 'Per roll');
      expect(packTag(_bracket), isNull);
    });

    test('status Aktif ikut menampilkan yang menunggu harga; cari nama/SKU/kategori; filter kategori', () {
      final all = [_freon, _bracket, _pipa, _kabel, _lama];
      List<String> names(SparepartPage p) => [for (final s in p.items) s.name];
      expect(names(buildSparepartPage(all: all, status: SparepartStatusFilter.aktif, query: '', page: 1)),
          ['Bracket Outdoor', 'Freon R32', 'Kabel Eterna', 'Pipa AC']);
      expect(names(buildSparepartPage(all: all, status: SparepartStatusFilter.nonaktif, query: '', page: 1)),
          ['Kabel Eterna', 'Kapasitor lama']);
      expect(names(buildSparepartPage(all: all, status: SparepartStatusFilter.semua, query: 'sp-1', page: 1)),
          ['Freon R32']);
      expect(
          names(buildSparepartPage(
              all: all, status: SparepartStatusFilter.semua, query: '', category: 'Elektrikal', page: 1)),
          ['Kabel Eterna', 'Kapasitor lama']);
    });
  });

  testWidgets('admin: harga, harga utuh & Installer, lencana stok, menu titik tiga', (tester) async {
    await _pump(tester, UserRole.admin);
    expect(find.text('4 barang'), findsOneWidget);
    expect(find.text('1 tabung + 8 kg'), findsOneWidget);
    expect(find.text('Menipis: 2 set'), findsOneWidget);
    expect(find.text('Habis'), findsOneWidget);
    expect(find.text('Menunggu harga'), findsOneWidget);
    expect(find.textContaining('Utuh Rp 1.600.000/tabung'), findsOneWidget);
    expect(find.textContaining('Installer Rp 170.000'), findsOneWidget);
    expect(find.byKey(const Key('sparepart-tag-1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('sparepart-menu-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sparepart-ubah-1')), findsOneWidget);
    expect(find.text('Stok & Barang Masuk'), findsNothing); // sama dengan ketuk kartu, dibuang
    expect(find.text('Nonaktifkan'), findsOneWidget);
  });

  testWidgets('gudang: tanpa harga dan tanpa menu, stok tetap tampil', (tester) async {
    await _pump(tester, UserRole.gudang);
    expect(find.textContaining('Rp '), findsNothing);
    expect(find.byKey(const Key('sparepart-menu-1')), findsNothing);
    expect(find.text('1 tabung + 8 kg'), findsOneWidget);
    expect(find.byKey(const Key('sparepart-tambah')), findsOneWidget);
  });
}
