import 'package:epos_ac/features/master/product/detail/label_pick_screen.dart';
import 'package:epos_ac/features/master/product/detail/product_detail_data.dart';
import 'package:epos_ac/features/master/product/detail/product_detail_screen.dart';
import 'package:epos_ac/features/stock/stock_label_pdf.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

// Halaman detail Produk AC Flutter (Langkah 2), dibandingkan dengan perilaku product-detail-client.tsx web.
// Spec: docs/superpowers/specs/2026-12-03-produk-ac-flutter-samakan-web-design.md §9.

const _indoor = {
  'id': 'in',
  'name': 'Daikin FTKQ25',
  'brand': 'Daikin',
  'stock': 3,
  'sellPrice': '5850000',
  'acRole': 'indoor',
  'pairedProductId': 'out',
  'pairedProduct': {'id': 'out', 'name': 'Daikin RKQ25'},
  'pairedWithMe': <Map>[],
};
const _outdoor = {
  'id': 'out',
  'name': 'Daikin RKQ25',
  'brand': 'Daikin',
  'stock': 2,
  'sellPrice': '0',
  'acRole': 'outdoor',
  'pairedProductId': null,
  'pairedProduct': null,
  'pairedWithMe': [
    {'id': 'in', 'name': 'Daikin FTKQ25'},
  ],
};
const _single = {
  'id': 'p1',
  'name': 'Aux Seri 104',
  'brand': null,
  'stock': 0,
  'sellPrice': '3100000',
  'acRole': null,
  'pairedProductId': null,
  'pairedProduct': null,
  'pairedWithMe': <Map>[],
};

Map<String, dynamic> _batch(String id, String ref, String name, String? role, String? group,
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
      'createdAt': '2026-12-02T03:00:00.000Z',
    };

/// Barang masuk paket (g1: Indoor + Outdoor), Outdoor susulan (g2: tanpa Indoor), dan stok Indoor lama tanpa kelompok.
final _pairBatches = [
  _batch('b1', 'in', 'Daikin FTKQ25', 'indoor', 'g1', buy: '4200000', stock: 3, supplier: 'PT Sinar'),
  _batch('b2', 'out', 'Daikin RKQ25', 'outdoor', 'g1', buy: '0', stock: 2, supplier: 'PT Sinar'),
  _batch('b3', 'out', 'Daikin RKQ25', 'outdoor', 'g2', stock: 1),
  _batch('b4', 'in', 'Daikin FTKQ25', 'indoor', null, stock: 1),
];

/// 30 unit: genap Indoor, ganjil Outdoor.
final _units = [
  for (var i = 1; i <= 30; i++)
    {
      'id': 'u$i',
      'unitCode': 'STK-${i.toString().padLeft(4, '0')}',
      'qrToken': 'qr$i',
      'status': 'di_gudang',
      'unitName': i.isEven ? 'Daikin FTKQ25' : 'Daikin RKQ25',
      'unitRole': i.isEven ? 'indoor' : 'outdoor',
      'batchId': i.isEven ? 'b1' : 'b2',
      'supplierName': i <= 3 ? 'CV Maju' : 'PT Sinar',
      'receivedAt': '2026-12-02T03:00:00.000Z',
    },
];

final _batchUnits = [
  {'id': 'u2', 'unitCode': 'STK-0002', 'qrToken': 'qr2'},
  {'id': 'u4', 'unitCode': 'STK-0004', 'qrToken': 'qr4'},
  {'id': 'u6', 'unitCode': 'STK-0006', 'qrToken': 'qr6'},
];

typedef _Call = ({String method, String path, Object? body});

class _Server {
  final calls = <_Call>[];
  final printed = <List<StockLabel>>[];

  /// Jawaban POST /stock/in dan PUT modal, dipakai berurutan (yang terakhir diulang).
  List<Map<String, dynamic>> stockInReplies = [
    {'status': 'ok', 'batchId': 'b9', 'qty': 2, 'name': 'Daikin FTKQ25'},
  ];
  List<Map<String, dynamic>> costReplies = [
    {'status': 'ok', 'updatedInvoiceNumbers': <String>[]},
  ];

  List<_Call> sent(String method) => [
        for (final c in calls)
          if (c.method == method) c
      ];

