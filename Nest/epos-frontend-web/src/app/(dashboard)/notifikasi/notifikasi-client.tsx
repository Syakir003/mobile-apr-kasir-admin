'use client';

import * as React from 'react';
import { CheckCheck } from 'lucide-react';

import type { Role } from '@/lib/session';
import { cn } from '@/lib/utils';
import { Button } from '@/components/ui/button';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { PaginationButtons } from '@/components/pagination-buttons';
import { NotificationListBody } from '../_components/notification-list';
import { emptyCopy, tabsForRole, type NotificationTab } from '../_components/notification-meta';
import { useMarkRead, useNotificationList, useUnreadCount } from '../_components/notification-queries';

const PAGE_SIZE = 20;

// Halaman penuh notifikasi (tujuan tautan "Lihat semua notifikasi" di bel). Baris dan keadaan memuat/kosong/error
// memakai komponen yang sama dengan panel bel; bedanya isi tidak dipotong dan daftar berpaging.
export function NotifikasiClient({ role, initialTab }: { role: Role; initialTab: NotificationTab }) {
  const [tab, setTab] = React.useState<NotificationTab>(initialTab);
  const [page, setPage] = React.useState(1);

  const unreadQuery = useUnreadCount();
  const listQuery = useNotificationList({ scope: 'page', role, tab, page, pageSize: PAGE_SIZE });
  const markRead = useMarkRead();

  const unreadCount = unreadQuery.data?.count ?? 0;
  const items = listQuery.data?.items ?? [];
  const total = listQuery.data?.total ?? 0;
  const totalPages = Math.max(1, listQuery.data?.totalPages ?? 1);
  const tabs = tabsForRole(role);

  return (
    <div className="mx-auto max-w-3xl space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="font-display text-2xl font-bold">Notifikasi</h1>
        {unreadCount > 0 && (
          <Button
            variant="outline"
            size="sm"
            className="cursor-pointer"
            disabled={markRead.isPending}
            onClick={() => markRead.mutate(undefined)}
          >
            <CheckCheck className="size-4" aria-hidden="true" />
            Tandai semua dibaca
          </Button>
        )}
      </div>

      <Tabs
        value={tab}
        onValueChange={(v) => {
          setTab(v as NotificationTab);
          setPage(1);
        }}
        className="gap-4"
      >
        <TabsList className="h-9 w-full max-w-md pointer-coarse:h-11">
          {tabs.map((t) => (
            <TabsTrigger key={t.key} value={t.key} className="cursor-pointer">
              {t.label}
              {t.key === 'belum-dibaca' && unreadCount > 0 && (
                <span className="font-semibold tabular-nums text-primary">{unreadCount}</span>
              )}
            </TabsTrigger>
          ))}
        </TabsList>
        <TabsContent value={tab}>
          <div
            aria-busy={listQuery.isPlaceholderData}
            className={cn(
              'overflow-hidden rounded-xl border bg-card transition-opacity motion-reduce:transition-none',
              listQuery.isPlaceholderData && 'opacity-60',
            )}
          >
            <NotificationListBody
              isLoading={listQuery.isLoading}
              isError={listQuery.isError}
              items={items}
              onRetry={() => listQuery.refetch()}
              empty={emptyCopy(role, tab)}
              clamp={false}
              onRead={(id) => markRead.mutate(id)}
            />
          </div>
        </TabsContent>
      </Tabs>

      {total > 0 && (
        <div className="flex items-center justify-between gap-3">
          <p className="text-sm text-muted-foreground">
            Halaman {page} dari {totalPages} · {total} notifikasi
          </p>
          {totalPages > 1 && (
            <PaginationButtons
              canPrev={page > 1 && !listQuery.isPlaceholderData}
              canNext={page < totalPages && !listQuery.isPlaceholderData}
              onPrev={() => setPage((p) => Math.max(1, p - 1))}
              onNext={() => setPage((p) => Math.min(totalPages, p + 1))}
            />
          )}
        </div>
      )}
    </div>
  );
}
