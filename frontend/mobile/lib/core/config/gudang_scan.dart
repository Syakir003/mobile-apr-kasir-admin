import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../router/app_router.dart';

/// Saklar "Scan gudang saat penjualan" (Pengaturan Sistem di web, admin).
/// Padanan `GUDANG_SCAN_KEY` backend (`src/app-config/gudang-scan.ts`) dan
/// `lib/gudang-scan.ts` web. Nilai 'false' = checkout langsung mengeluarkan
/// unit AC, menu Keluar Gudang disembunyikan.
const gudangScanKey = 'gudang_scan_enabled';

const keluarGudangRoute = '/keluar-gudang';

/// Belum pernah diisi = aktif (alur lama).
bool gudangScanOn(Map<String, dynamic>? config) => '${config?[gudangScanKey]}' != 'false';

/// Dimuat ulang saat ganti akun dan tiap 5 menit, supaya perubahan admin di
/// web ikut terbawa ke HP yang app-nya dibiarkan terbuka.
final gudangScanEnabledProvider = FutureProvider<bool>((ref) async {
  final uid = ref.watch(currentUserProvider.select((u) => u.valueOrNull?.uid));
  if (uid == null) return true;
  final config = await const ApiClient().get('/app-config');
  final timer = Timer(const Duration(minutes: 5), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return gudangScanOn(config is Map ? Map<String, dynamic>.from(config) : null);
});

/// Nilai siap pakai untuk UI: selama memuat atau gagal dimuat dianggap aktif,
/// supaya menu Keluar Gudang tidak hilang diam-diam.
bool watchGudangScanOn(WidgetRef ref) => ref.watch(gudangScanEnabledProvider).valueOrNull ?? true;
