import '../../core/utils/num_parse.dart';

/// Sparepart / material master. Uang dalam rupiah (int); stok bisa pecahan (num).
class Sparepart {
  const Sparepart({
    this.id = '',
    required this.name,
    required this.sku,
    required this.category,
    required this.unit,
    required this.buyPrice,
    required this.sellPrice,
    required this.stock,
    required this.minStock,
    this.active = true,
    this.trackingMode = 'biasa',
    this.packUnit = '',
    this.packSize,
    this.sellPricePack = 0,
    this.pendingPrice = false,
    this.priceInstaller,
    this.priceReseller,
    this.pricePackInstaller,
    this.pricePackReseller,
    this.reserved = 0,
    this.hasPackPrice = false,
  });

  final String id;
  final String name;
  final String sku;
  final String category;
  final String unit;
  final int buyPrice;
  final int sellPrice;
  final num stock;
  final num minStock;
  final bool active;

  /// 'biasa' | 'gabungan' | 'konversi' | 'gulungan'. Dikirim ke server hanya saat membuat baru
  /// (`sparepartCreateBody`); dibaca dari server untuk tampilan daftar (2026-12).
  final String trackingMode;
  final String packUnit; // tabung, roll, dus
  final num? packSize; // isi per packUnit, dalam [unit]
  final int sellPricePack;

  /// Didaftarkan gudang, harga belum lengkap (aturan sama dengan server).
  final bool pendingPrice;

  /// Harga tipe pembeli (null = belum diisi / tidak dikirim ke gudang). Hanya untuk tampilan.
  final int? priceInstaller;
  final int? priceReseller;

  /// Harga jual UTUH (per [packUnit]) tipe Installer/Reseller; null = belum diisi.
  final int? pricePackInstaller;
  final int? pricePackReseller;

  /// Qty yang sudah dipesan teknisi (pengajuan disetujui, belum dipakai). Stok tersedia kasir = [stock] - [reserved].
  final num reserved;

  /// `sell_price_pack` terisi di server (null = belum diisi). Kasir web memakai ini untuk memecah kartu Utuh/Eceran.
  final bool hasPackPrice;

  factory Sparepart.fromMap(String id, Map<String, dynamic> data) {
    return Sparepart(
      id: id,
      name: (data['name'] as String?) ?? '',
      sku: (data['sku'] as String?) ?? '',
      category: (data['category'] as String?) ?? '',
      unit: (data['unit'] as String?) ?? '',
      buyPrice: numFromNest(data['buy_price'])?.toInt() ?? 0,
      sellPrice: numFromNest(data['sell_price'])?.toInt() ?? 0,
      stock: numFromNest(data['stock']) ?? 0,
      minStock: numFromNest(data['min_stock']) ?? 0,
      active: (data['active'] as bool?) ?? true,
      trackingMode: (data['tracking_mode'] as String?) ?? 'biasa',
      packUnit: (data['pack_unit'] as String?) ?? '',
      packSize: numFromNest(data['pack_size']),
      sellPricePack: numFromNest(data['sell_price_pack'])?.toInt() ?? 0,
      priceInstaller: numFromNest(data['price_installer'])?.toInt(),
      priceReseller: numFromNest(data['price_reseller'])?.toInt(),
      pricePackInstaller: numFromNest(data['price_pack_installer'])?.toInt(),
      pricePackReseller: numFromNest(data['price_pack_reseller'])?.toInt(),
      reserved: numFromNest(data['reserved']) ?? 0,
      hasPackPrice: data['sell_price_pack'] != null,
      // Gudang tidak menerima harga: server mengirim penandanya.
      pendingPrice: data['pending_price'] as bool? ??
          data['active'] == false &&
          (!((numFromNest(data['sell_price']) ?? 0) > 0) ||
              (const ['konversi', 'gabungan'].contains(data['tracking_mode']) &&
                  !((numFromNest(data['sell_price_pack']) ?? 0) > 0))),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'sku': sku,
      'category': category,
      'unit': unit,
      // `buy_price` TIDAK ikut — sudah pindah ke `item_costs` (migrasi 0021).
      'sell_price': sellPrice,
      'stock': stock,
      'min_stock': minStock,
      'active': active,
    };
  }

  Sparepart copyWith({
    String? id,
    String? name,
    String? sku,
    String? category,
    String? unit,
    int? buyPrice,
    int? sellPrice,
    num? stock,
    num? minStock,
    bool? active,
  }) {
    return Sparepart(
      id: id ?? this.id,
      name: name ?? this.name,
      sku: sku ?? this.sku,
      category: category ?? this.category,
      unit: unit ?? this.unit,
      buyPrice: buyPrice ?? this.buyPrice,
      sellPrice: sellPrice ?? this.sellPrice,
      stock: stock ?? this.stock,
      minStock: minStock ?? this.minStock,
      active: active ?? this.active,
    );
  }
}
