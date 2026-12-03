import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/utils/num_parse.dart';
import '../../../core/widgets/app_skeleton.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/form_field.dart';
import '../../../core/widgets/form_scaffold.dart';
import '../../../core/widgets/pk_check.dart';
import '../../stock/stock_providers.dart';
import '../master_providers.dart';
import 'detail/product_detail_data.dart';
import 'form/pair_picker.dart';
import 'form/product_form_logic.dart';

/// Form Tambah/Edit Produk AC, padanan dialog di web (master/produk/page.tsx). Admin dan gudang satu jalur.
/// [productId] null = Tambah. Edit memuat produknya sendiri (`GET /products/:id`) supaya pasangan dan harga satuan
/// selalu terbaru.
class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({super.key, this.productId});

  final String? productId;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

/// Galat yang pesannya sudah siap ditampilkan (pembersihan Outdoor, pairing gagal).
class _FormError implements Exception {
  _FormError(this.message);
  final String message;
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _brand = TextEditingController();
  final _model = TextEditingController();
  final _type = TextEditingController();
  final _category = TextEditingController();
  final _pk = TextEditingController();
  final _btu = TextEditingController();
  final _watt = TextEditingController();
  final _warranty = TextEditingController();
  final _description = TextEditingController();
  final _sellPrice = TextEditingController();
  final _priceInstaller = TextEditingController();
  final _priceReseller = TextEditingController();
  final _priceSingle = TextEditingController();
  final _outdoorName = TextEditingController();
  final _outdoorPriceSingle = TextEditingController();
  final _stockIndoor = TextEditingController();
  final _stockOutdoor = TextEditingController();
  final _buyPrice = TextEditingController();
  late final _controllers = [
    _name, _brand, _model, _type, _category, _pk, _btu, _watt, _warranty, _description, _sellPrice, //
    _priceInstaller, _priceReseller, _priceSingle, _outdoorName, _outdoorPriceSingle, _stockIndoor, _stockOutdoor,
    _buyPrice,
  ];

  bool _inverter = false;
  bool _active = true;
  String _mode = 'indoor';
  String _roleDraft = 'none';

  /// true = Nama sudah diketik/berbeda dari rakitan, jangan ditimpa otomatis.
  bool _nameTouched = false;

  // Edit.
  bool _loading = false;
  Object? _loadError;
  String? _pairedProductId;
  bool _isPairTarget = false;
  String? _outdoorId;
  bool _outdoorLoading = false;
  List<PairCandidate> _activeProducts = const [];
  PairCandidate? _pairPick;
  ({String sell, bool moved}) _prePair = (sell: '', moved: false);

  Map<String, String> _errors = const {};
  final _anchors = <String, GlobalKey>{};
  bool _busy = false;

  bool get _isEdit => widget.productId != null;
  bool get _split => !_isEdit && _mode == 'split';
  bool get _roleEditable => _isEdit && _pairedProductId == null && !_isPairTarget;
  bool get _outdoorSide => _roleDraft == 'outdoor';

  /// Harga Jual berlaku untuk satu paket (label "Harga Jual Paket").
  bool get _packagePrice => _split || _pairedProductId != null || (_pairPick != null && !_outdoorSide);

