import 'package:epos_ac/data/models/product.dart';
import 'package:epos_ac/data/models/sparepart.dart';
import 'package:epos_ac/features/pos/cart_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('computeCartTotals (rumus identik functions/src/pos/totals.ts)', () {
    test('subtotal saja tanpa diskon/pajak/transport', () {
      const cart = Cart(
        lines: [
          CartLine(
            kind: CartItemKind.product,
            refId: 'p1',
            name: 'AC 1 PK',
            unit: 'unit',
            unitPrice: 10000,
            qty: 2,
          ),
        ],
      );
      final totals = computeCartTotals(cart);
      expect(totals.subtotal, 20000);
      expect(totals.taxAmount, 0);
      expect(totals.grandTotal, 20000);
    });

    test('diskon + pajak 11% + transport (transport TIDAK kena pajak)', () {
      // Subtotal: 1 x 100000 = 100000; diskon 10000 -> taxBase 90000
      // taxAmount = round(90000 * 11 / 100) = 9900
      // grandTotal = 90000 + 9900 + 5000 = 104900
      const cart = Cart(
        lines: [
          CartLine(
            kind: CartItemKind.product,
            refId: 'p1',
            name: 'AC 1 PK',
            unit: 'unit',
            unitPrice: 100000,
            qty: 1,
          ),
        ],
        discount: 10000,
        taxPercent: 11,
        transportFee: 5000,
      );
      final totals = computeCartTotals(cart);
      expect(totals.subtotal, 100000);
      expect(totals.taxAmount, 9900);
      expect(totals.grandTotal, 104900);
    });

    test('qty pecahan: 2.5 x 15000 = 37500', () {
      const cart = Cart(
        lines: [
          CartLine(
            kind: CartItemKind.sparepart,
            refId: 'sp1',
            name: 'Pipa Tembaga',
            unit: 'meter',
            unitPrice: 15000,
            qty: 2.5,
          ),
        ],
      );
      final totals = computeCartTotals(cart);
      expect(totals.subtotal, 37500);
      expect(totals.taxAmount, 0);
      expect(totals.grandTotal, 37500);
    });
  });

  test(
      'mergeCartLine menambah baris baru & menggabungkan qty saat kind+refId sama (dipakai CartNotifier.addLine)',
      () {
    const p1 = CartLine(
      kind: CartItemKind.product,
      refId: 'p1',
      name: 'AC 1 PK',
      unit: 'unit',
      unitPrice: 3000000,
      qty: 1,
    );
    var lines = mergeCartLine(const [], p1);
    expect(lines, hasLength(1));
    expect(lines.single.qty, 1);

    const p1Again = CartLine(
      kind: CartItemKind.product,
      refId: 'p1',
      name: 'AC 1 PK',
      unit: 'unit',
      unitPrice: 3000000,
      qty: 2,
    );
    lines = mergeCartLine(lines, p1Again);
    expect(lines, hasLength(1));
    expect(lines.single.qty, 3);

    const sp1 = CartLine(
      kind: CartItemKind.sparepart,
      refId: 'sp1',
      name: 'Pipa Tembaga',
      unit: 'meter',
      unitPrice: 15000,
      qty: 2.5,
    );
    lines = mergeCartLine(lines, sp1);
    expect(lines, hasLength(2));
    expect(lines[1].qty, 2.5);
  });

  test(
      'buildCheckoutPayload: phone dinormalisasi, installations 1 entri per unit qty (itemIndexes), jasa tidak menghasilkan installations',
      () {
    const cart = Cart(
      customerName: 'Budi Santoso',
      customerPhone: '0812-3456-7890',
      customerAddress: 'Jl. Melati 3',
      discount: 5000,
      discountReason: 'Langganan',
      taxPercent: 11,
      transportFee: 10000,
      notes: 'Pasang pagi hari',
      lines: [
        CartLine(
          kind: CartItemKind.product,
          refId: 'p1',
          name: 'AC Split 1 PK',
          unit: 'unit',
          unitPrice: 3500000,
          qty: 2,
          catalogPriced: true,
          withInstallation: true,
          roomLocation: 'Ruang tamu',
          technicianIds: ['t1'],
        ),
        CartLine(
          kind: CartItemKind.service,
          refId: 's1',
          name: 'Cuci AC',
          unit: 'jasa',
          unitPrice: 75000,
          qty: 1,
        ),
      ],
    );

    final payload = buildCheckoutPayload(cart);

    expect(payload['customer'], {
      'name': 'Budi Santoso',
      'phone': '+6281234567890',
      'address': 'Jl. Melati 3',
      'priceTier': 'retail',
    });
    // Harga katalog yang tidak diedit TIDAK dikirim (server yang menghitung).
    expect(payload['items'], [
      {'kind': 'product', 'refId': 'p1', 'qty': 2},
      {'kind': 'service', 'refId': 's1', 'qty': 1},
    ]);
    expect(payload['discount'], 5000);
    expect(payload['discountReason'], 'Langganan');
    expect(payload['taxPercent'], 11.0);
    expect(payload['transportFee'], 10000);
    expect(payload['notes'], 'Pasang pagi hari');
    expect(payload.containsKey('confirmOverride'), isFalse);

    final installations = payload['installations'] as List;
    expect(installations, hasLength(2));
    for (final inst in installations) {
      expect(inst, {
        'itemIndexes': [0],
        'roomLocation': 'Ruang tamu',
        'technicianIds': ['t1'],
      });
    }
  });

  test('buildCheckoutPayload: banyak teknisi pada instalasi dikirim sebagai technicianIds; kosong = tanpa kunci', () {
    CartLine line(List<String> techs) => CartLine(
          kind: CartItemKind.product,
          refId: 'p1',
          name: 'AC Split',
          unit: 'unit',
          unitPrice: 1000,
          qty: 1,
          withInstallation: true,
          technicianIds: techs,
        );
    final multi = buildCheckoutPayload(Cart(customerName: 'Budi', customerPhone: '081234567890', lines: [line(['t1', 't2'])]));
    expect((multi['installations'] as List).single['technicianIds'], ['t1', 't2']);

    final none = buildCheckoutPayload(Cart(customerName: 'Budi', customerPhone: '081234567890', lines: [line(const [])]));
    expect((none['installations'] as List).single.containsKey('technicianIds'), isFalse);
  });

  group('Paket Split / unit satuan (sama dengan kasir web)', () {
    final indoor = _product('in1', 'Indoor Daikin 1PK', stock: 5, sellPrice: 4000000, acRole: 'indoor', pairedId: 'out1');
    final outdoor = _product('out1', 'Outdoor Daikin 1PK', stock: 3, sellPrice: 0, acRole: 'outdoor');

    test('splitLines: Indoor harga paket, Outdoor Rp 0, qty dibatasi stok sisi terkecil', () {
      final lines = splitLines(indoor, outdoor, 'retail', 'g1');
      expect(lines.map((l) => l.pairRole), ['indoor', 'outdoor']);
      expect(lines[0].unitPrice, 4000000);
      expect(lines[1].unitPrice, 0);
      expect(lines.every((l) => l.availableStock == 3), isTrue);
    });

    test('qty pasangan selalu sama, hapus satu = hapus pasangannya, pemasangan ikut', () {
      var lines = splitLines(indoor, outdoor, 'retail', 'g1');
      lines = setLineQty(lines, 1, 2);
      expect(lines.map((l) => l.qty), [2, 2]);
      lines = setLineQty(lines, 0, 9); // dibatasi stok 3
      expect(lines.map((l) => l.qty), [3, 3]);
      lines = setLineInstallation(lines, 0, true);
      expect(lines.every((l) => l.withInstallation), isTrue);
      expect(removeLine(lines, 1), isEmpty);
    });

    test('payload Split: Outdoor menunjuk Indoor, satu instalasi per unit berisi [indoor, outdoor]', () {
      final lines = setLineInstallation(setLineQty(splitLines(indoor, outdoor, 'retail', 'g1'), 0, 2), 0, true);
      final payload = buildCheckoutPayload(Cart(customerName: 'Ani', lines: lines));
      expect(payload['items'], [
        {'kind': 'product', 'refId': 'in1', 'qty': 2},
        {'kind': 'product', 'refId': 'out1', 'qty': 2, 'unitPriceOverride': 0, 'pairedWithItemIndex': 0},
      ]);
      expect(payload['installations'], [
        {'itemIndexes': [0, 1]},
        {'itemIndexes': [0, 1]},
      ]);
    });

    test('unit satuan dari paket: harga awal Harga Satuan (Ritel) atau Rp 0, selalu dikirim sebagai harga manual', () {
      final withSingle = singleUnitLine(_product('in2', 'Indoor', stock: 1, sellPrice: 4000000, priceSingle: 2500000, acRole: 'indoor', pairedId: 'x'), 'retail');
      expect(withSingle.unitPrice, 2500000);
      expect(withSingle.priceNeedsInput, isTrue);
      final installer = singleUnitLine(_product('in2', 'Indoor', stock: 1, sellPrice: 4000000, priceSingle: 2500000, acRole: 'indoor', pairedId: 'x'), 'installer');
      expect(installer.unitPrice, 0);
      final payload = buildCheckoutPayload(Cart(customerName: 'Ani', lines: [withSingle]));
      expect((payload['items'] as List).single['unitPriceOverride'], 2500000);
      expect(hasUnpricedLine(Cart(lines: [installer])), isTrue);
    });

    test('unit satuan TANPA Harga Satuan (kasus Aiwa 0.5 PK x 6): Rp 0 tetap dikirim sebagai harga manual 0', () {
      // Tanpa unitPriceOverride server menolak "Harga jual ... wajib diisi (belum ada Harga Satuan di Master Produk)";
      // override 0 diterima (nota Rp 0, keputusan 2026-12-10).
      final line = singleUnitLine(
          _product('aiwa', 'Aiwa AER-K2E05ADC 0.5 PK', stock: 10, sellPrice: 0, acRole: 'indoor', pairedId: 'aiwa-out'),
          'retail');
      final cart = Cart(customerName: 'cv adi jaya ac / pak adi', lines: [setLineQtyExact([line], 0, 6).single]);
      final item = (buildCheckoutPayload(cart)['items'] as List).single as Map;
      expect(item['qty'], 6);
      expect(item.containsKey('unitPriceOverride'), isTrue);
      expect(item['unitPriceOverride'], 0);
    });

    test('Split dan unit satuan untuk produk yang sama tidak boleh bercampur', () {
      final lines = splitLines(indoor, outdoor, 'retail', 'g1');
      expect(modeConflict(lines, ['in1'], split: false), isNotNull);
      expect(modeConflict([singleUnitLine(outdoor, 'retail')], ['in1', 'out1'], split: true), isNotNull);
      expect(modeConflict(lines, ['in1', 'out1'], split: true), isNull);
    });
  });

  group('Tipe pembeli & sparepart utuh/eceran', () {
    final ac = _product('p1', 'AC 1PK', stock: 2, sellPrice: 3000000, priceInstaller: 2700000);
    final pipa = Sparepart(
      id: 'sp1',
      name: 'Pipa',
      sku: 'SP-1',
      category: 'Pipa',
      unit: 'm',
      buyPrice: 0,
      sellPrice: 20000,
      stock: 100,
      minStock: 0,
      trackingMode: 'konversi',
      packUnit: 'roll',
      packSize: 15,
      sellPricePack: 250000,
      hasPackPrice: true,
      priceInstaller: 18000,
      reserved: 10,
    );

    test('ganti ke Installer: harga katalog dihitung ulang, Jasa & pemasangan dibuang, sparepart tanpa harga dikeluarkan', () {
      final lines = [
        productLine(ac, 'retail').copyWith(withInstallation: true),
        sparepartLine(pipa, 'retail', saleKind: 'eceran'),
        sparepartLine(pipa, 'retail', saleKind: 'utuh'), // harga utuh Installer belum diisi
        const CartLine(kind: CartItemKind.service, refId: 's1', name: 'Cuci AC', unit: 'jasa', unitPrice: 75000, qty: 1),
      ];
      final res = applyTierToLines(lines, 'installer', products: [ac], spareparts: [pipa]);
      expect(res.dropped, ['Pipa', 'Cuci AC']);
      expect(res.lines.map((l) => l.unitPrice), [2700000, 18000]);
      expect(res.lines.first.withInstallation, isFalse);
    });

    test('sparepart utuh: kunci baris sendiri, stok tersedia dikurangi pesanan teknisi, saleKind dikirim', () {
      expect(sparepartHasPackSale(pipa), isTrue);
      expect(sparepartAvailable(pipa), 90);
      final utuh = sparepartLine(pipa, 'retail', saleKind: 'utuh');
      final eceran = sparepartLine(pipa, 'retail', saleKind: 'eceran');
      expect(utuh.availableStock, 6); // floor(90 / 15)
      final lines = mergeCartLine(mergeCartLine(const [], utuh), eceran);
      expect(lines, hasLength(2));
      final payload = buildCheckoutPayload(Cart(customerName: 'Ani', lines: lines));
      expect((payload['items'] as List).map((i) => (i as Map)['saleKind']), ['utuh', 'eceran']);
    });

    test('member terpilih: memberId dikirim, priceTier tidak', () {
      final payload = buildCheckoutPayload(Cart(
        memberId: 'm1',
        memberTier: 'installer',
        customerName: 'Toko AC',
        customerPhone: '+6281234567890',
        lines: [productLine(ac, 'installer')],
      ));
      expect(payload['customer'], {'name': 'Toko AC', 'phone': '+6281234567890', 'memberId': 'm1'});
    });
  });
}

Product _product(
  String id,
  String name, {
  required int stock,
  required int sellPrice,
  String? acRole,
  String? pairedId,
  int? priceInstaller,
  int? priceSingle,
}) =>
    Product(
      id: id,
      name: name,
      brand: 'Daikin',
      type: 'Split',
      pk: 1,
      inverter: false,
      buyPrice: 0,
      sellPrice: sellPrice,
      stock: stock,
      category: 'AC 1 PK',
      acRole: acRole,
      pairedProductId: pairedId,
      priceInstaller: priceInstaller,
      priceSingle: priceSingle,
    );
