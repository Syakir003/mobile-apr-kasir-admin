import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/models/product.dart';
import 'product_filters.dart';

/// Satu produk di daftar Produk AC, bentuknya sama dengan kartu tabel web di lebar HP: baris label dan nilai
/// (SKU, Nama, Merek / Tipe, Stok, Harga Jual, Status), lalu baris aksi. Bila produk berpasangan, nama diikuti
/// "Outdoor: ..." yang membuka blok Outdoor di bawah kartu.
///
/// Admin dan gudang memakai kartu yang sama (keputusan 2026-12-03: gudang sama dengan admin di Produk AC).
class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.row,
    required this.expanded,
    required this.canManage,
    required this.onToggleOutdoor,
    required this.onOpen,
    required this.onEdit,
    required this.onToggleActive,
  });

  final ProductRow row;

  /// Blok Outdoor sedang terbuka.
  final bool expanded;

  /// Tombol Edit dan Nonaktifkan/Aktifkan tampil (admin dan gudang).
  final bool canManage;

  final VoidCallback onToggleOutdoor;

  /// Dipakai kartu ini dan blok Outdoor-nya: menerima produk yang dituju.
  final void Function(Product) onOpen;
  final void Function(Product) onEdit;
  final void Function(Product) onToggleActive;

  Product get _p => row.product;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: Key('produk-card-${_p.id}'),
            onTap: () => onOpen(_p),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Column(
                children: [
                  _Line(
                    label: 'SKU',
                    value: Text(
                      _p.sku?.isNotEmpty == true ? _p.sku! : '-',
                      style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 12, color: AppColors.textMuted),
                    ),
                  ),
                  _Line(label: 'Nama', value: _name()),
                  _Line(label: 'Merek / Tipe', value: _plain(_brandType())),
                  _Line(label: 'Stok', value: _stock()),
                  _Line(label: 'Harga Jual', value: _price()),
                  _Line(label: 'Status', value: _status()),
                  _actions(),
                ],
              ),
            ),
          ),
        ),
        if (expanded && _p.pairedProductName != null) _OutdoorBlock(
          row: row,
          canManage: canManage,
          onOpen: onOpen,
          onEdit: onEdit,
          onToggleActive: onToggleActive,
        ),
      ],
    );
  }

  String _brandType() {
    final parts = [_p.brand, _p.type].where((e) => e.trim().isNotEmpty);
    return parts.isEmpty ? '-' : parts.join(' • ');
  }

  Widget _plain(String text) => Text(
        text,
        textAlign: TextAlign.end,
        style: const TextStyle(fontSize: 14, color: AppColors.textMuted),
      );

  Widget _name() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          _p.name,
          textAlign: TextAlign.end,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textInk),
        ),
        if (_p.pairedProductName != null)
          InkWell(
            key: Key('produk-outdoor-toggle-${_p.id}'),
            onTap: onToggleOutdoor,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(expanded ? Icons.expand_less : Icons.expand_more, size: 16, color: AppColors.tealDeep),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'Outdoor: ${_p.pairedProductName}',
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 12, color: AppColors.tealDeep),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _stock() {
    final outdoor = row.outdoor;
    if (_p.pairedProductName != null && outdoor != null) {
      return Text(
        'Indoor ${_p.stock} • Outdoor ${outdoor.stock}',
        textAlign: TextAlign.end,
        style: const TextStyle(fontSize: 14, color: AppColors.textInk),
      );
    }
    if (_p.stock > 0) {
      return Text('${_p.stock} unit', style: const TextStyle(fontSize: 14, color: AppColors.textInk));
    }
    return StatusBadge.tone(AppBadgeTone.pending, label: 'Belum ada stok', showDot: false);
  }

  Widget _price() {
    final tiers = [
      if (_p.priceInstaller != null) 'Installer ${formatRupiah(_p.priceInstaller!)}',
      if (_p.priceReseller != null) 'Reseller ${formatRupiah(_p.priceReseller!)}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          formatRupiah(_p.sellPrice),
          style: const TextStyle(fontSize: 14, color: AppColors.textInk),
        ),
        if (tiers.isNotEmpty)
          // Tiap tarif satu kesatuan: kalau harus turun baris, turunnya per tarif, bukan di tengah angka.
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 4,
              children: [
                for (var i = 0; i < tiers.length; i++)
                  Text(
                    i < tiers.length - 1 ? '${tiers[i]} •' : tiers[i],
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _status() {
    // Tanpa titik, seperti lencana status di web.
    if (_p.active) return StatusBadge.tone(AppBadgeTone.success, label: 'Aktif', showDot: false);
    return StatusBadge.tone(
      AppBadgeTone.draft,
      label: _p.pendingPrice ? 'Menunggu harga' : 'Nonaktif',
      showDot: false,
    );
  }

  Widget _actions() {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (canManage) ...[
            IconButton(
              key: Key('produk-edit-${_p.id}'),
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: () => onEdit(_p),
            ),
            IconButton(
              key: Key('produk-toggle-${_p.id}'),
              tooltip: _p.active ? 'Nonaktifkan' : 'Aktifkan kembali',
              icon: Icon(
                _p.active ? Icons.delete_outline : Icons.restore,
                size: 20,
                color: _p.active ? AppColors.danger : null,
              ),
              onPressed: () => onToggleActive(_p),
            ),
          ],
          const Padding(
            padding: EdgeInsets.all(12),
            child: Icon(Icons.chevron_right, size: 20, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}

/// Satu baris label (kiri, kecil, abu-abu) dan nilai (kanan), seperti sel tabel yang menjadi kartu di web.
class _Line extends StatelessWidget {
  const _Line({required this.label, required this.value});

  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Align(alignment: Alignment.centerRight, child: value)),
        ],
      ),
    );
  }
}

