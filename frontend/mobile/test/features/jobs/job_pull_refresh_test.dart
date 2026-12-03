import 'package:epos_ac/core/router/app_router.dart';
import 'package:epos_ac/core/theme/app_theme.dart';
import 'package:epos_ac/data/models/app_user.dart';
import 'package:epos_ac/data/models/job_finding.dart';
import 'package:epos_ac/data/models/material_request.dart';
import 'package:epos_ac/data/models/technician_job.dart';
import 'package:epos_ac/features/jobs/job_detail_screen.dart';
import 'package:epos_ac/features/jobs/job_history_screen.dart';
import 'package:epos_ac/features/jobs/job_list_screen.dart';
import 'package:epos_ac/features/jobs/job_providers.dart';
import 'package:epos_ac/features/notifications/notifications_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Tarik ke bawah untuk memuat ulang di layar job (detail, Job Saya / Antrian, Riwayat).

const _teknisi = AppUser(uid: 't1', email: 'e', displayName: 'Tek', role: UserRole.teknisi);

TechnicianJob _job(String id, {JobStatus status = JobStatus.sedangDikerjakan, String? reviewNote}) => TechnicianJob(
      id: id,
      orderId: 'o1',
      memberId: 'm1',
      unitId: 'u$id',
      technicianId: 't1',
      type: 'cuci',
      status: status,
      memberName: 'Budi',
      unitBrand: 'Daikin',
      unitModel: 'SK$id',
      unitBarcode: 'BC$id',
      reviewNote: reviewNote,
    );

/// Tarikan dari atas daftar sampai lingkaran muat ulang terpicu, lalu tunggu selesai.
Future<void> _pull(WidgetTester tester) async {
  final list = find.descendant(of: find.byType(RefreshIndicator), matching: find.byType(Scrollable)).first;
  await tester.fling(list, const Offset(0, 500), 1000);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('detail job: tarik ke bawah memuat ulang job dan temuan, Diagnosa yang sedang diketik tetap',
      (tester) async {
    var jobCalls = 0;
    var findingCalls = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserProvider.overrideWith((ref) => Stream.value(_teknisi)),
        jobProvider.overrideWith((ref, id) {
          jobCalls++;
          // Panggilan kedua: admin baru saja mengembalikan job dengan catatan.
          return Future.value(_job(id, reviewNote: jobCalls > 1 ? 'Foto sesudah kurang jelas' : null));
        }),
        jobFindingsProvider.overrideWith((ref, id) {
          findingCalls++;
          return Future.value(const <JobFinding>[]);
        }),
        jobRequestsProvider.overrideWith((ref, id) => Future.value(const <MaterialRequest>[])),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: const JobDetailScreen(jobId: '1')),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dikembalikan admin'), findsNothing);

    await tester.enterText(find.byKey(const Key('job-notes')), 'Freon kurang, belum disimpan');
    // Mengetik menggulir daftar ke kolom Diagnosa; kembali ke atas dulu seperti teknisi sebelum menarik.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.drag(find.descendant(of: find.byType(RefreshIndicator), matching: find.byType(Scrollable)).first,
        const Offset(0, 3000));
    await tester.pumpAndSettle();
    final before = (jobs: jobCalls, findings: findingCalls);

    await _pull(tester);

    expect(jobCalls, greaterThan(before.jobs));
    expect(findingCalls, greaterThan(before.findings));
    expect(find.text('Dikembalikan admin: Foto sesudah kurang jelas'), findsOneWidget);
    final notes = tester.widget<TextField>(find.byKey(const Key('job-notes')));
    expect(notes.controller!.text, 'Freon kurang, belum disimpan');
  });

  testWidgets('Job Saya: tarik ke bawah memuat ulang daftar, juga saat daftar kosong', (tester) async {
    var calls = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserProvider.overrideWith((ref) => Stream.value(_teknisi)),
        jobsForCurrentUserProvider.overrideWith((ref) {
          calls++;
          return Future.value(calls == 1 ? const <TechnicianJob>[] : [_job('1', status: JobStatus.assigned)]);
        }),
        notificationsStreamProvider.overrideWith((ref) => Stream.value(const [])),
      ],
      child: const MaterialApp(home: JobListScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('job-count')), findsNothing);

    await _pull(tester);

    expect(calls, 2);
    expect(find.text('1 job'), findsOneWidget);
  });

  testWidgets('Riwayat Servis: tarik ke bawah memuat ulang halaman yang sedang dibuka', (tester) async {
    var calls = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        jobHistoryProvider.overrideWith((ref, page) {
          calls++;
          return Future.value((
            items: [_job('1', status: JobStatus.selesai)],
            total: 1,
            totalPages: 1,
          ));
        }),
      ],
      child: const MaterialApp(home: JobHistoryScreen()),
    ));
    await tester.pumpAndSettle();
    expect(calls, 1);

    await _pull(tester);

    expect(calls, 2);
  });
}
