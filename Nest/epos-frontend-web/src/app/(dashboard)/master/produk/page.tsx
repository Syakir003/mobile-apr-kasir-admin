'use client';

import * as React from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { isPageNumber, useUrlFilters, type FilterRules } from '@/lib/use-url-filters';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { useForm } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { z } from 'zod';
import { toast } from 'sonner';
import { ClipboardCheck, Boxes, ChevronDown, ChevronRight, PackagePlus, Pencil, Plus, RotateCcw, Tags, Trash2, X } from 'lucide-react';

import { apiClient, ApiError } from '@/lib/api-client';
import { formatRupiah } from '@/lib/format';
import {
  requiredNumberField,
  optionalIntField,
  optionalNumberField,
  trimmedOrUndefined,
  numberOrUndefined,
  numberOrNull,
} from '@/lib/form-number';
import { Button } from '@/components/ui/button';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Badge } from '@/components/ui/badge';
import { StatusFilterSelect, type MasterDataStatus } from '@/components/master-data/status-filter-select';
import { PAGE_SIZE, PaginationFooter, SearchBox } from '@/components/master-data/list-controls';
import { DeactivateDialog } from '@/components/master-data/deactivate-dialog';
import { Input } from '@/components/ui/input';
import { FixPendingDialog } from '@/components/fix-pending-dialog';
import { Label } from '@/components/ui/label';
import { CurrencyInput } from '@/components/ui/currency-input';
import { Textarea } from '@/components/ui/textarea';
import { Checkbox } from '@/components/ui/checkbox';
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
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import { PanelTitle, panelClass } from '@/components/ui/panel';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { ErrorBlock, LoadingBlock } from '@/components/query-state';
import { confirmPk, dotDecimal, PK_HINT } from '@/lib/pk';
import { useRole } from '@/lib/use-is-admin';
import { isPendingPrice, listWithPending } from '@/lib/pending-price';

// Padanan model Product Prisma (products.controller.ts / schema.prisma).
// `pk`/`sellPrice` DECIMAL -> Prisma Decimal -> string lewat JSON. `stock`
// BUKAN kolom asli (agregat dari batch item_costs via
// ProductsService.stockFor, dikirim backend sebagai field tambahan di
// respons GET). `sellPrice` KEBALIKAN — kolom ASLI lagi (Siklus
// harga-seragam 2026-09-22), satu harga jual seragam per produk.
interface Product {
  id: string;
  sku: string | null;
  name: string;
  brand: string | null;
  model: string | null;
  type: string | null;
  pk: string | null;
  inverter: boolean;
  btu: number | null;
  watt: number | null;
  warranty: string | null;
  stock: number;
  sellPrice: string;
  // Harga per tipe pembeli (2026-10-13) — sellPrice = Ritel. null = belum
  // diisi (tipe itu tidak bisa membeli produk ini tanpa ganti harga manual).
  priceInstaller: number | null;
  priceReseller: number | null;
  // Harga Ritel saat dijual SATUAN dari paket AC (Indoor saja / Outdoor saja).
  // Opsional; null/0 = belum diisi (kasir wajib mengetik harga di POS).
  priceSingle: string | null;
  description: string | null;
  category: string | null;
  active: boolean;
  // BARU (Point 2, 2026-09-23) — AC Indoor/Outdoor Berpasangan. Diisi HANYA
  // di sisi Indoor. `pairedProduct` (nama pasangan, buat tampilan) datang
  // dari `include` di ProductsService.findAll/findOne — gak perlu fetch
  // terpisah.
  pairedProductId: string | null;
  pairedProduct: { id: string; name: string } | null;
  // BARU (Paket AC Split, 2026-09-30) — peran unit AC. Produk berpasangan
  // otomatis 'indoor'/'outdoor' (dijaga server); produk "Indoor saja"/
  // "Outdoor saja" diisi dari Jenis Input; produk lama bisa null.
  acRole: 'indoor' | 'outdoor' | null;
}

// BARU (Paket AC Split, 2026-09-30) — stok awal opsional pas Tambah Produk
// (dikelola di luar RHF, sama pola kayak OutdoorDraft). Kalau ada qty > 0,
// abis produk kebuat langsung dicatat barang masuk pertamanya (POST
// /stock/in, mode paket buat Split) biar QR tiap unit langsung kebentuk.
// Supplier SENGAJA gak ada di sini (cuma di form Barang Masuk halaman
// detail produk).
interface InitialStockDraft {
  indoorQty: string; // Split: jumlah Indoor. Indoor/Outdoor saja: jumlah unit.
  outdoorQty: string; // Split doang.
  buyPrice: string; // Split: modal PAKET. Indoor/Outdoor saja: modal unit.
}
const emptyInitialStock: InitialStockDraft = { indoorQty: '', outdoorQty: '', buyPrice: '' };

function parseQty(v: string): number {
  return v.trim() === '' ? 0 : Number(v);
}

const productSchema = z.object({
  name: z.string().min(1, 'Wajib diisi'),
  brand: z.string().optional(),
  model: z.string().optional(),
  type: z.string().optional(),
  category: z.string().optional(),
  // FIX (2026-09-29, respons feedback user) — PK sebelumnya wajib diisi,
  // padahal yang wajib cuma Nama & Harga Jual. Field lain (Merek, Tipe,
  // Kategori, BTU, Watt, Garansi, Deskripsi) udah opsional dari awal — PK
  // ikutan dibikin opsional biar konsisten, bisa dilengkapi belakangan
  // lewat Edit.
  pk: optionalNumberField,
  inverter: z.boolean(),
  btu: optionalIntField,
  watt: optionalIntField,
  warranty: z.string().optional(),
  description: z.string().optional(),
  sellPrice: requiredNumberField('Harga jual wajib diisi'),
  priceInstaller: optionalNumberField,
  priceSingle: optionalNumberField,
  priceReseller: optionalNumberField,
  active: z.boolean(),
});
type ProductFormValues = z.infer<typeof productSchema>;

const emptyValues: ProductFormValues = {
  name: '',
  brand: '',
  model: '',
  type: '',
  category: '',
  pk: '',
  inverter: false,
  btu: '',
  watt: '',
  warranty: '',
  description: '',
  sellPrice: '',
  priceInstaller: '',
  priceSingle: '',
  priceReseller: '',
  active: true,
};

// Nama otomatis = Merek + Model + "<PK> PK", selama belum diketik manual.
function composeName(v: { brand?: string; model?: string; pk?: string | number }): string {
  const pk = String(v.pk ?? '').trim();
  return [v.brand?.trim(), v.model?.trim(), pk && `${pk} PK`].filter(Boolean).join(' ');
}

function toFormValues(p: Product): ProductFormValues {
  return {
    name: p.name,
    brand: p.brand ?? '',
    model: p.model ?? '',
    type: p.type ?? '',
    category: p.category ?? '',
    pk: p.pk ?? '',
    inverter: p.inverter,
    btu: p.btu?.toString() ?? '',
    watt: p.watt?.toString() ?? '',
    warranty: p.warranty ?? '',
    description: p.description ?? '',
    sellPrice: p.sellPrice,
    priceInstaller: p.priceInstaller?.toString() ?? '',
    priceSingle: Number(p.priceSingle) > 0 ? String(Number(p.priceSingle)) : '',
    priceReseller: p.priceReseller?.toString() ?? '',
    // Menunggu harga: admin mengisi harga lalu simpan -> langsung aktif.
    active: p.active || !(Number(p.sellPrice) > 0),
  };
}

// BARU (2026-09-25) — form gabungan Indoor+Outdoor. Field Outdoor ringkas
// (cuma Nama, sisanya dilengkapi belakangan lewat Edit) gak dikelola
// react-hook-form kayak field Indoor — disimpan terpisah di sini biar
// gampang di-skip/reset independen dari validasi form Indoor utama.
//
// SIMPLIFIKASI (audit 2026-09-29, respons ke pertanyaan user "kok harga
// jualnya input 2x?") — sebelumnya section ini juga punya field "Harga
// Jual Outdoor" sendiri, yang bikin bingung karena keliatan kayak 2 harga
// per 1 unit AC padahal harga jual "Unit Lengkap" di POS 100% nempel di
// Harga Jual Indoor (baris Outdoor SELALU ditimpa jadi 0 pas dijual
// sepasang — lihat PosService). Field harga di sini DIHAPUS — Outdoor
// baru SELALU dibuat dengan sellPrice=0 otomatis (gak perlu diisi/dilihat
// admin sama sekali di form ini). Kalau memang ada kasus Outdoor-nya perlu
// dijual TERPISAH dengan harga sendiri (mis. ganti unit outdoor doang),
// admin atur harga itu belakangan lewat "Edit" di row Outdoor nested
// (tabel Master Data Produk) — itu form Edit produk biasa yang tetap
// punya field Harga Jual penuh.
interface OutdoorDraft {
  /** Id produk Outdoor kalau lagi edit produk yang UDAH punya pasangan (buat PATCH). undefined = pasangan baru/belum ada (buat POST). */
  id?: string;
  name: string;
  /** Harga Ritel Outdoor saat dijual satuan (opsional, string kosong = belum diisi). */
  priceSingle: string;
}
const emptyOutdoorDraft: OutdoorDraft = { id: undefined, name: '', priceSingle: '' };

