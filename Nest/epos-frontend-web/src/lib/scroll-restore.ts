'use client';

import * as React from 'react';
import { usePathname } from 'next/navigation';

// Memulihkan posisi gulir daftar saat pengguna kembali (tombol Kembali atau Back browser).
//
// Kontainer gulir aplikasi adalah <main className="overflow-y-auto"> di DashboardShell, BUKAN jendela, sehingga pemulihan
// gulir bawaan Next.js (yang bekerja pada jendela) tidak menjangkaunya: filter pulih lewat URL tetapi daftar tetap
// mulai dari atas. Hook ini menyimpan scrollTop <main> per alamat (path + query) lalu memulihkannya HANYA pada navigasi
// mundur/maju. Navigasi maju (klik tautan) tidak disentuh: Next.js sudah menggulir ke atas sendiri.
//
// Spec: docs/superpowers/specs/2026-12-02-kembali-mengingat-filter-design.md (bagian 6).

const PREFIX = 'epos:scroll:';
const keyOf = () => `${PREFIX}${window.location.pathname}${window.location.search}`;
const MAX_FRAMES = 40; // sekitar 0,7 detik menunggu isi halaman cukup tinggi

export function useScrollRestoration(mainRef: React.RefObject<HTMLElement | null>) {
  const pathname = usePathname();
  // Alamat tujuan navigasi mundur/maju yang sedang menunggu halamannya tampil.
  const pending = React.useRef<{ path: string; key: string } | null>(null);

  // Simpan posisi gulir untuk alamat yang sedang tampil.
  React.useEffect(() => {
    const el = mainRef.current;
    if (!el) return;
    let frame = 0;
    const save = () => {
      frame = 0;
      try {
        sessionStorage.setItem(keyOf(), String(el.scrollTop));
      } catch {
        // Penyimpanan tidak tersedia (mis. jendela privat): posisi tidak dipulihkan, filter tetap pulih.
      }
    };
    const onScroll = () => {
      if (!frame) frame = requestAnimationFrame(save);
    };
    el.addEventListener('scroll', onScroll, { passive: true });
    return () => {
      el.removeEventListener('scroll', onScroll);
      if (frame) cancelAnimationFrame(frame);
    };
  }, [mainRef]);

  // Navigasi mundur/maju: URL sudah menunjuk entri tujuan saat popstate; tandai sampai halamannya tampil.
  React.useEffect(() => {
    let timer = 0;
    const onPop = () => {
      pending.current = { path: window.location.pathname, key: keyOf() };
      window.clearTimeout(timer);
      // Pop yang hanya mengubah query (jalur sama) tidak memicu efek di bawah; hapus tanda supaya tidak bocor ke
      // navigasi maju berikutnya.
      timer = window.setTimeout(() => {
        pending.current = null;
      }, 2000);
    };
    window.addEventListener('popstate', onPop);
    return () => {
      window.removeEventListener('popstate', onPop);
      window.clearTimeout(timer);
    };
  }, []);

  // Halaman tujuan sudah tampil (jalur berubah): pulihkan posisinya, menunggu isi cukup tinggi.
  React.useEffect(() => {
    const target = pending.current;
    const el = mainRef.current;
    if (!target || !el || target.path !== pathname) return;
    pending.current = null;
    let saved = 0;
    try {
      saved = Number(sessionStorage.getItem(target.key) ?? '0');
    } catch {
      return;
    }
    if (!(saved > 0)) return;
    let frames = 0;
    const step = () => {
      el.scrollTop = saved;
      if (Math.abs(el.scrollTop - saved) <= 1 || ++frames > MAX_FRAMES) return;
      requestAnimationFrame(step);
    };
    requestAnimationFrame(step);
  }, [pathname, mainRef]);
}
