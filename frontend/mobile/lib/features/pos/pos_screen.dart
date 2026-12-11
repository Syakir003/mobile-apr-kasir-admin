import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/installation_package.dart';
import '../../data/models/sparepart.dart';
import '../master/master_providers.dart';
import '../master/package/package_list_screen.dart' show packageCostPerUnit;
import 'cart_state.dart';
import 'item_picker_sheet.dart';
import 'pos_providers.dart';
import '../jobs/technician_multi_picker.dart';
import '../../core/widgets/form_field.dart';

/// Layar keranjang POS: daftar baris item, ringkasan total, dan tombol
/// lanjut ke checkout (`/pos/checkout`).
///
/// Tampilan "Pilihan A: Ringkas" (keputusan Dennis 2026-12-10, dari mockup): semua baris dalam satu panel, "Pasang
/// unit" jadi tombol kecil "Pasang", rincian biaya dilipat di balik "Rincian" sehingga yang selalu tampil hanya Total,
/// dan Tambah Item + Checkout berjajar di bilah bawah.
class PosScreen extends ConsumerWidget {
  const PosScreen({super.key});

  void _openPicker(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => const ItemPickerSheet(),
    );
  }

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kosongkan keranjang?'),
        content: const Text('Semua barang di keranjang dihapus.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            key: const Key('clear-cart-confirm'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Kosongkan'),
          ),
        ],
      ),
    );
    if (ok == true) ref.read(cartProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kasir'),
        actions: [
          if (cart.lines.isNotEmpty)
            TextButton(
              key: const Key('clear-cart'),
              onPressed: () => _confirmClear(context, ref),
              child: const Text('Kosongkan'),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: cart.lines.isEmpty
                ? _EmptyCart(onAdd: () => _openPicker(context))
                : ListView(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                    children: [
                      _CustomerStrip(name: cart.customerName),
                      const SizedBox(height: 10),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(color: AppColors.hairline),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (var i = 0; i < cart.lines.length; i++) ...[
                              if (i > 0) const Divider(height: 1, thickness: 1, color: AppColors.slate100),
                              _CartLineTile(
                                key: ValueKey('${lineMatchKey(cart.lines[i])}-${cart.lines[i].pairGroupKey ?? ''}'),
                                index: i,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
          if (cart.lines.isNotEmpty) _CheckoutBar(cart: cart, onAdd: () => _openPicker(context)),
        ],
      ),
    );
  }
}

/// Pelanggan diisi di layar Checkout; di sini cukup pengingat (atau nama member yang sudah dipilih).
class _CustomerStrip extends StatelessWidget {
  const _CustomerStrip({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final picked = name.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(children: [
        const Icon(Icons.person_outline, size: 18, color: AppColors.textMuted),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
              children: picked
                  ? [
                      const TextSpan(text: 'Pelanggan: '),
                      TextSpan(text: name, style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textInk)),
                    ]
                  : const [
                      TextSpan(text: 'Pelanggan '),
                      TextSpan(text: 'belum dipilih', style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.textInk)),
                      TextSpan(text: ', isi saat checkout'),
                    ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ]),
    );
  }
}

class _EmptyCart extends StatelessWidget {
  const _EmptyCart({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.shopping_cart_outlined,
              size: 56, color: AppColors.slate300),
          const SizedBox(height: 14),
          const Text('Keranjang masih kosong.',
              style: TextStyle(color: AppColors.slate500)),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('add-item'),
            onPressed: onAdd,
            icon: const Icon(Icons.add_shopping_cart),
            label: const Text('Tambah Item'),
          ),
        ],
      ),
    );
  }
}

/// Bilah bawah: jumlah barang + Total selalu tampil; Subtotal/Diskon/Pajak/Transport dilipat di balik "Rincian".
/// "Tambah Item" ada di sini (bukan tombol melayang) supaya tidak menutupi tombol Checkout.
class _CheckoutBar extends StatefulWidget {
  const _CheckoutBar({required this.cart, required this.onAdd});
  final Cart cart;
  final VoidCallback onAdd;

  @override
  State<_CheckoutBar> createState() => _CheckoutBarState();
}

class _CheckoutBarState extends State<_CheckoutBar> {
  bool _showDetail = false;

