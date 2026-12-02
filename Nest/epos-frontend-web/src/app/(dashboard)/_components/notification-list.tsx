'use client';

import * as React from 'react';
import Link from 'next/link';

import { formatDateTime, formatRelativeTime } from '@/lib/format';
import { cn } from '@/lib/utils';
import { ErrorBlock, LoadingBlock } from '@/components/query-state';
import { getNotificationMeta, notificationHref, type NotificationItem } from './notification-meta';

// Baris dan daftar notifikasi, dipakai bel dan halaman /notifikasi. Bentuk dan kelasnya mengikuti pratinjau di
// C:\DENNIS\Foto\ac\mockup-notifikasi\ (spec bagian 5).

/**
 * Satu baris = satu kontrol. Tujuan nyata: <a href> (bisa dibuka di tab baru), tombol aksi hanya bagian dari tautan itu.
 * Tanpa tujuan: tombol yang hanya menandai dibaca (bila belum dibaca), atau teks biasa bila sudah dibaca.
 */
export function NotificationRow({
  n,
  clamp = true,
  onRead,
  onNavigate,
}: {
  n: NotificationItem;
  /** Potong isi di 2 baris (panel); halaman penuh menampilkan utuh. */
  clamp?: boolean;
  onRead: (id: string) => void;
  onNavigate?: () => void;
}) {
  const meta = getNotificationMeta(n.type);
  const href = notificationHref(n);
  const action = href ? meta.action : null;

  const tile = n.read
    ? 'bg-muted text-muted-foreground'
    : meta.needsDecision
      ? 'bg-status-warning/15 text-status-warning-foreground'
      : 'bg-secondary text-primary';

  const content = (
    <>
      <span className={cn('grid size-9 shrink-0 place-items-center rounded-lg', tile)}>
        <meta.Icon className="size-[18px]" aria-hidden="true" />
      </span>
      <span className="min-w-0 flex-1">
        <span className="flex items-start justify-between gap-2">
          <span className={cn('text-sm leading-snug break-words', n.read ? 'font-medium' : 'font-semibold')}>
            {n.title}
          </span>
          {!n.read && (
            <>
              <span aria-hidden="true" className="mt-1.5 size-2 shrink-0 rounded-full bg-primary" />
              <span className="sr-only">Belum dibaca</span>
            </>
          )}
        </span>
        {n.body && (
          <span
            className={cn(
              'mt-0.5 block text-xs leading-relaxed break-words text-muted-foreground',
              clamp && 'line-clamp-2',
            )}
          >
            {n.body}
          </span>
        )}
        <span className="mt-2 flex items-center justify-between gap-2">
          <time dateTime={n.createdAt} title={formatDateTime(n.createdAt)} className="text-xs text-muted-foreground">
            {formatRelativeTime(n.createdAt)}
          </time>
          {action && (
            <span
              className={cn(
                'inline-flex h-7 shrink-0 items-center rounded-md border bg-card px-2.5 text-xs font-medium',
                n.read ? 'border-border text-foreground/80' : 'border-primary/30 text-primary',
              )}
            >
              {action}
            </span>
          )}
        </span>
      </span>
    </>
  );

  const base =
    'flex w-full gap-3 px-4 py-3 text-left outline-none focus-visible:ring-[3px] focus-visible:ring-inset focus-visible:ring-ring/50 pointer-coarse:min-h-11';
  const tint = n.read ? 'hover:bg-accent' : 'bg-secondary/60 hover:bg-secondary';

  if (href) {
    return (
      <Link
        href={href}
        className={cn(base, tint)}
        onClick={() => {
          if (!n.read) onRead(n.id);
          onNavigate?.();
        }}
      >
        {content}
      </Link>
    );
  }
  if (!n.read) {
    return (
      <button type="button" className={cn(base, tint, 'cursor-pointer')} onClick={() => onRead(n.id)}>
        {content}
      </button>
    );
  }
  return <div className={cn(base, 'cursor-default')}>{content}</div>;
}

/** Isi daftar dengan tiga keadaan wajib (memuat, error, kosong) yang menyebut penyebab dan langkah berikutnya. */
export function NotificationListBody({
  isLoading,
  isError,
  items,
  onRetry,
  empty,
  clamp,
  onRead,
  onNavigate,
}: {
  isLoading: boolean;
  isError: boolean;
  items: NotificationItem[];
  onRetry: () => void;
  empty: { title: string; hint: string };
  clamp?: boolean;
  onRead: (id: string) => void;
  onNavigate?: () => void;
}) {
  if (isLoading) return <LoadingBlock label="Memuat notifikasi" className="px-4 py-6" />;
  if (isError) {
    return (
      <div className="p-4">
        <ErrorBlock
          title="Notifikasi gagal dimuat."
          detail="Periksa koneksi internet, lalu coba lagi."
          onRetry={onRetry}
        />
      </div>
    );
  }
  if (items.length === 0) {
    return (
      <div className="px-6 py-10 text-center">
        <p className="text-sm font-medium">{empty.title}</p>
        <p className="mt-1 text-xs text-muted-foreground">{empty.hint}</p>
      </div>
    );
  }
  return (
    <ul className="divide-y">
      {items.map((n) => (
        <li key={n.id}>
          <NotificationRow n={n} clamp={clamp} onRead={onRead} onNavigate={onNavigate} />
        </li>
      ))}
    </ul>
  );
}
