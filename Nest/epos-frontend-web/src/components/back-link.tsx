'use client';

import * as React from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { ArrowLeft } from 'lucide-react';

import { canGoBackInApp } from '@/lib/nav-history';
import { cn } from '@/lib/utils';

/**
 * Tautan "Kembali" ke halaman SEBELUMNYA, bukan ke alamat tetap. Klik biasa memakai riwayat browser bila pengguna
 * datang dari dalam aplikasi, sehingga halaman asal (daftar dengan filternya, dashboard, bel notifikasi, dan lain-lain)
 * tampil seperti saat ditinggalkan. Dibuka langsung atau di tab baru: jatuh ke `fallbackHref`.
 *
 * Tetap berupa <a href>: klik tengah atau Ctrl+klik membuka tujuan cadangan di tab baru, dan pembaca layar
 * mengumumkannya sebagai tautan.
 */
export function BackLink({
  fallbackHref,
  children = 'Kembali',
  className,
}: {
  /** Tujuan bila tidak ada halaman sebelumnya di dalam aplikasi (halaman dibuka langsung atau di tab baru). */
  fallbackHref: string;
  children?: React.ReactNode;
  className?: string;
}) {
  const router = useRouter();
  return (
    <Link
      href={fallbackHref}
      className={cn('mb-2 inline-flex items-center gap-1 text-sm text-muted-foreground hover:text-foreground', className)}
      onClick={(e) => {
        // Klik dengan tombol pengubah atau bukan tombol kiri dibiarkan memakai perilaku tautan biasa.
        if (e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
        if (!canGoBackInApp()) return;
        e.preventDefault();
        router.back();
      }}
    >
      <ArrowLeft className="size-4" aria-hidden="true" />
      {children}
    </Link>
  );
}
