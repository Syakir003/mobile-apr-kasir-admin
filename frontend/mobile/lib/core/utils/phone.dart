/// Normalisasi nomor telepon Indonesia ke bentuk `+628xxxxxxxx`. Cermin `normalizePhone` di backend
/// (`epos-backend/src/common/phone.util.ts`) dan `epos-frontend-web/src/lib/phone.ts`: ubah ketiganya bersamaan.
///
/// Spasi, strip, titik, dan kurung dibuang. Awalan `08x`/`628x`/`8x` dikonversi ke `+628x`; nomor yang sudah `+62`
/// dibiarkan. Salah ketik umum ikut dibereskan: `+62 0855…`/`620855…` (nol sisa setelah kode negara) dan `0062855…`
/// (awalan internasional 00). Selain pola tersebut (mis. telepon rumah `021...` atau nomor asing) dikembalikan apa
/// adanya setelah dibersihkan.
String normalizePhone(String raw) {
  var cleaned = raw.replaceAll(RegExp(r'[\s\-.()]'), '');
  if (cleaned.startsWith('0062')) cleaned = '+${cleaned.substring(2)}';
  cleaned = cleaned.replaceFirstMapped(RegExp(r'^(\+?62)0+(?=8)'), (m) => m[1]!);
  if (cleaned.startsWith('+62')) return cleaned;
  if (cleaned.startsWith('628')) return '+$cleaned';
  if (cleaned.startsWith('08')) return '+62${cleaned.substring(1)}';
  if (cleaned.startsWith('8')) return '+62$cleaned';
  return cleaned;
}

// Seluler: +62 8xx… = 9-12 digit setelah kode negara (0812-3456-7890 = 10-13 digit dengan 0 di depan).
final _mobile = RegExp(r'^\+628\d{8,11}$');
// Telepon rumah (021-5551234, 0274-512345): kode area 2-7 + 8-11 digit sesudah 0 (atau kode negara 62).
final _landline = RegExp(r'^(?:0|\+?62)[2-7]\d{7,10}$');

const phoneErrorMessage =
    'Nomor HP tidak valid. Pakai nomor Indonesia (10-13 digit), mis. 0855xxxxxxxx atau 62855xxxxxxxx.';

/// Batas nomor standar Indonesia, sama dengan `@IsIndonesianPhone()` di backend (server tetap pemeriksa akhir; ini
/// supaya galat muncul langsung di kolom). Tanpa angka sama sekali ("", "-", "()") = tanpa nomor (pelanggan walk-in)
/// dan lolos; wajib-tidaknya urusan form.
bool isValidIndonesianPhone(String? raw) {
  final s = (raw ?? '').trim();
  if (!RegExp(r'^[\d\s\-.()+]*$').hasMatch(s)) return false;
  if (!RegExp(r'\d').hasMatch(s)) return true;
  final n = normalizePhone(s);
  return _mobile.hasMatch(n) || _landline.hasMatch(n);
}

/// Pesan galat untuk validator form, atau null bila nomornya boleh.
String? phoneError(String? raw) => isValidIndonesianPhone(raw) ? null : phoneErrorMessage;

/// Nomor untuk dibaca orang: '+6281234567890' -> '0812-3456-7890' (kelompok 4 digit). Bentuk lain (telepon rumah,
/// nomor asing) dikembalikan apa adanya; kosong tetap kosong.
String displayPhone(String raw) {
  final s = raw.trim();
  if (!s.startsWith('+628')) return s;
  final local = '0${s.substring(3)}';
  final parts = <String>[];
  for (var i = 0; i < local.length; i += 4) {
    parts.add(local.substring(i, i + 4 > local.length ? local.length : i + 4));
  }
  return parts.join('-');
}
