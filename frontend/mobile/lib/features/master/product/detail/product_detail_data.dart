import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/utils/currency.dart';
import '../../../../core/utils/num_parse.dart';

// Data halaman detail Produk AC (Langkah 2, padanan master/produk/[id]/product-detail-client.tsx di web). Semua
// panggilan server lewat [productDetailApiProvider] supaya tes bisa menggantinya dengan server palsu.

/// Satu pemanggil untuk semua endpoint halaman detail dan form Produk AC: [method] GET | POST | PUT | PATCH.
typedef DetailApi = Future<dynamic> Function(String method, String path, [Object? body]);

final productDetailApiProvider = Provider<DetailApi>((ref) {
  const api = ApiClient();
  return (method, path, [body]) => switch (method) {
        'POST' => api.post(path, body: body),
        'PUT' => api.put(path, body: body),
        'PATCH' => api.patch(path, body: body),
        _ => api.get(path),
      };
});

typedef IdName = ({String id, String name});

IdName? _idName(Object? v) => v is Map ? (id: '${v['id']}', name: '${v['name'] ?? ''}') : null;

/// `GET /products/:id`.
class DetailProduct {
  DetailProduct(Map j)
      : id = '${j['id']}',
        name = '${j['name'] ?? ''}',
        brand = (j['brand'] as String?)?.trim().isEmpty ?? true ? null : (j['brand'] as String).trim(),
        stock = numFromNest(j['stock']) ?? 0,
        sellPrice = numFromNest(j['sellPrice']),
        acRole = j['acRole'] as String?,
        pairedProductId = j['pairedProductId'] as String?,
        pairedProduct = _idName(j['pairedProduct']),
        packageIndoor = j['pairedWithMe'] is List && (j['pairedWithMe'] as List).isNotEmpty
            ? _idName((j['pairedWithMe'] as List).first)
            : null;

  final String id;
  final String name;
  final String? brand;
  final num stock;
  final num? sellPrice;
  final String? acRole; // indoor | outdoor | null
  final String? pairedProductId;
  final IdName? pairedProduct;

  /// Terisi bila produk ini Outdoor sebuah paket: Indoor yang memasangkannya.
  final IdName? packageIndoor;

  /// Indoor dengan pasangan Outdoor = satu paket Split.
  bool get isPackage => pairedProductId != null;

  /// Outdoor milik paket: tidak punya barang masuk dan modal sendiri.
  bool get isPackageOutdoor => !isPackage && packageIndoor != null;

  String get title => isPackage && pairedProduct != null ? '$name + ${pairedProduct!.name}' : name;
}

/// Satu batch dari `GET /products/:id/batches?includePair=1` (hanya batch yang masih punya unit di gudang).
class DetailBatch {
  DetailBatch(Map j)
      : id = '${j['id']}',
        refId = '${j['refId']}',
        unitName = '${j['unitName'] ?? ''}',
        unitRole = j['unitRole'] as String?,
        pairGroupId = j['pairGroupId'] as String?,
        supplierName = j['supplierName'] as String?,
        buyPrice = numFromNest(j['buyPrice']),
        stock = numFromNest(j['stock']) ?? 0,
        createdAt = DateTime.tryParse('${j['createdAt']}')?.toLocal();

  final String id;
  final String refId;
  final String unitName;
  final String? unitRole;
  final String? pairGroupId;
  final String? supplierName;

  /// null = modal belum diisi.
  final num? buyPrice;
  final num stock;
  final DateTime? createdAt;
}

/// Satu unit fisik dari `GET /products/:id/units?includePair=1&status=...`.
class DetailUnit {
  DetailUnit(Map j)
      : id = '${j['id']}',
        unitCode = '${j['unitCode'] ?? ''}',
        status = '${j['status'] ?? ''}',
        unitName = '${j['unitName'] ?? ''}',
        unitRole = j['unitRole'] as String?,
        batchId = '${j['batchId']}',
        supplierName = j['supplierName'] as String?,
        receivedAt = DateTime.tryParse('${j['receivedAt']}')?.toLocal();

  final String id;
  final String unitCode;
  final String status; // di_gudang | reserved | keluar
  final String unitName;
  final String? unitRole;
  final String batchId;
  final String? supplierName;
  final DateTime? receivedAt;
}

