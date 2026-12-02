-- Waktu teknisi mengajukan selesai: acuan "servis terakhir" dan jadwal pengingat servis berikutnya
-- (bukan waktu admin menyetujui, yang bisa terlambat berhari-hari).
ALTER TABLE "technician_jobs" ADD COLUMN "submitted_at" TIMESTAMP(3);

-- Job yang sekarang menunggu review: ambil dari notifikasi "Job Menunggu Review" terbaru untuk job itu atau job lain
-- di order yang sama (servis banyak AC hanya mengirim satu notifikasi per order). Tanpa notifikasi (mis. pengajuan
-- lama sebelum ada notifikasi) kolomnya dibiarkan kosong, dan persetujuan memakai waktu persetujuan seperti sebelumnya.
UPDATE "technician_jobs" AS j
SET "submitted_at" = (
  SELECT max(nt."created_at")
  FROM "notifications" AS nt
  WHERE nt."type" = 'job_review'
    AND (
      nt."target" = j."id"
      OR nt."target" IN (SELECT s."id" FROM "technician_jobs" AS s WHERE s."order_id" = j."order_id")
    )
)
WHERE j."status" = 'menunggu_review';
