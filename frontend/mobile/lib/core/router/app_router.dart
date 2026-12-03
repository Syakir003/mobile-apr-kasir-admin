import '../api/api_client.dart';
import '../auth/session_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/models/ac_unit.dart';
import '../../data/models/app_user.dart';
import '../../data/models/installation_package.dart';
import '../../data/models/managed_user.dart';
import '../../data/models/member.dart';
import '../../data/models/product.dart';
import '../../data/models/service_item.dart';
import '../../data/models/sparepart.dart';
import '../../data/repositories/auth_repository.dart';
import '../../features/audit/audit_log_screen.dart';
import '../../features/auth/login_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/jobs/job_detail_screen.dart';
import '../../features/jobs/job_history_screen.dart';
import '../../features/jobs/job_list_pdf.dart' show PrintStatus;
import '../../features/jobs/job_list_print_screen.dart';
import '../../features/jobs/job_list_screen.dart';
import '../../features/jobs/material_requests_admin_screen.dart';
import '../../features/reminders/reminder_schedule_screen.dart';
import '../../features/members/legacy_import_screen.dart';
import '../../features/members/unit_corrections_screen.dart';
import '../../features/members/unit_labels_screen.dart';
import '../../features/jobs/service_order_create_screen.dart';
import '../../features/reports/laporan_rinci_screen.dart';
import '../../features/reports/laporan_screen.dart';
import '../../features/keluar_gudang/keluar_gudang_screen.dart';
import '../../features/stock/stock_adjust_screen.dart';
import '../../features/stock/stock_detail_screen.dart';
import '../../features/stock/stock_opname_screen.dart';
import '../../features/reports/stock_report_screen.dart';
import '../../features/stock/stock_providers.dart' show StockRow;
import '../../features/stock/stok_screen.dart';
import '../../features/stock/receive_screen.dart';
import '../../features/master/package/package_form_screen.dart';
import '../../features/master/package/package_list_screen.dart';
import '../../features/master/product/detail/product_detail_screen.dart';
import '../../features/master/product/product_form_screen.dart';
import '../../features/master/product/product_list_screen.dart';
import '../../features/master/service/service_form_screen.dart';
import '../../features/master/service/service_list_screen.dart';
import '../../features/master/sparepart/sparepart_form_screen.dart';
import '../../features/master/sparepart/sparepart_list_screen.dart';
import '../../features/members/member_detail_screen.dart';
import '../../features/members/member_form_screen.dart';
import '../../features/members/member_list_screen.dart';
import '../../features/members/unit_form_screen.dart';
import '../../features/members/unit_history_screen.dart';
import '../../features/notifications/notifications_screen.dart';
import '../../features/pos/checkout_screen.dart';
import '../../features/reminders/reminder_settings_screen.dart';
import '../../features/reminders/reminder_template_screen.dart';
import '../../features/reminders/wa_history_screen.dart';
import '../../features/reminders/wa_outbox_screen.dart';
import '../../features/undian/undian_detail_screen.dart';
import '../../features/undian/undian_form_screen.dart';
import '../../features/undian/undian_list_screen.dart';
import '../../features/vouchers/voucher_form_screen.dart';
import '../../features/vouchers/voucher_list_screen.dart';
import '../../features/pos/pos_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/scan/scan_screen.dart';
import '../../features/transactions/invoice_detail_screen.dart';
import '../../features/transactions/invoice_list_screen.dart';
import '../../features/users/user_form_screen.dart';
import '../../features/users/user_list_screen.dart';
import '../widgets/adaptive_scaffold.dart';
import 'redirect.dart';

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => NestAuthRepository(const ApiClient(), SessionStore.instance),
);

final currentUserProvider = StreamProvider<AppUser?>(
  (ref) => ref.watch(authRepositoryProvider).watchCurrentUser(),
);

/// Lepas fokus kolom isian tiap ada layar, panel, atau dialog baru. Tanpa ini,
/// saat panel ditutup (mis. sesudah scan/kamera) Flutter mengembalikan fokus ke
/// kolom yang tadi diisi lalu menggulir halaman ke kolom itu.
class UnfocusOnPush extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      FocusManager.instance.primaryFocus?.unfocus();
}

