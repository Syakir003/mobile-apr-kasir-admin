import 'package:epos_ac/core/utils/phone.dart';
import 'package:epos_ac/data/models/member.dart';
import 'package:epos_ac/features/members/member_providers.dart';
import 'package:epos_ac/features/pos/cart_state.dart';
import 'package:epos_ac/features/pos/checkout_screen.dart';
import 'package:epos_ac/features/pos/pos_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:epos_ac/core/router/app_router.dart';
import 'package:epos_ac/data/models/app_user.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/fake_crud_repository.dart';

/// Notifier yang mem-build state awal dari [seed] — dipakai untuk
/// men-seed keranjang lewat override provider pada widget test
/// (`cartProvider.overrideWith(() => _SeededCartNotifier(seed))`).
class _SeededCartNotifier extends CartNotifier {
  _SeededCartNotifier(this.seed);

  final Cart seed;

  @override
  Cart build() => seed;
}

Widget _host({
  required Cart seed,
  required Future<CheckoutResult> Function(Map<String, dynamic>) caller,
  FakeCrudRepository<Member>? memberRepo,
}) {
  final router = GoRouter(
    initialLocation: '/pos/checkout',
    routes: [
      GoRoute(
        path: '/pos/checkout',
        builder: (_, __) => const CheckoutScreen(),
      ),
      GoRoute(
        path: '/transactions/:id',
        builder: (_, state) =>
            Scaffold(body: Text('detail-${state.pathParameters['id']}')),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      currentUserProvider.overrideWith((ref) => Stream.value(_signedInKasir)),
      cartProvider.overrideWith(() => _SeededCartNotifier(seed)),
      checkoutCallerProvider.overrideWithValue(caller),
      if (memberRepo != null)
        memberRepositoryProvider.overrideWithValue(memberRepo),
      techniciansProvider.overrideWith((ref) => Stream.value(const [])),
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

/// Checkout ada di balik login. Sejak provider daftar digerbangi
/// [streamWhenSignedIn] (core/supabase/session_gate.dart), tanpa sesi stream
/// member & unit sengaja tak pernah terbuka — sama seperti di aplikasi.
const _signedInKasir = AppUser(
  uid: 'u-kasir',
  email: 'kasir@eposac.local',
  displayName: 'Kasir Dewi',
  role: UserRole.kasir,
);

void main() {
  testWidgets('submit kosong menampilkan error validasi, caller tidak terpanggil',
      (tester) async {
    _useTallViewport(tester);
    var called = false;
    await tester.pumpWidget(_host(
      seed: const Cart(),
      caller: (payload) async {
        called = true;
        return CheckoutResult.ok(invoiceId: 'inv1', invoiceNumber: 'INV-X');
      },
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('submit')));
    await tester.pumpAndSettle();

    expect(find.text('Wajib diisi'), findsWidgets);
    expect(called, isFalse);
  });

  testWidgets('nomor HP opsional & alamat bebas: cukup nama, alamat singkat "Gresik" diterima', (tester) async {
    _useTallViewport(tester);
    Map<String, dynamic>? captured;
    const seed = Cart(lines: [
      CartLine(kind: CartItemKind.product, refId: 'p1', name: 'AC Split 1 PK', unit: 'unit', unitPrice: 0, qty: 1),
    ]);
    await tester.pumpWidget(_host(
      seed: seed,
      caller: (payload) async {
        captured = payload;
        return CheckoutResult.ok(invoiceId: 'inv1', invoiceNumber: 'INV-X');
      },
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('name')), 'Pak Joko');
    await tester.enterText(find.byKey(const Key('address')), 'Gresik');
    await tester.tap(find.byKey(const Key('submit')));
    await tester.pumpAndSettle();

    expect(find.text('Wajib diisi'), findsNothing);
    expect(captured, isNotNull);
    expect(captured!['customer'], containsPair('name', 'Pak Joko'));
    expect(captured!['customer'], containsPair('phone', ''));
    expect(captured!['customer'], containsPair('address', 'Gresik'));
  });

  testWidgets('nomor HP salah ditolak di kolom (seperti web), caller tidak terpanggil; setelah dibetulkan terkirim',
      (tester) async {
    _useTallViewport(tester);
    var calls = 0;
    const seed = Cart(lines: [
      CartLine(kind: CartItemKind.product, refId: 'p1', name: 'AC Split 1 PK', unit: 'unit', unitPrice: 0, qty: 1),
    ]);
    await tester.pumpWidget(_host(
      seed: seed,
      caller: (payload) async {
        calls++;
        return CheckoutResult.ok(invoiceId: 'inv1', invoiceNumber: 'INV-X');
      },
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('name')), 'Pak Joko');
    await tester.enterText(find.byKey(const Key('phone')), '0812345');
    await tester.tap(find.byKey(const Key('submit')));
    await tester.pumpAndSettle();

    expect(find.text(phoneErrorMessage), findsOneWidget);
    expect(calls, 0);

    await tester.enterText(find.byKey(const Key('phone')), '+62 0812-3456-7890');
    await tester.tap(find.byKey(const Key('submit')));
    await tester.pumpAndSettle();

    expect(find.text(phoneErrorMessage), findsNothing);
    expect(calls, 1);
  });

  testWidgets(
      'submit valid mengirim payload dengan HP ternormalisasi & installations benar, lalu navigasi ke detail',
      (tester) async {
    _useTallViewport(tester);
    Map<String, dynamic>? capturedPayload;
    const seed = Cart(
      lines: [
        CartLine(
          kind: CartItemKind.product,
          refId: 'p1',
          name: 'AC Split 1 PK',
          unit: 'unit',
          unitPrice: 3500000,
          qty: 2,
          catalogPriced: true,
          withInstallation: true,
          roomLocation: 'Ruang tamu',
          technicianIds: ['t1'],
        ),
        CartLine(
          kind: CartItemKind.service,
          refId: 's1',
          name: 'Cuci AC',
          unit: 'jasa',
          unitPrice: 75000,
          qty: 1,
        ),
      ],
    );

    await tester.pumpWidget(_host(
      seed: seed,
      caller: (payload) async {
        capturedPayload = payload;
        return CheckoutResult.ok(invoiceId: 'inv-123', invoiceNumber: 'INV-20260712-0001');
      },
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('name')), 'Budi Santoso');
    await tester.enterText(find.byKey(const Key('phone')), '0812-3456-7890');

    await tester.tap(find.byKey(const Key('submit')));
    await tester.pumpAndSettle();

    expect(capturedPayload, isNotNull);
    final payload = capturedPayload!;
    expect(payload['customer'], containsPair('phone', '+6281234567890'));
    expect(payload['customer'], containsPair('name', 'Budi Santoso'));
    expect(payload['items'], [
      {'kind': 'product', 'refId': 'p1', 'qty': 2},
      {'kind': 'service', 'refId': 's1', 'qty': 1},
    ]);
    final installations = payload['installations'] as List;
    expect(installations, hasLength(2));
    for (final inst in installations) {
      expect(inst, {
        'itemIndexes': [0],
        'roomLocation': 'Ruang tamu',
        'technicianIds': ['t1'],
      });
    }

    expect(find.text('detail-inv-123'), findsOneWidget);
  });

  testWidgets(
      'pilih member mengisi data pelanggan, mengunci nama/HP, dan payload memakai memberId',
      (tester) async {
    _useTallViewport(tester);
    Map<String, dynamic>? capturedPayload;
    final memberRepo = FakeCrudRepository<Member>(seed: [
      const MapEntry(
        'm1',
        Member(
          id: 'm1',
          name: 'Siti Aminah',
          phone: '+6281200001111',
          address: 'Jl. Melati 7',
          customerType: 'rumah',
          totalAcUnits: 3,
        ),
      ),
      const MapEntry(
        'm2',
        Member(
          id: 'm2',
          name: 'Member Nonaktif',
          phone: '+6281299998888',
          address: '',
          customerType: 'lainnya',
          active: false,
        ),
      ),
    ]);
    addTearDown(memberRepo.dispose);

    await tester.pumpWidget(_host(
      // Baris sparepart: fokus test ini pada data pelanggan, bukan unit jasa
      // (pemilihan unit diuji terpisah di bawah).
      seed: const Cart(
        lines: [
          CartLine(
            kind: CartItemKind.sparepart,
            refId: 'sp1',
            name: 'Freon R32',
            unit: 'kg',
            unitPrice: 75000,
            qty: 1,
          ),
        ],
      ),
      caller: (payload) async {
        capturedPayload = payload;
        return CheckoutResult.ok(invoiceId: 'inv-9', invoiceNumber: 'INV-9');
      },
      memberRepo: memberRepo,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pick-member')));
    await tester.pumpAndSettle();

    // Member nonaktif tidak boleh muncul di daftar pilihan.
    expect(find.text('Member Nonaktif'), findsNothing);

    await tester.tap(find.byKey(const Key('member-m1')));
    await tester.pumpAndSettle();

    expect(find.text('Siti Aminah'), findsWidgets);
    expect(_fieldOf(tester, 'name').controller?.text, 'Siti Aminah');
    expect(_fieldOf(tester, 'phone').controller?.text, '+6281200001111');
    expect(_fieldOf(tester, 'address').controller?.text, 'Jl. Melati 7');
    // Nama & HP dikunci; alamat tetap bisa disesuaikan per transaksi.
    expect(_fieldOf(tester, 'name').readOnly, isTrue);
    expect(_fieldOf(tester, 'phone').readOnly, isTrue);
    expect(_fieldOf(tester, 'address').readOnly, isFalse);

    await tester.tap(find.byKey(const Key('submit')));
    await tester.pumpAndSettle();

    expect(capturedPayload, isNotNull);
    expect(capturedPayload!['customer'], {
      'name': 'Siti Aminah',
      'phone': '+6281200001111',
      'address': 'Jl. Melati 7',
      'memberId': 'm1',
    });
  });

  testWidgets('lepas member mengosongkan data pelanggan & membuka kunci',
      (tester) async {
    _useTallViewport(tester);
    final memberRepo = FakeCrudRepository<Member>(seed: [
      const MapEntry(
        'm1',
        Member(
          id: 'm1',
          name: 'Siti Aminah',
          phone: '+6281200001111',
          address: 'Jl. Melati 7',
          customerType: 'rumah',
        ),
      ),
    ]);
    addTearDown(memberRepo.dispose);

    await tester.pumpWidget(_host(
      seed: const Cart(),
      caller: (payload) async => CheckoutResult.ok(invoiceId: 'x', invoiceNumber: 'X'),
      memberRepo: memberRepo,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pick-member')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('member-m1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('clear-member')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pick-member')), findsOneWidget);
    expect(_fieldOf(tester, 'name').controller?.text, isEmpty);
    expect(_fieldOf(tester, 'phone').controller?.text, isEmpty);
    expect(_fieldOf(tester, 'name').readOnly, isFalse);
    expect(_fieldOf(tester, 'phone').readOnly, isFalse);
  });

  testWidgets('server minta konfirmasi (di bawah modal): dialog tampil, keranjang tetap, kirim ulang dengan confirmOverride',
      (tester) async {
    _useTallViewport(tester);
    final sent = <Map<String, dynamic>>[];
    await tester.pumpWidget(_host(
      seed: const Cart(customerName: 'Ani', lines: [
        CartLine(kind: CartItemKind.product, refId: 'p1', name: 'AC Split 1 PK', unit: 'unit', unitPrice: 1000000, qty: 1),
      ]),
      caller: (payload) async {
        sent.add(payload);
        if (payload['confirmOverride'] != true) {
          return const CheckoutResult.confirm(warnings: [
            CheckoutWarning(name: 'AC Split 1 PK', buyPrice: 3000000, sellPrice: 1000000, discount: 0, effectivePrice: 1000000),
          ], singleUnitWarnings: []);
        }
        return const CheckoutResult.ok(invoiceId: 'inv-5', invoiceNumber: 'INV-5');
      },
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('name')), 'Ani');

    await tester.tap(find.byKey(const Key('submit')));
    await tester.pumpAndSettle();
    expect(find.text('Ada barang dijual di bawah/pas modal'), findsOneWidget);
    expect(find.text('Rp 2.000.000'), findsOneWidget); // rugi per unit
    expect(find.text('detail-inv-5'), findsNothing);

    // Batal: tidak ada transaksi, keranjang tetap.
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(sent, hasLength(1));
    final container = ProviderScope.containerOf(tester.element(find.byType(CheckoutScreen)));
    expect(container.read(cartProvider).lines, hasLength(1));

    await tester.tap(find.byKey(const Key('submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-override')));
    await tester.pumpAndSettle();
    expect(sent.last['confirmOverride'], isTrue);
    expect(find.text('detail-inv-5'), findsOneWidget);
  });

  testWidgets('diskon wajib beralasan (aturan server), alasan ikut terkirim', (tester) async {
    _useTallViewport(tester);
    Map<String, dynamic>? captured;
    await tester.pumpWidget(_host(
      seed: const Cart(lines: [
        CartLine(kind: CartItemKind.service, refId: 's1', name: 'Cuci AC', unit: 'jasa', unitPrice: 75000, qty: 2),
      ]),
      caller: (payload) async {
        captured = payload;
        return const CheckoutResult.ok(invoiceId: 'inv1', invoiceNumber: 'INV-X');
      },
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('name')), 'Ani');
    await tester.tap(find.byKey(const Key('extras-toggle')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('discount')), '10000');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('submit')));
    await tester.pumpAndSettle();
    expect(captured, isNull);
    expect(find.text('Alasan diskon wajib diisi kalau ada diskon'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('discountReason')), 'Pelanggan lama');
    await tester.tap(find.byKey(const Key('submit')));
    await tester.pumpAndSettle();
    expect(captured!['discount'], 10000);
    expect(captured!['discountReason'], 'Pelanggan lama');
  });

  testWidgets('pelanggan baru Installer: Jasa dikeluarkan dari keranjang, priceTier terkirim', (tester) async {
    _useTallViewport(tester);
    Map<String, dynamic>? captured;
    await tester.pumpWidget(_host(
      seed: const Cart(lines: [
        CartLine(kind: CartItemKind.service, refId: 's1', name: 'Cuci AC', unit: 'jasa', unitPrice: 75000, qty: 1),
        CartLine(kind: CartItemKind.product, refId: 'p1', name: 'AC 1PK', unit: 'unit', unitPrice: 0, qty: 1),
      ]),
      caller: (payload) async {
        captured = payload;
        return const CheckoutResult.ok(invoiceId: 'inv1', invoiceNumber: 'INV-X');
      },
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tier-installer')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dikeluarkan (tidak tersedia untuk Installer): Cuci AC'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('name')), 'Pak Teknisi');
    await tester.tap(find.byKey(const Key('submit')));
    await tester.pumpAndSettle();
    expect(captured!['customer'], containsPair('priceTier', 'installer'));
    expect((captured!['items'] as List).map((i) => (i as Map)['refId']), ['p1']);
  });

  testWidgets('checkout: pesanan di atas, biaya opsional terlipat, rincian muncul di bilah bawah saat diisi',
      (tester) async {
    _useTallViewport(tester);
    await tester.pumpWidget(_host(
      seed: const Cart(lines: [
        CartLine(kind: CartItemKind.product, refId: 'p1', name: 'AC Split 1 PK', unit: 'unit', unitPrice: 3000000, qty: 1, withInstallation: true),
        CartLine(kind: CartItemKind.service, refId: 's1', name: 'Cuci AC', unit: 'jasa', unitPrice: 75000, qty: 2),
      ]),
      caller: (payload) async => CheckoutResult.ok(invoiceId: 'inv1', invoiceNumber: 'INV-X'),
    ));
    await tester.pumpAndSettle();

    final order = find.byKey(const Key('order-summary'));
    expect(find.descendant(of: order, matching: find.textContaining('dipasang')), findsOneWidget);
    expect(find.descendant(of: order, matching: find.text('Rp 150.000')), findsOneWidget);
    // Terlipat: kolom diskon belum ada, rincian belum tampil.
    expect(find.byKey(const Key('discount')), findsNothing);
    expect(find.text('Subtotal'), findsNothing);
    expect(find.text('Total • 2 barang'), findsOneWidget);

    await tester.tap(find.byKey(const Key('extras-toggle')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('transportFee')), '25000');
    await tester.pumpAndSettle();
    expect(find.text('Subtotal'), findsOneWidget);
    expect(find.text('Transport'), findsOneWidget);
    expect(find.text('Rp 3.175.000'), findsOneWidget);

    // Ditutup lagi: barisnya menyebut isi yang sudah diisi.
    await tester.tap(find.byKey(const Key('extras-hide')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ongkos Rp 25.000'), findsOneWidget);
  });
}

/// TextField di dalam TextFormField ber-[key] — untuk memeriksa isi controller
/// dan status `readOnly`.
TextField _fieldOf(WidgetTester tester, String key) {
  return tester.widget<TextField>(
    find.descendant(
      of: find.byKey(Key(key)),
      matching: find.byType(TextField),
    ),
  );
}
