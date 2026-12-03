import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency.dart';
import '../../../../core/widgets/app_filter_chip.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/status_badge.dart';
import '../../../stock/stock_providers.dart' show stockOverviewProvider;
import '../../master_providers.dart';
import 'cost_sheet.dart';
import 'label_pick_screen.dart';
import 'product_detail_data.dart';
import 'product_stock_in_screen.dart';

/// Halaman detail Produk AC (Langkah 2), padanan master/produk/[id]/product-detail-client.tsx di web: kepala,
/// Per Batch / Per Unit, Barang Masuk (layar sendiri), Isi/Ubah modal (lembar), dan cetak label. Sama untuk admin
/// dan gudang (keputusan Dennis 2026-12-03). Spec: docs/superpowers/specs/2026-12-03-produk-ac-flutter-samakan-web-design.md §9.
class ProductDetailScreen extends ConsumerStatefulWidget {
  const ProductDetailScreen({super.key, required this.productId});

  final String productId;

  @override
  ConsumerState<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends ConsumerState<ProductDetailScreen> {
  bool _perUnit = false;
  String _status = 'di_gudang';
  String _role = 'all';
  String _search = '';
  int _page = 1;

  String get _id => widget.productId;

  /// Muat ulang semua yang menampilkan stok/modal produk ini.
  void _refresh(DetailProduct p) {
    ref.invalidate(detailProductProvider(_id));
    if (p.pairedProductId != null) ref.invalidate(detailProductProvider(p.pairedProductId!));
    ref.invalidate(detailBatchesProvider(_id));
    ref.invalidate(detailUnitsProvider);
    ref.invalidate(productListProvider);
    ref.invalidate(stockOverviewProvider);
  }

  Future<void> _openStockIn(DetailProduct p) async {
    await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => ProductStockInScreen(product: p)));
    if (mounted) _refresh(p);
  }

  void _openLabels(String batchId, String? role, {String? unitId}) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => LabelPickScreen(batchId: batchId, role: role, initialUnitId: unitId),
    ));
  }

  Future<void> _openCost(DetailProduct p, DetailBatch modalBatch) async {
    // Pembanding = harga jual PRODUK pemilik batch, sama dengan Modal Barang web (StockCostService); harga di batch
    // paket tersimpan 0, jadi tidak dipakai.
    final owner = modalBatch.refId == p.id ? p : await ref.read(detailProductProvider(modalBatch.refId).future);
    if (!mounted) return;
    final saved = await showCostSheet(
      context,
      batchId: modalBatch.id,
      productName: modalBatch.unitName,
      buyPrice: modalBatch.buyPrice,
      supplierName: modalBatch.supplierName,
      sellPrice: owner.sellPrice ?? 0,
    );
    if (saved == true && mounted) _refresh(p);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(detailProductProvider(_id));
    final p = async.valueOrNull;
    return Scaffold(
      // Nama produk sudah jadi judul besar di kepala (seperti web), jadi bilah atas tidak mengulangnya.
      appBar: AppBar(title: const Text('Detail Produk AC')),
      body: async.when(
        skipLoadingOnReload: true,
        loading: () => const AppSkeletonList(),
        error: (e, _) => AppErrorState(
          error: e,
          title: 'Gagal memuat data produk',
          onRetry: () => ref.invalidate(detailProductProvider(_id)),
        ),
        data: (p) => RefreshIndicator(
          onRefresh: () async => _refresh(p),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              _Header(product: p),
              const SizedBox(height: 16),
              _stockCard(p),
            ],
          ),
        ),
      ),
      bottomNavigationBar: p == null ? null : _bottomAction(p),
    );
  }

  Widget _bottomAction(DetailProduct p) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.hairline)),
        ),
        child: p.isPackageOutdoor
            ? FilledButton.icon(
                key: const Key('detail-restock-paket'),
                onPressed: () => context.push('/products/${p.packageIndoor!.id}'),
                icon: const Icon(Icons.inventory_2_outlined),
                label: const Text('Restock lewat halaman paket'),
              )
            : FilledButton.icon(
                key: const Key('detail-barang-masuk'),
                onPressed: () => _openStockIn(p),
                icon: const Icon(Icons.add_box_outlined),
                label: Text(p.isPackage ? 'Barang Masuk Paket' : 'Tambah Batch Baru'),
              ),
      ),
    );
  }

  Widget _stockCard(DetailProduct p) {
    final showRole = p.isPackage || p.isPackageOutdoor;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _perUnit ? 'Daftar Unit (per QR)' : 'Batch Aktif',
            style: const TextStyle(fontFamily: AppFonts.display, fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            _perUnit
                ? 'Satu baris = satu unit fisik, lengkap dengan kode unit, supplier, dan tanggal masuknya. Cocok untuk '
                    'mencari atau mencetak satu unit tertentu.'
                : showRole
                    ? 'Stok per unit dari tiap barang masuk. Barang masuk paket tampil sekelompok (Indoor & Outdoor), '
                        'modalnya 1 angka per paket. Tiap unit punya QR sendiri untuk stok gudang.'
                    : 'Daftar batch aktif (stok > 0). Tiap batch punya harga modal sendiri; harga jual seragam, '
                        'diatur lewat Edit produk.',
            style: const TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          Row(children: [
            AppFilterChip(
              key: const Key('detail-per-batch'),
              label: 'Per Batch',
              selected: !_perUnit,
              onTap: () => setState(() => _perUnit = false),
            ),
            const SizedBox(width: 8),
            AppFilterChip(
              key: const Key('detail-per-unit'),
              label: 'Per Unit',
              selected: _perUnit,
              onTap: () => setState(() => _perUnit = true),
            ),
          ]),
          const SizedBox(height: 12),
          if (_perUnit) _units(showRole) else _batches(p),
        ],
      ),
    );
  }

  Widget _batches(DetailProduct p) {
    final async = ref.watch(detailBatchesProvider(_id));
    return async.when(
      skipLoadingOnReload: true,
      loading: () => const AppSkeletonList(shrinkWrap: true, count: 2),
      error: (e, _) => AppErrorState(
        compact: true,
        error: e,
        title: 'Gagal memuat batch',
        onRetry: () => ref.invalidate(detailBatchesProvider(_id)),
      ),
      data: (batches) {
        final groups = groupBatches(batches);
        if (groups.isEmpty) {
          return Text(
            p.isPackageOutdoor
                ? 'Belum ada batch aktif - produk ini belum punya stok.'
                : 'Belum ada batch aktif - produk ini belum punya stok. Ketuk '
                    '${p.isPackage ? 'Barang Masuk Paket' : 'Tambah Batch Baru'} di bawah untuk mulai.',
            key: const Key('detail-batch-kosong'),
            style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
          );
        }
        return Column(children: [for (final g in groups) _groupCard(p, g)]);
      },
    );
  }

  Widget _groupCard(DetailProduct p, List<DetailBatch> group) {
    final first = group.first;
    final isPackageGroup = first.pairGroupId != null;
    final hasIndoor = group.any((b) => b.unitRole == 'indoor');
    // Modal paket menempel di batch Indoor (Outdoor Rp 0).
    final modalBatch = group.firstWhere((b) => b.unitRole == 'indoor', orElse: () => first);
    final modalText = isPackageGroup && !hasIndoor ? '-' : formatModal(modalBatch.buyPrice);
    // Outdoor milik paket tidak punya modal sendiri (aturan tautan web).
    final showModalLink = isPackageGroup ? hasIndoor : !p.isPackageOutdoor;
    return Container(
      key: Key('batch-group-${first.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
      decoration: BoxDecoration(
        color: AppColors.cloud,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${formatDateId(first.createdAt)} • ${(first.supplierName ?? '').trim().isEmpty ? '-' : first.supplierName}',
            style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: 'Modal ',
                    style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
                    children: [
                      TextSpan(
                        text: modalText,
                        style: TextStyle(
                            fontFamily: modalBatch.buyPrice == null || modalText == '-' ? null : AppFonts.mono,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textInk),
                      ),
                      if (isPackageGroup) const TextSpan(text: ' per paket'),
                    ],
                  ),
                  key: Key('batch-modal-${first.id}'),
                ),
              ),
              if (showModalLink)
                TextButton(
                  key: Key('batch-ubah-modal-${first.id}'),
                  onPressed: () => _openCost(p, modalBatch),
                  child: Text(modalBatch.buyPrice == null ? 'Isi modal' : 'Ubah modal'),
                ),
            ],
          ),
          for (final b in group)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                children: [
                  StatusBadge.tone(AppBadgeTone.draft, label: roleLabel(b.unitRole), showDot: false),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(b.unitName,
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                  ),
                  Text('${b.stock.round()} unit',
                      key: Key('batch-stok-${b.id}'),
                      style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textInk)),
                  TextButton.icon(
                    key: Key('batch-label-${b.id}'),
                    onPressed: () => _openLabels(b.id, b.unitRole),
                    icon: const Icon(Icons.qr_code_2, size: 18),
                    label: const Text('Label'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _units(bool showRole) {
    final key = (_id, _status);
    final async = ref.watch(detailUnitsProvider(key));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('unit-cari'),
          decoration: const InputDecoration(
            hintText: 'Cari kode unit atau supplier...',
            prefixIcon: Icon(Icons.search),
            isDense: true,
          ),
          onChanged: (v) => setState(() {
            _search = v;
            _page = 1;
          }),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final e in [...unitStatusLabels.entries, const MapEntry('semua', 'Semua status')]) ...[
              AppFilterChip(
                key: Key('unit-status-${e.key}'),
                label: e.value,
                selected: _status == e.key,
                onTap: () => setState(() {
                  _status = e.key;
                  _page = 1;
                }),
              ),
              const SizedBox(width: 8),
            ],
          ]),
        ),
        if (showRole) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final e
                  in const {'all': 'Indoor + Outdoor', 'indoor': 'Indoor saja', 'outdoor': 'Outdoor saja'}.entries) ...[
                AppFilterChip(
                  key: Key('unit-role-${e.key}'),
                  label: e.value,
                  selected: _role == e.key,
                  onTap: () => setState(() {
                    _role = e.key;
                    _page = 1;
                  }),
                ),
                const SizedBox(width: 8),
              ],
            ]),
          ),
        ],
        const SizedBox(height: 12),
        async.when(
          skipLoadingOnReload: true,
          loading: () => const AppSkeletonList(shrinkWrap: true, count: 3),
          error: (e, _) => AppErrorState(
            compact: true,
            error: e,
            title: 'Gagal memuat daftar unit',
            onRetry: () => ref.invalidate(detailUnitsProvider(key)),
          ),
          data: (units) {
            final filtered = filterUnits(units, search: _search, role: showRole ? _role : 'all');
            if (filtered.isEmpty) {
              return Text(
                _search.trim().isNotEmpty
                    ? 'Tidak ada unit yang cocok dengan pencarian.'
                    : 'Belum ada unit dengan status ini.',
                key: const Key('unit-kosong'),
                style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
              );
            }
            final page = pageOf(filtered, _page);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final u in page.items) _unitRow(u, showRole),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Halaman ${page.page} dari ${page.totalPages} (${filtered.length} unit)',
                        key: const Key('unit-halaman'),
                        style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                      ),
                    ),
                    IconButton(
                      key: const Key('unit-sebelumnya'),
                      tooltip: 'Halaman sebelumnya',
                      onPressed: page.page > 1 ? () => setState(() => _page = page.page - 1) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      key: const Key('unit-berikutnya'),
                      tooltip: 'Halaman berikutnya',
                      onPressed: page.page < page.totalPages ? () => setState(() => _page = page.page + 1) : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _unitRow(DetailUnit u, bool showRole) {
    final tone = switch (u.status) {
      'di_gudang' => AppBadgeTone.success,
      'reserved' => AppBadgeTone.pending,
      _ => AppBadgeTone.draft,
    };
    return Container(
      key: Key('unit-${u.id}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.hairline))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(u.unitCode,
                        style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  StatusBadge.tone(tone, label: unitStatusLabels[u.status] ?? u.status, showDot: false),
                ]),
                if (showRole) ...[
                  const SizedBox(height: 4),
                  Row(children: [
                    StatusBadge.tone(AppBadgeTone.draft, label: roleLabel(u.unitRole), showDot: false),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(u.unitName,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                    ),
                  ]),
                ],
                const SizedBox(height: 2),
                Text(
                  '${(u.supplierName ?? '').trim().isEmpty ? '-' : u.supplierName} • masuk ${formatDateId(u.receivedAt)}',
                  style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          TextButton.icon(
            key: Key('unit-cetak-${u.id}'),
            onPressed: () => _openLabels(u.batchId, u.unitRole, unitId: u.id),
            icon: const Icon(Icons.qr_code_2, size: 18),
            label: const Text('Cetak'),
          ),
        ],
      ),
    );
  }
}

