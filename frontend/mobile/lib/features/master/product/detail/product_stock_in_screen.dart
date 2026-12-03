import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency.dart';
import '../../../../core/utils/num_parse.dart';
import '../../../../core/widgets/form_field.dart';
import 'label_pick_screen.dart';
import 'product_detail_data.dart';

/// Barang Masuk satu Produk AC, isi dan kiriman sama dengan kartu "Tambah Batch Baru" / "Barang Masuk Paket" di
/// halaman detail web, tetapi dibuka sebagai layar sendiri dari tombol bawah (keputusan Dennis 2026-12-03).
/// Mengembalikan true bila ada barang masuk yang tersimpan.
class ProductStockInScreen extends ConsumerStatefulWidget {
  const ProductStockInScreen({super.key, required this.product});

  final DetailProduct product;

  @override
  ConsumerState<ProductStockInScreen> createState() => _ProductStockInScreenState();
}

class _ProductStockInScreenState extends ConsumerState<ProductStockInScreen> {
  final _supplier = TextEditingController();
  final _buyPrice = TextEditingController();
  final _qty = TextEditingController();
  final _outdoorQty = TextEditingController();
  final _note = TextEditingController();
  String? _qtyError;
  String? _outdoorError;
  bool _busy = false;

  /// Terisi sesudah tersimpan: layar berganti ke ringkasan cetak label.
  Map? _saved;

  DetailProduct get _p => widget.product;

