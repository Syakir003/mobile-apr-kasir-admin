import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/notice_panel.dart';
import '../../core/widgets/status_badge.dart';
import '../../core/utils/error_message.dart';
import '../../data/models/app_user.dart';
import '../../data/models/job_finding.dart';
import '../../data/models/job_photo.dart' show PhotoKind;
import '../../data/models/material_request.dart';
import '../../data/models/technician_job.dart';
import '../pos/cart_state.dart' show formatRupiah;
import '../members/unit_label_pdf.dart';
import 'add_unit_sheet.dart';
import 'complaint_sheet.dart';
import 'edit_order_sheet.dart';
import 'job_list_screen.dart' show jobStatusColor;
import 'job_providers.dart';
import 'job_report_pdf.dart';
import 'job_requests_section.dart';
import 'service_pricing_card.dart';
import 'teknisi_tutorial.dart';
import 'technician_multi_picker.dart';
import '../../core/widgets/app_refresh.dart';
import '../../core/widgets/app_skeleton.dart';
import '../../core/widgets/form_field.dart';
import '../../core/widgets/empty_state.dart';

/// Detail satu job teknisi + aksi berbasis peran & status:
/// teknisi memulai (scan barcode) lalu menyelesaikan (isi diagnosa);
/// admin/kasir menugaskan teknisi; admin membatalkan.
class JobDetailScreen extends ConsumerStatefulWidget {
  const JobDetailScreen({super.key, required this.jobId});

  final String jobId;

  @override
  ConsumerState<JobDetailScreen> createState() => _JobDetailScreenState();
}

class _JobDetailScreenState extends ConsumerState<JobDetailScreen> {
  final _notes = TextEditingController();
  // Keterangan teknisi: catatan SATU ORDER untuk admin (beda dari _notes = Diagnosa per unit/job).
  final _keterangan = TextEditingController();
  bool _busy = false;
  bool _notesInit = false;
  bool _keteranganInit = false;

  /// Popup pengingat scan: sekali per kunjungan halaman, tanpa "jangan tampilkan lagi".
  bool _reminderShown = false;

