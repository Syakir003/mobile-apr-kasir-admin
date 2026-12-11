import '../../core/utils/currency.dart';
import '../../core/utils/phone.dart';
import '../../data/models/product.dart';
import '../../data/models/sparepart.dart';

// Pemakai lama mengimpor `formatRupiah` dari sini; diteruskan agar impor
// `cart_state.dart` di layar POS tetap cukup.
export '../../core/utils/currency.dart' show formatRupiah;

/// Jenis baris keranjang, sesuai `CheckoutItemDto.kind` di backend (`pos/dto/checkout.dto.ts`).
enum CartItemKind { product, sparepart, service }

/// Tipe pembeli (`PriceTier` backend). Retail = harga jual biasa; Installer/Reseller memakai harga tipe masing-masing
/// dan hanya boleh membeli AC + Sparepart (tanpa Jasa dan tanpa pemasangan).
const kPriceTiers = <String>['retail', 'installer', 'reseller'];
const kTierLabels = <String, String>{'retail': 'Ritel', 'installer': 'Installer', 'reseller': 'Reseller'};

/// Satu baris keranjang POS. Logika SAMA dengan kasir web (`epos-frontend-web/src/app/(dashboard)/pos/page.tsx`,
/// `CartLine`): harga di sini pratinjau, server tetap yang menghitung harga akhir; yang dikirim hanya harga manual
/// (lihat [buildCheckoutPayload] → `unitPriceOverride`).
class CartLine {
  const CartLine({
    required this.kind,
    required this.refId,
    required this.name,
    required this.unit,
    required this.unitPrice,
    required this.qty,
    this.availableStock,
    this.withInstallation = false,
    this.roomLocation = '',
    this.technicianIds = const [],
    this.packageId,
    this.packageCostPerUnit = 0,
    this.pairGroupKey,
    this.pairRole,
    this.priceNeedsInput = false,
    this.singleUnit = false,
    this.catalogPriced = false,
    this.priceEdited = false,
    this.saleKind,
  });

  final CartItemKind kind;
  final String refId;
  final String name;
  final String unit;
  final int unitPrice;
  final num qty;

  /// Batas tombol "+" (stok saat baris ditambahkan). Hanya pengaman tampilan; stok sebenarnya dicek server.
  final num? availableStock;
  final bool withInstallation;
  final String roomLocation;

  /// Teknisi pemasangan baris ini (semua setara, maks 5); kosong = "Belum ditentukan".
  final List<String> technicianIds;

  /// Paket instalasi untuk SEMUA unit baris ini (opsional). [packageCostPerUnit] = biaya paket per unit saat dipilih,
  /// untuk pratinjau total (server menambahkan item paket sebagai baris tagihan sendiri).
  final String? packageId;
  final int packageCostPerUnit;

  /// Paket Split: baris Indoor dan Outdoor yang ditambahkan bersama berbagi [pairGroupKey]; qty selalu sama dan
  /// dihapus bersamaan. Outdoor Rp 0 (ikut harga paket di baris Indoor).
  final String? pairGroupKey;
  final String? pairRole; // 'indoor' | 'outdoor'

  /// Harga perlu diisi kasir (unit satuan dari paket, atau harga tipe pembeli belum ada). Kosong = Rp 0.
  final bool priceNeedsInput;

  /// Indoor saja / Outdoor saja dari produk berpasangan.
  final bool singleUnit;

  /// Harga dari katalog (ikut berubah saat tipe pembeli berganti).
  final bool catalogPriced;

  /// Kasir mengetik harganya sendiri.
  final bool priceEdited;

  /// Sparepart mode konversi/gabungan: 'utuh' (qty per packUnit, bulat) atau 'eceran' (satuan kecil).
  final String? saleKind;

  bool get isSplit => pairGroupKey != null;
  bool get isSplitOutdoor => pairGroupKey != null && pairRole == 'outdoor';

  /// Subtotal baris: `round(qty * unitPrice)`, sama seperti rumus server.
  int get lineTotal => (qty * unitPrice).round();

  /// Biaya paket instalasi baris ini (per unit × qty) bila dipasang.
  int get packageTotal => withInstallation && packageId != null ? packageCostPerUnit * qty.round() : 0;

