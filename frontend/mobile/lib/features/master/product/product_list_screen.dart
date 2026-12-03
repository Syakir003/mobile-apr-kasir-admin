import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/widgets/app_refresh.dart';
import '../../../core/widgets/app_skeleton.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/notice_panel.dart';
import '../../../data/models/app_user.dart';
import '../../../data/models/product.dart';
import '../master_providers.dart';
import 'product_card.dart';
import 'product_filters.dart';
import 'product_guide_card.dart';

/// Daftar Produk AC. Isi dan fungsinya sama dengan halaman master/produk di web (status, merek, pencarian, halaman,
/// pasangan Outdoor, tarif, Tambah/Edit/Nonaktifkan, panduan), tetapi bentuknya ringkas untuk HP (keputusan Dennis
/// 2026-12-03, "usulan A"): panduan dibuka dari tautan "Cara kerja" di app bar, cari lalu status + merek + jumlah
/// sebaris, kartu ringkas ([ProductCard]), dan Tambah Produk sebagai FAB.
/// Admin dan gudang memakai layar yang sama (keputusan 2026-12-03). Aturan penyaringannya ada di [buildProductPage].
class ProductListScreen extends ConsumerStatefulWidget {
  const ProductListScreen({super.key});

  @override
  ConsumerState<ProductListScreen> createState() => _ProductListScreenState();
}

class _ProductListScreenState extends ConsumerState<ProductListScreen> {
  final _search = TextEditingController();
  var _status = ProductStatusFilter.aktif;
  String? _brand;
  var _page = 1;
  String? _expandedId;

  @override
  void initState() {
    super.initState();
    // Selalu ambil ulang saat layar dibuka (daftar di provider di-cache seumur sesi).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(productListProvider);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool get _canManage {
    final role = ref.watch(currentUserProvider).valueOrNull?.role;
    return role == UserRole.admin || role == UserRole.gudang;
  }

  void _openDetail(Product p) {
    context.push('/products/${p.id}');
  }

  void _openEdit(Product p) => context.push('/products/${p.id}/edit', extra: p);

