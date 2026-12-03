import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/finance_repo.dart';
import '../../models/finance.dart';
import '../../widgets/common.dart';
import 'finance_common.dart';

/// قائمة المصروفات: الطبيب يرى الكل، السكرتارية ترى مصروفاتها فقط (RLS) وبدون مجاميع
class ExpensesView extends ConsumerStatefulWidget {
  const ExpensesView({super.key});
  @override
  ConsumerState<ExpensesView> createState() => _ExpensesViewState();
}

class _ExpensesViewState extends ConsumerState<ExpensesView> {
  DateSpan _span = PeriodPicker.of('month');

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final profile = ref.watch(currentProfileProvider).value!;
    final async = ref.watch(expensesProvider(_span));
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-expense',
        onPressed: () => showExpenseDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('تسجيل مصروف'),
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
                error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(expensesProvider(_span))),
                data: (list) {
                  final active = list.where((e) => !e.isCancelled);
                  final total = active.fold<int>(0, (s, e) => s + e.amountIqd);
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                    children: [
                      if (profile.isDoctor) ...[
                        StatTile(
                          label: 'إجمالي المصروفات (بالدينار)',
                          value: Fmt.iqd(total),
                          icon: Icons.trending_down,
                          color: AppColors.danger,
                        ),
                        const SizedBox(height: 10),
                      ] else
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            'تظهر هنا المصروفات التي سجلتها أنت فقط',
                            style: TextStyle(color: t.colorScheme.outline),
                          ),
                        ),
                      if (list.isEmpty)
                        const EmptyState(message: 'لا توجد مصروفات في هذه الفترة', icon: Icons.receipt_outlined)
                      else
                        Card(
                          child: Column(
                            children: [
                              for (var i = 0; i < list.length; i++) ...[
                                if (i > 0) const Divider(height: 1),
                                _ExpenseTile(expense: list[i], canManage: profile.isDoctor),
                              ],
                            ],
                          ),
                        ),
                    ],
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

class _ExpenseTile extends ConsumerWidget {
  const _ExpenseTile({required this.expense, required this.canManage});
  final Expense expense;
  final bool canManage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final e = expense;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: (e.isCancelled ? Colors.grey : AppColors.danger).withValues(alpha: 0.12),
        foregroundColor: e.isCancelled ? Colors.grey : AppColors.danger,
        child: Icon(e.source == 'inventory' ? Icons.inventory_2_outlined : Icons.receipt_long_outlined, size: 20),
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              money(e.amount, e.currency),
              style: t.textTheme.titleSmall?.copyWith(decoration: e.isCancelled ? TextDecoration.lineThrough : null),
            ),
          ),
          if (e.currency == 'USD') ...[
            const SizedBox(width: 6),
            Text('≈ ${Fmt.iqd(e.amountIqd)}', style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline)),
          ],
          const SizedBox(width: 8),
          StatusChip(label: e.categoryName, color: AppColors.info, dense: true),
          if (e.isCancelled) ...[
            const SizedBox(width: 6),
            const StatusChip(label: 'ملغى', color: AppColors.danger, dense: true),
          ],
        ],
      ),
      subtitle: Text(
        [
          e.description,
          Fmt.date(e.spentOn),
          if (e.accountName != null) e.accountName!,
          if (e.currency == 'USD' && e.exchangeRate != null) 'سعر الصرف ${Fmt.number(e.exchangeRate!)}',
          if (e.createdByName != null)
            'سجله: ${e.createdByName}${e.createdByRole != null ? ' (${e.createdByRole!.label})' : ''}',
          if (e.isCancelled) 'سبب الإلغاء: ${e.cancelReason}',
        ].join(' · '),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (e.receiptPath != null)
            IconButton(
              tooltip: 'صورة الفاتورة',
              icon: const Icon(Icons.image_outlined),
              onPressed: () => _showReceipt(context, e.receiptPath!),
            ),
          if (canManage && !e.isCancelled)
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'edit') {
                  await showExpenseDialog(context, existing: e);
                } else if (v == 'cancel') {
                  final reason = await askReason(
                    context,
                    'إلغاء المصروف ${money(e.amount, e.currency)}',
                    confirm: 'إلغاء المصروف',
                  );
                  if (reason != null && context.mounted) {
                    await runAction(
                      context,
                      () => FinanceRepo.cancelExpense(e.id, reason),
                      success: 'تم إلغاء المصروف',
                    );
                    ref.read(financeTickProvider.notifier).bump();
                  }
                }
              },
              itemBuilder: (_) => [
                if (e.source == 'manual') const PopupMenuItem(value: 'edit', child: Text('تعديل')),
                const PopupMenuItem(value: 'cancel', child: Text('إلغاء مع سبب')),
              ],
            ),
        ],
      ),
    );
  }

  void _showReceipt(BuildContext context, String path) {
    showDialog(
      context: context,
      builder: (c) => Dialog(
        child: Consumer(
          builder: (c, ref, _) {
            final url = ref.watch(expenseReceiptUrlProvider(path));
            return SizedBox(
              width: 600,
              height: 700,
              child: url.when(
                loading: () => const LoadingView(),
                error: (e, _) => ErrorView(error: e),
                data: (u) => InteractiveViewer(maxScale: 6, child: Image.network(u, fit: BoxFit.contain)),
              ),
            );
          },
        ),
      ),
    );
  }
}

Future<void> showExpenseDialog(BuildContext context, {Expense? existing}) => showDialog(
  context: context,
  builder: (_) => _ExpenseDialog(existing: existing),
);