  @override
  Widget build(BuildContext context) {
    final cart = widget.cart;
    final totals = computeCartTotals(cart);
    final count = cart.lines.length;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.slate200)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_showDetail)
              Container(
                key: const Key('cart-breakdown'),
                padding: const EdgeInsets.only(top: 6, bottom: 8),
                margin: const EdgeInsets.only(bottom: 4),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.slate100))),
                child: Column(children: [
                  _row('Subtotal', formatRupiah(totals.subtotal)),
                  _row('Diskon', '- ${formatRupiah(cart.discount)}'),
                  _row('Pajak', formatRupiah(totals.taxAmount)),
                  _row('Transport', formatRupiah(cart.transportFee)),
                ]),
              ),
            InkWell(
              key: const Key('cart-detail-toggle'),
              borderRadius: BorderRadius.circular(AppRadius.sm),
              onTap: () => setState(() => _showDetail = !_showDetail),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text('$count barang • Rincian',
                        style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
                    Icon(_showDetail ? Icons.expand_more : Icons.expand_less, size: 18, color: AppColors.textMuted),
                    const Spacer(),
                    Text(
                      formatRupiah(totals.grandTotal),
                      key: const Key('cart-total'),
                      style: const TextStyle(
                        fontFamily: AppFonts.display,
                        fontWeight: FontWeight.w800,
                        fontSize: 20,
                        color: AppColors.tealDeep,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 48,
              child: Row(children: [
                Expanded(
                  flex: 2,
                  child: OutlinedButton.icon(
                    key: const Key('add-item'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: widget.onAdd,
                    icon: const Icon(Icons.add, size: 20),
                    // Layar sempit: tulisan mengecil, bukan terpotong.
                    label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Tambah', maxLines: 1)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 3,
                  child: FilledButton(
                    key: const Key('to-checkout'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: () => context.go('/pos/checkout'),
                    child: const Text('Checkout'),
                  ),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
          Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textInk)),
        ],
      ),
    );
  }
}

class _CartLineTile extends ConsumerStatefulWidget {
  const _CartLineTile({super.key, required this.index});

  final int index;

  @override
  ConsumerState<_CartLineTile> createState() => _CartLineTileState();
}

class _CartLineTileState extends ConsumerState<_CartLineTile> {
  late final TextEditingController _room;

  @override
  void initState() {
    super.initState();
    final cart = ref.read(cartProvider);
    final line = cart.lines[widget.index];
    _room = TextEditingController(text: line.roomLocation);
  }

  @override
  void dispose() {
    _room.dispose();
    super.dispose();
  }

  /// Harga jual baris produk boleh diubah kasir (sama dengan web; dikirim sebagai `unitPriceOverride`).
  Future<void> _editPrice(CartLine line) async {
    final controller = TextEditingController(text: line.unitPrice > 0 ? formatRupiahInput(line.unitPrice) : '');
    final value = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Harga satuan'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(line.name, style: const TextStyle(fontSize: 13, color: AppColors.textMuted)),
          const SizedBox(height: 10),
          AppMoneyField(
            key: const Key('line-price-field'),
            label: 'Harga per ${line.unit}',
            controller: controller,
            helper: line.priceNeedsInput ? 'Kalau dikosongkan, dihitung Rp 0.' : null,
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(
            key: const Key('line-price-save'),
            onPressed: () => Navigator.pop(ctx, parseRupiahInput(controller.text)),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value != null) ref.read(cartProvider.notifier).setUnitPrice(widget.index, value);
  }

  /// Jumlah sparepart diketik: eceran boleh pecahan (mis. 1,5 m), utuh bulat.
  Future<void> _editQty(CartLine line) async {
    final controller = TextEditingController(text: _qtyText(line.qty));
    final value = await showDialog<num>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Jumlah'),
        content: AppNumberField(
          key: const Key('line-qty-field'),
          label: '${line.name} (${line.unit})',
          decimal: line.saleKind != 'utuh',
          controller: controller,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(
            key: const Key('line-qty-save'),
            onPressed: () => Navigator.pop(ctx, num.tryParse(controller.text.trim().replaceAll(',', '.'))),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value != null) ref.read(cartProvider.notifier).setQtyExact(widget.index, value);
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    if (widget.index >= cart.lines.length) return const SizedBox.shrink();
    final line = cart.lines[widget.index];
    final notifier = ref.read(cartProvider.notifier);
    final isProduct = line.kind == CartItemKind.product;
    final isSparepart = line.kind == CartItemKind.sparepart;
    // Harga Rp 0 tetap boleh di-checkout (keputusan 2026-12-10), tapi ditandai supaya kasir sadar.
    final noPrice = isProduct && !line.isSplitOutdoor && line.unitPrice <= 0;
    // Installer/Reseller tidak mendapat pemasangan; Outdoor Split ikut pemasangan Indoor-nya.
    final canInstall = isProduct && !line.isSplitOutdoor && !cart.nonRetail;
    final tags = [
      if (line.isSplit) line.pairRole == 'outdoor' ? 'Split • Outdoor' : 'Split • Indoor',
      if (line.singleUnit) 'Unit satuan dari paket',
      if (isSparepart && line.saleKind != null) line.saleKind == 'utuh' ? 'Utuh' : 'Eceran',
    ];

    final priceLabel = line.isSplitOutdoor
        ? 'Rp 0 (ikut harga paket di Indoor)'
        : noPrice
            ? 'Belum ada harga (Rp 0)'
            : line.kind == CartItemKind.service
                ? 'Jasa • ${formatRupiah(line.unitPrice)}'
                : '${formatRupiah(line.unitPrice)} / ${line.unit}';
    final priceText = Text(
      priceLabel,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: noPrice ? FontWeight.w600 : FontWeight.w400,
        color: noPrice ? AppColors.amberInk : AppColors.slate500,
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  line.name,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14, height: 1.3, color: AppColors.slate900),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                formatRupiah(line.lineTotal),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.slate900),
              ),
            ],
          ),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 4, children: [for (final t in tags) _Tag(t, warn: t.startsWith('Unit satuan'))]),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: isProduct && !line.isSplitOutdoor
                    ? InkWell(
                        key: Key('line-price-${widget.index}'),
                        onTap: () => _editPrice(line),
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Flexible(child: priceText),
                            const SizedBox(width: 4),
                            const Icon(Icons.edit_outlined, size: 14, color: AppColors.slate500),
                          ]),
                        ),
                      )
                    : priceText,
              ),
              if (canInstall) ...[
                _InstallChip(
                  key: Key('install-switch-${widget.index}'),
                  on: line.withInstallation,
                  onTap: () => notifier.setInstallation(widget.index, enabled: !line.withInstallation),
                ),
                const SizedBox(width: 6),
              ],
              _QtyStepper(
                index: widget.index,
                qty: line.qty,
                onMinus: () => notifier.setQty(widget.index, line.qty - 1),
                onPlus: () => notifier.setQty(widget.index, line.qty + 1),
                onRemove: () => notifier.removeAt(widget.index),
                onTapQty: isSparepart ? () => _editQty(line) : null,
              ),
            ],
          ),
          if (line.priceNeedsInput && line.unitPrice <= 0)
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Text('Harga belum diisi. Ketuk harga untuk mengisi; kalau dikosongkan, dihitung Rp 0.',
                  style: TextStyle(fontSize: 11.5, color: AppColors.amberInk)),
            ),
          if (isSparepart) _SparepartStockInfo(line: line, lines: cart.lines),
          if (canInstall && line.withInstallation) ...[
            const SizedBox(height: 10),
            AppTextField(
              fieldKey: Key('room-location-${widget.index}'),
              label: 'Lokasi Ruangan',
              hint: 'Contoh: Kamar Utama',
              controller: _room,
              onChanged: (v) => notifier.setInstallation(widget.index, roomLocation: v),
            ),
            const SizedBox(height: 10),
            _PackageDropdown(index: widget.index, line: line),
            const SizedBox(height: 10),
            _TechnicianDropdown(index: widget.index, line: line),
          ],
        ],
      ),
    );
  }
}

