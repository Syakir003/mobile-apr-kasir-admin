import 'dart:math' as math;

import '../../../data/models/sparepart.dart';

// Aturan daftar Sparepart (pola sama dengan product_filters.dart, keputusan Dennis 2026-12-10: halaman Sparepart
// disamakan dengan Produk AC). Fungsi murni supaya mudah dites; layar hanya menampilkan hasilnya.

/// Barang per halaman (sama dengan daftar Produk AC).
const kSparepartPageSize = 25;

/// Pilihan status di atas daftar.
enum SparepartStatusFilter {
  aktif('Aktif'),
  nonaktif('Nonaktif'),
  semua('Semua');

  const SparepartStatusFilter(this.label);

  final String label;

  /// "Aktif" ikut menampilkan yang menunggu harga supaya barang baru dari gudang tidak terlihat hilang.
  bool accepts(Sparepart s) => switch (this) {
        aktif => s.active || s.pendingPrice,
        nonaktif => !s.active,
        semua => true,
      };
}

/// Keadaan stok dibanding stok minimum: menentukan warna lencana stok.
enum SparepartStockLevel { aman, menipis, habis }

SparepartStockLevel stockLevelOf(Sparepart s) {
  if (s.stock <= 0) return SparepartStockLevel.habis;
  if (s.minStock > 0 && s.stock <= s.minStock) return SparepartStockLevel.menipis;
  return SparepartStockLevel.aman;
}

/// Sparepart yang dijual per kemasan besar (tabung/roll/dus) dan bisa eceran.
bool hasPack(Sparepart s) =>
    const ['konversi', 'gabungan'].contains(s.trackingMode) && s.packUnit.trim().isNotEmpty && (s.packSize ?? 0) > 0;

String _n(num v) {
  final r = (v * 100).round() / 100;
  final text = r == r.roundToDouble() ? r.toInt().toString() : r.toString();
  return text.replaceAll('.', ',');
}

/// Teks stok ringkas: "1 tabung + 8 kg", "2 tabung", "18 kg"; habis = "Habis"; menipis diberi awalan.
String sparepartStockText(Sparepart s) {
  final level = stockLevelOf(s);
  if (level == SparepartStockLevel.habis) return 'Habis';
  var text = '${_n(s.stock)} ${s.unit}'.trim();
  if (hasPack(s)) {
    final size = s.packSize!;
    final packs = (s.stock / size + 1e-6).floor();
    if (packs > 0) {
      final rest = ((s.stock - packs * size) * 100).round() / 100;
      text = rest == 0 ? '$packs ${s.packUnit}' : '$packs ${s.packUnit} + ${_n(rest)} ${s.unit}';
    }
  }
  return level == SparepartStockLevel.menipis ? 'Menipis: $text' : text;
}

/// Tanda kecil cara jual: "Tabung 10 kg" (kemasan + eceran) atau "Per roll" (per gulungan); null = biasa.
String? packTag(Sparepart s) {
  if (hasPack(s)) {
    final u = s.packUnit.trim();
    return '${u[0].toUpperCase()}${u.substring(1)} ${_n(s.packSize!)} ${s.unit}';
  }
  if (s.trackingMode == 'gulungan') {
    final u = s.packUnit.trim().isEmpty ? 'gulungan' : s.packUnit.trim();
    return 'Per $u';
  }
  return null;
}

/// Kategori unik (dipangkas, tanpa yang kosong), urut abjad tanpa membedakan huruf besar kecil.
List<String> sparepartCategories(List<Sparepart> items) {
  final seen = <String>{};
  for (final s in items) {
    final c = s.category.trim();
    if (c.isNotEmpty) seen.add(c);
  }
  return seen.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

class SparepartPage {
  const SparepartPage({
    required this.items,
    required this.total,
    required this.page,
    required this.totalPages,
    required this.noItems,
  });

  final List<Sparepart> items;
  final int total;

  /// Halaman efektif, sudah dijepit ke batas.
  final int page;
  final int totalPages;

  /// Tidak ada barang sama sekali pada status itu (beda dari "tidak cocok dengan pencarian").
  final bool noItems;
}

/// Menyusun satu halaman: saring status, kategori, lalu pencarian (semua kata harus ada di nama, SKU, atau
/// kategori), urut nama.
SparepartPage buildSparepartPage({
  required List<Sparepart> all,
  required SparepartStatusFilter status,
  required String query,
  String? category,
  required int page,
}) {
  final byStatus = [for (final s in all) if (status.accepts(s)) s];
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final matched = [
    for (final s in byStatus)
      if ((category == null || s.category.trim() == category) &&
          words.every((w) => '${s.name} ${s.sku} ${s.category}'.toLowerCase().contains(w)))
        s,
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  final totalPages = math.max(1, (matched.length / kSparepartPageSize).ceil());
  final current = page.clamp(1, totalPages);
  final start = (current - 1) * kSparepartPageSize;
  return SparepartPage(
    items: matched.sublist(start, math.min(start + kSparepartPageSize, matched.length)),
    total: matched.length,
    page: current,
    totalPages: totalPages,
    noItems: byStatus.isEmpty,
  );
}