  Future<void> _toggleActive(Product p, List<Product> shown) async {
    final willActivate = !p.active;
    final warning = willActivate ? null : buildDeactivateWarning(p, shown);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${willActivate ? 'Aktifkan kembali' : 'Nonaktifkan'} “${p.name}”?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              willActivate
                  ? 'Item ini bakal muncul lagi di POS/pemilihan setelah diaktifkan.'
                  : 'Item yang dinonaktifkan gak akan muncul lagi di POS/pemilihan, tapi riwayat transaksinya tetap '
                      'aman dan bisa diaktifkan lagi kapan aja lewat filter status.',
            ),
            if (warning != null) ...[
              const SizedBox(height: 12),
              NoticePanel(text: warning, tone: NoticeTone.warning),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Batal')),
          FilledButton(
            style: willActivate ? null : FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(willActivate ? 'Ya, Aktifkan' : 'Ya, Nonaktifkan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(editItemCallerProvider)('/products/${p.id}', {'active': willActivate});
      ref.invalidate(productListProvider);
      messenger.showSnackBar(SnackBar(content: Text(p.active ? 'Produk dinonaktifkan.' : 'Produk diaktifkan kembali.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorMessage(e)), backgroundColor: AppColors.danger));
    }
  }

  /// Mengganti status, pencarian, atau merek selalu kembali ke halaman 1 (seperti web).
  void _reset({ProductStatusFilter? status, String? brand, bool clearBrand = false}) {
    setState(() {
      if (status != null) _status = status;
      if (brand != null) _brand = brand;
      if (clearBrand) _brand = null;
      _page = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(productListProvider);
    // valueOrNull (bukan value, yang melempar saat galat): data lama tetap tampil selama dimuat ulang.
    final all = async.valueOrNull;
    final canManage = _canManage;

    final shown = all == null ? const <Product>[] : [for (final p in all) if (_status.accepts(p)) p];
    final brands = productBrands(shown);
    final brand = brands.contains(_brand) ? _brand : null;
    final page = all == null
        ? null
        : buildProductPage(all: all, status: _status, query: _search.text, brand: brand, page: _page);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Produk AC'),
        actions: [
          TextButton.icon(
            key: const Key('produk-panduan'),
            onPressed: () => showProductGuide(context),
            icon: const Icon(Icons.info_outline, size: 18),
            label: const Text('Cara kerja'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              key: const Key('produk-tambah'),
              onPressed: () => context.push('/products/new'),
              icon: const Icon(Icons.add),
              label: const Text('Tambah Produk'),
            )
          : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: AppRefresh(
            onRefresh: () async {
              ref.invalidate(productListProvider);
              await ref.read(productListProvider.future);
            },
            child: ListView(
            // Ruang bawah supaya kartu terakhir dan halaman tidak tertutup FAB.
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              TextField(
                key: const Key('produk-search'),
                controller: _search,
                onChanged: (_) => _reset(),
                decoration: InputDecoration(
                  hintText: 'Cari nama, SKU, merek, atau model...',
                  hintStyle: const TextStyle(fontSize: 14, color: AppColors.textMuted),
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Hapus pencarian',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () {
                            _search.clear();
                            _reset();
                          },
                        ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    width: 118,
                    child: _SelectBox<ProductStatusFilter>(
                      fieldKey: const Key('produk-status'),
                      value: _status,
                      items: {for (final s in ProductStatusFilter.values) s: s.label},
                      onChanged: (s) => _reset(status: s),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: _SelectBox<String?>(
                          fieldKey: const Key('produk-merek'),
                          value: brand,
                          items: {null: 'Semua merek', for (final b in brands) b: b},
                          onChanged: (b) => b == null ? _reset(clearBrand: true) : _reset(brand: b),
                        ),
                      ),
                    ),
                  ),
                  if (page != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${page.total} produk',
                      key: const Key('produk-jumlah'),
                      style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              ..._content(async, page, shown, canManage),
            ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(AsyncValue<List<Product>> async, ProductPage? page, List<Product> shown, bool canManage) {
    if (page == null) {
      if (async.hasError) {
        return [
          AppErrorState(
            error: async.error!,
            title: 'Gagal memuat data produk',
            onRetry: () => ref.invalidate(productListProvider),
          ),
        ];
      }
      return const [AppSkeletonList(shrinkWrap: true, count: 4, padding: EdgeInsets.zero)];
    }
    if (page.noProducts) {
      return const [
        Text(
          'Belum ada produk. Klik “Tambah Produk” untuk mulai isi katalog.',
          style: TextStyle(fontSize: 14, color: AppColors.textMuted),
        ),
      ];
    }
    if (page.total == 0) {
      return const [
        Text(
          'Tidak ada produk yang cocok dengan pencarian.',
          style: TextStyle(fontSize: 14, color: AppColors.textMuted),
        ),
      ];
    }
    return [
      for (final row in page.rows)
        ProductCard(
          key: ValueKey(row.product.id),
          row: row,
          expanded: _expandedId == row.product.id,
          canManage: canManage,
          onToggleOutdoor: () => setState(() => _expandedId = _expandedId == row.product.id ? null : row.product.id),
          onOpen: _openDetail,
          onEdit: _openEdit,
          onToggleActive: (p) => _toggleActive(p, shown),
        ),
      const SizedBox(height: 4),
      _PaginationFooter(
        page: page.page,
        totalPages: page.totalPages,
        total: page.total,
        onPage: (p) => setState(() => _page = p),
      ),
    ];
  }
}

class _PaginationFooter extends StatelessWidget {
  const _PaginationFooter({
    required this.page,
    required this.totalPages,
    required this.total,
    required this.onPage,
  });

  final int page;
  final int totalPages;
  final int total;
  final void Function(int) onPage;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            'Halaman $page dari $totalPages ($total produk)',
            style: const TextStyle(fontSize: 14, color: AppColors.textMuted),
          ),
        ),
        IconButton.outlined(
          key: const Key('produk-prev'),
          tooltip: 'Halaman sebelumnya',
          icon: const Icon(Icons.chevron_left),
          onPressed: page <= 1 ? null : () => onPage(page - 1),
        ),
        const SizedBox(width: 8),
        IconButton.outlined(
          key: const Key('produk-next'),
          tooltip: 'Halaman berikutnya',
          icon: const Icon(Icons.chevron_right),
          onPressed: page >= totalPages ? null : () => onPage(page + 1),
        ),
      ],
    );
  }
}

/// Pilihan bergaya kolom isian (padanan Select di web). Terkendali penuh lewat [value].
class _SelectBox<T> extends StatelessWidget {
  const _SelectBox({required this.fieldKey, required this.value, required this.items, required this.onChanged});

  final Key fieldKey;
  final T value;
  final Map<T, String> items;
  final void Function(T) onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.hairline),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          key: fieldKey,
          value: value,
          isExpanded: true,
          icon: const Icon(Icons.expand_more, size: 20),
          style: const TextStyle(fontSize: 14, color: AppColors.textInk, fontFamily: AppFonts.body),
          items: [
            for (final e in items.entries) DropdownMenuItem<T>(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) => onChanged(v as T),
        ),
      ),
    );
  }
}
