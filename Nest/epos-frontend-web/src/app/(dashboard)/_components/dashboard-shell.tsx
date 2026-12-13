'use client';

import * as React from 'react';
import Link from 'next/link';
import Image from 'next/image';
import { usePathname } from 'next/navigation';
import { ChevronDown, LogOut, Menu } from 'lucide-react';

import { Button } from '@/components/ui/button';
import { Separator } from '@/components/ui/separator';
import { cn } from '@/lib/utils';
import type { SessionUser } from '@/lib/session';
import { useTrackNavigation } from '@/lib/nav-history';
import { useScrollRestoration } from '@/lib/scroll-restore';
import { UserAvatar } from '@/components/user-avatar';
import { isNavGroup, NAV_BY_ROLE, type NavItem } from './nav-config';
import { NotificationBell } from './notification-bell';

// Dua varian styling nav item — desktop sidebar teal vs dropdown mobile
// putih BUKAN kebetulan, itu padanan 1:1 dari Flutter: `_Sidebar` (desktop,
// >=800px) solid tealDeep, sementara `_MobileNav` (viewport sempit) putih
// dengan aksen tealDeep di item aktif (lihat NavigationBarTheme di
// app_theme.dart). Jadi item nav yang sama butuh 2 set warna beda
// tergantung dia dirender di panel mana.
//
// Restyle 2026-09 — menu admin yang tadinya 15 item flat sekarang dikelompokin
// jadi NavGroup (lihat nav-config.ts) ala accordion di prototype "DealDeck
// E-POS AC": grup diklik buat expand/collapse anak-anaknya, tiap item (grup
// maupun daun) punya ikon di kiri label. Grup yang lagi punya halaman aktif
// di dalamnya otomatis kebuka duluan pas nav ini pertama dirender.
function NavLinks({
  items,
  variant,
  onNavigate,
}: {
  items: NavItem[];
  variant: 'sidebar' | 'mobile';
  onNavigate?: () => void;
}) {
  const pathname = usePathname();
  // Hanya SATU menu yang menyala: href terpanjang yang cocok. Tanpa ini,
  // /reminder-wa/riwayat ikut menyalakan /reminder-wa (prefix yang sama).
  const activeHref = items
    .flatMap((i) => (isNavGroup(i) ? i.children.map((c) => c.href) : [i.href]))
    .filter((h) => pathname === h || pathname.startsWith(`${h}/`))
    .sort((a, b) => b.length - a.length)[0];
  const [openGroups, setOpenGroups] = React.useState<Set<string>>(() => {
    const initial = new Set<string>();
    for (const item of items) {
      if (isNavGroup(item) && item.children.some((child) => child.href === activeHref)) {
        initial.add(item.label);
      }
    }
    return initial;
  });

  function toggleGroup(label: string) {
    setOpenGroups((prev) => {
      const next = new Set(prev);
      if (next.has(label)) {
        next.delete(label);
      } else {
        next.add(label);
      }
      return next;
    });
  }

  return (
    <nav className="grid gap-1">
      {items.map((item) => {
        if (isNavGroup(item)) {
          const open = openGroups.has(item.label);
          const groupHasActiveChild = item.children.some((child) => child.href === activeHref);
          return (
            <div key={item.label}>
              <button
                type="button"
                aria-expanded={open}
                aria-controls={`${variant}-grup-${item.label.replace(/\W+/g, '-').toLowerCase()}`}
                onClick={() => toggleGroup(item.label)}
                className={cn(
                  'flex w-full items-center gap-2 rounded-md px-3 py-2 text-left text-sm font-medium transition-colors',
                  variant === 'sidebar'
                    ? groupHasActiveChild
                      ? 'text-white'
                      : 'text-sidebar-foreground hover:bg-white/8 hover:text-white'
                    : groupHasActiveChild
                      ? 'text-foreground'
                      : 'text-muted-foreground hover:bg-secondary/60 hover:text-secondary-foreground',
                )}
              >
                <item.icon className="size-4 shrink-0" aria-hidden="true" />
                <span className="flex-1">{item.label}</span>
                <ChevronDown
                  className={cn('size-3.5 shrink-0 transition-transform', open && 'rotate-180')}
                  aria-hidden="true"
                />
              </button>
              {open && (
                <div
                  id={`${variant}-grup-${item.label.replace(/\W+/g, '-').toLowerCase()}`}
                  className={cn(
                    'mt-0.5 mb-1 ml-5 grid gap-0.5 border-l pl-2',
                    variant === 'sidebar' ? 'border-white/10' : 'border-border',
                  )}
                >
                  {item.children.map((child) => {
                    const active = child.href === activeHref;
                    return (
                      <Link
                        key={child.href}
                        href={child.href}
                        onClick={onNavigate}
                        aria-current={active ? 'page' : undefined}
                        className={cn(
                          'flex items-center gap-2 rounded-md px-3 py-1.5 text-sm font-medium transition-colors',
                          variant === 'sidebar'
                            ? active
                              ? 'bg-white/12 text-white shadow-[inset_3px_0_0_0_var(--sidebar-marker)]'
                              : 'text-sidebar-foreground hover:bg-white/8 hover:text-white'
                            : active
                              ? 'bg-secondary text-secondary-foreground'
                              : 'text-muted-foreground hover:bg-secondary/60 hover:text-secondary-foreground',
                        )}
                      >
                        <child.icon className="size-3.5 shrink-0" aria-hidden="true" />
                        {child.label}
                      </Link>
                    );
                  })}
                </div>
              )}
            </div>
          );
        }

        const active = item.href === activeHref;
        return (
          <Link
            key={item.href}
            href={item.href}
            onClick={onNavigate}
            aria-current={active ? 'page' : undefined}
            className={cn(
              'flex items-center gap-2 rounded-md px-3 py-2 text-sm font-medium transition-colors',
              variant === 'sidebar'
                ? active
                  ? 'bg-white/12 text-white shadow-[inset_3px_0_0_0_var(--sidebar-marker)]'
                  : 'text-sidebar-foreground hover:bg-white/8 hover:text-white'
                : active
                  ? 'bg-secondary text-secondary-foreground'
                  : 'text-muted-foreground hover:bg-secondary/60 hover:text-secondary-foreground',
            )}
          >
            <item.icon className="size-4 shrink-0" aria-hidden="true" />
            {item.label}
          </Link>
        );
      })}
    </nav>
  );
}

