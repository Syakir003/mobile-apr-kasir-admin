'use client';

import * as React from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { toast } from 'sonner';
import { ArrowLeft, MoreHorizontal } from 'lucide-react';

import { apiClient, ApiError } from '@/lib/api-client';
import { formatDate } from '@/lib/format';
import { wibDateKey } from '@/lib/wib-date';
import { cn } from '@/lib/utils';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Checkbox } from '@/components/ui/checkbox';
import { Card, CardContent } from '@/components/ui/card';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table';
import { ReminderScheduleFields, intervalError } from '@/components/reminder-schedule-fields';
import { PanelTitle } from '@/components/ui/panel';
import {
  BUKAN_AKTIF_HINT,
  LastWaCell,
  STATUS_META,
  STATUS_ORDER,
  STATUS_SHORT,
  scheduleLabel,
  type ScheduleItem,
  type ScheduleResponse,
} from '../../schedule-shared';
import { ErrorBlock, LoadingBlock } from '@/components/query-state';

// Jadwal servis semua set AC milik SATU pelanggan (dibuka dari daftar Monitoring Jadwal). Aksi per set AC
// (kirim pengingat sekarang, atur siklus) ada di sini, bukan di daftar utama.

// Batas "jatuh tempo" (sama dengan isian otomatis form Terima Servis): siklus <= hari ini + 3 hari (WIB), yang terlambat ikut.
function dueLimitKey(): string {
  return wibDateKey(new Date(Date.now() + 3 * 86400000));
}