/// Kepala halaman: judul, badge stok dan harga, merek, dan kalimat paket (sama dengan web).
class _Header extends ConsumerWidget {
  const _Header({required this.product});

  final DetailProduct product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = product;
    final outdoor = p.isPackage ? ref.watch(detailProductProvider(p.pairedProductId!)).valueOrNull : null;
    StatusBadge stockBadge(String label, num? stock) => StatusBadge.tone(
          (stock ?? 0) > 0 ? AppBadgeTone.success : AppBadgeTone.pending,
          label: label,
          showDot: false,
        );
    final badges = <Widget>[
      if (p.isPackage) ...[
        stockBadge('Indoor: ${p.stock.round()} unit', p.stock),
        stockBadge('Outdoor: ${outdoor == null ? '...' : '${outdoor.stock.round()} unit'}', outdoor?.stock),
        if (p.sellPrice != null)
          StatusBadge.tone(AppBadgeTone.draft,
              label: 'Harga Paket (Split): ${formatRupiahNum(p.sellPrice!)}', showDot: false),
      ] else ...[
        stockBadge(p.stock > 0 ? '${p.stock.round()} unit' : 'Belum ada stok', p.stock),
        if (p.isPackageOutdoor)
          StatusBadge.tone(AppBadgeTone.draft, label: 'Harga satuan: diisi kasir saat dijual', showDot: false)
        else if (p.sellPrice != null)
          StatusBadge.tone(AppBadgeTone.draft, label: 'Harga Jual: ${formatRupiahNum(p.sellPrice!)}', showDot: false),
        if (p.acRole != null)
          StatusBadge.tone(AppBadgeTone.draft, label: p.acRole == 'indoor' ? 'Indoor' : 'Outdoor', showDot: false),
      ],
    ];
    const muted = TextStyle(fontSize: 13, height: 1.45, color: AppColors.textMuted);
    // Seluruh kalimat bisa diketuk (InkWell), nama produknya digarisbawahi seperti tautan web.
    TextSpan link(String text) => TextSpan(
          text: text,
          style: const TextStyle(
              color: AppColors.tealDeep, fontWeight: FontWeight.w600, decoration: TextDecoration.underline),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          p.title,
          key: const Key('detail-judul'),
          style: const TextStyle(
              fontFamily: AppFonts.display, fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.textInk),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: badges),
        if (p.brand != null) ...[
          const SizedBox(height: 8),
          Text(p.brand!, style: muted),
        ],
        if (p.isPackage && p.pairedProduct != null) ...[
          const SizedBox(height: 6),
          InkWell(
            key: const Key('detail-link-outdoor'),
            onTap: () => context.push('/products/${p.pairedProduct!.id}'),
            child: Text.rich(
              TextSpan(style: muted, children: [
                TextSpan(text: '1 Produk AC = paket Unit Indoor (${p.name}) + Unit Outdoor ('),
                link(p.pairedProduct!.name),
                const TextSpan(text: '). Tiap unit punya stok & QR sendiri.'),
              ]),
            ),
          ),
        ],
        if (p.packageIndoor != null) ...[
          const SizedBox(height: 6),
          InkWell(
            key: const Key('detail-link-paket'),
            onTap: () => context.push('/products/${p.packageIndoor!.id}'),
            child: Text.rich(
              TextSpan(style: muted, children: [
                const TextSpan(text: 'Unit ini Outdoor dari paket '),
                link(p.packageIndoor!.name),
                const TextSpan(
                    text: '. Semua barang masuk (Indoor + Outdoor, termasuk Outdoor susulan) dicatat di halaman '
                        'paket itu.'),
              ]),
            ),
          ),
        ],
      ],
    );
  }
}
