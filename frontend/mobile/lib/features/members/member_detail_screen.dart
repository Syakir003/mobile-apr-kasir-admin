import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/ac_unit.dart';
import '../../data/models/member.dart';
import 'member_providers.dart';
import '../../core/utils/error_message.dart';
import '../../core/widgets/app_skeleton.dart';
import '../../core/widgets/app_refresh.dart';

class MemberDetailScreen extends ConsumerWidget {
  const MemberDetailScreen({super.key, required this.memberId, this.initial});

  final String memberId;

  /// Member dari navigasi (extra); fallback selagi stream belum terisi.
  final Member? initial;

  Member? _fromList(List<Member>? members) {
    if (members == null) return null;
    for (final m in members) {
      if (m.id == memberId) return m;
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final member =
        _fromList(ref.watch(membersStreamProvider).valueOrNull) ?? initial;
    final units = ref.watch(memberUnitsProvider(memberId));

    return Scaffold(
      appBar: AppBar(
        title: Text(member?.name ?? 'Member'),
        actions: [
          IconButton(
            key: const Key('edit-member'),
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit Member',
            onPressed: member == null
                ? null
                : () => context.go('/members/$memberId/edit', extra: member),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('add-unit'),
        tooltip: 'Tambah Unit AC',
        onPressed: () => context.go('/members/$memberId/units/new'),
        child: const Icon(Icons.add),
      ),
      body: AppRefresh(
        onRefresh: () async {
          ref.invalidate(membersStreamProvider);
          ref.invalidate(memberUnitsProvider(memberId));
          await ref.read(memberUnitsProvider(memberId).future);
        },
        child: ListView(
        // Ruang bawah supaya unit AC terakhir tidak tertutup tombol Tambah Unit AC.
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          if (member != null) _MemberCard(member: member),
          const SizedBox(height: 16),
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              'UNIT AC',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: AppColors.slate400,
              ),
            ),
          ),
          units.when(
            loading: () => const AppSkeletonList(
              count: 2,
              hasLeading: false,
              shrinkWrap: true,
              padding: EdgeInsets.zero,
            ),
            error: (e, _) => Text('Gagal memuat unit: ${errorMessage(e)}'),
            data: (list) => list.isEmpty
                ? const Text('Belum ada unit AC.')
                : Column(
                    children: [
                      for (final u in list)
                        Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: AppColors.teal50,
                              child: Icon(Icons.ac_unit,
                                  color: AppColors.teal700),
                            ),
                            title: Text('${u.brand} ${u.model}'),
                            subtitle: Text(_unitSubtitle(u)),
                            isThreeLine: true,
                            // Ketuk unit = lihat riwayat service-nya; edit
                            // dipindah ke tombol agar tak saling tabrakan.
                            trailing: IconButton(
                              key: Key('edit-unit-${u.id}'),
                              icon: const Icon(Icons.edit_outlined,
                                  color: AppColors.slate400),
                              tooltip: 'Edit Unit',
                              onPressed: () => context.go(
                                '/members/$memberId/units/${u.id}/edit',
                                extra: u,
                              ),
                            ),
                            onTap: () => context.go(
                              '/units/${u.id}/history',
                              extra: u,
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      )),
    );
  }

  String _unitSubtitle(AcUnit u) {
    final barcode =
        u.barcodeValue.isEmpty ? 'Barcode belum digenerate' : u.barcodeValue;
    return '${u.pk} PK • ${u.roomLocation.isEmpty ? '-' : u.roomLocation} • '
        '${u.status.label}\n$barcode';
  }
}

class _MemberCard extends ConsumerWidget {
  const _MemberCard({required this.member});

  final Member member;

  Future<void> _run(BuildContext context, Future<void> Function() action, String ok) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      messenger.showSnackBar(SnackBar(content: Text(ok)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorMessage(e)), backgroundColor: AppColors.danger));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppColors.teal50,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    member.name.trim().isEmpty
                        ? '?'
                        : member.name.trim().characters.first.toUpperCase(),
                    style: const TextStyle(
                      color: AppColors.teal700,
                      fontWeight: FontWeight.bold,
                      fontSize: 20,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    member.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (!member.active)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.amberSurface,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: const Text(
                      'Nonaktif',
                      style: TextStyle(
                        color: AppColors.warning,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _InfoRow(icon: Icons.phone_outlined, text: member.phone),
            if (member.address.isNotEmpty)
              _InfoRow(icon: Icons.home_outlined, text: member.address),
            _InfoRow(icon: Icons.category_outlined, text: member.customerType),
            if (member.notes != null && member.notes!.isNotEmpty)
              _InfoRow(icon: Icons.notes_outlined, text: member.notes!),
            const Divider(height: 24),
            const Text('Tipe Pembeli', style: TextStyle(fontSize: 12, color: AppColors.slate600)),
            const SizedBox(height: 4),
            DropdownButtonFormField<String>(
              key: const Key('member-price-tier'),
              initialValue: memberTierLabels.containsKey(member.priceTier) ? member.priceTier : 'retail',
              isExpanded: true,
              decoration: const InputDecoration(isDense: true),
              items: [
                for (final e in memberTierLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) {
                if (v == null || v == member.priceTier) return;
                _run(context, () => ref.read(setMemberPriceTierProvider)(member.id, v),
                    'Tipe pembeli diubah ke ${memberTierLabels[v]}.');
              },
            ),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Menentukan harga di kasir. Installer dan Reseller hanya bisa membeli AC dan Sparepart.',
                style: TextStyle(fontSize: 12, color: AppColors.slate600),
              ),
            ),
            SwitchListTile(
              key: const Key('member-wa-opt-out'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Berhenti kirim pengingat WA'),
              subtitle: const Text('Invoice tetap bisa dikirim manual; ini hanya menghentikan pengingat servis otomatis.'),
              value: member.waOptOut,
              onChanged: (v) => _run(context, () => ref.read(setMemberWaOptOutProvider)(member.id, v),
                  'Preferensi pengingat WA disimpan.'),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.outline),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
