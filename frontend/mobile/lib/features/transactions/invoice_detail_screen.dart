import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/status_badge.dart';
import '../../data/models/invoice.dart';
import '../../data/models/manual_payment.dart';
import '../pos/cart_state.dart' show formatRupiah;
import 'delivery_note_pdf.dart';
import 'invoice_pdf.dart';
import 'invoice_providers.dart';
import 'payment_form_sheet.dart';
import 'receipt_escpos.dart';
import 'receipt_pdf.dart';
import 'thermal_printer.dart';
import '../members/member_providers.dart' show membersStreamProvider;
import '../../core/utils/error_message.dart';
import '../../core/widgets/app_skeleton.dart';
import '../../core/widgets/app_refresh.dart';
import '../../core/widgets/empty_state.dart';

/// Warna chip status invoice (dipakai layar detail & daftar).
Color statusColor(InvoiceStatus status) => switch (status) {
      InvoiceStatus.lunas => AppColors.success,
      InvoiceStatus.dp => AppColors.warning,
      InvoiceStatus.kurangBayar => AppColors.warning,
      InvoiceStatus.belumDibayar => AppColors.danger,
      InvoiceStatus.refund => AppColors.textSecondary,
      InvoiceStatus.batal => AppColors.textSecondary,
    };

/// Detail satu invoice: info, item, ringkasan, daftar pembayaran, plus aksi
/// catat pembayaran & bagikan struk.
class InvoiceDetailScreen extends ConsumerWidget {
  const InvoiceDetailScreen({super.key, required this.invoiceId});

  final String invoiceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invoiceAsync = ref.watch(invoiceProvider(invoiceId));
    final paymentsAsync = ref.watch(invoicePaymentsProvider(invoiceId));

    return Scaffold(
      appBar: AppBar(title: const Text('Detail Transaksi')),
      body: AppRefresh(
        onRefresh: () async {
          ref.invalidate(invoicePaymentsProvider(invoiceId));
          ref.invalidate(invoiceProvider(invoiceId));
          await ref.read(invoiceProvider(invoiceId).future);
        },
        child: invoiceAsync.when(
        loading: () => const AppSkeletonDetail(),
        error: (e, _) => AppRefreshFill(child: AppErrorState(error: e)),
        data: (invoice) {
          if (invoice == null) {
            return const AppRefreshFill(child: Center(child: Text('Invoice tidak ditemukan.')));
          }
          final payments = paymentsAsync.valueOrNull ?? const <ManualPayment>[];
          final canPay = invoice.status != InvoiceStatus.lunas &&
              invoice.status != InvoiceStatus.batal;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _InfoCard(invoice: invoice),
              const SizedBox(height: 12),
              _ItemsCard(invoice: invoice),
              const SizedBox(height: 12),
              _TotalsCard(invoice: invoice),
              const SizedBox(height: 12),
              _PaymentsCard(payments: payments),
              const SizedBox(height: 20),
              if (canPay)
                SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                    key: const Key('add-payment'),
                    onPressed: () => showPaymentFormSheet(context, invoice),
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('Catat Pembayaran'),
                  ),
                ),
              const SizedBox(height: 10),
              SizedBox(
                height: 50,
                child: OutlinedButton.icon(
                  key: const Key('send-wa'),
                  onPressed: invoice.customerPhone.isEmpty ? null : () => _sendWhatsapp(context, ref, invoice),
                  icon: const Icon(Icons.chat_outlined),
                  label: const Text('Kirim WA'),
                ),
              ),
              if (invoice.customerPhone.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('Isi nomor HP pelanggan dulu untuk kirim WA.',
                      style: TextStyle(fontSize: 12, color: AppColors.slate600)),
                ),
              const SizedBox(height: 10),
              SizedBox(
                height: 50,
                child: OutlinedButton.icon(
                  key: const Key('print-receipt'),
                  // `layoutPdf` menyelesaikan future-nya tanpa memberi tanda
                  // apa pun bila dialog cetak diblokir browser, sehingga dulu
                  // tombol ini terasa "tidak melakukan apa-apa".
                  onPressed: () => _shareReceipt(context, invoice, payments),
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('Bagikan Struk'),
                ),
              ),
              // Printer thermal 58mm lewat Bluetooth (padanan "Cetak ke Thermal" di web): hanya di Android.
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 50,
                  child: OutlinedButton.icon(
                    key: const Key('print-thermal'),
                    onPressed: () => _printThermal(context, ref, invoice),
                    icon: const Icon(Icons.bluetooth_outlined),
                    label: const Text('Cetak Thermal'),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              SizedBox(
                height: 50,
                child: OutlinedButton.icon(
                  key: const Key('print-invoice'),
                  onPressed: () => _shareInvoice(context, invoice),
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('Cetak Invoice'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 50,
                child: OutlinedButton.icon(
                  key: const Key('print-delivery-note'),
                  onPressed: () => _shareDeliveryNote(context, invoice),
                  icon: const Icon(Icons.local_shipping_outlined),
                  label: const Text('Cetak Surat Jalan'),
                ),
              ),
            ],
          );
        },
      )),
    );
  }
}

