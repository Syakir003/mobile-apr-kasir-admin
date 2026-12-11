import 'dart:convert';
import 'dart:io';

import 'package:epos_ac/data/models/product.dart';
import 'package:epos_ac/data/models/sparepart.dart';
import 'package:epos_ac/features/pos/cart_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Kontrak app <-> backend untuk `POST /pos/checkout`.
///
/// Kiriman dari keranjang yang memakai SEMUA fitur kasir disamakan dengan berkas bersama di backend
/// ([_fixturePath]). Backend memvalidasi berkas yang sama terhadap `CheckoutDto` aslinya
/// (`checkout.dto.mobile-contract.spec.ts`, field tak dikenal ditolak). Kalau salah satu sisi mengubah bentuk
/// kiriman tanpa sisi lain, salah satu tes ini merah.
///
/// Mengubah bentuk kiriman dengan sengaja: jalankan dengan `--dart-define=UPDATE_CHECKOUT_FIXTURE=true`, lalu
/// jalankan juga tes backend-nya.
const _fixturePath = '../../Nest/epos-backend/src/pos/dto/mobile-checkout.fixture.json';

void main() {
  test('kiriman checkout app sama dengan kontrak yang divalidasi backend', () {
    final payload = buildCheckoutPayload(_fullCart());
    final file = File(_fixturePath);
    const update = bool.fromEnvironment('UPDATE_CHECKOUT_FIXTURE');
    final pretty = '${const JsonEncoder.withIndent('  ').convert(payload)}\n';
    if (update) file.writeAsStringSync(pretty);
    expect(file.existsSync(), isTrue, reason: 'Berkas kontrak tidak ada: $_fixturePath');
    expect(jsonDecode(file.readAsStringSync()), jsonDecode(pretty));
  });
}

Cart _fullCart() {
  final indoor = Product(
    id: 'prd-in',
    name: 'Indoor Daikin 1PK',
    brand: 'Daikin',
    type: 'Split',
    pk: 1,
    inverter: false,
    buyPrice: 0,
    sellPrice: 4000000,
    stock: 4,
    category: 'AC 1 PK',
    acRole: 'indoor',
    pairedProductId: 'prd-out',
  );
  final outdoor = Product(
    id: 'prd-out',
    name: 'Outdoor Daikin 1PK',
    brand: 'Daikin',
    type: 'Split',
    pk: 1,
    inverter: false,
    buyPrice: 0,
    sellPrice: 0,
    stock: 4,
    category: 'AC 1 PK',
    acRole: 'outdoor',
  );
  final single = Product(
    id: 'prd-in2',
    name: 'Indoor LG 1PK',
    brand: 'LG',
    type: 'Split',
    pk: 1,
    inverter: false,
    buyPrice: 0,
    sellPrice: 3500000,
    stock: 2,
    category: 'AC 1 PK',
    acRole: 'indoor',
    pairedProductId: 'prd-out2',
    priceSingle: 2000000,
  );
  const pipa = Sparepart(
    id: 'sp-pipa',
    name: 'Pipa 1/4',
    sku: 'SP-1',
    category: 'Pipa',
    unit: 'm',
    buyPrice: 0,
    sellPrice: 25000,
    stock: 60,
    minStock: 0,
    trackingMode: 'konversi',
    packUnit: 'roll',
    packSize: 15,
    sellPricePack: 300000,
    hasPackPrice: true,
  );

  var lines = splitLines(indoor, outdoor, 'retail', 'grp');
  lines = setLineQty(lines, 0, 2);
  lines = setLineInstallation(lines, 0, true);
  lines[0] = lines[0].copyWith(
    roomLocation: 'Kamar Utama',
    technicianIds: const ['tek-1'],
    packageId: 'pkg-1',
    packageCostPerUnit: 150000,
  );
  lines = [
    ...lines,
    singleUnitLine(single, 'retail').copyWith(unitPrice: 2200000, priceEdited: true),
    sparepartLine(pipa, 'retail', saleKind: 'utuh'),
    sparepartLine(pipa, 'retail', saleKind: 'eceran').copyWith(qty: 2.5),
    const CartLine(kind: CartItemKind.service, refId: 'jasa-cuci', name: 'Cuci AC', unit: 'jasa', unitPrice: 75000, qty: 1),
  ];

  return Cart(
    lines: lines,
    customerName: 'Budi',
    customerPhone: '0812-3456-7890',
    customerAddress: 'Gresik',
    discount: 50000,
    discountReason: 'Pelanggan lama',
    taxPercent: 11,
    transportFee: 25000,
    notes: 'Pasang pagi',
    voucherCode: 'vcr-abc',
  );
}