  /// Teknisi membuka job yang unitnya belum discan: ingatkan scan (dan foto sebelum). [hasBefore] mengembalikan null
  /// bila temuan unit itu belum termuat; popup menunggu sampai semuanya termuat supaya versinya benar.
  void _maybeRemind(List<TechnicianJob> jobs, bool? Function(TechnicianJob) hasBefore, {required bool multi}) {
    if (_reminderShown) return;
    final unscanned = [
      for (final j in jobs)
        if (j.status == JobStatus.assigned && !j.scanDone) j
    ];
    if (unscanned.isEmpty) return;
    if (unscanned.any((j) => !j.isSlot && hasBefore(j) == null)) return;
    _reminderShown = true;
    final text = scanReminderText(
      unscanned: unscanned.length,
      slots: unscanned.where((j) => j.isSlot).length,
      withoutPhoto: unscanned.where((j) => !j.isSlot && hasBefore(j) == false).length,
      multi: multi,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('scan-reminder'),
          title: Text(text.title),
          content: Text(text.body),
          actions: [
            FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Mengerti')),
          ],
        ),
      );
    });
  }

  @override
  void dispose() {
    _notes.dispose();
    _keterangan.dispose();
    super.dispose();
  }

  /// Jalankan aksi lalu segarkan; true bila berhasil (dipakai sheet "scan dulu" untuk menutup dirinya).
  Future<bool> _run(Future<void> Function() action, String okMessage) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      // Tanpa realtime: segarkan detail & daftar setelah perubahan.
      ref.invalidate(jobProvider(widget.jobId));
      ref.invalidate(jobsForCurrentUserProvider);
      if (!mounted) return true;
      messenger.showSnackBar(SnackBar(content: Text(okMessage)));
      return true;
    } catch (e) {
      if (!mounted) return false;
      messenger.showSnackBar(SnackBar(
        content: Text(errorMessage(e)),
        backgroundColor: AppColors.danger,
      ));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Mulai Job. Unit yang scan-nya sudah diakui (klaim slot) dimulai tanpa scan ulang.
  /// [fromSendFindings] = dipanggil dari sheet Kirim Temuan, jadi pesannya menyuruh kirim temuan.
  Future<bool> _start(TechnicianJob job, {bool fromSendFindings = false}) async {
    final caller = ref.read(updateJobStatusCallerProvider);
    var scanned = '';
    if (!job.startScanWaived) {
      final code = await _scanBarcode(
        job.unitBarcode,
        unitLabel: job.unitTitle.isEmpty ? 'unit pada job ini' : job.unitTitle,
      );
      if (code == null) return false;
      scanned = code;
    }
    final ok = await _run(
      () => caller({'jobId': job.id, 'action': 'start', 'scannedBarcode': scanned}),
      fromSendFindings ? 'Scan berhasil, job dimulai. Silakan kirim temuan.' : 'Job dimulai.',
    );
    if (ok) ref.invalidate(jobFindingsProvider(job.id));
    return ok;
  }

  /// Slot "teknisi yang scan": scan barcode unit pelanggan order ini; server mengisi slot kosong pertama milik teknisi.
  /// [orderJobIds] = semua job order (dimuat ulang setelah slot terisi; slot yang terisi bisa beda dari [host]).
  Future<void> _claimSlot(TechnicianJob host, List<String> orderJobIds) async {
    final code = await _scanBarcode('', unitLabel: 'AC yang dikerjakan', acceptAny: true);
    if (code == null) return;
    await _claimCode(host, code, orderJobIds);
  }

  Future<void> _claimCode(TechnicianJob host, String code, List<String> orderJobIds) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await claimUnit(host.id, code);
      for (final id in {...orderJobIds, r.jobId}) {
        ref.invalidate(jobProvider(id));
        ref.invalidate(jobFindingsProvider(id));
      }
      ref.invalidate(jobsForCurrentUserProvider);
      ref.invalidate(jobQueueProvider);
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(r.remainingSlots > 0
            ? 'Scan berhasil. Unit masuk ke pekerjaan. Sisa ${r.remainingSlots} slot yang belum discan.'
            : 'Scan berhasil. Unit masuk ke pekerjaan. Semua slot sudah terisi.'),
      ));
      if (r.needsData) {
        messenger.showSnackBar(const SnackBar(
          content: Text(
              'Data unit ini belum lengkap. Scan QR-nya di Scan Unit dan isi merk + PK sebelum unit bisa dimulai.'),
        ));
      }
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text('Scan gagal. ${errorMessage(e)}'),
        backgroundColor: AppColors.danger,
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Mulai satu unit yang scan-nya sudah diakui (hasil klaim slot), tanpa scan ulang.
  Future<void> _startWithoutScan(TechnicianJob job) async {
    final caller = ref.read(updateJobStatusCallerProvider);
    final ok = await _run(
      () => caller({'jobId': job.id, 'action': 'start', 'scannedBarcode': ''}),
      'Unit dimulai.',
    );
    if (ok) {
      ref.invalidate(jobProvider(job.id));
      ref.invalidate(jobFindingsProvider(job.id));
    }
  }

  /// Servis banyak AC dengan slot kosong: kode yang BUKAN unit order ini mengisi slot; kode unit order ini yang
  /// belum dimulai diproses seperti scan biasa (foto sebelum wajib ada).
  Future<void> _scanWithSlots(
    TechnicianJob host,
    List<TechnicianJob> startable,
    List<TechnicianJob> active,
    List<String> orderJobIds,
    List<({String label, String? hint})> pending,
  ) async {
    final code = await _scanBarcode('',
        unitLabel: 'AC yang dikerjakan', acceptAny: true, pending: pending);
    if (code == null) return;
    final known = [for (final j in active) if (j.unitBarcode.isNotEmpty) j.unitBarcode.trim()];
    if (!known.contains(code.trim())) {
      await _claimCode(host, code, orderJobIds);
      return;
    }
    final match = startable.where((j) => j.unitBarcode.trim() == code.trim());
    if (!mounted) return;
    if (match.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Scan gagal. Unit ini sudah discan/dimulai.'),
        backgroundColor: AppColors.danger,
      ));
      return;
    }
    final caller = ref.read(updateJobStatusCallerProvider);
    final job = match.first;
    await _run(
      () => caller({'jobId': job.id, 'action': 'start', 'scannedBarcode': code}),
      'Unit dimulai: ${job.unitTitle}.',
    );
    ref.invalidate(jobProvider(job.id));
    ref.invalidate(jobFindingsProvider(job.id));
  }

  /// Servis banyak AC: scan barcode salah satu unit yang belum discan = unit itu dimulai.
  /// [pending] = semua unit yang belum discan (label + keterangan kenapa belum bisa), ditampilkan di sheet scan.
  Future<void> _startUnit(
      List<TechnicianJob> startable, List<({String label, String? hint})> pending) async {
    final scanned = await _scanBarcode('',
        unitLabel: 'salah satu unit yang belum discan',
        accepted: [for (final j in startable) j.unitBarcode],
        pending: pending);
    if (scanned == null) return;
    final match = startable.firstWhere((j) => j.unitBarcode.trim() == scanned.trim());
    final caller = ref.read(updateJobStatusCallerProvider);
    await _run(
      () => caller({'jobId': match.id, 'action': 'start', 'scannedBarcode': scanned}),
      'Scan berhasil, unit dimulai: ${match.unitTitle}.',
    );
    ref.invalidate(jobProvider(match.id));
    ref.invalidate(jobFindingsProvider(match.id));
  }

  /// Servis banyak AC: Ajukan Selesai berlaku untuk SEMUA unit sekaligus (server memeriksa atomik).
  Future<void> _submitAll(TechnicianJob first, TechnicianJob host, List<String> ids) async {
    final caller = ref.read(updateJobStatusCallerProvider);
    await _run(
      () async {
        await _flushKeterangan(first, host);
        await caller({'jobId': first.id, 'action': 'submit_review', 'allInOrder': true});
      },
      'Seluruh unit diajukan untuk review.',
    );
    for (final id in ids) {
      ref.invalidate(jobProvider(id));
      ref.invalidate(jobFindingsProvider(id));
    }
  }

  Future<void> _saveNotes(TechnicianJob job) =>
      _run(() => saveJobNotes(job.id, _notes.text.trim()), 'Catatan disimpan.');

  /// Simpan Keterangan teknisi (satu order). [host] = job aktif milik teknisi yang dipakai sebagai pintu masuk API.
  Future<void> _saveKeterangan(TechnicianJob host) => _run(
      () => saveJobKeterangan(host.id, _keterangan.text.trim()), 'Keterangan disimpan.');

  /// Sebelum Ajukan Selesai: Keterangan yang belum disimpan ikut tersimpan. [current] = job dengan data order terbaru
  /// (pembanding), [host] = job aktif tujuan PATCH. Melempar bila gagal supaya pengajuan tidak jalan.
  Future<void> _flushKeterangan(TechnicianJob current, TechnicianJob host) async {
    final text = _keterangan.text.trim();
    if (text == (current.technicianNote ?? '').trim()) return;
    await saveJobKeterangan(host.id, text);
  }

  Future<void> _submitReview(TechnicianJob job) async {
    final caller = ref.read(updateJobStatusCallerProvider);
    await _run(
      () async {
        await _flushKeterangan(job, job);
        await caller({
          'jobId': job.id,
          'action': 'submit_review',
          'notes': _notes.text.trim(),
        });
      },
      'Pekerjaan diajukan, menunggu review admin.',
    );
    ref.invalidate(jobFindingsProvider(job.id));
  }

  Future<void> _cancel(TechnicianJob job) async {
    // Aksi destruktif tanpa undo — minta konfirmasi dulu.
    final yakin = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Batalkan Job?'),
        content: Text(
          'Pekerjaan ${job.typeLabel} untuk ${job.memberName.isNotEmpty ? job.memberName : 'pelanggan ini'} '
          'akan dibatalkan. Tindakan ini tidak bisa dikembalikan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Tidak jadi'),
          ),
          FilledButton(
            key: const Key('confirm-cancel-job'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.red600),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ya, batalkan'),
          ),
        ],
      ),
    );
    if (yakin != true) return;

    final caller = ref.read(updateJobStatusCallerProvider);
    await _run(
      () => caller({'jobId': job.id, 'action': 'cancel'}),
      'Job dibatalkan.',
    );
  }

  /// Buka pemindai; kembalikan barcode bila cocok dengan [expected], null bila
  /// dibatalkan. Barcode salah ditolak di dalam sheet (rule 8.2).
  ///
  /// [unitLabel] dipakai sebagai petunjuk di layar — nilai [expected] sendiri
  /// tidak pernah ditampilkan utuh, lihat [_ScanSheet].
  Future<String?> _scanBarcode(String expected,
      {required String unitLabel,
      List<String>? accepted,
      bool acceptAny = false,
      List<({String label, String? hint})>? pending}) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
      builder: (sheetContext) =>
          _ScanSheet(
              expected: expected,
              unitLabel: unitLabel,
              accepted: accepted,
              acceptAny: acceptAny,
              pending: pending),
    );
  }

  /// Tambah Unit AC (teknisi): scan QR unit berlabel milik pelanggan job ini (server yang memeriksa kecocokannya),
  /// atau buat QR baru untuk AC tanpa label lalu langsung cetak labelnya.
  Future<void> _addUnit(TechnicianJob job) async {
    final input = await showModalBottomSheet<AddUnitInput>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
      builder: (_) => AddUnitSheet(
        jobType: job.type,
        onScan: () => _scanBarcode('', unitLabel: 'unit AC yang ditambahkan', acceptAny: true),
      ),
    );
    if (input == null) return;
    AddUnitResult? result;
    await _run(() async => result = await addUnitToJob(job.id, input), 'Unit AC ditambahkan ke job.');
    ref.invalidate(jobQueueProvider);
    final added = result;
    if (added != null && added.needsLabel) await _printUnitLabel(job.id, added.unitId);
  }

  /// Cetak label QR satu unit "QR dulu" (teknisi yang mencetak dan menempelnya di AC).
  Future<void> _printUnitLabel(String jobId, String unitId) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final unit = await fetchUnitForLabel(jobId, unitId);
      if (unit == null) throw Exception('Data unit untuk label tidak ditemukan.');
      await Printing.layoutPdf(
        onLayout: (_) => buildUnitLabelPdf(unit),
        name: 'Label-${unit.barcodeValue}',
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        content: Text('Gagal menyiapkan label: ${errorMessage(e)}'),
        backgroundColor: AppColors.danger,
      ));
    }
  }

  Widget _addUnitButton(TechnicianJob job) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: OutlinedButton.icon(
          key: const Key('add-unit'),
          onPressed: _busy ? null : () => _addUnit(job),
          icon: const Icon(Icons.add),
          label: const Text('Tambah Unit AC'),
        ),
      );

  /// Buka dialog cetak/simpan Laporan Pekerjaan, dengan umpan balik jelas
  /// (pola sama dengan `_shareReceipt` di invoice_detail_screen.dart).
  Future<void> _printJobReport(
    BuildContext context,
    TechnicianJob job,
    List<MaterialRequest> requests,
    List<TechnicianJob> orderJobs,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final materials = requests
        .where((r) => r.isApproved)
        .expand((r) => r.items)
        .toList(growable: false);
    try {
      await Printing.layoutPdf(
        onLayout: (_) => buildJobReportPdf(job, materials, orderJobs: orderJobs),
        name: 'Laporan-Pekerjaan-${job.id.substring(0, 8)}',
      );
      messenger.showSnackBar(
        const SnackBar(content: Text('Laporan Pekerjaan disiapkan.')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        content: Text('Gagal menyiapkan laporan: ${errorMessage(e)}'),
        backgroundColor: AppColors.danger,
      ));
    }
  }

  /// Tarik ke bawah: muat ulang job (dan semua unit seordernya), temuan, foto, pengajuan sparepart, pembayaran, dan
  /// harga jasa, supaya teknisi tidak perlu keluar halaman untuk melihat perubahan dari admin. Isian yang sedang
  /// diketik (Diagnosa, Keterangan) tidak ditimpa karena pengontrolnya hanya diisi sekali.
  Future<void> _reload() async {
    final siblings = ref.read(jobProvider(widget.jobId)).valueOrNull?.siblingIds ?? const <String>[];
    final ids = [widget.jobId, ...siblings];
    for (final id in ids) {
      ref.invalidate(jobFindingsProvider(id));
      ref.invalidate(jobRequestsProvider(id));
      ref.invalidate(jobPaymentInfoProvider(id));
      ref.invalidate(servicePricingProvider(id));
    }
    await Future.wait([for (final id in ids) ref.refresh(jobProvider(id).future)]);
  }

  @override
  Widget build(BuildContext context) {
    final jobAsync = ref.watch(jobProvider(widget.jobId));
    final role = ref.watch(currentUserProvider).value?.role;
    final unitId = jobAsync.valueOrNull?.unitId;
    // Servis banyak AC: laporan satu untuk seluruh order, jadi ikutkan job & pengajuan semua unit.
    final siblingIds = jobAsync.valueOrNull?.siblingIds ?? const <String>[];
    final requests = [
      for (final id in [widget.jobId, ...siblingIds])
        ...(ref.watch(jobRequestsProvider(id)).valueOrNull ?? const <MaterialRequest>[]),
    ];
    final orderJobs = [
      if (jobAsync.value != null) jobAsync.value!,
      for (final id in siblingIds)
        if (ref.watch(jobProvider(id)).valueOrNull case final j?) j,
    ];

    // Bar aksi teknisi (Mulai/Ajukan) menempel di bawah layar. Diisi saat `body` dievaluasi, lalu dibaca oleh
    // `bottomNavigationBar` (argumen bernama dievaluasi sesuai urutan penulisan: body harus di atasnya).
    Widget? bar;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Detail Job'),
        actions: [
          if (role == UserRole.teknisi)
            IconButton(
              key: const Key('job-tutorial'),
              icon: const Icon(Icons.help_outline),
              tooltip: 'Tutorial',
              onPressed: () => showTeknisiTutorial(context),
            ),
          // Kasir/admin/teknisi bisa cetak laporan pekerjaan (rangkap kartu
          // garansi) kapan saja job sudah dimuat — cocok dicetak blank di
          // lapangan atau lengkap setelah job selesai.
          if (jobAsync.value != null)
            IconButton(
              key: const Key('print-job-report'),
              icon: const Icon(Icons.print_outlined),
              tooltip: 'Cetak Laporan Pekerjaan',
              onPressed: () =>
                  _printJobReport(context, jobAsync.value!, requests, orderJobs),
            ),
          // Teknisi perlu tahu apa yang pernah dikerjakan pada unit ini.
          if (unitId != null)
            IconButton(
              key: const Key('unit-history'),
              icon: const Icon(Icons.history),
              tooltip: 'Riwayat Service Unit',
              onPressed: () => context.go('/units/$unitId/history'),
            ),
        ],
      ),
      body: AppRefresh(
        onRefresh: _reload,
        child: jobAsync.when(
          loading: () => const AppSkeletonDetail(),
          error: (e, _) => AppRefreshFill(child: AppErrorState(error: e, onRetry: _reload)),
          data: (job) {
          if (job == null) {
            return const AppRefreshFill(child: Center(child: Text('Job tidak ditemukan.')));
          }
          if (!_notesInit && job.notes != null) {
            _notes.text = job.notes!;
            _notesInit = true;
          }
          if (!_keteranganInit && job.technicianNote != null) {
            _keterangan.text = job.technicianNote!;
            _keteranganInit = true;
          }
          if (job.siblingIds.isNotEmpty) {
            final r = _multiUnitBody(job, role);
            bar = r.bar;
            return r.body;
          }
          final findings = ref.watch(jobFindingsProvider(job.id)).valueOrNull;
          if (role == UserRole.teknisi) bar = _singleBar(job, findings);
          if (role == UserRole.teknisi) {
            _maybeRemind([job], (j) => findings?.any((f) => f.hasBefore), multi: false);
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _HeaderCard(job: job),
              const SizedBox(height: 12),
              _InfoCard(job: job),
              if ((job.orderNote ?? '').trim().isNotEmpty &&
                  !noteRepeatsComplaint(job.orderNote!, findings ?? const [])) ...[
                const SizedBox(height: 12),
                _WorkNoteCard(note: job.orderNote!),
              ],
              if (job.handovers.isNotEmpty) ...[
                const SizedBox(height: 12),
                _HandoverHistoryCard(items: job.handovers),
              ],
              _PaymentBanner(jobId: job.id),
              // Dialihkan saat sedang dikerjakan: kembali ke Ditugaskan, teknisi baru wajib scan ulang.
              if (job.startedAt != null && job.status == JobStatus.assigned) ...[
                const SizedBox(height: 12),
                NoticePanel(
                  tone: NoticeTone.warning,
                  icon: Icons.qr_code_scanner,
                  text:
                      'Menunggu scan ulang. Mulai pertama ${_formatDate(job.startedAt!)} (teknisi sebelumnya); scan barcode unit untuk melanjutkan.',
                ),
              ],
              if (role == UserRole.teknisi &&
                  job.status == JobStatus.sedangDikerjakan &&
                  (job.reviewNote ?? '').isNotEmpty) ...[
                const SizedBox(height: 12),
                NoticePanel(
                  tone: NoticeTone.warning,
                  icon: Icons.undo,
                  text: 'Dikembalikan admin: ${job.reviewNote}',
                ),
              ],
              if (job.isSlot) ...[
                // Slot "teknisi yang scan": detail unit, temuan, dan foto muncul setelah unitnya discan.
                const SizedBox(height: 12),
                _SlotCard(cancelled: job.status == JobStatus.dibatalkan),
              ] else ...[
                if ((job.status == JobStatus.assigned ||
                        job.status == JobStatus.sedangDikerjakan) &&
                    role == UserRole.teknisi) ...[
                  const SizedBox(height: 12),
                  _DiagnosisField(
                    controller: _notes,
                    busy: _busy,
                    onSave: () => _saveNotes(job),
                  ),
                ] else if (job.notes != null && job.notes!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _NotesCard(notes: job.notes!),
                ],
                const SizedBox(height: 12),
                _FindingsSection(
                  job: job,
                  canUpload: role == UserRole.teknisi &&
                      (job.status == JobStatus.assigned ||
                          job.status == JobStatus.sedangDikerjakan),
                  onStart: role == UserRole.teknisi
                      ? (j) => _start(j, fromSendFindings: true)
                      : null,
                ),
              ],
              const SizedBox(height: 12),
              JobRequestsSection(job: job),
              // Harga Jasa & Tagihan: admin/kasir, di bawah Pengajuan Tambahan (sama dengan web); job komplain tanpa tagihan.
              if ((role == UserRole.admin || role == UserRole.kasir) && job.complaintOfJobId == null) ...[
                const SizedBox(height: 12),
                ServicePricingCard(jobId: job.id),
              ],
              // Keterangan: paling bawah, tepat sebelum Ajukan Selesai (sama dengan web).
              ..._keteranganSection(
                current: job,
                host: job,
                editable: role == UserRole.teknisi &&
                    (job.status == JobStatus.assigned ||
                        job.status == JobStatus.sedangDikerjakan),
              ),
              const SizedBox(height: 20),
              ..._actions(job, role),
              if (role == UserRole.admin)
                EditOrderButton(jobs: [job], onSaved: () => ref.invalidate(jobProvider(job.id))),
              if (role == UserRole.admin)
                ComplaintButton(
                  anchorJobId: job.id,
                  jobs: [job],
                  onCreated: (id) => context.push('/jobs/$id'),
                ),
            ],
          );
          },
        ),
      ),
      bottomNavigationBar: bar,
    );
  }

  /// Servis banyak AC: satu halaman per order, section per unit; satu panel Mulai (scan tiap unit),
  /// satu Ajukan Selesai, satu pengajuan sparepart (sama dengan halaman web).
  ({Widget body, Widget? bar}) _multiUnitBody(TechnicianJob first, UserRole? role) {
    final ids = [first.id, ...first.siblingIds];
    final all = <TechnicianJob>[];
    for (final id in ids) {
      final j = id == first.id ? first : ref.watch(jobProvider(id)).valueOrNull;
      if (j != null) all.add(j);
    }
    all.sort((a, b) => (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0)));
    final findingsOf = {
      for (final j in all) j.id: ref.watch(jobFindingsProvider(j.id)).valueOrNull,
    };
    final isTeknisi = role == UserRole.teknisi;
    final allLoaded = all.length == ids.length;
    final active = all.where((j) => j.status != JobStatus.dibatalkan).toList();
    final working = active.where((j) => j.status == JobStatus.sedangDikerjakan).toList();
    final notStarted = active
        .where((j) => j.status == JobStatus.menungguPenugasan || j.status == JobStatus.assigned)
        .toList();
    bool hasBefore(TechnicianJob j) => findingsOf[j.id]?.any((f) => f.hasBefore) ?? false;
    // Unit yang bisa discan sekarang: sudah ditugaskan, ber-barcode, dan sudah ada foto sebelum.
    final startable = notStarted
        .where((j) =>
            j.status == JobStatus.assigned &&
            j.unitBarcode.isNotEmpty &&
            !j.unitAwaitingData &&
            !j.startScanWaived &&
            hasBefore(j))
        .toList();
    // Unit hasil klaim slot: scan-nya sudah diakui, jadi dimulai tanpa scan ulang begitu foto sebelum ada.
    final startWithoutScan = notStarted
        .where((j) =>
            j.status == JobStatus.assigned &&
            !j.isSlot &&
            j.startScanWaived &&
            !j.unitAwaitingData &&
            hasBefore(j))
        .toList();
    final slotCount =
        notStarted.where((j) => j.status == JobStatus.assigned && j.isSlot).length;
    if (isTeknisi && allLoaded) {
      _maybeRemind(active, (j) => findingsOf[j.id]?.any((f) => f.hasBefore), multi: true);
    }
    final requestsOf = {
      for (final j in all) j.id: ref.watch(jobRequestsProvider(j.id)).valueOrNull,
    };
    // Sama dengan gate submitForReview di server: temuan/foto lengkap, dan pengajuan sparepart tidak menggantung.
    String? blockerOf(TechnicianJob j) {
      final f = findingsOf[j.id];
      if (f == null) return 'memuat temuan…';
      final base = submitBlockedReason(j, f);
      if (base != null) return base;
      final r = requestsOf[j.id] ?? const <MaterialRequest>[];
      if (r.any((x) => x.isPending)) return 'pengajuan sparepart belum diputuskan';
      if (r.any((x) => x.needsUsage)) return 'sparepart disetujui belum ditandai terpakai';
      return null;
    }

    final canSubmitAll = allLoaded &&
        working.isNotEmpty &&
        notStarted.isEmpty &&
        working.every((j) => blockerOf(j) == null);
    final scannedCount = active.where((j) => j.scanDone).length;
    final holders = all.where(
        (j) => j.status == JobStatus.assigned || j.status == JobStatus.sedangDikerjakan);
    final holder = holders.isEmpty ? first : holders.first;
    // Job pemilik tombol Tambah Unit AC: yang masih Ditugaskan/Sedang Dikerjakan (sama dengan requestJob di web).
    final addUnitHost = holders.isEmpty ? null : holders.first;
    final allFindings = [
      for (final f in findingsOf.values) ...(f ?? const <JobFinding>[]),
    ];
    final returned = working.where((j) => (j.reviewNote ?? '').isNotEmpty).toList();
    String unitName(TechnicianJob j) =>
        '${j.unitTitle.isEmpty ? 'Unit AC' : j.unitTitle}${j.unitRoom.isEmpty ? '' : ' (${j.unitRoom})'}';
    String whyNotStartable(TechnicianJob j) => j.status != JobStatus.assigned
        ? 'belum ditugaskan'
        : j.isSlot
            ? 'unit menunggu discan'
            : j.unitAwaitingData
                ? 'data unit belum dilengkapi (QR dulu)'
                : j.unitBarcode.isEmpty
                    ? 'belum punya barcode'
                    : 'foto sebelum belum ada';
    // Status satu baris di header tiap unit (menggantikan daftar centang terpisah).
    (String, bool) stateOf(TechnicianJob j) => switch (j.status) {
          JobStatus.assigned when j.scanDone => (
              startWithoutScan.contains(j)
                  ? 'Sudah discan · siap dimulai'
                  : 'Sudah discan · ${whyNotStartable(j)}',
              !startWithoutScan.contains(j)
            ),
          JobStatus.menungguPenugasan || JobStatus.assigned => (
              j.isSlot
                  ? 'Unit menunggu discan'
                  : startable.contains(j)
                      ? 'Belum discan'
                      : 'Belum discan · ${whyNotStartable(j)}',
              true
            ),
          JobStatus.sedangDikerjakan => (blockerOf(j) ?? 'Siap diajukan', blockerOf(j) != null),
          _ => (j.status.label, false),
        };

    // Bar aksi bawah: satu tombol utama + satu baris alasan bila belum bisa.
    Widget? bar;
    if (isTeknisi && notStarted.isNotEmpty) {
      if (slotCount > 0 || notStarted.any((j) => !j.isSlot && !j.startScanWaived)) {
        final hint = notStarted.any((j) => j.unitAwaitingData)
            ? 'Data unit AC belum dilengkapi (QR dulu).'
            : slotCount > 0
                ? 'Scan barcode AC di lokasi untuk memasukkannya ke pekerjaan ($slotCount slot belum terisi). '
                    'Ajukan Selesai baru bisa setelah semua slot terisi atau dibatalkan.'
                : (startable.isEmpty && startWithoutScan.isEmpty)
                    ? 'Tambah temuan dan unggah foto SEBELUM di tiap unit dulu untuk memulai pekerjaan.'
                    : null;
        bar = _actionBar(
          hint: hint,
          icon: Icons.qr_code_scanner,
          label: slotCount > 0
              ? 'Scan unit & Mulai Job ($scannedCount/${active.length} unit discan)'
              : 'Mulai Pekerjaan ($scannedCount/${active.length} unit discan)',
          onPressed: slotCount > 0
              ? () => _scanWithSlots(holder, startable, active, ids, [
                    for (final j in notStarted)
                      (
                        label: unitName(j),
                        hint: startable.contains(j) || startWithoutScan.contains(j) ? null : whyNotStartable(j)
                      ),
                  ])
              : startable.isEmpty
                  ? null
                  : () => _startUnit(startable, [
                        for (final j in notStarted)
                          (label: unitName(j), hint: startable.contains(j) ? null : whyNotStartable(j)),
                      ]),
        );
      }
    } else if (isTeknisi && working.isNotEmpty) {
      final stuck = working.where((j) => blockerOf(j) != null).toList();
      bar = _actionBar(
        hint: canSubmitAll
            ? null
            : stuck.isEmpty
                ? 'Memuat data unit…'
                : '${unitName(stuck.first)}: ${blockerOf(stuck.first)}',
        icon: Icons.check_circle_outline,
        label: 'Ajukan Selesai (${working.length} unit)',
        onPressed: canSubmitAll ? () => _submitAll(first, holder, ids) : null,
      );
    }

    final body = ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _OrderHeaderCard(
          job: first,
          unitCount: all.length,
          status: active.isEmpty
              ? first.status
              : active.map((j) => j.status).reduce((a, b) => a.index <= b.index ? a : b),
        ),
        const SizedBox(height: 12),
        _InfoCard(job: first, showUnit: false),
        if ((first.orderNote ?? '').trim().isNotEmpty &&
            !noteRepeatsComplaint(first.orderNote!, allFindings)) ...[
          const SizedBox(height: 12),
          _WorkNoteCard(note: first.orderNote!),
        ],
        if (all.any((j) => j.handovers.isNotEmpty)) ...[
          const SizedBox(height: 12),
          _HandoverHistoryCard(items: mergeHandovers([for (final j in all) j.handovers])),
        ],
        if (isTeknisi && returned.isNotEmpty) ...[
          const SizedBox(height: 12),
          NoticePanel(
            tone: NoticeTone.warning,
            icon: Icons.undo,
            text: 'Dikembalikan admin: ${returned.first.reviewNote}',
          ),
        ],
        const SizedBox(height: 12),
        for (var i = 0; i < all.length; i++) ...[
          _UnitSection(
            key: ValueKey('unit-${all[i].id}'),
            job: all[i],
            index: i,
            stateText: stateOf(all[i]).$1,
            stateWarn: stateOf(all[i]).$2,
            defaultOpen: all[i].id == first.id || all.length <= 2,
            canEdit: isTeknisi &&
                (all[i].status == JobStatus.assigned ||
                    all[i].status == JobStatus.sedangDikerjakan),
            busy: _busy,
            onSaveNotes: (text) =>
                _run(() => saveJobNotes(all[i].id, text), 'Catatan disimpan.'),
            // Unit "QR dulu" (mis. AC tanpa label yang baru ditambahkan): teknisi yang mencetak labelnya.
            onPrintLabel: isTeknisi && all[i].unitAwaitingData && all[i].unitId != null
                ? () => _printUnitLabel(all[i].id, all[i].unitId!)
                : null,
            onStart: isTeknisi ? (j) => _start(j, fromSendFindings: true) : null,
          ),
          const SizedBox(height: 12),
        ],
        JobRequestsSection(
          job: holder,
          otherJobIds: [
            for (final j in all)
              if (j.id != holder.id) j.id
          ],
        ),
        if ((role == UserRole.admin || role == UserRole.kasir) && first.complaintOfJobId == null) ...[
          const SizedBox(height: 12),
          ServicePricingCard(jobId: first.id),
        ],
        // Keterangan: satu untuk seluruh order, dikirim lewat job aktif mana pun (holder).
        ..._keteranganSection(current: first, host: holder, editable: isTeknisi && holders.isNotEmpty),
        const SizedBox(height: 20),
        // Tombol utama (Mulai/Ajukan) ada di bar bawah layar; di sini hanya yang pendukung.
        if (isTeknisi && notStarted.isNotEmpty) ...[
          if (notStarted.any((j) => j.unitAwaitingData)) ...[
            _awaitingDataPanel(),
            const SizedBox(height: 10),
          ],
          for (final j in startWithoutScan)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: OutlinedButton.icon(
                key: ValueKey('start-no-scan-${j.id}'),
                onPressed: _busy ? null : () => _startWithoutScan(j),
                icon: const Icon(Icons.play_arrow),
                label: Text('Mulai ${unitName(j)} (tanpa scan ulang)'),
              ),
            ),
          if (addUnitHost != null) _addUnitButton(addUnitHost),
        ] else if (isTeknisi && working.isNotEmpty) ...[
          if (addUnitHost != null) _addUnitButton(addUnitHost),
        ] else if (active.isNotEmpty)
          _StatusHint(status: active.first.status),
        // Admin/Kasir: tugaskan/ganti teknisi selama masih ada unit yang belum dikerjakan (aturan sama
        // dengan 1 AC). Web mengirim allInOrder juga.
        if ((role == UserRole.admin || role == UserRole.kasir) && notStarted.isNotEmpty)
          _AssignPanel(
            key: ValueKey('assign-order-${notStarted.first.id}'),
            job: notStarted.first,
            busy: _busy,
            allInOrder: true,
            onAssigned: () {},
          ),
        if (role == UserRole.admin)
          EditOrderButton(
            jobs: all,
            onSaved: () {
              for (final id in ids) {
                ref.invalidate(jobProvider(id));
              }
            },
          ),
        if (role == UserRole.admin)
          ComplaintButton(
            anchorJobId: first.id,
            jobs: all,
            onCreated: (id) => context.push('/jobs/$id'),
          ),
      ],
    );
    return (body: body, bar: bar);
  }

  /// Kartu Keterangan teknisi (kosong bila tidak bisa diedit dan memang belum ada isinya).
  /// [current] = job dengan data order terbaru, [host] = job aktif tujuan penyimpanan.
  List<Widget> _keteranganSection({
    required TechnicianJob current,
    required TechnicianJob host,
    required bool editable,
  }) {
    final saved = (current.technicianNote ?? '').trim();
    if (!editable && saved.isEmpty) return const [];
    return [
      const SizedBox(height: 12),
      _KeteranganCard(
        controller: _keterangan,
        saved: saved,
        editable: editable,
        busy: _busy,
        onSave: () => _saveKeterangan(host),
      ),
    ];
  }

  /// Unit "QR dulu": backend menolak Mulai sampai merk/PK dilengkapi lewat Scan Unit.
  Widget _awaitingDataPanel({TechnicianJob? printFor}) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const NoticePanel(
            tone: NoticeTone.warning,
            icon: Icons.lock_outline,
            text:
                'Data unit AC ini belum dilengkapi (QR dulu). Scan QR-nya di Scan Unit dan isi merk/PK dulu sebelum memulai.',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('open-scan-unit'),
              onPressed: () => context.go('/scan'),
              icon: const Icon(Icons.qr_code_scanner, size: 18),
              label: const Text('Buka Scan Unit'),
            ),
          ),
          if (printFor != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('print-unit-label'),
                onPressed: () => _printUnitLabel(printFor.id, printFor.unitId!),
                icon: const Icon(Icons.print_outlined, size: 18),
                label: const Text('Cetak Label QR'),
              ),
            ),
        ],
      );

  List<Widget> _actions(TechnicianJob job, UserRole? role) {
    final isTeknisi = role == UserRole.teknisi;
    final isAdmin = role == UserRole.admin;
    final isKasir = role == UserRole.kasir;
    final widgets = <Widget>[];

    // Teknisi: tombol utama (Mulai / Scan Unit AC / Ajukan Selesai) ada di bar bawah layar (`_singleBar`); di sini
    // hanya panel pendukung dan Tambah Unit.
    var barShown = false;
    if (isTeknisi) {
      barShown = job.status == JobStatus.assigned || job.status == JobStatus.sedangDikerjakan;
      if (job.status == JobStatus.assigned && !job.isSlot && job.unitAwaitingData) {
        widgets.add(_awaitingDataPanel(printFor: job.unitId == null ? null : job));
        widgets.add(const SizedBox(height: 10));
      }
      // Customer sering minta tambah AC begitu teknisi tiba (sebelum mulai) atau di tengah servis; pemasangan tidak.
      if (job.type != 'pemasangan' &&
          (job.status == JobStatus.assigned || job.status == JobStatus.sedangDikerjakan)) {
        widgets.add(_addUnitButton(job));
      }
    }

    // Admin/Kasir: tugaskan/ganti teknisi selama belum dikerjakan.
    if ((isAdmin || isKasir) &&
        (job.status == JobStatus.menungguPenugasan ||
            job.status == JobStatus.assigned)) {
      widgets.add(_AssignPanel(job: job, busy: _busy, onAssigned: () {}));
    }

    // Admin: batalkan job yang belum selesai.
    if (isAdmin &&
        job.status != JobStatus.selesai &&
        job.status != JobStatus.dibatalkan) {
      widgets.add(const SizedBox(height: 10));
      widgets.add(SizedBox(
        height: 48,
        child: OutlinedButton.icon(
          onPressed: _busy ? null : () => _cancel(job),
          icon: const Icon(Icons.cancel_outlined, color: AppColors.coral),
          label: const Text('Batalkan Job'),
          style: AppButtonStyles.destructive(),
        ),
      ));
    }

    if (widgets.isEmpty && !barShown) {
      widgets.add(_StatusHint(status: job.status));
    }
    return widgets;
  }

  /// Bar bawah layar berisi satu tombol utama dan (bila belum bisa) satu baris alasannya. Selalu terlihat tanpa scroll.
  Widget _actionBar({
    String? hint,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return DecoratedBox(
      key: const Key('job-action-bar'),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hint != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(hint,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, height: 1.3, color: AppColors.slate600)),
                ),
              _primaryButton(icon: icon, label: label, onPressed: onPressed),
            ],
          ),
        ),
      ),
    );
  }

  /// Bar aksi teknisi untuk job satu unit: Mulai (Ditugaskan), Scan Unit AC (slot), atau Ajukan Selesai.
  Widget? _singleBar(TechnicianJob job, List<JobFinding>? loaded) {
    final findings = loaded ?? const <JobFinding>[];
    if (job.status == JobStatus.assigned && job.isSlot) {
      return _actionBar(
        hint: 'Scan barcode AC di lokasi; unitnya otomatis masuk ke pekerjaan ini.',
        icon: Icons.qr_code_scanner,
        label: 'Scan Unit AC',
        onPressed: () => _claimSlot(job, [job.id, ...job.siblingIds]),
      );
    }
    if (job.status == JobStatus.assigned) {
      // Server mewajibkan: unit ber-barcode, minimal satu foto SEBELUM pada temuan.
      final noBarcode = job.unitId == null || job.unitBarcode.isEmpty;
      final hasBefore = findings.any((f) => f.hasBefore);
      final hint = job.unitAwaitingData
          ? 'Data unit AC belum dilengkapi (QR dulu).'
          : noBarcode
              ? 'Unit pada job ini belum punya barcode. Hubungi admin.'
              : !hasBefore
                  ? 'Tambah temuan dan unggah foto SEBELUM dulu untuk memulai pekerjaan.'
                  : null;
      return _actionBar(
        hint: hint,
        icon: Icons.qr_code_scanner,
        label: 'Mulai Pekerjaan',
        onPressed: (hasBefore && !noBarcode && !job.unitAwaitingData) ? () => _start(job) : null,
      );
    }
    if (job.status == JobStatus.sedangDikerjakan) {
      final blocked = loaded == null ? null : submitBlockedReason(job, findings);
      return _actionBar(
        hint: blocked,
        icon: Icons.check_circle_outline,
        label: 'Ajukan Selesai',
        onPressed: (loaded != null && blocked == null) ? () => _submitReview(job) : null,
      );
    }
    return null;
  }

  Widget _primaryButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return SizedBox(
      height: 52,
      child: FilledButton.icon(
        onPressed: (_busy || onPressed == null) ? null : onPressed,
        icon: _busy
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white))
            : Icon(icon),
        label: Text(label),
      ),
    );
  }
}