String _qtyText(num v) => (v == v.roundToDouble() ? v.toInt().toString() : v.toString()).replaceAll('.', ',');

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.warn = false});
  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: warn ? AppColors.amberSurface : AppColors.slate100,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 10.5, fontWeight: FontWeight.w600, color: warn ? AppColors.amberInk : AppColors.slate600)),
    );
  }
}

/// Stok sparepart di keranjang (satuan kecil): baris Utuh dikali isi kemasan, dan sparepart yang sama di dua baris
/// (Utuh + Eceran) memakai stok yang sama. Sama dengan info stok di keranjang web.
class _SparepartStockInfo extends ConsumerWidget {
  const _SparepartStockInfo({required this.line, required this.lines});
  final CartLine line;
  final List<CartLine> lines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(sparepartListProvider).valueOrNull ?? const <Sparepart>[];
    Sparepart? sp;
    for (final s in list) {
      if (s.id == line.refId) sp = s;
    }
    if (sp == null) return const SizedBox.shrink();
    final pack = sp.packSize ?? 1;
    num used = 0;
    for (final l in lines) {
      if (l.kind == CartItemKind.sparepart && l.refId == line.refId) used += l.qty * (l.saleKind == 'utuh' ? pack : 1);
    }
    num r2(num v) => (v * 100).round() / 100;
    final left = r2(sparepartAvailable(sp) - used);
    final over = left < 0;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        'Stok ${_qtyText(sparepartAvailable(sp))} ${sp.unit} • di keranjang ${_qtyText(r2(used))} ${sp.unit} • '
        '${over ? 'kurang ${_qtyText(-left)} ${sp.unit}' : 'sisa ${_qtyText(left)} ${sp.unit}'}',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: over ? FontWeight.w600 : FontWeight.w400,
          color: over ? AppColors.danger : AppColors.slate500,
        ),
      ),
    );
  }
}

