-- Alasan pengurangan stok Produk AC lewat opname (salah_input | hilang | rusak | retur_supplier | lainnya) dan catatan
-- opsional. Kolom "reason" tetap 'opname' supaya laporan yang membaca reason tidak berubah; baris lama dibiarkan kosong.
ALTER TABLE "stock_movements" ADD COLUMN "reason_detail" TEXT;
ALTER TABLE "stock_movements" ADD COLUMN "note" TEXT;
