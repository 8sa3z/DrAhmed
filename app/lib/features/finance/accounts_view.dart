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

/// أرصدة الحسابات الحالية + إدارة الحسابات وتصنيفات المصروفات
class AccountsView extends ConsumerWidget {
  const AccountsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final balances = ref.watch(accountBalancesProvider);
    final rows = ref.watch(accountRowsProvider).value ?? [];
    final cats = ref.watch(expenseCategoriesProvider).value ?? [];
    return PageBody(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          balances.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorView(error: e),
            data: (list) {
              final totalIqd = list.where((a) => a.isActive).fold<double>(0, (s, a) => s + a.balanceIqd);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StatTile(
                    label: 'مجموع الأرصدة (الدولار بسعر الصرف الحالي)',
                    value: Fmt.iqd(totalIqd.round()),
                    icon: Icons.account_balance,
                    color: AppColors.goldDeep,
                  ),
                  const SizedBox(height: 12),
                  ResponsiveGrid(
                    minItemWidth: 230,
                    children: [
                      for (final a in list)
                        Opacity(
                          opacity: a.isActive ? 1 : 0.5,
                          child: StatTile(
                            label: '${a.name}${a.isActive ? '' : ' (موقوف)'}',
                            value: money(a.balance, a.currency),
                            icon: a.kind.startsWith('cash')
                                ? Icons.payments_outlined
                                : Icons.account_balance_wallet_outlined,
                            color: a.balance < 0 ? AppColors.danger : AppColors.info,
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'إدارة الحسابات',
            icon: Icons.settings_outlined,
            trailing: TextButton.icon(
              onPressed: () => showDialog(context: context, builder: (_) => const _AccountDialog()),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('حساب جديد'),
            ),
            child: Column(
              children: [
                for (final a in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(a.name),
                    subtitle: Text(
                      '${accountKindLabel(a.kind)} · رصيد افتتاحي ${money(a.openingBalance, a.currency)} بتاريخ ${Fmt.date(a.openingDate)}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'تعديل',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => showDialog(
                            context: context,
                            builder: (_) => _AccountDialog(existing: a),
                          ),
                        ),
                        Switch(
                          value: a.isActive,
                          onChanged: a.defaultForMethod != null && a.isActive
                              ? null // حساب مرتبط بطريقة دفع لا يُوقف
                              : (v) async {
                                  await runAction(context, () => FinanceRepo.setAccountActive(a.id, v));
                                  ref.read(financeTickProvider.notifier).bump();
                                },
                        ),
                      ],
                    ),
                  ),
                Text(
                  'الحسابات المرتبطة بطرق دفع المرضى لا يمكن إيقافها.',
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'تصنيفات المصروفات',
            icon: Icons.category_outlined,
            trailing: TextButton.icon(
              onPressed: () async {
                final name = await _askName(context, 'تصنيف جديد');
                if (name != null && context.mounted) {
                  await runAction(context, () => FinanceRepo.addCategory(name), success: 'تمت الإضافة');
                  ref.read(financeTickProvider.notifier).bump();
                }
              },
              icon: const Icon(Icons.add, size: 18),
              label: const Text('إضافة'),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in cats)
                  InputChip(
                    label: Text(c.name),
                    selected: c.isActive,
                    showCheckmark: false,
                    onPressed: () async {
                      final name = await _askName(context, 'تعديل التصنيف', initial: c.name);
                      if (name != null && context.mounted) {
                        await runAction(context, () => FinanceRepo.renameCategory(c.id, name));
                        ref.read(financeTickProvider.notifier).bump();
                      }
                    },
                    onDeleted: () async {
                      await runAction(context, () => FinanceRepo.setCategoryActive(c.id, !c.isActive));
                      ref.read(financeTickProvider.notifier).bump();
                    },
                    deleteIcon: Icon(c.isActive ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18),
                    deleteButtonTooltipMessage: c.isActive ? 'إخفاء' : 'إظهار',
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Future<String?> _askName(BuildContext context, String title, {String initial = ''}) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'الاسم'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () => Navigator.pop(c, ctrl.text.trim().length >= 2 ? ctrl.text.trim() : null),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }
}

class _AccountDialog extends ConsumerStatefulWidget {
  const _AccountDialog({this.existing});
  final AccountRow? existing;
  @override
  ConsumerState<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends ConsumerState<_AccountDialog> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _opening = TextEditingController(
    text: widget.existing == null
        ? '0'
        : widget.existing!.openingBalance.toStringAsFixed(widget.existing!.currency == 'USD' ? 2 : 0),
  );
  late String _kind = widget.existing?.kind ?? 'other';
  late String _currency = widget.existing?.currency ?? 'IQD';
  late DateTime _date = widget.existing?.openingDate ?? Baghdad.today();
  String? _error;

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return AlertDialog(
      title: Text(isEdit ? 'تعديل الحساب' : 'حساب جديد'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'اسم الحساب'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _kind,
              decoration: const InputDecoration(labelText: 'النوع'),
              items: [
                for (final k in const ['cash_iqd', 'zaincash', 'card', 'bank', 'other'])
                  DropdownMenuItem(value: k, child: Text(accountKindLabel(k))),
              ],
              onChanged: isEdit
                  ? null
                  : (v) => setState(() {
                      _kind = v!;
                      if (_kind == 'cash_usd') _currency = 'USD';
                    }),
            ),
            const SizedBox(height: 12),
            MoneyField(controller: _opening, label: 'الرصيد الافتتاحي', currency: _currency),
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
              label: Text('تاريخ أول يوم تشغيل: ${Fmt.date(_date)}'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () async {
            try {
              await FinanceRepo.saveAccount(
                id: widget.existing?.id,
                name: _name.text,
                kind: _kind,
                currency: _currency,
                openingBalance: MoneyField.parse(_opening.text) ?? 0,
                openingDate: _date,
              );
              ref.read(financeTickProvider.notifier).bump();
              if (context.mounted) Navigator.pop(context);
            } catch (e) {
              setState(() => _error = friendlyError(e));
            }
          },
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
