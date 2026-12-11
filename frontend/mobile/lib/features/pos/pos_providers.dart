import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../data/models/member.dart';
import '../../data/models/installation_package.dart';
import '../../data/models/product.dart';
import '../../data/models/sparepart.dart';
import '../master/master_providers.dart';
import '../master/package/package_list_screen.dart' show packageCostPerUnit;
import 'cart_state.dart';

/// State keranjang aktif untuk satu sesi transaksi POS.
///
/// Cara kerjanya SAMA dengan kasir web (`pos/page.tsx`): Split Indoor+Outdoor, unit satuan dari paket, harga manual,
/// tipe pembeli, sparepart utuh/eceran, paket instalasi. Aturan murninya ada di `cart_state.dart` (teruji tanpa UI).
/// Harga & stok sebenarnya tetap diputuskan server saat `POST /pos/checkout`.
class CartNotifier extends Notifier<Cart> {
  @override
  Cart build() => const Cart();

  int _groupSeq = 0;

  void _setLines(List<CartLine> lines) => state = state.copyWith(lines: lines);

  /// Menambah [line] (digabung dengan baris yang sama). Mengembalikan pesan galat bila bentrok cara jual (Split vs
  /// unit satuan untuk produk yang sama), atau null bila berhasil.
  String? addLine(CartLine line) {
    if (line.kind == CartItemKind.product) {
      final split = line.isSplit;
      final clash = modeConflict(state.lines, [line.refId], split: split);
      if (clash != null) return modeConflictMessage(clash, split: split);
    }
    _setLines(mergeCartLine(state.lines, line));
    return null;
  }

  /// Produk biasa (tanpa pasangan, atau unit Indoor/Outdoor yang berdiri sendiri).
  String? addProduct(Product p) => addLine(productLine(p, state.tier));

  /// Paket Split: Indoor + Outdoor sekaligus, qty selalu sama.
  String? addSplit(Product indoor, Product outdoor) {
    final clash = modeConflict(state.lines, [indoor.id, outdoor.id], split: true);
    if (clash != null) return modeConflictMessage(clash, split: true);
    _groupSeq++;
    final key = '${DateTime.now().microsecondsSinceEpoch}-$_groupSeq';
    _setLines([...state.lines, ...splitLines(indoor, outdoor, state.tier, key)]);
    return null;
  }

  /// Indoor saja / Outdoor saja dari produk berpasangan (harga diisi kasir).
  String? addSingleUnit(Product p) => addLine(singleUnitLine(p, state.tier));

  String? addSparepart(Sparepart s, {String? saleKind}) => addLine(sparepartLine(s, state.tier, saleKind: saleKind));

  /// Qty baris [index] (pasangan Split ikut, dibatasi stok). Qty <= 0 diabaikan; pakai [removeAt] untuk menghapus.
  void setQty(int index, num qty) => _setLines(setLineQty(state.lines, index, qty));

  /// Qty sparepart diketik (eceran boleh pecahan 2 desimal, utuh bulat).
  void setQtyExact(int index, num qty) => _setLines(setLineQtyExact(state.lines, index, qty));

  /// Hapus baris [index]; pasangan Split ikut terhapus.
  void removeAt(int index) => _setLines(removeLine(state.lines, index));

  /// Harga jual manual baris produk (dikirim sebagai `unitPriceOverride`).
  void setUnitPrice(int index, int value) {
    final lines = [...state.lines];
    lines[index] = lines[index].copyWith(unitPrice: value < 0 ? 0 : value, priceEdited: true);
    _setLines(lines);
  }

  /// Pemasangan baris product ke-[index]. [enabled] ikut ke pasangan Split. [technicianIds] (maks 5) hanya
  /// diterapkan bila diisi; daftar kosong = "Belum ditentukan".
  void setInstallation(int index, {bool? enabled, String? roomLocation, List<String>? technicianIds}) {
    var lines = state.lines;
    if (enabled != null) lines = setLineInstallation(lines, index, enabled);
    if (roomLocation != null || technicianIds != null) {
      lines = [...lines];
      lines[index] = lines[index].copyWith(roomLocation: roomLocation, technicianIds: technicianIds);
    }
    _setLines(lines);
  }