const unitStatusLabels = {'di_gudang': 'Di gudang', 'reserved': 'Dipesan invoice', 'keluar': 'Sudah keluar'};

/// Kelompok per barang masuk: `pairGroupId` sama = satu barang masuk paket (Indoor + Outdoor); tanpa pairGroupId =
/// kelompok sendiri. Urutan mengikuti kemunculan pertama, sama dengan `groupBatches` web.
List<List<DetailBatch>> groupBatches(List<DetailBatch> batches) {
  final groups = <List<DetailBatch>>[];
  final byId = <String, List<DetailBatch>>{};
  for (final b in batches) {
    final gid = b.pairGroupId;
    if (gid == null) {
      groups.add([b]);
      continue;
    }
    final existing = byId[gid];
    if (existing != null) {
      existing.add(b);
    } else {
      final g = [b];
      byId[gid] = g;
      groups.add(g);
    }
  }
  return groups;
}

/// Per Unit: saring jenis ([role] all | indoor | outdoor) lalu kata kunci; tiap kata harus ada di kode unit, nama unit,
/// atau supplier (sama dengan `useListView` web).
List<DetailUnit> filterUnits(List<DetailUnit> units, {String search = '', String role = 'all'}) {
  final words = search.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  return [
    for (final u in units)
      if ((role == 'all' || u.unitRole == role) &&
          words.every('${u.unitCode} ${u.unitName} ${u.supplierName ?? ''}'.toLowerCase().contains))
        u,
  ];
}

const unitPageSize = 25;

/// Halaman [page] (mulai 1, dijepit ke halaman terakhir) dari [items]; sama dengan paging web.
({List<T> items, int page, int totalPages}) pageOf<T>(List<T> items, int page) {
  final totalPages = items.isEmpty ? 1 : (items.length / unitPageSize).ceil();
  final current = page.clamp(1, totalPages);
  final start = (current - 1) * unitPageSize;
  final end = start + unitPageSize > items.length ? items.length : start + unitPageSize;
  return (items: items.sublist(start, end), page: current, totalPages: totalPages);
}

String roleLabel(String? role) => role == 'indoor'
    ? 'Indoor'
    : role == 'outdoor'
        ? 'Outdoor'
        : 'Unit';

/// Sama dengan `formatModal` web: null = "Belum diisi".
String formatModal(num? v) => v == null ? 'Belum diisi' : formatRupiahNum(v);

const _bulan = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];

/// Sama dengan `formatDate` web (id-ID, hari 2 digit, bulan singkat): "03 Des 2026".
String formatDateId(DateTime? d) =>
    d == null ? '-' : '${d.day.toString().padLeft(2, '0')} ${_bulan[d.month - 1]} ${d.year}';

final detailProductProvider = FutureProvider.autoDispose.family<DetailProduct, String>((ref, id) async {
  return DetailProduct(await ref.watch(productDetailApiProvider)('GET', '/products/$id') as Map);
});

final detailBatchesProvider = FutureProvider.autoDispose.family<List<DetailBatch>, String>((ref, id) async {
  final rows = await ref.watch(productDetailApiProvider)('GET', '/products/$id/batches?includePair=1') as List;
  return [for (final r in rows) DetailBatch(r as Map)];
});

/// Kunci: (id produk, status: di_gudang | reserved | keluar | semua).
final detailUnitsProvider = FutureProvider.autoDispose.family<List<DetailUnit>, (String, String)>((ref, k) async {
  final (id, status) = k;
  final rows =
      await ref.watch(productDetailApiProvider)('GET', '/products/$id/units?includePair=1&status=$status') as List;
  return [for (final r in rows) DetailUnit(r as Map)];
});

/// Unit satu batch untuk dicetak labelnya (`GET /stock/batches/:id/units`).
typedef LabelUnit = ({String id, String unitCode, String qrToken});

final batchLabelUnitsProvider = FutureProvider.autoDispose.family<List<LabelUnit>, String>((ref, batchId) async {
  final rows = await ref.watch(productDetailApiProvider)('GET', '/stock/batches/$batchId/units') as List;
  return [
    for (final r in rows.cast<Map>())
      (id: '${r['id']}', unitCode: '${r['unitCode'] ?? ''}', qrToken: '${r['qrToken'] ?? ''}'),
  ];
});
