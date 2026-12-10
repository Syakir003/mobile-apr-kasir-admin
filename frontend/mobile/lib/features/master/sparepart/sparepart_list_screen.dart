import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/widgets/app_refresh.dart';
import '../../../core/widgets/app_skeleton.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../data/models/app_user.dart';
import '../../../data/models/sparepart.dart';
import '../../stock/stock_providers.dart' show StockRow;
import '../master_providers.dart';
import 'sparepart_card.dart';
import 'sparepart_filters.dart';

/// Daftar Sparepart & Material, bentuknya disamakan dengan daftar Produk AC (keputusan Dennis 2026-12-10, dari
/// mockup): cari, status + kategori + jumlah sebaris, kartu [SparepartCard], halaman, dan Tambah sebagai FAB.
/// Admin: ketuk = Ubah; menu titik tiga = Ubah, Stok & Barang Masuk, Nonaktifkan/Aktifkan. Gudang: ketuk = detail
/// stok (Barang Masuk, Koreksi stok), tanpa harga. Aturan penyaringan di [buildSparepartPage].
class SparepartListScreen extends ConsumerStatefulWidget {
  const SparepartListScreen({super.key});

  @override
  ConsumerState<SparepartListScreen> createState() => _SparepartListScreenState();
}

class _SparepartListScreenState extends ConsumerState<SparepartListScreen> {
  final _search = TextEditingController();
  var _status = SparepartStatusFilter.aktif;
  String? _category;
  var _page = 1;

  @override
  void initState() {
    super.initState();
    // Selalu ambil ulang saat layar dibuka: barang dari HP lain (mis. gudang) langsung terlihat.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(sparepartListProvider);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reset({SparepartStatusFilter? status, String? category, bool clearCategory = false}) {
    setState(() {
      if (status != null) _status = status;
      if (category != null) _category = category;
      if (clearCategory) _category = null;
      _page = 1;
    });
  }

  void _openStock(Sparepart s) =>
      context.push('/stok/detail', extra: StockRow(id: s.id, kind: 'sparepart', name: s.name, stock: s.stock));

  void _openEdit(Sparepart s) => context.go('/spareparts/${s.id}/edit', extra: s);

