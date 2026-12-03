import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/arabic_words.dart';
import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import 'receipt.dart';

/// حقل مبلغ بفواصل آلاف أثناء الكتابة
class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    required this.controller,
    required this.label,
    this.validator,
    this.onChanged,
    this.helper,
  });
  final TextEditingController controller;
  final String label;
  final String? Function(int?)? validator;
  final ValueChanged<int?>? onChanged;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      textDirection: TextDirection.ltr,
      inputFormatters: [ThousandsFormatter()],
      decoration: InputDecoration(labelText: label, suffixText: 'د.ع', helperText: helper, helperMaxLines: 2),
      onChanged: (v) => onChanged?.call(Fmt.parseAmount(v)),
      validator: (v) => validator?.call(Fmt.parseAmount(v ?? '')),
    );
  }
}

class ThousandsFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final n = Fmt.parseAmount(newValue.text);
    if (n == null) return const TextEditingValue(text: '');
    final s = Fmt.number(n);
    return TextEditingValue(
      text: s,
      selection: TextSelection.collapsed(offset: s.length),
    );
  }
}

// =====================================================================
// خطة الدفع
// =====================================================================
Future<void> showPaymentPlanDialog(BuildContext context, Patient patient, PaymentPlan? existing, int alreadyPaid) =>
    showDialog(
      context: context,
      builder: (_) => _PlanDialog(patient: patient, existing: existing, alreadyPaid: alreadyPaid),
    );

class _PlanDialog extends StatefulWidget {
  const _PlanDialog({required this.patient, this.existing, required this.alreadyPaid});
  final Patient patient;
  final PaymentPlan? existing;
  final int alreadyPaid;
  @override
  State<_PlanDialog> createState() => _PlanDialogState();
}

class _PlanDialogState extends State<_PlanDialog> {
  final _form = GlobalKey<FormState>();
  late bool _full = widget.existing?.isFull ?? false;
  late final _total = TextEditingController(
    text: widget.existing == null ? '' : Fmt.number(widget.existing!.totalCost),
  );
  late final _down = TextEditingController(
    text: widget.existing == null ? '' : Fmt.number(widget.existing!.downPayment),
  );
  late final _count = TextEditingController(text: '${widget.existing?.installmentsCount ?? 10}');
  late final _notes = TextEditingController(text: widget.existing?.notes ?? '');
  late DateTime _start = widget.existing?.startDate ?? Baghdad.today();
  late int _interval = widget.existing?.intervalMonths ?? 1;
  bool _busy = false;

  int get _totalV => Fmt.parseAmount(_total.text) ?? 0;
  int get _downV => Fmt.parseAmount(_down.text) ?? 0;
  int get _countV => int.tryParse(Fmt.toWesternDigits(_count.text)) ?? 0;