/// Isi peringatan tagihan, atau null bila tidak perlu diperingatkan sama
/// sekali: job tanpa invoice (order manual belum ditagih) atau sudah lunas.
///
/// [mendesak] true saat belum ada pembayaran sepeser pun — dibedakan dari
/// DP/kurang bayar yang sudah sebagian tertagih.
({String judul, bool mendesak})? paymentWarningFor(JobPaymentInfo? info) {
  if (info == null || !info.hasInvoice || info.outstanding <= 0) return null;
  final mendesak = info.totalPaid <= 0;
  return (
    judul: mendesak ? 'Tagihan belum dibayar' : 'Tagihan ${info.status.label}',
    mendesak: mendesak,
  );
}

/// Peringatan status bayar — BUKAN blokir. Job tetap boleh dimulai walau
/// belum lunas (jasa AC lazim ditagih setelah pekerjaan selesai); teknisi
/// hanya diberi tahu supaya bisa menagih di tempat.
class _PaymentBanner extends ConsumerWidget {
  const _PaymentBanner({required this.jobId});
  final String jobId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(jobPaymentInfoProvider(jobId)).valueOrNull;
    final warning = paymentWarningFor(info);
    if (warning == null) return const SizedBox.shrink();

    final belumSamaSekali = warning.mendesak;
    final color = belumSamaSekali ? AppColors.danger : AppColors.warning;

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        key: const Key('job-payment-banner'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              belumSamaSekali
                  ? Icons.error_outline
                  : Icons.account_balance_wallet_outlined,
              size: 20,
              color: color,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    warning.judul,
                    style: TextStyle(
                        fontWeight: FontWeight.w700, color: color),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${info!.number} • sisa ${formatRupiah(info.outstanding)} '
                    'dari ${formatRupiah(info.grandTotal)}',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.slate600),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.job});
  final TechnicianJob job;

  @override
  Widget build(BuildContext context) {
    final color = jobStatusColor(job.status);
    final title = job.memberName.isNotEmpty
        ? job.memberName
        : (job.unitTitle.isEmpty ? 'Job servis' : job.unitTitle);
    final unit = job.unitTitle.isEmpty
        ? ''
        : ' · ${job.unitTitle}${job.unitRoom.isEmpty ? '' : ' (${job.unitRoom})'}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppColors.slate900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text('${job.typeLabel}$unit',
                          style: const TextStyle(color: AppColors.slate500)),
                    ],
                  ),
                ),
                StatusBadge(label: job.status.label, color: color),
              ],
            ),
            if (job.isComplaint) ...[
              const SizedBox(height: 12),
              _ComplaintBanner(job: job),
            ],
            const SizedBox(height: 12),
            _JobSteps(status: job.status),
          ],
        ),
      ),
    );
  }
}

