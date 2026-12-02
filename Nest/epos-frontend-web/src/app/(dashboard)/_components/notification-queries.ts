'use client';

import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { toast } from 'sonner';

import { apiClient, ApiError } from '@/lib/api-client';
import type { Role } from '@/lib/session';
import { typesForTab, type NotificationsPage, type NotificationTab } from './notification-meta';

// Hook data yang dipakai bersama oleh bel (panel) dan halaman /notifikasi. Semua kunci query berada di bawah
// ['notifications', ...], jadi invalidateQueries(['notifications']) dari event socket menyegarkan semuanya.

export function useUnreadCount() {
  return useQuery({
    queryKey: ['notifications', 'unread-count'],
    queryFn: () => apiClient.get<{ count: number }>('/notifications/unread-count'),
    // Jaring pengaman bila socket sedang putus; sumber update utama tetap event 'notification.new'.
    refetchInterval: 60_000,
  });
}

export function useNotificationList({
  scope,
  role,
  tab,
  page,
  pageSize,
  enabled = true,
}: {
  /** Pembeda kunci cache antara panel bel dan halaman penuh (ukuran halamannya berbeda). */
  scope: 'bell' | 'page';
  role: Role;
  tab: NotificationTab;
  page: number;
  pageSize: number;
  enabled?: boolean;
}) {
  return useQuery({
    queryKey: ['notifications', 'list', scope, tab, page],
    queryFn: () => {
      const qs = new URLSearchParams({ page: String(page), pageSize: String(pageSize) });
      if (tab === 'belum-dibaca') qs.set('unreadOnly', 'true');
      const types = typesForTab(role, tab);
      if (types?.length) qs.set('types', types.join(','));
      return apiClient.get<NotificationsPage>(`/notifications?${qs.toString()}`);
    },
    enabled,
    // Halaman penuh: saat pindah halaman, daftar lama tetap tampil (diredupkan) sampai halaman baru siap, supaya teks
    // paging dan tombolnya tidak lenyap sesaat dan tata letak tidak melompat. Ganti tab TIDAK memakai data lama
    // (jenisnya beda, menyesatkan); panel bel juga tidak.
    placeholderData:
      scope === 'page' ? (prev, prevQuery) => (prevQuery?.queryKey[3] === tab ? prev : undefined) : undefined,
  });
}

/** `mutate(id)` menandai satu notifikasi dibaca; `mutate(undefined)` menandai semuanya. */
export function useMarkRead() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: (notificationId?: string) =>
      apiClient.patch('/notifications/read', notificationId ? { notificationId } : {}),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['notifications'] });
    },
    onError: (err) => {
      toast.error(err instanceof ApiError ? err.message : 'Gagal menandai notifikasi.');
    },
  });
}
