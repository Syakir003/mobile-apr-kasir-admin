import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency.dart';
import '../../../../core/widgets/form_field.dart';
import 'product_detail_data.dart';

/// Lembar Isi/Ubah modal satu batch, padanan dialog Modal Barang web (stock/modal/cost-dialog.tsx), karena Flutter
/// tidak punya halaman Modal Barang (keputusan Dennis 2026-12-03). Mengembalikan true bila tersimpan.
Future<bool?> showCostSheet(
  BuildContext context, {
  required String batchId,
  required String productName,
  required num? buyPrice,
  required String? supplierName,
  required num sellPrice,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => CostSheet(
      batchId: batchId,
      productName: productName,
      buyPrice: buyPrice,
      supplierName: supplierName,
      sellPrice: sellPrice,
    ),
  );
}

/// 'isi' = form; 'koreksi' = mengganti harga lama; 'rugi' = server minta konfirmasi modal tidak di bawah harga jual.
enum _Step { isi, koreksi, rugi }

class CostSheet extends ConsumerStatefulWidget {
  const CostSheet({
    super.key,
    required this.batchId,
    required this.productName,
    required this.buyPrice,
    required this.supplierName,
    required this.sellPrice,
  });

  final String batchId;
  final String productName;
  final num? buyPrice;
  final String? supplierName;
  final num sellPrice;

  @override
  ConsumerState<CostSheet> createState() => _CostSheetState();
}

class _CostSheetState extends ConsumerState<CostSheet> {
  late final TextEditingController _price = TextEditingController(
    text: widget.buyPrice == null ? '' : formatRupiahInput(widget.buyPrice!.round()),
  );
  late final TextEditingController _supplier = TextEditingController(text: widget.supplierName ?? '');
  _Step _step = _Step.isi;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _price.dispose();
    _supplier.dispose();
    super.dispose();
  }

  int get _value => parseRupiahInput(_price.text);
  bool get _valid => _price.text.trim().isNotEmpty;

  void _submit() {
    if (!_valid) return;
    if (widget.buyPrice != null && _value != widget.buyPrice) {
      setState(() => _step = _Step.koreksi);
    } else {
      _save(false);
    }
  }

  Future<void> _save(bool confirmOverride) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await ref.read(productDetailApiProvider)('PUT', '/stock/batches/${widget.batchId}/cost', {
        'buyPrice': _value,
        if (_supplier.text.trim().isNotEmpty) 'supplierName': _supplier.text.trim(),
        if (confirmOverride) 'confirmOverride': true,
      }) as Map;
      if (!mounted) return;
      if (res['status'] == 'confirm_required') {
        setState(() {
          _busy = false;
          _step = _Step.rugi;
        });
        return;
      }
      final invoices = [for (final n in (res['updatedInvoiceNumbers'] as List? ?? const [])) '$n'];
      messenger.showSnackBar(SnackBar(
        content:
            Text(invoices.isEmpty ? 'Modal tersimpan.' : 'Modal tersimpan. Invoice diperbarui: ${invoices.join(', ')}'),
      ));
      navigator.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is NestApiException ? e.message : 'Gagal menyimpan modal.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.buyPrice == null ? 'Isi harga modal' : 'Ubah harga modal',
              style: const TextStyle(
                fontFamily: AppFonts.display,
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textInk,
              ),
            ),
            const SizedBox(height: 2),
            Text(widget.productName, style: const TextStyle(fontSize: 13, color: AppColors.textMuted)),
            const SizedBox(height: 16),
            if (_step == _Step.isi) ..._form() else ..._confirm(),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, key: const Key('cost-error'), style: const TextStyle(color: AppColors.danger)),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _form() => [
        AppMoneyField(
          key: const Key('cost-price'),
          label: 'Harga modal per unit',
          helper: 'Harga jual: ${formatRupiahNum(widget.sellPrice)}',
          controller: _price,
          enabled: !_busy,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: kFieldGap),
        AppTextField(
          fieldKey: const Key('cost-supplier'),
          label: 'Pemasok (opsional)',
          controller: _supplier,
          enabled: !_busy,
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: const Text('Batal'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                key: const Key('cost-simpan'),
                onPressed: !_valid || _busy ? null : _submit,
                child: const Text('Simpan'),
              ),
            ),
          ],
        ),
      ];

  List<Widget> _confirm() {
    final rugi = _step == _Step.rugi;
    return [
      if (widget.buyPrice != null)
        Text.rich(TextSpan(text: 'Harga lama: ', children: [
          TextSpan(text: formatRupiahNum(widget.buyPrice!), style: const TextStyle(fontWeight: FontWeight.w700)),
        ])),
      Text.rich(TextSpan(text: 'Harga baru: ', children: [
        TextSpan(text: formatRupiah(_value), style: const TextStyle(fontWeight: FontWeight.w700)),
      ])),
      const SizedBox(height: 4),
      Text(
        rugi
            ? 'Modal ini tidak di bawah harga jual (${formatRupiahNum(widget.sellPrice)}). Tetap simpan?'
            : 'Laporan penjualan lama ikut berubah.',
        key: const Key('cost-confirm-text'),
        style: const TextStyle(color: AppColors.textMuted),
      ),
      const SizedBox(height: 20),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _busy ? null : () => setState(() => _step = _Step.isi),
              child: const Text('Kembali'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              key: const Key('cost-confirm'),
              onPressed: _busy ? null : () => _save(rugi),
              child: Text(rugi ? 'Tetap Simpan' : 'Ya, Ubah'),
            ),
          ),
        ],
      ),
    ];
  }
}