  CartLine copyWith({
    String? name,
    String? unit,
    int? unitPrice,
    num? qty,
    bool? withInstallation,
    String? roomLocation,
    List<String>? technicianIds,
    String? packageId,
    int? packageCostPerUnit,
    bool clearPackage = false,
    bool? priceNeedsInput,
    bool? priceEdited,
  }) {
    return CartLine(
      kind: kind,
      refId: refId,
      name: name ?? this.name,
      unit: unit ?? this.unit,
      unitPrice: unitPrice ?? this.unitPrice,
      qty: qty ?? this.qty,
      availableStock: availableStock,
      withInstallation: withInstallation ?? this.withInstallation,
      roomLocation: roomLocation ?? this.roomLocation,
      technicianIds: technicianIds ?? this.technicianIds,
      packageId: clearPackage ? null : (packageId ?? this.packageId),
      packageCostPerUnit: clearPackage ? 0 : (packageCostPerUnit ?? this.packageCostPerUnit),
      pairGroupKey: pairGroupKey,
      pairRole: pairRole,
      priceNeedsInput: priceNeedsInput ?? this.priceNeedsInput,
      singleUnit: singleUnit,
      catalogPriced: catalogPriced,
      priceEdited: priceEdited ?? this.priceEdited,
      saleKind: saleKind,
    );
  }
}

/// Keranjang POS untuk satu sesi transaksi. Diskon (Rp) + pajak (%) + transport berlaku level transaksi.
class Cart {
  const Cart({
    this.lines = const [],
    this.discount = 0,
    this.discountReason = '',
    this.taxPercent = 0,
    this.transportFee = 0,
    this.memberId = '',
    this.memberTier = 'retail',
    this.newMemberTier = 'retail',
    this.customerName = '',
    this.customerPhone = '',
    this.customerAddress = '',
    this.notes = '',
    this.voucherCode = '',
  });

  final List<CartLine> lines;
  final int discount;

  /// Wajib diisi bila ada diskon (ditolak server tanpa alasan).
  final String discountReason;
  final double taxPercent;
  final int transportFee;
  final String voucherCode;

  /// Member yang dipilih dari daftar (kosong = pelanggan baru). Dikirim sebagai `customer.memberId` supaya server
  /// memakai member itu langsung (bukan mencocokkan nomor HP), sama seperti web.
  final String memberId;

  /// Tipe pembeli member terpilih (dari data member).
  final String memberTier;

  /// Tipe pembeli untuk pelanggan BARU (dipilih kasir, bawaan Ritel).
  final String newMemberTier;
  final String customerName;
  final String customerPhone;
  final String customerAddress;
  final String notes;

  /// Tipe pembeli yang berlaku untuk keranjang ini.
  String get tier => memberId.isNotEmpty ? memberTier : newMemberTier;
  bool get nonRetail => tier != 'retail';

  /// [clearMember]: set true untuk melepas pilihan member (kembali ke mode pelanggan baru).
  Cart copyWith({
    List<CartLine>? lines,
    int? discount,
    String? discountReason,
    double? taxPercent,
    int? transportFee,
    String? memberId,
    String? memberTier,
    String? newMemberTier,
    String? customerName,
    String? customerPhone,
    String? customerAddress,
    String? notes,
    String? voucherCode,
    bool clearMember = false,
  }) {
    return Cart(
      lines: lines ?? this.lines,
      discount: discount ?? this.discount,
      discountReason: discountReason ?? this.discountReason,
      taxPercent: taxPercent ?? this.taxPercent,
      transportFee: transportFee ?? this.transportFee,
      memberId: clearMember ? '' : (memberId ?? this.memberId),
      memberTier: clearMember ? 'retail' : (memberTier ?? this.memberTier),
      newMemberTier: newMemberTier ?? this.newMemberTier,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      customerAddress: customerAddress ?? this.customerAddress,
      notes: notes ?? this.notes,
      voucherCode: voucherCode ?? this.voucherCode,
    );
  }
}