  @override
  void initState() {
    super.initState();
    if (_isEdit) _load();
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final api = ref.read(productDetailApiProvider);
    try {
      final p = await api('GET', '/products/${widget.productId}') as Map;
      if (!mounted) return;
      String money(Object? v) => numFromNest(v) == null ? '' : formatRupiahInput(numFromNest(v)!.round());
      String number(Object? v) => switch (numFromNest(v)) {
            null => '',
            final n when n == n.truncate() => '${n.toInt()}',
            final n => '$n',
          };
      _brand.text = '${p['brand'] ?? ''}';
      _model.text = '${p['model'] ?? ''}';
      _type.text = '${p['type'] ?? ''}';
      _category.text = '${p['category'] ?? ''}';
      _pk.text = number(p['pk']);
      _btu.text = number(p['btu']);
      _watt.text = number(p['watt']);
      _warranty.text = '${p['warranty'] ?? ''}';
      _description.text = '${p['description'] ?? ''}';
      _name.text = '${p['name'] ?? ''}';
      _nameTouched = _name.text != composeName(brand: _brand.text, model: _model.text, pk: _pk.text);
      final sell = numFromNest(p['sellPrice']) ?? 0;
      _sellPrice.text = money(p['sellPrice']);
      _priceInstaller.text = money(p['priceInstaller']);
      _priceReseller.text = money(p['priceReseller']);
      _priceSingle.text = (numFromNest(p['priceSingle']) ?? 0) > 0 ? money(p['priceSingle']) : '';
      _inverter = p['inverter'] == true;
      // Menunggu harga: harga diisi lalu simpan -> langsung aktif.
      _active = p['active'] == true || !(sell > 0);
      _roleDraft = (p['acRole'] as String?) ?? 'none';
      _pairedProductId = p['pairedProductId'] as String?;
      _isPairTarget = (p['pairedWithMe'] as List?)?.isNotEmpty ?? false;
      setState(() => _loading = false);
      if (_pairedProductId != null) {
        _loadOutdoor(_pairedProductId!);
      } else {
        _loadCandidates();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = e;
        });
      }
    }
  }

  Future<void> _loadOutdoor(String id) async {
    setState(() {
      _outdoorLoading = true;
      _outdoorId = id;
    });
    try {
      final o = await ref.read(productDetailApiProvider)('GET', '/products/$id') as Map;
      if (!mounted) return;
      _outdoorName.text = '${o['name'] ?? ''}';
      final single = numFromNest(o['priceSingle']) ?? 0;
      _outdoorPriceSingle.text = single > 0 ? formatRupiahInput(single.round()) : '';
    } catch (_) {
      _snack('Gagal memuat data Outdoor pasangan.', danger: true);
    } finally {
      if (mounted) setState(() => _outdoorLoading = false);
    }
  }

  Future<void> _loadCandidates() async {
    try {
      final list = await ref.read(productDetailApiProvider)('GET', '/products?status=active') as List;
      if (mounted) setState(() => _activeProducts = [for (final j in list) PairCandidate(j as Map)]);
    } catch (_) {
      // Pemilih tetap kosong ("Tidak ada produk yang cocok"); simpan tetap bisa.
    }
  }

  void _snack(String text, {bool danger = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: danger ? AppColors.danger : null),
    );
  }

  void _recompose(String _) {
    if (_nameTouched) return;
    setState(() => _name.text = composeName(brand: _brand.text, model: _model.text, pk: _pk.text));
  }

  /// choosePair web: Indoor yang sudah berharga lalu dipasangkan, harga lamanya bukan harga paket.
  void _choosePair(PairCandidate? p) {
    if (!_outdoorSide) {
      if (p != null && _pairPick == null) {
        final oldSell = _sellPrice.text;
        final hadSingle = _priceSingle.text.trim().isNotEmpty;
        _prePair = (sell: oldSell, moved: !hadSingle && oldSell.trim().isNotEmpty);
        if (_prePair.moved) _priceSingle.text = oldSell;
        _sellPrice.text = '';
        _snack('Isi Harga Jual Paket (1 unit lengkap). Harga lama Indoor dipindah ke Harga Indoor Satuan.');
      } else if (p == null && _pairPick != null) {
        _sellPrice.text = _prePair.sell;
        if (_prePair.moved) _priceSingle.text = '';
      }
    }
    setState(() => _pairPick = p);
  }

  void _changeRole(String? v) {
    if (v == null || v == _roleDraft) return;
    // Pilihan pasangan berlaku untuk satu sisi; dilepas dulu supaya harganya kembali.
    if (_pairPick != null) _choosePair(null);
    setState(() => _roleDraft = v);
  }

  int get _initialIndoorQty => parseQty(_stockIndoor.text) ?? 0;
  int get _initialOutdoorQty => _split ? parseQty(_stockOutdoor.text) ?? 0 : 0;
  int get _initialTotalQty => _initialIndoorQty + _initialOutdoorQty;

  Map<String, String> _validate() => {
        if (_name.text.trim().isEmpty) 'name': 'Wajib diisi',
        if (_sellPrice.text.trim().isEmpty) 'sellPrice': 'Harga jual wajib diisi',
        if (optionalNumberError(_pk.text) case final e?) 'pk': e,
        if (optionalNumberError(_btu.text, integer: true) case final e?) 'btu': e,
        if (optionalNumberError(_watt.text, integer: true) case final e?) 'watt': e,
        if (_split && _outdoorName.text.trim().isEmpty) 'outdoor-name': 'Nama unit Outdoor wajib diisi buat mode Split.',
        if (!_isEdit) ...initialStockErrors(split: _split, indoor: _stockIndoor.text, outdoor: _stockOutdoor.text),
      };

  ProductFormValues get _values => ProductFormValues(
        name: _name.text,
        brand: _brand.text,
        model: _model.text,
        type: _type.text,
        category: _category.text,
        pk: _pk.text,
        inverter: _inverter,
        btu: _btu.text,
        watt: _watt.text,
        warranty: _warranty.text,
        description: _description.text,
        sellPrice: _sellPrice.text,
        priceInstaller: _priceInstaller.text,
        priceSingle: _priceSingle.text,
        priceReseller: _priceReseller.text,
      );

  Future<void> _submit() async {
    final errors = _validate();
    setState(() => _errors = errors);
    if (errors.isNotEmpty) {
      final first = _anchors[errors.keys.first]?.currentContext;
      if (first != null) {
        Scrollable.ensureVisible(first, duration: const Duration(milliseconds: 250), alignment: 0.1);
      }
      return;
    }
    if (!await confirmPk(context, [_pk.text]) || !mounted) return;
    setState(() => _busy = true);
    try {
      final messages = _isEdit ? await _saveEdit() : await _saveNew();
      ref.invalidate(productListProvider);
      ref.invalidate(stockOverviewProvider);
      ref.invalidate(detailProductProvider);
      ref.invalidate(detailBatchesProvider);
      ref.invalidate(detailUnitsProvider);
      if (!mounted) return;
      _snack(messages.text, danger: messages.failed);
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go('/products');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(e is _FormError ? e.message : errorMessage(e), danger: true);
    }
  }

  /// withOrphanCleanup web: Outdoor yang sempat dibuat dinonaktifkan supaya tidak tampil sendirian.
  Future<_FormError> _cleanupOrphan(String orphanId, Object original) async {
    final message = errorMessage(original);
    var cleaned = true;
    try {
      await ref.read(productDetailApiProvider)('PATCH', '/products/$orphanId', {'active': false});
    } catch (_) {
      cleaned = false;
    }
    return _FormError(cleaned
        ? '$message - Outdoor yang sempat kebuat udah otomatis dinonaktifkan (cek filter status "Nonaktif"), coba '
            'simpan ulang.'
        : '$message - DAN Outdoor yang sempat kebuat GAGAL dinonaktifkan otomatis. Cek & nonaktifkan manual lewat '
            'daftar Produk AC.');
  }

  Future<({String text, bool failed})> _saveNew() async {
    final api = ref.read(productDetailApiProvider);
    final base = productBaseBody(_values);
    Map created;
    ({String text, bool failed})? stock;
    if (_mode == 'split') {
      final outdoor = await api('POST', '/products', {
        'name': _outdoorName.text.trim(),
        'sellPrice': 0,
        'priceSingle': moneyOrNull(_outdoorPriceSingle.text),
        'acRole': 'outdoor',
      }) as Map;
      final outdoorId = '${outdoor['id']}';
      try {
        created = await api('POST', '/products', {...base, 'pairedProductId': outdoorId}) as Map;
      } catch (e) {
        throw await _cleanupOrphan(outdoorId, e);
      }
      stock = await _recordInitialStock('${created['id']}', outdoorId);
    } else {
      created = await api('POST', '/products', {...base, 'acRole': _mode}) as Map;
      stock = await _recordInitialStock('${created['id']}', null);
    }
    final name = _name.text.trim();
    return (
      text: [
        created['active'] == false ? 'Tersimpan, menunggu harga dari admin.' : 'Produk ditambahkan.',
        if (stock != null) stock.text,
        if (_initialTotalQty == 0) 'Ketuk kartu "$name" di daftar buat isi stok pertamanya.',
      ].join('\n'),
      failed: stock?.failed ?? false,
    );
  }

  /// Stok awal = barang masuk pertama. Gagal tidak membatalkan produk (sudah tersimpan).
  Future<({String text, bool failed})?> _recordInitialStock(String productId, String? outdoorId) async {
    if (_initialTotalQty == 0) return null;
    final buy = _buyPrice.text.trim();
    try {
      await ref.read(productDetailApiProvider)('POST', '/stock/in', {
        'kind': 'product',
        'refId': productId,
        'qty': _initialIndoorQty,
        if (outdoorId != null) ...{
          'outdoorQty': _initialOutdoorQty,
          'pairMode': 'lengkap',
          'outdoorRefId': outdoorId,
        },
        // Modal kosong tidak dikirim (diisi nanti di Modal Barang); 0 dikirim sebagai 0.
        if (buy.isNotEmpty) 'buyPrice': parseRupiahInput(buy),
        'note': 'Stok awal',
        'confirmOverride': true,
      });
      return (text: 'Stok awal tersimpan - QR tiap unit bisa dicetak dari halaman detail produk.', failed: false);
    } catch (e) {
      return (
        text: 'Produk kebuat, tapi stok awal gagal disimpan (${errorMessage(e)}). Isi lewat halaman detail produk.',
        failed: true,
      );
    }
  }

  Future<({String text, bool failed})> _saveEdit() async {
    final api = ref.read(productDetailApiProvider);
    final id = widget.productId!;
    String? pairedId;
    String? orphanId;
    if (_pairPick != null && _outdoorId == null && !_outdoorSide) {
      // Outdoor yang SUDAH ADA dipilih, tidak membuat produk baru.
      pairedId = _pairPick!.id;
    } else if (_outdoorName.text.trim().isNotEmpty) {
      final body = {'name': _outdoorName.text.trim(), 'priceSingle': moneyOrNull(_outdoorPriceSingle.text)};
      if (_outdoorId != null) {
        await api('PATCH', '/products/$_outdoorId', body);
      } else {
        final created = await api('POST', '/products', {...body, 'sellPrice': 0}) as Map;
        pairedId = orphanId = '${created['id']}';
      }
    }
    try {
      await api('PATCH', '/products/$id', {
        ...productBaseBody(_values),
        'active': _active,
        if (pairedId != null) 'pairedProductId': pairedId,
        // Peran hanya untuk produk yang tidak berpasangan (yang berpasangan dikunci server).
        if (_roleEditable && pairedId == null) 'acRole': _roleDraft == 'none' ? null : _roleDraft,
      });
    } catch (e) {
      if (orphanId != null) throw await _cleanupOrphan(orphanId, e);
      rethrow;
    }
    // Sisi Outdoor: pairing dicatat di Indoor (relasi searah), jadi Indoor terpilih yang menunjuk produk ini.
    if (_pairPick != null && _outdoorSide && _roleEditable) {
      try {
        await api('PATCH', '/products/${_pairPick!.id}', {'pairedProductId': id});
      } catch (e) {
        throw _FormError('Perubahan produk tersimpan, tapi pairing gagal: ${errorMessage(e)}');
      }
    }
    return (text: 'Produk diperbarui.', failed: false);
  }

  // ---------------------------------------------------------------- tampilan

  GlobalKey _anchor(String key) => _anchors.putIfAbsent(key, GlobalKey.new);

  /// Kolom + galatnya (teks dari state, bukan validator Form).
  Widget _withError(String key, Widget child) => Column(
        key: _anchor(key),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          child,
          if (_errors[key] != null) ...[
            const SizedBox(height: 4),
            Text(_errors[key]!, key: Key('$key-error'), style: const TextStyle(fontSize: 12, color: AppColors.danger)),
          ],
        ],
      );

  Widget _note(String text, {Key? key, Color color = AppColors.textMuted}) =>
      Text(text, key: key, style: TextStyle(fontSize: 12.5, height: 1.4, color: color));

  /// Kotak centang berlabel. Material transparan supaya efek sentuh tampil di atas latar kartu.
  Widget _check(String key, String label, bool value, ValueChanged<bool>? onChanged) => Material(
        type: MaterialType.transparency,
        child: CheckboxListTile(
          key: Key(key),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(label),
          value: value,
          onChanged: onChanged == null ? null : (v) => onChanged(v ?? false),
        ),
      );

  Widget _row(List<Widget> children) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: children[i]),
          ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    final title = _isEdit ? 'Edit Produk' : 'Tambah Produk';
    if (_loading || _loadError != null) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: _loadError != null
            ? AppErrorState(error: _loadError!, title: 'Gagal memuat data produk', onRetry: _load)
            : const AppSkeletonList(count: 5),
      );
    }
    return AppFormScaffold(
      title: title,
      formKey: _formKey,
      busy: _busy,
      submitLabel: 'Simpan',
      submitKey: const Key('submit'),
      onSubmit: _submit,
      children: [
        _guide(),
        const SizedBox(height: AppSpacing.grid),
        _productCard(),
        const SizedBox(height: AppSpacing.grid),
        _specCard(),
        if (_isEdit && _roleEditable && _outdoorSide) ...[
          const SizedBox(height: AppSpacing.grid),
          _indoorPickCard(),
        ],
        if (_split || (_isEdit && !_isPairTarget && !(_roleEditable && _outdoorSide))) ...[
          const SizedBox(height: AppSpacing.grid),
          _outdoorCard(),
        ],
        if (!_isEdit) ...[
          const SizedBox(height: AppSpacing.grid),
          _initialStockCard(),
        ],
        if (_isEdit) ...[
          const SizedBox(height: AppSpacing.grid),
          _statusCard(),
        ],
      ],
    );
  }

  Widget _guide() => Container(
        key: const Key('form-panduan'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isEdit ? 'Yang diubah di sini' : 'Langkahnya',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textInk),
            ),
            const SizedBox(height: 2),
            _note(_isEdit
                ? 'Nama, spesifikasi, harga, dan pasangan Outdoor. Stok tidak diubah di sini - buka detail produk '
                    'untuk menambah stok.'
                : '1) Pilih Jenis Input. 2) Isi nama dan harga jual. 3) Untuk Split, isi nama Outdoor pasangannya. '
                    '4) Stok awal boleh diisi sekarang atau nanti.'),
          ],
        ),
      );

  Widget _productCard() {
    final enabled = !_busy;
    return AppFormCard(
      title: 'Produk',
      children: [
        if (!_isEdit) ...[
          AppSelectField<String>(
            key: const Key('mode'),
            label: 'Jenis Input',
            value: _mode,
            enabled: enabled,
            helper: 'Pilih "Split" kalau unit ini AC 2-komponen - Indoor & Outdoor langsung dibikin & dipasangkan '
                'sekali simpan, jadi 1 Produk AC (paket).',
            items: [
              for (final e in productModes.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() => _mode = v ?? _mode),
          ),
          const SizedBox(height: kFieldGap),
        ],
        _withError(
          'name',
          AppTextField(
            key: const Key('name'),
            label: _split || _pairedProductId != null ? 'Nama Unit Indoor' : 'Nama',
            required: true,
            hint: 'Contoh: AC Split 1 PK Inverter',
            helper: 'Terisi otomatis dari Merek + Model + PK, boleh diubah sendiri.',
            controller: _name,
            enabled: enabled,
            onChanged: (_) => _nameTouched = true,
          ),
        ),
        const SizedBox(height: kFieldGap),
        _row([
          AppTextField(
              key: const Key('brand'), label: 'Merek', controller: _brand, enabled: enabled, onChanged: _recompose),
          AppTextField(
            key: const Key('model'),
            label: 'Model',
            hint: 'Mis. ASW-12C19',
            controller: _model,
            enabled: enabled,
            onChanged: _recompose,
          ),
        ]),
        const SizedBox(height: kFieldGap),
        _row([
          AppTextField(key: const Key('type'), label: 'Tipe', hint: 'split, dll', controller: _type, enabled: enabled),
          AppTextField(
              key: const Key('category'), label: 'Kategori', hint: 'Opsional', controller: _category, enabled: enabled),
        ]),
        const SizedBox(height: kFieldGap),
        _withError(
          'sellPrice',
          AppMoneyField(
            key: const Key('sellPrice'),
            label: _packagePrice ? 'Harga Jual Paket (Split) - Ritel' : 'Harga Jual Ritel',
            required: true,
            helper: _packagePrice
                ? 'Harga satu unit lengkap (Indoor + Outdoor) untuk pembeli biasa. Ini yang dipakai kasir saat '
                    'menjual sepasang.'
                : 'Harga untuk pembeli biasa (Ritel). Wajib diisi.',
            controller: _sellPrice,
            enabled: enabled,
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(height: kFieldGap),
        _note('Harga khusus untuk pembeli bertipe Installer atau Reseller. Kosongkan kalau tidak ada - kasir lalu '
            'mengisi harganya sendiri saat checkout.'),
        const SizedBox(height: 10),
        // Bertumpuk (web: berdampingan) supaya "Belum diisi" tidak terpotong di lebar HP.
        AppMoneyField(
          key: const Key('priceInstaller'),
          label: 'Harga Installer',
          hint: 'Belum diisi',
          controller: _priceInstaller,
          enabled: enabled,
        ),
        const SizedBox(height: kFieldGap),
        AppMoneyField(
          key: const Key('priceReseller'),
          label: 'Harga Reseller',
          hint: 'Belum diisi',
          controller: _priceReseller,
          enabled: enabled,
        ),
        if (_packagePrice || _isPairTarget) ...[
          const SizedBox(height: kFieldGap),
          AppMoneyField(
            key: const Key('priceSingle'),
            label: _isPairTarget
                ? 'Harga Outdoor Satuan - Ritel (opsional)'
                : 'Harga Indoor Satuan - Ritel (opsional)',
            hint: 'Belum diisi',
            helper: 'Harga kalau unit ini dijual sendiri, bukan sepaket. Kosong = kasir mengetik harganya saat '
                'checkout.',
            controller: _priceSingle,
            enabled: enabled,
          ),
        ],
      ],
    );
  }

  Widget _specCard() {
    final enabled = !_busy;
    return AppFormCard(
      title: 'Spesifikasi',
      subtitle: 'PK = ukuran daya AC (mis. 0.5, 1, 1.5, 2). BTU dan Watt boleh dikosongkan.',
      children: [
        _withError(
          'pk',
          AppNumberField(
            key: const Key('pk'),
            label: 'PK',
            helper: kPkHint,
            decimal: true,
            hint: '1',
            controller: _pk,
            enabled: enabled,
            onChanged: _recompose,
          ),
        ),
        const SizedBox(height: kFieldGap),
        _row([
          _withError(
            'btu',
            AppNumberField(key: const Key('btu'), label: 'BTU', hint: '9000', controller: _btu, enabled: enabled),
          ),
          _withError(
            'watt',
            AppNumberField(key: const Key('watt'), label: 'Watt', hint: '660', controller: _watt, enabled: enabled),
          ),
        ]),
        const SizedBox(height: kFieldGap),
        AppTextField(
          key: const Key('warranty'),
          label: 'Garansi',
          hint: 'Mis. 1 tahun unit, 5 tahun kompresor',
          controller: _warranty,
          enabled: enabled,
        ),
        const SizedBox(height: kFieldGap),
        AppTextField(
            key: const Key('description'), label: 'Deskripsi', maxLines: 3, controller: _description, enabled: enabled),
        const SizedBox(height: 8),
        _check('inverter', 'Inverter', _inverter, enabled ? (v) => setState(() => _inverter = v) : null),
      ],
    );
  }

  Widget _indoorPickCard() => AppFormCard(
        title: 'Pasangkan dengan Indoor',
        subtitle: 'Pilih produk Indoor yang sudah ada. Pairing dicatat di sisi Indoor, dan harga jual satu paket '
            'mengikuti Harga Jual Indoor itu (atur lewat Edit produk Indoor).',
        children: [
          PairPickerField(
            candidates: pairCandidates(_activeProducts, selfId: widget.productId, outdoorSide: true),
            value: _pairPick,
            onChanged: _choosePair,
            placeholder: 'Cari produk Indoor...',
            enabled: !_busy,
          ),
        ],
      );

  Widget _outdoorCard() {
    final enabled = !_busy;
    final canPickExisting = _isEdit && _outdoorId == null;
    return AppFormCard(
      title: 'Unit Outdoor Pasangan',
      subtitle: _isEdit
          ? _outdoorId != null
              ? 'Produk ini punya pasangan Outdoor - ubah namanya di sini kalau perlu. Harga jualnya diatur terpisah '
                  'lewat Edit produk Outdoor itu sendiri.'
              : 'Kosongkan kalau produk ini gak punya pasangan Outdoor. Isi buat bikin & pasangkan Outdoor baru.'
          : 'Isi nama unit Outdoor-nya. Detail lain (merek, PK, BTU, harga jual, dst) bisa dilengkapi belakangan '
              'lewat Edit.',
      children: _outdoorLoading
          ? [_note('Memuat data Outdoor...', key: const Key('outdoor-memuat'))]
          : [
              if (_isEdit && _outdoorId != null) ...[
                Container(
                  key: const Key('outdoor-tidak-bisa-lepas'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.amberSurface,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(color: AppColors.amberBorder),
                  ),
                  child: _note(
                    'Pasangan yang sudah terpasang tidak bisa dilepas atau diganti, karena akan mengacaukan '
                    'perhitungan stok dan modal. Di sini hanya bisa mengubah nama dan harga satuan Outdoor.',
                    color: AppColors.amberInk,
                  ),
                ),
                const SizedBox(height: kFieldGap),
              ],
              if (canPickExisting) ...[
                const Text('Pilih Outdoor yang sudah ada',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textInk)),
                const SizedBox(height: 8),
                PairPickerField(
                  candidates: pairCandidates(_activeProducts, selfId: widget.productId, outdoorSide: false),
                  value: _pairPick,
                  onChanged: _choosePair,
                  placeholder: 'Cari produk Outdoor...',
                  enabled: enabled,
                ),
                const SizedBox(height: 6),
                _note(_pairPick != null
                    ? 'Harga jual Outdoor ini tidak dipakai saat dijual sepasang; harga satu paket ikut Harga Jual '
                        'Indoor di atas.'
                    : 'Atau ketik nama di bawah untuk membuat Outdoor baru.'),
                const SizedBox(height: kFieldGap),
              ],
              if (!(canPickExisting && _pairPick != null)) ...[
                _withError(
                  'outdoor-name',
                  AppTextField(
                    key: const Key('outdoor-name'),
                    label: 'Nama Outdoor',
                    required: _split,
                    hint: 'Contoh: Daikin RZF25 Outdoor',
                    controller: _outdoorName,
                    enabled: enabled,
                  ),
                ),
                const SizedBox(height: kFieldGap),
                AppMoneyField(
                  key: const Key('outdoor-price-single'),
                  label: 'Harga Outdoor Satuan - Ritel (opsional)',
                  hint: 'Belum diisi',
                  controller: _outdoorPriceSingle,
                  enabled: enabled,
                ),
                const SizedBox(height: 10),
              ],
              _note('Harga jual gak perlu diisi di sini - harga jual satu paket AC (Split) 100% ditentukan dari Harga '
                  'Jual Paket di atas. Kalau nanti Indoor atau Outdoor-nya dijual satuan (mis. ganti unit outdoor '
                  'doang), harganya diisi kasir langsung pas checkout di POS.'),
            ],
    );
  }

  Widget _initialStockCard() {
    final enabled = !_busy;
    final total = _initialTotalQty;
    final buy = _buyPrice.text.trim();
    final belowCost = total > 0 && buy.isNotEmpty && parseRupiahInput(buy) >= parseRupiahInput(_sellPrice.text);
    Widget qty(String key, String label, TextEditingController c) => _withError(
          key,
          AppNumberField(
            key: Key(key),
            label: label,
            hint: '0',
            controller: c,
            enabled: enabled,
            onChanged: (_) => setState(() {}),
          ),
        );
    return AppFormCard(
      title: 'Stok Awal (opsional)',
      subtitle: _split
          ? 'Isi jumlah tiap unit yang udah ada di gudang. Modal diisi 1 angka per paket (Indoor + Outdoor). '
              'Kosongin kalau belum ada stok.'
          : 'Isi jumlah unit yang udah ada di gudang. Kosongin kalau belum ada stok.',
      children: [
        if (_split)
          _row([
            qty('stock', 'Stok awal Indoor', _stockIndoor),
            qty('stock-outdoor', 'Stok awal Outdoor', _stockOutdoor),
          ])
        else
          qty('stock', 'Stok awal', _stockIndoor),
        if (total > 0) ...[
          const SizedBox(height: kFieldGap),
          AppMoneyField(
            key: const Key('buyPrice'),
            label: _split ? 'Modal Paket (Indoor + Outdoor)' : 'Modal',
            helper: 'Boleh kosong atau 0. Kosong = modal diisi nanti di Modal Barang.',
            controller: _buyPrice,
            enabled: enabled,
            onChanged: (_) => setState(() {}),
          ),
          if (belowCost) ...[
            const SizedBox(height: 6),
            _note(
              'Modal sama/lebih besar dari harga jual - tetap bisa disimpan, cek lagi angkanya.',
              key: const Key('buyPrice-warning'),
              color: AppColors.danger,
            ),
          ],
        ],
      ],
    );
  }

  Widget _statusCard() => AppFormCard(
        title: 'Status',
        children: [
          if (_roleEditable) ...[
            AppSelectField<String>(
              key: const Key('role'),
              label: 'Peran Unit',
              value: _roleDraft,
              enabled: !_busy,
              helper: 'Nentuin produk ini muncul di tab Indoor atau Outdoor di Kasir (POS).',
              items: [
                for (final e in productRoles.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: _changeRole,
            ),
            const SizedBox(height: 8),
          ],
          _check('active', 'Produk aktif (tampil di POS)', _active, _busy ? null : (v) => setState(() => _active = v)),
        ],
      );
}
