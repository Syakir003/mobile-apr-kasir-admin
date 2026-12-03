import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_message.dart';
import '../../../../core/widgets/app_refresh.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../stock/stock_label_pdf.dart';
import 'product_detail_data.dart';

/// Membuka dialog cetak Android untuk label terpilih. Diganti di tes.
final stockLabelPrinterProvider = Provider<Future<void> Function(List<StockLabel> labels)>((ref) {
  return (labels) => Printing.layoutPdf(onLayout: (_) => buildStockLabelsPdf(labels), name: 'Label-stok');
});

/// Pilih unit satu batch lalu cetak labelnya (padanan stock/batches/[itemCostId]/print-labels di web). Bawaan semua
/// unit tercentang; dibuka dari tombol Cetak satu unit ([initialUnitId]) = hanya unit itu.
class LabelPickScreen extends ConsumerStatefulWidget {
  const LabelPickScreen({super.key, required this.batchId, this.role, this.initialUnitId});

  final String batchId;

  /// indoor | outdoor | null; dicetak besar di atas QR.
  final String? role;
  final String? initialUnitId;

  @override
  ConsumerState<LabelPickScreen> createState() => _LabelPickScreenState();
}

class _LabelPickScreenState extends ConsumerState<LabelPickScreen> {
  /// null = belum diubah pengguna (pakai bawaan).
  Set<String>? _picked;
  bool _printing = false;

  Set<String> _selected(List<LabelUnit> units) =>
      _picked ??
      (widget.initialUnitId != null && units.any((u) => u.id == widget.initialUnitId)
          ? {widget.initialUnitId!}
          : {for (final u in units) u.id});

  Future<void> _print(List<LabelUnit> toPrint) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _printing = true);
    try {
      await ref.read(stockLabelPrinterProvider)([
        for (final u in toPrint)
          StockLabel(code: u.unitCode, qrToken: u.qrToken, name: '', roleText: (widget.role ?? '').toUpperCase()),
      ]);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorMessage(e)), backgroundColor: AppColors.danger));
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(batchLabelUnitsProvider(widget.batchId));
    return Scaffold(
      appBar: AppBar(title: const Text('Cetak Label')),
      body: AppRefresh(
        onRefresh: () async {
          ref.invalidate(batchLabelUnitsProvider(widget.batchId));
          await ref.read(batchLabelUnitsProvider(widget.batchId).future);
        },
        child: async.when(
        loading: () => const AppSkeletonList(),
        error: (e, _) => AppRefreshFill(
          child: AppErrorState(
          error: e,
          title: 'Gagal memuat label unit',
          onRetry: () => ref.invalidate(batchLabelUnitsProvider(widget.batchId)),
        )),
        data: (units) {
          if (units.isEmpty) {
            return const AppRefreshFill(
              child: AppEmptyState(
                icon: Icons.qr_code_2,
                title: 'Batch ini tidak punya unit untuk dicetak labelnya.',
              ),
            );
          }
          final selected = _selected(units);
          final toPrint = [
            for (final u in units)
              if (selected.contains(u.id)) u
          ];
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  children: [
                    const Text(
                      'Label 70 x 50 mm, satu label per unit. Tempel di kardus tiap unit supaya bisa discan saat '
                      'keluar gudang.',
                      style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                    ),
                    const SizedBox(height: 12),
                    if (units.length > 1) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Pilih unit yang dicetak (${toPrint.length} dari ${units.length})',
                              key: const Key('label-jumlah'),
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          TextButton(
                            key: const Key('label-pilih-semua'),
                            onPressed: () => setState(() => _picked = {for (final u in units) u.id}),
                            child: const Text('Pilih semua'),
                          ),
                          TextButton(
                            key: const Key('label-kosongkan'),
                            onPressed: () => setState(() => _picked = {}),
                            child: const Text('Kosongkan'),
                          ),
                        ],
                      ),
                      for (final u in units)
                        CheckboxListTile(
                          key: Key('label-unit-${u.id}'),
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: selected.contains(u.id),
                          onChanged: (_) => setState(() {
                            final next = {...selected};
                            if (!next.remove(u.id)) next.add(u.id);
                            _picked = next;
                          }),
                          title: Text(u.unitCode, style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 13)),
                        ),
                    ] else
                      Text(units.first.unitCode, style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 14)),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const Key('label-cetak'),
                      onPressed: toPrint.isEmpty || _printing ? null : () => _print(toPrint),
                      icon: const Icon(Icons.print_outlined),
                      label: Text(toPrint.length > 1 ? 'Cetak ${toPrint.length} Label' : 'Cetak Label'),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      )),
    );
  }
}