// FIX (audit 2026-09-29) — best-effort compensasi kalau Outdoor udah
// kebuat (POST sukses) tapi langkah berikutnya (PATCH/POST Indoor) gagal.
// Gak ada hard-delete produk di sistem ini (cuma soft-delete/nonaktifkan),
// jadi compensasi-nya nonaktifin Outdoor yang nyangkut itu biar gak
// nongol sebagai produk standalone aktif tanpa pasangan. Pesan error yang
// dibalikin jujur soal berhasil/gagalnya compensasi ini sendiri.
async function withOrphanCleanup(orphanId: string, originalErr: unknown): Promise<Error> {
  const originalMessage =
    originalErr instanceof ApiError
      ? originalErr.message
      : originalErr instanceof Error
        ? originalErr.message
        : 'Gagal menyimpan produk';
  const cleaned = await apiClient
    .patch(`/products/${orphanId}`, { active: false })
    .then(() => true)
    .catch(() => false);
  return new Error(
    cleaned
      ? `${originalMessage} - Outdoor yang sempat kebuat udah otomatis dinonaktifkan (cek filter status "Nonaktif"), coba simpan ulang.`
      : `${originalMessage} - DAN Outdoor yang sempat kebuat GAGAL dinonaktifkan otomatis. Cek & nonaktifkan manual lewat tabel Master Data Produk.`,
  );
}

// FIX (audit 2026-09-29) — sebelumnya dialog nonaktifkan cuma warning soal
// stok, gak ada info sama sekali kalau produk yang mau dinonaktifkan lagi
// berpasangan (Indoor/Outdoor). Nonaktifin salah satu gak otomatis
// nonaktifin pasangannya (sengaja gitu — beda status Aktif/Nonaktif per
// produk itu valid, mis. Outdoor rusak diganti tapi Indoor lama masih
// dipakai), tapi admin perlu TAU biar gak nonaktifin kepencet tanpa sadar
// dampaknya ke pasangannya. `allProducts` yang dilempar di sini adalah list
// hasil fetch dengan filter status YANG LAGI AKTIF di halaman — kalau
// pasangannya kebetulan udah nonaktif duluan (jadi gak lolos filter
// 'active'), pengecekan sisi "aku Outdoor-nya siapa" di bawah bisa gak
// ketemu; itu batasan yang bisa diterima buat warning tambahan begini
// (bukan validasi keras).
function buildDeactivateWarning(product: Product, allProducts: Product[] | undefined): string | undefined {
  const parts: string[] = [];
  if (product.stock > 0) {
    parts.push(`Produk ini masih punya stok ${product.stock} unit.`);
  }
  if (product.pairedProduct) {
    parts.push(
      `Produk ini berpasangan sama Outdoor "${product.pairedProduct.name}" - pasangannya TETAP aktif, gak ikut kenonaktifin.`,
    );
  } else {
    const claimedBy = (allProducts ?? []).find((p) => p.pairedProductId === product.id);
    if (claimedBy) {
      parts.push(
        `Produk ini adalah Outdoor pasangan "${claimedBy.name}" - Indoor-nya TETAP aktif, gak ikut kenonaktifin.`,
      );
    }
  }
  return parts.length > 0 ? parts.join(' ') : undefined;
}

function Step({ icon, title, children }: { icon: React.ReactNode; title: string; children: React.ReactNode }) {
  return (
    <div className="flex gap-3">
      <div className="mt-0.5 text-muted-foreground">{icon}</div>
      <div>
        <p className="text-sm font-medium">{title}</p>
        <p className="mt-0.5 text-sm text-muted-foreground">{children}</p>
      </div>
    </div>
  );
}

/** Pilih produk yang SUDAH ADA buat dipasangkan (Indoor <-> Outdoor): kolom cari
 * + daftar saran. Dipakai di Edit Produk — produk yang diinput terpisah (atau
 * lewat SQL) bisa dipasangkan tanpa harus mengetik/membuat ulang. */
