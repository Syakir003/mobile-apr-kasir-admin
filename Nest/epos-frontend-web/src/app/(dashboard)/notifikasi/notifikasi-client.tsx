'use client';

import { CheckCheck } from 'lucide-react';

import { ROLE_HOME, type Role } from '@/lib/session';
import { BackLink } from '@/components/back-link';
import { isPageNumber, useUrlFilters, type FilterRules } from '@/lib/use-url-filters';
import { cn } from '@/lib/utils';
import { Button } from '@/components/ui/button';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { PaginationButtons } from '@/components/pagination-buttons';
import { NotificationListBody } from '../_components/notification-list';
import { emptyCopy, isTabForRole, tabsForRole, type NotificationTab } from '../_components/notification-meta';
import { useMarkRead, useNotificationList, useUnreadCount } from '../_components/notification-queries';

const PAGE_SIZE = 20;

// Halaman penuh notifikasi (tujuan tautan "Lihat semua notifikasi" di bel). Baris dan keadaan memuat/kosong/error
// memakai komponen yang sama dengan panel bel; bedanya isi tidak dipotong dan daftar berpaging.
// Kunci URL: tab dan halaman (tombol Kembali dari halaman job yang dibuka dari sini mengembalikan keduanya).
const NOTIF_FILTER_DEFAULTS = { tab: 'semua', hal: '1' };
const NOTIF_FILTER_RULES: FilterRules<typeof NOTIF_FILTER_DEFAULTS> = {
  tab: ['semua', 'belum-dibaca', 'job'],
  hal: isPageNumber,
};

export function NotifikasiClient({ role }: { role: Role }) {
  const [filters, setFilters] = useUrlFilters(NOTIF_FILTER_DEFAULTS, NOTIF_FILTER_RULES);
  // Tab yang tidak berlaku untuk peran ini (mis. "job" untuk gudang) jatuh ke Semua.
  const tab: NotificationTab = isTabForRole(role, filters.tab) ? filters.tab : 'semua';
  const page = Number(filters.hal);
  const setPage = (value: number) => setFilters({ hal: String(value) });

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
      <div>
        <BackLink fallbackHref={ROLE_HOME[role]} />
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
      </div>

      <Tabs
        value={tab}
        onValueChange={(v) => setFilters({ tab: v, hal: '1' })}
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
              onPrev={() => setPage(Math.max(1, page - 1))}
              onNext={() => setPage(Math.min(totalPages, page + 1))}
            />
          )}
        </div>
      )}
    </div>
  );
}
