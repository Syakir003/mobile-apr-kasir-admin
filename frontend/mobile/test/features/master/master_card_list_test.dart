import 'package:epos_ac/core/router/app_router.dart';
import 'package:epos_ac/core/utils/phone.dart';
import 'package:epos_ac/data/models/app_user.dart';
import 'package:epos_ac/data/models/installation_package.dart';
import 'package:epos_ac/data/models/member.dart';
import 'package:epos_ac/data/models/service_item.dart';
import 'package:epos_ac/features/master/master_providers.dart';
import 'package:epos_ac/features/master/package/package_list_screen.dart';
import 'package:epos_ac/features/master/service/service_list_screen.dart';
import 'package:epos_ac/features/master/widgets/master_card_list.dart';
import 'package:epos_ac/features/members/member_list_screen.dart';
import 'package:epos_ac/features/members/member_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

// Jasa, Paket Instalasi, dan Member berbentuk kartu ala Produk AC (2026-12-10).

Future<void> _pump(WidgetTester tester, Widget screen, List<Override> overrides) async {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWith(
          (ref) => Stream.value(const AppUser(uid: 'a', email: 'e', displayName: 'A', role: UserRole.admin))),
      ...overrides,
    ],
    child: MaterialApp.router(routerConfig: GoRouter(routes: [GoRoute(path: '/', builder: (_, __) => screen)])),
  ));
  await tester.pumpAndSettle();
}

final _pkg = InstallationPackage.fromMap('p1', {
  'name': 'Paket Pasang Standar 1 PK',
  'description': 'Untuk AC 1/2 sampai 1 PK',
  'active': true,
  'items': [
    {'sparepart_id': 's1', 'name': 'Pipa AC', 'qty': 3, 'unit': 'meter', 'extra_price_per_unit': 65000},
    {'sparepart_id': 's2', 'name': 'Bracket', 'qty': 1, 'unit': 'set', 'extra_price_per_unit': 85000},
  ],
});

void main() {
  test('aturan daftar: status, filter, cari semua kata, urut nama, halaman', () {
    final all = ['Cuci AC', 'Bongkar Pasang', 'Isi Freon', 'Cek AC'];
    final active = {'Cuci AC': true, 'Bongkar Pasang': true, 'Isi Freon': true, 'Cek AC': false};
    final cat = {'Cuci AC': 'Perawatan', 'Bongkar Pasang': 'Instalasi', 'Isi Freon': 'Perbaikan', 'Cek AC': 'Perbaikan'};
    MasterPage<String> page({MasterStatusFilter s = MasterStatusFilter.aktif, String q = '', String? g}) =>
        buildMasterPage(
          all: all,
          isActive: (x) => active[x]!,
          status: s,
          query: q,
          searchText: (x) => '$x ${cat[x]}',
          sortKey: (x) => x,
          groupOf: (x) => cat[x],
          group: g,
          page: 1,
        );
    expect(page().items, ['Bongkar Pasang', 'Cuci AC', 'Isi Freon']);
    expect(page(s: MasterStatusFilter.nonaktif).items, ['Cek AC']);
    expect(page(s: MasterStatusFilter.semua, g: 'Perbaikan').items, ['Cek AC', 'Isi Freon']);
    expect(page(q: 'ac rawat').items, ['Cuci AC']);
  });

  test('nomor HP tampilan dan biaya paket per unit AC', () {
    expect(displayPhone('+6281234567890'), '0812-3456-7890');
    expect(displayPhone(''), '');
    expect(displayPhone('0215551234'), '0215551234');
    expect(packageCostPerUnit(_pkg), 3 * 65000 + 85000);
    expect(durationText(45), '45 menit');
    expect(durationText(120), '2 jam');
    expect(durationText(90), '1 jam 30 menit');
  });

  testWidgets('Jasa: harga, durasi, deskripsi, filter kategori, menu', (tester) async {
    await _pump(tester, const ServiceListScreen(), [
      serviceListProvider.overrideWith((ref) => Stream.value([
            ServiceItem.fromMap('1', {
              'name': 'Cuci AC Split',
              'category': 'Perawatan',
              'base_price': 75000,
              'duration_minutes': 45,
              'description': 'Cuci indoor dan outdoor',
              'active': true
            }),
            ServiceItem.fromMap('2', {'name': 'Bongkar Pasang', 'category': 'Instalasi', 'base_price': 350000, 'active': true}),
            ServiceItem.fromMap('3', {'name': 'Cek Lama', 'category': 'Perbaikan', 'base_price': 50000, 'active': false}),
          ])),
    ]);
    expect(find.text('2 jasa'), findsOneWidget);
    expect(find.text('Rp 75.000'), findsOneWidget);
    expect(find.text('45 menit'), findsOneWidget);
    expect(find.text('Cuci indoor dan outdoor'), findsOneWidget);
    expect(find.text('Cek Lama'), findsNothing); // nonaktif tersaring

    await tester.tap(find.byKey(const Key('jasa-card-1-menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('jasa-ubah-1')), findsOneWidget);
    expect(find.text('Nonaktifkan'), findsOneWidget);
  });

  testWidgets('Paket: isi terbaca dan biaya per unit AC', (tester) async {
    await _pump(tester, const PackageListScreen(), [
      packageListProvider.overrideWith((ref) => Stream.value([_pkg])),
    ]);
    expect(find.text('Pipa AC 3 meter • Bracket 1 set'), findsOneWidget);
    expect(find.textContaining('Rp 280.000'), findsOneWidget);
    expect(find.text('2 item'), findsOneWidget);
  });

  testWidgets('Member: HP, alamat, unit AC, tipe pembeli, tanpa HP, cari alamat', (tester) async {
    await _pump(tester, const MemberListScreen(), [
      membersStreamProvider.overrideWith((ref) => Stream.value([
            Member.fromMap('1', {
              'name': 'Budi Santoso',
              'phone': '+6281234567890',
              'address': 'Jl. Melati 12, Sidoarjo',
              'total_ac_units': 3,
              'active': true,
              'price_tier': 'retail'
            }),
            Member.fromMap('2', {
              'name': 'Toko Sinar',
              'phone': '',
              'address': 'Gresik',
              'total_ac_units': 1,
              'active': true,
              'price_tier': 'installer',
              'wa_opt_out': true
            }),
          ])),
    ]);
    expect(find.text('0812-3456-7890'), findsOneWidget);
    expect(find.text('Tanpa nomor HP'), findsOneWidget);
    expect(find.text('3 unit AC'), findsOneWidget);
    expect(find.text('Installer'), findsOneWidget);
    expect(find.text('WA dimatikan'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('member-search')), 'gresik');
    await tester.pumpAndSettle();
    expect(find.text('Toko Sinar'), findsOneWidget);
    expect(find.text('Budi Santoso'), findsNothing);

    await tester.enterText(find.byKey(const Key('member-search')), '0812 3456');
    await tester.pumpAndSettle();
    expect(find.text('Budi Santoso'), findsOneWidget);
  });
}