  @override
  void dispose() {
    for (final c in [_supplier, _buyPrice, _qty, _outdoorQty, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  static bool _isInt(String s) => int.tryParse(s.trim()) != null;

  /// Aturan sama dengan `batchInSchema` + `onSubmitBatchIn` web.
  bool _validate() {
    String? qtyError;
    String? outdoorError;
    final qtyText = _qty.text.trim();
    if (qtyText.isEmpty) {
      qtyError = 'Qty wajib diisi';
    } else if (!_isInt(qtyText) || int.parse(qtyText) < 0) {
      qtyError = 'Qty harus bilangan bulat (boleh 0)';
    } else if (_p.isPackage) {
      final outText = _outdoorQty.text.trim();
      final out = outText.isEmpty ? 0 : int.tryParse(outText);
      if (out == null || out < 0) {
        outdoorError = 'Qty Outdoor harus bilangan bulat (boleh 0)';
      } else if (int.parse(qtyText) + out <= 0) {
        qtyError = 'Isi jumlah Indoor atau Outdoor (minimal salah satu)';
      }
    } else if (int.parse(qtyText) < 1) {
      qtyError = 'Qty harus bilangan bulat, minimal 1';
    }
    setState(() {
      _qtyError = qtyError;
      _outdoorError = outdoorError;
    });
    return qtyError == null && outdoorError == null;
  }

  Map<String, dynamic> _payload({bool confirmOverride = false}) {
    final supplier = _supplier.text.trim();
    final note = _note.text.trim();
    return {
      'kind': 'product',
      'refId': _p.id,
      'qty': int.parse(_qty.text.trim()),
      // Modal kosong tidak dikirim (disimpan "belum diisi", dilengkapi di Modal Barang); 0 dikirim sebagai 0.
      if (_buyPrice.text.trim().isNotEmpty) 'buyPrice': parseRupiahInput(_buyPrice.text),
      if (supplier.isNotEmpty) 'supplierName': supplier,
      if (note.isNotEmpty) 'note': note,
      if (confirmOverride) 'confirmOverride': true,
      if (_p.isPackage) ...{
        'pairMode': 'lengkap',
        'outdoorRefId': _p.pairedProductId,
        'outdoorQty': int.tryParse(_outdoorQty.text.trim()) ?? 0,
      },
    };
  }

  Future<void> _submit({bool confirmOverride = false}) async {
    if (!confirmOverride && !_validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final res = await ref.read(productDetailApiProvider)(
        'POST',
        '/stock/in',
        _payload(confirmOverride: confirmOverride),
      ) as Map;
      if (!mounted) return;
      setState(() => _busy = false);
      if (res['status'] == 'confirm_required') {
        final warnings = res['warnings'] as List? ?? const [];
        if (warnings.isNotEmpty && await _confirmBelowCost(warnings.first as Map) == true && mounted) {
          await _submit(confirmOverride: true);
        }
        return;
      }
      messenger.showSnackBar(const SnackBar(content: Text('Barang masuk tersimpan.')));
      setState(() => _saved = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(SnackBar(
        content: Text(e is NestApiException ? e.message : 'Gagal menyimpan barang masuk.'),
        backgroundColor: AppColors.danger,
      ));
    }
  }

  /// Dialog "Harga jual di bawah/pas modal" web.
  Future<bool?> _confirmBelowCost(Map w) {
    final buy = numFromNest(w['buyPrice']) ?? 0;
    final sell = numFromNest(w['sellPrice']) ?? 0;
    final effective = numFromNest(w['effectivePrice']) ?? 0;
    Widget row(String label, String value, {bool danger = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        color: danger ? AppColors.danger : AppColors.textMuted,
                        fontWeight: danger ? FontWeight.w600 : null)),
              ),
              Text(value,
                  style: TextStyle(
                      color: danger ? AppColors.danger : AppColors.textInk,
                      fontWeight: danger ? FontWeight.w600 : null)),
            ],
          ),
        );
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('stockin-below-cost'),
        title: const Text('Harga jual di bawah/pas modal'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Batch ini bakal disimpan dengan harga jual yang gak untung (atau pas-pasan modal). '
                'Cek lagi sebelum lanjut.'),
            const SizedBox(height: 12),
            row('Harga Modal', formatRupiahNum(buy)),
            row('Harga Jual', formatRupiahNum(sell)),
            row('Harga Efektif', formatRupiahNum(effective)),
            const Divider(),
            row('Rugi per Unit', formatRupiahNum(buy - effective), danger: true),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Batal')),
          FilledButton(
            key: const Key('stockin-tetap-simpan'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Tetap Simpan'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_p.isPackage ? 'Barang Masuk Paket' : 'Tambah Batch Baru')),
      body: _saved == null ? _form() : _summary(_saved!),
    );
  }

  /// Galat ditulis langsung dari state (bukan validator Form) supaya selalu sesuai tombol Simpan terakhir.
  Widget _qtyField(String key, String label, TextEditingController c, String? error, {String? caption}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppTextField(
            fieldKey: Key(key),
            label: label,
            hint: '0',
            helper: caption,
            controller: c,
            enabled: !_busy,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
          if (error != null) ...[
            const SizedBox(height: 6),
            Text(error, key: Key('$key-error'), style: const TextStyle(fontSize: 12, color: AppColors.danger)),
          ],
        ],
      );

  Widget _form() {
    final p = _p;
    return Form(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          Text(p.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textInk)),
          const SizedBox(height: 4),
          Text(
            p.isPackage
                ? 'Catat kedatangan paket AC dari supplier. Modal diisi 1 angka per paket (Indoor + Outdoor); jumlah '
                    'tiap unit boleh beda.'
                : 'Catat kedatangan stok produk ini dari supplier.',
            style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
          const SizedBox(height: kFieldGap),
          AppTextField(
            fieldKey: const Key('stockin-supplier'),
            label: 'Supplier',
            hint: 'Opsional',
            controller: _supplier,
            enabled: !_busy,
          ),
          const SizedBox(height: kFieldGap),
          AppMoneyField(
            key: const Key('stockin-buyprice'),
            label: p.isPackage ? 'Modal Paket (Indoor + Outdoor)' : 'Harga Modal',
            helper: 'Boleh kosong atau 0. Kosong = modal diisi nanti di Modal Barang'
                '${p.isPackage ? ' (juga kalau cuma Outdoor susulan yang datang, Jumlah Indoor 0).' : '.'}',
            controller: _buyPrice,
            enabled: !_busy,
          ),
          const SizedBox(height: kFieldGap),
          if (p.isPackage)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _qtyField('stockin-qty', 'Jumlah Indoor', _qty, _qtyError, caption: p.name)),
                const SizedBox(width: 12),
                Expanded(
                  child: _qtyField('stockin-outdoor-qty', 'Jumlah Outdoor', _outdoorQty, _outdoorError,
                      caption: p.pairedProduct?.name),
                ),
              ],
            )
          else
            _qtyField('stockin-qty', 'Qty Masuk', _qty, _qtyError),
          const SizedBox(height: kFieldGap),
          AppTextField(
            fieldKey: const Key('stockin-note'),
            label: 'Catatan',
            hint: 'Opsional',
            controller: _note,
            enabled: !_busy,
            maxLines: 2,
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('stockin-simpan'),
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? 'Menyimpan...' : 'Simpan Barang Masuk'),
          ),
        ],
      ),
    );
  }

  Widget _summary(Map res) {
    final p = _p;
    Widget labelCard(String key, String batchId, num qty, String name, String? role) => Container(
          key: Key(key),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: AppColors.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${qty.round()} unit $name siap dicetak labelnya',
                  style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textInk)),
              const SizedBox(height: 2),
              const Text('Cetak lalu tempel di kardus tiap unit, supaya bisa discan saat keluar gudang.',
                  style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: Key('$key-cetak'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => LabelPickScreen(batchId: batchId, role: role),
                )),
                icon: const Icon(Icons.qr_code_2),
                label: const Text('Cetak Label'),
              ),
            ],
          ),
        );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
      children: [
        const Icon(Icons.check_circle_outline, size: 48, color: AppColors.tealDeep),
        const SizedBox(height: 8),
        const Text('Barang masuk tersimpan.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 20),
        if (res['batchId'] != null)
          labelCard('stockin-label-indoor', '${res['batchId']}', numFromNest(res['qty']) ?? 0,
              '${res['name'] ?? p.name}', p.isPackage ? 'indoor' : p.acRole),
        if (res['outdoorBatchId'] != null)
          labelCard('stockin-label-outdoor', '${res['outdoorBatchId']}', numFromNest(res['outdoorQty']) ?? 0,
              '${res['outdoorName'] ?? p.pairedProduct?.name ?? ''}', 'outdoor'),
        const SizedBox(height: 8),
        FilledButton(
          key: const Key('stockin-selesai'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Selesai'),
        ),
      ],
    );
  }
}
