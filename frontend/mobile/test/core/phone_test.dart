import 'package:flutter_test/flutter_test.dart';
import 'package:epos_ac/core/utils/phone.dart';

void main() {
  group('normalizePhone', () {
    const cases = <String, String>{
      // 08x → +628x
      '081234567890': '+6281234567890',
      '0812-3456-7890': '+6281234567890',
      '0812 3456 7890': '+6281234567890',
      '(0812) 345.678': '+62812345678',
      // 628x → +628x
      '6281234567890': '+6281234567890',
      '62812 345 678': '+62812345678',
      // 8x → +628x
      '81234567890': '+6281234567890',
      // sudah +62 → tetap (setelah dibersihkan)
      '+6281234567890': '+6281234567890',
      '+62 812-3456-7890': '+6281234567890',
      // bukan seluler Indonesia → dikembalikan apa adanya setelah dibersihkan
      '021 555 1234': '0215551234',
      '+1 333 4444': '+13334444',
      '': '',
      // salah ketik umum (cermin backend phone.util.ts)
      '+62 0812-3456-7890': '+6281234567890',
      '620812345678': '+62812345678',
      '0062812345678': '+62812345678',
    };

    cases.forEach((input, expected) {
      test("'$input' menjadi '$expected'", () {
        expect(normalizePhone(input), expected);
      });
    });
  });

  group('isValidIndonesianPhone (cermin @IsIndonesianPhone backend)', () {
    const ok = ['', '-', '()', '0812-3456-7890', '0812345678', '0812345678901', '62812345678', '+62 812 345 678',
      '021-5551234', '0274 512345', '+62 0812-3456-7890'];
    const bad = ['0812345', '081234567', '08123456789012', '0812abc5678', '0812345678 (istri)', '+1 333 4444', '0123456789'];
    for (final v in ok) {
      test("'$v' lolos", () => expect(phoneError(v), isNull));
    }
    for (final v in bad) {
      test("'$v' ditolak", () => expect(phoneError(v), phoneErrorMessage));
    }
  });
}