  Future<void> _toggleActive(Sparepart s) async {
    final willActivate = !s.active;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${willActivate ? 'Aktifkan kembali' : 'Nonaktifkan'} “${s.name}”?'),
        content: Text(willActivate
            ? 'Sparepart ini muncul lagi di kasir dan pengajuan material.'
            : 'Sparepart yang dinonaktifkan tidak muncul lagi di kasir dan pengajuan material. Riwayatnya tetap '
                'aman dan bisa diaktifkan lagi lewat filter status.'),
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
      await ref.read(editItemCallerProvider)('/spareparts/${s.id}', {'active': willActivate});
      ref.invalidate(sparepartListProvider);
      messenger.showSnackBar(
          SnackBar(content: Text(willActivate ? 'Sparepart diaktifkan kembali.' : 'Sparepart dinonaktifkan.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorMessage(e)), backgroundColor: AppColors.danger));
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(currentUserProvider).valueOrNull?.role;
    final isAdmin = role == UserRole.admin;
    final isGudang = role == UserRole.gudang;
    final async = ref.watch(sparepartListProvider);
    final all = async.valueOrNull;

    final shown = all == null ? const <Sparepart>[] : [for (final s in all) if (_status.accepts(s)) s];
    final categories = sparepartCategories(shown);
    final category = categories.contains(_category) ? _category : null;
    final page = all == null
        ? null
        : buildSparepartPage(all: all, status: _status, query: _search.text, category: category, page: _page);

    return Scaffold(
      appBar: AppBar(title: const Text('Sparepart & Material')),
      floatingActionButton: isAdmin || isGudang
          ? FloatingActionButton.extended(
              key: const Key('sparepart-tambah'),
              onPressed: () => context.go('/spareparts/new'),
              icon: const Icon(Icons.add),
              label: const Text('Tambah Sparepart'),
            )
          : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: AppRefresh(
            onRefresh: () async {
              ref.invalidate(sparepartListProvider);
              await ref.read(sparepartListProvider.future);
            },
            child: ListView(
              // Ruang bawah supaya kartu terakhir dan halaman tidak tertutup FAB.
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              children: [
                TextField(
                  key: const Key('sparepart-search'),
                  controller: _search,
                  onChanged: (_) => _reset(),
                  decoration: InputDecoration(
                    hintText: 'Cari nama, SKU, atau kategori...',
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
                      child: _SelectBox<SparepartStatusFilter>(
                        fieldKey: const Key('sparepart-status'),
                        value: _status,
                        items: {for (final s in SparepartStatusFilter.values) s: s.label},
                        onChanged: (s) => _reset(status: s),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 200),
                          child: _SelectBox<String?>(
                            fieldKey: const Key('sparepart-kategori'),
                            value: category,
                            items: {null: 'Semua kategori', for (final c in categories) c: c},
                            onChanged: (c) => c == null ? _reset(clearCategory: true) : _reset(category: c),
                          ),
                        ),
                      ),
                    ),
                    if (page != null) ...[
                      const SizedBox(width: 8),
                      Text('${page.total} barang',
                          key: const Key('sparepart-jumlah'),
                          style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                ..._content(async, page, isAdmin: isAdmin, isGudang: isGudang),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(AsyncValue<List<Sparepart>> async, SparepartPage? page,
      {required bool isAdmin, required bool isGudang}) {
    if (page == null) {
      if (async.hasError) {
        return [
          AppErrorState(
            error: async.error!,
            title: 'Gagal memuat data sparepart',
            onRetry: () => ref.invalidate(sparepartListProvider),
          ),
        ];
      }
      return const [AppSkeletonList(shrinkWrap: true, count: 4, padding: EdgeInsets.zero)];
    }
    if (page.noItems || page.total == 0) {
      return [
        Text(
          page.noItems ? 'Belum ada sparepart. Ketuk “Tambah Sparepart” untuk mulai.' : 'Tidak ada sparepart yang cocok.',
          style: const TextStyle(fontSize: 14, color: AppColors.textMuted),
        ),
      ];
    }
    return [
      for (final s in page.items)
        SparepartCard(
          key: ValueKey(s.id),
          item: s,
          showPrices: isAdmin,
          onOpen: isAdmin ? () => _openEdit(s) : isGudang ? () => _openStock(s) : null,
          menu: isAdmin
              ? [
                  SparepartMenuAction(
                      key: Key('sparepart-ubah-${s.id}'), label: 'Ubah', icon: Icons.edit_outlined, onTap: () => _openEdit(s)),
                  SparepartMenuAction(
                      key: Key('sparepart-stok-${s.id}'),
                      label: 'Stok & Barang Masuk',
                      icon: Icons.inventory_2_outlined,
                      onTap: () => _openStock(s)),
                  SparepartMenuAction(
                    key: Key('sparepart-aktif-${s.id}'),
                    label: s.active ? 'Nonaktifkan' : 'Aktifkan kembali',
                    icon: s.active ? Icons.block : Icons.check_circle_outline,
                    color: s.active ? AppColors.danger : null,
                    onTap: () => _toggleActive(s),
                  ),
                ]
              : const [],
        ),
      const SizedBox(height: 4),
      Row(
        children: [
          Expanded(
            child: Text('Halaman ${page.page} dari ${page.totalPages} (${page.total} barang)',
                style: const TextStyle(fontSize: 14, color: AppColors.textMuted)),
          ),
          IconButton.outlined(
            key: const Key('sparepart-prev'),
            tooltip: 'Halaman sebelumnya',
            icon: const Icon(Icons.chevron_left),
            onPressed: page.page <= 1 ? null : () => setState(() => _page = page.page - 1),
          ),
          const SizedBox(width: 8),
          IconButton.outlined(
            key: const Key('sparepart-next'),
            tooltip: 'Halaman berikutnya',
            icon: const Icon(Icons.chevron_right),
            onPressed: page.page >= page.totalPages ? null : () => setState(() => _page = page.page + 1),
          ),
        ],
      ),
    ];
  }
}

/// Pilihan bergaya kolom isian (sama dengan daftar Produk AC).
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
          items: [for (final e in items.entries) DropdownMenuItem<T>(value: e.key, child: Text(e.value))],
          onChanged: (v) => onChanged(v as T),
        ),
      ),
    );
  }
}
