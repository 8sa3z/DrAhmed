import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/finance_repo.dart';
import '../../models/finance.dart';
import '../../widgets/common.dart';
import 'finance_common.dart';

/// الصندوق اليومي: الرصيد الافتتاحي + المقبوضات − المصروفات ± التحويلات، والإغلاق
class CashboxView extends ConsumerStatefulWidget {
  const CashboxView({super.key});
  @override
  ConsumerState<CashboxView> createState() => _CashboxViewState();
}

class _CashboxViewState extends ConsumerState<CashboxView> {
  DateTime _date = Baghdad.today();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final lines = ref.watch(daySummaryProvider(_date));
    final closing = ref.watch(dayClosingProvider(_date)).value;
    final closed = closing?.isClosed ?? false;
    return PageBody(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'اليوم السابق',
                onPressed: () => setState(() => _date = _date.subtract(const Duration(days: 1))),
                icon: const Icon(Icons.chevron_right),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _date,
                      firstDate: DateTime(2020),
                      lastDate: Baghdad.today(),
                    );
                    if (d != null) setState(() => _date = DateTime.utc(d.year, d.month, d.day));
                  },
                  icon: const Icon(Icons.event),
                  label: Text(Fmt.dateLong(_date), style: t.textTheme.titleMedium),
                ),
              ),
              IconButton(
                tooltip: 'اليوم التالي',
                onPressed: _date == Baghdad.today()
                    ? null
                    : () => setState(() => _date = _date.add(const Duration(days: 1))),
                icon: const Icon(Icons.chevron_left),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (closed ? AppColors.success : AppColors.warning).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: (closed ? AppColors.success : AppColors.warning).withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                Icon(closed ? Icons.lock : Icons.lock_open, color: closed ? AppColors.success : AppColors.warning),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    closed
                        ? 'اليوم مغلق — أغلقه ${closing!.closedByName ?? ''} ${Fmt.dateTime(closing.closedAt)}. أي تعديل على عملياته يحتاج فتح اليوم.'
                        : closing?.status == 'reopened'
                        ? 'أُعيد فتح اليوم: ${closing!.reopenReason ?? ''} — يحتاج إغلاق جديد'
                        : 'اليوم مفتوح — لم يُغلق الصندوق بعد',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (lines.hasValue && !closed)
                  FilledButton.icon(
                    onPressed: () => _close(lines.value!),
                    icon: const Icon(Icons.lock_outline),
                    label: const Text('إغلاق الصندوق'),
                  )
                else if (closed)
                  OutlinedButton.icon(
                    onPressed: () async {
                      final reason = await askReason(
                        context,
                        'فتح يوم ${Fmt.date(_date)}',
                        hint: 'سبب فتح اليوم',
                        confirm: 'فتح اليوم',
                      );
                      if (reason != null && context.mounted) {
                        await runAction(context, () => FinanceRepo.reopenDay(_date, reason), success: 'تم فتح اليوم');
                        ref.read(financeTickProvider.notifier).bump();
                      }
                    },
                    icon: const Icon(Icons.lock_open),
                    label: const Text('فتح اليوم'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          lines.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(daySummaryProvider(_date))),
            data: (list) => ResponsiveGrid(
              minItemWidth: 320,
              children: [for (final l in list) _AccountDayCard(line: l, closed: closed)],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _close(List<DayLine> lines) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _CloseDialog(date: _date, lines: lines),
    );
    if (ok == true) ref.read(financeTickProvider.notifier).bump();
  }
}