export function MemberScheduleClient({ memberId }: { memberId: string }) {
  const router = useRouter();
  const queryClient = useQueryClient();
  const [editing, setEditing] = React.useState<ScheduleItem | null>(null);
  const [sending, setSending] = React.useState<ScheduleItem | null>(null);
  // Dialog pilihan "unit dicentang" atau "semua jatuh tempo" untuk Kirim Pengingat banyak unit.
  const [choosing, setChoosing] = React.useState(false);
  // Unit yang dipilih untuk Buat Job Servis. null = admin belum mengubah apa pun, jadi yang tercentang = unit jatuh tempo.
  const [picked, setPicked] = React.useState<Set<string> | null>(null);

  const query = useQuery({
    queryKey: ['reminders', 'schedule', 'member', memberId],
    queryFn: () =>
      apiClient.get<ScheduleResponse>(`/reminders/schedule?memberId=${encodeURIComponent(memberId)}&pageSize=100`),
  });
  const items = query.data?.items ?? [];
  const member = items[0]?.member;

  // Unit dengan job aktif tidak bisa dipilih (backend menolak job baru untuk unit yang masih punya job belum selesai).
  const limit = dueLimitKey();
  const selectableIds = items.filter((u) => !u.adaJobBerjalan).map((u) => u.id);
  const dueIds = items
    .filter(
      (u) =>
        !u.adaJobBerjalan &&
        u.unitStatus === 'aktif' &&
        u.reminderEnabled &&
        !!u.nextServiceDate &&
        wibDateKey(u.nextServiceDate) <= limit,
    )
    .map((u) => u.id);
  const selectedIds = new Set(picked ?? dueIds);
  const selectedList = items.filter((u) => !u.adaJobBerjalan && selectedIds.has(u.id)).map((u) => u.id);

  function toggleUnit(id: string, on: boolean) {
    const next = new Set(selectedIds);
    if (on) next.add(id);
    else next.delete(id);
    setPicked(next);
  }
  function toggleAll(on: boolean) {
    setPicked(on ? new Set(selectableIds) : new Set());
  }

  // Kirim pengingat banyak unit: dirangkum backend per (jenis, tanggal jatuh tempo); unit yang baru dikirimi dilewati.
  const checkedItems = items.filter((u) => selectedList.includes(u.id));
  const dueItems = items.filter((u) => dueIds.includes(u.id));
  const sendMany = useMutation({
    mutationFn: (unitIds: string[]) =>
      apiClient.post<SendManyResult>(`/reminders/members/${encodeURIComponent(memberId)}/send-now`, { unitIds }),
    onSuccess: (res) => {
      const ok = res.messages.filter((m) => m.status === 'terkirim');
      const bad = res.messages.filter((m) => m.status !== 'terkirim');
      const okUnits = ok.reduce((n, m) => n + m.unitIds.length, 0);
      const skippedInfo =
        res.skipped.length > 0
          ? {
              description: `${res.skipped.length} unit dilewati karena pengingatnya baru dikirim dan belum lewat 24 jam: ${res.skipped
                .map((x) => x.label)
                .join(', ')}.`,
              duration: 10000,
            }
          : undefined;
      if (res.messages.length === 0) {
        toast.warning('Tidak ada pengingat yang dikirim.', skippedInfo);
      } else if (bad.length === 0) {
        toast.success(`Pengingat untuk ${okUnits} unit terkirim dalam ${ok.length} pesan.`, skippedInfo);
      } else {
        toast.warning(
          `${ok.length} pesan terkirim, ${bad.length} belum terkirim: ${bad[0].error ?? 'alasan tidak diketahui'}`,
          skippedInfo,
        );
      }
      queryClient.invalidateQueries({ queryKey: ['reminders', 'schedule'] });
      queryClient.invalidateQueries({ queryKey: ['whatsapp-logs'] });
      setChoosing(false);
    },
    onError: (e) => toast.error(e instanceof ApiError ? e.message : 'Gagal mengirim pengingat.'),
  });

  // Nomor/opt-out sama untuk semua unit satu pelanggan, jadi cukup dicek sekali.
  const sendBlocked = !member
    ? null
    : !member.phone
      ? 'Pelanggan tidak punya nomor HP'
      : member.waOptOut
        ? 'Pelanggan memilih tidak menerima WA'
        : null;

  function onSendSelected() {
    if (selectedList.length === 0) {
      toast.warning('Belum ada unit yang ditandai. Centang dulu unit AC yang mau dikirimi pengingat.');
      return;
    }
    // Yang dicentang sama persis dengan semua unit jatuh tempo: tidak ada yang perlu dipilih, langsung kirim.
    const sameAsDue = dueIds.length === selectedList.length && dueIds.every((id) => selectedIds.has(id));
    if (sameAsDue) sendMany.mutate(selectedList);
    else setChoosing(true);
  }

  // Kembali ke daftar dengan pencarian/filter/halaman yang tadi dipakai (tersimpan di URL daftar).
  function goBack() {
    if (window.history.length > 1) router.back();
    else router.push('/reminder-wa');
  }

  const statusCounts = STATUS_ORDER.map((st) => ({ st, n: items.filter((u) => u.status === st).length })).filter(
    (c) => c.n > 0,
  );

  return (
    <div className="grid gap-4">
      <div>
        <button
          type="button"
          onClick={goBack}
          className="mb-2 inline-flex items-center gap-1 text-sm text-muted-foreground hover:text-foreground"
        >
          <ArrowLeft className="size-4" />
          Kembali
        </button>
        <div className="flex flex-wrap items-center gap-3">
          <h1 className="text-2xl font-semibold tracking-tight">{member?.name ?? 'Jadwal servis pelanggan'}</h1>
          {member?.waOptOut && <Badge variant="secondary">Opt-out WA</Badge>}
        </div>
        {member && (
          <p className="mt-1 text-sm text-muted-foreground">
            {member.phone ? (
              member.phone
            ) : (
              <span className="text-amber-700 dark:text-amber-400">Tanpa nomor HP, WA tidak bisa dikirim</span>
            )}
            {' · '}
            {items.length} set AC
            {' · '}
            <Link href={`/members/${memberId}`} className="font-medium text-foreground hover:underline">
              Lihat data pelanggan
            </Link>
          </p>
        )}
        {statusCounts.length > 0 && (
          <div className="mt-3 flex flex-wrap gap-1.5">
            {statusCounts.map(({ st, n }) => (
              <Badge key={st} variant={STATUS_META[st].badge} title={`${n} AC: ${STATUS_META[st].label}`}>
                {STATUS_SHORT[st]} · {n}
              </Badge>
            ))}
          </div>
        )}
      </div>

      {query.isLoading && <LoadingBlock label="Memuat jadwal" />}
      {query.isError && <ErrorBlock title="Gagal memuat jadwal servis pelanggan ini" detail="Periksa koneksi internet, lalu muat ulang halaman." />}
      {query.data && items.length === 0 && (
        <p className="text-sm text-muted-foreground">
          Pelanggan ini belum punya AC yang dipantau (AC belum dipasang, atau pelanggan sudah nonaktif).{' '}
          <Link href={`/members/${memberId}`} className="font-medium text-foreground hover:underline">
            Lihat data pelanggan
          </Link>
        </p>
      )}

      {items.length > 0 && (
        <UnitScheduleTable
          items={items}
          onEdit={setEditing}
          onSend={setSending}
          selectedIds={selectedIds}
          onToggle={toggleUnit}
          onToggleAll={toggleAll}
          createJobHref={`/service-orders/intake?memberId=${memberId}&unitIds=${selectedList.join(',')}`}
          onSendSelected={onSendSelected}
          sendBlocked={sendBlocked}
          sendPending={sendMany.isPending}
        />
      )}

      {editing && <AturDialog key={editing.id} item={editing} onClose={() => setEditing(null)} />}
      {sending && <KirimDialog key={sending.id} item={sending} onClose={() => setSending(null)} />}
      {choosing && member && (
        <KirimBanyakDialog
          memberName={member.name}
          phone={member.phone}
          checked={checkedItems}
          due={dueItems}
          pending={sendMany.isPending}
          onClose={() => setChoosing(false)}
          onSend={(ids) => sendMany.mutate(ids)}
        />
      )}
    </div>
  );
}

