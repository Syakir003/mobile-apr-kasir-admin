'use client';

import * as React from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { isPageNumber, useUrlFilters, type FilterRules } from '@/lib/use-url-filters';
import { useQuery } from '@tanstack/react-query';
import { Search } from 'lucide-react';

import { apiClient } from '@/lib/api-client';
import { formatDateTime, formatRupiah, statusLabel } from '@/lib/format';
import { Badge } from '@/components/ui/badge';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import { PanelTitle, panelClass } from '@/components/ui/panel';
import { PrintMenu } from '@/components/print-menu';
import { PaginationButtons } from '@/components/pagination-buttons';
import { ErrorBlock, LoadingBlock } from '@/components/query-state';

// Semua transaksi POS (bukan cuma punya 1 member kayak /members/[id]) —
// bisa dicari nomor/nama/HP, difilter status & rentang tanggal, dan
// paginated. Padanan InvoicesService.findAll() yang baru (page/pageSize
// sama pola dengan TechnicianJobsService.history()).
const STATUS_OPTIONS = [
  { value: 'belum_dibayar', label: 'Belum Dibayar' },
  { value: 'dp', label: 'DP' },
  { value: 'kurang_bayar', label: 'Kurang Bayar' },
  { value: 'lunas', label: 'Lunas' },
  { value: 'refund', label: 'Refund' },
  { value: 'batal', label: 'Batal' },
];

function invoiceStatusVariant(status: string): 'success' | 'warning' | 'secondary' {
  if (status === 'lunas') return 'success';
  if (status === 'batal' || status === 'refund') return 'secondary';
  return 'warning';
}

interface InvoiceRow {
  id: string;
  number: string;
  customerName: string | null;
  customerPhone: string | null;
  grandTotal: string;
  status: string;
  createdAt: string;
  member: { id: string; name: string } | null;
  // Ada isinya cuma kalau invoice ini lahir dari servis/instalasi (checkout
  // yang bikin ServiceOrder) — dipakai buat nentuin pilihan cetak Surat
  // Jalan/Label Unit relevan atau enggak buat baris ini.
  serviceOrders: { id: string; _count: { serviceOrderUnits: number } }[];
}
interface InvoicePage {
  items: InvoiceRow[];
  total: number;
  page: number;
  pageSize: number;
  totalPages: number;
}

// Kunci URL: pencarian, status, rentang tanggal, dan halaman (tombol Kembali dari detail invoice mengembalikannya).
const INVOICE_FILTER_DEFAULTS = { q: '', status: 'all', dari: '', sampai: '', hal: '1' };
const isDateKey = (v: string) => /^\d{4}-\d{2}-\d{2}$/.test(v);
const INVOICE_FILTER_RULES: FilterRules<typeof INVOICE_FILTER_DEFAULTS> = {
  status: (v) => /^[a-z_]+$/.test(v),
  dari: isDateKey,
  sampai: isDateKey,
  hal: isPageNumber,
};

