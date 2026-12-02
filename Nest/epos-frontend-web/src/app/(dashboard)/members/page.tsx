'use client';

import * as React from 'react';
import { useRouter } from 'next/navigation';
import { isPageNumber, useUrlFilters, type FilterRules } from '@/lib/use-url-filters';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { useForm, useWatch } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { z } from 'zod';
import { toast } from 'sonner';
import { Plus, Search } from 'lucide-react';

import { apiClient, ApiError } from '@/lib/api-client';
import { formatDate } from '@/lib/format';
import { MAPS_INPUT_PLACEHOLDER } from '@/lib/maps-input';
import { checkAddress, fixAddress, isMapsLink } from '@/lib/address-check';
import { AddressHint } from '@/components/address-hint';
import { MultiLocationFields } from '@/components/multi-location-fields';
import { phoneError } from '@/lib/phone';
import { TIER_LABEL, TIER_OPTIONS, type PriceTier } from '@/lib/price-tier';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { PaginationFooter } from '@/components/master-data/list-controls';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import {
  Form,
  FormControl,
  FormField,
  FormItem,
  FormLabel,
  FormMessage,
} from '@/components/ui/form';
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
import { panelClass } from '@/components/ui/panel';
import { ErrorBlock, LoadingBlock } from '@/components/query-state';

// Setiap checkout POS/servis otomatis bikin (atau reuse) row Member lewat
// MembersService.findOrCreate — halaman ini nampilin daftar SEMUA member
// yang kebentuk dari situ. Detail per member (klik baris) ada di
// /members/[id], isinya riwayat pembelian (invoice) + unit AC yang dia
// punya; dari situ tiap unit AC bisa diklik lagi buat lihat riwayat
// servisnya (lihat /ac-units/[id]).
interface MemberRow {
  id: string;
  name: string;
  phone: string | null;
  address: string | null;
  mapsUrl?: string | null;
  customerType: string | null;
  priceTier: PriceTier;
  memberSince: string | null;
  active: boolean;
  _count: { acUnits: number; invoices: number };
}

// Respons GET /members (per halaman, pola sama dengan Invoices).
interface MemberPage {
  items: MemberRow[];
  total: number;
  page: number;
  pageSize: number;
  totalPages: number;
}

// Bentuk respons POST /members — HTTP 200 walaupun butuh konfirmasi (nomor
// HP udah kepake member lain), bukan error. Pola sama kayak POST /stock/in.
interface CreateMemberResult {
  status: 'ok' | 'confirm_required';
  member?: MemberRow;
  existingMember?: { id: string; name: string; phone: string | null };
}

const createMemberSchema = z.object({
  name: z.string().min(1, 'Nama wajib diisi'),
  // Batas nomor HP standar Indonesia (kosong boleh: nomor opsional).
  phone: z.string().optional().refine((v) => !phoneError(v), { message: 'Nomor HP tidak valid. Pakai nomor Indonesia (10-13 digit), mis. 0855xxxxxxxx atau 62855xxxxxxxx.' }),
  address: z.string().optional(),
  mapsUrl: z.string().optional(),
  customerType: z.enum(['rumah', 'perusahaan', 'toko', '']).optional(),
  // Tipe pembeli (2026-10-13) — menentukan harga & hak beli di POS.
  priceTier: z.enum(['retail', 'installer', 'reseller']),
  // Multi lokasi: AC di beberapa tempat dalam satu member (alamat di atas = Lokasi 1).
  multiLocation: z.boolean(),
  mainLocationName: z.string().optional(),
}).superRefine((v, ctx) => {
  // Alamat (bila diisi) wajib menyebut kabupaten/kota, kecuali Link Maps sudah diisi: lihat lib/address-check.
  const c = checkAddress(v.address, { hasMapsLink: isMapsLink(v.mapsUrl) });
  if (c.blocking) ctx.addIssue({ code: 'custom', path: ['address'], message: c.blocking });
});
type CreateMemberValues = z.infer<typeof createMemberSchema>;
const emptyCreateValues: CreateMemberValues = {
  name: '',
  phone: '',
  address: '',
  mapsUrl: '',
  customerType: '',
  priceTier: 'retail',
  multiLocation: false,
  mainLocationName: '',
};