/**
 * Tabel set AC satu pelanggan: servis terakhir, siklus, jadwal berikutnya, WA terakhir, dan aksi. Centang unit lalu
 * Buat Job Servis membuka form Terima Servis dengan unit-unit itu sudah terpilih.
 */
export function UnitScheduleTable({
  items,
  onEdit,
  onSend,
  selectedIds,
  onToggle,
  onToggleAll,
  createJobHref,
  onSendSelected,
  sendBlocked,
  sendPending,
}: {
  items: ScheduleItem[];
  onEdit: (u: ScheduleItem) => void;
  onSend: (u: ScheduleItem) => void;
  selectedIds: Set<string>;
  onToggle: (id: string, on: boolean) => void;
  onToggleAll: (on: boolean) => void;
  createJobHref: string;
  onSendSelected: () => void;
  /** Alasan WA tidak bisa dikirim ke pelanggan ini (tanpa HP / opt-out); null = boleh. */
  sendBlocked: string | null;
  sendPending: boolean;
}) {
  const selectable = items.filter((u) => !u.adaJobBerjalan);
  const selectedCount = selectable.filter((u) => selectedIds.has(u.id)).length;
  const allSelected = selectable.length > 0 && selectedCount === selectable.length;

  return (
    <Card className="gap-0 overflow-hidden py-0">
      <PanelTitle
        title="Set AC milik pelanggan"
        count={items.length}
        actions={
          <div className="flex flex-wrap items-center justify-end gap-2">
            <Button
              size="sm"
              variant="outline"
              disabled={!!sendBlocked || sendPending}
              title={sendBlocked ?? 'Kirim pengingat WhatsApp untuk unit AC yang dicentang'}
              onClick={onSendSelected}
            >
              {sendPending ? 'Mengirim...' : selectedCount > 0 ? `Kirim Pengingat (${selectedCount} unit)` : 'Kirim Pengingat'}
            </Button>
            {selectedCount > 0 ? (
              <Button asChild size="sm">
                <Link href={createJobHref}>Buat Job Servis ({selectedCount} unit)</Link>
              </Button>
            ) : (
              <Button size="sm" disabled title="Centang minimal satu unit AC">
                Buat Job Servis
              </Button>
            )}
          </div>
        }
      />
      <CardContent className="p-0">
        <Table>
          <TableHeader className="bg-muted/50">
            <TableRow>
              <TableHead className="w-10">
                <Checkbox
                  aria-label="Pilih semua unit"
                  checked={allSelected}
                  disabled={selectable.length === 0}
                  onCheckedChange={(v) => onToggleAll(v === true)}
                />
              </TableHead>
              <TableHead>AC</TableHead>
              <TableHead>Servis terakhir</TableHead>
              <TableHead>Siklus</TableHead>
              <TableHead>Jadwal berikutnya</TableHead>
              <TableHead className="hidden xl:table-cell">WA terakhir</TableHead>
              <TableHead className="text-right">Aksi</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {items.map((u) => {
              const noPhone = !u.member.phone;
              return (
                <TableRow key={u.id} className={cn(u.status === 'mati' && 'opacity-60')}>
                  <TableCell className="w-10">
                    <Checkbox
                      aria-label={`Pilih ${u.label}${u.roomLocation ? ` - ${u.roomLocation}` : ''}`}
                      checked={selectedIds.has(u.id) && !u.adaJobBerjalan}
                      disabled={u.adaJobBerjalan}
                      title={u.adaJobBerjalan ? 'Masih ada job aktif' : undefined}
                      onCheckedChange={(v) => onToggle(u.id, v === true)}
                    />
                  </TableCell>
                  <TableCell>
                    <div className="font-medium">{u.label}</div>
                    <div className="text-xs text-muted-foreground">
                      {[u.roomLocation, u.pk ? `${u.pk} PK` : null].filter(Boolean).join(' · ') || '-'}
                    </div>
                  </TableCell>
                  <TableCell>{u.lastServiceDate ? formatDate(u.lastServiceDate) : '-'}</TableCell>
                  <TableCell>{u.serviceIntervalDays ? `${u.serviceIntervalDays} hari` : '-'}</TableCell>
                  <TableCell>
                    <div>{u.nextServiceDate ? formatDate(u.nextServiceDate) : '-'}</div>
                    <div className="mt-1 flex flex-wrap gap-1">
                      <Badge variant={STATUS_META[u.status].badge}>{scheduleLabel(u)}</Badge>
                      {u.adaJobBerjalan && <Badge variant="outline">Job berjalan</Badge>}
                      {/* Status "Dalam Maintenance" tanpa job berjalan = tersangkut: pengingat otomatis hanya
                          memproses unit berstatus Aktif, jadi AC ini dilewati sampai statusnya diperbaiki. */}
                      {u.unitStatus === 'dalam_maintenance' && !u.adaJobBerjalan && (
                        <Badge variant="warning" title={BUKAN_AKTIF_HINT}>
                          Status bukan Aktif
                        </Badge>
                      )}
                    </div>
                  </TableCell>
                  <TableCell className="hidden xl:table-cell">
                    <LastWaCell lastWa={u.lastWa} />
                  </TableCell>
                  <TableCell className="text-right">
                    <div className="flex items-center justify-end gap-1">
                      <Button
                        size="sm"
                        variant="outline"
                        disabled={!u.reminderEnabled || !u.nextServiceDate || noPhone || u.member.waOptOut}
                        title={
                          !u.reminderEnabled
                            ? 'Pengingat mati'
                            : !u.nextServiceDate
                              ? 'Belum ada jadwal servis'
                              : noPhone
                                ? 'Pelanggan tidak punya nomor HP'
                                : u.member.waOptOut
                                  ? 'Pelanggan memilih tidak menerima WA'
                                  : 'Kirim pengingat sekarang lewat WhatsApp'
                        }
                        onClick={() => onSend(u)}
                      >
                        Kirim WA
                      </Button>
                      <DropdownMenu>
                        <DropdownMenuTrigger asChild>
                          <Button size="icon" variant="ghost" aria-label="Aksi lainnya" title="Aksi lainnya">
                            <MoreHorizontal className="size-4" />
                          </Button>
                        </DropdownMenuTrigger>
                        <DropdownMenuContent align="end">
                          <DropdownMenuItem onClick={() => onEdit(u)}>Atur siklus pengingat</DropdownMenuItem>
                          <DropdownMenuItem asChild>
                            <Link href={`/ac-units/${u.id}`}>Lihat detail AC</Link>
                          </DropdownMenuItem>
                        </DropdownMenuContent>
                      </DropdownMenu>
                    </div>
                  </TableCell>
                </TableRow>
              );
            })}
          </TableBody>
        </Table>
      </CardContent>
    </Card>
  );
}

