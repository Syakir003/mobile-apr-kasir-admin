import { readFileSync } from 'fs';
import { join } from 'path';
import { plainToInstance } from 'class-transformer';
import { validate, ValidationError } from 'class-validator';
import { CheckoutDto } from './checkout.dto';

// Kontrak app Flutter <-> backend untuk POST /pos/checkout. `mobile-checkout.fixture.json` dibuat dan dicek oleh
// tes app (`frontend/mobile/test/features/pos/checkout_contract_test.dart`) dari keranjang yang memakai semua fitur
// kasir. Di sini berkas yang sama divalidasi terhadap CheckoutDto dengan field tak dikenal DITOLAK: ValidationPipe
// global hanya membuang field asing diam-diam (whitelist), jadi tanpa tes ini kiriman lama app (`itemIndex`,
// `serviceUnits`) lolos tanpa galat padahal tidak dipakai.
const fixture = JSON.parse(readFileSync(join(__dirname, 'mobile-checkout.fixture.json'), 'utf8')) as Record<
  string,
  unknown
>;

async function errorsOf(body: unknown): Promise<string[]> {
  const dto = plainToInstance(CheckoutDto, body);
  const errors = await validate(dto, { whitelist: true, forbidNonWhitelisted: true });
  const flat: string[] = [];
  const walk = (list: ValidationError[], path: string) => {
    for (const e of list) {
      const p = path ? `${path}.${e.property}` : e.property;
      for (const msg of Object.values(e.constraints ?? {})) flat.push(`${p}: ${msg}`);
      walk(e.children ?? [], p);
    }
  };
  walk(errors, '');
  return flat;
}

describe('Kontrak checkout app mobile', () => {
  it('kiriman app lolos CheckoutDto tanpa field asing', async () => {
    expect(await errorsOf(fixture)).toEqual([]);
  });

  it('bentuk lama app (itemIndex tunggal, serviceUnits) ditolak, bukan diam-diam dibuang', async () => {
    const old = {
      ...fixture,
      installations: [{ itemIndex: 0 }],
      serviceUnits: [{ itemIndex: 5, unitId: 'u1' }],
    };
    const errors = await errorsOf(old);
    expect(errors.some((e) => e.startsWith('installations.0.itemIndexes'))).toBe(true);
    expect(errors.some((e) => e.includes('itemIndex should not exist'))).toBe(true);
    expect(errors.some((e) => e.includes('serviceUnits should not exist'))).toBe(true);
  });
});
