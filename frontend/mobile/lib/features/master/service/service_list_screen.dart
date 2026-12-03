import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/currency.dart';
import '../../../data/models/service_item.dart';
import '../master_providers.dart';
import '../widgets/master_list_scaffold.dart';

class ServiceListScreen extends ConsumerWidget {
  const ServiceListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(serviceListProvider);
    return MasterListScaffold<ServiceItem>(
      title: 'Jasa',
      items: items,
      onOpen: () => ref.invalidate(serviceListProvider),
      onRefresh: () async {
        ref.invalidate(serviceListProvider);
        await ref.read(serviceListProvider.future);
      },
      titleOf: (s) => s.name,
      subtitleOf: (s) => '${s.category} • ${formatRupiah(s.basePrice)}',
      isActive: (s) => s.active,
      matches: (s, q) => s.name.toLowerCase().contains(q.toLowerCase()),
      onAdd: () => context.go('/services/new'),
      onEdit: (s) => context.go('/services/${s.id}/edit', extra: s),
    );
  }
}
