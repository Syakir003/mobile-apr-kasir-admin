import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_refresh.dart';
import '../../../core/widgets/app_skeleton.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/status_badge.dart';

// Kerangka daftar berbentuk kartu ala Produk AC (keputusan Dennis 2026-12-10, mockup Jasa/Paket/Member): cari, status
// + satu filter tambahan + jumlah sebaris, kartu, halaman, dan Tambah sebagai FAB. Pengganti MasterListScaffold yang
// generik (huruf awal di kotak + satu baris keterangan).

/// Barang per halaman (sama dengan Produk AC dan Sparepart).
const kMasterPageSize = 25;

enum MasterStatusFilter {
  aktif('Aktif'),
  nonaktif('Nonaktif'),
  semua('Semua');

  const MasterStatusFilter(this.label);
  final String label;

  bool accepts(bool active) => switch (this) {
        aktif => active,
        nonaktif => !active,
        semua => true,
      };
}

class MasterPage<T> {
  const MasterPage({required this.items, required this.total, required this.page, required this.totalPages, required this.noItems});
  final List<T> items;
  final int total;
  final int page;
  final int totalPages;

  /// Tidak ada data sama sekali pada status itu (beda dari "tidak cocok dengan pencarian").
  final bool noItems;
}

/// Saring status, filter tambahan ([group]), lalu pencarian (semua kata harus ada di [searchText]); urut [sortKey].
MasterPage<T> buildMasterPage<T>({
  required List<T> all,
  required bool Function(T) isActive,
  required MasterStatusFilter status,
  required String query,
  required String Function(T) searchText,
  required String Function(T) sortKey,
  String? Function(T)? groupOf,
  String? group,
  required int page,
}) {
  final byStatus = [for (final x in all) if (status.accepts(isActive(x))) x];
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final matched = [
    for (final x in byStatus)
      if ((group == null || groupOf?.call(x)?.trim() == group) &&
          words.every((w) => searchText(x).toLowerCase().contains(w)))
        x,
  ]..sort((a, b) => sortKey(a).toLowerCase().compareTo(sortKey(b).toLowerCase()));
  final totalPages = math.max(1, (matched.length / kMasterPageSize).ceil());
  final current = page.clamp(1, totalPages);
  final start = (current - 1) * kMasterPageSize;
  return MasterPage(
    items: matched.sublist(start, math.min(start + kMasterPageSize, matched.length)),
    total: matched.length,
    page: current,
    totalPages: totalPages,
    noItems: byStatus.isEmpty,
  );
}

