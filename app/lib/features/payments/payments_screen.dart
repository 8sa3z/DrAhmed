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
import 'patient_billing_tab.dart';

class PaymentsScreen extends ConsumerStatefulWidget {
  const PaymentsScreen({super.key});
  @override
  ConsumerState<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends ConsumerState<PaymentsScreen> {
  String _period = 'today';
  DateTimeRange? _custom;

  PaymentsQuery get _query {
    final t = Baghdad.today();
    return switch (_period) {
      'today' => PaymentsQuery(t, t),
      'week' => PaymentsQuery(Baghdad.startOfWeek(t), t),
      'month' => PaymentsQuery(DateTime.utc(t.year, t.month, 1), t),
      _ =>
        _custom == null
            ? PaymentsQuery(t, t)
            : PaymentsQuery(
                DateTime.utc(_custom!.start.year, _custom!.start.month, _custom!.start.day),
                DateTime.utc(_custom!.end.year, _custom!.end.month, _custom!.end.day),
              ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider).value!;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الدفعات'),
          actions: const [SearchAction()],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'الدفعات المسجلة'),
              Tab(text: 'الأقساط المتأخرة'),
            ],
          ),
        ),
        body: TabBarView(children: [_paymentsList(context, profile), const _OverdueList()]),
      ),
    );
  }

  Widget _paymentsList(BuildContext context, Profile profile) {
    final t = Theme.of(context);
    final q = _query;
    final async = ref.watch(paymentsInRangeProvider(q));
    return PageBody(
      child: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              children: [
                for (final e in const {'today': 'اليوم', 'week': 'هذا الأسبوع', 'month': 'هذا الشهر'}.entries) ...[
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _period == e.key,
                    onSelected: (_) => setState(() => _period = e.key),
                  ),
                  const SizedBox(width: 8),
                ],
                ChoiceChip(
                  avatar: const Icon(Icons.date_range, size: 18),
                  label: Text(
                    _period == 'custom' && _custom != null
                        ? '${Fmt.dateNumeric(_custom!.start)} – ${Fmt.dateNumeric(_custom!.end)}'
                        : 'فترة مخصصة',
                  ),
                  selected: _period == 'custom',
                  onSelected: (_) async {
                    final r = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: Baghdad.today(),
                      initialDateRange: _custom,
                    );
                    if (r != null) {
                      setState(() {
                        _custom = r;
                        _period = 'custom';
                      });
                    }
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: async.when(
              loading: () => const LoadingView(),
              error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(paymentsInRangeProvider(q))),
              data: (list) {
                final active = list.where((p) => !p.isCancelled).toList();
                final byMethod = <PaymentMethod, int>{};
                for (final p in active) {
                  byMethod[p.method] = (byMethod[p.method] ?? 0) + p.amount;
                }
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(paymentsInRangeProvider(q)),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                    children: [
                      // المجاميع للطبيب فقط
                      if (profile.canViewFinancialTotals) ...[
                        ResponsiveGrid(
                          minItemWidth: 170,
                          children: [
                            StatTile(
                              label: 'إجمالي المقبوضات',
                              value: Fmt.iqd(active.fold(0, (s, p) => s + p.amount)),
                              icon: Icons.payments_outlined,
                              color: AppColors.goldDeep,
                            ),
                            for (final m in PaymentMethod.values)
                              if (byMethod[m] != null)
                                StatTile(
                                  label: m.label,
                                  value: Fmt.iqd(byMethod[m]!),
                                  icon: m.icon,
                                  color: AppColors.info,
                                ),
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],
                      Text(
                        '${active.length} دفعة${list.length != active.length ? ' + ${list.length - active.length} ملغاة' : ''}',
                        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
                      ),
                      const SizedBox(height: 6),
                      if (list.isEmpty)
                        const EmptyState(message: 'لا توجد دفعات في هذه الفترة', icon: Icons.receipt_long_outlined)
                      else
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            child: Column(
                              children: [
                                for (var i = 0; i < list.length; i++) ...[
                                  if (i > 0) const Divider(height: 1),
                                  PaymentTile(
                                    payment: list[i],
                                    onTapPatient: () => context.push('/patients/${list[i].patientId}?tab=4'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _OverdueList extends ConsumerWidget {
  const _OverdueList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final profile = ref.watch(currentProfileProvider).value!;
    final async = ref.watch(overduePatientsProvider);
    return async.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(overduePatientsProvider)),
      data: (list) {
        if (list.isEmpty) {
          return const EmptyState(message: 'لا يوجد مرضى متأخرون عن الدفع', icon: Icons.verified_outlined);
        }
        final total = list.fold<int>(0, (s, p) => s + p.overdueAmount);
        return PageBody(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (profile.canViewFinancialTotals) ...[
                StatTile(
                  label: 'إجمالي المبالغ المتأخرة',
                  value: Fmt.iqd(total),
                  icon: Icons.warning_amber_rounded,
                  color: AppColors.danger,
                ),
                const SizedBox(height: 12),
              ],
              for (final p in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      onTap: () => context.push('/patients/${p.id}?tab=4'),
                      leading: const CircleAvatar(
                        backgroundColor: Color(0x1FC0392B),
                        foregroundColor: AppColors.danger,
                        child: Icon(Icons.schedule),
                      ),
                      title: Text(p.fullName),
                      subtitle: Text(
                        '${p.overdueCount} ${p.overdueCount == 1 ? 'قسط متأخر' : 'أقساط متأخرة'} · المتأخر ${Fmt.iqd(p.overdueAmount)}${!profile.isAssistant ? ' · المتبقي ${Fmt.iqd(p.remaining)}' : ''}',
                      ),
                      trailing: profile.canSendWhatsApp
                          ? IconButton(
                              tooltip: 'تذكير بالواتساب',
                              icon: Icon(Icons.chat_outlined, color: t.colorScheme.primary),
                              onPressed: () => openWhatsApp(
                                p.phone,
                                'مرحباً ${p.fullName}، نود تذكيركم بوجود قسط مستحق بمبلغ ${Fmt.iqd(p.overdueAmount)} لعيادة الدكتور أحمد شيخو لطب الأسنان. شكراً لكم.',
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