/// Penanda job komplain. Tanpa tautan ke job awal: teknisi tidak boleh membukanya (403).
class _ComplaintBanner extends StatelessWidget {
  const _ComplaintBanner({required this.job});
  final TechnicianJob job;

  @override
  Widget build(BuildContext context) {
    final done = job.complaintOfCompletedAt;
    final by = job.complaintOfTechnicianName;
    final info = [
      if (done != null) 'Pengerjaan awal selesai ${_formatDate(done)}',
      if (by != null && by.isNotEmpty) 'oleh $by',
    ].join(' ');
    return Container(
      key: const Key('complaint-banner'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.replay_outlined, size: 18, color: AppColors.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Job komplain - pengerjaan ulang',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                const SizedBox(height: 2),
                Text('Tanpa tagihan baru.${info.isEmpty ? '' : ' $info.'}',
                    style: const TextStyle(fontSize: 12, color: AppColors.slate600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Posisi job di alurnya: Ditugaskan, Dikerjakan, Review admin, Selesai (seperti web).
class _JobSteps extends StatelessWidget {
  const _JobSteps({required this.status});
  final JobStatus status;

  static const _steps = [
    (JobStatus.assigned, 'Ditugaskan'),
    (JobStatus.sedangDikerjakan, 'Dikerjakan'),
    (JobStatus.menungguReview, 'Review admin'),
    (JobStatus.selesai, 'Selesai'),
  ];

  /// Empat segmen + satu baris teks ("Langkah 2 dari 4 · Dikerjakan"): tidak pernah pecah dua baris di layar sempit.
  @override
  Widget build(BuildContext context) {
    if (status == JobStatus.dibatalkan) return const SizedBox.shrink();
    final idx = status == JobStatus.menungguPenugasan
        ? -1
        : _steps.indexWhere((s) => s.$1 == status);
    // Selesai = semua segmen terisi; selain itu segmen aktif ikut terisi.
    final filled = idx < 0 ? 0 : idx + 1;
    final label = idx < 0 ? 'Menunggu penugasan' : 'Langkah ${idx + 1} dari ${_steps.length} · ${_steps[idx].$2}';
    return Column(
      key: const Key('job-steps'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          for (var i = 0; i < _steps.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: Container(
                height: 4,
                decoration: BoxDecoration(
                  color: i < filled ? AppColors.teal700 : AppColors.slate200,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.slate600)),
      ],
    );
  }
}

/// Link lokasi: link Google Maps yang diisi admin/kasir (hanya http/https); bila kosong,
/// cari alamat teksnya di Google Maps; bila alamat juga kosong, tidak ada link.
Uri? mapsUriFor(TechnicianJob job) => _mapsUri(job.memberMapsUrl, job.memberAddress);

/// Sama untuk titik lokasi kerja job (bila berbeda dari alamat member).
Uri? workMapsUriFor(TechnicianJob job) => _mapsUri(job.workMapsUrl, job.workAddress);

Uri? _mapsUri(String rawUrl, String rawAddress) {
  final url = rawUrl.trim();
  if (RegExp(r'^https?://', caseSensitive: false).hasMatch(url)) return Uri.tryParse(url);
  final address = rawAddress.trim();
  if (address.isEmpty) return null;
  return Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': address});
}

/// Teks "Buka di Maps" yang bisa diketuk.
class _MapsLink extends StatelessWidget {
  const _MapsLink({super.key, required this.uri});
  final Uri uri;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => launchUrl(uri, mode: LaunchMode.externalApplication),
        child: const Text('Buka di Maps',
            style: TextStyle(
                color: AppColors.teal700,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.underline)),
      );
}

/// Alamat titik lokasi kerja + link Maps-nya (rata kanan di baris info, rata kiri di section unit).
class _WorkLocationValue extends StatelessWidget {
  const _WorkLocationValue({required this.job, this.alignEnd = true});
  final TechnicianJob job;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final maps = workMapsUriFor(job);
    return Column(
      crossAxisAlignment: alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        if (job.workAddress.isNotEmpty)
          Text(job.workAddress,
              textAlign: alignEnd ? TextAlign.right : TextAlign.left,
              style: const TextStyle(
                  color: AppColors.slate900, fontSize: 14, fontWeight: FontWeight.w600)),
        if (maps != null) _MapsLink(key: const Key('open-work-maps'), uri: maps),
      ],
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.job, this.showUnit = true});
  final TechnicianJob job;

  /// Servis banyak AC: data unit ada di section tiap unit, bukan di kartu order.
  final bool showUnit;

  @override
  Widget build(BuildContext context) {
    final maps = mapsUriFor(job);
    // Baris tanpa isi (No. HP, Alamat, Lokasi tanpa tautan) tidak ditampilkan: sebelumnya tabel 8 baris
    // berisi "-" menghabiskan layar pertama.
    final rows = <Widget>[
      _row('Pelanggan', job.memberName.isEmpty ? '-' : job.memberName),
      if (job.memberPhone.isNotEmpty) _row('No. HP', job.memberPhone),
      if (job.memberAddress.isNotEmpty) _row('Alamat', job.memberAddress),
      if (maps != null) _rowWidget('Lokasi', _MapsLink(key: const Key('open-maps'), uri: maps)),
      if (showUnit && job.unitId != null) ...[
        _row('Unit AC', job.unitTitle.isEmpty ? '-' : job.unitTitle),
        if (job.unitParts.isNotEmpty) _row('Unit dalam paket', job.unitParts),
        // Ruangan selalu tampil ("-" bila kosong), seperti Detail Unit di web.
        _row('Ruangan', job.unitRoom.isEmpty ? '-' : job.unitRoom),
        _row('Barcode', job.unitBarcode.isEmpty ? 'Belum digenerate' : job.unitBarcode),
      ],
      // Titik lokasi kerja bila berbeda dari alamat pelanggan (sama dengan baris "Lokasi kerja" di web).
      if (showUnit && job.hasWorkLocation) _rowWidget('Lokasi kerja', _WorkLocationValue(job: job)),
      if (job.technicianName.isNotEmpty) _row('Teknisi', job.technicianName),
      if (showUnit && job.startedAt != null) _row('Mulai', _formatDate(job.startedAt!)),
      if (showUnit && job.completedAt != null) _row('Selesai', _formatDate(job.completedAt!)),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              rows[i],
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) => _rowWidget(
        label,
        Text(
          value,
          textAlign: TextAlign.right,
          style: const TextStyle(
            color: AppColors.slate900,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      );

  Widget _rowWidget(String label, Widget value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppColors.slate600, fontSize: 14)),
          const SizedBox(width: 16),
          Flexible(child: Align(alignment: Alignment.centerRight, child: value)),
        ],
      ),
    );
  }
}

class _DiagnosisField extends StatelessWidget {
  const _DiagnosisField({
    required this.controller,
    required this.onSave,
    required this.busy,
  });
  final TextEditingController controller;
  final VoidCallback onSave;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Diagnosa / Catatan Pengerjaan',
                style: TextStyle(
                    fontWeight: FontWeight.w600, color: AppColors.slate900)),
            const SizedBox(height: 10),
            TextField(
              key: const Key('job-notes'),
              controller: controller,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Tuliskan hasil pengecekan atau tindakan…',
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                key: const Key('save-notes'),
                onPressed: busy ? null : onSave,
                child: const Text('Simpan Catatan'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keterangan teknisi: catatan SATU ORDER untuk admin (mis. "Cuci 2 unit AC, dibayar cash 75 ribu"), terpisah dari
/// Diagnosa / Catatan Pengerjaan per unit. Teknisi (job aktif) mengisi di paling bawah sebelum Ajukan Selesai; selain itu
/// (admin/kasir, atau teknisi setelah diajukan) hanya dibaca. Isian yang belum disimpan ikut tersimpan saat Ajukan Selesai.
class _KeteranganCard extends StatelessWidget {
  const _KeteranganCard({
    required this.controller,
    required this.saved,
    required this.editable,
    required this.busy,
    required this.onSave,
  });
  final TextEditingController controller;

  /// Isi yang sudah tersimpan di server (sudah di-trim).
  final String saved;
  final bool editable;
  final bool busy;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(editable ? 'Keterangan' : 'Keterangan Teknisi',
                style: const TextStyle(
                    fontWeight: FontWeight.w600, color: AppColors.slate900)),
            const SizedBox(height: 10),
            if (editable) ...[
              TextField(
                key: const Key('job-keterangan'),
                controller: controller,
                maxLines: 3,
                maxLength: 1000,
                decoration: const InputDecoration(
                  hintText:
                      'Catatan untuk admin, mis. "Cuci 2 unit AC, dibayar cash 75 ribu" atau "Pelanggan minta penawaran ganti kapasitor, bisa dikerjakan besok"',
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Isi sebelum Ajukan Selesai. Yang belum disimpan ikut tersimpan otomatis saat Ajukan Selesai.',
                style: TextStyle(fontSize: 12, color: AppColors.slate500),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                // Tombol aktif hanya bila isian beda dari yang tersimpan (sama dengan "dirty" di web).
                child: ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) => OutlinedButton(
                    key: const Key('save-keterangan'),
                    onPressed:
                        (busy || controller.text.trim() == saved) ? null : onSave,
                    child: const Text('Simpan Keterangan'),
                  ),
                ),
              ),
            ] else
              Text(saved, style: const TextStyle(color: AppColors.slate600)),
          ],
        ),
      ),
    );
  }
}

