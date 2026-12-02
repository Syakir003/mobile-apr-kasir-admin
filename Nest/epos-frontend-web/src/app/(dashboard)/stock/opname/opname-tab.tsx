'use client';

import * as React from 'react';
import { useSearchParams } from 'next/navigation';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { useForm } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { z } from 'zod';
import { toast } from 'sonner';
import { ClipboardCheck, Search } from 'lucide-react';

import { apiClient, ApiError } from '@/lib/api-client';
import { listWithPending } from '@/lib/pending-price';
import { formatDate } from '@/lib/format';
import { requiredNumberField, trimmedOrUndefined } from '@/lib/form-number';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Form, FormControl, FormField, FormItem, FormLabel, FormMessage } from '@/components/ui/form';
import { LoadingBlock } from '@/components/query-state';
import { ProductOpname } from './product-opname';
import { OpnameHapusWadah, type SparepartBatch } from './opname-hapus-wadah';

interface Sparepart {
  id: string;
  name: string;
  category: string | null;
  unit: string;
  stock: string;
  minStock: string;
  batchTracked: boolean;
  // Dipakai menyaring "menunggu harga" (gudang menerima pendingPrice, bukan harga).
  active: boolean;
  sellPrice: string;
  trackingMode?: string | null;
  sellPricePack?: string | null;
  pendingPrice?: boolean;
  // Sebutan wadah di master sparepart (tabung, roll, dus), dipakai di tombol "Hapus ...".
  packUnit?: string | null;
}

interface OpnameResult {
  refId: string;
  itemCostId: string | null;
  name: string;
  systemQty: number;
  physicalQty: number;
  delta: number;
}

function toastOpnameResult(result: OpnameResult) {
  if (result.delta === 0) {
    toast.success('Stok sudah sesuai, tidak ada perubahan.');
    return;
  }
  const sign = result.delta > 0 ? '+' : '';
  toast.success(`Stok dikoreksi ${sign}${result.delta} (sistem ${result.systemQty}, fisik ${result.physicalQty}).`);
}

// `amount` = angka yang diketik: sisa fisik (mode "fisik") atau jumlah yang dikurangi (mode "kurangi"). Yang dikirim
// ke server tetap `physicalQty` (sisa fisik), jadi backend tidak tahu bedanya.
const opnameSchema = z.object({
  amount: requiredNumberField('Jumlah wajib diisi'),
  note: z.string().optional(),
});
type OpnameValues = z.infer<typeof opnameSchema>;
const emptyValues: OpnameValues = { amount: '', note: '' };
// 'hapus' hanya untuk sparepart per gulungan/tabung (centang beberapa, lihat opname-hapus-wadah.tsx); 'kurangi' hanya
// untuk sparepart biasa. Keduanya menjalankan opname di server.
type OpnameMode = 'fisik' | 'kurangi' | 'hapus';
const round2 = (n: number) => Math.round(n * 100) / 100;

/** Pesan galat untuk angka yang diketik, atau null bila boleh (atau belum diisi). */
function amountError(mode: OpnameMode, amount: number | null, systemQty: number): string | null {
  if (amount === null) return null;
  if (amount < 0) return 'Tidak boleh minus.';
  if (round2(amount) !== amount) return 'Maksimal 2 angka di belakang koma.';
  if (mode === 'kurangi') {
    if (amount === 0) return 'Isi jumlah lebih dari 0.';
    if (amount > systemQty) return `Melebihi stok sistem (${systemQty}).`;
  }
  return null;
}

// Opname = hitung fisik lalu samakan angka sistem. Sparepart lewat angka stok;
// produk AC lewat jumlah unit (unit terbaru dihapus, labelnya dicabut).
export function OpnameTab() {
  const [kind, setKind] = React.useState<'sparepart' | 'produk'>(
    useSearchParams().get('produk') ? 'produk' : 'sparepart',
  );
  return (
    <div className="grid gap-6">
      <div className="flex gap-2">
        {(['sparepart', 'produk'] as const).map((k) => (
          <Button key={k} variant={kind === k ? 'default' : 'outline'} size="sm" onClick={() => setKind(k)}>
            {k === 'sparepart' ? 'Sparepart' : 'Produk AC'}
          </Button>
        ))}
      </div>
      {kind === 'sparepart' ? <SparepartOpname /> : <ProductOpname />}
    </div>
  );
}

