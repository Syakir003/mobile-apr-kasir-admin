import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/tanggal.dart';
import '../../data/models/job_distance.dart';
import '../../data/models/technician_job.dart';
import 'job_list_logic.dart';
import 'job_list_pdf.dart' show unitTypeText;

const _tabular = [FontFeature.tabularFigures()];
const _lateRed = Color(0xFFC42222);
const _complaintFg = Color(0xFF6D28D9);
const _complaintBg = Color(0xFFEFE9FC);

/// Warna badge status di daftar Job Saya: teks dan latar lembut dari warna yang sama. Menunggu Review sengaja teal
/// (bukan biru) supaya tidak tertukar dengan Ditugaskan.
(Color fg, Color bg) jobBadgeColors(JobStatus s) => switch (s) {
      JobStatus.menungguPenugasan => (const Color(0xFF5B6865), const Color(0xFFECEFEE)),
      JobStatus.assigned => (const Color(0xFF1D4ED8), const Color(0xFFE8EEFD)),
      JobStatus.sedangDikerjakan => (const Color(0xFFB45309), const Color(0xFFFCEFD9)),
      JobStatus.menungguReview => (const Color(0xFF0B6B62), const Color(0xFFDFF2EF)),
      JobStatus.selesai => (const Color(0xFF15803D), const Color(0xFFE7F6EC)),
      JobStatus.dibatalkan => (const Color(0xFF5B6865), const Color(0xFFECEFEE)),
    };

/// Hari keterlambatan jadwal (0 = hari ini atau belum lewat). Hanya dihitung sampai tanggal, bukan jam.
int lateDays(DateTime scheduled, DateTime now) {
  final s = scheduled.toLocal();
  final d = DateTime(now.year, now.month, now.day).difference(DateTime(s.year, s.month, s.day)).inDays;
  return d > 0 ? d : 0;
}

/// Kartu job di daftar Job Saya (teknisi). Isinya sama dengan kartu antrian, tetapi bertingkat: nama, isi kartu, lalu
/// baris bawah (jenis, jadwal, waktu masuk). Hanya status dan komplain yang berbadge. Satu kartu = satu order.
class JobTechCard extends StatelessWidget {
  const JobTechCard({super.key, required this.group, this.distance, this.distanceLoading = false, this.now});

  final List<TechnicianJob> group;

  /// Jarak ke toko (hanya saat urutan "Terdekat" aktif); null = tak ditampilkan.
  final RowDistance? distance;
  final bool distanceLoading;

  /// Untuk pengujian; default waktu sekarang.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final job = group.first;
    final many = group.length > 1;
    final status = rowStatus(group);
    final customer = job.memberName.isEmpty ? 'Order servis' : job.memberName;
    final unitLine = many ? '${group.length} unit AC' : (job.unitTitle.isEmpty ? 'Order ${job.typeLabel}' : job.unitTitle);
    final unitsText = many ? group.map(unitTypeText).join(' • ') : job.unitParts;
    final locations = rowLocations(group);
    final location = locations.isEmpty ? '' : '${locations.first}${locations.length > 1 ? ' (+${locations.length - 1} lokasi lain)' : ''}';
    final note = group.map((j) => (j.notes ?? '').trim()).where((n) => n.isNotEmpty).firstOrNull;
    final scheduled = group.map((j) => j.scheduledDate).whereType<DateTime>().firstOrNull;
    final complaint = group.any((j) => j.isComplaint);
    // Terlambat hanya berarti bila pekerjaan belum diajukan selesai.
    final late = scheduled != null && status != JobStatus.menungguReview ? lateDays(scheduled, now ?? DateTime.now()) : 0;
    final (fg, bg) = jobBadgeColors(status);

    return Card(
      child: InkWell(
        onTap: () => context.push('/jobs/${job.id}'),
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      customer,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: AppFonts.display,
                        fontSize: 17,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: AppColors.slate900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _Badge(status.label, fg: fg, bg: bg),
                      if (complaint) ...[
                        const SizedBox(height: 5),
                        const _Badge('Komplain', fg: _complaintFg, bg: _complaintBg, key: Key('complaint-badge')),
                      ],
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(unitLine, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: AppColors.slate700)),
              if (unitsText.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(unitsText, style: const TextStyle(fontSize: 13, color: AppColors.slate600)),
              ],
              if (location.isNotEmpty) ...[
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(Icons.place_outlined, size: 15, color: AppColors.slate500),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(location, style: const TextStyle(fontSize: 14, height: 1.4, color: AppColors.slate700))),
                  ],
                ),
              ],
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(left: 23, top: 5),
                  child: Text('Catatan: $note',
                      style: const TextStyle(fontSize: 13, height: 1.4, fontStyle: FontStyle.italic, color: AppColors.slate600)),
                ),
              if (distance != null)
                Padding(padding: const EdgeInsets.only(left: 23, top: 6), child: _DistanceLine(d: distance!, loading: distanceLoading)),
              const SizedBox(height: 12),
              Container(height: 1, color: const Color(0xFFEBF0EF)),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                runSpacing: 2,
                children: [
                  Text.rich(
                    TextSpan(
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.slate900, fontFeatures: _tabular),
                      children: [
                        TextSpan(text: job.typeLabel),
                        if (scheduled != null) ...[
                          const TextSpan(text: ' · Jadwal '),
                          TextSpan(
                            text: formatTanggalSingkat(scheduled),
                            style: TextStyle(fontWeight: FontWeight.w600, color: late > 0 ? _lateRed : null),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (late > 0)
                    Text('terlambat $late hari',
                        key: const Key('late-days'),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _lateRed)),
                ],
              ),
              if (job.createdAt != null) ...[
                const SizedBox(height: 2),
                Text('Masuk ${formatTanggalSingkat(job.createdAt!)} ${_jam(job.createdAt!)}',
                    style: const TextStyle(fontSize: 12, color: AppColors.slate600, fontFeatures: _tabular)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _jam(DateTime d) => '${d.hour.toString().padLeft(2, '0')}.${d.minute.toString().padLeft(2, '0')}';

/// Badge tipis: latar lembut, sudut kecil (bukan pil), tanpa titik.
class _Badge extends StatelessWidget {
  const _Badge(this.text, {super.key, required this.fg, required this.bg});

  final String text;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(7)),
        child: Text(text,
            maxLines: 1,
            style: TextStyle(fontSize: 12.5, height: 1, fontWeight: FontWeight.w600, color: fg)),
      );
}

/// Jarak ke toko sebagai teks biasa di bawah alamat (teknisi tidak punya tautan "Perbaiki alamat").
class _DistanceLine extends StatelessWidget {
  const _DistanceLine({required this.d, required this.loading});

  final RowDistance d;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final String text;
    Color color = AppColors.slate600;
    if (d.state == DistanceState.ok) {
      final extra = d.precision != null && d.precision != DistancePrecision.titik ? ' · ${d.precision!.label}' : '';
      text = '± ${kmText(d.km!)} dari toko$extra';
      color = d.precision == DistancePrecision.wilayah ? AppColors.warning : AppColors.tealDeep;
    } else if (d.state == DistanceState.pending || loading) {
      text = 'Menghitung jarak...';
    } else {
      text = 'Jarak tidak diketahui: ${d.reason!.label.toLowerCase()}';
    }
    return Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color));
  }
}
