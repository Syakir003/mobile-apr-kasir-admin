'use client';

import * as React from 'react';
import Link from 'next/link';
import { useQuery } from '@tanstack/react-query';

import { apiClient } from '@/lib/api-client';
import { statusLabel } from '@/lib/format';
import type { Role } from '@/lib/session';
import { isPageNumber, useUrlFilters, type FilterRules } from '@/lib/use-url-filters';
import type { TechnicianJob } from '../queue/queue-client';
import { statusBadgeVariant } from '../queue/queue-client';
import { Badge } from '@/components/ui/badge';
import { Card, CardContent } from '@/components/ui/card';
import { PaginationButtons } from '@/components/pagination-buttons';
import { ErrorBlock, LoadingBlock } from '@/components/query-state';

interface HistoryPage {
  items: TechnicianJob[];
  total: number;
  page: number;
  pageSize: number;
  totalPages: number;
}

const RIWAYAT_FILTER_DEFAULTS = { hal: '1' };
const RIWAYAT_FILTER_RULES: FilterRules<typeof RIWAYAT_FILTER_DEFAULTS> = { hal: isPageNumber };

export function RiwayatClient({ role }: { role: Role }) {
  // Halaman riwayat hidup di URL (?hal=): tombol Kembali dari halaman job mengembalikan halaman yang tadi dibuka.
  const [filters, setFilters] = useUrlFilters(RIWAYAT_FILTER_DEFAULTS, RIWAYAT_FILTER_RULES);
  const page = Number(filters.hal);
  const setPage = (value: number | ((prev: number) => number)) =>
    setFilters({ hal: String(typeof value === 'function' ? value(page) : value) });

  // GET /technician-jobs/history di backend @Roles('teknisi') doang — admin
  // gak punya riwayat pribadi (job bukan "milik" admin manapun). Nav admin
  // juga memang gak ngarahin ke sini (nav-config.ts), tapi rute ini tetap
  // bisa diketik manual, jadi ditangani dengan pesan, bukan error mentah.
  const historyQuery = useQuery({
    queryKey: ['technician-jobs', 'history', page],
    queryFn: () => apiClient.get<HistoryPage>(`/technician-jobs/history?page=${page}&pageSize=20`),
    enabled: role === 'teknisi',
  });

  if (role !== 'teknisi') {
    return (
      <div className="grid gap-4">
        <h1 className="text-2xl font-semibold tracking-tight">Riwayat Servis</h1>
        <Card>
          <CardContent className="py-6 text-sm text-muted-foreground">
            Halaman ini khusus akun teknisi (riwayat job pribadi). Untuk melihat semua job yang
            sudah selesai, buka menu{' '}
            <Link href="/teknisi/queue" className="text-primary underline">
              Servis &amp; Teknisi
            </Link>{' '}
            lalu pilih filter &ldquo;Selesai&rdquo;.
          </CardContent>
        </Card>
      </div>
    );
  }

  const data = historyQuery.data;

  return (
    <div className="grid gap-6">
      <div>
        <h1 className="text-2xl font-semibold tracking-tight">Riwayat Servis</h1>
        <p className="mt-1 text-sm text-muted-foreground">Job yang sudah Anda selesaikan.</p>
      </div>

      {historyQuery.isLoading && <LoadingBlock label="Memuat riwayat" />}
      {historyQuery.isError && <ErrorBlock title="Gagal memuat riwayat" detail="Periksa koneksi internet, lalu muat ulang halaman." />}
      {data && data.items.length === 0 && (
        <p className="text-sm text-muted-foreground">Belum ada job selesai.</p>
      )}

      {data && data.items.length > 0 && (
        <>
          <div className="grid gap-3">
            {data.items.map((job) => (
              <Link key={job.id} href={`/teknisi/jobs/${job.id}`}>
                <Card className="transition-shadow hover:shadow-md">
                  <CardContent className="flex items-center justify-between gap-3 py-4">
                    <div className="min-w-0">
                      <p className="truncate font-medium">
                        {job.unit
                          ? [job.unit.brand, job.unit.model].filter(Boolean).join(' ') || 'Unit AC'
                          : 'Unit menunggu discan'}
                      </p>
                      <p className="truncate text-sm text-muted-foreground">
                        {job.type} • {job.member?.name || '-'}
                      </p>
                    </div>
                    <Badge variant={statusBadgeVariant(job.status)}>{statusLabel(job.status)}</Badge>
                  </CardContent>
                </Card>
              </Link>
            ))}
          </div>

          <div className="flex items-center justify-between">
            <p className="text-sm text-muted-foreground">
              Halaman {data.page} dari {data.totalPages} ({data.total} job)
            </p>
            <PaginationButtons
              canPrev={page > 1}
              canNext={page < data.totalPages}
              onPrev={() => setPage((p) => p - 1)}
              onNext={() => setPage((p) => p + 1)}
            />
          </div>
        </>
      )}
    </div>
  );
}
