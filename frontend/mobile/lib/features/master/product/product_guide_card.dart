import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// Kartu "Cara kerjanya" di atas daftar Produk AC. Teks dan urutannya sama dengan kartu panduan di web
/// (master/produk/page.tsx). Menyembunyikannya diurus pemanggil lewat [onHide].
class ProductGuideCard extends StatelessWidget {
  const ProductGuideCard({super.key, required this.onHide});

  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      // Garis tepi di atas isi: latar header tidak boleh menutupinya.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            color: AppColors.slate50,
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Cara kerjanya',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textInk),
                      ),
                    ),
                    TextButton(
                      key: const Key('produk-panduan-sembunyikan'),
                      onPressed: onHide,
                      child: const Text('Sembunyikan'),
                    ),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Text(
                    'Satu produk AC bisa dijual sebagai paket Split (Indoor + Outdoor) atau sebagai unit tunggal.',
                    style: TextStyle(fontSize: 14, height: 1.4, color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.hairline),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _Step(
                  icon: Icons.add_box_outlined,
                  title: '1. Tambah produk',
                  text: 'Klik Tambah Produk, lalu pilih jenisnya: Indoor, Outdoor, atau Split (Indoor + Outdoor '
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
                  text: 'Klik barisnya di tabel, lalu tambah stok (barang masuk). Stok paket mengikuti sisi yang '
                      'paling sedikit.',
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.slate100,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: const Text(
                    'Cara membaca tabel: tulisan hijau “Outdoor: ...” di bawah nama adalah pasangan Outdoor produk '
                    'itu. Harga Jual Rp 0 berarti harga paket belum diisi - klik ikon pensil untuk mengisinya. '
                    'Kalau Indoor dan Outdoor sudah ada sebagai produk terpisah, pasangkan lewat ikon pensil di '
                    'Indoor-nya.',
                    style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
          ),
        ],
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
          child: Icon(icon, size: 20, color: AppColors.textMuted),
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
