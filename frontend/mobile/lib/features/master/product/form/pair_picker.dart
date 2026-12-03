import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import 'product_form_logic.dart';

/// Pilih produk yang SUDAH ADA untuk dipasangkan (PairPicker web). Di HP: kolom yang membuka lembar bawah berisi
/// pencarian; sesudah dipilih tampil nama dengan tombol "Batal pilih".
class PairPickerField extends StatelessWidget {
  const PairPickerField({
    super.key,
    required this.candidates,
    required this.value,
    required this.onChanged,
    required this.placeholder,
    this.enabled = true,
  });

  final List<PairCandidate> candidates;
  final PairCandidate? value;
  final ValueChanged<PairCandidate?> onChanged;
  final String placeholder;
  final bool enabled;

  Future<void> _open(BuildContext context) async {
    final picked = await showModalBottomSheet<PairCandidate>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _PairSheet(candidates: candidates, placeholder: placeholder),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final picked = value;
    if (picked != null) {
      return Container(
        key: const Key('pair-terpilih'),
        padding: const EdgeInsets.only(left: 14),
        decoration: BoxDecoration(
          color: AppColors.mist,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(picked.name, style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textInk)),
            ),
            IconButton(
              key: const Key('pair-batal'),
              tooltip: 'Batal pilih',
              onPressed: enabled ? () => onChanged(null) : null,
              icon: const Icon(Icons.close, size: 20),
            ),
          ],
        ),
      );
    }
    return Semantics(
      button: true,
      label: placeholder,
      child: InkWell(
        key: const Key('pair-buka'),
        borderRadius: BorderRadius.circular(10),
        onTap: enabled ? () => _open(context) : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.hairline),
          ),
          child: Row(
            children: [
              const Icon(Icons.search, size: 20, color: AppColors.textMuted),
              const SizedBox(width: 10),
              Expanded(child: Text(placeholder, style: const TextStyle(color: AppColors.inputPlaceholder))),
            ],
          ),
        ),
      ),
    );
  }
}

class _PairSheet extends StatefulWidget {
  const _PairSheet({required this.candidates, required this.placeholder});

  final List<PairCandidate> candidates;
  final String placeholder;

  @override
  State<_PairSheet> createState() => _PairSheetState();
}

class _PairSheetState extends State<_PairSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final shown = searchCandidates(widget.candidates, _q);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('pair-cari'),
              autofocus: true,
              decoration: InputDecoration(hintText: widget.placeholder, prefixIcon: const Icon(Icons.search)),
              onChanged: (v) => setState(() => _q = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: shown.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: Text(
                        'Tidak ada produk yang cocok / belum berpasangan.',
                        style: TextStyle(color: AppColors.textMuted),
                      ),
                    )
                  : ListView.separated(
                      itemCount: shown.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final p = shown[i];
                        return ListTile(
                          key: Key('pair-opsi-${p.id}'),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                          title: Text(p.name),
                          subtitle: Text('Stok ${p.stock}${p.acRole == null ? ' • peran belum ditandai' : ''}'),
                          onTap: () => Navigator.of(context).pop(p),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
