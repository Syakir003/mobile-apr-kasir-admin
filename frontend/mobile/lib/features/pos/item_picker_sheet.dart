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

/// Bottom sheet pemilihan item untuk keranjang POS, dibuka dari `pos_screen.dart`.
///
/// Tampilan sesuai mockup yang disetujui Dennis (2026-12-10): lembar TIDAK tertutup tiap kali memilih, barang yang sudah
/// di keranjang berlatar hijau muda dengan pengatur jumlah, stok habis pudar, harga Rp 0 bertanda kuning, bilah bawah
/// jumlah + total.
///
/// Isi & cara kerjanya SAMA dengan panel "Cari & Tambah Item" kasir web (`pos/page.tsx`):
/// - Produk AC: satu baris per paket Split (Indoor + Outdoor sekaligus, harga paket) + produk tanpa pasangan.
/// - Indoor / Outdoor: unit satuan; unit dari paket harganya diisi kasir (atau Harga Satuan bila ada).
/// - Sparepart mode Utuh + Eceran tampil dua baris; stok = stok fisik - dipesan teknisi.
/// - Harga mengikuti tipe pembeli; Jasa hanya untuk Ritel.
class ItemPickerSheet extends ConsumerStatefulWidget {
  const ItemPickerSheet({super.key});

  @override
  ConsumerState<ItemPickerSheet> createState() => _ItemPickerSheetState();
}

class _ItemPickerSheetState extends ConsumerState<ItemPickerSheet> {
  final _query = TextEditingController();
  List<String> _words = const [];

  /// Pesan bentrok (mis. produk sudah ada sebagai Split). Ditampilkan di lembar ini karena SnackBar tertutup lembarnya.
  String? _error;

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