export default function InvoicesPage() {
  const router = useRouter();
  const [filters, setFilters] = useUrlFilters(INVOICE_FILTER_DEFAULTS, INVOICE_FILTER_RULES);
  const search = filters.q;
  const setSearch = (value: string) => setFilters({ q: value });
  const status = filters.status;
  // Filter apa pun berubah -> balik ke halaman 1, biar gak nyangkut di halaman yang udah gak ada hasilnya. Direset
  // di setter (bukan di efek yang jalan saat halaman dibuka) supaya halaman yang dipulihkan dari URL tidak tertimpa.
  const setStatus = (value: string) => setFilters({ status: value, hal: '1' });
  const from = filters.dari;
  const setFrom = (value: string) => setFilters({ dari: value, hal: '1' });
  const to = filters.sampai;
  const setTo = (value: string) => setFilters({ sampai: value, hal: '1' });
  const page = Number(filters.hal);
  const setPage = (value: number | ((prev: number) => number)) =>
    setFilters({ hal: String(typeof value === 'function' ? value(page) : value) });
  // Nilai awal dari URL supaya kueri pertama sudah memakai pencarian yang dipulihkan.
  const [debounced, setDebounced] = React.useState(filters.q.trim());

  React.useEffect(() => {
    const next = search.trim();
    // Tidak berubah (mis. nilai awal dari URL): jangan reset halaman, karena halaman yang dipulihkan harus bertahan.
    if (next === debounced) return;
    const t = setTimeout(() => {
      setDebounced(next);
      setFilters({ hal: '1' });
    }, 300);
    return () => clearTimeout(t);
  }, [search, debounced, setFilters]);

  const params = new URLSearchParams({ page: String(page), pageSize: '20' });
  if (debounced) params.set('q', debounced);
  if (status !== 'all') params.set('status', status);
  if (from) params.set('from', from);
  if (to) params.set('to', to);

  const { data, isLoading, isError } = useQuery({
    queryKey: ['invoices', debounced, status, from, to, page],
    queryFn: () => apiClient.get<InvoicePage>(`/invoices?${params.toString()}`),
  });

  return (
    <div className="grid gap-6">
      <div>
        <h1 className="text-2xl font-semibold tracking-tight">Riwayat Transaksi</h1>
        <p className="mt-1 text-sm text-muted-foreground">
          Semua invoice dari transaksi POS - cari, filter, atau cetak ulang.
        </p>
      </div>

      {/* Tiap kolom filter dikasih Label yang sama tingginya (termasuk yang
          search/status, walau labelnya gak "penting" secara isi) - biar
          input-nya semua rata sejajar satu baris, gak jaggy kayak
          sebelumnya (search & status gak ada label, jadi lebih naik ke atas
          dibanding Dari/Sampai Tanggal yang ada label-nya). */}
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        <div className="grid gap-1.5 sm:col-span-2 lg:col-span-1">
          <Label htmlFor="q" className="text-xs text-muted-foreground">
            Cari
          </Label>
          <div className="relative">
            <Search className="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-muted-foreground" />
            <Input
              id="q"
              placeholder="No. invoice, nama, HP..."
              className="pl-9"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
        </div>
        <div className="grid gap-1.5">
          <Label htmlFor="status" className="text-xs text-muted-foreground">
            Status
          </Label>
          <Select value={status} onValueChange={setStatus}>
            <SelectTrigger id="status" className="w-full">
              <SelectValue placeholder="Semua Status" />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="all">Semua Status</SelectItem>
              {STATUS_OPTIONS.map((s) => (
                <SelectItem key={s.value} value={s.value}>
                  {s.label}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        </div>
        <div className="grid gap-1.5">
          <Label htmlFor="from" className="text-xs text-muted-foreground">
            Dari Tanggal
          </Label>
          <Input id="from" type="date" value={from} onChange={(e) => setFrom(e.target.value)} />
        </div>
        <div className="grid gap-1.5">
          <Label htmlFor="to" className="text-xs text-muted-foreground">
            Sampai Tanggal
          </Label>
          <Input id="to" type="date" value={to} onChange={(e) => setTo(e.target.value)} />
        </div>
      </div>

      {isLoading && <LoadingBlock label="Memuat transaksi" />}
      {isError && <ErrorBlock title="Gagal memuat riwayat transaksi" detail="Periksa koneksi internet, lalu muat ulang halaman." />}
      {data && data.items.length === 0 && (
        <p className="text-sm text-muted-foreground">Tidak ada transaksi yang cocok.</p>
      )}

      {data && data.items.length > 0 && (
        <>
          <div className={panelClass}>
            <PanelTitle title="Riwayat Transaksi" count={data.total} />
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>No. Invoice</TableHead>
                  <TableHead>Pelanggan</TableHead>
                  <TableHead>Tanggal</TableHead>
                  <TableHead>Total</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead className="w-10" />
                </TableRow>
              </TableHeader>
              <TableBody>
                {data.items.map((inv) => (
                  <TableRow
                    key={inv.id}
                    className="cursor-pointer"
                    onClick={() => router.push(`/invoices/${inv.id}`)}
                  >
                    <TableCell className="font-medium">
                      <Link
                        href={`/invoices/${inv.id}`}
                        onClick={(e) => e.stopPropagation()}
                        className="hover:underline focus-visible:ring-2 focus-visible:ring-ring"
                      >
                        {inv.number}
                      </Link>
                    </TableCell>
                    <TableCell
                      className="text-muted-foreground"
                      onClick={(e) => inv.member && e.stopPropagation()}
                    >
                      {inv.member ? (
                        <Link
                          href={`/members/${inv.member.id}`}
                          className="hover:text-foreground hover:underline"
                        >
                          {inv.customerName || inv.member.name}
                        </Link>
                      ) : (
                        inv.customerName || '-'
                      )}
                    </TableCell>
                    <TableCell className="text-muted-foreground">
                      {formatDateTime(inv.createdAt)}
                    </TableCell>
                    <TableCell className="font-medium">{formatRupiah(inv.grandTotal)}</TableCell>
                    <TableCell>
                      <Badge variant={invoiceStatusVariant(inv.status)}>
                        {statusLabel(inv.status)}
                      </Badge>
                    </TableCell>
                    <TableCell onClick={(e) => e.stopPropagation()}>
                      <PrintMenu invoiceId={inv.id} serviceOrders={inv.serviceOrders} />
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </div>

          <div className="flex items-center justify-between">
            <p className="text-sm text-muted-foreground">
              Halaman {data.page} dari {data.totalPages} ({data.total} transaksi)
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

