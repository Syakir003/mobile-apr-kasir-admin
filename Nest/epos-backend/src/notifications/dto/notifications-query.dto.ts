import { Transform, Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsBoolean, IsInt, IsOptional, Matches, Max, Min } from 'class-validator';

// Pola page/pageSize sama kayak AuditLogQueryDto/InvoiceHistoryQueryDto —
// konsisten satu codebase.
export class NotificationsQueryDto {
  @IsOptional() @Type(() => Number) @IsInt() @Min(1) page?: number = 1;
  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(100) pageSize?: number = 20;
  // ?unreadOnly=true buat halaman/tab "belum dibaca" (opsional, dipakai UI
  // kalau perlu — default-nya nampilin semua). SENGAJA @Transform manual
  // (bukan `@Type(() => Boolean)`, gotcha class-transformer: `Boolean(v)`
  // bikin string apa pun termasuk "false" jadi `true` selama gak kosong) —
  // di sini eksplisit cuma string "true" yang jadi true, selain itu false.
  @IsOptional()
  @Transform(({ value }) => value === true || value === 'true')
  @IsBoolean()
  unreadOnly?: boolean;

  // ?types=job_review,findings_sent : saring menurut jenis (tab "Tinjauan Job" di web). Boleh juga diulang
  // (?types=a&types=b). Kosong atau tanpa nilai = tanpa filter. Hanya huruf kecil dan garis bawah karena nilainya
  // masuk ke query Prisma. Aditif: klien lama (app Flutter) tidak mengirimnya, jadi perilakunya tidak berubah.
  @IsOptional()
  @Transform(({ value }) => {
    const parts = (Array.isArray(value) ? value : [value]).flatMap((v) => String(v).split(','));
    return parts.map((p) => p.trim()).filter(Boolean);
  })
  @IsArray()
  @ArrayMaxSize(20, { message: 'Maksimal 20 jenis notifikasi' })
  @Matches(/^[a-z_]+$/, { each: true, message: 'Jenis notifikasi tidak valid' })
  types?: string[];
}