function PairPicker({
  candidates,
  value,
  onChange,
  placeholder,
}: {
  candidates: Product[];
  value: Product | null;
  onChange: (p: Product | null) => void;
  placeholder: string;
}) {
  const [q, setQ] = React.useState('');
  const [open, setOpen] = React.useState(false);
  const needle = q.trim().toLowerCase();
  const shown = candidates.filter((p) => p.name.toLowerCase().includes(needle)).slice(0, 30);

  if (value) {
    return (
      <div className="flex items-center justify-between gap-2 rounded-md border bg-accent px-3 py-2 text-sm">
        <span className="min-w-0 truncate font-medium">{value.name}</span>
        <button
          type="button"
          aria-label="Batal pilih"
          onClick={() => onChange(null)}
          className="flex size-6 shrink-0 items-center justify-center rounded text-muted-foreground hover:bg-background hover:text-foreground"
        >
          <X className="size-4" />
        </button>
      </div>
    );
  }
  return (
    <div className="relative">
      <Input aria-label={placeholder}
        placeholder={placeholder}
        value={q}
        onChange={(e) => setQ(e.target.value)}
        onFocus={() => setOpen(true)}
        onBlur={() => setOpen(false)}
      />
      {open && (
        <div className="absolute z-10 mt-1 max-h-56 w-full overflow-y-auto rounded-md border bg-popover shadow-md">
          {shown.length === 0 && (
            <p className="p-2 text-sm text-muted-foreground">
              Tidak ada produk yang cocok / belum berpasangan.
            </p>
          )}
          {shown.map((p) => (
            <button
              type="button"
              key={p.id}
              onMouseDown={(e) => e.preventDefault()}
              onClick={() => {
                onChange(p);
                setQ('');
                setOpen(false);
              }}
              className="block w-full px-3 py-2 text-left text-sm hover:bg-accent"
            >
              <p>{p.name}</p>
              <p className="text-xs text-muted-foreground">
                Stok {p.stock}
                {p.acRole === null ? ' • peran belum ditandai' : ''}
              </p>
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

// Kunci URL: status, pencarian, merek, dan halaman (tombol Kembali dari detail produk mengembalikannya).
const PRODUK_FILTER_DEFAULTS = { status: 'active', q: '', merek: 'all', hal: '1' };
const PRODUK_FILTER_RULES: FilterRules<typeof PRODUK_FILTER_DEFAULTS> = {
  status: ['active', 'inactive', 'all'],
  hal: isPageNumber,
};

export default function ProdukPage() {
  // Gudang boleh menambah (harga Ritel saja); ubah & hapus admin saja.
  const role = useRole();
  const isAdmin = role === 'admin';
  const isGudang = role === 'gudang';
  const router = useRouter();
  const queryClient = useQueryClient();
  const [dialogOpen, setDialogOpen] = React.useState(false);
  const [editing, setEditing] = React.useState<Product | null>(null);
  // Status, pencarian, merek, dan halaman hidup di URL. Halaman direset di setter (bukan saat render) supaya halaman
  // yang dipulihkan dari URL tidak tertimpa; halaman yang melewati batas dijaga clamp di ProductTable.
  const [filters, setFilters] = useUrlFilters(PRODUK_FILTER_DEFAULTS, PRODUK_FILTER_RULES);
  const status = filters.status as MasterDataStatus;
  const setStatus = (value: MasterDataStatus) => setFilters({ status: value, hal: '1' });
  const search = filters.q;
  const setSearch = (value: string) => setFilters({ q: value, hal: '1' });
  const brand = filters.merek;
  const setBrand = (value: string) => setFilters({ merek: value, hal: '1' });
  const page = Number(filters.hal);
  const setPage = (value: number) => setFilters({ hal: String(value) });
  const [deactivating, setDeactivating] = React.useState<Product | null>(null);
  const [fixing, setFixing] = React.useState<Product | null>(null);
  // BARU (2026-09-25) — pilihan jenis input pas Tambah Produk: unit tunggal
  // (Indoor/Outdoor) atau Split (dua-duanya sekaligus, langsung kepasangkan).
  const [mode, setMode] = React.useState<'indoor' | 'outdoor' | 'split'>('indoor');
  const [outdoorDraft, setOutdoorDraft] = React.useState<OutdoorDraft>(emptyOutdoorDraft);
  const [outdoorLoading, setOutdoorLoading] = React.useState(false);
  const [initialStock, setInitialStock] = React.useState<InitialStockDraft>(emptyInitialStock);
  // Peran unit pas Edit — cuma bisa diubah buat produk yang GAK berpasangan.
  const [roleDraft, setRoleDraft] = React.useState<'indoor' | 'outdoor' | 'none'>('none');
  // Produk yang SUDAH ADA yang dipilih buat dipasangkan (Edit Produk). Untuk
  // sisi Indoor = Outdoor-nya; untuk sisi Outdoor = Indoor-nya.
  const [pairPick, setPairPick] = React.useState<Product | null>(null);
  // Panduan singkat di atas tabel (bisa disembunyikan selama halaman terbuka).
  const [showGuide, setShowGuide] = React.useState(true);
  // Harga jual lama Indoor sebelum dipasangkan (buat dikembalikan kalau batal pilih).
  const prePairPrice = React.useRef<{ sell: string; movedToSingle: boolean }>({ sell: '', movedToSingle: false });

  const { data, isLoading, isError } = useQuery({
    queryKey: ['products', status],
    queryFn: () => listWithPending(status, (s) => apiClient.get<Product[]>(`/products?status=${s}`)),
  });

  const brands = React.useMemo(
    () =>
      [...new Set((data ?? []).map((p) => p.brand?.trim()).filter((b): b is string => !!b))].sort((a, b) =>
        a.localeCompare(b),
      ),
    [data],
  );

  // Indoor yang SUDAH punya harga sendiri lalu dipasangkan: harga lama itu BUKAN
  // harga paket. Dipindah ke Harga Indoor Satuan, dan Harga Jual Paket
  // dikosongkan supaya admin sengaja mengisinya (wajib).
  function choosePair(p: Product | null) {
    if (roleDraft !== 'outdoor') {
      if (p && !pairPick) {
        const oldSell = form.getValues('sellPrice');
        const hadSingle = !!form.getValues('priceSingle');
        prePairPrice.current = { sell: oldSell, movedToSingle: !hadSingle && !!oldSell };
        if (!hadSingle && oldSell) form.setValue('priceSingle', oldSell);
        form.setValue('sellPrice', '');
        toast.info('Isi Harga Jual Paket (1 unit lengkap). Harga lama Indoor dipindah ke Harga Indoor Satuan.');
      } else if (!p && pairPick) {
        form.setValue('sellPrice', prePairPrice.current.sell);
        if (prePairPrice.current.movedToSingle) form.setValue('priceSingle', '');
      }
    }
    setPairPick(p);
  }

  // Daftar produk AKTIF (lepas dari filter status tabel) buat kandidat pasangan.
  const [pickerEnabled, setPickerEnabled] = React.useState(false);
  const activeProductsQuery = useQuery({
    queryKey: ['products', 'active'],
    queryFn: () => apiClient.get<Product[]>('/products?status=active'),
    enabled: pickerEnabled,
  });

  const form = useForm<ProductFormValues>({
    // Gudang boleh mengosongkan harga jual (disimpan "menunggu harga").
    resolver: zodResolver(
      isGudang
        ? productSchema.extend({
            sellPrice: z.string().refine((v) => v.trim() === '' || !Number.isNaN(Number(v)), 'Harus berupa angka'),
          })
        : productSchema,
    ),
    defaultValues: emptyValues,
  });

  // true = Nama sudah diketik/berbeda dari rakitan -> jangan ditimpa otomatis.
  const nameTouched = React.useRef(false);
  React.useEffect(() => {
    const sub = form.watch((v, info) => {
      if (info.name === 'name') {
        if (info.type === 'change') nameTouched.current = true;
        return;
      }
      if (nameTouched.current || !['brand', 'model', 'pk'].includes(info.name ?? '')) return;
      form.setValue('name', composeName(v as ProductFormValues));
    });
    return () => sub.unsubscribe();
  }, [form]);

  // Paket AC Split (2026-09-30) — peran unit produk yang lagi diedit cuma
  // bisa diubah kalau produk itu GAK berpasangan (bukan Indoor sebuah
  // paket, bukan juga Outdoor-nya).
  const editingIsPairTarget = !!editing && (data ?? []).some((p) => p.pairedProductId === editing.id);
  const editingRoleEditable = !!editing && !editing.pairedProductId && !editingIsPairTarget;

  // Kandidat pasangan: belum berpasangan (bukan Indoor sebuah paket, bukan
  // Outdoor milik paket lain), bukan produk ini sendiri, dan berjenis LAWAN
  // dari produk yang diedit. Produk tanpa peran (mis. dari SQL) ikut, dilabeli.
  const editingIsOutdoorSide = roleDraft === 'outdoor';
  const pairCandidates = React.useMemo(() => {
    const all = activeProductsQuery.data ?? [];
    const claimed = new Set(all.map((p) => p.pairedProductId).filter((x): x is string => !!x));
    return all.filter(
      (p) =>
        p.id !== editing?.id &&
        !p.pairedProductId &&
        !claimed.has(p.id) &&
        (editingIsOutdoorSide ? p.acRole !== 'outdoor' : p.acRole !== 'indoor'),
    );
  }, [activeProductsQuery.data, editing?.id, editingIsOutdoorSide]);

  function openCreate() {
    setEditing(null);
    form.reset(emptyValues);
    nameTouched.current = false;
    setMode('indoor');
    setOutdoorDraft(emptyOutdoorDraft);
    setPairPick(null);
    setPickerEnabled(false);
    setInitialStock(emptyInitialStock);
    setDialogOpen(true);
  }

  // BARU (2026-09-25) — form gabungan: kalau produk yang diedit udah punya
  // pasangan Outdoor, fetch data Outdoor-nya buat ngisi section ringkas di
  // bawah form (bukan dropdown lagi). Async karena butuh 1x GET tambahan.
  async function openEdit(p: Product) {
    setEditing(p);
    form.reset(toFormValues(p));
    nameTouched.current = p.name !== composeName(toFormValues(p));
    setRoleDraft(p.acRole ?? 'none');
    setPairPick(null);
    setPickerEnabled(!p.pairedProductId);
    setDialogOpen(true);
    if (p.pairedProductId) {
      setOutdoorLoading(true);
      setOutdoorDraft({ id: p.pairedProductId, name: '', priceSingle: '' });
      try {
        const outdoor = await apiClient.get<Product>(`/products/${p.pairedProductId}`);
        setOutdoorDraft({
          id: outdoor.id,
          name: outdoor.name,
          priceSingle: Number(outdoor.priceSingle) > 0 ? String(Number(outdoor.priceSingle)) : '',
        });
      } catch {
        toast.error('Gagal memuat data Outdoor pasangan.');
      } finally {
        setOutdoorLoading(false);
      }
    } else {
      setOutdoorDraft(emptyOutdoorDraft);
    }
  }

  const saveMutation = useMutation({
    mutationFn: async (values: ProductFormValues) => {
      const base = {
        name: values.name.trim(),
        brand: trimmedOrUndefined(values.brand),
        model: trimmedOrUndefined(values.model),
        type: trimmedOrUndefined(values.type),
        category: trimmedOrUndefined(values.category),
        // FIX (2026-09-29) — PK sekarang opsional (lihat productSchema),
        // jadi gak boleh lagi `Number(values.pk)` polos (kosong -> NaN
        // dikirim, atau ngaco jadi 0). Pola sama kayak btu/watt: kosong ->
        // field-nya di-drop total dari payload.
        pk: numberOrUndefined(values.pk),
        inverter: values.inverter,
        btu: numberOrUndefined(values.btu),
        watt: numberOrUndefined(values.watt),
        warranty: trimmedOrUndefined(values.warranty),
        description: trimmedOrUndefined(values.description),
        // Siklus harga-seragam (2026-09-22) — sellPrice SEKARANG dikirim di
        // create MAUPUN update (dulu sengaja di-skip di update karena
        // harga diatur lewat stock-in per-batch; sekarang Master Data ini
        // satu-satunya tempat atur harga jual produk).
        sellPrice: Number(values.sellPrice),
        // Kosong = null = hapus harga tipe itu (bukan "biarkan apa adanya").
        priceInstaller: numberOrNull(values.priceInstaller),
        priceSingle: numberOrNull(values.priceSingle),
        priceReseller: numberOrNull(values.priceReseller),
      };

      if (editing) {
        // Form gabungan (2026-09-25) — section Outdoor ringkas diproses
        // bareng PATCH Indoor-nya, gantiin dropdown "Pasangan Outdoor" lama.
        // Nama Outdoor kosong = gak nyentuh pairing sama sekali (biarin
        // seperti sebelumnya). Nama keisi + udah ada id = update Outdoor
        // yang ada. Nama keisi + belum ada id = bikin Outdoor baru & baru
        // pasangkan (pairedProductId baru dikirim di kasus ini).
        let pairedProductId: string | undefined;
        // FIX (audit 2026-09-29) — ini 2 HTTP call terpisah, BUKAN 1
        // transaksi. Kalau Outdoor-nya baru kebuat (POST, bukan PATCH ke
        // yang udah ada) terus PATCH Indoor di bawah gagal, Outdoor itu
        // nyangkut sendirian tanpa pasangan. `orphanCandidateId` nandain
        // kasus itu doang (PATCH ke Outdoor yang UDAH ada gak dianggap
        // "baru dibuat" — itu emang edit yang valid berdiri sendiri).
        let orphanCandidateId: string | undefined;
        if (pairPick && !outdoorDraft.id && roleDraft !== 'outdoor') {
          // Outdoor yang SUDAH ADA dipilih dari daftar — tidak bikin produk baru.
          pairedProductId = pairPick.id;
        } else if (outdoorDraft.name.trim()) {
          if (outdoorDraft.id) {
            // Outdoor UDAH ada — cuma update nama-nya, sellPrice existing
            // gak disentuh (form ini emang gak punya kolom harga lagi).
            await apiClient.patch<Product>(`/products/${outdoorDraft.id}`, {
              name: outdoorDraft.name.trim(),
              priceSingle: numberOrNull(outdoorDraft.priceSingle),
            });
          } else {
            // Outdoor baru — sellPrice WAJIB dikirim (required di
            // CreateProductDto), selalu 0 (lihat komentar di atas
            // `interface OutdoorDraft`).
            const createdOutdoor = await apiClient.post<Product>('/products', {
              name: outdoorDraft.name.trim(),
              sellPrice: 0,
              priceSingle: numberOrNull(outdoorDraft.priceSingle),
            });
            pairedProductId = createdOutdoor.id;
            orphanCandidateId = createdOutdoor.id;
          }
        }
        try {
          // Stok TETAP gak dikirim di update — satu-satunya jalur ubah itu
          // StockService.stockIn() (halaman detail produk, klik baris tabel).
          const saved = await apiClient.patch<Product>(`/products/${editing.id}`, {
            ...base,
            active: values.active,
            ...(pairedProductId ? { pairedProductId } : {}),
            // Paket AC Split (2026-09-30) — peran cuma dikirim buat produk
            // yang gak berpasangan (yang berpasangan dikunci server).
            ...(editingRoleEditable && !pairedProductId
              ? { acRole: roleDraft === 'none' ? null : roleDraft }
              : {}),
          });
          // Sisi Outdoor: pairing dicatat di sisi Indoor (relasi searah), jadi
          // Indoor yang dipilih yang di-PATCH nunjuk ke produk ini.
          if (pairPick && roleDraft === 'outdoor' && editingRoleEditable) {
            try {
              await apiClient.patch<Product>(`/products/${pairPick.id}`, {
                pairedProductId: editing.id,
              });
            } catch (err) {
              throw new Error(
                `Perubahan produk tersimpan, tapi pairing gagal: ${err instanceof ApiError ? err.message : 'coba lagi'}`,
              );
            }
          }
          return saved;
        } catch (err) {
          if (orphanCandidateId) throw await withOrphanCleanup(orphanCandidateId, err);
          throw err;
        }
      }

      // BARU (2026-09-25) — mode Split: bikin Outdoor ringkas DULU (biar
      // dapet id-nya), baru Indoor-nya nunjuk pairedProductId ke situ dalam
      // satu submit. Mode Indoor/Outdoor tunggal tetap POST satu produk aja.
      if (mode === 'split') {
        const outdoor = await apiClient.post<Product>('/products', {
          name: outdoorDraft.name.trim(),
          sellPrice: 0,
          priceSingle: numberOrNull(outdoorDraft.priceSingle),
          acRole: 'outdoor',
        });
        let indoor: Product;
        try {
          indoor = await apiClient.post<Product>('/products', { ...base, pairedProductId: outdoor.id });
        } catch (err) {
          throw await withOrphanCleanup(outdoor.id, err);
        }
        await recordInitialStock(indoor.id, outdoor.id);
        return indoor;
      }
      // Indoor saja / Outdoor saja — peran ikut Jenis Input.
      const created = await apiClient.post<Product>('/products', { ...base, acRole: mode });
      await recordInitialStock(created.id, null);
      return created;
    },
    onSuccess: (product, values) => {
      if (!editing && !product.active) {
        toast.success('Tersimpan, menunggu harga dari admin.');
        setStatus('all');
      } else {
        toast.success(editing ? 'Produk diperbarui.' : 'Produk ditambahkan.');
      }
      queryClient.invalidateQueries({ queryKey: ['products'] });
      setDialogOpen(false);
      if (!editing && initialTotalQty === 0) {
        toast.info(`Klik baris "${values.name}" di tabel buat isi stok pertamanya.`);
      }
    },
    onError: (err) => {
      // `instanceof Error` (bukan cuma `instanceof ApiError`) — withOrphanCleanup()
      // di atas ngelempar `Error` biasa yang isinya pesan compensasi orphan,
      // bukan ApiError dari backend. ApiError sendiri extends Error, jadi
      // cek ini tetap nyakup pesan error backend yang biasa juga.
      toast.error(err instanceof Error ? err.message : 'Gagal menyimpan produk.');
    },
  });

  // Paket AC Split (2026-09-30) — stok awal (opsional) dicatat sebagai
  // barang masuk pertama abis produk kebuat. Ini HTTP call terpisah (bukan
  // 1 transaksi sama pembuatan produk) — kalau gagal, produknya TETAP
  // kebuat (gak di-rollback), admin dikasih tau buat isi stok lewat halaman
  // detail. `confirmOverride: true` karena peringatan modal >= harga jual
  // udah ditampilin langsung di form (lihat initialBelowCost) sebelum
  // admin klik Simpan.
  const initialIndoorQty = parseQty(initialStock.indoorQty);
  const initialOutdoorQty = mode === 'split' ? parseQty(initialStock.outdoorQty) : 0;
  const initialTotalQty = (initialIndoorQty || 0) + (initialOutdoorQty || 0);
  const watchedSellPrice = form.watch('sellPrice');
  const initialBelowCost =
    initialTotalQty > 0 &&
    initialStock.buyPrice.trim() !== '' &&
    Number(initialStock.buyPrice) >= Number(watchedSellPrice || 0);

  async function recordInitialStock(productId: string, outdoorId: string | null) {
    if (initialTotalQty === 0) return;
    try {
      if (outdoorId) {
        await apiClient.post('/stock/in', {
          kind: 'product',
          refId: productId,
          qty: initialIndoorQty,
          outdoorQty: initialOutdoorQty,
          pairMode: 'lengkap',
          outdoorRefId: outdoorId,
          ...(isGudang ? {} : { buyPrice: Number(initialStock.buyPrice) }),
          note: 'Stok awal',
          confirmOverride: true,
        });
      } else {
        await apiClient.post('/stock/in', {
          kind: 'product',
          refId: productId,
          qty: initialIndoorQty,
          ...(isGudang ? {} : { buyPrice: Number(initialStock.buyPrice) }),
          note: 'Stok awal',
          confirmOverride: true,
        });
      }
      toast.success('Stok awal tersimpan - QR tiap unit bisa dicetak dari halaman detail produk.');
    } catch (err) {
      toast.error(
        `Produk kebuat, tapi stok awal gagal disimpan (${err instanceof Error ? err.message : 'error'}). Isi lewat halaman detail produk.`,
      );
    }
  }

  // Validasi stok awal: qty bilangan bulat >= 0; Split: Indoor minimal 1
  // kalau ada stok awal (modal paket nempel di batch Indoor); modal wajib
  // kalau ada qty > 0.
  function validateInitialStock(): boolean {
    if (editing) return true;
    const qtys = [initialIndoorQty, initialOutdoorQty];
    if (qtys.some((q) => !Number.isInteger(q) || q < 0)) {
      toast.error('Stok awal harus bilangan bulat (boleh kosong/0).');
      return false;
    }
    if (mode === 'split' && initialOutdoorQty > 0 && initialIndoorQty === 0) {
      toast.error('Stok awal Indoor minimal 1 kalau ada stok awal Outdoor (modal paket nempel di Indoor).');
      return false;
    }
    if (!isGudang && initialTotalQty > 0 && !(Number(initialStock.buyPrice) > 0)) {
      toast.error(mode === 'split' ? 'Modal paket wajib diisi kalau ada stok awal.' : 'Modal wajib diisi kalau ada stok awal.');
      return false;
    }
    return true;
  }

  // BARU (2026-09-25) — validasi manual section Outdoor ringkas (di luar
  // zod schema react-hook-form karena fieldnya emang gak dikelola RHF).
  // Mode Split -> Nama Outdoor wajib diisi dari awal. Validasi harga UDAH
  // GAK ADA LAGI (audit 2026-09-29) — form ini gak punya field harga buat
  // Outdoor sama sekali sekarang, sellPrice-nya selalu 0 otomatis.
  function validateOutdoorDraft(): boolean {
    if (!editing && mode === 'split' && !outdoorDraft.name.trim()) {
      toast.error('Nama unit Outdoor wajib diisi buat mode Split.');
      return false;
    }
    return true;
  }

  function onSubmit(values: ProductFormValues) {
    if (!validateOutdoorDraft()) return;
    if (!validateInitialStock()) return;
    if (!confirmPk([values.pk])) return;
    saveMutation.mutate(values);
  }

  const toggleActiveMutation = useMutation({
    mutationFn: (p: Product) =>
      apiClient.patch<Product>(`/products/${p.id}`, { active: !p.active }),
    onSuccess: (_data, p) => {
      toast.success(p.active ? 'Produk dinonaktifkan.' : 'Produk diaktifkan kembali.');
      queryClient.invalidateQueries({ queryKey: ['products'] });
      setDeactivating(null);
    },
    onError: (err) => {
      toast.error(err instanceof ApiError ? err.message : 'Gagal mengubah status produk.');
    },
  });

  return (
    <div className="grid gap-6">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h1 className="text-2xl font-semibold tracking-tight">Produk AC</h1>
          <p className="mt-1 text-sm text-muted-foreground">
            Katalog unit AC yang dijual di POS. Klik baris buat lihat batch & tambah stok.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <StatusFilterSelect value={status} onChange={setStatus} />
          {(isAdmin || isGudang) && (
            <Button onClick={openCreate}>
              <Plus />
              Tambah Produk
            </Button>
          )}
        </div>
      </div>

      {showGuide ? (
        <Card panel>
          <CardHeader>
            <CardTitle className="flex items-center justify-between gap-2 text-base">
              Cara kerjanya
              <Button type="button" variant="ghost" size="sm" onClick={() => setShowGuide(false)}>
                Sembunyikan
              </Button>
            </CardTitle>
            <CardDescription>
              Satu produk AC bisa dijual sebagai paket Split (Indoor + Outdoor) atau sebagai unit tunggal.
            </CardDescription>
          </CardHeader>
          <CardContent className="grid gap-4">
            <div className="grid gap-4 sm:grid-cols-3">
              <Step icon={<PackagePlus className="size-5" />} title="1. Tambah produk">
                Klik Tambah Produk, lalu pilih jenisnya: Indoor, Outdoor, atau Split (Indoor + Outdoor
                sekaligus, otomatis berpasangan).
              </Step>
              <Step icon={<Tags className="size-5" />} title="2. Isi harga">
                Harga Jual = harga satu unit lengkap (paket). Harga Indoor/Outdoor satuan, Installer, dan
                Reseller boleh dikosongkan.
              </Step>
              <Step icon={<Boxes className="size-5" />} title="3. Isi stok">
                Klik barisnya di tabel, lalu tambah stok (barang masuk). Stok paket mengikuti sisi yang paling
                sedikit.
              </Step>
            </div>
            <p className="rounded-md bg-muted px-3 py-2 text-xs text-muted-foreground">
              Cara membaca tabel: tulisan hijau &ldquo;Outdoor: ...&rdquo; di bawah nama adalah pasangan
              Outdoor produk itu. Harga Jual Rp 0 berarti harga paket belum diisi - klik ikon pensil untuk
              mengisinya. Kalau Indoor dan Outdoor sudah ada sebagai produk terpisah, pasangkan lewat ikon
              pensil di Indoor-nya.
            </p>
          </CardContent>
        </Card>
      ) : (
        <div>
          <Button type="button" variant="ghost" size="sm" onClick={() => setShowGuide(true)}>
            Tampilkan panduan
          </Button>
        </div>
      )}

      <div className="flex flex-wrap items-center gap-2">
        <SearchBox value={search} onChange={setSearch} placeholder="Cari nama, SKU, merek, atau model..." />
        <Select value={brand} onValueChange={setBrand}>
          <SelectTrigger className="w-48" aria-label="Filter merek">
            <SelectValue />
          </SelectTrigger>
          <SelectContent>
            <SelectItem value="all">Semua merek</SelectItem>
            {brands.map((b) => (
              <SelectItem key={b} value={b}>
                {b}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>
      </div>

      <ProductTable
        products={data}
        search={search}
        brand={brand}
        page={page}
        onPage={setPage}
        isLoading={isLoading}
        isError={isError}
        isAdmin={isAdmin}
        onEdit={openEdit}
        onDeactivate={setDeactivating}
        onFix={isGudang ? setFixing : undefined}
        hidePrice={isGudang}
        onRowClick={(p) => router.push(`/master/produk/${p.id}`)}
      />

      <Dialog open={dialogOpen} onOpenChange={setDialogOpen}>
        <DialogContent className="max-h-[90vh] overflow-y-auto sm:max-w-xl">
          <DialogHeader>
            <DialogTitle>{editing ? 'Edit Produk' : 'Tambah Produk'}</DialogTitle>
            <DialogDescription>
              {editing
                ? 'Ubah identitas, spesifikasi & harga jual produk. Stok diatur lewat halaman detail (klik baris di tabel).'
                : 'Isi identitas, spesifikasi & harga jual produk baru. Stok awal (opsional) bisa langsung diisi di bagian bawah - stok berikutnya lewat halaman detail (klik baris di tabel).'}
            </DialogDescription>
          </DialogHeader>
          <div className="rounded-md bg-muted px-3 py-2 text-xs text-muted-foreground">
            {editing ? (
              <>
                <p className="font-medium text-foreground">Yang diubah di sini</p>
                <p className="mt-0.5">
                  Nama, spesifikasi, harga, dan pasangan Outdoor. Stok tidak diubah di sini - klik baris
                  produk di tabel untuk menambah stok.
                </p>
              </>
            ) : (
              <>
                <p className="font-medium text-foreground">Langkahnya</p>
                <p className="mt-0.5">
                  1) Pilih Jenis Input. 2) Isi nama dan harga jual. 3) Untuk Split, isi nama Outdoor
                  pasangannya. 4) Stok awal boleh diisi sekarang atau nanti.
                </p>
              </>
            )}
          </div>
          <Form {...form}>
            <form className="grid gap-4" onSubmit={form.handleSubmit(onSubmit)}>
              {!editing && (
                <div className="grid gap-2">
                  <Label htmlFor="mode-select">Jenis Input</Label>
                  <Select value={mode} onValueChange={(v) => setMode(v as typeof mode)}>
                    <SelectTrigger id="mode-select" className="w-full">
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="indoor">Indoor (unit tunggal)</SelectItem>
                      <SelectItem value="outdoor">Outdoor (unit tunggal)</SelectItem>
                      <SelectItem value="split">Split - Indoor + Outdoor sekaligus</SelectItem>
                    </SelectContent>
                  </Select>
                  <p className="text-xs text-muted-foreground">
                    Pilih &ldquo;Split&rdquo; kalau unit ini AC 2-komponen - Indoor &amp; Outdoor
                    langsung dibikin &amp; dipasangkan sekali submit, jadi 1 Produk AC (paket).
                  </p>
                </div>
              )}
              <FormField
                control={form.control}
                name="name"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>
                      {(!editing && mode === 'split') || editing?.pairedProductId ? 'Nama Unit Indoor' : 'Nama'}
                    </FormLabel>
                    <FormControl>
                      <Input placeholder="Contoh: AC Split 1 PK Inverter" {...field} />
                    </FormControl>
                    <p className="text-xs text-muted-foreground">
                      Terisi otomatis dari Merek + Model + PK, boleh diubah sendiri.
                    </p>
                    <FormMessage />
                  </FormItem>
                )}
              />
              <div className="grid grid-cols-2 gap-4">
                <FormField
                  control={form.control}
                  name="brand"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>Merek</FormLabel>
                      <FormControl>
                        <Input {...field} />
                      </FormControl>
                      <FormMessage />
                    </FormItem>
                  )}
                />
                <FormField
                  control={form.control}
                  name="model"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>Model</FormLabel>
                      <FormControl>
                        <Input placeholder="Mis. ASW-12C19" {...field} />
                      </FormControl>
                      <FormMessage />
                    </FormItem>
                  )}
                />
                <FormField
                  control={form.control}
                  name="type"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>Tipe</FormLabel>
                      <FormControl>
                        <Input placeholder="split, dll" {...field} />
                      </FormControl>
                      <FormMessage />
                    </FormItem>
                  )}
                />
              </div>
              <FormField
                control={form.control}
                name="category"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Kategori</FormLabel>
                    <FormControl>
                      <Input placeholder="Opsional" {...field} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />
              {!isGudang && (
                <FormField
                  control={form.control}
                  name="sellPrice"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>
                        {(!editing && mode === 'split') ||
                        editing?.pairedProductId ||
                        (pairPick && roleDraft !== 'outdoor')
                          ? 'Harga Jual Paket (Split) - Ritel'
                          : 'Harga Jual Ritel'}
                      </FormLabel>
                      <FormControl>
                        <CurrencyInput {...field} />
                      </FormControl>
                      <p className="text-xs text-muted-foreground">
                        {(!editing && mode === 'split') ||
                        editing?.pairedProductId ||
                        (pairPick && roleDraft !== 'outdoor')
                          ? 'Harga satu unit lengkap (Indoor + Outdoor) untuk pembeli biasa. Ini yang dipakai kasir saat menjual sepasang.'
                          : 'Harga untuk pembeli biasa (Ritel). Wajib diisi.'}
                      </p>
                      <FormMessage />
                    </FormItem>
                  )}
                />
              )}
              {/* Harga per tipe pembeli (2026-10-13) — opsional. Kosong =
                  member tipe itu tidak bisa membeli produk ini dengan harga
                  otomatis (kasir harus isi harga manual). */}
              {isGudang ? (
                <p className="text-sm text-muted-foreground">
                  Harga diisi admin. Barang belum bisa dijual sampai admin mengisinya.
                </p>
              ) : (
                <p className="-mb-2 text-xs text-muted-foreground">
                  Harga khusus untuk pembeli bertipe Installer atau Reseller. Kosongkan kalau tidak ada - kasir
                  lalu mengisi harganya sendiri saat checkout.
                </p>
              )}
              {!isGudang && (
              <div className="grid grid-cols-2 gap-4">
                <FormField
                  control={form.control}
                  name="priceInstaller"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>Harga Installer</FormLabel>
                      <FormControl>
                        <CurrencyInput {...field} placeholder="Belum diisi" />
                      </FormControl>
                      <FormMessage />
                    </FormItem>
                  )}
                />
                <FormField
                  control={form.control}
                  name="priceReseller"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>Harga Reseller</FormLabel>
                      <FormControl>
                        <CurrencyInput {...field} placeholder="Belum diisi" />
                      </FormControl>
                      <FormMessage />
                    </FormItem>
                  )}
                />
              </div>
              )}
              {/* Harga satuan (opsional): Indoor yang berpasangan = Harga Indoor
                  Satuan; produk yang jadi Outdoor pasangan = Harga Outdoor Satuan.
                  Dipakai kasir saat unit ini dijual sendiri (bukan sepaket);
                  kosong = kasir wajib mengetik harga. Harga paket di atas tetap wajib. */}
              {!isGudang &&
                ((!editing && mode === 'split') ||
                  editing?.pairedProductId ||
                  (pairPick && roleDraft !== 'outdoor') ||
                  editingIsPairTarget) && (
                <FormField
                  control={form.control}
                  name="priceSingle"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>
                        {editingIsPairTarget
                          ? 'Harga Outdoor Satuan - Ritel (opsional)'
                          : 'Harga Indoor Satuan - Ritel (opsional)'}
                      </FormLabel>
                      <FormControl>
                        <CurrencyInput {...field} placeholder="Belum diisi" />
                      </FormControl>
                      <p className="text-xs text-muted-foreground">
                        Harga kalau unit ini dijual sendiri, bukan sepaket. Kosong = kasir mengetik
                        harganya saat checkout.
                      </p>
                      <FormMessage />
                    </FormItem>
                  )}
                />
              )}
              <p className="-mb-2 text-xs text-muted-foreground">
                PK = ukuran daya AC (mis. 0.5, 1, 1.5, 2). BTU dan Watt boleh dikosongkan.
              </p>
              <div className="grid grid-cols-3 gap-4">
                <FormField
                  control={form.control}
                  name="pk"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>PK</FormLabel>
                      <FormControl>
                        <Input
                          inputMode="decimal"
                          placeholder="1"
                          {...field}
                          onChange={(e) => field.onChange(dotDecimal(e.target.value))}
                        />
                      </FormControl>
                      <p className="text-xs text-muted-foreground">{PK_HINT}</p>
                      <FormMessage />
                    </FormItem>
                  )}
                />
                <FormField
                  control={form.control}
                  name="btu"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>BTU</FormLabel>
                      <FormControl>
                        <Input inputMode="numeric" placeholder="9000" {...field} />
                      </FormControl>
                      <FormMessage />
                    </FormItem>
                  )}
                />
                <FormField
                  control={form.control}
                  name="watt"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel>Watt</FormLabel>
                      <FormControl>
                        <Input inputMode="numeric" placeholder="660" {...field} />
                      </FormControl>
                      <FormMessage />
                    </FormItem>
                  )}
                />
              </div>
              <FormField
                control={form.control}
                name="warranty"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Garansi</FormLabel>
                    <FormControl>
                      <Input placeholder="Mis. 1 tahun unit, 5 tahun kompresor" {...field} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />
              <FormField
                control={form.control}
                name="description"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Deskripsi</FormLabel>
                    <FormControl>
                      <Textarea rows={3} {...field} />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />
              <FormField
                control={form.control}
                name="inverter"
                render={({ field }) => (
                  <FormItem className="flex flex-row items-center gap-2">
                    <FormControl>
                      <Checkbox checked={field.value} onCheckedChange={field.onChange} />
                    </FormControl>
                    <FormLabel className="font-normal">Inverter</FormLabel>
                  </FormItem>
                )}
              />
              {/* BARU (2026-09-25) — ganti dropdown "Pasangan Outdoor" lama.
                  Pas Tambah Produk mode Split, atau pas Edit produk apa aja
                  (form gabungan) - section ringkas ini yang nge-handle bikin
                  atau update pasangan Outdoor-nya, gak lagi milih dari
                  dropdown produk yang udah ada. */}
              {/* Sisi OUTDOOR (edit, belum berpasangan): pilih Indoor yang sudah ada. */}
              {editing && editingRoleEditable && roleDraft === 'outdoor' && (
                <div className="grid gap-3 border-t pt-4">
                  <div>
                    <p className="text-sm font-medium">Pasangkan dengan Indoor</p>
                    <p className="text-xs text-muted-foreground">
                      Pilih produk Indoor yang sudah ada. Pairing dicatat di sisi Indoor, dan harga
                      jual satu paket mengikuti Harga Jual Indoor itu (atur lewat Edit produk Indoor).
                    </p>
                  </div>
                  <PairPicker
                    candidates={pairCandidates}
                    value={pairPick}
                    onChange={choosePair}
                    placeholder="Cari produk Indoor..."
                  />
                </div>
              )}
              {((!editing && mode === 'split') ||
                (editing && !editingIsPairTarget && !(editingRoleEditable && roleDraft === 'outdoor'))) && (
                <div className="grid gap-3 border-t pt-4">
                  <div>
                    <p className="text-sm font-medium">Unit Outdoor Pasangan</p>
                    <p className="text-xs text-muted-foreground">
                      {editing
                        ? outdoorDraft.id
                          ? 'Produk ini punya pasangan Outdoor - ubah namanya di sini kalau perlu. Harga jualnya diatur terpisah lewat Edit produk Outdoor itu sendiri (klik badge "Berpasangan" di tabel buat buka row-nya).'
                          : 'Kosongkan kalau produk ini gak punya pasangan Outdoor. Isi buat bikin & pasangkan Outdoor baru.'
                        : 'Isi nama unit Outdoor-nya. Detail lain (merek, PK, BTU, harga jual, dst) bisa dilengkapi belakangan lewat Edit.'}
                    </p>
                  </div>
                  {outdoorLoading ? (
                    <LoadingBlock label="Memuat data Outdoor" />
                  ) : (
                    <div className="grid gap-2">
                      {/* Edit produk yang BELUM berpasangan: boleh pilih Outdoor
                          yang sudah ada (diinput terpisah/lewat SQL) ATAU ketik
                          nama buat bikin Outdoor baru. */}
                      {editing && !outdoorDraft.id && (
                        <div className="grid gap-2">
                          <Label>Pilih Outdoor yang sudah ada</Label>
                          <PairPicker
                            candidates={pairCandidates}
                            value={pairPick}
                            onChange={choosePair}
                            placeholder="Cari produk Outdoor..."
                          />
                          {pairPick ? (
                            <p className="text-xs text-muted-foreground">
                              Harga jual Outdoor ini tidak dipakai saat dijual sepasang; harga satu
                              paket ikut Harga Jual Indoor di atas.
                            </p>
                          ) : (
                            <p className="text-xs text-muted-foreground">
                              Atau ketik nama di bawah untuk membuat Outdoor baru.
                            </p>
                          )}
                        </div>
                      )}
                      {!(editing && !outdoorDraft.id && pairPick) && (
                        <>
                      <Label htmlFor="outdoor-name">Nama Outdoor</Label>
                      <Input
                        id="outdoor-name"
                        placeholder="Contoh: Daikin RZF25 Outdoor"
                        value={outdoorDraft.name}
                        onChange={(e) =>
                          setOutdoorDraft((prev) => ({ ...prev, name: e.target.value }))
                        }
                      />
                      {!isGudang && (
                        <>
                        <Label htmlFor="outdoor-single-price">Harga Outdoor Satuan - Ritel (opsional)</Label>
                        <CurrencyInput
                          id="outdoor-single-price"
                          placeholder="Belum diisi"
                          value={outdoorDraft.priceSingle}
                          onChange={(v) => setOutdoorDraft((prev) => ({ ...prev, priceSingle: v }))}
                        />
                        </>
                      )}
                        </>
                      )}
                      {/* Klarifikasi harga (2026-09-25, disederhanakan
                          2026-09-29 - field Harga Jual Outdoor DIHAPUS dari
                          form ini, cuma 1x input harga sekarang: Harga Jual
                          Indoor di atas). Nyambung ke logika PosService:
                          baris Outdoor mode "Unit Lengkap" SELALU ditimpa
                          harga 0 pas checkout, harga jual satu unit lengkap
                          nempel 100% di Harga Jual Indoor di atas. */}
                      {/* Paket AC Split (2026-09-30) — unit satuan dari
                          paket (Indoor/Outdoor saja) harganya diisi kasir
                          pas checkout, bukan harga baku di Master Data. */}
                      <p className="text-xs text-muted-foreground">
                        Harga jual gak perlu diisi di sini - harga jual <strong>satu paket AC
                        (Split)</strong> 100% ditentukan dari <strong>Harga Jual Paket</strong> di
                        atas. Kalau nanti Indoor atau Outdoor-nya dijual satuan (mis. ganti unit
                        outdoor doang), harganya diisi kasir langsung pas checkout di POS.
                      </p>
                    </div>
                  )}
                </div>
              )}
              {/* BARU (Paket AC Split, 2026-09-30) — stok awal opsional,
                  langsung jadi barang masuk pertama (QR per unit kebentuk).
                  Supplier sengaja gak ada di sini (cuma di Barang Masuk). */}
              {!editing && (
                <div className="grid gap-3 border-t pt-4">
                  <div>
                    <p className="text-sm font-medium">Stok Awal (opsional)</p>
                    <p className="text-xs text-muted-foreground">
                      {mode === 'split'
                        ? 'Isi jumlah tiap unit yang udah ada di gudang. Modal diisi 1 angka per paket (Indoor + Outdoor). Kosongin kalau belum ada stok.'
                        : 'Isi jumlah unit yang udah ada di gudang. Kosongin kalau belum ada stok.'}
                    </p>
                  </div>
                  {mode === 'split' ? (
                    <div className="grid grid-cols-2 gap-3">
                      <div className="grid gap-2">
                        <Label htmlFor="initial-indoor">Stok awal Indoor</Label>
                        <Input
                          id="initial-indoor"
                          inputMode="numeric"
                          placeholder="0"
                          value={initialStock.indoorQty}
                          onChange={(e) => setInitialStock((prev) => ({ ...prev, indoorQty: e.target.value }))}
                        />
                      </div>
                      <div className="grid gap-2">
                        <Label htmlFor="initial-outdoor">Stok awal Outdoor</Label>
                        <Input
                          id="initial-outdoor"
                          inputMode="numeric"
                          placeholder="0"
                          value={initialStock.outdoorQty}
                          onChange={(e) => setInitialStock((prev) => ({ ...prev, outdoorQty: e.target.value }))}
                        />
                      </div>
                    </div>
                  ) : (
                    <div className="grid gap-2">
                      <Label htmlFor="initial-qty">Stok awal</Label>
                      <Input
                        id="initial-qty"
                        inputMode="numeric"
                        placeholder="0"
                        value={initialStock.indoorQty}
                        onChange={(e) => setInitialStock((prev) => ({ ...prev, indoorQty: e.target.value }))}
                      />
                    </div>
                  )}
                  {!isGudang && initialTotalQty > 0 && (
                    <div className="grid gap-2">
                      <Label htmlFor="initial-buy-price">
                        {mode === 'split' ? 'Modal Paket (Indoor + Outdoor)' : 'Modal'}
                      </Label>
                      <CurrencyInput
                        id="initial-buy-price"
                        value={initialStock.buyPrice}
                        onChange={(v) => setInitialStock((prev) => ({ ...prev, buyPrice: v }))}
                      />
                      {initialBelowCost && (
                        <p className="text-xs text-destructive">
                          Modal sama/lebih besar dari harga jual - tetap bisa disimpan, cek lagi angkanya.
                        </p>
                      )}
                    </div>
                  )}
                </div>
              )}
              {editing && editingRoleEditable && (
                <div className="grid gap-2">
                  <Label htmlFor="role-select">Peran Unit</Label>
                  <Select value={roleDraft} onValueChange={(v) => setRoleDraft(v as typeof roleDraft)}>
                    <SelectTrigger id="role-select" className="w-full">
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="indoor">Indoor</SelectItem>
                      <SelectItem value="outdoor">Outdoor</SelectItem>
                      <SelectItem value="none">Belum ditentukan</SelectItem>
                    </SelectContent>
                  </Select>
                  <p className="text-xs text-muted-foreground">
                    Nentuin produk ini muncul di tab Indoor atau Outdoor di Kasir (POS).
                  </p>
                </div>
              )}
              {editing && (
                <FormField
                  control={form.control}
                  name="active"
                  render={({ field }) => (
                    <FormItem className="flex flex-row items-center gap-2">
                      <FormControl>
                        <Checkbox checked={field.value} onCheckedChange={field.onChange} />
                      </FormControl>
                      <FormLabel className="font-normal">
                        Produk aktif (tampil di POS)
                      </FormLabel>
                    </FormItem>
                  )}
                />
              )}
              <DialogFooter>
                <Button type="submit" disabled={saveMutation.isPending}>
                  {saveMutation.isPending ? 'Menyimpan...' : 'Simpan'}
                </Button>
              </DialogFooter>
            </form>
          </Form>
        </DialogContent>
      </Dialog>

      {fixing && (
        <FixPendingDialog
          path={`/products/${fixing.id}`}
          item={{ name: fixing.name, category: fixing.category }}
          onClose={() => setFixing(null)}
          onSaved={() => queryClient.invalidateQueries({ queryKey: ['products'] })}
        />
      )}

      {deactivating && (
        <DeactivateDialog
          open={!!deactivating}
          onOpenChange={(open) => !open && setDeactivating(null)}
          itemName={deactivating.name}
          willActivate={!deactivating.active}
          stockWarning={buildDeactivateWarning(deactivating, data)}
          onConfirm={() => toggleActiveMutation.mutate(deactivating)}
          isPending={toggleActiveMutation.isPending}
        />
      )}
    </div>
  );
}