/// Paket instalasi (opsional) untuk semua unit baris ini; item paket ditagihkan sebagai baris tersendiri per unit.
class _PackageDropdown extends ConsumerWidget {
  const _PackageDropdown({required this.index, required this.line});
  final int index;
  final CartLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final packages = (ref.watch(packageListProvider).valueOrNull ?? const <InstallationPackage>[])
        .where((p) => p.active)
        .toList();
    final selected = packages.any((p) => p.id == line.packageId) ? line.packageId : null;
    return AppSelectField<String>(
      key: Key('package-$index'),
      label: 'Paket Instalasi',
      hint: 'Tanpa paket',
      value: selected,
      helper: line.packageId != null && line.withInstallation
          ? 'Biaya paket ${formatRupiah(line.packageCostPerUnit)} × ${_qtyText(line.qty)} unit = '
              '${formatRupiah(line.packageTotal)}'
          : 'Opsional. Isi paket ditagihkan per unit yang dipasang.',
      items: [
        const DropdownMenuItem(value: '', child: Text('Tanpa paket')),
        for (final p in packages)
          DropdownMenuItem(value: p.id, child: Text('${p.name} (+${formatRupiah(packageCostPerUnit(p))}/unit)')),
      ],
      onChanged: (id) {
        final pkg = packages.where((p) => p.id == id).firstOrNull;
        ref.read(cartProvider.notifier).setPackage(index, pkg);
      },
    );
  }
}

/// Tombol kecil "Pasang" (dulu sakelar "Pasang unit"): menyala = unit ini dipasang teknisi.
class _InstallChip extends StatelessWidget {
  const _InstallChip({super.key, required this.on, required this.onTap});
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = on ? AppColors.tealDeep : AppColors.slate600;
    return Semantics(
      button: true,
      toggled: on,
      label: 'Pasang unit',
      child: Material(
        color: on ? AppColors.mist : Colors.white,
        shape: StadiumBorder(side: BorderSide(color: on ? Colors.transparent : AppColors.hairline)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(on ? Icons.check : Icons.add, size: 14, color: fg),
              const SizedBox(width: 4),
              Text('Pasang', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Jumlah: saat 1, tombol kiri menjadi ikon hapus (tidak ada lagi tombol hapus terpisah).
class _QtyStepper extends StatelessWidget {
  const _QtyStepper({
    required this.index,
    required this.qty,
    required this.onMinus,
    required this.onPlus,
    required this.onRemove,
    this.onTapQty,
  });
  final int index;
  final num qty;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onRemove;

  /// Sparepart: ketuk angka untuk mengetik jumlah (eceran boleh pecahan).
  final VoidCallback? onTapQty;

  @override
  Widget build(BuildContext context) {
    final last = qty <= 1;
    return Container(
      height: 34,
      decoration: BoxDecoration(color: AppColors.slate100, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          key: Key(last ? 'remove-$index' : 'qty-minus-$index'),
          tooltip: last ? 'Hapus dari keranjang' : 'Kurangi',
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          color: last ? AppColors.danger : AppColors.slate600,
          icon: Icon(last ? Icons.delete_outline : Icons.remove),
          onPressed: last ? onRemove : onMinus,
        ),
        InkWell(
          key: Key('qty-$index'),
          onTap: onTapQty,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
            child: Text(_qtyText(qty), style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.slate900)),
          ),
        ),
        IconButton(
          key: Key('qty-plus-$index'),
          tooltip: 'Tambah',
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          color: AppColors.slate600,
          icon: const Icon(Icons.add),
          onPressed: onPlus,
        ),
      ]),
    );
  }
}

class _TechnicianDropdown extends ConsumerWidget {
  const _TechnicianDropdown({required this.index, required this.line});

  final int index;
  final CartLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(cartProvider.notifier);
    return Column(
      key: Key('technician-$index'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Teknisi (opsional, boleh lebih dari satu)'),
        TechnicianMultiPicker(
          value: line.technicianIds,
          onChanged: (ids) => notifier.setInstallation(index, technicianIds: ids),
        ),
      ],
    );
  }
}
