import 'package:epos_ac/core/router/app_router.dart';
import 'package:epos_ac/data/models/app_user.dart';
import 'package:epos_ac/data/models/job_distance.dart';
import 'package:epos_ac/data/models/technician_job.dart';
import 'package:epos_ac/features/jobs/job_list_screen.dart';
import 'package:epos_ac/features/jobs/job_providers.dart';
import 'package:epos_ac/features/jobs/job_tech_card.dart';
import 'package:epos_ac/features/notifications/notifications_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

TechnicianJob _job({
  required String id,
  required JobStatus status,
  String member = 'Budi',
  String brand = 'LG',
  String model = 'Dualcool',
  String technician = '',
  String orderId = 'o1',
  String workAddress = '',
  String? notes,
  bool priced = true,
  DateTime? findingsSentAt,
  String? reviewNote,
  String type = 'pemasangan',
  DateTime? scheduledDate,
  DateTime? createdAt,
  String? complaintOfJobId,
  String unitParts = '',
}) {
  return TechnicianJob(
    id: id,
    orderId: orderId,
    memberId: 'm1',
    unitId: 'u1',
    technicianId: 't1',
    type: type,
    status: status,
    memberName: member,
    unitBrand: brand,
    unitModel: model,
    technicianName: technician,
    workAddress: workAddress,
    notes: notes,
    priced: priced,
    findingsSentAt: findingsSentAt,
    reviewNote: reviewNote,
    scheduledDate: scheduledDate,
    createdAt: createdAt,
    complaintOfJobId: complaintOfJobId,
    unitParts: unitParts,
  );
}

Widget _wrap({required AppUser user, required List<TechnicianJob> jobs}) {
  return ProviderScope(
    overrides: [
      currentUserProvider.overrideWith((ref) => Stream.value(user)),
      jobsForCurrentUserProvider.overrideWith((ref) => Future.value(jobs)),
      notificationsStreamProvider.overrideWith((ref) => Stream.value(const [])),
    ],
    child: const MaterialApp(home: JobListScreen()),
  );
}

