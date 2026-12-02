'use client';

import * as React from 'react';
import { useSearchParams } from 'next/navigation';

// Filter daftar yang selamat saat pengguna membuka detail lalu kembali. Halaman daftar dimuat ulang dari nol saat
// dikunjungi lagi, jadi hanya state yang ada di URL yang bertahan.
//
// Pola (sama dengan Monitoring Pengingat yang sudah berjalan): state LOKAL tetap sumber kebenaran, URL hanya cermin.
// Input yang dikendalikan langsung dari useSearchParams bisa menimpa karakter yang sedang diketik, karena pembaruan
// URL di Next.js berjalan sebagai transisi dan tampil satu langkah terlambat. Nilai awal dibaca dari URL sekali.
//
// - Penulisan memakai history.replaceState: tidak menambah entri riwayat, jadi tombol Back tidak menelusuri tiap
//   perubahan filter dan tidak ada permintaan ke server.
// - Nilai yang sama dengan bawaan (atau kosong) tidak ditulis, supaya alamat tetap bersih.
// - Nilai URL yang tidak sah jatuh ke bawaan dan dibuang dari URL, tidak jadi galat atau daftar kosong.
// - `defaults` dan `rules` WAJIB konstanta tingkat modul (identitasnya dipakai sebagai dependensi efek).

export type FilterRule = readonly string[] | ((value: string) => boolean);
export type FilterRules<T> = { [K in keyof T]?: FilterRule };

/** Aturan siap pakai untuk kunci nomor halaman (`hal`): bilangan bulat positif. */
export const isPageNumber = (value: string) => /^[1-9]\d{0,5}$/.test(value);

function accepts(rule: FilterRule | undefined, value: string): boolean {
  if (!rule) return true;
  return typeof rule === 'function' ? rule(value) : rule.includes(value);
}

/** Nilai filter dari query string; kunci yang absen atau tak lolos aturan memakai bawaan. */
export function parseFilters<T extends Record<string, string>>(
  query: string,
  defaults: T,
  rules: FilterRules<T> = {},
): T {
  const params = new URLSearchParams(query);
  const out: Record<string, string> = { ...defaults };
  for (const name of Object.keys(defaults)) {
    const raw = params.get(name);
    if (raw !== null && accepts(rules[name as keyof T], raw)) out[name] = raw;
  }
  return out as T;
}

export function useUrlFilters<T extends Record<string, string>>(defaults: T, rules: FilterRules<T> = {}) {
  const searchParams = useSearchParams();
  const [values, setValues] = React.useState<T>(() => parseFilters(searchParams.toString(), defaults, rules));

  // Cermin state ke URL. Berjalan juga saat URL berubah dari luar (mis. klik menu sidebar ke halaman yang sama
  // menghapus query): URL ditulis ulang supaya tetap sesuai dengan yang tampil. Kunci lain di URL dibiarkan.
  React.useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    for (const name of Object.keys(defaults)) {
      const value = (values as Record<string, string>)[name];
      if (value === '' || value === defaults[name]) params.delete(name);
      else params.set(name, value);
    }
    const next = params.toString();
    if (next === window.location.search.replace(/^\?/, '')) return;
    window.history.replaceState(
      window.history.state,
      '',
      next ? `${window.location.pathname}?${next}` : window.location.pathname,
    );
  }, [values, searchParams, defaults]);

  const update = React.useCallback((patch: Partial<T>) => setValues((prev) => ({ ...prev, ...patch })), []);
  return [values, update] as const;
}