  void _run(String? Function() add) {
    final err = add();
    setState(() => _error = err);
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final products = ref.watch(productListProvider);
    final spareparts = ref.watch(sparepartListProvider);
    final services = ref.watch(serviceListProvider);
    final notifier = ref.read(cartProvider.notifier);
    final tier = cart.tier;
    final nonRetail = cart.nonRetail;

    _ProductGroups groups(List<Product> all) => _ProductGroups.of(all, _matches);

    final tabs = <({String label, Widget view})>[
      (
        label: 'Produk AC',
        view: _AsyncList<Product>(
          async: products,
          errorTitle: 'Gagal memuat produk',
          emptyText: 'Tidak ada produk.',
          rows: (all) {
            final g = groups(all);
            return [
              for (final p in g.splitIndoors) _splitRow(p, g, cart, tier),
              for (final p in g.standalone) _unitRow(p, null, cart, tier),
            ];
          },
        ),
      ),
      (
        label: 'Indoor',
        view: _AsyncList<Product>(
          async: products,
          errorTitle: 'Gagal memuat produk',
          emptyText: 'Tidak ada unit Indoor.',
          rows: (all) {
            final g = groups(all);
            return [
              for (final p in g.indoors)
                _unitRow(p, p.pairedProductId != null ? (p.pairedProductName ?? 'Outdoor') : null, cart, tier),
            ];
          },
        ),
      ),
      (
        label: 'Outdoor',
        view: _AsyncList<Product>(
          async: products,
          errorTitle: 'Gagal memuat produk',
          emptyText: 'Tidak ada unit Outdoor.',
          rows: (all) {
            final g = groups(all);
            return [for (final p in g.outdoors) _unitRow(p, g.indoorByOutdoorId[p.id]?.name, cart, tier)];
          },
        ),
      ),
      (
        label: 'Sparepart',
        view: _AsyncList<Sparepart>(
          async: spareparts,
          errorTitle: 'Gagal memuat sparepart',
          emptyText: 'Tidak ada sparepart.',
          rows: (all) => [
            for (final s in all.where((s) => s.active && _matches('${s.name} ${s.sku} ${s.category}')))
              ..._sparepartRows(s, cart, tier),
          ],
        ),
      ),
      // Jasa hanya untuk Ritel: Installer/Reseller hanya membeli AC dan Sparepart.
      if (!nonRetail)
        (
          label: 'Jasa',
          view: _AsyncList<ServiceItem>(
            async: services,
            errorTitle: 'Gagal memuat jasa',
            emptyText: 'Tidak ada jasa.',
            rows: (all) => [
              for (final s in all.where((s) => s.active && _matches('${s.name} ${s.category}')))
                _PickRow(
                  rowKey: Key('service-${s.id}'),
                  addKey: 'pick-add-${s.id}',
                  name: s.name,
                  priceText: formatRupiah(s.basePrice),
                  detail: s.category,
                  cartIndex: _indexOf(cart, (l) => l.kind == CartItemKind.service && l.refId == s.id),
                  onAdd: () => _run(() => notifier.addLine(CartLine(
                      kind: CartItemKind.service,
                      refId: s.id,
                      name: s.name,
                      unit: 'jasa',
                      unitPrice: s.basePrice,
                      qty: 1))),
                ),
            ],
          ),
        ),
    ];

    return DefaultTabController(
      key: ValueKey('picker-tabs-${tabs.length}'),
      length: tabs.length,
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
                  Expanded(
                    child: Text(nonRetail ? 'Tambah Barang • harga ${kTierLabels[tier]}' : 'Tambah Barang',
                        style: const TextStyle(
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
                  // Kotak cari memakai hint, bukan label melayang: labelnya menyusut jadi 12px begitu diketik.
                  decoration: const InputDecoration(
                    hintText: 'Cari nama, merek, atau model...',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() =>
                      _words = v.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList()),
                ),
              ),
              if (_error != null) _ErrorBanner(text: _error!, onClose: () => setState(() => _error = null)),
              TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [for (final t in tabs) Tab(text: t.label)],
              ),
              Expanded(child: TabBarView(children: [for (final t in tabs) t.view])),
              _PickerBar(cart: cart),
            ],
          ),
        ),
      ),
    );
  }

  int _indexOf(Cart cart, bool Function(CartLine) test) => cart.lines.indexWhere(test);

  /// Paket Split: satu baris = Indoor + Outdoor, harga paket. Salah satu unit habis/nonaktif = tidak bisa dipilih.
  Widget _splitRow(Product p, _ProductGroups g, Cart cart, String tier) {
    final outdoor = g.byId[p.pairedProductId];
    final outdoorName = outdoor?.name ?? p.pairedProductName ?? 'Outdoor';
    final outStock = outdoor?.stock ?? 0;
    final ready = p.stock < outStock ? p.stock : outStock;
    final habis = [if (p.stock <= 0) 'Indoor', if (outStock <= 0) 'Outdoor'];
    final price = productTierPrice(p, tier);
    final notifier = ref.read(cartProvider.notifier);
    return _PickRow(
      rowKey: Key('split-${p.id}'),
      addKey: 'pick-add-split-${p.id}',
      name: outdoorName == p.name ? p.name : '${p.name} + $outdoorName',
      priceText: price == null ? 'Harga ${kTierLabels[tier]} belum diisi' : _priceText(price),
      priceWarn: price == null || price <= 0,
      detail: 'Paket siap ${ready < 0 ? 0 : ready} • Indoor ${p.stock} • Outdoor $outStock',
      tag: 'Split',
      disabledLabel: outdoor == null
          ? 'Outdoor nonaktif'
          : habis.isNotEmpty
              ? '${habis.join(' & ')} habis'
              : null,
      cartIndex: _indexOf(cart, (l) => l.isSplit && l.pairRole == 'indoor' && l.refId == p.id),
      onAdd: () => _run(() => notifier.addSplit(p, outdoor!)),
    );
  }

  /// Satu unit. [pairName] terisi = unit dari paket (Indoor/Outdoor saja), harganya diisi kasir.
  Widget _unitRow(Product p, String? pairName, Cart cart, String tier) {
    final notifier = ref.read(cartProvider.notifier);
    final soldOut = p.stock <= 0;
    if (pairName != null) {
      final start = singleUnitPrice(p, tier);
      return _PickRow(
        rowKey: Key('unit-${p.id}'),
        addKey: 'pick-add-unit-${p.id}',
        name: p.name,
        priceText: start == null ? 'Harga diisi manual' : '${_priceText(start)} (Harga Satuan)',
        priceWarn: start == null,
        detail: 'stok ${p.stock} • pasangan: $pairName',
        tag: p.acRole == 'outdoor' ? 'Outdoor saja' : 'Indoor saja',
        disabledLabel: soldOut ? 'Habis' : null,
        cartIndex: _indexOf(cart, (l) => l.kind == CartItemKind.product && l.refId == p.id && l.singleUnit),
        onAdd: () => _run(() => notifier.addSingleUnit(p)),
      );
    }
    final price = productTierPrice(p, tier);
    return _PickRow(
      rowKey: Key('product-${p.id}'),
      addKey: 'pick-add-${p.id}',
      name: p.name,
      priceText: price == null ? 'Harga ${kTierLabels[tier]} belum diisi' : _priceText(price),
      priceWarn: price == null || price <= 0,
      detail: 'stok ${p.stock}${p.brand.isNotEmpty ? ' • ${p.brand}' : ''}',
      disabledLabel: soldOut ? 'Habis' : null,
      cartIndex: _indexOf(
          cart, (l) => l.kind == CartItemKind.product && l.refId == p.id && !l.isSplit && !l.singleUnit),
      onAdd: () => _run(() => notifier.addProduct(p)),
    );
  }

  /// Sparepart: dua baris (Utuh & Eceran) untuk mode konversi/gabungan, satu baris untuk lainnya. Tanpa harga tipe
  /// pembeli tidak bisa dijual (server menolak).
  List<Widget> _sparepartRows(Sparepart s, Cart cart, String tier) {
    final notifier = ref.read(cartProvider.notifier);
    final available = sparepartAvailable(s);
    final reservedNote = s.reserved > 0 ? ' • ${_n(s.reserved)} dipesan teknisi' : '';
    String? noPrice(int? price) => price == null ? 'Harga ${kTierLabels[tier]} belum diisi' : null;

    if (!sparepartHasPackSale(s)) {
      final price = sparepartTierPrice(s, null, tier);
      return [
        _PickRow(
          rowKey: Key('sparepart-${s.id}'),
          addKey: 'pick-add-${s.id}',
          name: s.name,
          priceText: price == null ? noPrice(price)! : '${_priceText(price)}/${s.unit}',
          priceWarn: price == null || price <= 0,
          detail: 'stok ${_n(available)} ${s.unit}$reservedNote'.trim(),
          disabledLabel: available <= 0 ? 'Habis' : (price == null ? 'Tanpa harga' : null),
          cartIndex: _indexOf(cart, (l) => l.kind == CartItemKind.sparepart && l.refId == s.id && l.saleKind == null),
          onAdd: () => _run(() => notifier.addSparepart(s)),
        ),
      ];
    }
    final packSize = s.packSize ?? 1;
    final utuh = sparepartTierPrice(s, 'utuh', tier);
    final eceran = sparepartTierPrice(s, 'eceran', tier);
    return [
      _PickRow(
        rowKey: Key('sparepart-${s.id}-utuh'),
        addKey: 'pick-add-${s.id}-utuh',
        name: s.name,
        tag: 'Utuh',
        priceText: utuh == null ? noPrice(utuh)! : '${_priceText(utuh)}/${s.packUnit}',
        priceWarn: utuh == null || utuh <= 0,
        detail: 'isi ${_n(packSize)} ${s.unit} • stok ${_n(available)} ${s.unit}$reservedNote',
        disabledLabel: available < packSize ? 'Habis' : (utuh == null ? 'Tanpa harga' : null),
        cartIndex: _indexOf(cart, (l) => l.kind == CartItemKind.sparepart && l.refId == s.id && l.saleKind == 'utuh'),
        onAdd: () => _run(() => notifier.addSparepart(s, saleKind: 'utuh')),
      ),
      _PickRow(
        rowKey: Key('sparepart-${s.id}-eceran'),
        addKey: 'pick-add-${s.id}-eceran',
        name: s.name,
        tag: 'Eceran',
        priceText: eceran == null ? noPrice(eceran)! : '${_priceText(eceran)}/${s.unit}',
        priceWarn: eceran == null || eceran <= 0,
        detail: 'stok ${_n(available)} ${s.unit}$reservedNote',
        disabledLabel: available <= 0 ? 'Habis' : (eceran == null ? 'Tanpa harga' : null),
        cartIndex:
            _indexOf(cart, (l) => l.kind == CartItemKind.sparepart && l.refId == s.id && l.saleKind == 'eceran'),
        onAdd: () => _run(() => notifier.addSparepart(s, saleKind: 'eceran')),
      ),
    ];
  }
}

