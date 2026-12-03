import { IsNotEmpty, IsString, MaxLength } from 'class-validator';

export class ManualFulfillDto {
  @IsString() @IsNotEmpty() invoiceId: string;
  @IsString() @IsNotEmpty() refId: string;
  /** Password akun yang sedang login: pengganti bukti scan QR (2026-12). */
  @IsString({ message: 'Password wajib diisi' })
  @IsNotEmpty({ message: 'Password wajib diisi' })
  @MaxLength(200)
  password: string;
}
