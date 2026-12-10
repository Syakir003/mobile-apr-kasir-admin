import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_skeleton.dart';
import '../../core/widgets/empty_state.dart';
import '../../data/models/product.dart';
import '../../data/models/service_item.dart';
import '../../data/models/sparepart.dart';
import '../master/master_providers.dart';
import 'cart_state.dart';
import 'pos_providers.dart';

/// Bottom sheet pemilihan item (Produk AC/Sparepart/Jasa) untuk keranjang POS, dibuka dari `pos_screen.dart`.
///
/// Bentuk sesuai mockup yang disetujui Dennis (2026-12-10): lembar TIDAK tertutup tiap kali memilih (pelanggan sering
/// beli beberapa barang); barang yang sudah di keranjang berlatar hijau muda dengan pengatur jumlah; stok habis pudar
/// dan tidak bisa dipilih; harga Rp 0 diberi tanda kuning (tetap boleh, keputusan 2026-12-10); bilah bawah
/// menunjukkan jumlah barang + total, "Selesai" menutup lembar.
class ItemPickerSheet extends ConsumerStatefulWidget {
  const ItemPickerSheet({super.key});

  @override
  ConsumerState<ItemPickerSheet> createState() => _ItemPickerSheetState();
}

class _ItemPickerSheetState extends ConsumerState<ItemPickerSheet> {
  final _query = TextEditingController();
  List<String> _words = const [];

  @override
  void initState() {
    super.initState();
    // Barang yang diinput dari HP lain harus ikut muncul: ambil ulang tiap dibuka.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.invalidate(productListProvider);
      ref.invalidate(sparepartListProvider);
      ref.invalidate(serviceListProvider);
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// Semua kata pencarian harus ada di [text] (nama, merek, model, SKU, kategori).
  bool _matches(String text) {
    final t = text.toLowerCase();
    return _words.every(t.contains);
  }

  void _add(CartLine line) => ref.read(cartProvider.notifier).addLine(line);

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final products = ref.watch(productListProvider);
    final spareparts = ref.watch(sparepartListProvider);
    final services = ref.watch(serviceListProvider);

    return DefaultTabController(
      length: 3,
      child: SafeArea(
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.85,
          child: Column(
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: AppColors.slate300, borderRadius: BorderRadius.circular(2)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
                child: Row(children: [
                  const Expanded(
                    child: Text('Tambah Barang',
                        style: TextStyle(
                            fontFamily: AppFonts.display,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textInk)),
                  ),
                  TextButton(
                    key: const Key('picker-close'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Tutup'),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: TextField(
                  key: const Key('item-filter'),
                  controller: _query,
                  // Kotak cari memakai hint, bukan label melayang: labelnya
                  // menyusut jadi 12px begitu diketik, padahal kata kuncinya
                  // sendiri yang perlu terbaca.
                  decoration: const InputDecoration(
                    hintText: 'Cari nama, merek, atau model...',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() =>
                      _words = v.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList()),
                ),
              ),
              const TabBar(tabs: [
                Tab(text: 'Produk AC'),
                Tab(text: 'Sparepart'),
                Tab(text: 'Jasa'),
              ]),
              Expanded(
                child: TabBarView(
                  children: [
                    _PickTab<Product>(
                      async: products,
                      emptyText: 'Tidak ada produk.',
                      errorTitle: 'Gagal memuat produk',
                      filter: (p) => p.active && _matches('${p.name} ${p.brand} ${p.type} ${p.sku ?? ''}'),
                      row: (p) => _PickRow(
                        rowKey: Key('product-${p.id}'),
                        kind: CartItemKind.product,
                        refId: p.id,
                        name: p.name,
                        price: p.sellPrice,
                        flagZeroPrice: true,
                        detail: 'stok ${p.stock}',
                        soldOut: p.stock <= 0,
                        cart: cart,
                        onAdd: () => _add(CartLine(
                            kind: CartItemKind.product,
                            refId: p.id,
                            name: p.name,
                            unit: 'unit',
                            unitPrice: p.sellPrice,
                            qty: 1)),
                      ),
                    ),
                    _PickTab<Sparepart>(
                      async: spareparts,
                      emptyText: 'Tidak ada sparepart.',
                      errorTitle: 'Gagal memuat sparepart',
                      filter: (s) => s.active && _matches('${s.name} ${s.sku} ${s.category}'),
                      row: (s) => _PickRow(
                        rowKey: Key('sparepart-${s.id}'),
                        kind: CartItemKind.sparepart,
                        refId: s.id,
                        name: s.name,
                        price: s.sellPrice,
                        priceUnit: s.unit,
                        flagZeroPrice: true,
                        detail: 'stok ${_n(s.stock)} ${s.unit}'.trim(),
                        soldOut: s.stock <= 0,
                        cart: cart,
                        onAdd: () => _add(CartLine(
                            kind: CartItemKind.sparepart,
                            refId: s.id,
                            name: s.name,
                            unit: s.unit,
                            unitPrice: s.sellPrice,
                            qty: 1)),
                      ),
                    ),
                    _PickTab<ServiceItem>(
                      async: services,
                      emptyText: 'Tidak ada jasa.',
                      errorTitle: 'Gagal memuat jasa',
                      filter: (s) => s.active && _matches('${s.name} ${s.category}'),
                      row: (s) => _PickRow(
                        rowKey: Key('service-${s.id}'),
                        kind: CartItemKind.service,
                        refId: s.id,
                        name: s.name,
                        price: s.basePrice,
                        detail: s.category,
                        cart: cart,
                        onAdd: () => _add(CartLine(
                            kind: CartItemKind.service,
                            refId: s.id,
                            name: s.name,
                            unit: 'jasa',
                            unitPrice: s.basePrice,
                            qty: 1)),
                      ),
                    ),
                  ],
                ),
              ),
              _PickerBar(cart: cart),
            ],
          ),
        ),
      ),
    );
  }
}