class _NotesCard extends StatelessWidget {
  const _NotesCard({required this.notes});
  final String notes;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Diagnosa / Catatan',
                style: TextStyle(
                    fontWeight: FontWeight.w600, color: AppColors.slate900)),
            const SizedBox(height: 6),
            Text(notes, style: const TextStyle(color: AppColors.slate600)),
          ],
        ),
      ),
    );
  }
}

class _StatusHint extends StatelessWidget {
  const _StatusHint({required this.status});
  final JobStatus status;

  @override
  Widget build(BuildContext context) {
    final text = switch (status) {
      JobStatus.menungguPenugasan => 'Menunggu penugasan teknisi oleh Admin.',
      JobStatus.assigned => 'Menunggu teknisi memulai pekerjaan.',
      JobStatus.sedangDikerjakan => 'Sedang dikerjakan teknisi.',
      JobStatus.menungguReview => 'Menunggu review admin.',
      JobStatus.selesai => 'Pekerjaan telah selesai.',
      JobStatus.dibatalkan => 'Job dibatalkan.',
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.slate100,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 20, color: AppColors.slate500),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: const TextStyle(color: AppColors.slate600)),
          ),
        ],
      ),
    );
  }
}

/// Petunjuk kuning saat sebuah aksi terkunci oleh prasyarat (mis. foto sebelum).
/// Panel penugasan teknisi (admin/kasir): dropdown teknisi aktif + tombol simpan.
class _AssignPanel extends ConsumerStatefulWidget {
  const _AssignPanel({
    super.key,
    required this.job,
    required this.busy,
    required this.onAssigned,
    this.allInOrder = false,
  });

  /// Servis banyak AC: penugasan berlaku untuk semua unit order yang belum selesai.
  final bool allInOrder;
  final TechnicianJob job;
  final bool busy;
  final VoidCallback onAssigned;

  @override
  ConsumerState<_AssignPanel> createState() => _AssignPanelState();
}

