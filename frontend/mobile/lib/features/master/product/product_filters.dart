import 'dart:math' as math;

import '../../../data/models/product.dart';

// Aturan daftar Produk AC, disalin dari web (Nest/epos-frontend-web/.../master/produk/page.tsx dan
// lib/pending-price.ts). Fungsi murni supaya mudah dites; layar hanya menampilkan hasilnya.

/// Produk per halaman (sama dengan PAGE_SIZE di web).
const kProductPageSize = 25;

/// Pilihan status di atas daftar.
enum ProductStatusFilter {
  aktif('Aktif'),
  nonaktif('Nonaktif'),
  semua('Semua');

  const ProductStatusFilter(this.label);

  final String label;

  /// "Aktif" ikut menampilkan produk yang menunggu harga supaya produk baru tidak terlihat hilang
  /// sesudah disimpan (listWithPending di web). "Nonaktif" = semua yang tidak aktif.
  bool accepts(Product p) => switch (this) {
        aktif => p.active || p.pendingPrice,
        nonaktif => !p.active,
        semua => true,
      };
}

/// Satu baris daftar: produk tingkat atas beserta Outdoor pasangannya.
class ProductRow {
  const ProductRow(this.product, this.outdoor);

  final Product product;

  /// Outdoor pasangan bila ikut dalam daftar yang sudah disaring status; null bila tidak ada atau tersaring.
  final Product? outdoor;

  /// Produk ini berpasangan, tetapi Outdoor-nya tidak ikut karena tersaring filter status.
  bool get outdoorFiltered => product.pairedProductId != null && outdoor == null;
}

/// Satu halaman hasil.
class ProductPage {
  const ProductPage({
    required this.rows,
    required this.total,
    required this.page,
    required this.totalPages,
    required this.noProducts,
  });

  final List<ProductRow> rows;

  /// Jumlah produk tingkat atas yang lolos saringan (Outdoor berpasangan tidak dihitung sendiri).
  final int total;

  /// Halaman efektif, sudah dijepit ke batas.
  final int page;
  final int totalPages;

  /// Tidak ada produk sama sekali pada status itu (beda dari "tidak cocok dengan pencarian").
  final bool noProducts;
}

/// Merek unik (dipangkas, tanpa yang kosong), urut abjad tanpa membedakan huruf besar kecil.
List<String> productBrands(List<Product> products) {
  final seen = <String>{};
  for (final p in products) {
    final b = p.brand.trim();
    if (b.isNotEmpty) seen.add(b);
  }
  final list = seen.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return list;
}

/// Menyusun satu halaman daftar dari seluruh produk.
///
/// - [status] disaring dulu; pasangan Outdoor dicari HANYA di daftar yang sudah disaring itu.
/// - [query]: semua kata harus ada di salah satu dari nama, SKU, merek, model, tipe, kategori.
/// - [brand] null = semua merek; selain itu harus sama persis dengan merek (dipangkas).
/// - Baris tampil bila Indoor ATAU Outdoor-nya cocok. Outdoor yang sudah berpasangan tidak punya baris sendiri.
ProductPage buildProductPage({
  required List<Product> all,
  required ProductStatusFilter status,
  String query = '',
  String? brand,
  int page = 1,
}) {
  final products = [for (final p in all) if (status.accepts(p)) p];
  if (products.isEmpty) {
    return const ProductPage(rows: [], total: 0, page: 1, totalPages: 1, noProducts: true);
  }

  final byId = {for (final p in products) p.id: p};
  final claimed = {for (final p in products) if (p.pairedProductId != null) p.pairedProductId!};
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  bool matches(Product? p) {
    if (p == null) return false;
    if (brand != null && p.brand.trim() != brand) return false;
    final hay = [p.name, p.sku, p.brand, p.model, p.type, p.category].map((e) => e ?? '').join(' ').toLowerCase();
    return words.every(hay.contains);
  }

  final top = [
    for (final p in products)
      if (!claimed.contains(p.id) && (matches(p) || matches(byId[p.pairedProductId]))) p,
  ];

  final totalPages = math.max(1, (top.length / kProductPageSize).ceil());
  final current = page.clamp(1, totalPages);
  final slice = top.skip((current - 1) * kProductPageSize).take(kProductPageSize);
  return ProductPage(
    rows: [for (final p in slice) ProductRow(p, byId[p.pairedProductId])],
    total: top.length,
    page: current,
    totalPages: totalPages,
    noProducts: false,
  );
}

/// Peringatan di dialog Nonaktifkan (sama dengan buildDeactivateWarning di web): sisa stok, dan pasangan
/// Indoor/Outdoor yang TETAP aktif. [shown] = daftar yang sedang tampil (sudah disaring status), seperti di web.
String? buildDeactivateWarning(Product product, List<Product> shown) {
  final parts = <String>[];
  if (product.stock > 0) {
    parts.add('Produk ini masih punya stok ${product.stock} unit.');
  }
  if (product.pairedProductName != null) {
    parts.add('Produk ini berpasangan sama Outdoor "${product.pairedProductName}" - '
        'pasangannya TETAP aktif, gak ikut kenonaktifin.');
  } else {
    Product? claimedBy;
    for (final p in shown) {
      if (p.pairedProductId == product.id) {
        claimedBy = p;
        break;
      }
    }
    if (claimedBy != null) {
      parts.add('Produk ini adalah Outdoor pasangan "${claimedBy.name}" - '
          'Indoor-nya TETAP aktif, gak ikut kenonaktifin.');
    }
  }
  return parts.isEmpty ? null : parts.join(' ');
}