/// Pilihan unik filter tambahan (dipangkas, tanpa kosong), urut abjad.
List<String> masterGroups<T>(Iterable<T> items, String? Function(T) groupOf) {
  final seen = <String>{};
  for (final x in items) {
    final g = groupOf(x)?.trim() ?? '';
    if (g.isNotEmpty) seen.add(g);
  }
  return seen.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

/// Filter tambahan di samping status (mis. kategori jasa, tipe pembeli member).
class MasterGroupFilter<T> {
  const MasterGroupFilter({required this.allLabel, required this.groupOf, this.labelOf});
  final String allLabel;
  final String? Function(T) groupOf;

  /// Teks tampilan tiap pilihan (default = nilainya).
  final String Function(String value)? labelOf;
}

class MasterCardListScreen<T> extends StatefulWidget {
  const MasterCardListScreen({
    super.key,
    required this.title,
    required this.keyPrefix,
    required this.noun,
    required this.items,
    required this.isActive,
    required this.searchHint,
    required this.searchText,
    required this.sortKey,
    required this.cardBuilder,
    required this.onRefresh,
    required this.emptyText,
    this.group,
    this.addLabel,
    this.onAdd,
    this.onOpen,
  });

  final String title;

  /// Awalan key widget (mis. 'jasa' -> Key('jasa-search')).
  final String keyPrefix;

  /// Kata benda jumlah: "4 jasa", "3 member".
  final String noun;
  final AsyncValue<List<T>> items;
  final bool Function(T) isActive;
  final String searchHint;
  final String Function(T) searchText;
  final String Function(T) sortKey;
  final Widget Function(T) cardBuilder;
  final Future<void> Function() onRefresh;
  final String emptyText;
  final MasterGroupFilter<T>? group;
  final String? addLabel;
  final VoidCallback? onAdd;

  /// Dipanggil sekali saat layar dibuka: ambil ulang daftar dari server.
  final VoidCallback? onOpen;

  @override
  State<MasterCardListScreen<T>> createState() => _MasterCardListScreenState<T>();
}

class _MasterCardListScreenState<T> extends State<MasterCardListScreen<T>> {
  final _search = TextEditingController();
  var _status = MasterStatusFilter.aktif;
  String? _group;
  var _page = 1;

  @override
  void initState() {
    super.initState();
    if (widget.onOpen != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onOpen!();
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reset({MasterStatusFilter? status, String? group, bool clearGroup = false}) {
    setState(() {
      if (status != null) _status = status;
      if (group != null) _group = group;
      if (clearGroup) _group = null;
      _page = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.keyPrefix;
    final all = widget.items.valueOrNull;
    final groupCfg = widget.group;
    final shown = all == null ? <T>[] : [for (final x in all) if (_status.accepts(widget.isActive(x))) x];
    final groups = groupCfg == null ? const <String>[] : masterGroups(shown, groupCfg.groupOf);
    final group = groups.contains(_group) ? _group : null;
    final page = all == null
        ? null
        : buildMasterPage(
            all: all,
            isActive: widget.isActive,
            status: _status,
            query: _search.text,
            searchText: widget.searchText,
            sortKey: widget.sortKey,
            groupOf: groupCfg?.groupOf,
            group: group,
            page: _page,
          );

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      floatingActionButton: widget.onAdd == null
          ? null
          : FloatingActionButton.extended(
              key: Key('$p-tambah'),
              onPressed: widget.onAdd,
              icon: const Icon(Icons.add),
              label: Text(widget.addLabel ?? 'Tambah'),
            ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: AppRefresh(
            onRefresh: widget.onRefresh,
            child: ListView(
              // Ruang bawah supaya kartu terakhir dan halaman tidak tertutup FAB.
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              children: [
                TextField(
                  key: Key('$p-search'),
                  controller: _search,
                  onChanged: (_) => _reset(),
                  decoration: InputDecoration(
                    hintText: widget.searchHint,
                    hintStyle: const TextStyle(fontSize: 14, color: AppColors.textMuted),
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Hapus pencarian',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              _search.clear();
                              _reset();
                            },
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    SizedBox(
                      width: 118,
                      child: MasterSelectBox<MasterStatusFilter>(
                        fieldKey: Key('$p-status'),
                        value: _status,
                        items: {for (final s in MasterStatusFilter.values) s: s.label},
                        onChanged: (s) => _reset(status: s),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: groupCfg == null
                          ? const SizedBox.shrink()
                          : Align(
                              alignment: Alignment.centerLeft,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 200),
                                child: MasterSelectBox<String?>(
                                  fieldKey: Key('$p-filter'),
                                  value: group,
                                  items: {
                                    null: groupCfg.allLabel,
                                    for (final g in groups) g: groupCfg.labelOf?.call(g) ?? g,
                                  },
                                  onChanged: (g) => g == null ? _reset(clearGroup: true) : _reset(group: g),
                                ),
                              ),
                            ),
                    ),
                    if (page != null) ...[
                      const SizedBox(width: 8),
                      Text('${page.total} ${widget.noun}',
                          key: Key('$p-jumlah'), style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                ..._content(page),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(MasterPage<T>? page) {
    final async = widget.items;
    if (page == null) {
      if (async.hasError) {
        return [AppErrorState(error: async.error!, title: 'Gagal memuat ${widget.title.toLowerCase()}')];
      }
      return const [AppSkeletonList(shrinkWrap: true, count: 4, padding: EdgeInsets.zero)];
    }
    if (page.noItems || page.total == 0) {
      return [
        Text(page.noItems ? widget.emptyText : 'Tidak ada ${widget.noun} yang cocok.',
            style: const TextStyle(fontSize: 14, color: AppColors.textMuted)),
      ];
    }
    final p = widget.keyPrefix;
    return [
      for (final x in page.items) widget.cardBuilder(x),
      const SizedBox(height: 4),
      Row(
        children: [
          Expanded(
            child: Text('Halaman ${page.page} dari ${page.totalPages} (${page.total} ${widget.noun})',
                style: const TextStyle(fontSize: 14, color: AppColors.textMuted)),
          ),
          IconButton.outlined(
            key: Key('$p-prev'),
            tooltip: 'Halaman sebelumnya',
            icon: const Icon(Icons.chevron_left),
            onPressed: page.page <= 1 ? null : () => setState(() => _page = page.page - 1),
          ),
          const SizedBox(width: 8),
          IconButton.outlined(
            key: Key('$p-next'),
            tooltip: 'Halaman berikutnya',
            icon: const Icon(Icons.chevron_right),
            onPressed: page.page >= page.totalPages ? null : () => setState(() => _page = page.page + 1),
          ),
        ],
      ),
    ];
  }
}

/// Kartu daftar ala Produk AC: nama (maks. 2 baris) + lencana status + menu titik tiga, lalu [children].
class MasterCard extends StatelessWidget {
  const MasterCard({
    super.key,
    required this.keyId,
    required this.name,
    required this.active,
    required this.children,
    this.inactiveLabel = 'Nonaktif',
    this.menu = const [],
    this.menuSubtitle,
    this.onTap,
  });

  /// Dasar key widget: kartu = Key(keyId), tombol menu = Key('$keyId-menu').
  final String keyId;
  final String name;
  final bool active;
  final String inactiveLabel;
  final List<Widget> children;
  final List<MasterMenuAction> menu;
  final String? menuSubtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final hasMenu = menu.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.hairline),
        boxShadow: AppShadows.metric,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.white,
        child: InkWell(
          key: Key(keyId),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 10, hasMenu ? 4 : 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 15, height: 1.28, fontWeight: FontWeight.w600, color: AppColors.textInk)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: active
                          ? StatusBadge.tone(AppBadgeTone.success, label: 'Aktif', showDot: false)
                          : StatusBadge.tone(AppBadgeTone.draft, label: inactiveLabel, showDot: false),
                    ),
                    if (hasMenu)
                      IconButton(
                        key: Key('$keyId-menu'),
                        tooltip: 'Aksi',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.more_vert, size: 20, color: AppColors.textMuted),
                        onPressed: () => showMasterMenu(context, title: name, subtitle: menuSubtitle, actions: menu),
                      ),
                  ],
                ),
                Padding(
                  padding: EdgeInsets.only(right: hasMenu ? 10 : 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MasterMenuAction {
  const MasterMenuAction({required this.label, required this.icon, required this.onTap, this.color, this.key});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Color? color;
  final Key? key;
}

Future<void> showMasterMenu(BuildContext context,
    {required String title, String? subtitle, required List<MasterMenuAction> actions}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(
                    fontFamily: AppFonts.display, fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textInk)),
            if (subtitle != null && subtitle.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(subtitle, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
            ],
            const SizedBox(height: 8),
            for (final a in actions)
              Container(
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.slate100))),
                child: ListTile(
                  key: a.key,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(a.icon, color: a.color ?? AppColors.textMuted),
                  title: Text(a.label,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: a.color ?? AppColors.textInk)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    a.onTap();
                  },
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Lencana kecil di kartu (durasi, jumlah item, jumlah unit AC, tipe pembeli).
class MasterChip extends StatelessWidget {
  const MasterChip({super.key, required this.label, this.icon, this.fg = AppColors.tealDeep, this.bg = AppColors.mist});
  final String label;
  final IconData? icon;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 14, color: fg), const SizedBox(width: 5)],
        Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: fg)),
      ]),
    );
  }
}

/// Baris info dengan ikon kecil (HP, alamat). [dim] = teks miring untuk keterangan "tidak ada".
class MasterInfoLine extends StatelessWidget {
  const MasterInfoLine({super.key, required this.icon, required this.text, this.dim = false});
  final IconData icon;
  final String text;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 14, color: AppColors.textMuted)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: AppColors.textMuted,
                  fontStyle: dim ? FontStyle.italic : FontStyle.normal)),
        ),
      ]),
    );
  }
}

/// Pilihan bergaya kolom isian (sama dengan daftar Produk AC).
class MasterSelectBox<T> extends StatelessWidget {
  const MasterSelectBox({super.key, required this.fieldKey, required this.value, required this.items, required this.onChanged});

  final Key fieldKey;
  final T value;
  final Map<T, String> items;
  final void Function(T) onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.hairline),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          key: fieldKey,
          value: value,
          isExpanded: true,
          icon: const Icon(Icons.expand_more, size: 20),
          style: const TextStyle(fontSize: 14, color: AppColors.textInk, fontFamily: AppFonts.body),
          items: [for (final e in items.entries) DropdownMenuItem<T>(value: e.key, child: Text(e.value))],
          onChanged: (v) => onChanged(v as T),
        ),
      ),
    );
  }
}