// ---------------------------------------------------------------------------
// Harga per tipe pembeli (sama dengan productPrice/sparepartPrice/singleUnitPrice di kasir web).

/// Harga produk untuk [tier]; null = harga tipe itu belum diisi.
int? productTierPrice(Product p, String tier) => switch (tier) {
      'installer' => p.priceInstaller,
      'reseller' => p.priceReseller,
      _ => p.sellPrice,
    };

/// Harga sparepart untuk [tier] dan cara jual [saleKind]; null = belum diisi.
int? sparepartTierPrice(Sparepart s, String? saleKind, String tier) {
  final utuh = saleKind == 'utuh';
  return switch (tier) {
    'installer' => utuh ? s.pricePackInstaller : s.priceInstaller,
    'reseller' => utuh ? s.pricePackReseller : s.priceReseller,
    _ => utuh ? s.sellPricePack : s.sellPrice,
  };
}

/// Harga awal Indoor/Outdoor yang dijual satuan dari paket: Harga Satuan (Ritel) bila diisi; tipe lain diisi kasir.
int? singleUnitPrice(Product p, String tier) =>
    tier == 'retail' && (p.priceSingle ?? 0) > 0 ? p.priceSingle : null;

/// Produk perlu harga dari kasir: harga tipe kosong, atau unit ber-peran tanpa harga jual.
bool productNeedsInput(Product p, int? price) => price == null || (p.acRole != null && price <= 0);

/// Sparepart dengan cara jual Utuh + Eceran (mode konversi/gabungan, isi kemasan dan harga utuh terisi).
bool sparepartHasPackSale(Sparepart s) =>
    (s.trackingMode == 'konversi' || s.trackingMode == 'gabungan') &&
    s.packUnit.isNotEmpty &&
    (s.packSize ?? 0) > 0 &&
    s.hasPackPrice;

/// Stok sparepart yang bisa dijual kasir: stok fisik dikurangi yang sudah dipesan teknisi (2 desimal).
num sparepartAvailable(Sparepart s) {
  if (s.reserved <= 0) return s.stock;
  final v = ((s.stock - s.reserved) * 100).round() / 100;
  return v < 0 ? 0 : v;
}

// ---------------------------------------------------------------------------
// Pembuat baris (sama dengan addProductLine/addPairedProductLines/addIndoorOnlyLine/addOutdoorOnlyLine di web).

CartLine productLine(Product p, String tier) {
  final price = productTierPrice(p, tier);
  return CartLine(
    kind: CartItemKind.product,
    refId: p.id,
    name: p.name,
    unit: 'unit',
    unitPrice: price ?? 0,
    qty: 1,
    availableStock: p.stock,
    catalogPriced: true,
    priceNeedsInput: productNeedsInput(p, price),
  );
}

/// Paket Split: Indoor (harga paket) + Outdoor (Rp 0), qty dibatasi stok sisi yang paling sedikit.
List<CartLine> splitLines(Product indoor, Product outdoor, String tier, String groupKey) {
  final cap = indoor.stock < outdoor.stock ? indoor.stock : outdoor.stock;
  final splitCap = cap < 0 ? 0 : cap;
  final price = productTierPrice(indoor, tier);
  return [
    CartLine(
      kind: CartItemKind.product,
      refId: indoor.id,
      name: indoor.name,
      unit: 'unit',
      unitPrice: price ?? 0,
      qty: 1,
      availableStock: splitCap,
      catalogPriced: true,
      priceNeedsInput: price == null,
      pairGroupKey: groupKey,
      pairRole: 'indoor',
    ),
    CartLine(
      kind: CartItemKind.product,
      refId: outdoor.id,
      name: outdoor.name,
      unit: 'unit',
      unitPrice: 0,
      qty: 1,
      availableStock: splitCap,
      pairGroupKey: groupKey,
      pairRole: 'outdoor',
    ),
  ];
}

/// Indoor saja / Outdoor saja dari produk berpasangan: harga awal Harga Satuan (bila ada), selebihnya diisi kasir.
CartLine singleUnitLine(Product p, String tier) => CartLine(
      kind: CartItemKind.product,
      refId: p.id,
      name: p.name,
      unit: 'unit',
      unitPrice: singleUnitPrice(p, tier) ?? 0,
      qty: 1,
      availableStock: p.stock,
      priceNeedsInput: true,
      singleUnit: true,
    );

