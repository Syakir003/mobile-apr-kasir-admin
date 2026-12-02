'use client';

import * as React from 'react';
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { toast } from 'sonner';

import { apiClient, ApiError } from '@/lib/api-client';
import { formatDate } from '@/lib/format';
import { trimmedOrUndefined } from '@/lib/form-number';
import { ConfirmDialog } from '@/components/confirm-dialog';
import { LoadingBlock } from '@/components/query-state';
import { Button } from '@/components/ui/button';
import { Checkbox } from '@/components/ui/checkbox';
import { Label } from '@/components/ui/label';
import { Textarea } from '@/components/ui/textarea';

// Satu gulungan/tabung sparepart yang dilacak per wadah (pipa, kabel, freon).
export interface SparepartBatch {
  id: string;
  supplierName: string | null;
  stock: string;
  createdAt: string;
}

const round2 = (n: number) => Math.round(n * 100) / 100;

/**
 * Menyingkirkan beberapa tabung/gulungan sekaligus dari stok, tanpa peduli sisa kg-nya (keputusan Dennis, 2026-12-02).
 * Yang dikirim ke server tetap opname biasa: tiap tabung yang dicentang disetel ke sisa 0 dalam SATU permintaan,
 * jadi atomik (satu gagal, semuanya batal) dan tercatat sebagai pergerakan "Opname". Tabung bersisa 0 tidak muncul lagi
 * di daftar mana pun karena daftar wadah hanya menampilkan sisa lebih dari 0.
 */
export function OpnameHapusWadah({
  sparepart,
  wadah,
  batches,
  loading,
}: {
  sparepart: { id: string; name: string; unit: string; stock: string };
  /** Sebutan wadah menurut master sparepart, mis. "tabung" atau "roll". */
  wadah: string;
  batches: SparepartBatch[] | undefined;
  loading: boolean;
}) {
  const queryClient = useQueryClient();
  const headingId = React.useId();
  const [picked, setPicked] = React.useState<ReadonlySet<string>>(() => new Set());
  const [note, setNote] = React.useState('');
  const [confirming, setConfirming] = React.useState(false);

  const list = batches ?? [];
  // Hanya yang masih ada di daftar: wadah yang sudah habis dari tempat lain tidak ikut terkirim.
  const chosen = list.filter((b) => picked.has(b.id));
  const total = round2(chosen.reduce((sum, b) => sum + Number(b.stock), 0));
  const before = Number(sparepart.stock);
  const after = round2(before - total);
  const allPicked = list.length > 0 && chosen.length === list.length;
  const unit = sparepart.unit;

  function toggle(id: string) {
    setPicked((prev) => {
      const next = new Set(prev);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return next;
    });
  }

  const mutation = useMutation({
    mutationFn: (ids: string[]) =>
      apiClient.post<{ systemQty: number }[]>('/stock/opname', {
        items: ids.map((itemCostId) => ({ kind: 'sparepart', refId: sparepart.id, itemCostId, physicalQty: 0 })),
        note: trimmedOrUndefined(note),
      }),
    onSuccess: (results) => {
      // Yang dihitung = sisa sistem saat disimpan (bisa beda dari layar bila ada penjualan sesaat sebelumnya).
      const removed = round2(results.reduce((sum, r) => sum + r.systemQty, 0));
      toast.success(`${results.length} ${wadah} dihapus dari stok (total ${removed} ${unit}).`);
      setPicked(new Set());
      setNote('');
      void queryClient.invalidateQueries({ queryKey: ['spareparts'] });
      void queryClient.invalidateQueries({ queryKey: ['sparepart-batches', sparepart.id] });
      void queryClient.invalidateQueries({ queryKey: ['stock-movements'] });
    },
    onError: (err) => {
      toast.error(err instanceof ApiError ? err.message : `Gagal menghapus ${wadah}.`);
    },
  });

  if (loading) return <LoadingBlock label={`Memuat ${wadah}`} />;
  if (list.length === 0) {
    return <p className="text-sm text-muted-foreground">Tidak ada {wadah} yang masih ada stoknya.</p>;
  }

  return (
    <div className="grid gap-4">
      <div className="grid gap-2">
        <div className="flex items-center justify-between gap-2">
          <p id={headingId} className="text-sm font-medium">
            Pilih {wadah} yang dihapus
          </p>
          <Button
            type="button"
            variant="outline"
            size="sm"
            className="cursor-pointer"
            onClick={() => setPicked(allPicked ? new Set() : new Set(list.map((b) => b.id)))}
          >
            {allPicked ? 'Lepas semua' : `Pilih semua (${list.length})`}
          </Button>
        </div>
        <div role="group" aria-labelledby={headingId} className="grid gap-1">
          {list.map((b) => (
            <label
              key={b.id}
              className="flex min-h-11 cursor-pointer items-center gap-3 rounded-md border px-3 py-2 text-sm transition-colors hover:bg-accent has-[[data-state=checked]]:border-primary has-[[data-state=checked]]:bg-accent"
            >
              <Checkbox checked={picked.has(b.id)} onCheckedChange={() => toggle(b.id)} />
              <span className="flex-1">
                Masuk {formatDate(b.createdAt)}
                {b.supplierName ? ` • ${b.supplierName}` : ''}
              </span>
              <span className="font-medium">
                {Number(b.stock)} {unit}
              </span>
            </label>
          ))}
        </div>
      </div>

      {chosen.length > 0 && (
        <p role="status" className="rounded-md bg-amber-500/15 px-3 py-2 text-sm text-amber-900 dark:text-amber-200">
          {chosen.length} {wadah} dipilih, total {total} {unit}. Stok {sparepart.name} jadi {after} {unit} (sekarang {before}).
        </p>
      )}

      <div className="grid gap-2">
        <Label htmlFor={`${headingId}-note`}>Catatan</Label>
        <Textarea
          id={`${headingId}-note`}
          rows={2}
          placeholder={`Opsional, mis. ${wadah} rusak atau salah catat`}
          value={note}
          onChange={(e) => setNote(e.target.value)}
        />
      </div>

      <Button
        type="button"
        variant="destructive"
        disabled={chosen.length === 0 || mutation.isPending}
        onClick={() => setConfirming(true)}
      >
        {mutation.isPending ? 'Menghapus...' : chosen.length === 0 ? `Centang ${wadah} dulu` : `Hapus ${chosen.length} ${wadah}`}
      </Button>

      <ConfirmDialog
        open={confirming}
        onOpenChange={setConfirming}
        title={`Hapus ${chosen.length} ${wadah}?`}
        description={`${sparepart.name}: ${chosen.length} ${wadah} dengan total ${total} ${unit} dikeluarkan dari stok. Stok jadi ${after} ${unit} dari ${before}. Untuk mengembalikannya, catat lagi sebagai barang masuk.`}
        confirmLabel="Ya, hapus"
        destructive
        onConfirm={() => mutation.mutate(chosen.map((b) => b.id))}
      />
    </div>
  );
}
