'use client';

import * as React from 'react';
import { usePathname } from 'next/navigation';

// Pelacak "apakah pengguna datang dari dalam aplikasi", dipakai BackLink untuk memilih antara riwayat browser dan
// tujuan cadangan. Dua syarat harus terpenuhi untuk memakai riwayat (lihat canGoBackInApp):
//   1. pernah berpindah halaman di tab ini (penghitung di sessionStorage), DAN
//   2. history.length > 1.
// Tanpa keduanya, halaman yang dibuka langsung atau di tab baru akan punya tombol yang tidak berbuat apa-apa, atau
// malah membawa pengguna keluar dari aplikasi. sessionStorage bisa disalin ke tab baru yang dibuka dari tautan, dan
// history.length bisa > 1 karena halaman login; masing-masing saja tidak cukup.

const KEY = 'epos:nav-count';

/** Dipasang sekali di shell dashboard: menaikkan penghitung setiap kali jalur (pathname) halaman berubah. */
export function useTrackNavigation() {
  const pathname = usePathname();
  // Jalur terakhir disimpan di ref (bukan flag "pertama kali") supaya render ganda Strict Mode tidak menghitung palsu.
  const last = React.useRef(pathname);
  React.useEffect(() => {
    if (last.current === pathname) return;
    last.current = pathname;
    try {
      sessionStorage.setItem(KEY, String(Number(sessionStorage.getItem(KEY) ?? '0') + 1));
    } catch {
      // Penyimpanan tidak tersedia (mis. jendela privat): canGoBackInApp jatuh ke syarat riwayat saja.
    }
  }, [pathname]);
}

/** Benar bila "kembali" lewat riwayat browser akan mendarat di halaman aplikasi ini, bukan keluar atau tak berefek. */
export function canGoBackInApp(): boolean {
  if (typeof window === 'undefined' || window.history.length <= 1) return false;
  try {
    return Number(sessionStorage.getItem(KEY) ?? '0') > 0;
  } catch {
    return true;
  }
}
