import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/gudang_scan.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/member.dart';
import 'cart_state.dart';
import 'member_picker_sheet.dart';
import 'pos_providers.dart';
import '../../core/utils/address_check.dart';
import '../../core/utils/error_message.dart';
import '../../core/utils/phone.dart';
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
/// dikunci dan checkout dikirim dengan `memberId` (sama dengan kasir web).
///
/// Cara kerja checkout SAMA dengan kasir web: tipe pembeli (pelanggan baru memilih Ritel/Installer/Reseller; member
/// memakai tipenya), alasan diskon wajib bila ada diskon, dan balasan `confirm_required` ("jual di bawah/pas modal" atau
/// "unit satuan dari paket") ditampilkan sebagai dialog sebelum transaksi benar-benar dibuat.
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
  late final TextEditingController _discountReason;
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
    _discountReason = TextEditingController(text: cart.discountReason);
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
    _discountReason.dispose();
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
    final dropped = ref.read(cartProvider.notifier).selectMember(picked);
    setState(() {
      _name.text = picked.name;
      _phone.text = picked.phone;
      _address.text = picked.address;
      _originalAddress = picked.address;
    });
    _tierNotice(dropped);
  }

  void _clearMember() {
    final dropped = ref.read(cartProvider.notifier).clearMember();
    setState(() {
      _name.clear();
      _phone.clear();
      _address.clear();
      _voucherCode.clear();
      _originalAddress = '';
    });
    _tierNotice(dropped);
  }

  void _setNewMemberTier(String tier) {
    final dropped = ref.read(cartProvider.notifier).setNewMemberTier(tier);
    setState(() {});
    _tierNotice(dropped);
  }

  /// Keranjang disesuaikan ke harga tipe pembeli baru (sama dengan pemberitahuan di web).
  void _tierNotice(List<String>? dropped) {
    if (dropped == null || ref.read(cartProvider).lines.isEmpty && dropped.isEmpty) return;
    final tier = kTierLabels[ref.read(cartProvider).tier];
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(dropped.isEmpty
          ? 'Keranjang disesuaikan ke harga $tier.'
          : 'Keranjang disesuaikan ke harga $tier. Dikeluarkan (tidak tersedia untuk $tier): ${dropped.join(', ')}'),
    ));
  }

  /// Peringatan dari server sebelum transaksi dibuat. true = kasir memilih meneruskan.
  Future<bool> _confirmWarnings(CheckoutResult r) async {
    final singleOnly = r.warnings.isEmpty && r.singleUnitWarnings.isNotEmpty;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(singleOnly ? 'Penjualan 1 unit dari paket AC' : 'Ada barang dijual di bawah/pas modal'),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            const Text('Transaksi belum tersimpan. Cek lagi baris di bawah ini sebelum lanjut.',
                style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
            for (final w in r.singleUnitWarnings)
              _WarningBox(warn: true, children: [
                Text('Modal total 1 paket ${w.packageName} (Indoor + Outdoor): '
                    '${w.packageBuyPrice == null ? 'Belum diisi' : formatRupiah(w.packageBuyPrice!)}'),
                Text('Anda menjual ${w.qty > 1 ? '${w.qty} unit' : '1 unit'} '
                    '${w.unitRole == 'indoor' ? 'Indoor' : 'Outdoor'} (${w.name}) seharga '
                    '${formatRupiah(w.sellPrice)}${w.qty > 1 ? ' per unit' : ''}.'),
              ]),
            for (final w in r.warnings)
              _WarningBox(children: [
                Text(w.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                _kv('Harga Modal', formatRupiah(w.buyPrice)),
                _kv('Harga Jual', formatRupiah(w.sellPrice)),
                if (w.discount > 0) _kv('Diskon', formatRupiah(w.discount)),
                _kv('Harga Efektif', formatRupiah(w.effectivePrice)),
                _kv('Rugi per Unit', formatRupiah(w.buyPrice - w.effectivePrice), danger: true),
              ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            key: const Key('confirm-override'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(singleOnly ? 'Teruskan' : 'Tetap Proses Transaksi'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  static Widget _kv(String k, String v, {bool danger = false}) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(k, style: TextStyle(color: danger ? AppColors.danger : AppColors.textMuted)),
          Text(v,
              style: TextStyle(
                  fontWeight: danger ? FontWeight.w700 : FontWeight.w600,
                  color: danger ? AppColors.danger : AppColors.textInk)),
        ]),
      );

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) {
      // Alasan diskon ada di bagian yang bisa terlipat: buka supaya pesannya terlihat.
      if (!_showExtras) setState(() => _showExtras = true);
      return;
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
    notifier.setDiscountReason(_discountReason.text.trim());
    notifier.setTaxPercent(double.tryParse(_taxPercent.text.trim()) ?? 0);
    notifier.setTransportFee(parseRupiahInput(_transportFee.text));
    notifier.setVoucherCode(_voucherCode.text.trim());
    notifier.setNotes(_notes.text.trim());

    final caller = ref.read(checkoutCallerProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      var result = await caller(buildCheckoutPayload(ref.read(cartProvider)));
      if (result.confirmRequired) {
        // HTTP 200, BUKAN sukses: belum ada transaksi. Keranjang dibiarkan supaya kasir bisa meneruskan atau mengubah.
        if (!mounted) return;
        setState(() => _busy = false);
        final go = await _confirmWarnings(result);
        if (!go || !mounted) return;
        setState(() => _busy = true);
        result = await caller(buildCheckoutPayload(ref.read(cartProvider), confirmOverride: true));
        if (result.confirmRequired) throw StateError('Server masih meminta konfirmasi. Coba lagi.');
      }
      // Unit AC baru DIJATAH di checkout; stok resmi berkurang setelah gudang men-scan QR unitnya (Keluar Gudang).
      // Scan gudang dimatikan admin = unit langsung keluar, pesan tambahan tidak perlu.
      final hasUnit = ref.read(cartProvider).lines.any((l) => l.kind == CartItemKind.product) &&
          (ref.read(gudangScanEnabledProvider).valueOrNull ?? true);
      // Keranjang HANYA dikosongkan setelah checkout benar-benar sukses.
      notifier.clear();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          duration: Duration(seconds: hasUnit ? 8 : 4),
          content: Text(hasUnit
              ? 'Transaksi dibuat: ${result.invoiceNumber}. Unit AC belum keluar gudang; gudang akan menyiapkan dan '
                  'scan QR unitnya.'
              : 'Transaksi dibuat: ${result.invoiceNumber}'),
        ),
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
    // Dimuat sejak layar dibuka supaya pesan sukses checkout sudah tahu status scan gudang.
    ref.watch(gudangScanEnabledProvider);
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
    final unpriced = hasUnpricedLine(cart);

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
              if (unpriced)
                const Padding(
                  padding: EdgeInsets.only(bottom: 4),
                  child: Text('Ada barang yang harganya belum diisi (dihitung Rp 0).',
                      key: Key('unpriced-note'), style: TextStyle(fontSize: 12, color: AppColors.amberInk)),
                ),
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
                      _TierField(
                        memberSelected: memberSelected,
                        tier: cart.tier,
                        onChanged: _busy ? null : _setNewMemberTier,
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
                        // Batas nomor standar Indonesia seperti kasir web; dilewati bila member dipilih (server memakai
                        // nomor member di database). Kosong tetap boleh.
                        validator: (v) => memberSelected ? null : phoneError(v),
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
                        if (discount > 0) ...[
                          const SizedBox(height: kFieldGap),
                          AppTextField(
                            key: const Key('discountReason'),
                            label: 'Alasan Diskon',
                            required: true,
                            hint: 'Mis. pelanggan langganan',
                            controller: _discountReason,
                            enabled: !_busy,
                            validator: (v) => discount > 0 && (v == null || v.trim().isEmpty)
                                ? 'Alasan diskon wajib diisi kalau ada diskon'
                                : null,
                          ),
                        ],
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

/// Kotak peringatan di dialog konfirmasi checkout.
class _WarningBox extends StatelessWidget {
  const _WarningBox({required this.children, this.warn = false});
  final List<Widget> children;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: warn ? AppColors.amberSurface : Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: warn ? AppColors.amber : AppColors.hairline),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.textBody),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );
  }
}

/// Tipe pembeli. Pelanggan baru: kasir memilih (bawaan Ritel). Member: mengikuti datanya (hanya ditampilkan bila bukan
/// Ritel). Installer/Reseller memakai harganya sendiri dan hanya membeli AC + Sparepart.
class _TierField extends StatelessWidget {
  const _TierField({required this.memberSelected, required this.tier, required this.onChanged});
  final bool memberSelected;
  final String tier;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final label = kTierLabels[tier] ?? tier;
    if (memberSelected) {
      if (tier == 'retail') return const SizedBox.shrink();
      return Container(
        key: const Key('member-tier-note'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: AppColors.mist, borderRadius: BorderRadius.circular(AppRadius.md)),
        child: Text('Member $label: memakai harga $label, hanya bisa membeli AC dan Sparepart.',
            style: const TextStyle(fontSize: 12.5, color: AppColors.tealDeep)),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Tipe Pelanggan Baru', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        for (final t in kPriceTiers)
          ChoiceChip(
            key: Key('tier-$t'),
            label: Text(kTierLabels[t]!),
            selected: tier == t,
            onSelected: onChanged == null ? null : (_) => onChanged!(t),
          ),
      ]),
      const SizedBox(height: 4),
      Text(
        tier == 'retail'
            ? 'Biarkan Ritel untuk pembeli biasa.'
            : 'Harga $label, hanya AC dan Sparepart. Kalau nomor HP ternyata sudah terdaftar, tipe mengikuti data member itu.',
        style: const TextStyle(fontSize: 12, color: AppColors.slate500),
      ),
    ]);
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
                      text: '  × ${_qty(l.qty)}${l.isSplitOutdoor ? ' • Outdoor Split' : ''}'
                          '${l.kind == CartItemKind.product && l.withInstallation && !l.isSplitOutdoor ? ' • dipasang' : ''}'
                          '${l.packageTotal > 0 ? ' • paket ${formatRupiah(l.packageTotal)}' : ''}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                    ),
                  ])),
                ),
                const SizedBox(width: 10),
                Text(formatRupiah(l.lineTotal + l.packageTotal),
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