/// Blok di bawah kartu saat "Outdoor: ..." dibuka: ringkasan Outdoor dan tiga aksi, atau pesan bila Outdoor-nya
/// tersaring oleh filter status.
class _OutdoorBlock extends StatelessWidget {
  const _OutdoorBlock({
    required this.row,
    required this.canManage,
    required this.onOpen,
    required this.onEdit,
    required this.onToggleActive,
  });

  final ProductRow row;
  final bool canManage;
  final void Function(Product) onOpen;
  final void Function(Product) onEdit;
  final void Function(Product) onToggleActive;

  @override
  Widget build(BuildContext context) {
    final outdoor = row.outdoor;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.slate50,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.hairline),
      ),
      child: outdoor == null
          ? Text(
              'Outdoor pasangan ("${row.product.pairedProductName}") lagi kesaring filter status di atas - '
              'ganti ke "Semua" buat lihat & kelola.',
              style: const TextStyle(fontSize: 14, color: AppColors.textMuted),
            )
          : Column(
              children: [
                Text.rich(
                  TextSpan(
                    style: const TextStyle(fontSize: 14, color: AppColors.textMuted),
                    children: [
                      const TextSpan(text: 'Outdoor: '),
                      TextSpan(
                        text: outdoor.name,
                        style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textInk),
                      ),
                      TextSpan(text: ' • ${_details(outdoor)}'),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
                if (!outdoor.active) ...[
                  const SizedBox(height: 6),
                  StatusBadge.tone(AppBadgeTone.draft, label: 'Nonaktif', showDot: false),
                ],
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 4,
                  children: [
                    OutlinedButton(
                      key: Key('produk-outdoor-open-${outdoor.id}'),
                      onPressed: () => onOpen(outdoor),
                      child: const Text('Lihat batch'),
                    ),
                    if (canManage) ...[
                      TextButton(
                        key: Key('produk-outdoor-edit-${outdoor.id}'),
                        onPressed: () => onEdit(outdoor),
                        child: const Text('Edit'),
                      ),
                      TextButton(
                        key: Key('produk-outdoor-toggle-active-${outdoor.id}'),
                        onPressed: () => onToggleActive(outdoor),
                        child: Text(outdoor.active ? 'Nonaktifkan' : 'Aktifkan'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
    );
  }

  /// Hanya bagian yang ada: merek dan tipe yang kosong tidak dicetak sebagai "-".
  String _details(Product outdoor) {
    final brandType = [outdoor.brand, outdoor.type].where((e) => e.trim().isNotEmpty).join(' • ');
    return [
      if (brandType.isNotEmpty) brandType,
      if (outdoor.stock > 0) '${outdoor.stock} unit' else 'Belum ada stok',
      formatRupiah(outdoor.sellPrice),
    ].join(' • ');
  }
}
