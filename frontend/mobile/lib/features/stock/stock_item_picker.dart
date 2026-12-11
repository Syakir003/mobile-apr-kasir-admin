import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'stock_providers.dart';

/// Label Indoor/Outdoor produk AC dari data sistem (`acRole`), bukan dari nama: Indoor dan Outdoor bermodel sama
/// bisa bernama persis sama. Null untuk produk tanpa pasangan dan sparepart.
String? acRoleLabel(StockRow row) => switch (row.acRole) {
      'indoor' => 'Indoor',
      'outdoor' => 'Outdoor',
      _ => null,
    };

String _num(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// Keterangan stok di daftar: produk "stok N unit", sparepart "stok N", gulungan "per gulungan".
String stockItemTrailing(StockRow row) {
  if (row.batchTracked) return 'per gulungan';
  return row.kind == 'product' ? 'stok ${_num(row.stock)} unit' : 'stok ${_num(row.stock)}';
}

/// Teks kolom setelah barang dipilih, mis. "Daikin FVC85AV14 3 PK · Outdoor · stok 4 unit".
String stockItemSummary(StockRow row) =>
    [row.name, if (acRoleLabel(row) != null) acRoleLabel(row)!, stockItemTrailing(row)].join(' · ');

/// Kolom pemilih barang Stock Opname: diketuk membuka [StockItemPickerSheet] (cari nama) sebagai pengganti dropdown
/// yang harus digulir. Padanan daftar + kolom cari di halaman Opname web.
class StockItemPickerField extends StatelessWidget {
  const StockItemPickerField({
    super.key,
    required this.items,
    required this.selected,
    required this.title,
    required this.hint,
    required this.onSelected,
    this.enabled = true,
  });

  final List<StockRow> items;
  final StockRow? selected;

  /// Judul lembar, mis. "Pilih Sparepart".
  final String title;
  final String hint;
  final ValueChanged<StockRow> onSelected;
  final bool enabled;

  Future<void> _open(BuildContext context) async {
    final picked = await showModalBottomSheet<StockRow>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => StockItemPickerSheet(title: title, items: items),
    );
    if (picked != null) onSelected(picked);
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? () => _open(context) : null,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InputDecorator(
        decoration: InputDecoration(
          hintText: hint,
          enabled: enabled,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: const Icon(Icons.expand_more),
        ),
        isEmpty: selected == null,
        child: selected == null
            ? null
            : Text(stockItemSummary(selected!), maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

/// Lembar Pilih Barang: kolom cari (nama, seperti web) + daftar urut nama. Ketuk baris = pilih dan tutup.
class StockItemPickerSheet extends StatefulWidget {
  const StockItemPickerSheet({super.key, required this.title, required this.items});

  final String title;
  final List<StockRow> items;

  @override
  State<StockItemPickerSheet> createState() => _StockItemPickerSheetState();
}

class _StockItemPickerSheetState extends State<StockItemPickerSheet> {
  final _query = TextEditingController();
  String _filter = '';

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sorted = [...widget.items]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final shown = _filter.isEmpty ? sorted : sorted.where((r) => r.name.toLowerCase().contains(_filter)).toList();
    return Padding(
      // Lembar naik di atas keyboard supaya kolom cari dan hasilnya tetap terlihat.
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.78,
          child: Column(children: [
            const SizedBox(height: 8),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: AppColors.slate300, borderRadius: BorderRadius.circular(2)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(widget.title,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.slate900)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(
                key: const Key('stock-picker-search'),
                controller: _query,
                autofocus: false,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Cari nama barang',
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  suffixIcon: _filter.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Kosongkan',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(() {
                            _query.clear();
                            _filter = '';
                          }),
                        ),
                ),
                onChanged: (v) => setState(() => _filter = v.trim().toLowerCase()),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('${shown.length} dari ${sorted.length} barang',
                    style: const TextStyle(fontSize: 12, color: AppColors.slate500)),
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('Barang tidak ditemukan.', style: TextStyle(color: AppColors.slate500)),
                      ),
                    )
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final r = shown[i];
                        final role = acRoleLabel(r);
                        return ListTile(
                          key: Key('stock-pick-${r.id}'),
                          title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w500)),
                          subtitle: role == null
                              ? null
                              : Text(role, style: const TextStyle(color: AppColors.slate500, fontSize: 12.5)),
                          trailing: Text(
                            stockItemTrailing(r),
                            style: TextStyle(
                              color: r.batchTracked ? AppColors.slate500 : AppColors.teal700,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onTap: () => Navigator.of(context).pop(r),
                        );
                      },
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