function SparepartOpname() {
  const queryClient = useQueryClient();
  const [search, setSearch] = React.useState('');
  // ?refId=... = dibuka dari daftar/detail sparepart dengan barang sudah terpilih.
  const refId = useSearchParams().get('refId');
  const [selectedId, setSelectedId] = React.useState<string | null>(refId);
  const [batchId, setBatchId] = React.useState<string | null>(null);
  const [mode, setMode] = React.useState<OpnameMode>('fisik');

  const sparepartsQuery = useQuery({
    queryKey: ['spareparts'],
    // Termasuk yang "menunggu harga": stok barang baru dari gudang juga harus bisa dikoreksi.
    queryFn: () => listWithPending('active', (s) => apiClient.get<Sparepart[]>(`/spareparts?status=${s}`)),
  });
  // Selalu baca ulang dari daftar terbaru (stok sistem berubah setelah koreksi).
  const selected = sparepartsQuery.data?.find((s) => s.id === selectedId) ?? null;

  const batchesQuery = useQuery({
    queryKey: ['sparepart-batches', selectedId],
    queryFn: () => apiClient.get<SparepartBatch[]>(`/spareparts/${selectedId}/batches`),
    enabled: !!selected?.batchTracked,
  });
  const batch = batchesQuery.data?.find((b) => b.id === batchId) ?? null;

  const form = useForm<OpnameValues>({ resolver: zodResolver(opnameSchema), defaultValues: emptyValues });

  // Per gulungan: yang dihitung stok gulungan itu. Selain itu: stok total.
  const needsBatch = !!selected?.batchTracked;
  const systemQty = needsBatch ? Number(batch?.stock ?? 0) : Number(selected?.stock ?? 0);
  const amountRaw = form.watch('amount');
  const hasAmount = String(amountRaw ?? '').trim() !== '' && !Number.isNaN(Number(amountRaw));
  const amount = hasAmount ? Number(amountRaw) : null;
  const inputError = amountError(mode, amount, systemQty);
  // Sisa fisik yang akan disetel: mode "fisik" = angka yang diketik, mode "kurangi" = stok sistem dikurangi angka itu.
  const physical =
    amount === null || inputError ? null : mode === 'fisik' ? amount : round2(systemQty - amount);
  const delta = physical === null ? null : round2(physical - systemQty);
  const unitName = selected?.unit ?? '';
  const wadah = selected?.packUnit?.trim() || 'gulungan';
  const modeOptions: readonly (readonly [OpnameMode, string])[] = needsBatch
    ? [
        ['fisik', 'Sisa fisik'],
        ['hapus', `Hapus ${wadah}`],
      ]
    : [
        ['fisik', 'Sisa fisik'],
        ['kurangi', 'Kurangi sebanyak'],
      ];
  const heading = mode === 'hapus' ? `Hapus ${wadah}` : mode === 'kurangi' ? 'Kurangi stok' : 'Hitung fisik';
  const hint =
    mode === 'hapus'
      ? `Centang ${wadah} yang mau dikeluarkan dari stok, boleh lebih dari satu. Berapa pun sisanya, ikut dihapus.`
      : mode === 'kurangi'
        ? 'Isi berapa yang dikurangi. Sisa barunya dihitung otomatis.'
        : 'Isi jumlah yang kamu hitung di rak. Selisihnya dihitung otomatis.';

  function pick(s: Sparepart) {
    setSelectedId(s.id);
    setBatchId(null);
    setMode('fisik');
    form.reset(emptyValues);
  }

  const mutation = useMutation({
    mutationFn: (values: { physicalQty: number; note?: string }) =>
      apiClient.post<OpnameResult[]>('/stock/opname', {
        items: [
          {
            kind: 'sparepart',
            refId: selected!.id,
            ...(needsBatch ? { itemCostId: batchId } : {}),
            physicalQty: values.physicalQty,
          },
        ],
        note: trimmedOrUndefined(values.note),
      }),
    onSuccess: (result) => {
      toastOpnameResult(result[0]);
      form.reset(emptyValues);
      void queryClient.invalidateQueries({ queryKey: ['spareparts'] });
      void queryClient.invalidateQueries({ queryKey: ['sparepart-batches', selectedId] });
      void queryClient.invalidateQueries({ queryKey: ['stock-movements'] });
    },
    onError: (err) => {
      toast.error(err instanceof ApiError ? err.message : 'Gagal menyimpan opname.');
    },
  });

  const q = search.trim().toLowerCase();
  const filtered = (sparepartsQuery.data ?? []).filter(
    (s) => s.name.toLowerCase().includes(q) || (s.category ?? '').toLowerCase().includes(q),
  );

  return (
    <div className="grid items-start gap-6 xl:grid-cols-[360px_1fr]">
      <Card panel>
        <CardHeader>
          <CardTitle className="text-base">1. Pilih sparepart</CardTitle>
        </CardHeader>
        <CardContent>
          <div className="relative mb-3">
            <Search className="absolute top-1/2 left-3 size-4 -translate-y-1/2 text-muted-foreground" />
            <Input aria-label="Cari sparepart" placeholder="Cari nama atau kategori..." className="pl-9" value={search} onChange={(e) => setSearch(e.target.value)} />
          </div>
          {sparepartsQuery.isLoading ? (
            <LoadingBlock label="Memuat data" className="py-6" />
          ) : filtered.length === 0 ? (
            <p className="py-6 text-center text-sm text-muted-foreground">Tidak ada sparepart.</p>
          ) : (
            <div className="grid max-h-[65vh] gap-1 overflow-y-auto">
              {filtered.map((s) => {
                const low = Number(s.minStock) > 0 && Number(s.stock) <= Number(s.minStock);
                return (
                  <button
                    type="button"
                    key={s.id}
                    onClick={() => pick(s)}
                    className={`rounded-md px-2 py-2 text-left transition-colors hover:bg-accent ${selectedId === s.id ? 'bg-accent' : ''}`}
                  >
                    <div className="flex items-center justify-between gap-2">
                      <p className="text-sm font-medium">{s.name}</p>
                      <div className="flex shrink-0 gap-1">
                        {s.batchTracked && <Badge variant="outline">Per {s.packUnit?.trim() || 'gulungan'}</Badge>}
                        {low && <Badge variant="warning">Menipis</Badge>}
                      </div>
                    </div>
                    <p className="text-xs text-muted-foreground">
                      {s.category ?? 'Tanpa kategori'} • Stok {Number(s.stock)} {s.unit}
                    </p>
                  </button>
                );
              })}
            </div>
          )}
        </CardContent>
      </Card>

      <Card panel>
        <CardHeader>
          <CardTitle className="text-base">
            2. {heading}
            {selected ? `: ${selected.name}` : ''}
          </CardTitle>
          {selected && <CardDescription>{hint}</CardDescription>}
        </CardHeader>
        <CardContent>
          {!selected ? (
            <div className="flex flex-col items-center gap-2 py-12 text-center text-sm text-muted-foreground">
              <ClipboardCheck className="size-8" />
              Pilih sparepart di sebelah kiri untuk mulai opname.
            </div>
          ) : (
            <div className="grid gap-4">
              <div role="group" aria-label="Cara mengisi" className="flex flex-wrap gap-2">
                {modeOptions.map(([value, label]) => (
                  <Button
                    key={value}
                    type="button"
                    size="sm"
                    variant={mode === value ? 'default' : 'outline'}
                    aria-pressed={mode === value}
                    className="cursor-pointer"
                    onClick={() => {
                      setMode(value);
                      form.setValue('amount', '');
                    }}
                  >
                    {label}
                  </Button>
                ))}
              </div>

              {needsBatch && mode === 'fisik' && (
                <div className="grid gap-2">
                  <p className="text-sm font-medium">Pilih {wadah} yang dihitung</p>
                  {batchesQuery.isLoading ? (
                    <LoadingBlock label={`Memuat ${wadah}`} />
                  ) : (batchesQuery.data ?? []).length === 0 ? (
                    <p className="text-sm text-muted-foreground">Tidak ada {wadah} yang masih ada stoknya.</p>
                  ) : (
                    <div className="grid gap-1">
                      {batchesQuery.data!.map((b) => (
                        <button
                          type="button"
                          key={b.id}
                          onClick={() => {
                            setBatchId(b.id);
                            form.reset(emptyValues);
                          }}
                          className={`flex items-center justify-between rounded-md border px-3 py-2 text-left text-sm transition-colors hover:bg-accent ${batchId === b.id ? 'border-primary bg-accent' : ''}`}
                        >
                          <span>
                            Masuk {formatDate(b.createdAt)}
                            {b.supplierName ? ` • ${b.supplierName}` : ''}
                          </span>
                          <span className="font-medium">
                            {Number(b.stock)} {selected.unit}
                          </span>
                        </button>
                      ))}
                    </div>
                  )}
                </div>
              )}

              {needsBatch && mode === 'hapus' && (
                <OpnameHapusWadah
                  key={selected.id}
                  sparepart={selected}
                  wadah={wadah}
                  batches={batchesQuery.data}
                  loading={batchesQuery.isLoading}
                />
              )}

              {mode !== 'hapus' && (!needsBatch || batch) && (
                <Form {...form}>
                  <form
                    onSubmit={form.handleSubmit((v) => {
                      if (physical === null) return;
                      mutation.mutate({ physicalQty: physical, note: v.note });
                    })}
                    className="grid gap-4"
                  >
                    <div className="flex items-center justify-between rounded-md border p-3">
                      <span className="text-sm text-muted-foreground">{needsBatch ? `Stok sistem (${wadah} ini)` : 'Stok sistem'}</span>
                      <span className="text-lg font-semibold">
                        {systemQty} {selected.unit}
                      </span>
                    </div>
                    <FormField
                      control={form.control}
                      name="amount"
                      render={({ field }) => (
                        <FormItem>
                          <FormLabel>
                            {mode === 'kurangi' ? `Dikurangi (${selected.unit})` : `Stok fisik (${selected.unit})`}
                          </FormLabel>
                          <div className="flex gap-2">
                            <FormControl>
                              <Input
                                inputMode="decimal"
                                placeholder={mode === 'kurangi' ? 'Jumlah yang dikurangi' : 'Jumlah hasil hitung'}
                                autoFocus
                                {...field}
                              />
                            </FormControl>
                            {mode === 'kurangi' && systemQty > 0 && (
                              <Button
                                type="button"
                                variant="outline"
                                className="shrink-0 cursor-pointer"
                                onClick={() => form.setValue('amount', String(systemQty), { shouldValidate: true })}
                              >
                                Habiskan semua
                              </Button>
                            )}
                          </div>
                          <FormMessage />
                        </FormItem>
                      )}
                    />
                    {inputError && (
                      <p role="alert" className="text-sm text-destructive">
                        {inputError}
                      </p>
                    )}
                    {delta !== null && (
                      <p
                        role="status"
                        className={`rounded-md px-3 py-2 text-sm ${
                          delta === 0
                            ? 'bg-green-600/10 text-green-800 dark:text-green-300'
                            : 'bg-amber-500/15 text-amber-900 dark:text-amber-200'
                        }`}
                      >
                        {mode === 'kurangi'
                          ? `Dikurangi ${amount} ${unitName}: sisa ${physical} ${unitName}.`
                          : delta === 0
                            ? 'Sesuai dengan stok sistem.'
                            : `Selisih ${delta > 0 ? '+' : ''}${delta} ${unitName}: stok sistem akan disetel ke ${physical}.`}
                      </p>
                    )}
                    <FormField
                      control={form.control}
                      name="note"
                      render={({ field }) => (
                        <FormItem>
                          <FormLabel>Catatan</FormLabel>
                          <FormControl>
                            <Textarea rows={2} placeholder="Opsional, mis. barang rusak atau salah catat" {...field} />
                          </FormControl>
                          <FormMessage />
                        </FormItem>
                      )}
                    />
                    <Button type="submit" disabled={mutation.isPending || delta === null}>
                      {mutation.isPending
                        ? 'Menyimpan...'
                        : mode === 'kurangi'
                          ? delta === null
                            ? 'Kurangi stok'
                            : `Kurangi ${amount} ${unitName}`
                          : delta === 0
                            ? 'Simpan (sudah sesuai)'
                            : delta === null
                              ? 'Simpan opname'
                              : `Koreksi stok ${delta > 0 ? '+' : ''}${delta}`}
                    </Button>
                  </form>
                </Form>
              )}
            </div>
          )}
        </CardContent>
      </Card>
    </div>
  );
}