function AturDialog({ item, onClose }: { item: ScheduleItem; onClose: () => void }) {
  const queryClient = useQueryClient();
  const [enabled, setEnabled] = React.useState(item.reminderEnabled);
  const [days, setDays] = React.useState(item.serviceIntervalDays != null ? String(item.serviceIntervalDays) : '');

  const prevDays = item.serviceIntervalDays != null ? String(item.serviceIntervalDays) : '';
  const toggled = enabled !== item.reminderEnabled;
  const daysChanged = days.trim() !== prevDays;
  // Siklus wajib diisi saat pengingat DINYALAKAN dari mati atau kalau diisi;
  // unit lama yang masih kosong boleh tetap kosong (hanya ubah saklar).
  const needsDays = enabled && (!item.reminderEnabled || days.trim() !== '');
  const err = needsDays ? intervalError(days) : null;
  const nothingChanged = !toggled && !daysChanged;

  const save = useMutation({
    mutationFn: () =>
      apiClient.patch(`/ac-units/${item.id}`, {
        reminderEnabled: toggled ? enabled : undefined,
        serviceIntervalDays: enabled && days.trim() && daysChanged ? Number(days) : undefined,
      }),
    onSuccess: () => {
      toast.success('Pengingat AC diperbarui.');
      // Prefix ini mencakup daftar per pelanggan, daftar AC per pelanggan, dan hitungan kartu.
      queryClient.invalidateQueries({ queryKey: ['reminders', 'schedule'] });
      queryClient.invalidateQueries({ queryKey: ['ac-units', item.id] });
      onClose();
    },
    onError: (e) => toast.error(e instanceof ApiError ? e.message : 'Gagal menyimpan.'),
  });

  return (
    <Dialog open onOpenChange={(o) => !o && onClose()}>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Atur pengingat servis</DialogTitle>
          <DialogDescription>
            {item.member.name} - {item.label}
            {item.roomLocation ? ` (${item.roomLocation})` : ''}. Satu set AC = satu pengingat.
          </DialogDescription>
        </DialogHeader>
        <ReminderScheduleFields
          enabled={enabled}
          onEnabledChange={setEnabled}
          days={days}
          onDaysChange={setDays}
          baseDate={toggled ? undefined : item.lastServiceDate ? new Date(item.lastServiceDate) : undefined}
        />
        <DialogFooter>
          <Button variant="outline" onClick={onClose}>
            Batal
          </Button>
          <Button disabled={nothingChanged || !!err || save.isPending} onClick={() => save.mutate()}>
            {save.isPending ? 'Menyimpan...' : 'Simpan'}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

type SendManyResult = {
  phone: string;
  messages: { kind: string; dueDate: string; unitIds: string[]; status: string; error: string | null }[];
  skipped: { unitId: string; label: string }[];
};

// Jumlah pesan WA yang dihasilkan: unit dengan jenis (h3 = jadwal depan, h7 = terlewat) dan tanggal jatuh tempo sama
// digabung jadi satu pesan, sama dengan aturan backend.
function countMessages(units: ScheduleItem[]): number {
  const today = wibDateKey(new Date());
  const keys = new Set<string>();
  for (const u of units) {
    if (!u.nextServiceDate) continue;
    const due = wibDateKey(u.nextServiceDate);
    keys.add(`${due < today ? 'h7' : 'h3'}:${due}`);
  }
  return keys.size;
}

function KirimBanyakDialog({
  memberName,
  phone,
  checked,
  due,
  pending,
  onClose,
  onSend,
}: {
  memberName: string;
  phone: string | null;
  checked: ScheduleItem[];
  due: ScheduleItem[];
  pending: boolean;
  onClose: () => void;
  onSend: (unitIds: string[]) => void;
}) {
  const [mode, setMode] = React.useState<'checked' | 'due'>('checked');
  const chosen = mode === 'checked' ? checked : due;
  const messages = countMessages(chosen);
  const options = [
    {
      value: 'checked' as const,
      title: `Unit yang dicentang (${checked.length} unit)`,
      hint: 'Hanya unit AC yang kamu tandai di tabel.',
      disabled: checked.length === 0,
    },
    {
      value: 'due' as const,
      title: `Semua unit yang jatuh tempo (${due.length} unit)`,
      hint: 'Semua AC pelanggan ini yang jadwal servisnya sudah dekat (3 hari lagi) atau terlewat.',
      disabled: due.length === 0,
    },
  ];

  return (
    <Dialog open onOpenChange={(o) => !o && !pending && onClose()}>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Kirim pengingat ke {memberName}</DialogTitle>
          <DialogDescription>
            Pengingat servis dikirim lewat WhatsApp ke {phone ?? 'pelanggan'}, di luar jadwal otomatis. Pilih unit
            yang mau dikirimi.
          </DialogDescription>
        </DialogHeader>
        <fieldset className="grid gap-2">
          <legend className="sr-only">Unit yang dikirimi pengingat</legend>
          {options.map((o) => (
            <label
              key={o.value}
              className={cn(
                'flex cursor-pointer items-start gap-3 rounded-md border p-3 text-sm',
                mode === o.value && 'border-primary bg-primary/5',
                o.disabled && 'cursor-not-allowed opacity-50',
              )}
            >
              <input
                type="radio"
                name="kirim-pengingat-mode"
                value={o.value}
                checked={mode === o.value}
                disabled={o.disabled}
                onChange={() => setMode(o.value)}
                className="mt-0.5 size-4 accent-primary"
              />
              <span>
                <span className="block font-medium">{o.title}</span>
                <span className="block text-muted-foreground">{o.hint}</span>
              </span>
            </label>
          ))}
        </fieldset>
        <p className="text-sm text-muted-foreground" role="status">
          Dikirim sebagai {messages} pesan WA. Unit yang pengingatnya baru dikirim (kurang dari 24 jam) dilewati.
        </p>
        <DialogFooter>
          <Button variant="outline" disabled={pending} onClick={onClose}>
            Batal
          </Button>
          <Button disabled={pending || chosen.length === 0} onClick={() => onSend(chosen.map((u) => u.id))}>
            {pending ? 'Mengirim...' : 'Kirim sekarang'}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

function KirimDialog({ item, onClose }: { item: ScheduleItem; onClose: () => void }) {
  const queryClient = useQueryClient();
  const send = useMutation({
    mutationFn: () =>
      apiClient.post<{ status: string; error: string | null }>(`/reminders/units/${item.id}/send-now`, {}),
    onSuccess: (res) => {
      if (res.status === 'terkirim') toast.success('Pengingat terkirim.');
      else toast.warning(`Pesan dicatat tapi belum terkirim: ${res.error ?? 'alasan tidak diketahui'}`);
      queryClient.invalidateQueries({ queryKey: ['reminders', 'schedule'] });
      queryClient.invalidateQueries({ queryKey: ['whatsapp-logs'] });
      onClose();
    },
    onError: (e) => toast.error(e instanceof ApiError ? e.message : 'Gagal mengirim pengingat.'),
  });

  return (
    <Dialog open onOpenChange={(o) => !o && onClose()}>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Kirim pengingat sekarang?</DialogTitle>
          <DialogDescription>
            Pengingat servis untuk {item.label}
            {item.roomLocation ? ` (${item.roomLocation})` : ''} akan dikirim ke {item.member.name} (
            {item.member.phone}) lewat WhatsApp, di luar jadwal otomatis. Pesan yang sama tidak bisa
            dikirim lagi dalam 24 jam.
          </DialogDescription>
        </DialogHeader>
        <DialogFooter>
          <Button variant="outline" onClick={onClose}>
            Batal
          </Button>
          <Button disabled={send.isPending} onClick={() => send.mutate()}>
            {send.isPending ? 'Mengirim...' : 'Kirim sekarang'}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
