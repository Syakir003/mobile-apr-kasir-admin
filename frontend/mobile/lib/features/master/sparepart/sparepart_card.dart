import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/models/sparepart.dart';
import 'sparepart_filters.dart';

/// Satu sparepart di daftar, bentuk sama dengan kartu Produk AC (keputusan Dennis 2026-12-10, dari mockup):
/// nama + status + menu titik tiga, baris SKU/kategori/cara jual, harga dan lencana stok sebaris, lalu harga utuh dan
/// harga tipe pembeli. [showPrices] false untuk gudang (server memang tidak mengirim harga sparepart ke gudang).
class SparepartCard extends StatelessWidget {
  const SparepartCard({
    super.key,
    required this.item,
    required this.showPrices,
    this.onOpen,
    this.menu = const [],
  });

  final Sparepart item;
  final bool showPrices;

  /// Ketuk kartu; null = hanya-baca.
  final VoidCallback? onOpen;

  /// Isi menu titik tiga (label, ikon, aksi, warna). Kosong = tanpa tombol menu.
  final List<SparepartMenuAction> menu;

  @override
  Widget build(BuildContext context) {
    final s = item;
    return Container(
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
        child: InkWell(
          key: Key('sparepart-card-${s.id}'),
          onTap: onOpen,
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 10, menu.isEmpty ? 14 : 4, 12),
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
                          s.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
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
                    if (menu.isNotEmpty)
                      IconButton(
                        key: Key('sparepart-menu-${s.id}'),
                        tooltip: 'Aksi sparepart',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.more_vert, size: 20, color: AppColors.textMuted),
                        onPressed: () => _showMenu(context),
                      ),
                  ],
                ),
                Padding(padding: EdgeInsets.only(right: menu.isEmpty ? 0 : 10), child: _meta()),
                const SizedBox(height: 8),
                Padding(
                  padding: EdgeInsets.only(right: menu.isEmpty ? 0 : 10),
                  child: Row(
                    children: [
                      Expanded(child: showPrices ? _price() : const SizedBox.shrink()),
                      const SizedBox(width: 8),
                      _stock(),
                    ],
                  ),
                ),
                ..._extraPrices(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _status() {
    if (item.active) return StatusBadge.tone(AppBadgeTone.success, label: 'Aktif', showDot: false);
    if (item.pendingPrice) return StatusBadge.tone(AppBadgeTone.pending, label: 'Menunggu harga', showDot: false);
    return StatusBadge.tone(AppBadgeTone.draft, label: 'Nonaktif', showDot: false);
  }

  /// "SKU • kategori" + tanda cara jual (Tabung 10 kg / Per roll), hanya bagian yang ada.
  Widget _meta() {
    final parts = [item.sku.trim(), item.category.trim()].where((e) => e.isNotEmpty).toList();
    final tag = packTag(item);
    const muted = TextStyle(fontSize: 12, height: 1.35, color: AppColors.textMuted);
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(parts.isEmpty ? '-' : parts.join(' • '), style: muted),
        if (tag != null)
          Container(
            key: Key('sparepart-tag-${item.id}'),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(color: AppColors.mist, borderRadius: BorderRadius.circular(6)),
            child: Text(tag,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.tealDeep)),
          ),
      ],
    );
  }

  Widget _price() {
    if (item.pendingPrice || item.sellPrice <= 0 && !item.active) {
      return const Text('Harga belum diisi', style: TextStyle(fontSize: 14, color: AppColors.textMuted));
    }
    return Text.rich(
      TextSpan(children: [
        TextSpan(
          text: formatRupiah(item.sellPrice),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textInk),
        ),
        TextSpan(text: ' /${item.unit}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _stock() {
    final level = stockLevelOf(item);
    final (fg, bg) = switch (level) {
      SparepartStockLevel.aman => (AppColors.tealDeep, AppColors.mist),
      SparepartStockLevel.menipis => (AppColors.amberInk, AppColors.amberSurface),
      SparepartStockLevel.habis => (AppColors.dangerInk, AppColors.dangerSurface),
    };
    return Container(
      key: Key('sparepart-stock-${item.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.inventory_2, size: 14, color: fg),
        const SizedBox(width: 5),
        Text(sparepartStockText(item), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: fg)),
      ]),
    );
  }

  /// Harga utuh per kemasan dan harga Installer/Reseller di baris kecil (hanya admin).
  List<Widget> _extraPrices() {
    if (!showPrices) return const [];
    final parts = [
      if (hasPack(item) && item.sellPricePack > 0) 'Utuh ${formatRupiah(item.sellPricePack)}/${item.packUnit}',
      if (item.priceInstaller != null) 'Installer ${formatRupiah(item.priceInstaller!)}',
      if (item.priceReseller != null) 'Reseller ${formatRupiah(item.priceReseller!)}',
    ];
    if (parts.isEmpty) return const [];
    return [
      const SizedBox(height: 4),
      Padding(
        padding: EdgeInsets.only(right: menu.isEmpty ? 0 : 10),
        child: Wrap(
          spacing: 4,
          children: [
            for (var i = 0; i < parts.length; i++)
              Text(i < parts.length - 1 ? '${parts[i]} •' : parts[i],
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
          ],
        ),
      ),
    ];
  }

  Future<void> _showMenu(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.name,
                  style: const TextStyle(
                      fontFamily: AppFonts.display, fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textInk)),
              const SizedBox(height: 2),
              Text(
                [if (item.sku.trim().isNotEmpty) item.sku, 'Stok ${sparepartStockText(item)}'].join(' • '),
                style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
              const SizedBox(height: 8),
              for (final a in menu)
                Container(
                  decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.slate100))),
                  child: ListTile(
                    key: a.key,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(a.icon, color: a.color ?? AppColors.textMuted),
                    title: Text(a.label,
                        style: TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w500, color: a.color ?? AppColors.textInk)),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      a.onTap();
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class SparepartMenuAction {
  const SparepartMenuAction({required this.label, required this.icon, required this.onTap, this.color, this.key});

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Color? color;
  final Key? key;
}
