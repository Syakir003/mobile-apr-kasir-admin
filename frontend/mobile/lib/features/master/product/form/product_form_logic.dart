import '../../../../core/utils/num_parse.dart';
import '../../../../core/widgets/form_field.dart';

// Aturan form Tambah/Edit Produk AC, padanan dialog di web (master/produk/page.tsx dan lib/form-number.ts). Fungsi
// murni supaya mudah dites; layar hanya merangkai state.

/// 'indoor' | 'outdoor' | 'split' (Jenis Input, hanya saat tambah).
const productModes = {
  'indoor': 'Indoor (unit tunggal)',
  'outdoor': 'Outdoor (unit tunggal)',
  'split': 'Split - Indoor + Outdoor sekaligus',
};

/// Peran Unit saat edit ('none' = Belum ditentukan, dikirim null).
const productRoles = {'indoor': 'Indoor', 'outdoor': 'Outdoor', 'none': 'Belum ditentukan'};

/// Nama otomatis = Merek + Model + "<PK> PK", selama belum diketik manual.
String composeName({required String brand, required String model, required String pk}) =>
    [brand.trim(), model.trim(), if (pk.trim().isNotEmpty) '${pk.trim()} PK'].where((s) => s.isNotEmpty).join(' ');

/// PK boleh koma (web mengganti koma jadi titik saat diketik).
String dotDecimal(String v) => v.trim().replaceAll(',', '.');

/// Galat kolom angka opsional; null = sah. [integer] = BTU/Watt.
String? optionalNumberError(String v, {bool integer = false}) {
  final t = dotDecimal(v);
  if (t.isEmpty) return null;
  final n = num.tryParse(t);
  if (n == null) return integer ? 'Harus berupa bilangan bulat' : 'Harus berupa angka';
  if (integer && n != n.truncate()) return 'Harus berupa bilangan bulat';
  return null;
}

/// Rupiah kosong = null (hapus harga tipe itu di server), selain itu angka bulat.
int? moneyOrNull(String v) => v.trim().isEmpty ? null : parseRupiahInput(v);

/// Isian teks dan angka form, sebagai string seperti di web.
class ProductFormValues {
  const ProductFormValues({
    required this.name,
    this.brand = '',
    this.model = '',
    this.type = '',
    this.category = '',
    this.pk = '',
    this.inverter = false,
    this.btu = '',
    this.watt = '',
    this.warranty = '',
    this.description = '',
    required this.sellPrice,
    this.priceInstaller = '',
    this.priceSingle = '',
    this.priceReseller = '',
  });

  final String name, brand, model, type, category, pk, btu, watt, warranty, description;
  final bool inverter;
  final String sellPrice, priceInstaller, priceSingle, priceReseller;
}

/// Isi dasar POST/PATCH /products (saveMutation `base` di web): teks kosong dan angka kosong dibuang, harga tipe
/// pembeli dan harga satuan kosong dikirim null.
Map<String, dynamic> productBaseBody(ProductFormValues v) {
  String? text(String s) => s.trim().isEmpty ? null : s.trim();
  num? number(String s) => dotDecimal(s).isEmpty ? null : num.parse(dotDecimal(s));
  final fields = <String, Object?>{
    'name': v.name.trim(),
    'brand': text(v.brand),
    'model': text(v.model),
    'type': text(v.type),
    'category': text(v.category),
    'pk': number(v.pk),
    'inverter': v.inverter,
    'btu': number(v.btu),
    'watt': number(v.watt),
    'warranty': text(v.warranty),
    'description': text(v.description),
  }..removeWhere((_, value) => value == null);
  return {
    ...fields,
    'sellPrice': parseRupiahInput(v.sellPrice),
    'priceInstaller': moneyOrNull(v.priceInstaller),
    'priceSingle': moneyOrNull(v.priceSingle),
    'priceReseller': moneyOrNull(v.priceReseller),
  };
}

/// Jumlah stok awal; kosong = 0, bukan bilangan bulat >= 0 = null.
int? parseQty(String v) {
  final t = v.trim();
  if (t.isEmpty) return 0;
  final n = int.tryParse(t);
  return n == null || n < 0 ? null : n;
}

/// Galat stok awal per kolom ('stock' / 'stock-outdoor'), aturan validateInitialStock web.
Map<String, String> initialStockErrors({required bool split, required String indoor, required String outdoor}) {
  const notInt = 'Stok awal harus bilangan bulat (boleh kosong/0).';
  final i = parseQty(indoor);
  final o = split ? parseQty(outdoor) : 0;
  return {
    if (i == null) 'stock': notInt,
    if (o == null) 'stock-outdoor': notInt,
    if (split && i == 0 && (o ?? 0) > 0)
      'stock': 'Stok awal Indoor minimal 1 kalau ada stok awal Outdoor (modal paket nempel di Indoor).',
  };
}

/// Produk aktif dari `GET /products?status=active` yang bisa jadi pasangan.
class PairCandidate {
  PairCandidate(Map j)
      : id = '${j['id']}',
        name = '${j['name'] ?? ''}',
        stock = numFromNest(j['stock'])?.toInt() ?? 0,
        acRole = j['acRole'] as String?,
        pairedProductId = j['pairedProductId'] as String?;

  final String id;
  final String name;
  final int stock;
  final String? acRole;
  final String? pairedProductId;
}

/// Kandidat pasangan (pairCandidates web): bukan produk ini, belum berpasangan, belum diklaim sebagai Outdoor paket
/// lain, dan berjenis lawan. Produk tanpa peran ikut (dilabeli di pemilih).
List<PairCandidate> pairCandidates(List<PairCandidate> all, {required String? selfId, required bool outdoorSide}) {
  final claimed = {
    for (final p in all)
      if (p.pairedProductId != null) p.pairedProductId!,
  };
  return [
    for (final p in all)
      if (p.id != selfId &&
          p.pairedProductId == null &&
          !claimed.contains(p.id) &&
          (outdoorSide ? p.acRole != 'outdoor' : p.acRole != 'indoor'))
        p,
  ];
}

/// Saringan kolom cari pemilih: nama mengandung teks, maks. 30.
List<PairCandidate> searchCandidates(List<PairCandidate> list, String q) {
  final needle = q.trim().toLowerCase();
  return list.where((p) => p.name.toLowerCase().contains(needle)).take(30).toList();
}
