import '../../core/utils/num_parse.dart';
/// Kategori AC yang tersedia untuk dropdown form produk.
const kProductCategories = <String>[
  'AC 1/2 PK',
  'AC 3/4 PK',
  'AC 1 PK',
  'AC 1.5 PK',
  'AC 2 PK',
  'Inverter',
  'Non-Inverter',
  'Cassette',
  'Standing Floor',
];

/// Produk AC master. Uang dalam rupiah (int). `id` kosong saat create.
class Product {
  const Product({
    this.id = '',
    required this.name,
    required this.brand,
    required this.type,
    required this.pk,
    required this.inverter,
    this.btu,
    this.watt,
    this.warranty,
    required this.buyPrice,
    required this.sellPrice,
    required this.stock,
    this.photoUrl,
    this.description,
    required this.category,
    this.active = true,
    this.pendingPrice = false,
    this.sku,
    this.model,
    this.acRole,
    this.pairedProductId,
    this.pairedProductName,
    this.priceInstaller,
    this.priceReseller,
    this.priceSingle,
  });

  final String id;
  final String name;
  final String brand;
  final String type;
  final double pk;
  final bool inverter;
  final int? btu;
  final int? watt;
  final String? warranty;
  final int buyPrice;
  final int sellPrice;
  final int stock;
  final String? photoUrl;
  final String? description;
  final String category;
  final bool active;

  /// Didaftarkan gudang tanpa harga. Outdoor paket memang Rp0, bukan termasuk.
  final bool pendingPrice;

  /// Kode pendek "PRD-0001" yang dibuat server (tidak ikut dikirim saat simpan).
  final String? sku;
  final String? model;

  /// 'indoor' atau 'outdoor'; null bila bukan bagian paket Split.
  final String? acRole;

  /// Indoor yang berpasangan menunjuk Outdoor-nya (relasi searah). Null bila bukan paket.
  final String? pairedProductId;
  final String? pairedProductName;

  /// Harga per tipe pembeli dan harga unit satuan dari paket. Null = belum diisi.
  final int? priceInstaller;
  final int? priceReseller;
  final int? priceSingle;

  factory Product.fromMap(String id, Map<String, dynamic> data) {
    return Product(
      id: id,
      name: (data['name'] as String?) ?? '',
      brand: (data['brand'] as String?) ?? '',
      type: (data['type'] as String?) ?? '',
      pk: numFromNest(data['pk'])?.toDouble() ?? 0,
      inverter: (data['inverter'] as bool?) ?? false,
      btu: numFromNest(data['btu'])?.toInt(),
      watt: numFromNest(data['watt'])?.toInt(),
      warranty: data['warranty'] as String?,
      buyPrice: numFromNest(data['buy_price'])?.toInt() ?? 0,
      sellPrice: numFromNest(data['sell_price'])?.toInt() ?? 0,
      stock: numFromNest(data['stock'])?.toInt() ?? 0,
      photoUrl: data['photo_url'] as String?,
      description: data['description'] as String?,
      category: (data['category'] as String?) ?? '',
      active: (data['active'] as bool?) ?? true,
      // Gudang tidak menerima harga: server mengirim penandanya.
      pendingPrice: data['pending_price'] as bool? ??
          data['active'] == false &&
          !((numFromNest(data['sell_price']) ?? 0) > 0) &&
          data['ac_role'] != 'outdoor',
      sku: data['sku'] as String?,
      model: data['model'] as String?,
      acRole: data['ac_role'] as String?,
      pairedProductId: data['paired_product_id'] as String?,
      pairedProductName: switch (data['paired_product']) {
        Map m => m['name'] as String?,
        _ => null,
      },
      priceInstaller: numFromNest(data['price_installer'])?.toInt(),
      priceReseller: numFromNest(data['price_reseller'])?.toInt(),
      priceSingle: numFromNest(data['price_single'])?.toInt(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'brand': brand,
      'type': type,
      'pk': pk,
      'inverter': inverter,
      'btu': btu,
      'watt': watt,
      'warranty': warranty,
      // `buy_price` TIDAK ikut: sejak migrasi 0021 kolomnya sudah dipindah ke
      // tabel `item_costs` (khusus admin). Menyertakannya di sini membuat
      // insert/update gagal — kolomnya tak ada lagi di `products`.
      'sell_price': sellPrice,
      'stock': stock,
      'photo_url': photoUrl,
      'description': description,
      'category': category,
      'active': active,
    };
  }

  Product copyWith({
    String? id,
    String? name,
    String? brand,
    String? type,
    double? pk,
    bool? inverter,
    int? btu,
    int? watt,
    String? warranty,
    int? buyPrice,
    int? sellPrice,
    int? stock,
    String? photoUrl,
    String? description,
    String? category,
    bool? active,
    bool? pendingPrice,
    String? sku,
    String? model,
    String? acRole,
    String? pairedProductId,
    String? pairedProductName,
    int? priceInstaller,
    int? priceReseller,
    int? priceSingle,
  }) {
    return Product(
      id: id ?? this.id,
      name: name ?? this.name,
      brand: brand ?? this.brand,
      type: type ?? this.type,
      pk: pk ?? this.pk,
      inverter: inverter ?? this.inverter,
      btu: btu ?? this.btu,
      watt: watt ?? this.watt,
      warranty: warranty ?? this.warranty,
      buyPrice: buyPrice ?? this.buyPrice,
      sellPrice: sellPrice ?? this.sellPrice,
      stock: stock ?? this.stock,
      photoUrl: photoUrl ?? this.photoUrl,
      description: description ?? this.description,
      category: category ?? this.category,
      active: active ?? this.active,
      pendingPrice: pendingPrice ?? this.pendingPrice,
      sku: sku ?? this.sku,
      model: model ?? this.model,
      acRole: acRole ?? this.acRole,
      pairedProductId: pairedProductId ?? this.pairedProductId,
      pairedProductName: pairedProductName ?? this.pairedProductName,
      priceInstaller: priceInstaller ?? this.priceInstaller,
      priceReseller: priceReseller ?? this.priceReseller,
      priceSingle: priceSingle ?? this.priceSingle,
    );
  }
}
