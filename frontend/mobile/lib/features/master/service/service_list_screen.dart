import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../core/utils/error_message.dart';
import '../../../data/models/service_item.dart';
import '../master_providers.dart';
import '../widgets/master_card_list.dart';

/// Daftar Jasa berbentuk kartu ala Produk AC (keputusan Dennis 2026-12-10, mockup): harga besar, durasi sebagai
/// lencana, deskripsi bila ada, filter status + kategori. Ketuk = Ubah; menu titik tiga = Ubah, Nonaktifkan/Aktifkan.
class ServiceListScreen extends ConsumerWidget {
  const ServiceListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void edit(ServiceItem s) => context.go('/services/${s.id}/edit', extra: s);
    return MasterCardListScreen<ServiceItem>(
      title: 'Jasa',
      keyPrefix: 'jasa',
      noun: 'jasa',
      items: ref.watch(serviceListProvider),
      onOpen: () => ref.invalidate(serviceListProvider),
      onRefresh: () async {
        ref.invalidate(serviceListProvider);
        await ref.read(serviceListProvider.future);
      },
      isActive: (s) => s.active,
      searchHint: 'Cari nama atau kategori...',
      searchText: (s) => '${s.name} ${s.category}',
      sortKey: (s) => s.name,
      group: MasterGroupFilter(allLabel: 'Semua kategori', groupOf: (s) => s.category),
      emptyText: 'Belum ada jasa. Ketuk “Tambah Jasa” untuk mulai.',
      addLabel: 'Tambah Jasa',
      onAdd: () => context.go('/services/new'),
      cardBuilder: (s) => MasterCard(
        key: ValueKey(s.id),
        keyId: 'jasa-card-${s.id}',
        name: s.name,
        active: s.active,
        onTap: () => edit(s),
        menu: [
          MasterMenuAction(key: Key('jasa-ubah-${s.id}'), label: 'Ubah', icon: Icons.edit_outlined, onTap: () => edit(s)),
          MasterMenuAction(
            key: Key('jasa-aktif-${s.id}'),
            label: s.active ? 'Nonaktifkan' : 'Aktifkan kembali',
            icon: s.active ? Icons.block : Icons.check_circle_outline,
            color: s.active ? AppColors.danger : null,
            onTap: () => toggleMasterActive(context, ref,
                name: s.name,
                active: s.active,
                path: '/services/${s.id}',
                hint: 'kasir',
                onDone: () => ref.invalidate(serviceListProvider)),
          ),
        ],
        children: [
          if (s.category.trim().isNotEmpty)
            Text(s.category, style: const TextStyle(fontSize: 12, height: 1.35, color: AppColors.textMuted)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Text(formatRupiah(s.basePrice),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textInk)),
            ),
            if ((s.durationMinutes ?? 0) > 0)
              MasterChip(
                key: Key('jasa-durasi-${s.id}'),
                icon: Icons.schedule,
                label: durationText(s.durationMinutes!),
                fg: AppColors.textBody,
                bg: AppColors.slate100,
              ),
          ]),
          if ((s.description ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(s.description!.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: AppColors.textMuted)),
          ],
        ],
      ),
    );
  }
}

/// "45 menit", "2 jam", "1 jam 30 menit".
String durationText(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m menit';
  return m == 0 ? '$h jam' : '$h jam $m menit';
}

/// Konfirmasi lalu PATCH `{active}` ke [path]; dipakai daftar Jasa dan Paket.
Future<void> toggleMasterActive(
  BuildContext context,
  WidgetRef ref, {
  required String name,
  required bool active,
  required String path,
  required String hint,
  required VoidCallback onDone,
}) async {
  final willActivate = !active;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('${willActivate ? 'Aktifkan kembali' : 'Nonaktifkan'} “$name”?'),
      content: Text(willActivate
          ? 'Muncul lagi di $hint.'
          : 'Tidak muncul lagi di $hint. Riwayatnya tetap aman dan bisa diaktifkan lagi lewat filter status.'),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Batal')),
        FilledButton(
          style: willActivate ? null : FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(willActivate ? 'Ya, Aktifkan' : 'Ya, Nonaktifkan'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(editItemCallerProvider)(path, {'active': willActivate});
    onDone();
    messenger.showSnackBar(SnackBar(content: Text(willActivate ? 'Diaktifkan kembali.' : 'Dinonaktifkan.')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(errorMessage(e)), backgroundColor: AppColors.danger));
  }
}
