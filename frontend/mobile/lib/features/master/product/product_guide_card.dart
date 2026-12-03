import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// Membuka panduan "Cara kerjanya" Produk AC sebagai lembar bawah. Dulu kartu terbuka di atas daftar (±550 px, sama
/// dengan web); sejak kartu ringkas (keputusan Dennis 2026-12-03) dibuka dari tautan "Cara kerja" di app bar supaya
/// produk langsung terlihat di layar pertama. Isinya mengikuti kartu panduan web (master/produk/page.tsx), dengan
/// kata "klik", "tabel", dan "ikon pensil" disesuaikan untuk HP.
Future<void> showProductGuide(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    builder: (_) => const ProductGuideSheet(),
  );
}

class ProductGuideSheet extends StatelessWidget {
  const ProductGuideSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Cara kerjanya',
                      style: TextStyle(
                        fontFamily: AppFonts.display,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textInk,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('produk-panduan-tutup'),
                    tooltip: 'Tutup',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const Text(
                'Satu produk AC bisa dijual sebagai paket Split (Indoor + Outdoor) atau sebagai unit tunggal.',
                style: TextStyle(fontSize: 14, height: 1.4, color: AppColors.textMuted),
              ),
              const SizedBox(height: 16),
              const _Step(
                icon: Icons.add_box_outlined,
                title: '1. Tambah produk',
                text: 'Ketuk Tambah Produk, lalu pilih jenisnya: Indoor, Outdoor, atau Split (Indoor + Outdoor '
                    'sekaligus, otomatis berpasangan).',
              ),
              const SizedBox(height: 16),
              const _Step(
                icon: Icons.sell_outlined,
                title: '2. Isi harga',
                text: 'Harga Jual = harga satu unit lengkap (paket). Harga Indoor/Outdoor satuan, Installer, dan '
                    'Reseller boleh dikosongkan.',
              ),
              const SizedBox(height: 16),
              const _Step(
                icon: Icons.inventory_2_outlined,
                title: '3. Isi stok',
                text: 'Ketuk kartunya, lalu tambah stok (barang masuk). Stok paket mengikuti sisi yang paling sedikit.',
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.slate100,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: const Text(
                  'Cara membaca daftar: tulisan hijau “Outdoor: ...” di dasar kartu adalah pasangan Outdoor produk '
                  'itu. Harga Jual Rp 0 berarti harga paket belum diisi - buka menu titik tiga, pilih Edit produk. '
                  'Kalau Indoor dan Outdoor sudah ada sebagai produk terpisah, pasangkan lewat Edit produk di '
                  'Indoor-nya.',
                  style: TextStyle(fontSize: 12, height: 1.45, color: AppColors.textMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 20, color: AppColors.tealDeep),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textInk)),
              const SizedBox(height: 2),
              Text(text, style: const TextStyle(fontSize: 14, height: 1.4, color: AppColors.textMuted)),
            ],
          ),
        ),
      ],
    );
  }
}
