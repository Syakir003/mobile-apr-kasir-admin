import { ArrayMaxSize, ArrayNotEmpty, ArrayUnique, IsArray, IsNotEmpty, IsString } from 'class-validator';

/** Kirim pengingat manual untuk beberapa set AC milik satu pelanggan (dirangkum jadi satu pesan per jenis+tanggal). */
export class SendMemberRemindersDto {
  @IsArray()
  @ArrayNotEmpty({ message: 'Pilih minimal satu unit AC' })
  @ArrayMaxSize(50, { message: 'Maksimal 50 unit AC sekali kirim' })
  @ArrayUnique()
  @IsString({ each: true })
  @IsNotEmpty({ each: true })
  unitIds: string[];
}
