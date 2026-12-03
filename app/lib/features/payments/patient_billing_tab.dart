import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../quotes/quotes.dart';
import 'payment_dialogs.dart';
import 'receipt.dart';

class PatientBillingTab extends ConsumerWidget {
  const PatientBillingTab({super.key, required this.patient});
  final Patient patient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider).value!;
    final async = ref.watch(patientBillingProvider(patient.id));
    return async.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(patientBillingProvider(patient.id))),
      data: (b) => Scaffold(
        floatingActionButton: profile.canRecordPayments && b.canPay
            ? FloatingActionButton.extended(
                heroTag: 'pay-${patient.id}',
                onPressed: () => showRecordPaymentDialog(context, patient, b),
                icon: const Icon(Icons.add_card),
                label: const Text('تسجيل دفعة'),
              )
            : null,
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            PageBody(
              maxWidth: 900,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (profile.isDoctor) ...[QuotesSection(patient: patient), const SizedBox(height: 16)],
                  if (!b.planExists)
                    SectionCard(
                      title: 'خطة الدفع',
                      icon: Icons.request_quote_outlined,
                      child: EmptyState(
                        message: 'لم تُحدد خطة دفع لهذا المريض بعد',
                        icon: Icons.request_quote_outlined,
                        action: profile.canCreatePaymentPlan
                            ? FilledButton.icon(
                                onPressed: () => showPaymentPlanDialog(context, patient, null, 0),
                                icon: const Icon(Icons.add),
                                label: const Text('تحديد خطة الدفع'),
                              )
                            : null,
                      ),
                    )
                  else if (b.limited) ...[
                    _LimitedBilling(billing: b),
                  ] else ...[
                    ResponsiveGrid(
                      minItemWidth: 180,
                      children: [
                        StatTile(label: 'الكلفة الكلية', value: Fmt.iqd(b.total), icon: Icons.request_quote_outlined),
                        StatTile(
                          label: 'المدفوع',
                          value: Fmt.iqd(b.paid),
                          icon: Icons.check_circle_outline,
                          color: AppColors.success,
                        ),
                        StatTile(
                          label: 'المتبقي',
                          value: Fmt.iqd(b.remaining),
                          icon: Icons.hourglass_bottom,
                          color: AppColors.info,
                        ),
                        StatTile(
                          label: 'متأخر',
                          value: Fmt.iqd(b.overdueAmount),
                          icon: Icons.warning_amber_rounded,
                          color: b.overdueAmount > 0 ? AppColors.danger : Colors.grey,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: b.total == 0 ? 0 : b.paid / b.total,
                        minHeight: 8,
                        color: AppColors.success,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SectionCard(
                      title: b.plan!.isFull ? 'خطة الدفع: دفعة واحدة' : 'جدول الأقساط',
                      icon: Icons.calendar_view_month_outlined,
                      trailing: profile.canEditPaymentPlan
                          ? TextButton.icon(
                              onPressed: () => showPaymentPlanDialog(context, patient, b.plan, b.paid),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              label: const Text('تعديل'),
                            )
                          : null,
                      child: _Schedule(billing: b),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SectionCard(
                    title: b.limited ? 'آخر الدفعات' : 'الدفعات المسجلة (${b.payments.length})',
                    icon: Icons.receipt_long_outlined,
                    child: b.payments.isEmpty
                        ? const Padding(padding: EdgeInsets.all(12), child: Text('لا توجد دفعات'))
                        : Column(
                            children: [
                              for (final p in b.payments) PaymentTile(payment: p, billing: b, showPatient: false),
                            ],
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

class _Schedule extends StatelessWidget {
  const _Schedule({required this.billing});
  final PatientBilling billing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final rows = billing.schedule;
    (String, Color) st(InstallmentState s) => switch (s) {
      InstallmentState.paid => ('مدفوع', AppColors.success),
      InstallmentState.partial => ('مدفوع جزئياً', AppColors.warning),
      InstallmentState.overdue => ('متأخر', AppColors.danger),
      InstallmentState.upcoming => ('قادم', AppColors.info),
    };
    return Column(
      children: [
        for (final v in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 92,
                  child: Text(
                    v.installment.seq == 0
                        ? (billing.plan!.isFull ? 'المبلغ الكلي' : 'الدفعة الأولى')
                        : 'القسط ${v.installment.seq}',
                    style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Expanded(child: Text(Fmt.date(v.installment.dueDate), style: t.textTheme.bodySmall)),
                Text(Fmt.iqd(v.installment.amount), style: t.textTheme.bodyMedium),
                const SizedBox(width: 8),
                SizedBox(
                  width: 96,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: StatusChip(label: st(v.state).$1, color: st(v.state).$2, dense: true),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class PaymentTile extends ConsumerWidget {
  const PaymentTile({super.key, required this.payment, this.billing, this.showPatient = true, this.onTapPatient});
  final Payment payment;
  final PatientBilling? billing;
  final bool showPatient;
  final VoidCallback? onTapPatient;

  Future<int> _remaining(WidgetRef ref) => PaymentsRepo.remainingAfterReceipt(payment.id);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final p = payment;
    final profile = ref.watch(currentProfileProvider).value!;
    final cancelled = p.isCancelled;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: CircleAvatar(
        backgroundColor: (cancelled ? AppColors.danger : AppColors.success).withValues(alpha: 0.12),
        foregroundColor: cancelled ? AppColors.danger : AppColors.success,
        child: Icon(cancelled ? Icons.block : p.method.icon, size: 20),
      ),
      title: Row(
        children: [
          Text(
            Fmt.iqd(p.amount),
            style: t.textTheme.titleSmall?.copyWith(decoration: cancelled ? TextDecoration.lineThrough : null),
          ),
          const SizedBox(width: 8),
          if (cancelled) const StatusChip(label: 'ملغاة', color: AppColors.danger, dense: true),
        ],
      ),
      subtitle: Text(
        [
          if (showPatient) p.patientName ?? '',
          'وصل ${p.receiptNo}',
          Fmt.date(p.paidOn),
          p.method.label,
          if (p.receivedByName != null) 'استلم: ${p.receivedByName}',
          if (cancelled) 'السبب: ${p.cancelReason}',
        ].where((s) => s.isNotEmpty).join(' · '),
      ),
      onTap: onTapPatient,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!cancelled)
            IconButton(
              tooltip: 'طباعة الوصل',
              icon: Icon(Icons.print_outlined, color: t.colorScheme.primary),
              onPressed: () async {
                final rem = await _remaining(ref);
                if (context.mounted) await showReceiptActions(context, p, rem);
              },
            ),
          PopupMenuButton<String>(
            tooltip: 'خيارات',
            onSelected: (v) async {
              final rem = await _remaining(ref);
              if (!context.mounted) return;
              switch (v) {
                case 'a5':
                  await ReceiptPrinter.printReceipt(p, rem, ReceiptSize.a5);
                case 'roll':
                  await ReceiptPrinter.printReceipt(p, rem, ReceiptSize.roll80);
                case 'share':
                  await ReceiptPrinter.shareReceipt(p, rem, ReceiptSize.a5);
                case 'amount':
                  await _editAmount(context, p);
                case 'cancel':
                  final reason = await askReason(
                    context,
                    'إلغاء الدفعة ${Fmt.iqd(p.amount)} — وصل ${p.receiptNo}',
                    hint: 'سبب الإلغاء',
                    confirm: 'إلغاء الدفعة',
                  );
                  if (reason != null && context.mounted) {
                    await runAction(
                      context,
                      () => PaymentsRepo.cancel(p.id, reason),
                      success: 'تم إلغاء الدفعة وبقيت في السجل',
                    );
                  }
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'a5',
                child: ListTile(leading: Icon(Icons.print_outlined), title: Text('طباعة A5')),
              ),
              const PopupMenuItem(
                value: 'roll',
                child: ListTile(leading: Icon(Icons.receipt_outlined), title: Text('طباعة حرارية 80mm')),
              ),
              const PopupMenuItem(
                value: 'share',
                child: ListTile(leading: Icon(Icons.share_outlined), title: Text('مشاركة PDF')),
              ),
              if (profile.isDoctor && !cancelled)
                const PopupMenuItem(
                  value: 'amount',
                  child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('تصحيح المبلغ')),
                ),
              if (profile.canCancelPayments && !cancelled)
                const PopupMenuItem(
                  value: 'cancel',
                  child: ListTile(
                    leading: Icon(Icons.block, color: AppColors.danger),
                    title: Text('إلغاء الدفعة'),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// تصحيح مبلغ دفعة انكتب غلط (الطبيب فقط)
Future<void> _editAmount(BuildContext context, Payment p) async {
  final amount = TextEditingController();
  final reason = TextEditingController();
  final result = await showDialog<(int, String)>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setD) {
        final v = Fmt.parseAmount(amount.text);
        final ok = v != null && v > 0 && v != p.amount && reason.text.trim().isNotEmpty;
        return AlertDialog(
          title: Text('تصحيح مبلغ وصل ${p.receiptNo}'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('المبلغ المسجل حالياً: ${Fmt.iqd(p.amount)}'),
                const SizedBox(height: 12),
                TextField(
                  controller: amount,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setD(() {}),
                  decoration: InputDecoration(
                    labelText: 'المبلغ الصحيح',
                    suffixText: 'د.ع',
                    helperText: v == null ? null : Fmt.iqd(v),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reason,
                  onChanged: (_) => setD(() {}),
                  decoration: const InputDecoration(labelText: 'السبب', hintText: 'مثال: دفعوا 500 وانكتب 600'),
                ),
                const SizedBox(height: 8),
                Text('التعديل ينسجل بسجل النشاط مع المبلغ القديم والجديد.', style: Theme.of(c).textTheme.bodySmall),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
            FilledButton(
              onPressed: ok ? () => Navigator.pop(c, (v, reason.text.trim())) : null,
              child: const Text('حفظ'),
            ),
          ],
        );
      },
    ),
  );
  amount.dispose();
  reason.dispose();
  if (result == null || !context.mounted) return;
  await runAction(context, () => PaymentsRepo.updateAmount(p.id, result.$1, result.$2), success: 'تم تصحيح المبلغ');
}

/// عرض الكادر: القسط السابق والحالي والقادم فقط، بدون الكلفة الكلية أو المتبقي
class _LimitedBilling extends StatelessWidget {
  const _LimitedBilling({required this.billing});
  final PatientBilling billing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final b = billing;
    final cur = b.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ResponsiveGrid(
          minItemWidth: 200,
          children: [
            StatTile(
              label: 'القسط الحالي',
              value: cur == null ? '—' : Fmt.iqd(cur.installment.amount - cur.covered),
              icon: Icons.event_note_outlined,
              color: cur?.state == InstallmentState.overdue ? AppColors.danger : AppColors.info,
            ),
            StatTile(
              label: 'موعده',
              value: cur == null ? (b.fullyPaid ? 'مسدد بالكامل' : '—') : Fmt.date(cur.installment.dueDate),
              icon: Icons.calendar_today_outlined,
            ),
            if (b.overdueAmount > 0)
              StatTile(
                label: 'متأخر',
                value: Fmt.iqd(b.overdueAmount),
                icon: Icons.warning_amber_rounded,
                color: AppColors.danger,
              ),
          ],
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'الأقساط',
          icon: Icons.calendar_view_month_outlined,
          child: b.window.isEmpty
              ? const Padding(padding: EdgeInsets.all(12), child: Text('ماكو أقساط'))
              : Column(
                  children: [
                    for (final v in b.window)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: _stateColor(v.state).withValues(alpha: 0.13),
                          child: Icon(_stateIcon(v.state), color: _stateColor(v.state), size: 20),
                        ),
                        title: Text(
                          v == cur
                              ? 'القسط الحالي'
                              : (cur != null && v.installment.seq < cur.installment.seq
                                    ? 'القسط السابق'
                                    : 'القسط القادم'),
                          style: TextStyle(fontWeight: v == cur ? FontWeight.w700 : FontWeight.w500),
                        ),
                        subtitle: Text('${Fmt.date(v.installment.dueDate)} · ${_stateLabel(v.state)}'),
                        trailing: Text(Fmt.iqd(v.installment.amount), style: t.textTheme.titleSmall),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  static Color _stateColor(InstallmentState s) => switch (s) {
    InstallmentState.paid => AppColors.success,
    InstallmentState.overdue => AppColors.danger,
    InstallmentState.partial => AppColors.warning,
    InstallmentState.upcoming => AppColors.info,
  };
  static IconData _stateIcon(InstallmentState s) => switch (s) {
    InstallmentState.paid => Icons.check,
    InstallmentState.overdue => Icons.warning_amber_rounded,
    InstallmentState.partial => Icons.timelapse,
    InstallmentState.upcoming => Icons.schedule,
  };
  static String _stateLabel(InstallmentState s) => switch (s) {
    InstallmentState.paid => 'مدفوع',
    InstallmentState.overdue => 'متأخر',
    InstallmentState.partial => 'مدفوع جزئياً',
    InstallmentState.upcoming => 'قادم',
  };
}