/// Sparepart: [saleKind] null untuk sparepart biasa; 'utuh'/'eceran' untuk mode konversi/gabungan.
CartLine sparepartLine(Sparepart s, String tier, {String? saleKind}) {
  final utuh = saleKind == 'utuh';
  final available = sparepartAvailable(s);
  return CartLine(
    kind: CartItemKind.sparepart,
    refId: s.id,
    name: s.name,
    unit: utuh ? s.packUnit : s.unit,
    unitPrice: sparepartTierPrice(s, saleKind, tier) ?? 0,
    qty: 1,
    availableStock: utuh ? (available / (s.packSize ?? 1)).floor() : null,
    catalogPriced: true,
    saleKind: saleKind,
  );
}

// ---------------------------------------------------------------------------

/// Kunci baris (`lineKey` di PosService): sparepart jual utuh punya kunci sendiri.
String lineMatchKey(CartLine l) =>
    l.kind == CartItemKind.sparepart && l.saleKind == 'utuh' ? '${l.kind.name}:${l.refId}:utuh' : '${l.kind.name}:${l.refId}';

/// Baris produk [refId] yang sudah ada di keranjang dengan cara jual berbeda (Split vs satuan). Server menolak item
/// duplikat, dan penggabungan diam-diam membuat Outdoor gratis / Indoor kelebihan. Null = tidak bentrok.
CartLine? modeConflict(List<CartLine> lines, List<String> refIds, {required bool split}) {
  for (final l in lines) {
    if (l.kind == CartItemKind.product && refIds.contains(l.refId) && l.isSplit != split) return l;
  }
  return null;
}

/// Pesan untuk [modeConflict], sama dengan teks web.
String modeConflictMessage(CartLine clash, {required bool split}) =>
    '${clash.name} sudah ada di keranjang sebagai ${split ? 'unit satuan' : 'bagian Split'}. Hapus dulu baris itu, '
    'atau selesaikan transaksinya, baru tambah yang ini.';

/// Menggabungkan [line] ke [lines]: baris dengan kunci sama ditambah qty-nya (dibatasi stok). Server menolak item
/// duplikat, jadi baris di keranjang harus unik per kunci.
List<CartLine> mergeCartLine(List<CartLine> lines, CartLine line) {
  final idx = lines.indexWhere((l) => lineMatchKey(l) == lineMatchKey(line));
  if (idx == -1) return [...lines, line];
  final merged = [...lines];
  final existing = merged[idx];
  final sum = existing.qty + line.qty;
  final cap = existing.availableStock;
  merged[idx] = existing.copyWith(qty: cap != null && sum > cap ? cap : sum);
  return merged;
}

/// Qty baris [index] diubah; pasangan Split ikut berubah, dibatasi stok. Qty <= 0 diabaikan.
List<CartLine> setLineQty(List<CartLine> lines, int index, num qty) {
  if (qty <= 0 || index >= lines.length) return lines;
  final target = lines[index];
  return [
    for (final l in lines)
      if (identical(l, target) || (target.pairGroupKey != null && l.pairGroupKey == target.pairGroupKey))
        l.copyWith(qty: l.availableStock != null && qty > l.availableStock! ? l.availableStock : qty)
      else
        l,
  ];
}

/// Qty sparepart diketik: utuh dibulatkan ke bawah, eceran 2 desimal; dibatasi stok.
List<CartLine> setLineQtyExact(List<CartLine> lines, int index, num qty) {
  if (!(qty > 0) || index >= lines.length) return lines;
  final l = lines[index];
  final rounded = l.saleKind == 'utuh' ? qty.truncate() : (qty * 100).round() / 100;
  if (!(rounded > 0)) return lines;
  final capped = l.availableStock != null && rounded > l.availableStock! ? l.availableStock! : rounded;
  return [for (var i = 0; i < lines.length; i++) i == index ? lines[i].copyWith(qty: capped) : lines[i]];
}