String _priceText(int price) => price <= 0 ? 'Belum ada harga (Rp 0)' : formatRupiah(price);

String _n(num v) => (v == v.roundToDouble() ? v.toInt().toString() : v.toString()).replaceAll('.', ',');

/// Pengelompokan produk aktif seperti kasir web: paket Split, unit Indoor, unit Outdoor, dan produk lain.
class _ProductGroups {
  _ProductGroups._(this.byId, this.indoorByOutdoorId, this.splitIndoors, this.indoors, this.outdoors, this.standalone);

  factory _ProductGroups.of(List<Product> all, bool Function(String) matches) {
    final active = all.where((p) => p.active).toList();
    final byId = {for (final p in active) p.id: p};
    // Outdoor sebuah paket -> Indoor yang memasangkannya.
    final indoorByOutdoorId = {
      for (final p in active)
        if (p.pairedProductId != null) p.pairedProductId!: p,
    };
    bool hit(Product p) => matches('${p.name} ${p.brand} ${p.type} ${p.sku ?? ''}');
    final shown = active.where(hit).toList();
    return _ProductGroups._(
      byId,
      indoorByOutdoorId,
      [
        for (final p in active)
          if (p.pairedProductId != null &&
              (hit(p) || (byId[p.pairedProductId] != null && hit(byId[p.pairedProductId]!)) ||
                  matches(p.pairedProductName ?? '')))
            p,
      ],
      [for (final p in shown) if (p.acRole == 'indoor' || (p.pairedProductId != null && p.acRole == null)) p],
      [for (final p in shown) if (p.acRole == 'outdoor' || (indoorByOutdoorId.containsKey(p.id) && p.acRole == null)) p],
      // Produk tanpa pasangan (unit Indoor/Outdoor saja yang berdiri sendiri, atau produk lama tanpa peran).
      [for (final p in shown) if (p.pairedProductId == null && !indoorByOutdoorId.containsKey(p.id)) p],
    );
  }