/// Konfirmasi lalu kirim tautan struk ke WhatsApp pelanggan (padanan dialog "Kirim Struk lewat WhatsApp" di web).
Future<void> _sendWhatsapp(BuildContext context, WidgetRef ref, Invoice invoice) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Kirim Struk lewat WhatsApp'),
      content: Text('Pesan berisi tautan untuk melihat struk ${invoice.number} akan dikirim ke ${invoice.customerPhone}.'),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Batal')),
        FilledButton(key: const Key('send-wa-confirm'), onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Kirim')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(sendInvoiceWhatsappProvider)(invoice.id);
    messenger.showSnackBar(const SnackBar(content: Text('Struk terkirim lewat WhatsApp.')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(errorMessage(e)), backgroundColor: AppColors.danger));
  }
}

/// Buka dialog cetak/simpan struk, dengan umpan balik yang jelas.
///
/// Di web, `Printing.layoutPdf` menyelesaikan future-nya sama saja baik dialog
/// cetak terbuka maupun diblokir popup-blocker. Sukses ditandai snackbar
/// singkat agar pengguna tahu tombolnya memang bekerja; kegagalan memunculkan
/// pesan, bukan diam.
Future<void> _shareReceipt(
  BuildContext context,
  Invoice invoice,
  List<ManualPayment> payments,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await Printing.layoutPdf(
      onLayout: (_) => buildReceiptPdf(invoice, payments),
      name: 'Struk-${invoice.number}',
    );
    messenger.showSnackBar(
      SnackBar(content: Text('Struk ${invoice.number} disiapkan.')),
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(
      content: Text('Gagal menyiapkan struk: ${errorMessage(e)}'),
      backgroundColor: AppColors.danger,
    ));
  }
}

/// Cetak struk langsung ke printer thermal 58mm lewat Bluetooth.
Future<void> _printThermal(BuildContext context, WidgetRef ref, Invoice invoice) async {
  final messenger = ScaffoldMessenger.of(context);
  final address = ref.read(membersStreamProvider).valueOrNull?.where((m) => m.id == invoice.memberId).firstOrNull?.address;
  try {
    await printThermal(context, buildReceiptBytes(ReceiptEscPos.fromInvoice(invoice, address: address)));
    messenger.showSnackBar(const SnackBar(content: Text('Struk dikirim ke printer.')));
  } on ThermalPrintException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message), backgroundColor: AppColors.danger));
  } catch (e) {
    messenger.showSnackBar(SnackBar(
      content: Text('Gagal mencetak ke printer thermal: ${errorMessage(e)}'),
      backgroundColor: AppColors.danger,
    ));
  }
}

/// Buka dialog cetak/simpan Invoice A4 (pola sama dengan [_shareReceipt]).
Future<void> _shareInvoice(BuildContext context, Invoice invoice) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await Printing.layoutPdf(
      onLayout: (_) => buildInvoicePdf(invoice),
      name: 'Invoice-${invoice.number}',
    );
    messenger.showSnackBar(
      SnackBar(content: Text('Invoice ${invoice.number} disiapkan.')),
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(
      content: Text('Gagal menyiapkan invoice: ${errorMessage(e)}'),
      backgroundColor: AppColors.danger,
    ));
  }
}