  /// Paket instalasi baris [index]; null = tanpa paket.
  void setPackage(int index, InstallationPackage? pkg) {
    final lines = [...state.lines];
    lines[index] = pkg == null
        ? lines[index].copyWith(clearPackage: true)
        : lines[index].copyWith(packageId: pkg.id, packageCostPerUnit: packageCostPerUnit(pkg));
    _setLines(lines);
  }

  void setDiscount(int value) => state = state.copyWith(discount: value);

  void setDiscountReason(String value) => state = state.copyWith(discountReason: value);

  void setTaxPercent(double value) => state = state.copyWith(taxPercent: value);

  void setTransportFee(int value) => state = state.copyWith(transportFee: value);

  void setCustomer({String? name, String? phone, String? address}) {
    state = state.copyWith(customerName: name, customerPhone: phone, customerAddress: address);
  }

  /// Menyesuaikan keranjang ke tipe pembeli [next]. Mengembalikan nama barang yang dikeluarkan (Jasa / sparepart tanpa
  /// harga tipe itu) untuk diberitahukan ke kasir; null bila keranjang tidak berubah.
  List<String>? _applyTier(String next) {
    if (next == state.tier) return null;
    final res = applyTierToLines(
      state.lines,
      next,
      products: ref.read(productListProvider).valueOrNull ?? const [],
      spareparts: ref.read(sparepartListProvider).valueOrNull ?? const [],
    );
    _setLines(res.lines);
    return res.dropped;
  }

  /// Tipe pembeli untuk pelanggan BARU. Mengembalikan barang yang dikeluarkan (lihat [_applyTier]).
  List<String>? setNewMemberTier(String tier) {
    final dropped = state.memberId.isEmpty ? _applyTier(tier) : null;
    state = state.copyWith(newMemberTier: tier);
    return dropped;
  }

  /// Memilih member terdaftar sebagai pelanggan: data pelanggan dari master member, dikirim dengan `memberId`, dan
  /// harga keranjang mengikuti tipe pembeli member itu.
  List<String>? selectMember(Member member) {
    final tier = kPriceTiers.contains(member.priceTier) ? member.priceTier : 'retail';
    final dropped = _applyTier(tier);
    state = state.copyWith(
      memberId: member.id,
      memberTier: tier,
      customerName: member.name,
      customerPhone: member.phone,
      customerAddress: member.address,
    );
    return dropped;
  }

  /// Melepas pilihan member (kembali ke pelanggan baru Ritel). Kode voucher ikut dikosongkan: voucher menempel ke
  /// satu member.
  List<String>? clearMember() {
    final dropped = _applyTier('retail');
    state = state.copyWith(
      clearMember: true,
      newMemberTier: 'retail',
      customerName: '',
      customerPhone: '',
      customerAddress: '',
      voucherCode: '',
    );
    return dropped;
  }

  void setNotes(String value) => state = state.copyWith(notes: value);

  void setVoucherCode(String value) => state = state.copyWith(voucherCode: value);

  /// Mengosongkan keranjang. Dipanggil setelah checkout sukses.
  void clear() => state = const Cart();
}

final cartProvider = NotifierProvider<CartNotifier, Cart>(CartNotifier.new);

/// Teknisi aktif untuk dropdown pemasangan/penugasan, dari `GET /users`.
/// Endpoint itu khusus admin (aturan web: kasir tidak memilih teknisi), jadi
/// 403 untuk peran lain dibaca sebagai daftar kosong ("Belum ditentukan").
final techniciansProvider =
    StreamProvider<List<({String uid, String name})>>((ref) async* {
  try {
    final rows = await const ApiClient().get('/users') as List;
    yield [
      for (final r in rows.cast<Map>())
        if (r['role'] == 'teknisi' && r['active'] == true)
          (uid: r['id'] as String, name: (r['displayName'] as String?) ?? ''),
    ];
  } on NestApiException catch (e) {
    if (e.statusCode != 403) rethrow;
    yield const [];
  }
});