/// Hapus baris [index]; pasangan Split ikut terhapus (tidak boleh tersisa Indoor/Outdoor saja).
List<CartLine> removeLine(List<CartLine> lines, int index) {
  if (index >= lines.length) return lines;
  final target = lines[index];
  return [
    for (final l in lines)
      if (!identical(l, target) && !(target.pairGroupKey != null && l.pairGroupKey == target.pairGroupKey)) l,
  ];
}

/// Nyalakan/matikan pemasangan baris [index]; pasangan Split ikut.
List<CartLine> setLineInstallation(List<CartLine> lines, int index, bool value) {
  if (index >= lines.length) return lines;
  final target = lines[index];
  return [
    for (final l in lines)
      if (identical(l, target) || (target.pairGroupKey != null && l.pairGroupKey == target.pairGroupKey))
        l.copyWith(withInstallation: value)
      else
        l,
  ];
}

/// Tipe pembeli berganti: harga katalog dihitung ulang; untuk Installer/Reseller baris Jasa dan pemasangan dibuang,
/// sparepart tanpa harga tipe itu dikeluarkan. Sama dengan `applyTier` di web. [dropped] = nama yang dikeluarkan.
({List<CartLine> lines, List<String> dropped}) applyTierToLines(
  List<CartLine> lines,
  String next, {
  required List<Product> products,
  required List<Sparepart> spareparts,
}) {
  final dropped = <String>[];
  final out = <CartLine>[];
  for (final l in lines) {
    if (next != 'retail' && l.kind == CartItemKind.service) {
      dropped.add(l.name);
      continue;
    }
    var line = next != 'retail' ? l.copyWith(withInstallation: false, roomLocation: '', clearPackage: true) : l;
    if (line.singleUnit && line.kind == CartItemKind.product) {
      if (!line.priceEdited) {
        final p = _find(products, line.refId);
        line = line.copyWith(unitPrice: p == null ? 0 : (singleUnitPrice(p, next) ?? 0));
      }
    } else if (line.catalogPriced && line.kind == CartItemKind.product) {
      final p = _find(products, line.refId);
      if (p != null) {
        final price = productTierPrice(p, next);
        line = line.copyWith(unitPrice: price ?? 0, priceEdited: false, priceNeedsInput: productNeedsInput(p, price));
      }
    } else if (line.catalogPriced && line.kind == CartItemKind.sparepart) {
      final s = _find(spareparts, line.refId);
      final price = s == null ? null : sparepartTierPrice(s, line.saleKind, next);
      if (price == null) {
        dropped.add(line.name);
        continue;
      }
      line = line.copyWith(unitPrice: price);
    }
    out.add(line);
  }
  return (lines: out, dropped: dropped);
}

T? _find<T>(List<T> list, String id) {
  for (final x in list) {
    if ((x as dynamic).id == id) return x;
  }
  return null;
}

// ---------------------------------------------------------------------------

/// Menghitung total keranjang, IDENTIK dengan `computeTotals` backend dan pratinjau web:
/// `subtotal = sum(round(qty * unitPrice)) + biaya paket instalasi`; `taxBase = subtotal - discount`;
/// `taxAmount = round(taxBase * taxPercent / 100)`; `grandTotal = taxBase + taxAmount + transportFee`.
({int subtotal, int taxAmount, int grandTotal}) computeCartTotals(Cart cart) {
  final subtotal = cartSubtotal(cart.lines);
  // Diskon melebihi subtotal dikunci di form; dijepit supaya pratinjau tidak negatif selama mengetik.
  final taxBase = (subtotal - cart.discount).clamp(0, subtotal);
  final taxAmount = (taxBase * cart.taxPercent / 100).round();
  final grandTotal = taxBase + taxAmount + cart.transportFee;
  return (subtotal: subtotal, taxAmount: taxAmount, grandTotal: grandTotal);
}

int cartSubtotal(List<CartLine> lines) =>
    lines.fold<int>(0, (sum, l) => sum + l.lineTotal + l.packageTotal);