  Future<dynamic> call(String method, String path, [Object? body]) async {
    calls.add((method: method, path: path, body: body));
    Map<String, dynamic> next(List<Map<String, dynamic>> replies) =>
        replies.length > 1 ? replies.removeAt(0) : replies.first;
    if (method == 'POST') return next(stockInReplies);
    if (method == 'PUT') return next(costReplies);
    final uri = Uri.parse(path);
    return switch (uri.path) {
      '/products/in' => _indoor,
      '/products/out' => _outdoor,
      '/products/p1' => _single,
      '/products/p1/batches' || '/products/p1/units' => <Map>[],
      '/products/in/batches' || '/products/out/batches' => _pairBatches,
      '/products/in/units' || '/products/out/units' => uri.queryParameters['status'] == 'keluar' ? <Map>[] : _units,
      '/stock/batches/b1/units' => _batchUnits,
      _ => throw StateError('GET tak terduga: $path'),
    };
  }
}

Future<_Server> _pump(WidgetTester tester, String id, {_Server? server}) async {
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final s = server ?? _Server();
  final router = GoRouter(initialLocation: '/products/$id', routes: [
    GoRoute(
      path: '/products/:id',
      builder: (_, st) =>
          ProductDetailScreen(key: ValueKey(st.pathParameters['id']), productId: st.pathParameters['id']!),
    ),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      productDetailApiProvider.overrideWithValue(s.call),
      stockLabelPrinterProvider.overrideWithValue((labels) async => s.printed.add(labels)),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return s;
}

Finder _input(String key) => find.descendant(of: find.byKey(Key(key)), matching: find.byType(EditableText));

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  group('data', () {
    test('groupBatches: pairGroupId sama jadi satu kelompok, urutan kemunculan pertama', () {
      final groups = groupBatches([for (final b in _pairBatches) DetailBatch(b)]);
      expect([
        for (final g in groups) g.map((b) => b.id).toList()
      ], [
        ['b1', 'b2'],
        ['b3'],
        ['b4'],
      ]);
    });

    test('filterUnits: semua kata harus cocok, saring jenis; pageOf 25 per halaman', () {
      final units = [for (final u in _units) DetailUnit(u)];
      expect(filterUnits(units, search: 'cv stk-0002').map((u) => u.id), ['u2']);
      expect(filterUnits(units, role: 'outdoor').length, 15);
      final p2 = pageOf(units, 2);
      expect((p2.items.length, p2.page, p2.totalPages), (5, 2, 2));
      expect(pageOf(units, 9).page, 2);
      expect(pageOf(<int>[], 1).totalPages, 1);
    });

    test('formatModal dan formatDateId sama dengan web', () {
      expect(formatModal(null), 'Belum diisi');
      expect(formatModal(0), 'Rp 0');
      expect(formatDateId(DateTime(2026, 12, 3)), '03 Des 2026');
    });

    test('label 70 x 50 mm, margin 3 mm', () {
      expect(stockLabelPageFormat.width, closeTo(70 * 72 / 25.4, 0.01));
      expect(stockLabelPageFormat.height, closeTo(50 * 72 / 25.4, 0.01));
      expect(stockLabelPageFormat.marginLeft, closeTo(3 * 72 / 25.4, 0.01));
    });
  });

  group('kepala', () {
    testWidgets('paket: judul gabungan, stok Indoor/Outdoor, harga paket, tautan ke Outdoor', (tester) async {
      await _pump(tester, 'in');
      expect(find.byKey(const Key('detail-judul')), findsOneWidget);
      expect(find.text('Daikin FTKQ25 + Daikin RKQ25'), findsOneWidget);
      expect(find.text('Detail Produk AC'), findsOneWidget);
      expect(find.text('Indoor: 3 unit'), findsOneWidget);
      expect(find.text('Outdoor: 2 unit'), findsOneWidget);
      expect(find.text('Harga Paket (Split): Rp 5.850.000'), findsOneWidget);
      expect(find.text('Barang Masuk Paket'), findsOneWidget);

      await _tap(tester, 'detail-link-outdoor');
      expect(find.textContaining('Unit ini Outdoor dari paket'), findsOneWidget);
    });

    testWidgets('Outdoor milik paket: harga satuan diisi kasir, restock lewat paket', (tester) async {
      await _pump(tester, 'out');
      expect(find.text('2 unit'), findsWidgets); // badge stok + baris batch
      expect(find.text('Harga satuan: diisi kasir saat dijual'), findsOneWidget);
      expect(find.text('Outdoor'), findsWidgets);
      expect(find.byKey(const Key('detail-barang-masuk')), findsNothing);

      await _tap(tester, 'detail-restock-paket');
      expect(find.text('Harga Paket (Split): Rp 5.850.000'), findsOneWidget);
    });

    testWidgets('produk biasa: belum ada stok, harga jual, batch kosong, Tambah Batch Baru', (tester) async {
      await _pump(tester, 'p1');
      expect(find.text('Belum ada stok'), findsOneWidget);
      expect(find.text('Harga Jual: Rp 3.100.000'), findsOneWidget);
      expect(find.byKey(const Key('detail-batch-kosong')), findsOneWidget);
      expect(find.text('Tambah Batch Baru'), findsOneWidget);
    });
  });

  group('Per Batch', () {
    testWidgets('paket: modal per paket, Outdoor susulan tanpa modal, stok lama Isi modal', (tester) async {
      await _pump(tester, 'in');
      String modal(String id) => tester.widget<Text>(find.byKey(Key('batch-modal-$id'))).textSpan!.toPlainText();
      expect(modal('b1'), 'Modal Rp 4.200.000 per paket');
      expect(modal('b3'), 'Modal - per paket');
      expect(modal('b4'), 'Modal Belum diisi');
      expect(find.text('Ubah modal'), findsOneWidget); // b1
      expect(find.text('Isi modal'), findsOneWidget); // b4
      expect(find.byKey(const Key('batch-ubah-modal-b3')), findsNothing);
      expect(find.text('3 unit'), findsOneWidget);
      expect(find.text('PT Sinar'), findsNothing);
      expect(find.text('02 Des 2026 • PT Sinar'), findsOneWidget);
      expect(find.byKey(const Key('batch-label-b2')), findsOneWidget);
    });

    testWidgets('halaman Outdoor milik paket: tautan modal hanya di kelompok yang punya Indoor', (tester) async {
      await _pump(tester, 'out');
      expect(find.byKey(const Key('batch-ubah-modal-b1')), findsOneWidget);
      expect(find.byKey(const Key('batch-ubah-modal-b3')), findsNothing);
      expect(find.byKey(const Key('batch-ubah-modal-b4')), findsNothing);
    });
  });

  group('Per Unit', () {
    testWidgets('25 per halaman, cari, saring jenis dan status', (tester) async {
      final s = await _pump(tester, 'in');
      await _tap(tester, 'detail-per-unit');
      expect(s.calls.last.path, '/products/in/units?includePair=1&status=di_gudang');
      expect(find.text('Halaman 1 dari 2 (30 unit)'), findsOneWidget);
      expect(find.byKey(const Key('unit-u25')), findsOneWidget);
      expect(find.byKey(const Key('unit-u26')), findsNothing);

      await _tap(tester, 'unit-berikutnya');
      expect(find.text('Halaman 2 dari 2 (30 unit)'), findsOneWidget);
      expect(find.byKey(const Key('unit-u30')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('unit-cari')), 'cv maju');
      await tester.pumpAndSettle();
      expect(find.text('Halaman 1 dari 1 (3 unit)'), findsOneWidget);

      await _tap(tester, 'unit-role-indoor');
      expect(find.text('Halaman 1 dari 1 (1 unit)'), findsOneWidget);
      expect(find.byKey(const Key('unit-u2')), findsOneWidget);

      await _tap(tester, 'unit-status-keluar');
      expect(s.calls.last.path, '/products/in/units?includePair=1&status=keluar');
      expect(find.text('Tidak ada unit yang cocok dengan pencarian.'), findsOneWidget);
    });

    testWidgets('produk biasa tidak punya saring jenis', (tester) async {
      await _pump(tester, 'p1');
      await _tap(tester, 'detail-per-unit');
      expect(find.byKey(const Key('unit-role-all')), findsNothing);
    });
  });

  group('Barang Masuk', () {
    testWidgets('paket: validasi jumlah, Outdoor susulan dengan modal kosong (tidak dikirim)', (tester) async {
      final s = await _pump(tester, 'in');
      s.stockInReplies = [
        {'status': 'ok', 'batchId': null, 'outdoorBatchId': 'b8', 'outdoorQty': 2, 'outdoorName': 'Daikin RKQ25'},
      ];
      await _tap(tester, 'detail-barang-masuk');
      expect(find.text('Modal Paket (Indoor + Outdoor)'), findsOneWidget);

      await _tap(tester, 'stockin-simpan');
      expect(find.text('Qty wajib diisi'), findsOneWidget);
      await tester.enterText(_input('stockin-qty'), '0');
      await _tap(tester, 'stockin-simpan');
      expect(find.text('Isi jumlah Indoor atau Outdoor (minimal salah satu)'), findsOneWidget);
      expect(s.sent('POST'), isEmpty);

      await tester.enterText(_input('stockin-outdoor-qty'), '2');
      await tester.enterText(_input('stockin-supplier'), ' PT Sinar ');
      await _tap(tester, 'stockin-simpan');
      expect(s.sent('POST').single.path, '/stock/in');
      expect(s.sent('POST').single.body, {
        'kind': 'product',
        'refId': 'in',
        'qty': 0,
        'supplierName': 'PT Sinar',
        'pairMode': 'lengkap',
        'outdoorRefId': 'out',
        'outdoorQty': 2,
      });
      expect(find.text('2 unit Daikin RKQ25 siap dicetak labelnya'), findsOneWidget);
      expect(find.byKey(const Key('stockin-label-indoor')), findsNothing);

      await _tap(tester, 'stockin-selesai');
      expect(find.byKey(const Key('detail-barang-masuk')), findsOneWidget);
    });

    testWidgets('produk biasa: minimal 1, modal 0 dikirim 0, catatan', (tester) async {
      final s = await _pump(tester, 'p1');
      await _tap(tester, 'detail-barang-masuk');
      expect(find.text('Harga Modal'), findsOneWidget);
      expect(find.byKey(const Key('stockin-outdoor-qty')), findsNothing);
      await tester.enterText(_input('stockin-qty'), '0');
      await _tap(tester, 'stockin-simpan');
      expect(find.text('Qty harus bilangan bulat, minimal 1'), findsOneWidget);

      await tester.enterText(_input('stockin-qty'), '2');
      await tester.enterText(_input('stockin-buyprice'), '0');
      await tester.enterText(_input('stockin-note'), 'kiriman Senin');
      await _tap(tester, 'stockin-simpan');
      expect(s.sent('POST').single.body, {
        'kind': 'product',
        'refId': 'p1',
        'qty': 2,
        'buyPrice': 0,
        'note': 'kiriman Senin',
      });
      expect(find.text('2 unit Daikin FTKQ25 siap dicetak labelnya'), findsOneWidget);
    });

    testWidgets('modal tidak di bawah harga jual: dialog lalu Tetap Simpan mengirim confirmOverride', (tester) async {
      final s = await _pump(tester, 'p1');
      s.stockInReplies = [
        {
          'status': 'confirm_required',
          'warnings': [
            {'buyPrice': 3200000, 'sellPrice': 3100000, 'effectivePrice': 3100000},
          ],
        },
        {'status': 'ok', 'batchId': 'b9', 'qty': 1, 'name': 'Aux Seri 104'},
      ];
      await _tap(tester, 'detail-barang-masuk');
      await tester.enterText(_input('stockin-qty'), '1');
      await tester.enterText(_input('stockin-buyprice'), '3200000');
      await _tap(tester, 'stockin-simpan');
      expect(find.text('Harga jual di bawah/pas modal'), findsOneWidget);
      expect(find.text('Rp 100.000'), findsOneWidget); // rugi per unit
      await tester.tap(find.byKey(const Key('stockin-tetap-simpan')));
      await tester.pumpAndSettle();
      final posts = s.sent('POST');
      expect(posts.length, 2);
      expect((posts.first.body as Map).containsKey('confirmOverride'), isFalse);
      expect((posts.last.body as Map)['confirmOverride'], isTrue);
      expect((posts.last.body as Map)['buyPrice'], 3200000);
      expect(find.text('1 unit Aux Seri 104 siap dicetak labelnya'), findsOneWidget);
    });
  });

  group('Ubah modal', () {
    testWidgets('ubah harga lama: konfirmasi laporan berubah, lalu konfirmasi rugi dari server', (tester) async {
      final s = await _pump(tester, 'in');
      s.costReplies = [
        {'status': 'confirm_required'},
        {
          'status': 'ok',
          'updatedInvoiceNumbers': ['INV-20261202-0001']
        },
      ];
      await _tap(tester, 'batch-ubah-modal-b1');
      expect(find.text('Ubah harga modal'), findsOneWidget);
      expect(find.text('4.200.000'), findsOneWidget);
      await tester.enterText(_input('cost-price'), '6000000');
      await _tap(tester, 'cost-simpan');
      expect(find.text('Laporan penjualan lama ikut berubah.'), findsOneWidget);
      expect(s.sent('PUT'), isEmpty);

      await _tap(tester, 'cost-confirm');
      expect(s.sent('PUT').single.path, '/stock/batches/b1/cost');
      expect(s.sent('PUT').single.body, {'buyPrice': 6000000, 'supplierName': 'PT Sinar'});
      expect(find.textContaining('tidak di bawah harga jual (Rp 5.850.000)'), findsOneWidget);

      await _tap(tester, 'cost-confirm');
      expect((s.sent('PUT').last.body as Map)['confirmOverride'], isTrue);
      expect(find.text('Modal tersimpan. Invoice diperbarui: INV-20261202-0001'), findsOneWidget);
      expect(find.text('Ubah harga modal'), findsNothing);
    });

    testWidgets('harga jual pembanding = harga produk pemilik batch, juga dari halaman Outdoor', (tester) async {
      await _pump(tester, 'out');
      await _tap(tester, 'batch-ubah-modal-b1');
      expect(find.text('Harga jual: Rp 5.850.000'), findsOneWidget);
    });

    testWidgets('isi modal yang kosong langsung tersimpan, boleh 0', (tester) async {
      final s = await _pump(tester, 'in');
      await _tap(tester, 'batch-ubah-modal-b4');
      expect(find.text('Isi harga modal'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('cost-simpan'))).onPressed, isNull);
      await tester.enterText(_input('cost-price'), '0');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(find.byKey(const Key('cost-simpan'))).onPressed, isNotNull);
      await _tap(tester, 'cost-simpan');
      expect(s.sent('PUT').single.path, '/stock/batches/b4/cost');
      expect(s.sent('PUT').single.body, {'buyPrice': 0});
      expect(find.text('Modal tersimpan.'), findsOneWidget);
    });
  });

  group('Label', () {
    testWidgets('dari batch: semua unit tercentang, bisa dikurangi, label membawa INDOOR', (tester) async {
      final s = await _pump(tester, 'in');
      await _tap(tester, 'batch-label-b1');
      expect(find.text('Pilih unit yang dicetak (3 dari 3)'), findsOneWidget);
      await _tap(tester, 'label-unit-u4');
      expect(find.text('Pilih unit yang dicetak (2 dari 3)'), findsOneWidget);
      expect(find.text('Cetak 2 Label'), findsOneWidget);
      await _tap(tester, 'label-cetak');
      expect([
        for (final l in s.printed.single) (l.code, l.qrToken, l.roleText)
      ], [
        ('STK-0002', 'qr2', 'INDOOR'),
        ('STK-0006', 'qr6', 'INDOOR'),
      ]);

      await _tap(tester, 'label-kosongkan');
      expect(tester.widget<FilledButton>(find.byKey(const Key('label-cetak'))).onPressed, isNull);
      await _tap(tester, 'label-pilih-semua');
      expect(find.text('Cetak 3 Label'), findsOneWidget);
    });

    testWidgets('dari Per Unit: hanya unit itu yang tercentang', (tester) async {
      final s = await _pump(tester, 'in');
      await _tap(tester, 'detail-per-unit');
      await _tap(tester, 'unit-cetak-u4');
      expect(find.text('Pilih unit yang dicetak (1 dari 3)'), findsOneWidget);
      await _tap(tester, 'label-cetak');
      expect(s.printed.single.single.code, 'STK-0004');
    });
  });
}