/// go_router memakai ulang layar untuk pola rute yang sama (mis. /jobs/:id),
/// termasuk isi kolomnya. Kunci per alamat membuat tiap data punya layar sendiri.
Widget _perItem(GoRouterState state, Widget child) =>
    KeyedSubtree(key: ValueKey(state.matchedLocation), child: child);

/// Router dibuat sekali; perubahan auth state disebarkan lewat [refreshListenable]
/// (ValueNotifier) sehingga GoRouter tidak dibangun ulang dan navigation stack
/// tetap utuh saat token refresh atau login/logout.
final appRouterProvider = Provider<GoRouter>((ref) {
  final notifier = ValueNotifier<AsyncValue<AppUser?>>(const AsyncValue.loading());
  ref.onDispose(notifier.dispose);
  ref.listen<AsyncValue<AppUser?>>(
    currentUserProvider,
    (_, next) => notifier.value = next,
    fireImmediately: true,
  );

  return GoRouter(
    initialLocation: '/',
    observers: [UnfocusOnPush()],
    refreshListenable: notifier,
    redirect: (context, state) =>
        computeRedirectFromAsync(notifier.value, state.matchedLocation),
    routes: [
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      ShellRoute(
        observers: [UnfocusOnPush()],
        builder: (_, __, child) => AdaptiveScaffold(child: child),
        routes: [
          GoRoute(path: '/', builder: (_, __) => const DashboardScreen()),
          GoRoute(
            path: '/pos',
            builder: (_, __) => const PosScreen(),
            routes: [
              GoRoute(
                path: 'checkout',
                builder: (_, __) => const CheckoutScreen(),
              ),
            ],
          ),
          GoRoute(
            path: '/transactions',
            builder: (_, __) => const InvoiceListScreen(),
            routes: [
              GoRoute(
                path: ':id',
                builder: (_, state) => _perItem(state, InvoiceDetailScreen(
                  invoiceId: state.pathParameters['id']!,
                )),
              ),
            ],
          ),
          GoRoute(
            path: '/products',
            builder: (_, __) => const ProductListScreen(),
            routes: [
              GoRoute(
                path: 'new',
                builder: (_, __) => const ProductFormScreen(),
              ),
              GoRoute(
                path: ':id/edit',
                builder: (_, state) => _perItem(state, ProductFormScreen(initial: state.extra as Product?)),
              ),
              // Halaman detail Produk AC (Langkah 2): batch, unit, barang masuk, modal, label.
              GoRoute(
                path: ':id',
                builder: (_, state) {
                  final id = state.pathParameters['id']!;
                  return ProductDetailScreen(key: ValueKey(id), productId: id);
                },
              ),
            ],
          ),
          GoRoute(
            path: '/spareparts',
            builder: (_, __) => const SparepartListScreen(),
            routes: [
              GoRoute(
                path: 'new',
                builder: (_, __) => const SparepartFormScreen(),
              ),
              GoRoute(
                path: ':id/edit',
                builder: (_, state) => _perItem(state, SparepartFormScreen(initial: state.extra as Sparepart?)),
              ),
            ],
          ),
          GoRoute(
            path: '/services',
            builder: (_, __) => const ServiceListScreen(),
            routes: [
              GoRoute(
                path: 'new',
                builder: (_, __) => const ServiceFormScreen(),
              ),
              GoRoute(
                path: ':id/edit',
                builder: (_, state) => _perItem(state, ServiceFormScreen(initial: state.extra as ServiceItem?)),
              ),
            ],
          ),
          GoRoute(
            path: '/packages',
            builder: (_, __) => const PackageListScreen(),
            routes: [
              GoRoute(
                path: 'new',
                builder: (_, __) => const PackageFormScreen(),
              ),
              GoRoute(
                path: ':id/edit',
                builder: (_, state) => _perItem(state, PackageFormScreen(
                  initial: state.extra as InstallationPackage?,
                )),
              ),
            ],
          ),
          GoRoute(
            path: '/members',
            builder: (_, __) => const MemberListScreen(),
            routes: [
              GoRoute(
                path: 'new',
                builder: (_, __) => const MemberFormScreen(),
              ),
              GoRoute(
                path: ':id',
                builder: (_, state) => _perItem(state, MemberDetailScreen(
                  memberId: state.pathParameters['id']!,
                  initial: state.extra as Member?,
                )),
                routes: [
                  GoRoute(
                    path: 'edit',
                    builder: (_, state) => _perItem(state,
                        MemberFormScreen(initial: state.extra as Member?)),
                  ),
                  GoRoute(
                    path: 'units/new',
                    builder: (_, state) => _perItem(state, UnitFormScreen(
                      memberId: state.pathParameters['id']!,
                    )),
                  ),
                  GoRoute(
                    path: 'units/:unitId/edit',
                    builder: (_, state) => _perItem(state, UnitFormScreen(
                      memberId: state.pathParameters['id']!,
                      initial: state.extra as AcUnit?,
                    )),
                  ),
                ],
              ),
            ],
          ),
          // Riwayat service per unit AC. Sengaja di luar '/members' (yang
          // admin-only) supaya teknisi bisa melihat riwayat unit yang
          // dikerjakannya lewat detail job / hasil scan.
          GoRoute(
            path: '/units/:unitId/history',
            builder: (_, state) => _perItem(state, UnitHistoryScreen(
              unitId: state.pathParameters['unitId']!,
              initial: state.extra as AcUnit?,
            )),
          ),
          GoRoute(
            path: '/jobs',
            builder: (_, __) => const JobListScreen(),
            routes: [
              // Statis: WAJIB sebelum ':id'. Nilai awal filter dibawa dari layar daftar lewat query.
              GoRoute(
                path: 'print-list',
                builder: (_, state) {
                  final q = state.uri.queryParameters;
                  return JobListPrintScreen(
                    initialFrom: q['from'] ?? '',
                    initialTo: q['to'] ?? '',
                    initialStatus: PrintStatus.parse(q['status']),
                    initialQuery: q['q'] ?? '',
                  );
                },
              ),
              GoRoute(
                path: ':id',
                builder: (_, state) => _perItem(state, JobDetailScreen(
                  jobId: state.pathParameters['id']!,
                )),
              ),
            ],
          ),
          GoRoute(path: '/riwayat', builder: (_, __) => const JobHistoryScreen()),
          GoRoute(
            // Tidak ada daftar order (sama dengan web): daftar pekerjaannya ada di Antrian Servis (/jobs).
            path: '/orders',
            redirect: (_, state) => state.uri.path == '/orders' ? '/orders/new' : null,
            routes: [
              GoRoute(
                path: 'new',
                builder: (_, state) {
                  final extra = state.extra;
                  return extra is Map
                      ? ServiceOrderCreateScreen(
                          initialMemberId: extra['memberId'] as String?,
                          initialUnitIds: [for (final id in (extra['unitIds'] as List? ?? const [])) '$id'],
                          initialDueOnly: extra['dueOnly'] == true,
                        )
                      : const ServiceOrderCreateScreen();
                },
              ),
            ],
          ),
          GoRoute(
            path: '/users',
            builder: (_, __) => const UserListScreen(),
            routes: [
              // 'new' harus di atas ':id' — go_router memakai rute pertama
              // yang cocok, dan ':id' juga akan menangkap "new".
              GoRoute(
                path: 'new',
                builder: (_, __) => const UserFormScreen(),
              ),
              GoRoute(
                path: ':id',
                builder: (_, state) => _perItem(state, UserFormScreen(
                  userId: state.pathParameters['id'],
                  initial: state.extra as ManagedUser?,
                )),
              ),
            ],
          ),
          GoRoute(
            path: '/data-lampau',
            builder: (_, __) => const LegacyImportScreen(),
            routes: [GoRoute(path: 'label', builder: (_, __) => const UnitLabelsScreen())],
          ),
          GoRoute(
            path: '/koreksi-unit',
            builder: (_, __) => const UnitCorrectionsScreen(),
          ),
          GoRoute(
            path: '/pengajuan',
            builder: (_, __) => const MaterialRequestsAdminScreen(),
          ),
          GoRoute(
            path: '/audit',
            builder: (_, __) => const AuditLogScreen(),
          ),
          GoRoute(
            path: '/laporan',
            builder: (_, __) => const LaporanScreen(),
            routes: [
              GoRoute(path: 'rinci', builder: (_, __) => const LaporanRinciScreen()),
            ],
          ),
          GoRoute(
            path: '/stok',
            builder: (_, __) => const StokScreen(),
            routes: [
              GoRoute(path: 'terima', builder: (_, __) => const ReceiveScreen()),
              GoRoute(
                path: 'adjust',
                builder: (_, __) => const StockAdjustScreen(),
              ),
              GoRoute(
                path: 'detail',
                builder: (_, state) {
                final row = state.extra;
                return row is StockRow
                    // Kunci per barang: isian Barang Masuk tidak terbawa ke barang lain.
                    ? StockDetailScreen(key: ValueKey(row.id), row: row)
                    : const StokScreen(); // dibuka tanpa barang (mis. refresh browser): kembali ke daftar stok
                },
              ),
              GoRoute(
                path: 'opname',
                builder: (_, state) {
                  final id = state.extra is String ? state.extra as String : null;
                  return StockOpnameScreen(key: ValueKey(id), initialItemId: id);
                },
              ),
              GoRoute(
                path: 'laporan',
                builder: (_, __) => const StockReportScreen(),
              ),
            ],
          ),
          GoRoute(path: '/scan', builder: (_, __) => const ScanScreen()),
          GoRoute(
            path: '/keluar-gudang',
            builder: (_, __) => const KeluarGudangScreen(),
            routes: [
              GoRoute(
                path: ':invoiceId',
                builder: (_, state) => _perItem(state, KeluarGudangDetailScreen(
                  invoiceId: state.pathParameters['invoiceId']!,
                )),
              ),
            ],
          ),
          GoRoute(
            path: '/pengingat',
            builder: (_, __) => const WaOutboxScreen(),
            routes: [
              GoRoute(
                path: 'riwayat',
                builder: (_, __) => const WaHistoryScreen(),
              ),
              GoRoute(
                path: 'jadwal',
                builder: (_, __) => const ReminderScheduleScreen(),
                routes: [
                  GoRoute(
                    path: ':memberId',
                    builder: (_, state) => _perItem(state, MemberScheduleScreen(memberId: state.pathParameters['memberId']!)),
                  ),
                ],
              ),
              GoRoute(
                path: 'pengaturan',
                builder: (_, __) => const ReminderSettingsScreen(),
                routes: [
                  GoRoute(
                    path: 'pesan',
                    builder: (_, __) => const ReminderTemplateScreen(),
                  ),
                ],
              ),
            ],
          ),
          GoRoute(
            path: '/voucher',
            builder: (_, __) => const VoucherListScreen(),
            routes: [
              GoRoute(
                path: 'baru',
                builder: (_, __) => const VoucherFormScreen(),
              ),
            ],
          ),
          GoRoute(
            path: '/undian',
            builder: (_, __) => const UndianListScreen(),
            routes: [
              GoRoute(
                path: 'baru',
                builder: (_, __) => const UndianFormScreen(),
              ),
              GoRoute(
                path: ':id',
                builder: (context, state) => _perItem(state, UndianDetailScreen(
                  undianId: state.pathParameters['id']!,
                )),
              ),
            ],
          ),
          GoRoute(
            path: '/notifications',
            builder: (_, __) => const NotificationsScreen(),
          ),
          GoRoute(
            path: '/profile',
            builder: (_, __) => const ProfileScreen(),
          ),
        ],
      ),
    ],
  );
});

String? computeRedirectFromAsync(
  AsyncValue<AppUser?> userAsync,
  String location,
) {
  return switch (userAsync) {
    AsyncData(:final value) =>
      _r(value, value?.role, false, location),
    AsyncLoading() => _r(null, null, true, location),
    _ => _r(null, null, false, location),
  };
}

String? _r(AppUser? user, UserRole? role, bool loading, String location) =>
    computeRedirect(user: user, role: role, loading: loading, location: location);