/// Pesan kesalahan diskon, atau null bila sah.
String? cartDiscountError(Cart cart) {
  if (cart.discount < 0) return 'Diskon tidak boleh negatif';
  final subtotal = cartSubtotal(cart.lines);
  if (cart.discount > subtotal) return 'Diskon melebihi subtotal (${formatRupiah(subtotal)})';
  return null;
}

/// Ada baris yang harganya belum diisi kasir (dihitung Rp 0; tidak memblokir checkout, hanya pengingat).
bool hasUnpricedLine(Cart cart) => cart.lines.any((l) => l.priceNeedsInput && l.unitPrice <= 0);

/// Membangun body `POST /pos/checkout` (`CheckoutDto`) dari [cart], SAMA dengan kasir web:
/// - `customer.memberId` bila member dipilih; `priceTier` hanya untuk pelanggan baru.
/// - `unitPriceOverride` hanya untuk harga manual (bukan katalog, diedit kasir, atau belum diisi = Rp 0).
/// - Outdoor Split menunjuk Indoor-nya lewat `pairedWithItemIndex`.
/// - `installations[].itemIndexes`: satu entri per unit; Split = [indoor, outdoor] (satu unit AC, satu barcode).
/// - [confirmOverride] dikirim setelah kasir menyetujui peringatan "di bawah modal"/"unit satuan dari paket".
Map<String, dynamic> buildCheckoutPayload(Cart cart, {bool confirmOverride = false}) {
  final memberSelected = cart.memberId.isNotEmpty;
  final customer = <String, dynamic>{
    'name': cart.customerName.trim(),
    'phone': memberSelected ? cart.customerPhone : normalizePhone(cart.customerPhone),
  };
  final address = cart.customerAddress.trim();
  if (address.isNotEmpty) customer['address'] = address;
  if (memberSelected) {
    customer['memberId'] = cart.memberId;
  } else {
    customer['priceTier'] = cart.newMemberTier;
  }

  final lines = cart.lines;
  final items = <Map<String, dynamic>>[];
  for (final l in lines) {
    final item = <String, dynamic>{'kind': l.kind.name, 'refId': l.refId, 'qty': l.qty};
    if (l.kind == CartItemKind.product && (!l.catalogPriced || l.priceEdited || l.priceNeedsInput)) {
      item['unitPriceOverride'] = l.unitPrice;
    }
    if (l.kind == CartItemKind.sparepart && l.saleKind != null) item['saleKind'] = l.saleKind;
    if (l.isSplitOutdoor) {
      final indoor = lines.indexWhere((o) => o.pairGroupKey == l.pairGroupKey && o.pairRole == 'indoor');
      if (indoor >= 0) item['pairedWithItemIndex'] = indoor;
    }
    items.add(item);
  }

  final installations = <Map<String, dynamic>>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.kind != CartItemKind.product || !line.withInstallation || line.isSplitOutdoor) continue;
    final outdoor = line.pairGroupKey == null
        ? -1
        : lines.indexWhere((o) => o.pairGroupKey == line.pairGroupKey && o.pairRole == 'outdoor');
    final itemIndexes = outdoor >= 0 ? [i, outdoor] : [i];
    for (var j = 0; j < line.qty.round(); j++) {
      final inst = <String, dynamic>{'itemIndexes': itemIndexes};
      final room = line.roomLocation.trim();
      if (room.isNotEmpty) inst['roomLocation'] = room;
      if (line.packageId != null) inst['packageId'] = line.packageId;
      if (line.technicianIds.isNotEmpty) inst['technicianIds'] = line.technicianIds;
      installations.add(inst);
    }
  }

  final payload = <String, dynamic>{
    'customer': customer,
    'items': items,
    'discount': cart.discount,
    'taxPercent': cart.taxPercent,
    'transportFee': cart.transportFee,
  };
  if (cart.discount > 0) payload['discountReason'] = cart.discountReason.trim();
  final notes = cart.notes.trim();
  if (notes.isNotEmpty) payload['notes'] = notes;
  if (installations.isNotEmpty) payload['installations'] = installations;
  final voucherCode = cart.voucherCode.trim();
  if (voucherCode.isNotEmpty) payload['voucherCode'] = voucherCode.toUpperCase();
  if (confirmOverride) payload['confirmOverride'] = true;
  return payload;
}
