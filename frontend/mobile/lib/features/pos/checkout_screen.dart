import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/member.dart';
import '../members/member_providers.dart';
import 'cart_state.dart';
import 'member_picker_sheet.dart';
import 'pos_providers.dart';
import '../jobs/technician_multi_picker.dart';
import '../../core/utils/address_check.dart';
import '../../core/utils/error_message.dart';
import '../../core/widgets/form_field.dart';
import '../../core/widgets/form_scaffold.dart';
import '../../core/widgets/app_card.dart';
import '../../core/theme/app_motion.dart';

/// Form checkout: data pelanggan + diskon/pajak/transport + catatan, lalu
/// panggil `checkoutTransaction`. Pola sama seperti
/// `member_form_screen.dart`/`unit_form_screen.dart` (Form + busy-guard +
/// SnackBar + `context.go`).
///
/// Pelanggan bisa dipilih dari master member (`MemberPickerSheet`) atau
/// diketik manual untuk pelanggan baru. Saat member dipilih, nama & nomor HP
/// dikunci: server mencocokkan member lewat nomor HP ternormalisasi, jadi
/// satu digit yang salah akan membuat member kembar.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  late final TextEditingController _discount;
  late final TextEditingController _taxPercent;
  late final TextEditingController _transportFee;
  late final TextEditingController _notes;
  late final TextEditingController _voucherCode;
  bool _busy = false;

  /// Bagian Voucher/diskon/pajak/ongkos terbuka. Terlipat secara bawaan (jarang dipakai, keputusan Dennis 2026-12-10
  /// dari mockup); langsung terbuka bila keranjang sudah membawa salah satu nilainya.
  late bool _showExtras;

  /// Alamat member terpilih: tidak diperiksa selama tidak diubah (data lama boleh tak lengkap).
  String _originalAddress = '';

  @override
  void initState() {
    super.initState();
    final cart = ref.read(cartProvider);
    if (cart.memberId.isNotEmpty) _originalAddress = cart.customerAddress;
    _name = TextEditingController(text: cart.customerName);
    _phone = TextEditingController(text: cart.customerPhone);
    _address = TextEditingController(text: cart.customerAddress);
    _discount =
        TextEditingController(text: formatRupiahInput(cart.discount));
    _taxPercent = TextEditingController(text: _trimZero(cart.taxPercent));
    _transportFee =
        TextEditingController(text: formatRupiahInput(cart.transportFee));
    _notes = TextEditingController(text: cart.notes);
    _voucherCode = TextEditingController(text: cart.voucherCode);
    _showExtras = cart.discount > 0 || cart.taxPercent > 0 || cart.transportFee > 0 || cart.voucherCode.isNotEmpty;
  }

  static String _trimZero(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _discount.dispose();
    _taxPercent.dispose();
    _transportFee.dispose();
    _notes.dispose();
    _voucherCode.dispose();
    super.dispose();
  }

  String? _requiredValidator(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null;

  /// Kolom uang memakai [AppMoneyField], yang hanya menerima digit dan
  /// menyisipkan pemisah ribuan sendiri — nilai negatif atau berhuruf sudah
  /// tidak mungkin masuk. Validator ini tinggal menjaga batas bawahnya.
  String? _nonNegativeIntValidator(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    return parseRupiahInput(v) < 0 ? 'Angka tidak valid' : null;
  }

  String? _taxPercentValidator(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    final n = double.tryParse(v.trim());
    if (n == null || n < 0 || n > 100) return 'Harus 0-100';
    return null;
  }

  Future<void> _pickMember() async {
    final picked = await showModalBottomSheet<Member>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const MemberPickerSheet(),
    );
    if (picked == null || !mounted) return;
    ref.read(cartProvider.notifier).selectMember(picked);
    setState(() {
      _name.text = picked.name;
      _phone.text = picked.phone;
      _address.text = picked.address;
      _originalAddress = picked.address;
    });
  }

  void _clearMember() {
    ref.read(cartProvider.notifier).clearMember();
    setState(() {
      _name.clear();
      _phone.clear();
      _address.clear();
      _originalAddress = '';
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final cart = ref.read(cartProvider);
    // Satu unit = satu job teknisi: qty jasa harus terpetakan penuh ke unit
    // member. Server juga menolak jumlah unit > qty.
    if (cart.memberId.isNotEmpty) {
      final incomplete = incompleteServiceLines(cart);
      if (incomplete.isNotEmpty) {
        final names =
            incomplete.map((i) => cart.lines[i].name).join(', ');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Pilih unit AC sesuai qty untuk: $names'),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }
    }
    setState(() => _busy = true);
    final notifier = ref.read(cartProvider.notifier);
    notifier.setCustomer(
      name: _name.text.trim(),
      phone: _phone.text.trim(),
      // "Kab." -> "Kabupaten" hanya bila alamat diubah.
      address: _address.text.trim() == _originalAddress.trim() ? _address.text.trim() : fixAddress(_address.text),
    );
    notifier.setDiscount(parseRupiahInput(_discount.text));
    notifier.setTaxPercent(double.tryParse(_taxPercent.text.trim()) ?? 0);
    notifier.setTransportFee(parseRupiahInput(_transportFee.text));
    notifier.setVoucherCode(_voucherCode.text.trim());
    notifier.setNotes(_notes.text.trim());

    final payload = buildCheckoutPayload(ref.read(cartProvider));
    final caller = ref.read(checkoutCallerProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await caller(payload);
      // Keranjang HANYA dikosongkan setelah checkout benar-benar sukses.
      notifier.clear();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Transaksi dibuat: ${result.invoiceNumber}')),
      );
      context.go('/transactions/${result.invoiceId}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Gagal checkout: ${errorMessage(e)}'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final discount = _discount.text.trim().isEmpty
        ? cart.discount
        : parseRupiahInput(_discount.text);
    final taxPercent =
        double.tryParse(_taxPercent.text.trim()) ?? cart.taxPercent;
    final transportFee = _transportFee.text.trim().isEmpty
        ? cart.transportFee
        : parseRupiahInput(_transportFee.text);
    final previewCart = cart.copyWith(
      discount: discount,
      taxPercent: taxPercent,
      transportFee: transportFee,
    );
    final totals = computeCartTotals(previewCart);
    final memberSelected = cart.memberId.isNotEmpty;

    final extrasSummary = [
      if (_voucherCode.text.trim().isNotEmpty) 'Voucher ${_voucherCode.text.trim().toUpperCase()}',
      if (discount > 0) 'Diskon ${formatRupiah(discount)}',
      if (taxPercent > 0) 'Pajak ${_trimZero(taxPercent)}%',
      if (transportFee > 0) 'Ongkos ${formatRupiah(transportFee)}',
    ];
    final hasExtras = discount > 0 || taxPercent > 0 || transportFee > 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      // Total dan Buat Transaksi menempel di bawah, selalu terlihat tanpa menggulir. Sebagai bottomNavigationBar supaya
      // SnackBar (mis. "Pilih unit AC sesuai qty") muncul DI ATAS bilah ini, tidak menutupi tombolnya.
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.slate200)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasExtras) ...[
                _summaryRow('Subtotal', formatRupiah(totals.subtotal)),
                if (discount > 0) _summaryRow('Diskon', '- ${formatRupiah(discount)}'),
                if (taxPercent > 0) _summaryRow('Pajak', formatRupiah(totals.taxAmount)),
                if (transportFee > 0) _summaryRow('Transport', formatRupiah(transportFee)),
                const Divider(height: 12),
              ],
              _summaryRow(
                'Total • ${cart.lines.length} barang',
                formatRupiah(totals.grandTotal),
                bold: true,
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 50,
                child: FilledButton(
                  key: const Key('submit'),
                  // Diskon tak sah dikunci di sini juga, bukan hanya lewat
                  // validator, supaya tombolnya jelas-jelas mati.
                  onPressed: (_busy || cartDiscountError(previewCart) != null) ? null : _submit,
                  child: AppSwap(
                    alignment: Alignment.center,
                    switchKey: _busy,
                    child: _busy
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Buat Transaksi'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        // Pesan validasi ikut hilang begitu field diperbaiki, tidak menunggu
        // tombol submit ditekan lagi.
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Isi pesanan di paling atas supaya bisa dicek ulang sebelum Buat Transaksi.
                  _OrderSummary(cart: cart, onEdit: _busy ? null : () => context.go('/pos')),
                  const SizedBox(height: AppSpacing.grid),
                  AppFormCard(
                    title: 'Data Pelanggan',
                    children: [
                      _MemberPickerField(
                        memberSelected: memberSelected,
                        name: cart.customerName,
                        phone: cart.customerPhone,
                        onPick: _busy ? null : _pickMember,
                        onClear: _busy ? null : _clearMember,
                      ),
                      const SizedBox(height: kFieldGap),
                      AppTextField(
                        key: const Key('name'),
                        label: 'Nama Pelanggan',
                        required: true,
                        hint: 'Nama di struk',
                        controller: _name,
                        enabled: !_busy,
                        readOnly: memberSelected,
                        helper: memberSelected ? 'Dari data member' : null,
                        validator: _requiredValidator,
                      ),
                      const SizedBox(height: kFieldGap),
                      AppTextField(
                        key: const Key('phone'),
                        label: 'Nomor HP',
                        hint: 'Opsional, mis. 08xxxxxxxxxx',
                        keyboardType: TextInputType.phone,
                        prefixIcon: const Icon(Icons.phone_outlined, size: 18),
                        controller: _phone,
                        enabled: !_busy,
                        readOnly: memberSelected,
                        helper: memberSelected
                            ? 'Nomor member — tidak bisa diubah di sini'
                            : 'Boleh dikosongkan. Tanpa nomor, pelanggan dicatat sebagai member baru.',
                      ),
                      const SizedBox(height: kFieldGap),
                      AppTextField(
                        key: const Key('address'),
                        label: 'Alamat',
                        hint: 'Alamat pemasangan atau pengiriman',
                        // Penjualan: alamat bebas & opsional (2026-12), boleh sekadar kota/kecamatan. Form servis & member
                        // tetap memeriksa kabupaten/kota.
                        helper: 'Opsional, boleh singkat (mis. Gresik)',
                        maxLines: 2,
                        controller: _address,
                        enabled: !_busy,
                      ),
                    ],
                  ),
                  if (memberSelected && cart.lines.any(_isService)) ...[
                    const SizedBox(height: AppSpacing.grid),
                    AppFormCard(
                      title: 'Unit AC yang Dikerjakan',
                      children: [_ServiceUnitsSection(memberId: cart.memberId)],
                    ),
                  ],
                  const SizedBox(height: AppSpacing.grid),
                  if (!_showExtras)
                    _ExtrasToggle(
                      summary: extrasSummary,
                      onTap: _busy ? null : () => setState(() => _showExtras = true),
                    )
                  else
                    AppFormCard(
                      title: 'Voucher, diskon, pajak & ongkos',
                      children: [
                        AppTextField(
                          key: const Key('voucherCode'),
                          label: 'Kode Voucher (opsional)',
                          hint: 'VCR-XXXXXX',
                          controller: _voucherCode,
                          enabled: !_busy,
                        ),
                        const SizedBox(height: kFieldGap),
                        AppMoneyField(
                          key: const Key('discount'),
                          label: 'Diskon',
                          controller: _discount,
                          enabled: !_busy,
                          validator: (v) =>
                              _nonNegativeIntValidator(v) ??
                              cartDiscountError(previewCart),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: kFieldGap),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: AppNumberField(
                                key: const Key('taxPercent'),
                                label: 'Pajak',
                                decimal: true,
                                hint: '0',
                                suffixText: '%',
                                controller: _taxPercent,
                                enabled: !_busy,
                                validator: _taxPercentValidator,
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: AppMoneyField(
                                key: const Key('transportFee'),
                                label: 'Ongkos Transport',
                                controller: _transportFee,
                                enabled: !_busy,
                                validator: _nonNegativeIntValidator,
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                          ],
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            key: const Key('extras-hide'),
                            onPressed: () => setState(() => _showExtras = false),
                            child: const Text('Tutup'),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: AppSpacing.grid),
                  AppTextField(
                    key: const Key('notes'),
                    label: 'Catatan',
                    hint: 'Catatan untuk struk atau teknisi...',
                    maxLines: 3,
                    controller: _notes,
                    enabled: !_busy,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: bold ? AppColors.slate900 : AppColors.slate500,
              fontWeight: bold ? FontWeight.bold : FontWeight.w500,
              fontSize: bold ? 16 : 14,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: bold ? AppColors.teal700 : AppColors.slate900,
              fontWeight: bold ? FontWeight.bold : FontWeight.w600,
              fontSize: bold ? 17 : 14,
            ),
          ),
        ],
      ),
    );
  }
}

bool _isService(CartLine line) => line.kind == CartItemKind.service;

/// Daftar unit AC milik member untuk tiap baris jasa: kasir menandai unit mana
/// yang dikerjakan, sebanyak qty baris (satu unit = satu job teknisi yang
/// lahir dari checkout lewat `serviceUnits`).
class _ServiceUnitsSection extends ConsumerWidget {
  const _ServiceUnitsSection({required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(memberUnitsProvider(memberId));
    final cart = ref.watch(cartProvider);
    final notifier = ref.read(cartProvider.notifier);

    return units.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: LinearProgressIndicator(),
      ),
      error: (e, _) => Text('Gagal memuat unit AC: ${errorMessage(e)}',
          style: const TextStyle(color: AppColors.danger)),
      data: (list) {
        if (list.isEmpty) {
          return const Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Member ini belum punya unit AC terdaftar. Tambahkan unit '
                'lewat menu Member dulu, atau lanjutkan tanpa job teknisi.',
                style: TextStyle(color: AppColors.slate500, fontSize: 13),
              ),
            ),
          );
        }
        final children = <Widget>[];
        for (var i = 0; i < cart.lines.length; i++) {
          final line = cart.lines[i];
          if (!_isService(line)) continue;
          final target = line.qty.round();
          final picked = line.unitIds.length;
          children.add(
            Card(
              key: Key('service-units-$i'),
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            line.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              color: AppColors.slate900,
                            ),
                          ),
                        ),
                        Text(
                          '$picked/$target unit',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: picked == target
                                ? AppColors.teal700
                                : AppColors.danger,
                          ),
                        ),
                      ],
                    ),
                    for (final u in list)
                      CheckboxListTile(
                        key: Key('unit-$i-${u.id}'),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: line.unitIds.contains(u.id),
                        // Kunci sisanya begitu qty terpenuhi.
                        onChanged: (!line.unitIds.contains(u.id) &&
                                picked >= target)
                            ? null
                            : (_) => notifier.toggleServiceUnit(i, u.id),
                        title: Text(
                          '${u.brand} ${u.model}'.trim(),
                          style: const TextStyle(fontSize: 14),
                        ),
                        subtitle: Text(
                          [
                            if (u.roomLocation.trim().isNotEmpty)
                              u.roomLocation.trim(),
                            if (u.barcodeValue.trim().isNotEmpty)
                              u.barcodeValue.trim(),
                            u.status.label,
                          ].join(' • '),
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.slate500),
                        ),
                      ),
                    _ServiceTechnicianDropdown(index: i, line: line),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          );
        }
        return Column(children: children);
      },
    );
  }
}

