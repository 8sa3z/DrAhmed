import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/admin/audit_screen.dart';
import '../features/admin/users_screen.dart';
import '../features/appointments/appointments_screen.dart';
import '../features/auth/login_screen.dart';
import '../features/backup/backup_screen.dart';
import '../features/finance/finance_screen.dart';
import '../features/clinical/session_editor_screen.dart';
import '../features/home/home_screen.dart';
import '../features/reminders/reminders_screen.dart';
import '../features/inventory/inventory_screen.dart';
import '../features/patients/patient_detail_screen.dart';
import '../features/portal/portal_screen.dart';
import '../features/patients/patient_form_screen.dart';
import '../features/patients/patients_screen.dart';
import '../features/payments/payments_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/stats/stats_screen.dart';
import '../features/home/mottos.dart';
import '../features/settings/stages_screen.dart';
import '../features/treatment/treatment.dart';
import '../models/models.dart';
import '../widgets/app_shell.dart';
import 'providers.dart';

/// يربط حالة الدخول وملف الموظف بالتوجيه
class _RouterRefresh extends ChangeNotifier {
  _RouterRefresh(Ref ref) {
    ref.listen(sessionProvider, (_, _) => notifyListeners());
    ref.listen(currentProfileProvider, (_, _) => notifyListeners());
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh(ref);
  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final session = ref.read(sessionProvider);
      final loc = state.matchedLocation;
      // رابط المريض العام: يفتح بدون تسجيل دخول
      if (loc.startsWith('/p/')) return null;
      final atLogin = loc == '/login';
      if (session == null) return atLogin ? null : '/login';
      final profileAsync = ref.read(currentProfileProvider);
      // أثناء التحميل أو عند خطأ شبكة: نبقى بالمكان الحالي (الواجهة تعرض التحميل أو زر إعادة المحاولة)
      if (profileAsync.isLoading || profileAsync.hasError) return null;
      final profile = profileAsync.value;
      if (profile == null) return atLogin ? null : '/login';
      if (atLogin) return '/';
      // الصفحات الخاصة بالطبيب
      if (loc.startsWith('/admin') && profile.role != StaffRole.doctor) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: '/p/:token',
        builder: (_, s) => PortalScreen(token: s.pathParameters['token']!),
      ),
      ShellRoute(
        builder: (context, state, child) => AppShell(location: state.matchedLocation, child: child),
        routes: [
          GoRoute(
            path: '/',
            pageBuilder: (_, _) => const NoTransitionPage(child: HomeScreen()),
          ),
          GoRoute(
            path: '/patients',
            pageBuilder: (_, s) => NoTransitionPage(
              child: PatientsScreen(key: ValueKey(s.uri.query), initialFollow: s.uri.queryParameters['follow']),
            ),
            routes: [
              GoRoute(path: 'new', builder: (_, _) => const PatientFormScreen()),
              GoRoute(
                path: ':id',
                builder: (_, s) => PatientDetailScreen(
                  key: ValueKey(s.uri.toString()),
                  patientId: s.pathParameters['id']!,
                  initialTab: int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0,
                ),
                routes: [
                  GoRoute(
                    path: 'edit',
                    builder: (_, s) => PatientFormScreen(patientId: s.pathParameters['id']),
                  ),
                  GoRoute(
                    path: 'sessions/new',
                    redirect: (_, _) => _clinicalOnly(ref),
                    builder: (_, s) => SessionEditorScreen(patientId: s.pathParameters['id']!),
                  ),
                  GoRoute(
                    path: 'sessions/:sid',
                    redirect: (_, _) => _clinicalOnly(ref),
                    builder: (_, s) =>
                        SessionEditorScreen(patientId: s.pathParameters['id']!, sessionId: s.pathParameters['sid']),
                  ),
                ],
              ),
            ],
          ),
          GoRoute(
            path: '/appointments',
            pageBuilder: (_, _) => const NoTransitionPage(child: AppointmentsScreen()),
          ),
          GoRoute(
            path: '/payments',
            pageBuilder: (_, _) => const NoTransitionPage(child: PaymentsScreen()),
          ),
          GoRoute(
            path: '/finance',
            redirect: (_, _) => _roleOnly(ref, {StaffRole.doctor}),
            pageBuilder: (_, s) => NoTransitionPage(
              child: FinanceScreen(
                key: ValueKey(s.uri.query),
                initialTab: int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0,
              ),
            ),
          ),
          GoRoute(
            path: '/expenses',
            redirect: (_, _) => _roleOnly(ref, {StaffRole.secretary}),
            pageBuilder: (_, _) => const NoTransitionPage(child: SecretaryExpensesScreen()),
          ),
          GoRoute(
            path: '/inventory',
            redirect: (_, _) => _roleOnly(ref, {StaffRole.doctor, StaffRole.assistant}),
            pageBuilder: (_, s) => NoTransitionPage(
              child: InventoryScreen(
                key: ValueKey(s.uri.query),
                initialTab: int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0,
              ),
            ),
            routes: [
              GoRoute(
                path: 'items/:id',
                builder: (_, s) => InventoryItemScreen(itemId: s.pathParameters['id']!),
              ),
            ],
          ),
          GoRoute(
            path: '/reminders',
            redirect: (_, _) => _roleOnly(ref, {StaffRole.doctor, StaffRole.secretary}),
            pageBuilder: (_, s) => NoTransitionPage(
              child: RemindersScreen(
                key: ValueKey(s.uri.query),
                initialTab: int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0,
              ),
            ),
          ),
          GoRoute(
            path: '/backup',
            redirect: (_, _) => _roleOnly(ref, {StaffRole.doctor}),
            pageBuilder: (_, _) => const NoTransitionPage(child: BackupScreen()),
          ),
          GoRoute(
            path: '/stats',
            redirect: (_, _) => _roleOnly(ref, {StaffRole.doctor}),
            pageBuilder: (_, _) => const NoTransitionPage(child: StatsScreen()),
          ),
          GoRoute(
            path: '/admin/users',
            pageBuilder: (_, _) => const NoTransitionPage(child: UsersScreen()),
          ),
          GoRoute(
            path: '/admin/audit',
            pageBuilder: (_, _) => const NoTransitionPage(child: AuditScreen()),
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (_, _) => const NoTransitionPage(child: SettingsScreen()),
            routes: [
              GoRoute(
                path: 'stages',
                redirect: (_, _) => _roleOnly(ref, {StaffRole.doctor}),
                builder: (_, _) => const StagesScreen(),
              ),
              GoRoute(
                path: 'mottos',
                redirect: (_, _) => _roleOnly(ref, {StaffRole.doctor}),
                builder: (_, _) => const MottosScreen(),
              ),
              GoRoute(
                path: 'prices',
                redirect: (_, _) => _roleOnly(ref, {StaffRole.doctor}),
                builder: (_, _) => const PriceListScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});

/// شاشة تسجيل الجلسات للطبيب والمساعد فقط
String? _clinicalOnly(Ref ref) {
  final p = ref.read(currentProfileProvider).value;
  if (p == null) return null;
  return (p.role == StaffRole.doctor || p.role == StaffRole.assistant) ? null : '/';
}

/// صفحة لأدوار محددة؛ أثناء تحميل الملف لا نعيد التوجيه (التوجيه العام يتكفل بالدخول)
String? _roleOnly(Ref ref, Set<StaffRole> roles) {
  final p = ref.read(currentProfileProvider).value;
  if (p == null) return null;
  return roles.contains(p.role) ? null : '/';
}
