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

class TransfersView extends ConsumerStatefulWidget {
  const TransfersView({super.key});
  @override
  ConsumerState<TransfersView> createState() => _TransfersViewState();
}

class _TransfersViewState extends ConsumerState<TransfersView> {
  DateSpan _span = PeriodPicker.of('month');
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final async = ref.watch(transfersProvider(_span));
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-transfer',
        onPressed: () => showDialog(context: context, builder: (_) => const _TransferDialog()),
        icon: const Icon(Icons.swap_horiz),
        label: const Text('تحويل جديد'),
      ),
      body: PageBody(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: PeriodPicker(value: _span, onChanged: (s) => setState(() => _span = s)),
            ),
            Expanded(
              child: async.when(
                loading: () => const LoadingView(),
                error: (e, _) => ErrorView(error: e),
                data: (list) => list.isEmpty
                    ? const EmptyState(message: 'لا توجد تحويلات في هذه الفترة', icon: Icons.swap_horiz)
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                        children: [
                          Card(
                            child: Column(
                              children: [
                                for (final tr in list)
                                  ListTile(
                                    leading: const CircleAvatar(child: Icon(Icons.swap_horiz)),
                                    title: Text(
                                      '${tr.fromName}  ←  ${tr.toName}',
                                      style: TextStyle(decoration: tr.isCancelled ? TextDecoration.lineThrough : null),
                                    ),
                                    subtitle: Text(
                                      [
                                        '${money(tr.amountFrom, tr.fromCurrency)}${tr.fromCurrency != tr.toCurrency ? ' = ${money(tr.amountTo, tr.toCurrency)}' : ''}',
                                        if (tr.exchangeRate != null) 'سعر الصرف ${Fmt.number(tr.exchangeRate!)}',
                                        Fmt.date(tr.transferOn),
                                        ?tr.notes,
                                        if (tr.isCancelled) 'ملغى: ${tr.cancelReason}',
                                      ].join(' · '),
                                    ),
                                    trailing: tr.isCancelled
                                        ? const StatusChip(label: 'ملغى', color: AppColors.danger, dense: true)
                                        : IconButton(
                                            tooltip: 'إلغاء التحويل',
                                            icon: Icon(Icons.block, color: t.colorScheme.error),
                                            onPressed: () async {
                                              final r = await askReason(
                                                context,
                                                'إلغاء التحويل',
                                                confirm: 'إلغاء التحويل',
                                              );
                                              if (r != null && context.mounted) {
                                                await runAction(
                                                  context,
                                                  () => FinanceRepo.cancelTransfer(tr.id, r),
                                                  success: 'تم إلغاء التحويل',
                                                );
                                                ref.read(financeTickProvider.notifier).bump();
                                              }
                                            },
                                          ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TransferDialog extends ConsumerStatefulWidget {
  const _TransferDialog();
  @override
  ConsumerState<_TransferDialog> createState() => _TransferDialogState();
}

class _TransferDialogState extends ConsumerState<_TransferDialog> {
  String? _from;
  String? _to;
  final _amount = TextEditingController();
  final _rate = TextEditingController();
  final _notes = TextEditingController();
  DateTime _date = Baghdad.today();
  bool _busy = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final accounts = ref.watch(accountsBasicProvider).value ?? [];
    final a = accounts.where((x) => x.id == _from).firstOrNull;
    final b = accounts.where((x) => x.id == _to).firstOrNull;
    final cross = a != null && b != null && a.currency != b.currency;
    if (cross && _rate.text.isEmpty) _rate.text = ref.read(usdRateProvider).toStringAsFixed(0);
    final amount = MoneyField.parse(_amount.text) ?? 0;
    final rate = MoneyField.parse(_rate.text) ?? 0;
    final result = !cross ? amount : (a.currency == 'USD' ? amount * rate : (rate > 0 ? amount / rate : 0));
    return AlertDialog(
      title: const Text('تحويل بين الحسابات'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _from,
              decoration: const InputDecoration(labelText: 'من حساب'),
              items: [for (final x in accounts) DropdownMenuItem(value: x.id, child: Text(x.name))],
              onChanged: (v) => setState(() => _from = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _to,
              decoration: const InputDecoration(labelText: 'إلى حساب'),
              items: [
                for (final x in accounts.where((x) => x.id != _from))
                  DropdownMenuItem(value: x.id, child: Text(x.name)),
              ],
              onChanged: (v) => setState(() => _to = v),
            ),
            const SizedBox(height: 12),
            MoneyField(
              controller: _amount,
              label: 'المبلغ المحوّل',
              currency: a?.currency ?? 'IQD',
              onChanged: (_) => setState(() {}),
            ),
            if (cross) ...[
              const SizedBox(height: 12),
              MoneyField(
                controller: _rate,
                label: 'سعر الصرف (دينار لكل دولار)',
                currency: 'IQD',
                onChanged: (_) => setState(() {}),
              ),
            ],
            if (b != null && amount > 0) ...[
              const SizedBox(height: 8),
              Text(
                'يصل إلى "${b.name}": ${money(result, b.currency)}',
                style: TextStyle(color: t.colorScheme.primary, fontWeight: FontWeight.w700),
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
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
              label: Text(Fmt.date(_date)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(labelText: 'ملاحظات (مثلاً: إيداع نقد بالبنك)'),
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
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _busy || _from == null || _to == null || amount <= 0
              ? null
              : () async {
                  setState(() {
                    _busy = true;
                    _error = null;
                  });
                  try {
                    await FinanceRepo.createTransfer(_from!, _to!, amount, _date, cross ? rate : null, _notes.text);
                    ref.read(financeTickProvider.notifier).bump();
                    if (context.mounted) {
                      Navigator.pop(context);
                      showSnack(context, 'تم التحويل');
                    }
                  } catch (e) {
                    setState(() => _error = friendlyError(e));
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                },
          child: const Text('تحويل'),
        ),
      ],
    );
  }
}