String _n(num v) => (v == v.roundToDouble() ? v.toInt().toString() : v.toString()).replaceAll('.', ',');

class _PickTab<T> extends StatelessWidget {
  const _PickTab({
    required this.async,
    required this.emptyText,
    required this.errorTitle,
    required this.filter,
    required this.row,
  });

  final AsyncValue<List<T>> async;
  final String emptyText;
  final String errorTitle;
  final bool Function(T) filter;
  final Widget Function(T) row;

  @override
  Widget build(BuildContext context) {
    return async.when(
      data: (list) {
        final shown = list.where(filter).toList();
        if (shown.isEmpty) return Center(child: Text(emptyText));
        // Satu panel putih berisi baris-baris, sama dengan panel keranjang.
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          children: [
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: AppColors.hairline),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                for (var i = 0; i < shown.length; i++) ...[
                  if (i > 0) const Divider(height: 1, thickness: 1, color: AppColors.slate100),
                  row(shown[i]),
                ],
              ]),
            ),
          ],
        );
      },
      loading: () => const AppSkeletonList(),
      error: (e, _) => AppErrorState(error: e, title: errorTitle),
    );
  }
}

/// Satu barang: ketuk baris atau + untuk menambah; yang sudah di keranjang menampilkan pengatur jumlah.
class _PickRow extends ConsumerWidget {
  const _PickRow({
    required this.rowKey,
    required this.kind,
    required this.refId,
    required this.name,
    required this.price,
    required this.detail,
    required this.cart,
    required this.onAdd,
    this.priceUnit,
    this.flagZeroPrice = false,
    this.soldOut = false,
  });

  final Key rowKey;
  final CartItemKind kind;
  final String refId;
  final String name;
  final int price;
  final String? priceUnit;
  final String detail;
  final Cart cart;
  final VoidCallback onAdd;