function ProductTable({
  products,
  search,
  brand,
  page,
  onPage,
  isLoading,
  isError,
  isAdmin,
  onEdit,
  onDeactivate,
  onRowClick,
  onFix,
  hidePrice,
}: {
  /** Gudang tidak melihat harga (server juga tidak mengirimnya). */
  hidePrice?: boolean;
  /** Diisi untuk gudang: tombol "Edit" (nama & kategori). */
  onFix?: (p: Product) => void;
  isAdmin: boolean;
  products: Product[] | undefined;
  search: string;
  brand: string;
  /** Halaman aktif (dari URL, dipegang induk) dan pengubahnya. */
  page: number;
  onPage: (page: number) => void;
  isLoading: boolean;
  isError: boolean;
  onEdit: (p: Product) => void;
  onDeactivate: (p: Product) => void;
  onRowClick: (p: Product) => void;
}) {
  // BARU (Point 2, 2026-09-23) — produk yang jadi TARGET pairedProductId
  // produk lain (sisi Outdoor) di-nested di bawah baris Indoor-nya, bukan
  // tampil sebagai baris sendiri di list utama (klarifikasi 2026-09-23:
  // ini MURNI tampilan/pengelompokan, Outdoor TETAP full Product independen
  // — tetap searchable/sellable sendiri di POS/Barang Masuk, cuma gak
  // nongol di sini sebagai row terpisah). Hook ini WAJIB dipanggil sebelum
  // early-return di bawah (Rules of Hooks).
  const [expandedId, setExpandedId] = React.useState<string | null>(null);
  const pairedOutdoorIds = React.useMemo(
    () => new Set((products ?? []).filter((p) => p.pairedProductId).map((p) => p.pairedProductId as string)),
    [products],
  );
  // FIX (audit 2026-09-29) — sebelumnya map ini di-key pake id si Outdoor
  // sendiri, padahal cara nyarinya (di bawah) pake id si Indoor. Akibatnya
  // outdoor SELALU `undefined` buat pasangan manapun (klik badge
  // "Berpasangan" gak pernah nampilin apa-apa). Sekarang di-key pake id
  // SEMUA produk (bukan cuma yang keidentifikasi Outdoor), terus dicari
  // pake `p.pairedProductId` (field yang nunjuk ke Outdoor-nya, ada di
  // objek si Indoor) — lihat pemakaian di bawah.
  const productsById = React.useMemo(
    () => new Map((products ?? []).map((p) => [p.id, p] as const)),
    [products],
  );
  // Pencarian: semua kata harus ada di salah satu kolom (urutan bebas, huruf
  // besar/kecil diabaikan). Pasangan Indoor+Outdoor dihitung satu baris, jadi
  // baris tampil bila Indoor ATAU Outdoor-nya cocok.
  const topLevelProducts = React.useMemo(() => {
    const words = search.toLowerCase().split(/\s+/).filter(Boolean);
    const matches = (p?: Product) => {
      if (!p) return false;
      if (brand !== 'all' && p.brand?.trim() !== brand) return false;
      const hay = [p.name, p.sku, p.brand, p.model, p.type, p.category].join(' ').toLowerCase();
      return words.every((w) => hay.includes(w));
    };
    return (products ?? [])
      .filter((p) => !pairedOutdoorIds.has(p.id))
      .filter((p) => matches(p) || matches(p.pairedProductId ? productsById.get(p.pairedProductId) : undefined));
  }, [products, pairedOutdoorIds, productsById, search, brand]);
  if (isLoading) {
    return <LoadingBlock label="Memuat produk" />;
  }
  if (isError) {
    return <ErrorBlock title="Gagal memuat data produk" detail="Periksa koneksi internet, lalu muat ulang halaman." />;
  }
  if (!products || products.length === 0) {
    return (
      <p className="text-sm text-muted-foreground">
        Belum ada produk. Klik &ldquo;Tambah Produk&rdquo; untuk mulai isi katalog.
      </p>
    );
  }

  const totalPages = Math.max(1, Math.ceil(topLevelProducts.length / PAGE_SIZE));
  const currentPage = Math.min(page, totalPages);
  const pagedProducts = topLevelProducts.slice((currentPage - 1) * PAGE_SIZE, currentPage * PAGE_SIZE);

  if (topLevelProducts.length === 0) {
    return <p className="text-sm text-muted-foreground">Tidak ada produk yang cocok dengan pencarian.</p>;
  }

  return (
    <>
    <div className={panelClass}>
      <PanelTitle title="Daftar Produk AC" count={topLevelProducts.length} />
      <Table>
        <TableHeader>
          <TableRow>
            <TableHead>SKU</TableHead>
            <TableHead>Nama</TableHead>
            <TableHead>Merek / Tipe</TableHead>
            <TableHead>Stok</TableHead>
            {!hidePrice && <TableHead>Harga Jual</TableHead>}
            <TableHead>Status</TableHead>
            <TableHead className="w-16" />
          </TableRow>
        </TableHeader>
        <TableBody>
          {pagedProducts.map((p) => {
            // `outdoor` cuma ketemu kalau Outdoor pasangannya lolos filter
            // status yang lagi aktif di halaman ini (default 'active'). Kalau
            // `p.pairedProduct` ada (backend selalu nyertain ini apapun
            // filternya) tapi `outdoor` gak ketemu di sini, berarti
            // Outdoor-nya lagi kesaring filter status (mis. udah
            // dinonaktifkan sementara filternya masih 'Aktif') — bukan bug,
            // ditangani lewat pesan di bawah biar gak diem aja.
            const outdoor = p.pairedProductId ? productsById.get(p.pairedProductId) : undefined;
            const isExpanded = expandedId === p.id;
            return (
              <React.Fragment key={p.id}>
                <TableRow className="cursor-pointer" onClick={() => onRowClick(p)}>
                  <TableCell className="font-mono text-xs text-muted-foreground">{p.sku || '-'}</TableCell>
                  {/* Nama + lencana pasangan boleh turun baris (TableCell default
                      nowrap) - kalau tidak, kolom ini melebar dan Harga Jual,
                      Status, dan aksi terdorong keluar layar. */}
                  <TableCell className="min-w-56 font-medium whitespace-normal">
                    <div className="grid gap-0.5">
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          onRowClick(p);
                        }}
                        className="w-fit text-left hover:underline focus-visible:ring-2 focus-visible:ring-ring"
                      >
                        {p.name}
                      </button>
                      {p.pairedProduct && (
                        <button
                          type="button"
                          aria-expanded={isExpanded}
                          className="flex w-fit max-w-[18rem] items-center gap-1 text-left text-xs font-normal text-primary hover:underline"
                          onClick={(e) => {
                            e.stopPropagation();
                            setExpandedId(isExpanded ? null : p.id);
                          }}
                        >
                          <ChevronDown
                            className={`size-3 shrink-0 transition-transform ${isExpanded ? 'rotate-180' : ''}`}
                          />
                          <span className="truncate">Outdoor: {p.pairedProduct.name}</span>
                        </button>
                      )}
                    </div>
                  </TableCell>
                  <TableCell className="text-muted-foreground whitespace-normal">
                    {[p.brand, p.type].filter(Boolean).join(' • ') || '-'}
                  </TableCell>
                  <TableCell>
                    {/* Paket AC Split (2026-09-30) — produk paket nampilin
                        stok TIAP unit (Indoor & Outdoor), bukan cuma Indoor. */}
                    {p.pairedProduct && outdoor ? (
                      <p className="whitespace-nowrap">
                        Indoor {p.stock} • Outdoor {outdoor.stock}
                      </p>
                    ) : p.stock > 0 ? (
                      <p>{p.stock} unit</p>
                    ) : (
                      <Badge variant="warning">Belum ada stok</Badge>
                    )}
                  </TableCell>
                  {!hidePrice && (
                    <TableCell>
                      {formatRupiah(p.sellPrice)}
                      {(p.priceInstaller !== null || p.priceReseller !== null) && (
                        <p className="whitespace-nowrap text-xs text-muted-foreground">
                          {[
                            p.priceInstaller !== null && `Installer ${formatRupiah(p.priceInstaller)}`,
                            p.priceReseller !== null && `Reseller ${formatRupiah(p.priceReseller)}`,
                          ]
                            .filter(Boolean)
                            .join(' • ')}
                        </p>
                      )}
                    </TableCell>
                  )}
                  <TableCell>
                    <Badge variant={p.active ? 'success' : 'secondary'}>
                      {p.active ? 'Aktif' : isPendingPrice(p) ? 'Menunggu harga' : 'Nonaktif'}
                    </Badge>
                  </TableCell>
                  <TableCell>
                    <div className="flex items-center gap-1">
                      {isAdmin && (
                        <>
                      <Button
                        variant="ghost"
                        size="icon"
                        title="Edit"
                        onClick={(e) => {
                          e.stopPropagation();
                          onEdit(p);
                        }}
                      >
                        <Pencil className="size-4" />
                      </Button>
                      <Button
                        variant="ghost"
                        size="icon"
                        title={p.active ? 'Nonaktifkan' : 'Aktifkan kembali'}
                        onClick={(e) => {
                          e.stopPropagation();
                          onDeactivate(p);
                        }}
                      >
                        {p.active ? (
                          <Trash2 className="size-4 text-destructive" />
                        ) : (
                          <RotateCcw className="size-4" />
                        )}
                      </Button>
                        </>
                      )}
                      {onFix && (
                        <Button variant="ghost" size="icon" title="Koreksi stok" asChild>
                          <Link href={`/stock/opname?produk=${p.id}`} onClick={(e) => e.stopPropagation()}>
                            <ClipboardCheck className="size-4" />
                          </Link>
                        </Button>
                      )}
                      {onFix && (
                        <Button
                          variant="ghost"
                          size="icon"
                          title="Edit"
                          onClick={(e) => {
                            e.stopPropagation();
                            onFix(p);
                          }}
                        >
                          <Pencil className="size-4" />
                        </Button>
                      )}
                      <ChevronRight className="size-4 text-muted-foreground" />
                    </div>
                  </TableCell>
                </TableRow>
                {isExpanded && p.pairedProduct && (
                  <TableRow className="bg-muted/30">
                    <TableCell />
                    <TableCell colSpan={hidePrice ? 4 : 5}>
                      {outdoor ? (
                        <div className="flex items-center justify-between gap-2 py-1 pl-4 text-sm">
                          <div>
                            <span className="text-muted-foreground">Outdoor: </span>
                            <span className="font-medium">{outdoor.name}</span>
                            <span className="text-muted-foreground">
                              {' '}
                              • {[outdoor.brand, outdoor.type].filter(Boolean).join(' • ') || '-'} •{' '}
                              {outdoor.stock > 0 ? `${outdoor.stock} unit` : 'Belum ada stok'}
                              {!hidePrice && ` • ${formatRupiah(outdoor.sellPrice)}`}
                            </span>
                            {!outdoor.active && (
                              <Badge variant="secondary" className="ml-2">
                                Nonaktif
                              </Badge>
                            )}
                          </div>
                          <div className="flex shrink-0 items-center gap-1">
                            <Button variant="outline" size="sm" onClick={() => onRowClick(outdoor)}>
                              Lihat batch
                            </Button>
                            <Button variant="ghost" size="sm" onClick={() => onEdit(outdoor)}>
                              Edit
                            </Button>
                            <Button variant="ghost" size="sm" onClick={() => onDeactivate(outdoor)}>
                              {outdoor.active ? 'Nonaktifkan' : 'Aktifkan'}
                            </Button>
                          </div>
                        </div>
                      ) : (
                        <p className="py-1 pl-4 text-sm text-muted-foreground">
                          Outdoor pasangan (&ldquo;{p.pairedProduct.name}&rdquo;) lagi kesaring filter status di
                          atas - ganti ke &ldquo;Semua&rdquo; buat lihat &amp; kelola.
                        </p>
                      )}
                    </TableCell>
                  </TableRow>
                )}
              </React.Fragment>
            );
          })}
        </TableBody>
      </Table>
    </div>
    <PaginationFooter page={currentPage} totalPages={totalPages} total={topLevelProducts.length} noun="produk" onPage={onPage} />
    </>
  );
}