// Buang menu yang sedang dimatikan lewat Pengaturan Sistem (mis. Keluar Gudang
// saat scan gudang nonaktif); grup yang jadi kosong ikut hilang.
function withoutHrefs(items: NavItem[], hidden: string[]): NavItem[] {
  if (hidden.length === 0) return items;
  return items.flatMap((item): NavItem[] => {
    if (!isNavGroup(item)) return hidden.includes(item.href) ? [] : [item];
    const children = item.children.filter((c) => !hidden.includes(c.href));
    return children.length > 0 ? [{ ...item, children }] : [];
  });
}

export function DashboardShell({
  user,
  hiddenHrefs = [],
  children,
}: {
  user: SessionUser;
  hiddenHrefs?: string[];
  children: React.ReactNode;
}) {
  const [mobileOpen, setMobileOpen] = React.useState(false);
  const menuButtonRef = React.useRef<HTMLButtonElement>(null);
  const navItems = withoutHrefs(NAV_BY_ROLE[user.role], hiddenHrefs);
  // Menghitung perpindahan halaman di tab ini: BackLink memakainya untuk tahu apakah riwayat browser aman dipakai.
  useTrackNavigation();
  // <main> adalah kontainer gulir (bukan jendela): posisinya dipulihkan sendiri saat kembali ke halaman sebelumnya.
  const mainRef = React.useRef<HTMLElement>(null);
  useScrollRestoration(mainRef);

  // Menu HP: Escape menutup dan fokus kembali ke tombol pemicunya (R-32).
  React.useEffect(() => {
    if (!mobileOpen) return;
    function onKey(e: KeyboardEvent) {
      if (e.key === 'Escape') {
        setMobileOpen(false);
        menuButtonRef.current?.focus();
      }
    }
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [mobileOpen]);

  async function handleLogout() {
    await fetch('/api/auth/logout', { method: 'POST' });
    // Muat ulang penuh: memutus sambungan notifikasi & membuang data milik akun ini.
    // eslint-disable-next-line @next/next/no-location-assign-relative-destination
    window.location.assign('/login');
  }

  return (
    // fixed inset-0 (bukan h-screen/100vh yang bisa basi setelah jendela di-resize) + overflow-hidden di level ini — sidebar & header jadi diem
    // di tempat, yang scroll cuma <main> di bawah (overflow-y-auto sendiri).
    // print:* di-override balik ke auto/visible biar halaman cetak (invoice/
    // surat jalan/label) gak kepotong sama batas viewport pas di-print.
    <div className="fixed inset-0 flex overflow-hidden print:static print:h-auto print:overflow-visible">
      {/* Padanan `_Sidebar` (adaptive_scaffold.dart): bg solid tealDeep,
          lebar 260px fixed, radius 32px cuma sudut kanan, shadow teal ke
          arah konten - bukan border hairline kayak sebelumnya.
          `print:hidden` - halaman cetak (invoice/surat jalan/label, lihat
          app/(dashboard)/invoices/[id]/print & service-orders/[id]/print*)
          gak boleh ikut ke-print, cuma dokumennya doang. */}
      {/* overflow-hidden di <aside> (bukan overflow-y-auto kayak sebelumnya)
          - judul & tombol Keluar sekarang diem di tempat (shrink-0), CUMA
          daftar menu di tengah yang scroll kalau kepanjangan (min-h-0 wajib
          di situ, tanpa itu flex child gak mau nyusut buat mulai scroll).
          Scrollbar bawaan browser sengaja disembunyiin (tetep bisa
          discroll pakai wheel/drag, cuma track abu-abu panjangnya yang
          gak keliatan) - kepanjangan kalau dibiarin nampang di sidebar
          sesempit ini. */}
      <aside className="hidden h-full w-[260px] shrink-0 flex-col overflow-hidden bg-sidebar text-sidebar-foreground lg:flex print:hidden">
        <div className="shrink-0 px-4 pt-4">
          <div className="mb-6">
            {/* Logo APR (Ayub Podo Rukun) — dikasih chip putih biar kontras
                di atas background teal sidebar, warna logonya (biru+abu2)
                jadi kelap-kelip ketimbang nyambung sama teal. */}
            <div className="mb-2 flex items-center gap-2">
              <div className="flex size-9 shrink-0 items-center justify-center rounded-lg bg-white p-1.5">
                <Image src="/logo-apr.png" alt="AYUB AC" width={28} height={16} className="h-auto w-full" />
              </div>
              <p className="text-lg font-bold text-white">E-POS AC</p>
            </div>
            <div className="flex items-center gap-2.5 rounded-lg bg-white/8 px-2.5 py-2">
              <UserAvatar user={user} className="size-8 bg-white/15 text-sm font-semibold text-white" />
              <div className="min-w-0">
                <p className="truncate text-sm font-medium text-white">{user.displayName}</p>
                <p className="text-xs text-sidebar-foreground capitalize">{user.role}</p>
              </div>
            </div>
          </div>
        </div>
        <div className="min-h-0 flex-1 overflow-y-auto px-4 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
          <NavLinks items={navItems} variant="sidebar" />
        </div>
        <div className="shrink-0 px-4 pt-4 pb-4">
          <Separator className="mb-3 bg-sidebar-border" />
          <Button
            variant="ghost"
            size="sm"
            className="w-full justify-start text-sidebar-foreground hover:bg-white/10 hover:text-white"
            onClick={handleLogout}
          >
            <LogOut className="size-4" />
            Keluar
          </Button>
        </div>
      </aside>

      <div className="flex min-w-0 flex-1 flex-col print:h-auto print:overflow-visible">
        {/* Header tipis di atas <main> — SEBELUMNYA cuma ada di mobile
            (judul + tombol hamburger). Sekarang selalu tampil (desktop
            ikutan) karena butuh tempat buat NotificationBell (Siklus
            Notifikasi Push) yang harus keliatan di semua ukuran layar, gak
            cuma mobile. Judul "E-POS AC" & tombol hamburger TETAP lg:hidden
            (desktop udah ada judul di sidebar, gak perlu dobel). Nav mobile
            TETAP putih (bg-card) - padanan `_MobileNav` Flutter, yang juga
            gak pernah dibikin teal kayak sidebar desktop. shrink-0 biar
            header ini gak ikut kegencet pas <main> scroll. */}
        <header className="flex shrink-0 items-center justify-between border-b bg-card px-4 py-2 print:hidden">
          <p className="text-sm font-semibold lg:hidden">E-POS AC</p>
          <div className="ml-auto flex items-center gap-1">
            <NotificationBell role={user.role} />
            <Button
              ref={menuButtonRef}
              variant="ghost"
              size="icon"
              className="lg:hidden"
              aria-label={mobileOpen ? 'Tutup menu' : 'Buka menu'}
              aria-expanded={mobileOpen}
              aria-controls="menu-mobile"
              onClick={() => setMobileOpen((v) => !v)}
            >
              <Menu className="size-5" aria-hidden="true" />
            </Button>
          </div>
        </header>
        {mobileOpen && (
          <div id="menu-mobile" className="shrink-0 border-b bg-card p-4 lg:hidden print:hidden">
            <NavLinks items={navItems} variant="mobile" onNavigate={() => setMobileOpen(false)} />
            <Button
              variant="ghost"
              size="sm"
              className="mt-3 w-full justify-start"
              onClick={handleLogout}
            >
              <LogOut className="size-4" />
              Keluar
            </Button>
          </div>
        )}
        <main ref={mainRef} className="flex-1 overflow-y-auto p-4 md:p-6 print:h-auto print:overflow-visible print:p-0">
          {children}
        </main>
      </div>
    </div>
  );
}