class _AssignPanelState extends ConsumerState<_AssignPanel> {
  late List<String> _selected;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _selected = [...widget.job.technicianIds];
  }

  bool get _unchanged =>
      _selected.length == widget.job.technicianIds.length &&
      _selected.every(widget.job.technicianIds.contains);

  Future<void> _assign() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(assignTechnicianCallerProvider)(
        {
          'jobId': widget.job.id,
          'technicianIds': _selected,
          if (widget.allInOrder) 'allInOrder': true,
        },
      );
      for (final id in [widget.job.id, if (widget.allInOrder) ...widget.job.siblingIds]) {
        ref.invalidate(jobProvider(id));
      }
      ref.invalidate(jobsForCurrentUserProvider);
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Teknisi ditugaskan.')),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(errorMessage(e)),
        backgroundColor: AppColors.danger,
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Tugaskan Teknisi',
                style: TextStyle(
                    fontWeight: FontWeight.w600, color: AppColors.slate900)),
            const SizedBox(height: 10),
            if (widget.allInOrder) ...[
              const Text('Berlaku untuk semua unit yang belum selesai.',
                  style: TextStyle(fontSize: 12, color: AppColors.slate500)),
              const SizedBox(height: 8),
            ],
            TechnicianMultiPicker(
              key: const Key('assign-technician'),
              value: _selected,
              enabled: !_busy,
              excludeJobId: widget.job.id,
              onChanged: (ids) => setState(() => _selected = ids),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              width: double.infinity,
              child: FilledButton(
                onPressed: (_busy || widget.busy || _selected.isEmpty || _unchanged) ? null : _assign,
                child: _busy
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Text('Simpan Penugasan'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sheet pemindai barcode; pop dengan nilai barcode saat cocok [expected].
///
/// [expected] TIDAK pernah ditampilkan utuh: scan barcode adalah bukti bahwa
/// teknisi benar-benar berada di depan unit, jadi menuliskan barcodenya di
/// layar sama saja memberi jawabannya untuk diketik lewat input manual.
/// Yang ditampilkan hanya identitas unit + 4 karakter terakhir barcode,
/// cukup untuk memastikan unit yang benar tanpa bisa direkonstruksi.
class _ScanSheet extends StatefulWidget {
  const _ScanSheet(
      {required this.expected,
      required this.unitLabel,
      this.accepted,
      this.acceptAny = false,
      this.pending});
  final String expected;

  /// Tambah Unit AC: kode apa pun yang terbaca diterima (server yang memeriksa unit & pelanggannya).
  final bool acceptAny;
  final String unitLabel;

  /// Servis banyak AC: daftar unit yang belum discan, ditampilkan di bawah kolom kode manual.
  final List<({String label, String? hint})>? pending;

  /// Servis banyak AC: barcode salah satu unit yang belum discan dianggap cocok ([expected] diabaikan).
  final List<String>? accepted;

  @override
  State<_ScanSheet> createState() => _ScanSheetState();
}

class _ScanSheetState extends State<_ScanSheet> {
  bool _handled = false;

  /// 4 karakter terakhir barcode — pembeda antar unit di alamat yang sama,
  /// tapi terlalu sedikit untuk diketik di input manual.
  bool _matches(String raw) => widget.acceptAny
      ? raw.trim().isNotEmpty
      : widget.accepted != null
          ? widget.accepted!.any((b) => b.trim() == raw.trim())
          : raw.trim() == widget.expected.trim();

  String get _barcodeHint {
    if (widget.accepted != null || widget.acceptAny) return '';
    final value = widget.expected.trim();
    return value.length <= 4 ? '' : '…${value.substring(value.length - 4)}';
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    final raw =
        capture.barcodes.isEmpty ? null : capture.barcodes.first.rawValue;
    if (raw == null) return;
    if (_matches(raw)) {
      _handled = true;
      Navigator.of(context).pop(raw.trim());
    } else {
      setState(() {}); // pertahankan pesan mismatch
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_mismatch)));
    }
  }

  /// Teks gagal sama dengan web: banyak unit = "bukan unit pada pekerjaan ini".
  String get _mismatch => widget.accepted != null
      ? 'Scan gagal. Barcode ini bukan unit pada pekerjaan ini.'
      : 'Scan gagal. Barcode tidak sesuai unit pada job ini.';

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            20, 12, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.slate300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 14),
            const Text('Scan Barcode Unit',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.slate900)),
            const SizedBox(height: 4),
            Text(
              'Pindai barcode pada ${widget.unitLabel}'
              '${_barcodeHint.isEmpty ? '' : ' (berakhiran $_barcodeHint)'}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.slate500),
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: SizedBox(
                height: 260,
                child: MobileScanner(
                  onDetect: _onDetect,
                  errorBuilder: (context, error, child) => Container(
                    color: AppColors.slate900,
                    child: const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Kamera tidak tersedia.\nGunakan input manual.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            _ManualEntry(onSubmit: _onManual),
            if (widget.pending != null && widget.pending!.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Belum discan',
                    style: TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.slate900)),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final p in widget.pending!)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: p.hint == null ? AppColors.teal50 : AppColors.slate50,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Text(
                        p.hint == null ? p.label : '${p.label} · ${p.hint}',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: p.hint == null ? AppColors.teal700 : AppColors.slate600),
                      ),
                    ),
                ]),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _onManual(String value) {
    if (_matches(value)) {
      Navigator.of(context).pop(value.trim());
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_mismatch)));
    }
  }
}

class _ManualEntry extends StatefulWidget {
  const _ManualEntry({required this.onSubmit});
  final ValueChanged<String> onSubmit;

  @override
  State<_ManualEntry> createState() => _ManualEntryState();
}

class _ManualEntryState extends State<_ManualEntry> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: AppTextField(
            key: const Key('job-scan-manual'),
            label: 'Input barcode manual',
            hint: 'Ketik kode di bodi unit',
            controller: _controller,
            prefixIcon: const Icon(Icons.qr_code, size: 18),
            textInputAction: TextInputAction.search,
            onFieldSubmitted: widget.onSubmit,
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          height: 50,
          child: FilledButton(
            onPressed: () => widget.onSubmit(_controller.text),
            child: const Text('Cek'),
          ),
        ),
      ],
    );
  }
}

/// Kartu temuan: tiap temuan punya foto Sebelum dan Sesudah. Teknisi pemilik
/// job bisa menambah temuan + foto selama job aktif; peran lain hanya melihat.
class _FindingsSection extends ConsumerStatefulWidget {
  const _FindingsSection({required this.job, required this.canUpload, this.onStart});

  final TechnicianJob job;
  final bool canUpload;

  /// Mulai Job (scan lalu mulai) untuk sheet "Scan unit & Mulai Job dulu" yang dibuka Kirim Temuan saat unit belum
  /// discan. Null = tanpa pengecekan scan (peran selain teknisi tidak punya tombol kirim).
  final Future<bool> Function(TechnicianJob job)? onStart;

  @override
  ConsumerState<_FindingsSection> createState() => _FindingsSectionState();
}

class _FindingsSectionState extends ConsumerState<_FindingsSection> {
  bool _busy = false;