/// Buka dialog cetak/simpan Surat Jalan (pola sama dengan [_shareReceipt]).
Future<void> _shareDeliveryNote(BuildContext context, Invoice invoice) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await Printing.layoutPdf(
      onLayout: (_) => buildDeliveryNotePdf(invoice),
      name: 'Surat-Jalan-${invoice.number}',
    );
    messenger.showSnackBar(
      SnackBar(content: Text('Surat Jalan ${invoice.number} disiapkan.')),
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(
      content: Text('Gagal menyiapkan surat jalan: ${errorMessage(e)}'),
      backgroundColor: AppColors.danger,
    ));
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.invoice});

  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    invoice.number,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                StatusBadge(
                  label: invoice.status.label,
                  color: statusColor(invoice.status),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(invoice.customerName,
                style: const TextStyle(
                    fontWeight: FontWeight.w500, color: AppColors.slate700)),
            if (invoice.customerPhone.isNotEmpty) Text(invoice.customerPhone),
            if (invoice.createdAt != null)
              Text(
                _formatDate(invoice.createdAt!),
                style: const TextStyle(
                    fontSize: 12, color: AppColors.textSecondary),
              ),
          ],
        ),
      ),
    );
  }
}

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.invoice});

  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Item', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            for (final item in invoice.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.name),
                          Text(
                            '${_trimZero(item.qty)} ${item.unit} × ${formatRupiah(item.unitPrice)}',
                            style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    Text(formatRupiah(item.lineTotal)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({required this.invoice});

  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _row('Subtotal', formatRupiah(invoice.subtotal)),
            if (invoice.discount > 0)
              _row('Diskon', '- ${formatRupiah(invoice.discount)}'),
            if (invoice.taxAmount > 0)
              _row('Pajak (${_trimZero(invoice.taxPercent)}%)',
                  formatRupiah(invoice.taxAmount)),
            if (invoice.transportFee > 0)
              _row('Transport', formatRupiah(invoice.transportFee)),
            const Divider(),
            _row('Total', formatRupiah(invoice.grandTotal), bold: true),
            _row('Dibayar', formatRupiah(invoice.totalPaid)),
            _row('Sisa', formatRupiah(invoice.sisa), bold: true),
          ],
        ),
      ),
    );
  }
}

class _PaymentsCard extends StatelessWidget {
  const _PaymentsCard({required this.payments});

  final List<ManualPayment> payments;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Pembayaran',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            if (payments.isEmpty)
              const Text('Belum ada pembayaran.',
                  style: TextStyle(color: AppColors.textSecondary))
            else
              for (final p in payments)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.change > 0
                                ? '${p.method.label} (diterima)'
                                : p.method.label),
                            if (p.change > 0)
                              Text(
                                'Kembalian ${formatRupiah(p.change)}',
                                style: const TextStyle(
                                    fontSize: 12, color: AppColors.success),
                              ),
                            if (p.createdAt != null)
                              Text(
                                _formatDate(p.createdAt!),
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary),
                              ),
                          ],
                        ),
                      ),
                      Text(formatRupiah(p.change > 0 ? p.cashReceived! : p.amount)),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

Widget _row(String label, String value, {bool bold = false}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: bold ? AppColors.slate900 : AppColors.slate500,
            fontWeight: bold ? FontWeight.bold : FontWeight.w500,
            fontSize: bold ? 15 : 14,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: bold ? AppColors.teal700 : AppColors.slate900,
            fontWeight: bold ? FontWeight.bold : FontWeight.w600,
            fontSize: bold ? 15 : 14,
          ),
        ),
      ],
    ),
  );
}

String _formatDate(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}-${two(d.month)}-${d.year} ${two(d.hour)}:${two(d.minute)}';
}

String _trimZero(num v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();