  String get _preview {
    if (_full || _totalV <= 0 || _countV <= 0 || _downV >= _totalV) return '';
    final each = ((_totalV - _downV) ~/ _countV ~/ 250) * 250;
    final last = (_totalV - _downV) - each * (_countV - 1);
    return 'القسط: ${Fmt.iqd(each)}${last != each ? ' (الأخير ${Fmt.iqd(last)})' : ''} — كل ${_interval == 1 ? 'شهر' : '$_interval أشهر'}';
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await PaymentsRepo.setPlan(
        patientId: widget.patient.id,
        full: _full,
        total: _totalV,
        start: _start,
        down: _full ? _totalV : _downV,
        count: _full ? 0 : _countV,
        intervalMonths: _interval,
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      );
      if (mounted) {
        Navigator.pop(context);
        showSnack(context, 'تم حفظ خطة الدفع');
      }
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return AlertDialog(
      title: Text(widget.existing == null ? 'خطة الدفع' : 'تعديل خطة الدفع'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('دفعة واحدة'), icon: Icon(Icons.looks_one_outlined)),
                    ButtonSegment(value: false, label: Text('أقساط'), icon: Icon(Icons.view_list_outlined)),
                  ],
                  selected: {_full},
                  onSelectionChanged: (s) => setState(() => _full = s.first),
                ),
                const SizedBox(height: 14),
                AmountField(
                  controller: _total,
                  label: 'الكلفة الكلية للعلاج',
                  onChanged: (_) => setState(() {}),
                  helper: widget.alreadyPaid > 0 ? 'المدفوع حالياً: ${Fmt.iqd(widget.alreadyPaid)}' : null,
                  validator: (v) {
                    if (v == null || v <= 0) return 'أدخل المبلغ';
                    if (v < widget.alreadyPaid) return 'أقل من المدفوع (${Fmt.iqd(widget.alreadyPaid)})';
                    return null;
                  },
                ),
                if (_totalV > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      ArabicWords.iqd(_totalV),
                      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
                    ),
                  ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _start,
                      firstDate: DateTime(2015),
                      lastDate: Baghdad.today().add(const Duration(days: 365)),
                    );
                    if (d != null) setState(() => _start = DateTime.utc(d.year, d.month, d.day));
                  },
                  icon: const Icon(Icons.event),
                  label: Text('${_full ? 'تاريخ الاستحقاق' : 'تاريخ الدفعة الأولى'}: ${Fmt.date(_start)}'),
                ),
                if (!_full) ...[
                  const SizedBox(height: 12),
                  AmountField(
                    controller: _down,
                    label: 'الدفعة الأولى',
                    onChanged: (_) => setState(() {}),
                    validator: (v) => (v ?? 0) >= _totalV ? 'يجب أن تكون أقل من الكلفة الكلية' : null,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _count,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(labelText: 'عدد الأقساط'),
                          onChanged: (_) => setState(() {}),
                          validator: (_) => _countV < 1 || _countV > 60 ? 'من 1 إلى 60' : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _interval,
                          decoration: const InputDecoration(labelText: 'كل'),
                          items: const [
                            DropdownMenuItem(value: 1, child: Text('شهر')),
                            DropdownMenuItem(value: 2, child: Text('شهرين')),
                            DropdownMenuItem(value: 3, child: Text('3 أشهر')),
                          ],
                          onChanged: (v) => setState(() => _interval = v ?? 1),
                        ),
                      ),
                    ],
                  ),
                  if (_preview.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        _preview,
                        style: TextStyle(color: t.colorScheme.primary, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _notes,
                  decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)'),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('حفظ')),
      ],
    );
  }
}

// =====================================================================
// تسجيل دفعة
// =====================================================================
Future<void> showRecordPaymentDialog(BuildContext context, Patient patient, PatientBilling billing) async {
  final payment = await showDialog<Payment>(
    context: context,
    builder: (_) => _RecordPaymentDialog(patient: patient, billing: billing),
  );
  if (payment == null || !context.mounted) return;
  int remaining = 0;
  try {
    remaining = await PaymentsRepo.remainingAfterReceipt(payment.id);
  } catch (_) {
    if (!billing.limited) remaining = math.max(0, billing.remaining - payment.amount);
  }
  if (!context.mounted) return;
  await showReceiptActions(context, payment, remaining);
}

class _RecordPaymentDialog extends ConsumerStatefulWidget {
  const _RecordPaymentDialog({required this.patient, required this.billing});
  final Patient patient;
  final PatientBilling billing;
  @override
  ConsumerState<_RecordPaymentDialog> createState() => _RecordPaymentDialogState();
}