  Future<void> _guard(Future<void> Function() action, String okMessage) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      ref.invalidate(jobFindingsProvider(widget.job.id));
      ref.invalidate(jobProvider(widget.job.id));
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(okMessage)));
    } catch (e) {
      ref.invalidate(jobFindingsProvider(widget.job.id));
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(errorMessage(e)),
        backgroundColor: AppColors.danger,
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addFinding() async {
    final result = await showModalBottomSheet<({List<String> names, String note})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _AddFindingSheet(),
    );
    if (result == null) return;
    await _guard(() async {
      // Berurutan supaya urutan temuan sesuai urutan ketikan (sama seperti web).
      for (final name in result.names) {
        await addFinding(widget.job.id, categoryName: name, note: result.note);
      }
    }, result.names.length > 1 ? '${result.names.length} temuan ditambahkan.' : 'Temuan ditambahkan.');
  }

  /// Ubah/hapus deskripsi temuan (kosong = hapus), sama dengan "Ubah deskripsi" di web.
  Future<void> _editNote(JobFinding finding) async {
    final c = TextEditingController(text: finding.note ?? '');
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Deskripsi Temuan'),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: 1000,
          maxLines: 4,
          decoration: const InputDecoration(hintText: 'Jelaskan temuan ini (opsional)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(c.text.trim()),
              child: const Text('Simpan')),
        ],
      ),
    );
    c.dispose();
    if (text == null) return;
    await _guard(() => updateFindingNote(widget.job.id, finding.id, text), 'Deskripsi disimpan.');
  }

  /// Kirim Temuan: unit belum discan = jangan kirim, buka sheet scan + Mulai Job. Teknisi menekan Kirim Temuan lagi
  /// setelah job dimulai (tidak terkirim otomatis).
  Future<void> _sendFindings(List<JobFinding> findings) async {
    final job = widget.job;
    final start = widget.onStart;
    if (start != null && job.status == JobStatus.assigned && !job.scanDone) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
        ),
        builder: (sheetContext) => _NeedScanSheet(
          unitName: job.unitTitle,
          onStart: () async {
            final ok = await start(job);
            if (ok && sheetContext.mounted) Navigator.of(sheetContext).pop();
          },
        ),
      );
      return;
    }
    await _guard(
      () => sendFindings(job.id),
      job.findingsSentAt == null ? 'Temuan terkirim ke kasir dan admin.' : 'Temuan dikirim ulang.',
    );
  }

  Future<void> _addPhoto(JobFinding finding, PhotoKind kind) async {
    final source = await _pickSource();
    if (source == null) return;
    final picker = ImagePicker();
    // Galeri boleh banyak foto sekaligus; kamera satu per jepretan.
    final files = source == ImageSource.gallery
        ? await picker.pickMultiImage(maxWidth: 1600, imageQuality: 80)
        : [
            if (await picker.pickImage(
                    source: source, maxWidth: 1600, imageQuality: 80)
                case final XFile f)
              f,
          ];
    if (files.isEmpty || !mounted) return;
    await _guard(() async {
      for (final file in files) {
        final bytes = await file.readAsBytes();
        final ext = file.name.contains('.') ? file.name.split('.').last : 'jpg';
        await ref.read(jobRepositoryProvider).uploadFindingPhoto(
              jobId: widget.job.id,
              findingId: finding.id,
              kind: kind,
              bytes: bytes,
              ext: ext,
              contentType: file.mimeType ?? 'image/jpeg',
            );
      }
    }, files.length > 1 ? '${files.length} foto ${kind.label.toLowerCase()} tersimpan.' : 'Foto ${kind.label.toLowerCase()} tersimpan.');
  }

  Future<ImageSource?> _pickSource() {
    return showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Kamera'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Galeri'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final findingsAsync = ref.watch(jobFindingsProvider(widget.job.id));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Temuan & Foto Sebelum/Sesudah',
                      style: TextStyle(
                          fontWeight: FontWeight.w600, color: AppColors.slate900)),
                ),
                if (widget.canUpload)
                  TextButton.icon(
                    key: const Key('add-finding'),
                    onPressed: _busy ? null : _addFinding,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Tambah Temuan'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            findingsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),
              error: (e, _) => Text('Gagal memuat temuan: ${errorMessage(e)}',
                  style: const TextStyle(color: AppColors.slate500)),
              data: (findings) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (findings.isEmpty)
                      Text(
                        widget.canUpload
                            ? 'Belum ada temuan. Tambahkan minimal satu temuan, lalu unggah foto sebelum & sesudah.'
                            : 'Belum ada temuan dicatat.',
                        style: const TextStyle(color: AppColors.slate500),
                      ),
                    for (final f in findings) ...[
                      _FindingTile(
                        finding: f,
                        canUpload: widget.canUpload,
                        busy: _busy,
                        showAuthors: widget.job.handovers.isNotEmpty,
                        // Foto sesudah baru boleh setelah Mulai Job (server menolak 400 sebelum itu).
                        afterLocked: widget.job.status != JobStatus.sedangDikerjakan,
                        onAdd: (kind) => _addPhoto(f, kind),
                        onEditNote: () => _editNote(f),
                        onDeletePhoto: (p) => _guard(
                            () => deleteFindingPhoto(widget.job.id, f.id, p.id), 'Foto dihapus.'),
                      ),
                      const SizedBox(height: 10),
                    ],
                    // Job komplain tidak ditagih: backend menolak send-findings (400), jadi kartunya disembunyikan.
                    if (widget.canUpload && !widget.job.isComplaint)
                      _SendFindingsBar(
                        job: widget.job,
                        findings: findings,
                        busy: _busy,
                        onSend: () => _sendFindings(findings),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Teks popup pengingat saat teknisi membuka job yang unitnya belum discan (sama dengan `ScanUnitReminderDialog`
/// di web). [unscanned] = unit Ditugaskan yang belum discan, [slots] = di antaranya slot kosong, [withoutPhoto] =
/// unit berlabel yang belum punya foto sebelum. [multi] = halaman banyak AC.
({String title, String body}) scanReminderText({
  required int unscanned,
  required int slots,
  required int withoutPhoto,
  required bool multi,
}) {
  if (withoutPhoto > 0) {
    return (
      title: 'Kirim foto sebelum pengerjaan dulu',
      body: '${multi ? '$withoutPhoto unit AC belum punya foto sebelum. ' : ''}'
          'Silakan kirim foto sebelum pengerjaan terlebih dahulu, lalu scan unit sebelum Mulai Job. '
          'Scroll ke bawah untuk menemukan tombol Mulai Job.'
          '${slots > 0 ? ' Unit yang belum diketahui discan dulu lewat tombol aksi di bagian bawah.' : ''}',
    );
  }
  final what = unscanned > 1 ? '$unscanned unit AC pada pekerjaan ini belum discan.' : 'Unit AC pada pekerjaan ini belum discan.';
  final how = slots > 0
      ? 'Scan barcode AC di lokasi lewat tombol aksi di bagian bawah, dan unitnya otomatis masuk ke pekerjaan ini.'
      : 'Scan barcode unit lewat tombol aksi di bagian bawah untuk memulai pekerjaan.';
  return (
    title: 'Silakan scan unitnya terlebih dahulu',
    body: '$what $how Foto sebelum boleh diunggah lebih dulu, tetapi foto sesudah baru bisa diunggah setelah Mulai Job.',
  );
}

/// Pengganti detail unit/temuan/foto untuk slot yang belum discan.
class _SlotCard extends StatelessWidget {
  const _SlotCard({required this.cancelled});
  final bool cancelled;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('slot-card'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              cancelled
                  ? 'Slot unit ini dibatalkan sebelum discan.'
                  : 'Tipe menunggu discan, silakan scan dulu untuk memasukkan ke pekerjaan.',
              style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.slate900),
            ),
            if (!cancelled) ...[
              const SizedBox(height: 4),
              const Text(
                'Detail unit, temuan, dan foto sebelum/sesudah muncul setelah unitnya discan.',
                style: TextStyle(fontSize: 13, color: AppColors.slate500),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Sheet yang dibuka Kirim Temuan saat unit belum discan: scan barcode lalu Mulai Job dalam satu aksi
/// ([onStart] menutup sheet bila berhasil). Temuan tidak terkirim otomatis.
class _NeedScanSheet extends StatefulWidget {
  const _NeedScanSheet({required this.unitName, required this.onStart});
  final String unitName;
  final Future<void> Function() onStart;

  @override
  State<_NeedScanSheet> createState() => _NeedScanSheetState();
}

class _NeedScanSheetState extends State<_NeedScanSheet> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final subject = widget.unitName.isEmpty ? 'Temuan' : 'Temuan untuk ${widget.unitName}';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Scan unit & Mulai Job dulu',
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.slate900)),
            const SizedBox(height: 6),
            Text(
              '$subject baru bisa dikirim setelah unit discan dan job dimulai. Scan barcode unit lalu '
              'Mulai Job, setelah itu tekan Kirim Temuan lagi.',
              style: const TextStyle(color: AppColors.slate600),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('need-scan-start'),
              onPressed: _busy
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      await widget.onStart();
                      if (mounted) setState(() => _busy = false);
                    },
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Scan & Mulai Job'),
            ),
            const SizedBox(height: 6),
            TextButton(
              key: const Key('need-scan-later'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Nanti saja'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bar "Sudah selesai mencatat temuan?": kirim ke kasir/admin supaya mereka menetapkan
/// tindakan dan harga jasa. Tombol mati sampai ada temuan dan tiap temuan berfoto sebelum.
class _SendFindingsBar extends StatelessWidget {
  const _SendFindingsBar({
    required this.job,
    required this.findings,
    required this.busy,
    required this.onSend,
  });

  final TechnicianJob job;
  final List<JobFinding> findings;
  final bool busy;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final withoutBefore = findings.where((f) => !f.hasBefore).length;
    final sentAt = job.findingsSentAt;
    final enabled = findings.isNotEmpty && withoutBefore == 0 && !busy;
    const hint = TextStyle(fontSize: 12, color: AppColors.slate500);
    return Container(
      key: const Key('send-findings-bar'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.slate50,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Sudah selesai mencatat temuan?',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
          const SizedBox(height: 2),
          const Text(
              'Kirim ke kasir dan admin supaya mereka menentukan tindakan dan harga jasanya.',
              style: hint),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: OutlinedButton.icon(
              key: const Key('send-findings'),
              onPressed: enabled ? onSend : null,
              icon: const Icon(Icons.send_outlined, size: 18),
              label: Text(sentAt != null ? 'Kirim Ulang Temuan' : 'Kirim Temuan'),
            ),
          ),
          if (findings.isEmpty) ...[
            const SizedBox(height: 6),
            const Text('Tambah minimal 1 temuan dulu.', style: hint),
          ] else if (withoutBefore > 0) ...[
            const SizedBox(height: 6),
            Text(
                'Isi foto sebelum dulu: $withoutBefore dari ${findings.length} temuan belum punya foto sebelum.',
                style: hint),
          ],
          if (sentAt != null && !job.priced) ...[
            const SizedBox(height: 6),
            Text(
                'Temuan terkirim ${_formatDate(sentAt)}. Menunggu harga jasa dari kasir/admin.',
                style: const TextStyle(fontSize: 12, color: AppColors.warning)),
          ],
          if (job.priced) ...[
            const SizedBox(height: 6),
            const Text('Harga jasa sudah ditetapkan.',
                style: TextStyle(fontSize: 12, color: AppColors.success)),
          ],
        ],
      ),
    );
  }
}

/// Sheet tambah temuan: ketik kategori (koma atau Enter memecahnya jadi beberapa temuan,
/// tiap satu jadi chip), dengan saran dari kategori yang sudah ada, plus satu catatan bersama.
class _AddFindingSheet extends ConsumerStatefulWidget {
  const _AddFindingSheet();

  @override
  ConsumerState<_AddFindingSheet> createState() => _AddFindingSheetState();
}

class _AddFindingSheetState extends ConsumerState<_AddFindingSheet> {
  final _name = TextEditingController();
  final _note = TextEditingController();
  final List<String> _pending = [];
  List<String> _suggestions = const [];

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  void _addPending(Iterable<String> names) {
    for (final raw in names) {
      final name = raw.trim();
      if (name.isEmpty) continue;
      if (_pending.any((p) => p.toLowerCase() == name.toLowerCase())) continue;
      _pending.add(name);
    }
  }

  void _onChanged(String value) {
    if (value.contains(',')) {
      // Semua bagian sebelum koma terakhir jadi chip (termasuk hasil paste "A, B, C").
      final parts = value.split(',');
      final rest = parts.removeLast();
      setState(() {
        _addPending(parts);
        _name.text = rest.trimLeft();
        _name.selection = TextSelection.collapsed(offset: _name.text.length);
        _suggestions = const [];
      });
      return;
    }
    _suggest(value);
  }

  Future<void> _suggest(String q) async {
    if (q.trim().isEmpty) {
      setState(() => _suggestions = const []);
      return;
    }
    try {
      final r = await ref.read(jobRepositoryProvider).searchCategories(q.trim());
      if (mounted && q == _name.text) setState(() => _suggestions = r);
    } catch (_) {
      // Saran hanya bantuan; ketik bebas tetap bisa disimpan.
    }
  }

  List<String> _all() {
    final names = [..._pending];
    final draft = _name.text.trim();
    if (draft.isNotEmpty && !names.any((p) => p.toLowerCase() == draft.toLowerCase())) {
      names.add(draft);
    }
    return names;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Tambah Temuan',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text('Pisahkan beberapa temuan dengan koma atau Enter.',
                style: TextStyle(fontSize: 12, color: AppColors.slate500)),
            const SizedBox(height: 12),
            if (_pending.isNotEmpty) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in _pending)
                    InputChip(
                      label: Text(p),
                      onDeleted: () => setState(() => _pending.remove(p)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            TextField(
              key: const Key('finding-name'),
              controller: _name,
              onChanged: _onChanged,
              onSubmitted: (_) => setState(() {
                _addPending([_name.text]);
                _name.clear();
                _suggestions = const [];
              }),
              decoration: InputDecoration(
                labelText: 'Masalah / kategori',
                hintText: _pending.isEmpty
                    ? 'mis. Freon kurang, Filter kotor'
                    : 'Temuan berikutnya...',
              ),
            ),
            if (_suggestions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final s in _suggestions)
                    ActionChip(
                      label: Text(s),
                      onPressed: () => setState(() {
                        _addPending([s]);
                        _name.clear();
                        _suggestions = const [];
                      }),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              key: const Key('finding-note'),
              controller: _note,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Catatan (opsional)'),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                key: const Key('finding-save'),
                onPressed: () {
                  final names = _all();
                  if (names.isEmpty) return;
                  Navigator.of(context).pop((names: names, note: _note.text.trim()));
                },
                child: const Text('Simpan Temuan'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Satu temuan: judul + badge asal, catatan, lalu dua baris foto (sebelum/sesudah).
class _FindingTile extends StatelessWidget {
  const _FindingTile({
    required this.finding,
    required this.canUpload,
    required this.busy,
    required this.onAdd,
    required this.onEditNote,
    required this.onDeletePhoto,
    this.showAuthors = false,
    this.afterLocked = false,
  });

  final JobFinding finding;
  final bool canUpload;
  final bool busy;

  /// Foto sesudah dikunci sampai Mulai Job: tombol tambah diganti petunjuk (foto yang ada tetap tampil).
  final bool afterLocked;
  final ValueChanged<PhotoKind> onAdd;
  final VoidCallback onEditNote;
  final ValueChanged<JobFindingPhoto> onDeletePhoto;

  /// Job pernah dialihkan: tampilkan siapa yang mencatat temuan dan mengunggah foto.
  final bool showAuthors;

  List<String> get _uploaders => {
        for (final p in finding.photos)
          if ((p.uploadedByName ?? '').isNotEmpty) p.uploadedByName!,
      }.toList();

  @override
  Widget build(BuildContext context) {
    final fromComplaint = finding.origin == 'komplain_awal';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.slate300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(finding.title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, color: AppColors.slate900)),
              ),
              const SizedBox(width: 8),
              StatusBadge(
                label: fromComplaint ? 'Keluhan Awal' : 'Ditambah Teknisi',
                color: fromComplaint ? AppColors.blue600 : AppColors.slate500,
              ),
            ],
          ),
          if ((finding.note ?? '').isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(finding.note!,
                style: const TextStyle(color: AppColors.slate600, fontSize: 13)),
          ],
          if (showAuthors) ...[
            const SizedBox(height: 2),
            Text(
              [
                if ((finding.createdByName ?? '').isNotEmpty) 'Dicatat oleh ${finding.createdByName}',
                if (_uploaders.isNotEmpty) 'Foto oleh ${_uploaders.join(', ')}',
              ].join(' · '),
              style: const TextStyle(color: AppColors.slate500, fontSize: 11.5),
            ),
          ],
          if (canUpload)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: busy ? null : onEditNote,
                style: TextButton.styleFrom(
                    padding: EdgeInsets.zero, minimumSize: const Size(0, 32)),
                child: Text((finding.note ?? '').isEmpty ? '+ Tambah deskripsi' : 'Ubah deskripsi'),
              ),
            ),
          const SizedBox(height: 10),
          for (final kind in PhotoKind.values) ...[
            _PhotoGroup(
              kind: kind,
              photos: finding.photos.where((p) => p.kind == kind).toList(),
              canUpload: canUpload,
              uploadLockedHint: canUpload && kind == PhotoKind.sesudah && afterLocked
                  ? 'Bisa diunggah setelah Mulai Job (scan unit dulu).'
                  : null,
              busy: busy,
              onAdd: () => onAdd(kind),
              onDelete: onDeletePhoto,
            ),
            if (kind != PhotoKind.values.last) const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

/// Satu baris kelompok foto (sebelum/sesudah): label + thumbnail horizontal.
class _PhotoGroup extends StatelessWidget {
  const _PhotoGroup({
    required this.kind,
    required this.photos,
    required this.canUpload,
    required this.busy,
    required this.onAdd,
    required this.onDelete,
    this.uploadLockedHint,
  });

  final PhotoKind kind;
  final List<JobFindingPhoto> photos;
  final bool canUpload;

  /// Non-null = unggah dikunci (tombol tambah diganti petunjuk ini); hapus foto tidak terpengaruh.
  final String? uploadLockedHint;
  final bool busy;
  final VoidCallback onAdd;
  final ValueChanged<JobFindingPhoto> onDelete;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${kind.label} (${photos.length})',
            style: const TextStyle(
                color: AppColors.slate500,
                fontSize: 13,
                fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        if (uploadLockedHint != null && photos.isEmpty)
          Text(uploadLockedHint!,
              key: ValueKey('after-locked-${kind.name}'),
              style: const TextStyle(color: AppColors.slate500, fontSize: 13))
        else
          SizedBox(
            height: 88,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final p in photos)
                  _Thumb(photo: p, onDelete: canUpload && !busy ? () => onDelete(p) : null),
                if (canUpload && uploadLockedHint == null) _AddTile(busy: busy, onTap: onAdd),
                if (photos.isEmpty && !canUpload)
                  const _EmptyThumb(),
              ],
            ),
          ),
      ],
    );
  }
}