/// Peringatan "jual di bawah/pas modal" dari server (`CheckoutWarning`).
class CheckoutWarning {
  const CheckoutWarning({
    required this.name,
    required this.buyPrice,
    required this.sellPrice,
    required this.discount,
    required this.effectivePrice,
  });
  final String name;
  final int buyPrice;
  final int sellPrice;
  final int discount;
  final int effectivePrice;
}

/// Peringatan "jual 1 unit dari paket AC" (`SingleUnitWarning`): modal dicatat per paket.
class SingleUnitWarning {
  const SingleUnitWarning({
    required this.name,
    required this.unitRole,
    required this.packageName,
    required this.packageBuyPrice,
    required this.sellPrice,
    required this.qty,
  });
  final String name;
  final String unitRole;
  final String packageName;
  final int? packageBuyPrice; // null = modal belum diisi
  final int sellPrice;
  final num qty;
}

/// Hasil `POST /pos/checkout`. `confirm_required` (HTTP 200) = transaksi BELUM dibuat; kasir harus menyetujui
/// peringatan lalu mengirim ulang dengan `confirmOverride: true` (sama dengan dialog di kasir web).
class CheckoutResult {
  const CheckoutResult.ok({required this.invoiceId, required this.invoiceNumber})
      : confirmRequired = false,
        warnings = const [],
        singleUnitWarnings = const [];
  const CheckoutResult.confirm({required this.warnings, required this.singleUnitWarnings})
      : confirmRequired = true,
        invoiceId = '',
        invoiceNumber = '';

  final bool confirmRequired;
  final String invoiceId;
  final String invoiceNumber;
  final List<CheckoutWarning> warnings;
  final List<SingleUnitWarning> singleUnitWarnings;
}

/// Memanggil `POST /pos/checkout`. Dipisah sebagai provider agar mudah di-override fake pada widget test.
final checkoutCallerProvider = Provider<Future<CheckoutResult> Function(Map<String, dynamic>)>((ref) {
  const api = ApiClient();
  return (payload) => sendCheckout(api.post, payload);
});

int _int(Object? v) => (v is num ? v : num.tryParse('$v') ?? 0).round();

/// Dipisah dari [checkoutCallerProvider] agar testable; [post] adalah `ApiClient.post` sungguhan atau fake.
Future<CheckoutResult> sendCheckout(
  Future<dynamic> Function(String path, {Object? body}) post,
  Map<String, dynamic> payload,
) async {
  final data = await post('/pos/checkout', body: payload) as Map;
  if (data['status'] == 'confirm_required') {
    return CheckoutResult.confirm(
      warnings: [
        for (final w in (data['warnings'] as List? ?? const []).cast<Map>())
          CheckoutWarning(
            name: '${w['name'] ?? ''}',
            buyPrice: _int(w['buyPrice']),
            sellPrice: _int(w['sellPrice']),
            discount: _int(w['discount']),
            effectivePrice: _int(w['effectivePrice']),
          ),
      ],
      singleUnitWarnings: [
        for (final w in (data['singleUnitWarnings'] as List? ?? const []).cast<Map>())
          SingleUnitWarning(
            name: '${w['name'] ?? ''}',
            unitRole: '${w['unitRole'] ?? ''}',
            packageName: '${w['packageName'] ?? ''}',
            packageBuyPrice: w['packageBuyPrice'] == null ? null : _int(w['packageBuyPrice']),
            sellPrice: _int(w['sellPrice']),
            qty: (w['qty'] as num?) ?? 1,
          ),
      ],
    );
  }
  return CheckoutResult.ok(
    invoiceId: (data['invoiceId'] as String?) ?? '',
    invoiceNumber: (data['invoiceNumber'] as String?) ?? '',
  );
}