class _RecordPaymentDialogState extends ConsumerState<_RecordPaymentDialog> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _ref = TextEditingController();
  final _notes = TextEditingController();
  PaymentMethod _method = PaymentMethod.cash;
  DateTime _date = Baghdad.today();
  String? _receivedBy;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // اقتراح مبلغ القسط المستحق التالي
    final next = widget.billing.schedule.where((v) => v.state != InstallmentState.paid).firstOrNull;
    if (next != null) _amount.text = Fmt.number(next.installment.amount - next.covered);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final payment = await PaymentsRepo.record(
        patientId: widget.patient.id,
        amount: Fmt.parseAmount(_amount.text)!,
        method: _method,
        paidOn: _date,
        reference: _ref.text,
        receivedBy: _receivedBy,
        notes: _notes.text,
      );
      if (mounted) Navigator.pop(context, payment);
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final staff = ref.watch(staffProvider).value?.where((s) => s.isActive && !s.isAssistant).toList() ?? [];
    final me = ref.watch(currentProfileProvider).value;
    final amount = Fmt.parseAmount(_amount.text) ?? 0;
    return AlertDialog(
      title: Text('تسجيل دفعة — ${widget.patient.fullName}'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: t.colorScheme.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    widget.billing.limited
                        ? (widget.billing.current == null
                              ? 'ماكو قسط مستحق'
                              : 'القسط الحالي: ${Fmt.iqd(widget.billing.current!.installment.amount - widget.billing.current!.covered)}'
                                    ' · موعده ${Fmt.date(widget.billing.current!.installment.dueDate)}')
                        : 'المتبقي على المريض: ${Fmt.iqd(widget.billing.remaining)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 12),
                AmountField(
                  controller: _amount,
                  label: 'المبلغ',
                  onChanged: (_) => setState(() {}),
                  validator: (v) {
                    if (v == null || v <= 0) return 'أدخل المبلغ';
                    if (!widget.billing.limited && v > widget.billing.remaining) return 'أكبر من المتبقي';
                    return null;
                  },
                ),
                if (amount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      ArabicWords.iqd(amount),
                      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
                    ),
                  ),
                const SizedBox(height: 12),
                Text('طريقة الدفع', style: t.textTheme.labelLarge),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in PaymentMethod.values)
                      ChoiceChip(
                        avatar: Icon(m.icon, size: 16),
                        label: Text(m.label),
                        selected: _method == m,
                        onSelected: (_) => setState(() => _method = m),
                      ),
                  ],
                ),
                if (_method.needsReference) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _ref,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(labelText: 'رقم الحوالة / العملية *'),
                    validator: (v) => (v ?? '').trim().isEmpty ? 'مطلوب للدفع الإلكتروني' : null,
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final d = await showDatePicker(
                            context: context,
                            initialDate: _date,
                            firstDate: Baghdad.today().subtract(const Duration(days: 90)),
                            lastDate: Baghdad.today(),
                          );
                          if (d != null) setState(() => _date = DateTime.utc(d.year, d.month, d.day));
                        },
                        icon: const Icon(Icons.event),
                        label: Text(Fmt.date(_date)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _receivedBy ?? me?.id,
                  decoration: const InputDecoration(labelText: 'المستلم'),
                  items: [
                    for (final s in staff)
                      DropdownMenuItem(value: s.id, child: Text('${s.fullName} (${s.role.label})')),
                  ],
                  onChanged: (v) => setState(() => _receivedBy = v),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _notes,
                  decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)'),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton.icon(
          onPressed: _busy ? null : _save,
          icon: const Icon(Icons.check),
          label: const Text('تسجيل الدفعة'),
        ),
      ],
    );
  }
}

/// بعد تسجيل الدفعة أو من قائمة الدفعات: طباعة أو مشاركة الوصل
Future<void> showReceiptActions(BuildContext context, Payment payment, int remaining) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.green),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'وصل رقم ${payment.receiptNo} — ${Fmt.iqd(payment.amount)}',
                    style: Theme.of(c).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text('${payment.patientName} · المتبقي ${Fmt.iqd(remaining)}'),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => ReceiptPrinter.printReceipt(payment, remaining, ReceiptSize.a5),
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('طباعة A5'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => ReceiptPrinter.printReceipt(payment, remaining, ReceiptSize.roll80),
                    icon: const Icon(Icons.receipt_outlined),
                    label: const Text('حرارية 80mm'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => ReceiptPrinter.shareReceipt(payment, remaining, ReceiptSize.a5),
              icon: const Icon(Icons.share_outlined),
              label: const Text('مشاركة PDF (واتساب)'),
            ),
          ],
        ),
      ),
    ),
  );
}
