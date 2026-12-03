import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/models/product.dart';
import 'product_filters.dart';

/// Satu produk di daftar Produk AC, bentuk ringkas (keputusan Dennis 2026-12-03, "usulan A"): isinya sama dengan kartu
/// tabel web (SKU, nama, merek/tipe, stok, harga jual + tarif, status, pasangan Outdoor, aksi), tetapi dibungkus
/// lebih rapat: nama + status + menu titik tiga, baris SKU/merek/tipe, harga dan stok sebaris, tarif, lalu strip
/// "Outdoor: ..." di dasar kartu yang membuka blok Outdoor. Edit dan Nonaktifkan ada di menu titik tiga.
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

  /// Edit dan Nonaktifkan/Aktifkan tersedia (admin dan gudang).
  final bool canManage;

  final VoidCallback onToggleOutdoor;

  /// Dipakai kartu ini dan blok Outdoor-nya: menerima produk yang dituju.
  final void Function(Product) onOpen;
  final void Function(Product) onEdit;
  final void Function(Product) onToggleActive;

  Product get _p => row.product;

  @override
  Widget build(BuildContext context) {
    final paired = _p.pairedProductName != null;
    return Column(
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: AppColors.hairline),
            boxShadow: AppShadows.metric,
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.white,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  key: Key('produk-card-${_p.id}'),
                  onTap: () => onOpen(_p),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 4, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  _p.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: AppFonts.display,
                                    fontSize: 15,
                                    height: 1.28,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textInk,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Padding(padding: const EdgeInsets.only(top: 3), child: _status()),
                            IconButton(
                              key: Key('produk-menu-${_p.id}'),
                              tooltip: 'Aksi produk',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.more_vert, size: 20, color: AppColors.textMuted),
                              onPressed: () => _showMenu(context),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: _meta(),
                        ),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Text(
                                  formatRupiah(_p.sellPrice),
                                  style: const TextStyle(
                                    fontFamily: AppFonts.mono,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textInk,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _stock(),
                            ],
                          ),
                        ),
                        ..._tarif(),
                      ],
                    ),
                  ),
                ),
                if (paired) _pairStrip(),
              ],
            ),
          ),
        ),
        if (expanded && paired)
          _OutdoorBlock(
            row: row,
            canManage: canManage,
            onOpen: onOpen,
            onEdit: onEdit,
            onToggleActive: onToggleActive,
          ),
      ],
    );
  }

  /// "SKU • merek • tipe", hanya bagian yang ada; semuanya kosong tampil "-".
  Widget _meta() {
    final sku = _p.sku?.trim() ?? '';
    final rest = [_p.brand, _p.type].where((e) => e.trim().isNotEmpty).toList();
    const muted = TextStyle(fontSize: 12, height: 1.35, color: AppColors.textMuted);
    if (sku.isEmpty && rest.isEmpty) return const Text('-', style: muted);
    return Text.rich(
      TextSpan(
        style: muted,
        children: [
          if (sku.isNotEmpty)
            TextSpan(text: sku, style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 11)),
          if (sku.isNotEmpty && rest.isNotEmpty) const TextSpan(text: ' • '),
          if (rest.isNotEmpty) TextSpan(text: rest.join(' • ')),
        ],
      ),
    );
  }

  Widget _stock() {
    final outdoor = row.outdoor;
    final String text;
    final bool empty;
    if (_p.pairedProductName != null && outdoor != null) {
      text = 'Indoor ${_p.stock} • Outdoor ${outdoor.stock}';
      empty = _p.stock + outdoor.stock == 0;
    } else if (_p.stock > 0) {
      text = '${_p.stock} unit';
      empty = false;
    } else {
      text = 'Belum ada stok';
      empty = true;
    }
    final fg = empty ? AppColors.amberInk : AppColors.tealDeep;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: empty ? AppColors.amberSurface : AppColors.mist,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.inventory_2, size: 14, color: fg),
          const SizedBox(width: 5),
          Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: fg)),
        ],
      ),
    );
  }

  /// Tarif Installer dan Reseller di bawah harga; tiap tarif satu kesatuan saat harus turun baris.
  List<Widget> _tarif() {
    final tiers = [
      if (_p.priceInstaller != null) 'Installer ${formatRupiah(_p.priceInstaller!)}',
      if (_p.priceReseller != null) 'Reseller ${formatRupiah(_p.priceReseller!)}',
    ];
    if (tiers.isEmpty) return const [];
    return [
      const SizedBox(height: 4),
      Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Wrap(
          spacing: 4,
          children: [
            for (var i = 0; i < tiers.length; i++)
              Text(
                i < tiers.length - 1 ? '${tiers[i]} •' : tiers[i],
                style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
          ],
        ),
      ),
    ];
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

  /// Strip "Outdoor: ..." di dasar kartu; ketuk untuk membuka/menutup blok Outdoor.
  Widget _pairStrip() {
    return Material(
      color: expanded ? AppColors.mist : AppColors.cloud,
      child: InkWell(
        key: Key('produk-outdoor-toggle-${_p.id}'),
        onTap: onToggleOutdoor,
        child: Container(
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.hairline))),
          padding: const EdgeInsets.fromLTRB(14, 9, 12, 9),
          child: Row(
            children: [
              const Icon(Icons.subdirectory_arrow_right, size: 16, color: AppColors.tealDeep),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Outdoor: ${_p.pairedProductName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.tealDeep),
                ),
              ),
              Icon(expanded ? Icons.expand_less : Icons.expand_more, size: 18, color: AppColors.tealDeep),
            ],
          ),
        ),
      ),
    );
  }

  /// Menu titik tiga sebagai lembar bawah: Lihat batch, lalu Edit dan Nonaktifkan/Aktifkan kembali (admin, gudang).
  Future<void> _showMenu(BuildContext context) {
    final outdoor = row.outdoor;
    final sub = [
      if (_p.sku?.trim().isNotEmpty == true) _p.sku!,
      if (_p.pairedProductName != null && outdoor != null)
        'Indoor ${_p.stock} • Outdoor ${outdoor.stock}'
      else
        _p.stock > 0 ? '${_p.stock} unit' : 'Belum ada stok',
    ].join(' • ');
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (ctx) {
        void run(void Function(Product) action) {
          Navigator.of(ctx).pop();
          action(_p);
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _p.name,
                  style: const TextStyle(
                    fontFamily: AppFonts.display,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textInk,
                  ),
                ),
                const SizedBox(height: 2),
                Text(sub, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                const SizedBox(height: 8),
                _MenuItem(
                  key: Key('produk-lihat-${_p.id}'),
                  icon: Icons.inventory_2_outlined,
                  label: 'Lihat batch & tambah stok',
                  onTap: () => run(onOpen),
                ),
                if (canManage) ...[
                  _MenuItem(
                    key: Key('produk-edit-${_p.id}'),
                    icon: Icons.edit_outlined,
                    label: 'Edit produk',
                    onTap: () => run(onEdit),
                  ),
                  _MenuItem(
                    key: Key('produk-toggle-${_p.id}'),
                    icon: _p.active ? Icons.delete_outline : Icons.restore,
                    label: _p.active ? 'Nonaktifkan' : 'Aktifkan kembali',
                    color: _p.active ? AppColors.danger : null,
                    onTap: () => run(onToggleActive),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({super.key, required this.icon, required this.label, required this.onTap, this.color});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.slate100))),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: color ?? AppColors.textMuted),
        title: Text(label, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: color ?? AppColors.textInk)),
        onTap: onTap,
      ),
    );
  }
}

/// Blok di bawah kartu saat strip "Outdoor: ..." dibuka: ringkasan Outdoor dan tiga aksi, atau pesan bila Outdoor-nya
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
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.tealDeepOutline),
      ),
      child: outdoor == null
          ? Text(
              'Outdoor pasangan ("${row.product.pairedProductName}") lagi kesaring filter status di atas - '
              'ganti ke "Semua" buat lihat & kelola.',
              style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        outdoor.name,
                        style: const TextStyle(
                          fontFamily: AppFonts.display,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textInk,
                        ),
                      ),
                    ),
                    if (!outdoor.active) StatusBadge.tone(AppBadgeTone.draft, label: 'Nonaktif', showDot: false),
                  ],
                ),
                const SizedBox(height: 2),
                Text(_details(outdoor), style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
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
                        style: outdoor.active ? TextButton.styleFrom(foregroundColor: AppColors.danger) : null,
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
