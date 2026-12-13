'use client';

import * as React from 'react';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { toast } from 'sonner';
import { AlertTriangle, ArrowLeft, CheckCircle2 } from 'lucide-react';

import { apiClient, ApiError } from '@/lib/api-client';
import { gudangScanOn } from '@/lib/gudang-scan';
import { formatDate } from '@/lib/format';
import { BarcodeScanner } from '@/components/barcode-scanner';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import { LoadingBlock } from '@/components/query-state';

interface PendingInvoice {
  invoiceId: string;
  invoiceNumber: string;
  customerName: string | null;
  createdAt: string;
  pendingLines: number;
  pendingUnits: number;
}

interface FulfillmentLine {
  refId: string;
  productName: string;
  acRole: 'indoor' | 'outdoor' | null;
  pairName: string | null;
  qtyTotal: number;
  qtyFulfilled: number;
  qtyRemaining: number;
}

interface InvoiceFulfillment {
  invoiceId: string;
  invoiceNumber: string;
  customerName: string | null;
  lines: FulfillmentLine[];
}

interface FulfillResult {
  unitCode?: string;
  productName?: string | null;
  acRole?: 'indoor' | 'outdoor' | null;
  swapped?: boolean;
  releasedUnitCode?: string;
}

// Hasil scan terakhir — tetap tampil di layar (toast cepat hilang, gudang
// sering menoleh ke rak dulu) sampai scan berikutnya.
type LastScan = { ok: true; text: string; sub?: string } | { ok: false; text: string };