void main() {
  const teknisi =
      AppUser(uid: 't1', email: 'e', displayName: 'Tek', role: UserRole.teknisi);
  const admin =
      AppUser(uid: 'a', email: 'e', displayName: 'Adm', role: UserRole.admin);

  testWidgets('teknisi: judul "Job Saya" & hanya job aktif yang tampil default',
      (tester) async {
    await tester.pumpWidget(_wrap(
      user: teknisi,
      jobs: [
        _job(id: 'j1', status: JobStatus.assigned, brand: 'LG', model: 'A'),
        _job(id: 'j2', status: JobStatus.selesai, brand: 'Panasonic', model: 'B'),
      ],
    ));
    await tester.pumpAndSettle();

    expect(find.text('Job Saya'), findsOneWidget);
    expect(find.textContaining('LG A'), findsOneWidget); // aktif
    expect(find.textContaining('Panasonic B'), findsNothing); // selesai disembunyikan
  });

  testWidgets('teknisi: tanpa tab Selesai (ada di layar Riwayat), job selesai tak tampil', (tester) async {
    await tester.pumpWidget(_wrap(
      user: teknisi,
      jobs: [
        _job(id: 'j1', status: JobStatus.assigned, brand: 'LG', model: 'A'),
        _job(id: 'j2', status: JobStatus.selesai, brand: 'Panasonic', model: 'B'),
      ],
    ));
    await tester.pumpAndSettle();

    expect(find.text('Selesai'), findsNothing);
    expect(find.textContaining('LG A'), findsOneWidget);
    expect(find.textContaining('Panasonic B'), findsNothing);
  });

  testWidgets('admin: tab Selesai menampilkan job selesai', (tester) async {
    await tester.pumpWidget(_wrap(
      user: admin,
      jobs: [
        _job(id: 'j1', status: JobStatus.assigned, brand: 'LG', model: 'A'),
        _job(id: 'j2', status: JobStatus.selesai, brand: 'Panasonic', model: 'B'),
      ],
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Selesai'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Panasonic B'), findsOneWidget);
    expect(find.textContaining('LG A'), findsNothing);
  });

  testWidgets('admin: judul "Job Teknisi" & menampilkan nama teknisi',
      (tester) async {
    await tester.pumpWidget(_wrap(
      user: admin,
      jobs: [
        _job(id: 'j1', status: JobStatus.assigned, technician: 'Andi'),
      ],
    ));
    await tester.pumpAndSettle();

    expect(find.text('Antrian Servis'), findsOneWidget);
    expect(find.text('Andi'), findsOneWidget);
  });

  testWidgets('pencarian menyaring job; tak ada yang cocok -> Reset filter', (tester) async {
    await tester.pumpWidget(_wrap(
      user: admin,
      jobs: [
        _job(id: 'j1', status: JobStatus.assigned, member: 'Budi', orderId: 'o1'),
        _job(id: 'j2', status: JobStatus.assigned, member: 'Siti', orderId: 'o2'),
      ],
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('job-search')), 'siti');
    await tester.pumpAndSettle();
    expect(find.textContaining('Siti'), findsOneWidget);
    expect(find.textContaining('Budi'), findsNothing);

    await tester.enterText(find.byKey(const Key('job-search')), 'tidak-ada');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('job-reset-filter')), findsOneWidget);
    await tester.tap(find.byKey(const Key('job-reset-filter')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Budi'), findsOneWidget);
    expect(find.textContaining('Siti'), findsOneWidget);
  });

  testWidgets('Terdekat dari Toko: urut dekat ke jauh, badge km, dan yang gagal di bawah', (tester) async {
    // Layar tinggi: kartu yang lebih tinggi (pelanggan dan unit di baris terpisah) tetap terbangun semua.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final asked = <List<String>>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserProvider.overrideWith((ref) => Stream.value(admin)),
        jobsForCurrentUserProvider.overrideWith((ref) => Future.value([
              _job(id: 'jauh', status: JobStatus.assigned, member: 'Jauh', orderId: 'o1'),
              _job(id: 'gagal', status: JobStatus.assigned, member: 'Gagal', orderId: 'o2'),
              _job(id: 'dekat', status: JobStatus.assigned, member: 'Dekat', orderId: 'o3'),
            ])),
        notificationsStreamProvider.overrideWith((ref) => Stream.value(const [])),
        jobDistancesCallerProvider.overrideWithValue((ids) async {
          asked.add(ids);
          return JobDistancesResult.fromJson({
            'pending': 0,
            'items': [
              {'jobId': 'jauh', 'km': 12.0, 'state': 'ok', 'precision': 'titik'},
              {'jobId': 'gagal', 'km': null, 'state': 'unknown', 'reason': 'incomplete'},
              {'jobId': 'dekat', 'km': 1.2, 'state': 'ok', 'precision': 'wilayah'},
            ],
          });
        }),
      ],
      child: const MaterialApp(home: JobListScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('job-sort-nearest')));
    await tester.pumpAndSettle();

    expect(asked, [
      ['jauh', 'gagal', 'dekat'],
    ]);
    expect(find.text('± 1,2 km dari toko · pusat kota/kabupaten'), findsOneWidget);
    expect(find.text('± 12 km dari toko'), findsOneWidget);
    expect(find.textContaining('alamat kurang lengkap'), findsWidgets); // badge + ringkasan
    expect(find.byKey(const Key('fix-address')), findsOneWidget);

    double top(String member) => tester.getTopLeft(find.textContaining(member).first).dy;
    expect(top('Dekat'), lessThan(top('Jauh')));
    expect(top('Jauh'), lessThan(top('Gagal')));
  });

  testWidgets('teknisi tidak punya tombol cetak daftar; admin punya', (tester) async {
    await tester.pumpWidget(_wrap(user: teknisi, jobs: [_job(id: 'j1', status: JobStatus.assigned)]));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('job-print-list')), findsNothing);

    await tester.pumpWidget(const SizedBox()); // buang ProviderScope lama supaya peran baru terbaca
    await tester.pumpWidget(_wrap(user: admin, jobs: [_job(id: 'j1', status: JobStatus.assigned)]));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('job-print-list')), findsOneWidget);
  });

  testWidgets('empty state saat tak ada job aktif', (tester) async {
    await tester.pumpWidget(_wrap(user: teknisi, jobs: const []));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada job aktif.'), findsOneWidget);
  });

  testWidgets('baris job memuat pelanggan, lokasi kerja, catatan, teknisi, dan harga jasa (admin); teknisi tanpa dua yang terakhir',
      (tester) async {
    final jobs = [
      _job(
        id: 'j1',
        status: JobStatus.menungguReview,
        technician: 'Andi',
        workAddress: 'Jl. Mawar 5, Mojosari, Kabupaten Mojokerto',
        notes: 'Bawa tangga',
        priced: false,
        findingsSentAt: DateTime(2026, 11, 18),
      ),
    ];
    await tester.pumpWidget(_wrap(user: admin, jobs: jobs));
    await tester.pumpAndSettle();
    expect(find.text('Budi'), findsOneWidget);
    expect(find.text('LG Dualcool'), findsOneWidget);
    expect(find.text('Jl. Mawar 5, Mojosari, Kabupaten Mojokerto'), findsOneWidget);
    expect(find.text('Catatan: Bawa tangga'), findsOneWidget);
    expect(find.text('Andi'), findsOneWidget);
    expect(find.text('Tentukan harga jasa'), findsOneWidget);
    expect(find.text('1 job'), findsOneWidget);
    expect(find.byKey(const Key('job-reset')), findsNothing);

    await tester.enterText(find.byKey(const Key('job-search')), 'budi');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('job-reset')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_wrap(user: teknisi, jobs: jobs));
    await tester.pumpAndSettle();
    // Job menunggu review ada di tab-nya sendiri.
    await tester.tap(find.byKey(const Key('job-tab-review')));
    await tester.pumpAndSettle();
    expect(find.text('Jl. Mawar 5, Mojosari, Kabupaten Mojokerto'), findsOneWidget);
    expect(find.text('Andi'), findsNothing);
    expect(find.text('Tentukan harga jasa'), findsNothing);
  });

  testWidgets('teknisi: tab Aktif (ditugaskan + dikerjakan) terbuka duluan, Menunggu Review terpisah, dengan jumlahnya',
      (tester) async {
    // Layar tinggi supaya keempat kartu tergambar sekaligus.
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap(user: teknisi, jobs: [
      _job(id: 'a', status: JobStatus.assigned, member: 'Andi', orderId: 'o1', type: 'cuci'),
      _job(id: 'b', status: JobStatus.assigned, member: 'Bayu', orderId: 'o2', reviewNote: 'Foto buram'),
      _job(id: 'c', status: JobStatus.sedangDikerjakan, member: 'Citra', orderId: 'o3'),
      // Satu order dua unit: satu sudah dikerjakan = seluruh baris bertanda Dikerjakan.
      _job(id: 'd1', status: JobStatus.assigned, member: 'Dodi', orderId: 'o4', type: 'cuci'),
      _job(id: 'd2', status: JobStatus.sedangDikerjakan, member: 'Dodi', orderId: 'o4', type: 'cuci'),
      _job(id: 'e', status: JobStatus.menungguReview, member: 'Eka', orderId: 'o5'),
      _job(id: 'f', status: JobStatus.selesai, member: 'Fajar', orderId: 'o6'),
    ]));
    await tester.pumpAndSettle();

    String names() => [
          for (final n in ['Andi', 'Bayu', 'Citra', 'Dodi', 'Eka', 'Fajar'])
            if (find.text(n).evaluate().isNotEmpty) n
        ].join(',');
    expect(names(), 'Andi,Bayu,Citra,Dodi');
    expect(find.byType(JobTechCard), findsNWidgets(4)); // kartu teknisi bertingkat
    expect(find.descendant(of: find.byKey(const Key('job-tab-aktif')), matching: find.text('4')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('job-tab-review')), matching: find.text('1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('job-tab-review')));
    await tester.pumpAndSettle();
    expect(names(), 'Eka');
  });

  testWidgets('teknisi: tab kosong memberi pesan sendiri, filter hari tetap ada', (tester) async {
    await tester.pumpWidget(_wrap(user: teknisi, jobs: [
      _job(id: 'a', status: JobStatus.assigned, scheduledDate: DateTime.now()),
    ]));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('job-sort-nearest')), findsOneWidget);
    expect(find.text('Besok'), findsOneWidget); // chip filter hari

    await tester.tap(find.byKey(const Key('job-tab-review')));
    await tester.pumpAndSettle();
    expect(find.text('Tidak ada job yang menunggu review.'), findsOneWidget);
  });

  testWidgets('teknisi: kartu memuat semua isi (nama, unit, rincian, lokasi, catatan, jenis, jadwal, masuk) dan status', (tester) async {
    final now = DateTime.now();
    await tester.pumpWidget(_wrap(
      user: teknisi,
      jobs: [
        _job(
          id: 'j1',
          status: JobStatus.assigned,
          member: 'PK Melati',
          brand: 'Daikin',
          model: 'Inverter 1 PK',
          unitParts: 'split • Ruang tamu',
          workAddress: 'Jl. Industri Persada Blok 5',
          notes: 'Pending, penawaran ulang',
          type: 'pasang', // jenis bebas ketikan admin
          scheduledDate: DateTime(now.year, now.month, now.day + 3),
          createdAt: DateTime(2026, 11, 24, 16, 43),
        ),
      ],
    ));
    await tester.pumpAndSettle();

    expect(find.text('PK Melati'), findsOneWidget);
    expect(find.text('Ditugaskan'), findsOneWidget); // badge status (tab hanya Aktif / Menunggu Review)
    expect(find.text('Daikin Inverter 1 PK'), findsOneWidget);
    expect(find.text('split • Ruang tamu'), findsOneWidget);
    expect(find.text('Jl. Industri Persada Blok 5'), findsOneWidget);
    expect(find.text('Catatan: Pending, penawaran ulang'), findsOneWidget);
    expect(find.textContaining('Pasang · Jadwal', findRichText: true), findsOneWidget); // huruf pertama dibesarkan
    expect(find.text('Masuk 24 Nov 2026 16.43'), findsOneWidget);
    expect(find.byKey(const Key('late-days')), findsNothing); // jadwal masih ke depan
    expect(find.byKey(const Key('complaint-badge')), findsNothing);
  });

  testWidgets('teknisi: jadwal lewat = "terlambat N hari" merah; komplain berbadge; menunggu review tidak terlambat', (tester) async {
    final now = DateTime.now();
    final twoDaysAgo = DateTime(now.year, now.month, now.day - 2);
    await tester.pumpWidget(_wrap(
      user: teknisi,
      jobs: [
        _job(id: 'a', status: JobStatus.assigned, member: 'Telat', orderId: 'o1', scheduledDate: twoDaysAgo, complaintOfJobId: 'x'),
      ],
    ));
    await tester.pumpAndSettle();
    expect(find.text('terlambat 2 hari'), findsOneWidget);
    expect(find.byKey(const Key('complaint-badge')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_wrap(
      user: teknisi,
      jobs: [_job(id: 'b', status: JobStatus.menungguReview, member: 'Review', orderId: 'o2', scheduledDate: twoDaysAgo)],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('job-tab-review')));
    await tester.pumpAndSettle();
    expect(find.text('Review'), findsOneWidget);
    expect(find.byKey(const Key('late-days')), findsNothing); // sudah diajukan selesai
  });

  testWidgets('teknisi: urutan Terdekat tampil di baris jumlah dan Reset membatalkannya', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserProvider.overrideWith((ref) => Stream.value(teknisi)),
        jobsForCurrentUserProvider.overrideWith((ref) => Future.value([_job(id: 'j1', status: JobStatus.assigned, member: 'Dekat')])),
        notificationsStreamProvider.overrideWith((ref) => Stream.value(const [])),
        jobDistancesCallerProvider.overrideWithValue((ids) async => JobDistancesResult.fromJson({
              'pending': 0,
              'items': [
                {'jobId': 'j1', 'km': 3.4, 'state': 'ok', 'precision': 'titik'},
              ],
            })),
      ],
      child: const MaterialApp(home: JobListScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('job-sort-nearest')));
    await tester.pumpAndSettle();
    expect(find.text('1 job · Terdekat dari Toko'), findsOneWidget);
    expect(find.text('± 3,4 km dari toko'), findsOneWidget);

    await tester.tap(find.byKey(const Key('job-reset')));
    await tester.pumpAndSettle();
    expect(find.text('1 job'), findsOneWidget);
    expect(find.text('± 3,4 km dari toko'), findsNothing);
  });

  test('lateDays: hari kalender, tidak negatif; jobBadgeColors membedakan Ditugaskan dan Menunggu Review', () {
    final now = DateTime(2026, 12, 7, 15, 30);
    expect(lateDays(DateTime(2026, 12, 7, 8), now), 0); // hari ini
    expect(lateDays(DateTime(2026, 12, 8), now), 0); // besok
    expect(lateDays(DateTime(2026, 12, 6, 23, 59), now), 1);
    expect(lateDays(DateTime(2026, 11, 30), now), 7);
    expect(jobBadgeColors(JobStatus.assigned).$1, isNot(jobBadgeColors(JobStatus.menungguReview).$1));
  });
}
