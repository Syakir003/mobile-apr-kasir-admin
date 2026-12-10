import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/phone.dart';
import '../../data/models/member.dart';
import '../master/widgets/master_card_list.dart';
import 'member_providers.dart';

/// Daftar Member berbentuk kartu ala Produk AC (keputusan Dennis 2026-12-10, mockup): HP dan alamat sebaris masing-
/// masing, jumlah unit AC dan tipe pembeli sebagai lencana, tanda WA dimatikan. Cari nama/HP/alamat; filter status +
/// tipe pembeli. Ketuk = detail member (seperti sebelumnya); menu titik tiga = Lihat detail, Ubah data.
class MemberListScreen extends ConsumerWidget {
  const MemberListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(Member m) => context.go('/members/${m.id}', extra: m);
    return MasterCardListScreen<Member>(
      title: 'Member',
      keyPrefix: 'member',
      noun: 'member',
      items: ref.watch(membersStreamProvider),
      onRefresh: () async {
        ref.invalidate(membersStreamProvider);
        await ref.read(membersStreamProvider.future);
      },
      isActive: (m) => m.active,
      searchHint: 'Cari nama, HP, atau alamat...',
      // Nomor dicari dalam bentuk tersimpan (+62...) dan bentuk 08... supaya ketikan apa pun ketemu.
      searchText: (m) => '${m.name} ${m.phone} ${displayPhone(m.phone).replaceAll('-', '')} ${m.address}',
      sortKey: (m) => m.name,
      group: MasterGroupFilter(
        allLabel: 'Semua tipe',
        groupOf: (m) => m.priceTier,
        labelOf: (v) => memberTierLabels[v] ?? v,
      ),
      emptyText: 'Belum ada member. Ketuk “Tambah Member” untuk mulai.',
      addLabel: 'Tambah Member',
      onAdd: () => context.go('/members/new'),
      cardBuilder: (m) {
        final phone = displayPhone(m.phone);
        final tier = m.priceTier;
        final (tierFg, tierBg) = switch (tier) {
          'installer' => (AppColors.blue600, const Color(0x1A2563EB)),
          'reseller' => (AppColors.indigo600, const Color(0x1A4F46E5)),
          _ => (AppColors.textBody, AppColors.slate100),
        };
        return MasterCard(
          key: ValueKey(m.id),
          keyId: 'member-card-${m.id}',
          name: m.name,
          active: m.active,
          onTap: () => open(m),
          menuSubtitle: phone.isEmpty ? null : phone,
          menu: [
            MasterMenuAction(
                key: Key('member-lihat-${m.id}'), label: 'Lihat detail', icon: Icons.person_outline, onTap: () => open(m)),
            MasterMenuAction(
              key: Key('member-ubah-${m.id}'),
              label: 'Ubah data',
              icon: Icons.edit_outlined,
              onTap: () => context.go('/members/${m.id}/edit', extra: m),
            ),
          ],
          children: [
            MasterInfoLine(icon: Icons.phone_outlined, text: phone.isEmpty ? 'Tanpa nomor HP' : phone, dim: phone.isEmpty),
            if (m.address.trim().isNotEmpty) MasterInfoLine(icon: Icons.place_outlined, text: m.address.trim()),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              MasterChip(key: Key('member-unit-${m.id}'), icon: Icons.ac_unit, label: '${m.totalAcUnits} unit AC'),
              MasterChip(label: memberTierLabels[tier] ?? tier, fg: tierFg, bg: tierBg),
              if (m.waOptOut)
                const MasterChip(
                    icon: Icons.notifications_off_outlined,
                    label: 'WA dimatikan',
                    fg: AppColors.amberInk,
                    bg: AppColors.amberSurface),
            ]),
          ],
        );
      },
    );
  }
}
