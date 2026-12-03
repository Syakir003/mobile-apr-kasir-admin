import 'package:epos_ac/core/api/api_client.dart';
import 'package:epos_ac/features/master/product/detail/product_detail_data.dart';
import 'package:epos_ac/features/master/product/form/product_form_logic.dart';
import 'package:epos_ac/features/master/product/product_form_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

// Form Tambah/Edit Produk AC (Langkah 3, spec bagian 10): urutan dan isi panggilan server harus sama dengan dialog web.

typedef _Call = ({String method, String path, Object? body});

class _Server {
  _Server({this.products = const {}, this.active = const []});

  final Map<String, Map<String, dynamic>> products;
  final List<Map<String, dynamic>> active;
  final calls = <_Call>[];

  /// Panggilan ke-n (dihitung dari 0) dengan method+path ini dijawab galat.
  final failures = <String>{};
  var _seq = 0;

  List<_Call> sent([String? method]) => [
        for (final c in calls)
          if (c.method != 'GET' && (method == null || c.method == method)) c,
      ];

  Future<dynamic> call(String method, String path, [Object? body]) async {
    calls.add((method: method, path: path, body: body));
    if (failures.contains('$method $path')) throw NestApiException(400, 'server menolak');
    if (method == 'GET') {
      if (path == '/products?status=active') return active;
      return products[path.split('/').last] ?? (throw NestApiException(404, 'tidak ada'));
    }
    if (method == 'POST' && path == '/products') return {'id': 'baru${_seq++}', 'active': true};
    return <String, dynamic>{};
  }
}

Map<String, dynamic> _product(String id, String name,
        {String? role, String? paired, List<Map> pairedWithMe = const [], Object sell = '3500000', Object? single,
        bool active = true, Object stock = 0}) =>
    {
      'id': id,
      'name': name,
      'brand': 'Daikin',
      'model': null,
      'type': 'split',
      'category': null,
      'pk': '1',
      'inverter': true,
      'btu': 9000,
      'watt': null,
      'warranty': null,
      'description': null,
      'sellPrice': sell,
      'priceInstaller': null,
      'priceReseller': '3200000',
      'priceSingle': single,
      'active': active,
      'acRole': role,
      'pairedProductId': paired,
      'pairedWithMe': pairedWithMe,
      'stock': stock,
    };

Future<_Server> _pump(WidgetTester tester, {String? editId, _Server? server}) async {
  tester.view.physicalSize = const Size(800, 4200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final s = server ?? _Server();
  final router = GoRouter(
    initialLocation: editId == null ? '/products/new' : '/products/$editId/edit',
    routes: [
      GoRoute(
        path: '/products',
        builder: (_, __) => const Scaffold(body: Text('list')),
        routes: [
          GoRoute(path: 'new', builder: (_, __) => const ProductFormScreen()),
          GoRoute(path: ':id/edit', builder: (_, st) => ProductFormScreen(productId: st.pathParameters['id'])),
        ],
      ),
    ],
  );
  await tester.pumpWidget(ProviderScope(
    overrides: [productDetailApiProvider.overrideWithValue(s.call)],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return s;
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.descendant(of: find.byKey(Key(key)), matching: find.byType(EditableText)), text);
  await tester.pump();
}

String _text(WidgetTester tester, String key) => tester
    .widget<EditableText>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(EditableText)))
    .controller
    .text;

Future<void> _submit(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('submit')));
  await tester.pumpAndSettle();
}

Future<void> _select(WidgetTester tester, String key, String label) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> _pick(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(const Key('pair-buka')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('pair-opsi-$id')));
  await tester.pumpAndSettle();
}

Future<void> _fillBasic(WidgetTester tester) async {
  await _type(tester, 'brand', 'Daikin');
  await _type(tester, 'model', 'FTKQ25');
  await _type(tester, 'pk', '1');
  await _type(tester, 'sellPrice', '5850000');
}