// Tahap KEDUA checkout (Siklus QR per-unit): kasir cuma checkout (unit
// "dijatah"/reserved); GUDANG yang mengambil unit dari rak dan menscan
// QR-nya di sini. Baru saat discan unit resmi KELUAR dan stok berkurang.
export function KasirScanClient() {
  const [selectedInvoiceId, setSelectedInvoiceId] = React.useState<string | null>(null);
  const [lastScan, setLastScan] = React.useState<LastScan | null>(null);
  const [manualLine, setManualLine] = React.useState<FulfillmentLine | null>(null);
  const [manualPassword, setManualPassword] = React.useState('');
  const [manualError, setManualError] = React.useState<string | null>(null);
  const queryClient = useQueryClient();

  // Scan gudang bisa dimatikan admin (Pengaturan Sistem); menu ini lalu disembunyikan,
  // tetapi halaman tetap bisa dibuka lewat tautan lama/notifikasi.
  const configQuery = useQuery({
    queryKey: ['app-config'],
    queryFn: () => apiClient.get<Record<string, string>>('/app-config'),
  });
  const scanOff = configQuery.data !== undefined && !gudangScanOn(configQuery.data);

  const pendingQuery = useQuery({
    queryKey: ['kasir-scan', 'pending'],
    queryFn: () => apiClient.get<PendingInvoice[]>('/kasir-scan/pending'),
    enabled: !selectedInvoiceId,
  });

  const invoiceQuery = useQuery({
    queryKey: ['kasir-scan', 'invoice', selectedInvoiceId],
    queryFn: () => apiClient.get<InvoiceFulfillment>(`/kasir-scan/invoices/${selectedInvoiceId}`),
    enabled: !!selectedInvoiceId,
  });

  function refreshAfterFulfill() {
    void queryClient.invalidateQueries({ queryKey: ['kasir-scan', 'invoice', selectedInvoiceId] });
    void queryClient.invalidateQueries({ queryKey: ['kasir-scan', 'pending'] });
  }

  const scanMutation = useMutation({
    mutationFn: (code: string) =>
      apiClient.post<FulfillResult>('/kasir-scan/scan', { invoiceId: selectedInvoiceId, qrToken: code }),
    onSuccess: (res) => {
      setLastScan({
        ok: true,
        text: `${res?.unitCode ?? 'Unit'}${res?.productName ? ` · ${res.productName}` : ''}${roleSuffix(res?.acRole)} sudah keluar`,
        sub: res?.swapped
          ? `Menggantikan jatah ${res.releasedUnitCode ?? 'unit lain'}, yang dikembalikan ke stok.`
          : undefined,
      });
      refreshAfterFulfill();
    },
    onError: (err) => {
      setLastScan({ ok: false, text: err instanceof ApiError ? err.message : 'Gagal memproses scan' });
    },
  });

  function closeManual() {
    setManualLine(null);
    setManualPassword('');
    setManualError(null);
  }

  const manualMutation = useMutation({
    mutationFn: (v: { refId: string; password: string }) =>
      apiClient.post<FulfillResult>('/kasir-scan/manual-fulfill', {
        invoiceId: selectedInvoiceId,
        refId: v.refId,
        password: v.password,
      }),
    onSuccess: (res) => {
      setLastScan({
        ok: true,
        text: `${res?.unitCode ?? 'Unit'}${res?.productName ? ` · ${res.productName}` : ''}${roleSuffix(res?.acRole)} ditandai keluar (manual)`,
      });
      closeManual();
      refreshAfterFulfill();
    },
    onError: (err) => {
      const message = err instanceof ApiError ? err.message : 'Gagal menandai manual';
      // Password salah: dialog tetap terbuka supaya bisa langsung diulang.
      if (message === 'Password salah') {
        setManualError(message);
        setManualPassword('');
        return;
      }
      toast.error(message);
      closeManual();
    },
  });

  if (!selectedInvoiceId) {
    return (
      <div className="grid gap-6">
        <div>
          <h1 className="text-2xl font-semibold tracking-tight">Keluar Gudang</h1>
          <p className="mt-1 text-sm text-muted-foreground">
            Konfirmasi unit AC yang benar-benar keluar dari gudang untuk invoice yang sudah checkout.
          </p>
        </div>

        {scanOff && (
          <p className="rounded-lg border bg-muted/50 p-3 text-sm">
            Scan gudang sedang dinonaktifkan di Pengaturan Sistem. Unit AC langsung keluar saat kasir checkout,
            jadi tidak ada yang perlu discan di sini.
          </p>
        )}

        <details className="text-sm">
          <summary className="w-fit cursor-pointer rounded-sm text-primary underline-offset-2 hover:underline focus-visible:ring-2 focus-visible:ring-ring">
            Cara kerja Keluar Gudang
          </summary>
          <p className="mt-3 text-muted-foreground">
            Unit yang sudah di-checkout kasir baru dijatah. Stok resmi berkurang setelah unitnya discan di sini.
          </p>
          <ol className="mt-3 grid gap-3 sm:grid-cols-3">
            <li>
              <p className="font-medium">1. Kasir checkout</p>
              <p className="mt-0.5 text-muted-foreground">Invoice terbit dan unit dijatah. Muncul di daftar di bawah.</p>
            </li>
            <li>
              <p className="font-medium">2. Ambil unit dari rak</p>
              <p className="mt-0.5 text-muted-foreground">
                Ambil unit sesuai produk di invoice. Boleh unit mana saja yang setipe.
              </p>
            </li>
            <li>
              <p className="font-medium">3. Scan QR di label</p>
              <p className="mt-0.5 text-muted-foreground">Pilih invoice, scan QR di kardus unit. Unit ditandai keluar.</p>
            </li>
          </ol>
        </details>

        <div>
          <h2 className="mb-3 text-base font-semibold">Menunggu dikeluarkan</h2>
          {pendingQuery.isLoading && <LoadingBlock label="Memuat data" />}
          {pendingQuery.data?.length === 0 && (
            <Card className="py-0">
              <CardContent className="flex items-center gap-2 py-4 text-sm text-muted-foreground">
                <CheckCircle2 className="size-5 text-status-success" />
                Tidak ada unit yang menunggu. Semua invoice sudah selesai dikeluarkan.
              </CardContent>
            </Card>
          )}
          <div className="grid gap-2">
            {pendingQuery.data?.map((inv) => (
              <Card key={inv.invoiceId} className="py-0 transition-colors hover:bg-accent">
                <CardContent className="px-0">
                  <button
                    type="button"
                    className="flex w-full items-center justify-between gap-3 rounded-xl px-5 py-3 text-left focus-visible:ring-2 focus-visible:ring-ring"
                    onClick={() => {
                      setLastScan(null);
                      setSelectedInvoiceId(inv.invoiceId);
                    }}
                  >
                    <div>
                      <p className="text-sm font-medium">{inv.invoiceNumber}</p>
                      <p className="text-xs text-muted-foreground">
                        {inv.customerName ?? '-'} · {formatDate(inv.createdAt)}
                      </p>
                    </div>
                    <Badge variant="secondary">{inv.pendingUnits} unit belum keluar</Badge>
                  </button>
                </CardContent>
              </Card>
            ))}
          </div>
        </div>
      </div>
    );
  }

  const data = invoiceQuery.data;
  const totalUnits = data?.lines.reduce((a, l) => a + l.qtyTotal, 0) ?? 0;
  const doneUnits = data?.lines.reduce((a, l) => a + l.qtyFulfilled, 0) ?? 0;
  const allDone = !!data && totalUnits > 0 && doneUnits === totalUnits;

  return (
    <div className="grid gap-6">
      <div>
        <Button variant="ghost" size="sm" className="mb-2 -ml-2" onClick={() => setSelectedInvoiceId(null)}>
          <ArrowLeft className="size-4" />
          Kembali ke daftar
        </Button>
        <h1 className="text-2xl font-semibold tracking-tight">{data?.invoiceNumber ?? '...'}</h1>
        <p className="text-sm text-muted-foreground">{data?.customerName ?? '-'}</p>
        {data && (
          <div className="mt-3 max-w-sm">
            <p className="text-sm font-medium">
              {doneUnits} dari {totalUnits} unit sudah keluar
            </p>
            <div className="mt-1.5 h-2 overflow-hidden rounded-full bg-muted">
              <div
                className="h-full rounded-full bg-status-success transition-all"
                style={{ width: `${totalUnits ? (doneUnits / totalUnits) * 100 : 0}%` }}
              />
            </div>
          </div>
        )}
      </div>

      {allDone ? (
        <Card>
          <CardContent className="flex items-center gap-2 py-6 text-sm">
            <CheckCircle2 className="size-5 text-status-success" />
            Semua unit di invoice ini sudah keluar dari gudang.
          </CardContent>
        </Card>
      ) : (
        <Card panel>
          <CardHeader>
            <CardTitle className="text-base">Scan unit</CardTitle>
            <CardDescription>
              Arahkan kamera ke QR di label unit, atau ketik kode label (contoh PRD-0001-U0007).
            </CardDescription>
          </CardHeader>
          <CardContent className="grid gap-3">
            <BarcodeScanner
              onDetect={(code) => scanMutation.mutate(code)}
              manualPlaceholder="Ketik kode label, mis. PRD-0001-U0007"
            />
          </CardContent>
        </Card>
      )}

      {lastScan && (
        <div
          role="status"
          className={`flex items-start gap-2 rounded-md border p-3 text-sm ${
            lastScan.ok
              ? 'border-status-success/40 bg-status-success/10 text-green-800 dark:text-status-success'
              : 'border-destructive/40 bg-destructive/10 text-destructive'
          }`}
        >
          {lastScan.ok ? (
            <CheckCircle2 className="mt-0.5 size-4 shrink-0" />
          ) : (
            <AlertTriangle className="mt-0.5 size-4 shrink-0" />
          )}
          <div>
            <p className="font-medium">{lastScan.text}</p>
            {lastScan.ok && lastScan.sub && <p className="mt-0.5 text-xs opacity-80">{lastScan.sub}</p>}
          </div>
        </div>
      )}

      <div className="grid gap-3">
        {data?.lines.map((line) => (
          <Card key={line.refId}>
            <CardContent className="flex items-center justify-between gap-3 py-4">
              <div>
                <p className="font-medium">
                  {line.productName}
                  {line.acRole && (
                    <Badge variant={line.acRole === 'indoor' ? 'default' : 'secondary'} className="ml-2 align-middle">
                      {line.acRole === 'indoor' ? 'Indoor' : 'Outdoor'}
                    </Badge>
                  )}
                </p>
                {line.pairName && (
                  <p className="text-xs text-muted-foreground">
                    Satu paket. Pasangan {line.acRole === 'indoor' ? 'Outdoor' : 'Indoor'}: {line.pairName}
                  </p>
                )}
                <p className="text-sm text-muted-foreground">
                  {line.qtyFulfilled} dari {line.qtyTotal} unit sudah keluar
                </p>
              </div>
              {line.qtyRemaining > 0 ? (
                <Button variant="outline" size="sm" onClick={() => setManualLine(line)}>
                  Tandai manual
                </Button>
              ) : (
                <Badge variant="outline" className="gap-1">
                  <CheckCircle2 className="size-3.5 text-status-success" />
                  Selesai
                </Badge>
              )}
            </CardContent>
          </Card>
        ))}
      </div>

      <Dialog open={!!manualLine} onOpenChange={(open) => !open && closeManual()}>
        <DialogContent>
          <form
            className="grid gap-4"
            onSubmit={(e) => {
              e.preventDefault();
              if (!manualLine || !manualPassword) return;
              manualMutation.mutate({ refId: manualLine.refId, password: manualPassword });
            }}
          >
            <DialogHeader>
              <DialogTitle>Tandai 1 unit keluar tanpa scan?</DialogTitle>
              <DialogDescription>
                {manualLine?.productName}. Sistem mengambil 1 unit yang dijatah paling lama. Masukkan password akun
                Anda sebagai pengganti scan barcode.
              </DialogDescription>
            </DialogHeader>
            <div className="grid gap-2">
              <Label htmlFor="manual-password">Password akun Anda</Label>
              <Input
                id="manual-password"
                type="password"
                autoComplete="current-password"
                autoFocus
                value={manualPassword}
                onChange={(e) => {
                  setManualPassword(e.target.value);
                  setManualError(null);
                }}
                aria-invalid={!!manualError}
                aria-describedby={manualError ? 'manual-password-error' : undefined}
              />
              {manualError && (
                <p id="manual-password-error" role="alert" className="text-sm text-destructive">
                  {manualError}
                </p>
              )}
            </div>
            <DialogFooter>
              <Button type="button" variant="outline" onClick={closeManual}>
                Batal
              </Button>
              <Button type="submit" disabled={manualMutation.isPending || !manualPassword}>
                Tandai keluar
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>
    </div>
  );
}

function roleSuffix(role?: 'indoor' | 'outdoor' | null): string {
  return role === 'indoor' ? ' (Indoor)' : role === 'outdoor' ? ' (Outdoor)' : '';
}

