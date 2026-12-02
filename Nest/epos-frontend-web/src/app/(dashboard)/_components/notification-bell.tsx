'use client';

import * as React from 'react';
import Link from 'next/link';
import { useQueryClient } from '@tanstack/react-query';
import { Bell, CheckCheck } from 'lucide-react';
import { toast } from 'sonner';

import { getSocket } from '@/lib/socket';
import type { Role } from '@/lib/session';
import { Button } from '@/components/ui/button';
import { Popover, PopoverContent, PopoverTrigger } from '@/components/ui/popover';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { NotificationListBody } from './notification-list';
import { emptyCopy, tabsForRole, type NotificationItem, type NotificationTab } from './notification-meta';
import { useMarkRead, useNotificationList, useUnreadCount } from './notification-queries';

// Bel notifikasi: update INSTAN lewat event socket 'notification.new' (NotificationsService.notify() meng-emit ke room
// pribadi user, lihat RealtimeGateway.handleConnection di backend); refetchInterval di useUnreadCount cuma jaring
// pengaman kalau socket lagi putus.
//
// Panel memakai Popover, BUKAN DropdownMenu: isinya tab, tautan, dan tombol, dan menu Radix memblokir tombol Tab
// (preventDefault), jadi isi notifikasi tidak bisa dijangkau keyboard. Spec dan alasan tiap keputusan tampilan:
// docs/superpowers/specs/2026-12-02-notifikasi-redesign-design.md.
//
// SENGAJA gak ngedaftarin device token FCM dari sini (POST /device-tokens): push notif ke browser butuh setup
// terpisah (firebase client SDK, service worker, VAPID key), di luar scope bell in-app ini.
export function NotificationBell({ role }: { role: Role }) {
  const queryClient = useQueryClient();
  const [open, setOpen] = React.useState(false);
  const [tab, setTab] = React.useState<NotificationTab>('semua');
  const tabListRef = React.useRef<HTMLDivElement>(null);

  const unreadQuery = useUnreadCount();
  const listQuery = useNotificationList({ scope: 'bell', role, tab, page: 1, pageSize: 10, enabled: open });
  const markRead = useMarkRead();

  React.useEffect(() => {
    let cancelled = false;
    let socket: Awaited<ReturnType<typeof getSocket>> | null = null;

    function onNew(notif: NotificationItem) {
      toast(notif.title, { description: notif.body ?? undefined });
      queryClient.invalidateQueries({ queryKey: ['notifications'] });
      // Badge & daftar tab Koreksi Data (Input Data Lampau) ikut segar tanpa menunggu polling 60 detik.
      if (notif.type === 'unit_correction') queryClient.invalidateQueries({ queryKey: ['unit-corrections'] });
    }

    getSocket()
      .then((s) => {
        if (cancelled) return;
        socket = s;
        socket.on('notification.new', onNew);
      })
      .catch(() => {
        // Gagal konek (mis. token belum siap): badge tetap ke-update lewat refetchInterval, jadi gak fatal.
      });

    return () => {
      cancelled = true;
      socket?.off('notification.new', onNew);
    };
  }, [queryClient]);

  const unreadCount = unreadQuery.data?.count ?? 0;
  const items = listQuery.data?.items ?? [];
  const tabs = tabsForRole(role);

  return (
    <Popover
      open={open}
      onOpenChange={(next) => {
        // Tab aktif dipilih per pembukaan (tidak disimpan).
        if (next) setTab('semua');
        setOpen(next);
      }}
    >
      <PopoverTrigger asChild>
        <Button
          variant="ghost"
          size="icon"
          className="relative cursor-pointer data-[state=open]:bg-accent data-[state=open]:ring-1 data-[state=open]:ring-border"
          aria-label={unreadCount > 0 ? `Notifikasi, ${unreadCount} belum dibaca` : 'Notifikasi'}
        >
          <Bell className="size-5" aria-hidden="true" />
          {unreadCount > 0 && (
            <span
              aria-hidden="true"
              className="absolute -top-0.5 -right-0.5 flex h-4 min-w-4 items-center justify-center rounded-full bg-destructive px-1 text-[10px] font-medium text-white"
            >
              {unreadCount > 9 ? '9+' : unreadCount}
            </span>
          )}
        </Button>
      </PopoverTrigger>
      <PopoverContent
        align="end"
        collisionPadding={12}
        aria-label="Notifikasi"
        className="flex w-[min(24rem,calc(100vw-1.5rem))] flex-col overflow-hidden p-0"
        onOpenAutoFocus={(e) => {
          // Fokus awal ke tab aktif, bukan tombol pertama yang kebetulan ada.
          e.preventDefault();
          tabListRef.current?.querySelector<HTMLElement>('[role="tab"][data-state="active"]')?.focus();
        }}
      >
        {/* Tinggi baris dikunci supaya panel tidak bergeser saat tombol "Tandai semua dibaca" hilang. */}
        <div className="box-content flex min-h-8 items-center justify-between gap-2 px-4 pt-3 pb-2.5">
          <h2 className="font-display text-base font-semibold">Notifikasi</h2>
          {unreadCount > 0 && (
            <Button
              variant="ghost"
              size="sm"
              className="h-8 cursor-pointer gap-1.5 px-2 text-xs text-primary hover:text-primary"
              disabled={markRead.isPending}
              onClick={() => markRead.mutate(undefined)}
            >
              <CheckCheck className="size-3.5" aria-hidden="true" />
              Tandai semua dibaca
            </Button>
          )}
        </div>
        <Tabs value={tab} onValueChange={(v) => setTab(v as NotificationTab)} className="gap-0">
          <div ref={tabListRef} className="px-4 pb-3">
            <TabsList className="h-9 w-full pointer-coarse:h-11">
              {tabs.map((t) => (
                <TabsTrigger key={t.key} value={t.key} className="cursor-pointer">
                  {t.label}
                  {t.key === 'belum-dibaca' && unreadCount > 0 && (
                    <span className="font-semibold tabular-nums text-primary">{unreadCount}</span>
                  )}
                </TabsTrigger>
              ))}
            </TabsList>
          </div>
          <TabsContent value={tab} className="border-t">
            <div className="max-h-[min(60vh,28rem)] overflow-y-auto">
              <NotificationListBody
                isLoading={listQuery.isLoading}
                isError={listQuery.isError}
                items={items}
                onRetry={() => listQuery.refetch()}
                empty={emptyCopy(role, tab)}
                onRead={(id) => markRead.mutate(id)}
                onNavigate={() => setOpen(false)}
              />
            </div>
          </TabsContent>
        </Tabs>
        <div className="border-t px-4 py-1.5 text-center">
          <Link
            href={`/notifikasi?tab=${tab}`}
            onClick={() => setOpen(false)}
            className="inline-flex h-9 items-center rounded-md px-3 text-sm font-medium text-primary outline-none hover:bg-accent focus-visible:ring-[3px] focus-visible:ring-ring/50 pointer-coarse:min-h-11"
          >
            Lihat semua notifikasi
          </Link>
        </div>
      </PopoverContent>
    </Popover>
  );
}
