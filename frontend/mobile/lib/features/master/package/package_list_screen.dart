import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../data/models/installation_package.dart';
import '../master_providers.dart';
import '../service/service_list_screen.dart' show toggleMasterActive;
import '../widgets/master_card_list.dart';

/// Biaya paket per unit AC = jumlah (qty x harga) semua item; sama dengan yang ditagihkan kasir per unit yang
/// dipasang (PosService: satu baris tagihan per item paket).
int packageCostPerUnit(InstallationPackage p) =>
    p.items.fold<num>(0, (sum, i) => sum + i.qty * i.extraPricePerUnit).round();

String _qty(num v) => (v == v.roundToDouble() ? v.toInt().toString() : v.toString()).replaceAll('.', ',');

/// Daftar Paket Instalasi berbentuk kartu ala Produk AC (keputusan Dennis 2026-12-10, mockup): isi paket terbaca,
/// biaya per unit AC, jumlah item. Ketuk = Ubah; menu titik tiga = Ubah, Nonaktifkan/Aktifkan.
class PackageListScreen extends ConsumerWidget {
  const PackageListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void edit(InstallationPackage p) => context.go('/packages/${p.id}/edit', extra: p);
    return MasterCardListScreen<InstallationPackage>(
      title: 'Paket Instalasi',
      keyPrefix: 'paket',
      noun: 'paket',
      items: ref.watch(packageListProvider),
      onRefresh: () async {
        ref.invalidate(packageListProvider);
        await ref.read(packageListProvider.future);
      },
      isActive: (p) => p.active,
      searchHint: 'Cari nama paket atau isinya...',
      searchText: (p) => '${p.name} ${p.description ?? ''} ${p.items.map((i) => i.name).join(' ')}',
      sortKey: (p) => p.name,
      emptyText: 'Belum ada paket. Ketuk “Tambah Paket” untuk mulai.',
      addLabel: 'Tambah Paket',
      onAdd: () => context.go('/packages/new'),
      cardBuilder: (p) => MasterCard(
        key: ValueKey(p.id),
        keyId: 'paket-card-${p.id}',
        name: p.name,
        active: p.active,
        onTap: () => edit(p),
        menu: [
          MasterMenuAction(key: Key('paket-ubah-${p.id}'), label: 'Ubah', icon: Icons.edit_outlined, onTap: () => edit(p)),
          MasterMenuAction(
            key: Key('paket-aktif-${p.id}'),
            label: p.active ? 'Nonaktifkan' : 'Aktifkan kembali',
            icon: p.active ? Icons.block : Icons.check_circle_outline,
            color: p.active ? AppColors.danger : null,
            onTap: () => toggleMasterActive(context, ref,
                name: p.name,
                active: p.active,
                path: '/installation-packages/${p.id}',
                hint: 'pilihan paket di kasir',
                onDone: () => ref.invalidate(packageListProvider)),
          ),
        ],
        children: [
          if ((p.description ?? '').trim().isNotEmpty)
            Text(p.description!.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, height: 1.35, color: AppColors.textMuted)),
          if (p.items.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              p.items.map((i) => '${i.name} ${_qty(i.qty)} ${i.unit}'.trim()).join(' • '),
              key: Key('paket-isi-${p.id}'),
              style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.textBody),
            ),
          ],
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: formatRupiah(packageCostPerUnit(p)),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textInk),
                  ),
                  const TextSpan(text: ' /unit AC', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                ]),
              ),
            ),
            MasterChip(
              label: p.items.isEmpty ? 'Belum ada item' : '${p.items.length} item',
              fg: p.items.isEmpty ? AppColors.amberInk : AppColors.tealDeep,
              bg: p.items.isEmpty ? AppColors.amberSurface : AppColors.mist,
            ),
          ]),
        ],
      ),
    );
  }
}
