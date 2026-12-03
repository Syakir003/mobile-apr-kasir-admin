import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Tarik ke bawah untuk memuat ulang (lingkaran berputar). [onRefresh] sebaiknya MENUNGGU datanya (mis.
/// `ref.refresh(x.future)`), supaya lingkaran baru hilang setelah data baru tampil. Galat ditelan di sini: layarnya
/// sendiri yang menampilkan galat dari provider, jadi tarikan yang gagal tidak memunculkan galat dua kali.
///
/// [child] harus bisa digulir (ListView dan sejenisnya). ListView vertikal tanpa controller sendiri sudah memakai
/// AlwaysScrollableScrollPhysics, jadi daftar yang pendek tetap bisa ditarik; yang memakai controller atau fisika
/// sendiri perlu `physics: AlwaysScrollableScrollPhysics()`. Isi yang tidak bisa digulir (kosong, galat) bungkus
/// dengan [AppRefreshFill].
class AppRefresh extends StatelessWidget {
  const AppRefresh({super.key, required this.onRefresh, required this.child});

  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: AppColors.tealDeep,
      backgroundColor: Colors.white,
      onRefresh: () async {
        try {
          await onRefresh();
        } catch (_) {
          // Ditampilkan oleh layar lewat status galat provider.
        }
      },
      child: child,
    );
  }
}

/// Membuat isi yang tidak bisa digulir (pesan kosong, galat, kerangka muat) tetap bisa ditarik [AppRefresh]: isi
/// dibuat setinggi layar di dalam gulir yang selalu aktif.
class AppRefreshFill extends StatelessWidget {
  const AppRefreshFill({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: child,
        ),
      ),
    );
  }
}