class _Thumb extends ConsumerWidget {
  const _Thumb({required this.photo, this.onDelete});
  final JobFindingPhoto photo;

  /// Non-null = pemanggil boleh menghapus (teknisi pemilik job, job aktif); tombolnya ada di penampil foto.
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final urlAsync = ref.watch(signedPhotoUrlProvider(photo.path));
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: urlAsync.when(
        loading: () => const _ThumbBox(child: Center(
          child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2)),
        )),
        error: (_, __) => const _ThumbBox(
          child: Icon(Icons.broken_image_outlined, color: AppColors.slate400),
        ),
        data: (url) => GestureDetector(
          onTap: () => _openViewer(context, url),
          child: _ThumbBox(
            child: Image.network(url, fit: BoxFit.cover),
          ),
        ),
      ),
    );
  }

  void _openViewer(BuildContext context, String url) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(photo.kind.label),
          actions: [
            if (onDelete != null)
              Builder(
                builder: (ctx) => IconButton(
                  tooltip: 'Hapus foto',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: ctx,
                      builder: (d) => AlertDialog(
                        title: const Text('Hapus foto ini?'),
                        content: const Text('Foto dihapus permanen dan tidak bisa dikembalikan.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Batal')),
                          FilledButton(
                              onPressed: () => Navigator.of(d).pop(true), child: const Text('Hapus')),
                        ],
                      ),
                    );
                    if (ok != true || !ctx.mounted) return;
                    Navigator.of(ctx).pop();
                    onDelete!();
                  },
                ),
              ),
          ],
        ),
        body: Center(
          child: InteractiveViewer(
            child: Image.network(url, fit: BoxFit.contain),
          ),
        ),
      ),
    ));
  }
}

class _ThumbBox extends StatelessWidget {
  const _ThumbBox({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        width: 88,
        height: 88,
        color: AppColors.slate100,
        child: child,
      ),
    );
  }
}

class _EmptyThumb extends StatelessWidget {
  const _EmptyThumb();

  @override
  Widget build(BuildContext context) {
    return const _ThumbBox(
      child: Center(
        child: Text('Belum ada',
            style: TextStyle(color: AppColors.slate400, fontSize: 12)),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.busy, required this.onTap});
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: Container(
        width: 88,
        height: 88,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: AppColors.slate300),
          color: AppColors.teal50,
        ),
        child: Center(
          child: busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_a_photo_outlined,
                        color: AppColors.teal700),
                    SizedBox(height: 4),
                    Text('Tambah',
                        style: TextStyle(
                            color: AppColors.teal700, fontSize: 12)),
                  ],
                ),
        ),
      ),
    );
  }
}

String _formatDate(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}-${two(d.month)}-${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// Servis banyak AC: kepala halaman order, bentuknya sama dengan kartu header satu unit.
class _OrderHeaderCard extends StatelessWidget {
  const _OrderHeaderCard({required this.job, required this.status, required this.unitCount});
  final TechnicianJob job;
  final JobStatus status;
  final int unitCount;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.teal50,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: const Icon(Icons.handyman_outlined, color: AppColors.teal700, size: 26),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(job.memberName.isEmpty ? 'Job servis' : job.memberName,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.slate900)),
                  const SizedBox(height: 4),
                  Text('${job.typeLabel} · $unitCount unit AC',
                      style: const TextStyle(color: AppColors.slate500)),
                ],
              ),
            ),
            StatusBadge(label: status.label, color: jobStatusColor(status)),
          ],
        ),
      ),
    );
  }
}

/// Satu unit di halaman servis banyak AC: header ringkas (unit, sudah/belum discan, status) + isi lipat.
class _UnitSection extends StatelessWidget {
  const _UnitSection({
    super.key,
    required this.job,
    required this.index,
    required this.stateText,
    required this.stateWarn,
    required this.defaultOpen,
    required this.canEdit,
    required this.busy,
    required this.onSaveNotes,
    this.onPrintLabel,
    this.onStart,
  });

  final TechnicianJob job;

  /// Mulai Job unit ini untuk sheet "scan dulu" milik Kirim Temuan (null = tanpa pengecekan scan).
  final Future<bool> Function(TechnicianJob job)? onStart;

  /// Non-null = tampilkan tombol Cetak Label QR (unit "QR dulu" milik teknisi yang login).
  final VoidCallback? onPrintLabel;
  final int index;
  final String stateText;
  final bool stateWarn;
  final bool defaultOpen;
  final bool canEdit;
  final bool busy;
  final Future<void> Function(String text) onSaveNotes;

  @override
  Widget build(BuildContext context) {
    final title =
        '${index + 1}. ${job.unitTitle.isEmpty ? (job.isSlot ? 'Unit menunggu discan' : 'Unit AC (tipe belum diisi)') : job.unitTitle}'
        '${job.unitRoom.isEmpty ? '' : ' · ${job.unitRoom}'}';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: ValueKey('unit-tile-${job.id}'),
          initiallyExpanded: defaultOpen,
          title: Text(title,
              style: const TextStyle(
                  fontWeight: FontWeight.w600, fontSize: 14, color: AppColors.slate900)),
          subtitle: Text(stateText,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: stateWarn ? AppColors.warning : AppColors.slate600)),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (job.unitParts.isNotEmpty)
              Text(job.unitParts,
                  style: const TextStyle(fontSize: 12.5, color: AppColors.slate500)),
            if (job.hasWorkLocation) ...[
              const SizedBox(height: 8),
              const Text('Lokasi kerja',
                  style: TextStyle(fontSize: 12.5, color: AppColors.slate500)),
              _WorkLocationValue(job: job, alignEnd: false),
            ],
            if (job.startedAt != null && job.status == JobStatus.assigned) ...[
              const SizedBox(height: 8),
              NoticePanel(
                tone: NoticeTone.warning,
                icon: Icons.qr_code_scanner,
                text:
                    'Menunggu scan ulang. Mulai pertama ${_formatDate(job.startedAt!)} (teknisi sebelumnya).',
              ),
            ],
            if (job.unitId != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => context.go('/units/${job.unitId}/history'),
                  icon: const Icon(Icons.history, size: 18),
                  label: const Text('Riwayat Service Unit'),
                ),
              ),
            if (onPrintLabel != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: ValueKey('print-label-${job.id}'),
                  onPressed: onPrintLabel,
                  icon: const Icon(Icons.print_outlined, size: 18),
                  label: const Text('Cetak Label QR'),
                ),
              ),
            if (job.isSlot)
              _SlotCard(cancelled: job.status == JobStatus.dibatalkan)
            else ...[
              if (canEdit)
                _UnitNotesField(
                  key: ValueKey('notes-${job.id}'),
                  initial: job.notes ?? '',
                  busy: busy,
                  onSave: onSaveNotes,
                )
              else if ((job.notes ?? '').isNotEmpty)
                _NotesCard(notes: job.notes!),
              const SizedBox(height: 10),
              _FindingsSection(job: job, canUpload: canEdit, onStart: onStart),
            ],
          ],
        ),
      ),
    );
  }
}

/// Catatan pengerjaan satu unit (banyak AC): controller sendiri supaya isian tiap unit tidak tertukar.
class _UnitNotesField extends StatefulWidget {
  const _UnitNotesField(
      {super.key, required this.initial, required this.busy, required this.onSave});
  final String initial;
  final bool busy;
  final Future<void> Function(String text) onSave;

  @override
  State<_UnitNotesField> createState() => _UnitNotesFieldState();
}

class _UnitNotesFieldState extends State<_UnitNotesField> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _DiagnosisField(
        controller: _c,
        busy: widget.busy,
        onSave: () => widget.onSave(_c.text.trim()),
      );
}

/// Order tanpa Deskripsi Pekerjaan memakai keluhan sebagai note-nya, padahal keluhan itu sudah jadi temuan awal
/// (origin komplain_awal) — Note Pekerjaan disembunyikan bila isinya sama dengan temuan awal.
bool noteRepeatsComplaint(String note, List<JobFinding> findings) {
  final n = note.trim().toLowerCase();
  return findings
      .any((f) => f.origin == 'komplain_awal' && f.title.trim().toLowerCase() == n);
}

/// Note Pekerjaan (deskripsi pekerjaan dari kasir/admin), tepat di bawah kartu detail.
class _WorkNoteCard extends StatelessWidget {
  const _WorkNoteCard({required this.note});
  final String note;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.teal50,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.teal700.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('NOTE PEKERJAAN',
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.slate500)),
          const SizedBox(height: 4),
          Text(note, style: const TextStyle(color: AppColors.slate900)),
        ],
      ),
    );
  }
}

/// Gabungkan riwayat alih tugas beberapa job (alih tugas serentak = satu entri, bukan satu per unit).
/// Entri yang sama = teknisi asal/tujuan, alasan, dan detik yang sama.
List<JobHandover> mergeHandovers(List<List<JobHandover>> lists) {
  final seen = <String, JobHandover>{};
  for (final h in lists.expand((l) => l)) {
    final at = h.createdAt?.toUtc().toIso8601String();
    final key =
        '${h.fromName}|${h.toName}|${h.reason ?? ''}|${at == null ? '' : at.substring(0, 19)}';
    seen.putIfAbsent(key, () => h);
  }
  return seen.values.toList()
    ..sort((a, b) => (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0)));
}

/// Riwayat alih tugas job (pemanggil tidak menampilkannya bila kosong).
class _HandoverHistoryCard extends StatelessWidget {
  const _HandoverHistoryCard({required this.items});
  final List<JobHandover> items;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Riwayat Alih Tugas',
                style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.slate900)),
            const SizedBox(height: 8),
            for (final h in items)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: AppColors.slate300),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${h.fromName} → ${h.toName}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, color: AppColors.slate900)),
                    const SizedBox(height: 2),
                    Text(
                      '${h.createdAt == null ? '' : '${_formatDate(h.createdAt!)} · '}'
                      'oleh ${h.handedByName} · ${h.statusText}',
                      style: const TextStyle(fontSize: 12, color: AppColors.slate500),
                    ),
                    if ((h.reason ?? '').isNotEmpty)
                      Text('Alasan: ${h.reason}', style: const TextStyle(fontSize: 12)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