/// Teknisi untuk seluruh unit pada satu baris jasa (opsional — tanpa teknisi,
/// job lahir berstatus menunggu penugasan).
class _ServiceTechnicianDropdown extends ConsumerWidget {
  const _ServiceTechnicianDropdown({required this.index, required this.line});

  final int index;
  final CartLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      key: Key('service-technician-$index'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Teknisi (opsional, boleh lebih dari satu)'),
        TechnicianMultiPicker(
          value: line.technicianIds,
          onChanged: (ids) =>
              ref.read(cartProvider.notifier).setServiceTechnicians(index, ids),
        ),
      ],
    );
  }
}

/// Baris pemilih member: tombol "Pilih Member" saat belum ada pilihan, atau
/// kartu ringkas member terpilih + tombol ganti/lepas.
class _MemberPickerField extends StatelessWidget {
  const _MemberPickerField({
    required this.memberSelected,
    required this.name,
    required this.phone,
    required this.onPick,
    required this.onClear,
  });

  final bool memberSelected;
  final String name;
  final String phone;
  final VoidCallback? onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    if (!memberSelected) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            key: const Key('pick-member'),
            onPressed: onPick,
            icon: const Icon(Icons.person_search),
            label: const Text('Pilih Member'),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Atau isi data di bawah untuk pelanggan baru — member dibuat '
              'otomatis saat checkout.',
              style: TextStyle(fontSize: 12, color: AppColors.slate500),
            ),
          ),
        ],
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          children: [
            const CircleAvatar(
              radius: 18,
              backgroundColor: AppColors.slate100,
              child: Icon(Icons.person, color: AppColors.teal700, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.slate900,
                    ),
                  ),
                  Text(
                    phone,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.slate500,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              key: const Key('change-member'),
              onPressed: onPick,
              child: const Text('Ganti'),
            ),
            IconButton(
              key: const Key('clear-member'),
              visualDensity: VisualDensity.compact,
              tooltip: 'Lepas member (pelanggan baru)',
              icon: const Icon(Icons.close, color: AppColors.slate500),
              onPressed: onClear,
            ),
          ],
        ),
      ),
    );
  }
}