  final Map<String, Product> byId;
  final Map<String, Product> indoorByOutdoorId;
  final List<Product> splitIndoors;
  final List<Product> indoors;
  final List<Product> outdoors;
  final List<Product> standalone;
}

class _AsyncList<T> extends StatelessWidget {
  const _AsyncList({required this.async, required this.errorTitle, required this.emptyText, required this.rows});

  final AsyncValue<List<T>> async;
  final String errorTitle;
  final String emptyText;
  final List<Widget> Function(List<T>) rows;

  @override
  Widget build(BuildContext context) {
    return async.when(
      data: (list) {
        final shown = rows(list);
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
                  shown[i],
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

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.text, required this.onClose});
  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('picker-error'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(color: AppColors.dangerSurface, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Row(children: [
        Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, color: AppColors.dangerInk))),
        IconButton(
          tooltip: 'Tutup pesan',
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          color: AppColors.dangerInk,
          icon: const Icon(Icons.close),
          onPressed: onClose,
        ),
      ]),
    );
  }
}

/// Satu barang: ketuk baris atau + untuk menambah; yang sudah di keranjang menampilkan pengatur jumlah.
class _PickRow extends ConsumerWidget {
  const _PickRow({
    required this.rowKey,
    required this.addKey,
    required this.name,
    required this.priceText,
    required this.detail,
    required this.cartIndex,
    required this.onAdd,
    this.priceWarn = false,
    this.tag,
    this.disabledLabel,
  });