class _ExpenseDialog extends ConsumerStatefulWidget {
  const _ExpenseDialog({this.existing});
  final Expense? existing;
  @override
  ConsumerState<_ExpenseDialog> createState() => _ExpenseDialogState();
}

class _ExpenseDialogState extends ConsumerState<_ExpenseDialog> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.existing == null
        ? ''
        : (widget.existing!.currency == 'USD' ? '${widget.existing!.amount}' : Fmt.number(widget.existing!.amount)),
  );
  late final _desc = TextEditingController(text: widget.existing?.description ?? '');
  late final _rate = TextEditingController(text: widget.existing?.exchangeRate?.toStringAsFixed(0) ?? '');
  String? _accountId;
  String? _categoryId;
  late DateTime _date = widget.existing?.spentOn ?? Baghdad.today();
  Uint8List? _image;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _accountId = widget.existing?.accountId;
    _categoryId = widget.existing?.categoryId;
  }

  Future<void> _save(List<AccountBasic> accounts) async {
    if (!_form.currentState!.validate()) return;
    final acc = accounts.where((a) => a.id == _accountId).firstOrNull;
    final currency = widget.existing?.currency ?? acc?.currency ?? 'IQD';
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final amount = MoneyField.parse(_amount.text)!;
      final rate = currency == 'USD' ? MoneyField.parse(_rate.text) : null;
      if (widget.existing == null) {
        await FinanceRepo.recordExpense(
          amount: amount,
          accountId: _accountId!,
          categoryId: _categoryId!,
          description: _desc.text.trim(),
          spentOn: _date,
          exchangeRate: rate,
          receiptImage: _image,
        );
      } else {
        await FinanceRepo.updateExpense(widget.existing!.id, amount, _categoryId!, _desc.text.trim(), _date, rate);
      }
      ref.read(financeTickProvider.notifier).bump();
      if (mounted) {
        Navigator.pop(context);
        showSnack(context, widget.existing == null ? 'تم تسجيل المصروف' : 'تم تعديل المصروف');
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
    final accounts = ref.watch(accountsBasicProvider).value ?? [];
    final cats = (ref.watch(expenseCategoriesProvider).value ?? [])
        .where((c) => c.isActive || c.id == _categoryId)
        .toList();
    final defaultRate = ref.watch(usdRateProvider);
    final isEdit = widget.existing != null;
    final acc = accounts.where((a) => a.id == _accountId).firstOrNull;
    final currency = widget.existing?.currency ?? acc?.currency ?? 'IQD';
    if (currency == 'USD' && _rate.text.isEmpty) _rate.text = defaultRate.toStringAsFixed(0);
    final amount = MoneyField.parse(_amount.text) ?? 0;
    final rate = MoneyField.parse(_rate.text) ?? 0;

    return AlertDialog(
      title: Text(isEdit ? 'تعديل مصروف' : 'تسجيل مصروف'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _accountId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'الحساب الذي صُرف منه'),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(
                        value: a.id,
                        child: Text('${a.name} (${a.currency == 'USD' ? 'دولار' : 'دينار'})'),
                      ),
                  ],
                  onChanged: isEdit ? null : (v) => setState(() => _accountId = v),
                  validator: (v) => v == null ? 'اختر الحساب' : null,
                ),
                const SizedBox(height: 12),
                MoneyField(
                  controller: _amount,
                  label: 'المبلغ',
                  currency: currency,
                  onChanged: (_) => setState(() {}),
                  validator: (v) => v == null || v <= 0 ? 'أدخل المبلغ' : null,
                ),
                if (currency == 'USD') ...[
                  const SizedBox(height: 12),
                  MoneyField(
                    controller: _rate,
                    label: 'سعر الصرف وقت العملية (دينار لكل دولار)',
                    currency: 'IQD',
                    onChanged: (_) => setState(() {}),
                    validator: (v) => v == null || v < 500 ? 'أدخل سعر صرف صحيح' : null,
                  ),
                  if (amount > 0 && rate > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'يعادل ${Fmt.iqd((amount * rate).round())}',
                        style: TextStyle(color: t.colorScheme.primary, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _categoryId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'التصنيف'),
                  items: [for (final c in cats) DropdownMenuItem(value: c.id, child: Text(c.name))],
                  onChanged: (v) => setState(() => _categoryId = v),
                  validator: (v) => v == null ? 'اختر التصنيف' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _desc,
                  decoration: const InputDecoration(labelText: 'السبب / الوصف'),
                  validator: (v) => (v ?? '').trim().length < 2 ? 'اكتب وصفاً' : null,
                ),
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
                if (!isEdit) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final x = await ImagePicker().pickImage(
                            source: kIsWeb ? ImageSource.gallery : ImageSource.camera,
                          );
                          if (x != null) {
                            final b = await x.readAsBytes();
                            setState(() => _image = b);
                          }
                        },
                        icon: const Icon(Icons.receipt_outlined),
                        label: Text(_image == null ? 'صورة الفاتورة (اختياري)' : 'تغيير الصورة'),
                      ),
                      if (_image != null) ...[
                        const SizedBox(width: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(_image!, width: 48, height: 48, fit: BoxFit.cover),
                        ),
                        IconButton(onPressed: () => setState(() => _image = null), icon: const Icon(Icons.close)),
                      ],
                    ],
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(color: t.colorScheme.error, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: _busy ? null : () => _save(accounts), child: Text(_busy ? 'جارٍ الحفظ…' : 'حفظ')),
      ],
    );
  }
}