/// Isi pesanan di atas Checkout: nama barang, jumlah, keterangan dipasang, dan total baris. "Ubah" kembali ke keranjang.
class _OrderSummary extends StatelessWidget {
  const _OrderSummary({required this.cart, required this.onEdit});
  final Cart cart;
  final VoidCallback? onEdit;

  static String _qty(num v) => (v == v.roundToDouble() ? v.toInt().toString() : v.toString()).replaceAll('.', ',');

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const Key('order-summary'),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Expanded(
              child: Text('Pesanan',
                  style: TextStyle(
                      fontFamily: AppFonts.display, fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textInk)),
            ),
            TextButton(key: const Key('order-edit'), onPressed: onEdit, child: const Text('Ubah')),
          ]),
          for (final l in cart.lines)
            Padding(
              padding: const EdgeInsets.only(right: 8, top: 3, bottom: 3),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: l.name, style: const TextStyle(fontSize: 13.5, color: AppColors.textBody)),
                    TextSpan(
                      text: '  × ${_qty(l.qty)}${l.kind == CartItemKind.product && l.withInstallation ? ' • dipasang' : ''}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                    ),
                  ])),
                ),
                const SizedBox(width: 10),
                Text(formatRupiah(l.lineTotal),
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textInk)),
              ]),
            ),
        ],
      ),
    );
  }
}

/// Baris terlipat "Voucher, diskon, pajak & ongkos"; menyebut isinya bila sudah ada yang diisi.
class _ExtrasToggle extends StatelessWidget {
  const _ExtrasToggle({required this.summary, required this.onTap});
  final List<String> summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: const BorderSide(color: AppColors.hairline),
      ),
      child: InkWell(
        key: const Key('extras-toggle'),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(children: [
            const Icon(Icons.local_offer_outlined, size: 20, color: AppColors.tealDeep),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Voucher, diskon, pajak & ongkos',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textInk)),
                const SizedBox(height: 2),
                Text(summary.isEmpty ? 'Opsional, ketuk untuk mengisi' : summary.join(', '),
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
              ]),
            ),
            const Icon(Icons.expand_more, color: AppColors.textMuted),
          ]),
        ),
      ),
    );
  }
}
