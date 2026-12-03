import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';
import '../appointments/appointment_form.dart';
import '../appointments/appointment_widgets.dart';

final _followUpCountsProvider = FutureProvider.autoDispose<(int, int)>((ref) async {
  final all = await ref.watch(patientsProvider(const PatientFilter()).future);
  return (all.where((p) => p.missedWithoutRebook).length, all.where((p) => p.hasNoUpcoming).length);
});

final _todayReceiptsProvider = FutureProvider.autoDispose<(int, int)>((ref) async {
  final t = Baghdad.today();
  final list = await ref.watch(paymentsInRangeProvider(PaymentsQuery(t, t)).future);
  final active = list.where((p) => !p.isCancelled);
  return (active.length, active.fold<int>(0, (s, p) => s + p.amount));
});

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  String _greeting() {
    final h = Baghdad.now().hour;
    return h < 12 ? 'صباح الخير' : 'مساء الخير';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final profile = ref.watch(currentProfileProvider).value!;
    final today = ref.watch(todayAppointmentsProvider);
    final follow = ref.watch(_followUpCountsProvider);
    final overdue = ref.watch(overduePatientsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            if (MediaQuery.sizeOf(context).width < 900) ...[
              Image.asset('assets/images/logo.png', width: 34, height: 34),
              const SizedBox(width: 10),
            ],
            const Text('الرئيسية'),
          ],
        ),
        actions: const [SearchAction()],
      ),
      floatingActionButton: profile.canManageAppointments
          ? FloatingActionButton.extended(
              onPressed: () => showAppointmentForm(context),
              icon: const Icon(Icons.add),
              label: const Text('موعد جديد'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(appointmentsInRangeProvider);
          ref.invalidate(patientsProvider);
          ref.invalidate(overduePatientsProvider);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            PageBody(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _WelcomeBanner(
                    greeting: '${_greeting()}، ${profile.fullName}',
                    subtitle: '${Fmt.dateLong(Baghdad.today())} · ${profile.role.label}',
                  ),
                  const SizedBox(height: 16),
                  ResponsiveGrid(
                    minItemWidth: 160,
                    children: [
                      StatTile(
                        label: 'مواعيد اليوم',
                        value:
                            today.whenOrNull(
                              data: (l) => '${l.where((a) => a.status != AppointmentStatus.cancelled).length}',
                            ) ??
                            '…',
                        icon: Icons.event_note,
                        onTap: () => context.go('/appointments'),
                      ),
                      StatTile(
                        label: 'حضروا اليوم',
                        value:
                            today.whenOrNull(
                              data: (l) => '${l.where((a) => a.status == AppointmentStatus.attended).length}',
                            ) ??
                            '…',
                        icon: Icons.how_to_reg,
                        color: AppColors.success,
                      ),
                      StatTile(
                        label: 'أقساط متأخرة',
                        value: overdue.whenOrNull(data: (l) => '${l.length} مريض') ?? '…',
                        icon: Icons.warning_amber_rounded,
                        color: AppColors.danger,
                        onTap: () => context.go('/payments'),
                      ),
                      if (profile.canViewFinancialTotals)
                        Consumer(
                          builder: (context, ref, _) {
                            final r = ref.watch(_todayReceiptsProvider);
                            return StatTile(
                              label: 'مقبوضات اليوم',
                              value: r.whenOrNull(data: (v) => Fmt.iqd(v.$2)) ?? '…',
                              icon: Icons.payments_outlined,
                              color: AppColors.goldDeep,
                              onTap: () => context.go('/payments'),
                            );
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SectionCard(
                    title: 'مواعيد اليوم',
                    icon: Icons.today,
                    trailing: TextButton(onPressed: () => context.go('/appointments'), child: const Text('كل المواعيد')),
                    child: today.when(
                      loading: () => const LoadingView(),
                      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(appointmentsInRangeProvider)),
                      data: (list) {
                        final visible = list.where((a) => a.status != AppointmentStatus.cancelled).toList();
                        if (visible.isEmpty) {
                          return const EmptyState(message: 'لا توجد مواعيد اليوم', icon: Icons.event_available);
                        }
                        return Column(
                          children: [
                            for (final a in visible)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: AppointmentTile(appt: a),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                  SectionCard(
                    title: 'متابعة المرضى',
                    icon: Icons.person_search_outlined,
                    child: follow.when(
                      loading: () => const LoadingView(),
                      error: (e, _) => ErrorView(error: e),
                      data: (c) => Column(
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const CircleAvatar(
                              backgroundColor: Color(0x22B7791F),
                              child: Icon(Icons.event_busy, color: AppColors.warning),
                            ),
                            title: const Text('فاتهم موعدهم ولم يحجزوا مجدداً'),
                            trailing: Text('${c.$1}', style: t.textTheme.titleMedium),
                            onTap: () => context.go('/patients?follow=missed'),
                          ),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const CircleAvatar(
                              backgroundColor: Color(0x220E7490),
                              child: Icon(Icons.event_repeat, color: AppColors.info),
                            ),
                            title: const Text('بدون موعد قادم'),
                            trailing: Text('${c.$2}', style: t.textTheme.titleMedium),
                            onTap: () => context.go('/patients?follow=no_upcoming'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// لافتة ترحيب بهوية الشعار (فحمي متدرج + ذهبي) مع الشعار كعلامة مائية
class _WelcomeBanner extends StatelessWidget {
  const _WelcomeBanner({required this.greeting, required this.subtitle});
  final String greeting;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.centerStart,
            end: AlignmentDirectional.centerEnd,
            colors: [AppColors.charcoal, AppColors.charcoalDeep],
          ),
        ),
        child: Stack(
          children: [
            PositionedDirectional(
              end: -28,
              top: -28,
              bottom: -28,
              child: Opacity(
                opacity: 0.16,
                child: Image.asset('assets/images/logo.png', width: 170, fit: BoxFit.contain),
              ),
            ),
            PositionedDirectional(start: 0, top: 0, bottom: 0, child: Container(width: 4, color: AppColors.gold)),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(22, 20, 120, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(greeting, style: t.textTheme.headlineSmall?.copyWith(color: AppColors.goldBright, fontSize: 22)),
                  const SizedBox(height: 6),
                  Text(subtitle, style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 14)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