  /// Produk AC & sparepart: harga 0 diberi tanda kuning (jasa Rp 0 dianggap wajar).
  final bool flagZeroPrice;
  final bool soldOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = cart.lines.indexWhere((l) => l.kind == kind && l.refId == refId);
    final inCart = index != -1;
    final zero = flagZeroPrice && price <= 0;
    final notifier = ref.read(cartProvider.notifier);
    final priceText = zero
        ? 'Belum ada harga (Rp 0)'
        : priceUnit == null
            ? formatRupiah(price)
            : '${formatRupiah(price)}/$priceUnit';

    final content = Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.textInk)),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(style: const TextStyle(fontSize: 12, color: AppColors.textMuted), children: [
                TextSpan(
                  text: priceText,
                  style: zero ? const TextStyle(color: AppColors.amberInk, fontWeight: FontWeight.w600) : null,
                ),
                if (!soldOut && detail.isNotEmpty) TextSpan(text: ' • $detail'),
              ]),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        if (soldOut)
          Container(
            key: Key('pick-habis-$refId'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: AppColors.dangerSurface, borderRadius: BorderRadius.circular(6)),
            child: const Text('Habis',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.dangerInk)),
          )
        else if (inCart)
          _Stepper(
            refId: refId,
            qty: cart.lines[index].qty,
            onMinus: () => cart.lines[index].qty <= 1
                ? notifier.removeAt(index)
                : notifier.setQty(index, cart.lines[index].qty - 1),
            onPlus: () => notifier.setQty(index, cart.lines[index].qty + 1),
          )
        else
          IconButton.outlined(
            key: Key('pick-add-$refId'),
            tooltip: 'Tambah ke keranjang',
            onPressed: onAdd,
            icon: const Icon(Icons.add, size: 20, color: AppColors.tealDeep),
          ),
      ]),
    );

    return Material(
      color: inCart ? AppColors.mist.withValues(alpha: 0.55) : Colors.white,
      child: Opacity(
        opacity: soldOut ? 0.55 : 1,
        child: InkWell(
          key: rowKey,
          // Stok habis tidak bisa dipilih (checkout-nya pasti gagal); yang sudah di keranjang diatur lewat jumlah.
          onTap: soldOut || inCart ? null : onAdd,
          child: content,
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.refId, required this.qty, required this.onMinus, required this.onPlus});
  final String refId;
  final num qty;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 34,
      decoration: BoxDecoration(color: AppColors.mist, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          key: Key('pick-minus-$refId'),
          tooltip: qty <= 1 ? 'Hapus dari keranjang' : 'Kurangi',
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          color: AppColors.tealDeep,
          icon: Icon(qty <= 1 ? Icons.delete_outline : Icons.remove),
          onPressed: onMinus,
        ),
        Text(_n(qty), style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textInk)),
        IconButton(
          key: Key('pick-plus-$refId'),
          tooltip: 'Tambah',
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          color: AppColors.tealDeep,
          icon: const Icon(Icons.add),
          onPressed: onPlus,
        ),
      ]),
    );
  }
}

/// Bilah bawah: jumlah barang + total keranjang, "Selesai" menutup lembar.
class _PickerBar extends StatelessWidget {
  const _PickerBar({required this.cart});
  final Cart cart;

  @override
  Widget build(BuildContext context) {
    final count = cart.lines.length;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(color: AppColors.teal800, borderRadius: BorderRadius.circular(AppRadius.md + 2)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(count == 0 ? 'Keranjang masih kosong' : '$count barang di keranjang',
                style: const TextStyle(fontSize: 11.5, color: AppColors.tealPale)),
            Text(formatRupiah(computeCartTotals(cart).subtotal),
                key: const Key('picker-total'),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
          ]),
        ),
        FilledButton(
          key: const Key('picker-done'),
          style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.teal800),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Selesai'),
        ),
      ]),
    );
  }
}