void main() {
  group('aturan murni', () {
    test('nama rakitan Merek + Model + PK', () {
      expect(composeName(brand: ' Daikin ', model: 'FTKQ25', pk: '1.5'), 'Daikin FTKQ25 1.5 PK');
      expect(composeName(brand: 'Aux', model: '', pk: ''), 'Aux');
    });

    test('isi dasar: kosong dibuang, harga tipe pembeli kosong = null, PK koma jadi titik', () {
      final body = productBaseBody(const ProductFormValues(
        name: ' AC ',
        brand: '',
        pk: '1,5',
        btu: '9000',
        sellPrice: '3.500.000',
        priceInstaller: '3.000.000',
      ));
      expect(body, {
        'name': 'AC',
        'pk': 1.5,
        'inverter': false,
        'btu': 9000,
        'sellPrice': 3500000,
        'priceInstaller': 3000000,
        'priceSingle': null,
        'priceReseller': null,
      });
    });

    test('validasi stok awal web', () {
      expect(initialStockErrors(split: false, indoor: '', outdoor: ''), isEmpty);
      expect(initialStockErrors(split: true, indoor: '', outdoor: '2')['stock'], contains('Indoor minimal 1'));
      expect(initialStockErrors(split: true, indoor: '1', outdoor: '2'), isEmpty);
      expect(initialStockErrors(split: false, indoor: '1.5', outdoor: '')['stock'], contains('bilangan bulat'));
    });

    test('kandidat pasangan: bukan diri sendiri, belum berpasangan/diklaim, jenis lawan', () {
      final all = [
        for (final m in [
          {'id': 'self', 'name': 'A', 'acRole': null},
          {'id': 'o1', 'name': 'Outdoor bebas', 'acRole': 'outdoor'},
          {'id': 'o2', 'name': 'Outdoor diklaim', 'acRole': 'outdoor'},
          {'id': 'i1', 'name': 'Indoor paket', 'acRole': 'indoor', 'pairedProductId': 'o2'},
          {'id': 'i2', 'name': 'Indoor bebas', 'acRole': 'indoor'},
          {'id': 'n1', 'name': 'Tanpa peran', 'acRole': null},
        ])
          PairCandidate(m),
      ];
      expect(pairCandidates(all, selfId: 'self', outdoorSide: false).map((p) => p.id), ['o1', 'n1']);
      expect(pairCandidates(all, selfId: 'self', outdoorSide: true).map((p) => p.id), ['i2', 'n1']);
    });
  });

  group('tambah', () {
    testWidgets('kosong: galat Nama dan Harga Jual, tidak ada panggilan', (tester) async {
      final s = await _pump(tester);
      await _submit(tester);
      expect(find.byKey(const Key('name-error')), findsOneWidget);
      expect(find.text('Harga jual wajib diisi'), findsOneWidget);
      expect(s.sent(), isEmpty);
    });

    testWidgets('nama terisi otomatis dari Merek + Model + PK sampai diketik sendiri', (tester) async {
      await _pump(tester);
      await _fillBasic(tester);
      expect(_text(tester, 'name'), 'Daikin FTKQ25 1 PK');
      await _type(tester, 'name', 'Nama Sendiri');
      await _type(tester, 'pk', '2');
      expect(_text(tester, 'name'), 'Nama Sendiri');
    });

    testWidgets('Indoor tanpa stok: satu POST persis web, kembali ke daftar dengan pesan', (tester) async {
      final s = await _pump(tester);
      await _fillBasic(tester);
      await _type(tester, 'priceReseller', '5500000');
      await _submit(tester);

      expect(s.sent(), hasLength(1));
      expect(s.sent().single.body, {
        'name': 'Daikin FTKQ25 1 PK',
        'brand': 'Daikin',
        'model': 'FTKQ25',
        'pk': 1,
        'inverter': false,
        'sellPrice': 5850000,
        'priceInstaller': null,
        'priceSingle': null,
        'priceReseller': 5500000,
        'acRole': 'indoor',
      });
      expect(find.text('list'), findsOneWidget);
      expect(find.textContaining('Produk ditambahkan.'), findsOneWidget);
      expect(find.textContaining('Ketuk kartu "Daikin FTKQ25 1 PK" di daftar'), findsOneWidget);
    });

    testWidgets('Outdoor tunggal: acRole outdoor, tanpa isian Outdoor pasangan', (tester) async {
      final s = await _pump(tester);
      await _select(tester, 'mode', 'Outdoor (unit tunggal)');
      expect(find.byKey(const Key('outdoor-name')), findsNothing);
      await _type(tester, 'name', 'Outdoor X');
      await _type(tester, 'sellPrice', '1000000');
      await _submit(tester);
      expect((s.sent().single.body as Map)['acRole'], 'outdoor');
    });

    testWidgets('Split dengan stok awal: Outdoor dulu, lalu Indoor berpasangan, lalu barang masuk paket',
        (tester) async {
      final s = await _pump(tester);
      await _select(tester, 'mode', 'Split - Indoor + Outdoor sekaligus');
      expect(find.textContaining('Nama Unit Indoor', findRichText: true), findsOneWidget);
      expect(find.textContaining('Harga Jual Paket (Split) - Ritel', findRichText: true), findsOneWidget);
      await _fillBasic(tester);
      await _type(tester, 'priceSingle', '4000000');
      await _type(tester, 'outdoor-name', 'Daikin RKQ25 Outdoor');
      await _type(tester, 'outdoor-price-single', '2000000');
      await _type(tester, 'stock', '2');
      await _type(tester, 'stock-outdoor', '3');
      expect(find.text('Modal Paket (Indoor + Outdoor)'), findsOneWidget);
      await _submit(tester);

      final sent = s.sent();
      expect(sent.map((c) => '${c.method} ${c.path}'), ['POST /products', 'POST /products', 'POST /stock/in']);
      expect(sent[0].body,
          {'name': 'Daikin RKQ25 Outdoor', 'sellPrice': 0, 'priceSingle': 2000000, 'acRole': 'outdoor'});
      expect((sent[1].body as Map)['pairedProductId'], 'baru0');
      expect((sent[1].body as Map)['priceSingle'], 4000000);
      expect((sent[1].body as Map).containsKey('acRole'), isFalse);
      expect(sent[2].body, {
        'kind': 'product',
        'refId': 'baru1',
        'qty': 2,
        'outdoorQty': 3,
        'pairMode': 'lengkap',
        'outdoorRefId': 'baru0',
        'note': 'Stok awal',
        'confirmOverride': true,
      });
      expect(find.textContaining('Stok awal tersimpan'), findsOneWidget);
      expect(find.textContaining('Ketuk kartu'), findsNothing);
    });

    testWidgets('Split: nama Outdoor wajib, Outdoor tanpa Indoor ditolak', (tester) async {
      final s = await _pump(tester);
      await _select(tester, 'mode', 'Split - Indoor + Outdoor sekaligus');
      await _fillBasic(tester);
      await _type(tester, 'stock-outdoor', '1');
      await _submit(tester);
      expect(find.text('Nama unit Outdoor wajib diisi buat mode Split.'), findsOneWidget);
      expect(find.textContaining('Stok awal Indoor minimal 1'), findsOneWidget);
      expect(s.sent(), isEmpty);
    });

    testWidgets('Split: Indoor gagal dibuat, Outdoor yang tertinggal dinonaktifkan', (tester) async {
      final s = await _pump(tester, server: _FailingSecondPost());
      await _select(tester, 'mode', 'Split - Indoor + Outdoor sekaligus');
      await _fillBasic(tester);
      await _type(tester, 'outdoor-name', 'Out');
      await _submit(tester);

      expect(s.sent().map((c) => '${c.method} ${c.path}'),
          ['POST /products', 'POST /products', 'PATCH /products/baru0']);
      expect(s.sent().last.body, {'active': false});
      expect(find.textContaining('server menolak - Outdoor yang sempat kebuat udah otomatis dinonaktifkan'),
          findsOneWidget);
      expect(find.text('list'), findsNothing); // form tetap terbuka
    });

    testWidgets('modal 0 dikirim 0; modal >= harga jual cukup peringatan, tanpa dialog', (tester) async {
      final s = await _pump(tester);
      await _fillBasic(tester);
      await _type(tester, 'stock', '1');
      await _type(tester, 'buyPrice', '0');
      expect(find.byKey(const Key('buyPrice-warning')), findsNothing);
      await _type(tester, 'buyPrice', '6000000');
      expect(find.byKey(const Key('buyPrice-warning')), findsOneWidget);
      await _type(tester, 'buyPrice', '0');
      await _submit(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect((s.sent('POST').last.body as Map)['buyPrice'], 0);
    });

    testWidgets('modal kosong tidak dikirim; stok awal gagal tidak membuat produk dua kali', (tester) async {
      final server = _Server()..failures.add('POST /stock/in');
      final s = await _pump(tester, server: server);
      await _fillBasic(tester);
      await _type(tester, 'stock', '2');
      await _submit(tester);
      expect(s.sent().where((c) => c.path == '/products'), hasLength(1));
      expect((s.sent().last.body as Map).containsKey('buyPrice'), isFalse);
      expect(find.text('list'), findsOneWidget);
      expect(find.textContaining('Produk kebuat, tapi stok awal gagal disimpan (server menolak)'), findsOneWidget);
    });
  });

  group('edit', () {
    testWidgets('Indoor berpasangan: Outdoor dimuat dan di-PATCH, Indoor tanpa acRole', (tester) async {
      final s = await _pump(tester,
          editId: 'in',
          server: _Server(products: {
            'in': _product('in', 'Daikin FTKQ25 Split', role: 'indoor', paired: 'out', single: '4000000'),
            'out': _product('out', 'Daikin RKQ25 Outdoor', role: 'outdoor', sell: '0', single: '2000000'),
          }));
      expect(find.textContaining('Nama Unit Indoor', findRichText: true), findsOneWidget);
      expect(find.textContaining('Harga Jual Paket (Split) - Ritel', findRichText: true), findsOneWidget);
      expect(_text(tester, 'outdoor-name'), 'Daikin RKQ25 Outdoor');
      expect(_text(tester, 'priceSingle'), '4.000.000');
      expect(find.byKey(const Key('role')), findsNothing);
      expect(find.byKey(const Key('stock')), findsNothing);
      expect(find.textContaining('tidak bisa dilepas atau diganti'), findsOneWidget);
      await _type(tester, 'outdoor-name', 'Outdoor Baru');
      await _submit(tester);

      final sent = s.sent();
      expect(sent.map((c) => '${c.method} ${c.path}'), ['PATCH /products/out', 'PATCH /products/in']);
      expect(sent[0].body, {'name': 'Outdoor Baru', 'priceSingle': 2000000});
      final body = sent[1].body as Map;
      expect(body['active'], true);
      expect(body['priceReseller'], 3200000);
      expect(body.containsKey('acRole'), isFalse);
      expect(body.containsKey('pairedProductId'), isFalse);
      expect(find.textContaining('Produk diperbarui.'), findsOneWidget);
    });

    testWidgets('pilih Outdoor yang ada: harga lama pindah ke satuan, batal mengembalikan, simpan memasangkan',
        (tester) async {
      final s = await _pump(tester,
          editId: 'p1',
          server: _Server(
            products: {'p1': _product('p1', 'Indoor lama', role: 'indoor')},
            active: [
              _product('p1', 'Indoor lama', role: 'indoor'),
              _product('o1', 'Outdoor bebas', role: 'outdoor', sell: '0', stock: 2),
              _product('n1', 'Tanpa peran', sell: '0'),
              _product('i9', 'Indoor lain', role: 'indoor'),
            ],
          ));
      expect(find.textContaining('tidak bisa dilepas atau diganti'), findsNothing);
      await tester.tap(find.byKey(const Key('pair-buka')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pair-opsi-i9')), findsNothing);
      expect(find.byKey(const Key('pair-opsi-p1')), findsNothing);
      expect(find.text('Stok 0 • peran belum ditandai'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('pair-cari')), 'bebas');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pair-opsi-n1')), findsNothing);
      await tester.tap(find.byKey(const Key('pair-opsi-o1')));
      await tester.pumpAndSettle();

      expect(_text(tester, 'sellPrice'), '');
      expect(_text(tester, 'priceSingle'), '3.500.000');
      expect(find.textContaining('Isi Harga Jual Paket (1 unit lengkap)'), findsOneWidget);
      expect(find.byKey(const Key('outdoor-name')), findsNothing);

      await tester.tap(find.byKey(const Key('pair-batal')));
      await tester.pumpAndSettle();
      expect(_text(tester, 'sellPrice'), '3.500.000');
      expect(find.byKey(const Key('priceSingle')), findsNothing);

      await _pick(tester, 'o1');
      await _type(tester, 'sellPrice', '6000000');
      await _submit(tester);
      final body = s.sent().single.body as Map;
      expect(s.sent().single.path, '/products/p1');
      expect(body['pairedProductId'], 'o1');
      expect(body['sellPrice'], 6000000);
      expect(body['priceSingle'], 3500000);
      expect(body.containsKey('acRole'), isFalse);
    });

    testWidgets('ketik Outdoor baru: POST lalu dipasangkan; PATCH gagal = Outdoor baru dinonaktifkan', (tester) async {
      final server = _Server(products: {'p1': _product('p1', 'Indoor lama', role: 'indoor')})
        ..failures.add('PATCH /products/p1');
      await _pump(tester, editId: 'p1', server: server);
      await _type(tester, 'outdoor-name', 'Outdoor Baru');
      await _submit(tester);
      expect(server.sent().map((c) => '${c.method} ${c.path}'),
          ['POST /products', 'PATCH /products/p1', 'PATCH /products/baru0']);
      expect(server.sent()[0].body, {'name': 'Outdoor Baru', 'priceSingle': null, 'sellPrice': 0});
      expect((server.sent()[1].body as Map)['pairedProductId'], 'baru0');
      expect(server.sent()[2].body, {'active': false});
      expect(find.textContaining('server menolak - Outdoor yang sempat kebuat udah otomatis dinonaktifkan'),
          findsOneWidget);
    });

    testWidgets('Peran Outdoor: pilih Indoor, produk ini lalu Indoor itu di-PATCH', (tester) async {
      final s = await _pump(tester,
          editId: 'o1',
          server: _Server(
            products: {'o1': _product('o1', 'Outdoor lepas', sell: '0')},
            active: [
              _product('o1', 'Outdoor lepas', sell: '0'),
              _product('i1', 'Indoor bebas', role: 'indoor'),
            ],
          ));
      expect(find.text('Pasangkan dengan Indoor'), findsNothing);
      await _select(tester, 'role', 'Outdoor');
      expect(find.text('Pasangkan dengan Indoor'), findsOneWidget);
      expect(find.text('Unit Outdoor Pasangan'), findsNothing);
      await _pick(tester, 'i1');
      await _type(tester, 'sellPrice', '0');
      await _submit(tester);

      final sent = s.sent();
      expect(sent.map((c) => '${c.method} ${c.path}'), ['PATCH /products/o1', 'PATCH /products/i1']);
      expect((sent[0].body as Map)['acRole'], 'outdoor');
      expect(sent[1].body, {'pairedProductId': 'o1'});
    });

    testWidgets('Peran Belum ditentukan dikirim null', (tester) async {
      final s = await _pump(tester,
          editId: 'p1', server: _Server(products: {'p1': _product('p1', 'Produk', role: 'indoor')}));
      await _select(tester, 'role', 'Belum ditentukan');
      await _submit(tester);
      final body = s.sent().single.body as Map;
      expect(body.containsKey('acRole'), isTrue);
      expect(body['acRole'], isNull);
    });

    testWidgets('Outdoor milik paket: tanpa bagian Outdoor dan Peran, harga satuan berlabel Outdoor', (tester) async {
      await _pump(tester,
          editId: 'out',
          server: _Server(products: {
            'out': _product('out', 'Outdoor paket', role: 'outdoor', sell: '0', pairedWithMe: [
              {'id': 'in', 'name': 'Indoor'},
            ]),
          }));
      expect(find.text('Unit Outdoor Pasangan'), findsNothing);
      expect(find.byKey(const Key('role')), findsNothing);
      expect(find.text('Harga Outdoor Satuan - Ritel (opsional)'), findsOneWidget);
    });

    testWidgets('produk menunggu harga: Produk aktif langsung tercentang', (tester) async {
      await _pump(tester,
          editId: 'p1', server: _Server(products: {'p1': _product('p1', 'Pending', sell: '0', active: false)}));
      expect(tester.widget<CheckboxListTile>(find.byKey(const Key('active'))).value, isTrue);
    });

    testWidgets('gagal memuat: pesan galat dan Coba lagi', (tester) async {
      await _pump(tester, editId: 'hilang');
      expect(find.text('Gagal memuat data produk'), findsOneWidget);
    });
  });
}

/// Server yang menolak POST /products kedua (Indoor pada mode Split).
class _FailingSecondPost extends _Server {
  var _posts = 0;

  @override
  Future<dynamic> call(String method, String path, [Object? body]) async {
    if (method == 'POST' && path == '/products' && _posts++ == 1) {
      calls.add((method: method, path: path, body: body));
      throw NestApiException(400, 'server menolak');
    }
    return super.call(method, path, body);
  }
}