  final Key rowKey;

  /// Akhiran kunci tombol (`pick-add-…`, `pick-plus-…`, `pick-minus-…`, `pick-habis-…`).
  final String addKey;
  final String name;
  final String priceText;
  final String detail;

  /// Posisi baris di keranjang; -1 = belum di keranjang.
  final int cartIndex;
  final VoidCallback onAdd;

  /// Harga 0 / belum diisi diberi tanda kuning (tetap boleh, keputusan 2026-12-10).
  final bool priceWarn;

  /// Label kecil di samping nama (Split, Indoor saja, Utuh, ...).
  final String? tag;

  /// Terisi = tidak bisa dipilih (Habis, Outdoor nonaktif, Tanpa harga).
  final String? disabledLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final inCart = cartIndex != -1 && cartIndex < cart.lines.length;
    final disabled = disabledLabel != null && !inCart;
    final notifier = ref.read(cartProvider.notifier);
    final suffix = addKey.replaceFirst('pick-add-', '');

    final content = Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(TextSpan(children: [
              TextSpan(text: name),
              if (tag != null)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Container(
                    margin: const EdgeInsets.only(left: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration:
                        BoxDecoration(color: AppColors.slate100, borderRadius: BorderRadius.circular(AppRadius.pill)),
                    child: Text(tag!,
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppColors.slate600)),
                  ),
                ),
            ]), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.textInk)),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(style: const TextStyle(fontSize: 12, color: AppColors.textMuted), children: [
                TextSpan(
                  text: priceText,
                  style: priceWarn ? const TextStyle(color: AppColors.amberInk, fontWeight: FontWeight.w600) : null,
                ),
                if (detail.isNotEmpty) TextSpan(text: ' • $detail'),
              ]),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        if (inCart)
          _Stepper(
            suffix: suffix,
            qty: cart.lines[cartIndex].qty,
            onMinus: () => cart.lines[cartIndex].qty <= 1
                ? notifier.removeAt(cartIndex)
                : notifier.setQty(cartIndex, cart.lines[cartIndex].qty - 1),
            onPlus: () => notifier.setQty(cartIndex, cart.lines[cartIndex].qty + 1),
          )
        else if (disabled)
          Container(
            key: Key('pick-habis-$suffix'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: AppColors.dangerSurface, borderRadius: BorderRadius.circular(6)),
            child: Text(disabledLabel!,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.dangerInk)),
          )
        else
          IconButton.outlined(
            key: Key(addKey),
            tooltip: 'Tambah ke keranjang',
            onPressed: onAdd,
            icon: const Icon(Icons.add, size: 20, color: AppColors.tealDeep),
          ),
      ]),
    );

    return Material(
      color: inCart ? AppColors.mist.withValues(alpha: 0.55) : Colors.white,
      child: Opacity(
        opacity: disabled ? 0.55 : 1,
        child: InkWell(
          key: rowKey,
          // Yang tidak bisa dipilih tidak bereaksi; yang sudah di keranjang diatur lewat jumlah.
          onTap: disabled || inCart ? null : onAdd,
          child: content,
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.suffix, required this.qty, required this.onMinus, required this.onPlus});
  final String suffix;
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
          key: Key('pick-minus-$suffix'),
          tooltip: qty <= 1 ? 'Hapus dari keranjang' : 'Kurangi',
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          color: AppColors.tealDeep,
          icon: Icon(qty <= 1 ? Icons.delete_outline : Icons.remove),
          onPressed: onMinus,
        ),
        Text(_n(qty), style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textInk)),
        IconButton(
          key: Key('pick-plus-$suffix'),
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