// Kunci URL: pencarian dan halaman daftar (tombol Kembali dari detail member mengembalikannya).
const MEMBER_FILTER_DEFAULTS = { q: '', hal: '1' };
const MEMBER_FILTER_RULES: FilterRules<typeof MEMBER_FILTER_DEFAULTS> = { hal: isPageNumber };

export default function MembersPage() {
  const router = useRouter();
  const queryClient = useQueryClient();
  const [filters, setFilters] = useUrlFilters(MEMBER_FILTER_DEFAULTS, MEMBER_FILTER_RULES);
  const search = filters.q;
  const setSearch = (value: string) => setFilters({ q: value });
  const page = Number(filters.hal);
  const setPage = (value: number) => setFilters({ hal: String(value) });
  // Nilai awal dari URL supaya kueri pertama sudah memakai pencarian yang dipulihkan.
  const [debounced, setDebounced] = React.useState(filters.q.trim());
  const [createOpen, setCreateOpen] = React.useState(false);
  const [pendingDuplicate, setPendingDuplicate] = React.useState<
    CreateMemberResult['existingMember'] | null
  >(null);

  React.useEffect(() => {
    const next = search.trim();
    // Tidak berubah (mis. nilai awal dari URL): jangan reset halaman, karena halaman yang dipulihkan harus bertahan.
    if (next === debounced) return;
    const t = setTimeout(() => {
      setDebounced(next);
      setPage(1); // kata pencarian berubah -> mulai dari halaman 1
    }, 300);
    return () => clearTimeout(t);
    // eslint-disable-next-line react-hooks/exhaustive-deps -- setPage hanya membungkus setFilters yang stabil
  }, [search, debounced]);

  const { data, isLoading, isError } = useQuery({
    queryKey: ['members', debounced, page],
    queryFn: () =>
      apiClient.get<MemberPage>(
        `/members?page=${page}&pageSize=20${debounced ? `&q=${encodeURIComponent(debounced)}` : ''}`,
      ),
  });

  const createForm = useForm<CreateMemberValues>({
    resolver: zodResolver(createMemberSchema),
    defaultValues: emptyCreateValues,
  });

  // Link Maps yang sedang diketik: bila berupa link, aturan "alamat wajib memuat kabupaten/kota" tidak berlaku.
  const createMapsUrl = useWatch({ control: createForm.control, name: 'mapsUrl' });
  const createMulti = useWatch({ control: createForm.control, name: 'multiLocation' });
  const createMainName = useWatch({ control: createForm.control, name: 'mainLocationName' });

  function openCreate() {
    createForm.reset(emptyCreateValues);
    setPendingDuplicate(null);
    setCreateOpen(true);
  }

  const createMutation = useMutation({
    mutationFn: (values: CreateMemberValues & { confirmOverride?: boolean }) =>
      apiClient.post<CreateMemberResult>('/members', {
        name: values.name.trim(),
        phone: values.phone?.trim() || undefined,
        address: values.address?.trim() ? fixAddress(values.address) : undefined,
        mapsUrl: values.mapsUrl?.trim() || undefined,
        customerType: values.customerType || undefined,
        priceTier: values.priceTier,
        ...(values.multiLocation
          ? { multiLocation: true, mainLocationName: values.mainLocationName?.trim() || undefined }
          : {}),
        confirmOverride: values.confirmOverride,
      }),
    onSuccess: (result) => {
      if (result.status === 'confirm_required') {
        // Backend belum nyimpen apa-apa — nunggu kasir/admin milih "Tetap
        // Lanjut" (submit ulang dengan confirmOverride) atau "Ganti Nomor"
        // (balik ke form, nilai form tetap kepegang).
        setPendingDuplicate(result.existingMember ?? null);
        return;
      }
      toast.success('Member ditambahkan.');
      setPendingDuplicate(null);
      setCreateOpen(false);
      createForm.reset(emptyCreateValues);
      queryClient.invalidateQueries({ queryKey: ['members'] });
    },
    onError: (err) => {
      toast.error(err instanceof ApiError ? err.message : 'Gagal menambahkan member.');
    },
  });

  function confirmDuplicateAndCreate() {
    createMutation.mutate({ ...createForm.getValues(), confirmOverride: true });
  }

  return (
    <div className="grid gap-6">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h1 className="text-2xl font-semibold tracking-tight">Member</h1>
          <p className="mt-1 text-sm text-muted-foreground">
            Otomatis kebentuk dari checkout, atau daftarin manual lewat tombol di samping. Klik
            baris untuk lihat riwayat pembelian & unit AC-nya.
          </p>
        </div>
        <Button onClick={openCreate}>
          <Plus />
          Tambah Member
        </Button>
      </div>

      {/* Daftar member: satu panel (pita judul + pencarian, isi, pagination) seperti section di halaman detail. */}
      <div className={panelClass}>
        <div className="flex flex-wrap items-center justify-between gap-3 border-b bg-muted/60 px-5 py-3">
          <div className="flex items-center gap-2">
            <h2 className="text-base font-semibold tracking-tight">Daftar Member</h2>
            {data && <Badge variant="secondary">{data.total}</Badge>}
          </div>
          <div className="relative w-full sm:max-w-xs">
            <Search className="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-muted-foreground" />
            <Input
              aria-label="Cari member"
              placeholder="Cari nama atau nomor HP..."
              className="bg-background pl-9"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
        </div>

        {isLoading && <LoadingBlock label="Memuat member" className="px-5 py-6" />}
        {isError && <ErrorBlock title="Gagal memuat data member" detail="Periksa koneksi internet, lalu muat ulang halaman." className="px-5 py-6" />}
        {!isLoading && !isError && (!data || data.items.length === 0) && (
          <p className="px-5 py-6 text-sm text-muted-foreground">
            {debounced ? 'Tidak ada member yang cocok.' : 'Belum ada member.'}
          </p>
        )}
        {!isLoading && !isError && data && data.items.length > 0 && (
          <>
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>Nama</TableHead>
                <TableHead>No. HP</TableHead>
                <TableHead>Alamat</TableHead>
                <TableHead>Unit AC</TableHead>
                <TableHead>Transaksi</TableHead>
                <TableHead>Member Sejak</TableHead>
                <TableHead>Status</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {data.items.map((m) => (
                <TableRow
                  key={m.id}
                  className="cursor-pointer"
                  onClick={() => router.push(`/members/${m.id}`)}
                >
                  <TableCell className="font-medium">
                    {m.name}
                    {m.priceTier !== 'retail' && (
                      <Badge variant="secondary" className="ml-2">
                        {TIER_LABEL[m.priceTier]}
                      </Badge>
                    )}
                  </TableCell>
                  <TableCell className="text-muted-foreground">{m.phone || '-'}</TableCell>
                  <TableCell className="max-w-[240px] truncate text-muted-foreground">
                    {m.address || '-'}
                  </TableCell>
                  <TableCell>{m._count.acUnits}</TableCell>
                  <TableCell>{m._count.invoices}</TableCell>
                  <TableCell className="text-muted-foreground">
                    {m.memberSince ? formatDate(m.memberSince) : '-'}
                  </TableCell>
                  <TableCell>
                    <Badge variant={m.active ? 'success' : 'secondary'}>
                      {m.active ? 'Aktif' : 'Nonaktif'}
                    </Badge>
                  </TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
            <div className="border-t px-5 py-3">
              <PaginationFooter page={data.page} totalPages={data.totalPages} total={data.total} noun="member" onPage={setPage} />
            </div>
          </>
        )}
      </div>

      {/* Tambah Member */}
      <Dialog open={createOpen} onOpenChange={setCreateOpen}>
        <DialogContent className="sm:max-w-md">
          <DialogHeader>
            <DialogTitle>Tambah Member</DialogTitle>
            <DialogDescription>
              Daftarin pelanggan manual - gak perlu nunggu dia checkout dulu.
            </DialogDescription>
          </DialogHeader>
          <Form {...createForm}>
            <form
              className="grid gap-4"
              onSubmit={createForm.handleSubmit((values) => createMutation.mutate(values))}
            >
              <FormField
                control={createForm.control}
                name="name"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Nama</FormLabel>
                    <FormControl>
                      <Input placeholder="Nama pelanggan" {...field} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />
              <FormField
                control={createForm.control}
                name="phone"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>No. HP</FormLabel>
                    <FormControl>
                      <Input placeholder="Opsional - mis. 0855xxxxxxxx atau 62855xxxxxxxx" {...field} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />
              <FormField
                control={createForm.control}
                name="address"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Alamat</FormLabel>
                    <FormControl>
                      <Input placeholder="Opsional" {...field} />
                    </FormControl>
                    <AddressHint
                      value={field.value}
                      hasMapsLink={isMapsLink(createMapsUrl)}
                      hideBlocking={!!createForm.formState.errors.address}
                    />
                    <FormMessage />
                  </FormItem>
                )}
              />
              <FormField
                control={createForm.control}
                name="mapsUrl"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Link Lokasi (Google Maps)</FormLabel>
                    <FormControl>
                      <Input placeholder={MAPS_INPUT_PLACEHOLDER} {...field} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />
              <FormField
                control={createForm.control}
                name="customerType"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Tipe Customer</FormLabel>
                    <Select value={field.value || undefined} onValueChange={field.onChange}>
                      <FormControl>
                        <SelectTrigger className="w-full">
                          <SelectValue placeholder="Opsional" />
                        </SelectTrigger>
                      </FormControl>
                      <SelectContent>
                        <SelectItem value="rumah">Rumah</SelectItem>
                        <SelectItem value="perusahaan">Perusahaan</SelectItem>
                        <SelectItem value="toko">Toko</SelectItem>
                      </SelectContent>
                    </Select>
                    <FormMessage />
                  </FormItem>
                )}
              />
              <FormField
                control={createForm.control}
                name="priceTier"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Tipe Pembeli</FormLabel>
                    <Select value={field.value} onValueChange={field.onChange}>
                      <FormControl>
                        <SelectTrigger className="w-full">
                          <SelectValue />
                        </SelectTrigger>
                      </FormControl>
                      <SelectContent>
                        {TIER_OPTIONS.map((opt) => (
                          <SelectItem key={opt.value} value={opt.value}>
                            {opt.label} - {opt.hint}
                          </SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                    <p className="text-xs text-muted-foreground">
                      Menentukan harga di kasir. Installer dan Reseller hanya bisa membeli AC dan
                      Sparepart. Setelah disimpan, tipe hanya bisa diubah admin.
                    </p>
                    <FormMessage />
                  </FormItem>
                )}
              />
              <MultiLocationFields
                idPrefix="create-member"
                enabled={createMulti}
                onEnabledChange={(v) => createForm.setValue('multiLocation', v)}
                mainName={createMainName ?? ''}
                onMainNameChange={(v) => createForm.setValue('mainLocationName', v)}
              />
              <DialogFooter>
                <Button type="submit" disabled={createMutation.isPending}>
                  {createMutation.isPending ? 'Menyimpan...' : 'Simpan'}
                </Button>
              </DialogFooter>
            </form>
          </Form>
        </DialogContent>
      </Dialog>

      {/* Konfirmasi nomor HP dobel — backend belum nyimpen apa-apa selama
          dialog ini kebuka, form Tambah Member di belakangnya tetap ada. */}
      <Dialog
        open={!!pendingDuplicate}
        onOpenChange={(open) => !open && setPendingDuplicate(null)}
      >
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Nomor HP sudah dipakai</DialogTitle>
            <DialogDescription>
              {pendingDuplicate
                ? `Nomor ini udah kepake member "${pendingDuplicate.name}". Tetap lanjut bikin member baru dengan nomor yang sama, atau ganti nomornya dulu?`
                : ''}
            </DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <Button
              type="button"
              variant="outline"
              onClick={() => setPendingDuplicate(null)}
              disabled={createMutation.isPending}
            >
              Ganti Nomor
            </Button>
            <Button
              type="button"
              onClick={confirmDuplicateAndCreate}
              disabled={createMutation.isPending}
            >
              {createMutation.isPending ? 'Menyimpan...' : 'Tetap Lanjut'}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
}