class _AccountDayCard extends StatelessWidget {
  const _AccountDayCard({required this.line, required this.closed});
  final DayLine line;
  final bool closed;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l = line;
    String m(double v) => money(v, l.currency);
    Widget row(String k, String v, {Color? color, bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(k, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ),
          Text(
            v,
            style: t.textTheme.bodyMedium?.copyWith(color: color, fontWeight: bold ? FontWeight.w800 : FontWeight.w500),
          ),
        ],
      ),
    );
    return SectionCard(
      title: l.accountName,
      icon: l.isCash ? Icons.payments_outlined : Icons.account_balance_wallet_outlined,
      child: Column(
        children: [
          row('الرصيد الافتتاحي', m(l.opening)),
          row('المقبوضات', '+ ${m(l.receipts)}', color: AppColors.success),
          row('المصروفات', '− ${m(l.expenses)}', color: AppColors.danger),
          if (l.transfersIn != 0) row('تحويلات واردة', '+ ${m(l.transfersIn)}', color: AppColors.info),
          if (l.transfersOut != 0) row('تحويلات صادرة', '− ${m(l.transfersOut)}', color: AppColors.info),
          const Divider(height: 16),
          row('الرصيد المتوقع', m(l.expected), bold: true),
          if (closed && l.actual != null) ...[
            row('المعدود فعلياً', m(l.actual!), bold: true),
            if ((l.difference ?? 0) != 0)
              row(
                l.difference! > 0 ? 'زيادة' : 'عجز',
                m(l.difference!.abs()),
                color: l.difference! > 0 ? AppColors.success : AppColors.danger,
                bold: true,
              ),
            if ((l.reason ?? '').isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text('السبب: ${l.reason}', style: t.textTheme.bodySmall),
              ),
          ],
        ],
      ),
    );
  }
}

class _CloseDialog extends StatefulWidget {
  const _CloseDialog({required this.date, required this.lines});
  final DateTime date;
  final List<DayLine> lines;
  @override
  State<_CloseDialog> createState() => _CloseDialogState();
}

class _CloseDialogState extends State<_CloseDialog> {
  late final Map<String, TextEditingController> _actual = {
    for (final l in widget.lines)
      l.accountId: TextEditingController(
        text: l.currency == 'USD' ? l.expected.toStringAsFixed(2) : Fmt.number(l.expected),
      ),
  };
  late final Map<String, TextEditingController> _reason = {
    for (final l in widget.lines) l.accountId: TextEditingController(),
  };
  final _notes = TextEditingController();
  bool _busy = false;
  String? _error;

  double _diff(DayLine l) => (MoneyField.parse(_actual[l.accountId]!.text) ?? l.expected) - l.expected;

  Future<void> _submit() async {
    for (final l in widget.lines) {
      if (_diff(l).abs() > 0.001 && _reason[l.accountId]!.text.trim().isEmpty) {
        setState(() => _error = 'اكتب سبب الفرق في "${l.accountName}"');
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await FinanceRepo.closeDay(widget.date, [
        for (final l in widget.lines)
          {
            'account_id': l.accountId,
            'actual': MoneyField.parse(_actual[l.accountId]!.text) ?? l.expected,
            'reason': _reason[l.accountId]!.text.trim(),
          },
      ], _notes.text.trim());
      if (mounted) {
        Navigator.pop(context, true);
        showSnack(context, 'تم إغلاق صندوق ${Fmt.date(widget.date)}');
      }
    } catch (e) {
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    // الحسابات النقدية أولاً لأنها تحتاج عداً فعلياً
    final ordered = [...widget.lines.where((l) => l.isCash), ...widget.lines.where((l) => !l.isCash)];
    return AlertDialog(
      title: Text('إغلاق صندوق ${Fmt.dateLong(widget.date)}'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'أدخل المبلغ المعدود فعلياً للنقد. باقي الحسابات مُعبأة بالرصيد المتوقع ويمكن تعديلها.',
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
              ),
              const SizedBox(height: 12),
              for (final l in ordered) ...[
                Text(l.accountName, style: t.textTheme.titleSmall),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: InputDecorator(
                        decoration: const InputDecoration(labelText: 'المتوقع', isDense: true),
                        child: Text(money(l.expected, l.currency)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: MoneyField(
                        controller: _actual[l.accountId]!,
                        label: l.isCash ? 'المعدود فعلياً' : 'الفعلي',
                        currency: l.currency,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
                if (_diff(l).abs() > 0.001) ...[
                  const SizedBox(height: 6),
                  Text(
                    '${_diff(l) > 0 ? 'زيادة' : 'عجز'}: ${money(_diff(l).abs(), l.currency)}',
                    style: TextStyle(
                      color: _diff(l) > 0 ? AppColors.success : AppColors.danger,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _reason[l.accountId],
                    decoration: const InputDecoration(labelText: 'سبب الفرق *', isDense: true),
                  ),
                ],
                const SizedBox(height: 14),
              ],
              TextField(
                controller: _notes,
                decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)', isDense: true),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(color: t.colorScheme.error, fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton.icon(
          onPressed: _busy ? null : _submit,
          icon: const Icon(Icons.lock_outline),
          label: const Text('تأكيد الإغلاق'),
        ),
      ],
    );
  }
}
