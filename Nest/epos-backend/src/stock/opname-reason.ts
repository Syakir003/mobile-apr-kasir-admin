/**
 * Alasan pengurangan stok Produk AC lewat opname (2026-12). Wajib dipilih
 * setiap kali stok AC dikurangi; catatan opsional. "Terjual" sengaja TIDAK
 * ada: penjualan harus lewat Kasir lalu Keluar Gudang supaya ada invoice.
 * Disimpan di `stock_movements.reason_detail` (kolom `reason` tetap 'opname').
 * Cerminnya ada di web (`stock/opname/product-opname.tsx`) dan Flutter
 * (`features/stock/product_opname.dart`) — ubah bersamaan.
 */
export const OPNAME_REDUCTION_REASONS = {
  salah_input: 'Salah input',
  hilang: 'Hilang',
  rusak: 'Rusak',
  retur_supplier: 'Retur ke supplier',
  lainnya: 'Lainnya',
} as const;

export type OpnameReductionReason = keyof typeof OPNAME_REDUCTION_REASONS;

export const OPNAME_REDUCTION_REASON_KEYS = Object.keys(OPNAME_REDUCTION_REASONS) as OpnameReductionReason[];
