import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../data/finance_repo.dart';
import '../../data/inventory_repo.dart';
import '../../models/inventory.dart';
import '../../widgets/common.dart';
import '../../widgets/global_search.dart';
import '../finance/finance_common.dart';

final _num = [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩.]'))];
double? _p(String s) => double.tryParse(Fmt.toWesternDigits(s.trim()));

// ======================================================= مادة جديدة / تعديل
Future<void> showItemDialog(BuildContext context, {InventoryItem? existing}) => showDialog(
  context: context,
  builder: (_) => _ItemDialog(existing: existing),
);

class _ItemDialog extends ConsumerStatefulWidget {
  const _ItemDialog({this.existing});
  final InventoryItem? existing;
  @override
  ConsumerState<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends ConsumerState<_ItemDialog> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _variant = TextEditingController(text: widget.existing?.variant ?? '');
  late final _brand = TextEditingController(text: widget.existing?.brand ?? '');
  late final _min = TextEditingController(text: widget.existing == null ? '0' : qty(widget.existing!.minQuantity));
  late final _notes = TextEditingController(text: widget.existing?.notes ?? '');
  late String _unit = widget.existing?.unit ?? 'قطعة';
  late String? _cat = widget.existing?.categoryId;
  late String? _supplier = widget.existing?.supplierId;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final cats = ref.watch(invCategoriesProvider).value ?? [];
    final sups = (ref.watch(suppliersProvider).value ?? []).where((s) => s.isActive || s.id == _supplier).toList();
    return AlertDialog(
      title: Text(widget.existing == null ? 'مادة جديدة' : 'تعديل المادة'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'اسم المادة'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _cat,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'الصنف'),
                      items: [for (final c in cats) DropdownMenuItem(value: c.id, child: Text(c.name))],
                      onChanged: (v) => setState(() => _cat = v),
                    ),
                  ),
                  IconButton(
                    tooltip: 'صنف جديد',
                    icon: const Icon(Icons.add),
                    onPressed: () async {
                      final ctrl = TextEditingController();
                      final name = await showDialog<String>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: const Text('صنف جديد'),
                          content: TextField(controller: ctrl, autofocus: true),
                          actions: [
                            FilledButton(
                              onPressed: () => Navigator.pop(c, ctrl.text.trim()),
                              child: const Text('إضافة'),
                            ),
                          ],
                        ),
                      );
                      if (name != null && name.length >= 2 && context.mounted) {
                        await runAction(context, () => InventoryRepo.addCategory(name));
                        ref.read(inventoryTickProvider.notifier).bump();
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _variant,
                decoration: const InputDecoration(labelText: 'النوع / المقاس', hintText: 'مثال: NiTi 0.016 علوي'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _brand,
                decoration: const InputDecoration(labelText: 'العلامة التجارية'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _unit,
                      decoration: const InputDecoration(labelText: 'الوحدة'),
                      items: [
                        for (final u in const ['قطعة', 'علبة', 'باكيت', 'طقم', 'بكرة', 'سرنجة'])
                          DropdownMenuItem(value: u, child: Text(u)),
                      ],
                      onChanged: (v) => setState(() => _unit = v ?? _unit),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _min,
                      keyboardType: TextInputType.number,
                      inputFormatters: _num,
                      decoration: const InputDecoration(labelText: 'الحد الأدنى'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: _supplier,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'المورد الافتراضي'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('—')),
                  for (final s in sups) DropdownMenuItem(value: s.id, child: Text(s.name)),
                ],
                onChanged: (v) => setState(() => _supplier = v),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                decoration: const InputDecoration(labelText: 'ملاحظات'),
              ),
              if (widget.existing == null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'تبدأ المادة بكمية صفر؛ أضف الكمية عبر "إدخال (شراء)" أو "تسوية جرد".',
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline),
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () async {
            if (_name.text.trim().length < 2 || _cat == null) {
              setState(() => _error = 'أدخل الاسم والصنف');
              return;
            }
            try {
              await InventoryRepo.saveItem(widget.existing?.id, {
                'name': _name.text.trim(),
                'category_id': _cat,
                'variant': _variant.text.trim().isEmpty ? null : _variant.text.trim(),
                'brand': _brand.text.trim().isEmpty ? null : _brand.text.trim(),
                'unit': _unit,
                'min_quantity': _p(_min.text) ?? 0,
                'default_supplier_id': _supplier,
                'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
              });
              ref.read(inventoryTickProvider.notifier).bump();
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

// ======================================================= إدخال (شراء) بعدة أسطر
Future<void> showPurchaseDialog(BuildContext context, {InventoryItem? item, String? supplierId}) => showDialog(
  context: context,
  builder: (_) => _PurchaseDialog(item: item, supplierId: supplierId),
);

class _Line {
  _Line(this.itemId);
  String? itemId;
  final qty = TextEditingController();
  final price = TextEditingController();
}

class _PurchaseDialog extends ConsumerStatefulWidget {
  const _PurchaseDialog({this.item, this.supplierId});
  final InventoryItem? item;
  final String? supplierId;
  @override
  ConsumerState<_PurchaseDialog> createState() => _PurchaseDialogState();
}

class _PurchaseDialogState extends ConsumerState<_PurchaseDialog> {
  late String? _supplier = widget.supplierId ?? widget.item?.supplierId;
  // الشراء بالدينار فقط
  final String _currency = 'IQD';
  final _rate = TextEditingController();
  final _invoice = TextEditingController();
  DateTime _date = Baghdad.today();
  late final List<_Line> _lines = [_Line(widget.item?.id)];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.item?.lastUnitPrice != null) _lines.first.price.text = qty(widget.item!.lastUnitPrice!);
  }

  double get _total => _lines.fold(0, (s, l) => s + (_p(l.qty.text) ?? 0) * (_p(l.price.text) ?? 0));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final items = (ref.watch(inventoryProvider).value ?? []).where((i) => i.isActive).toList();
    final sups = (ref.watch(suppliersProvider).value ?? []).where((s) => s.isActive).toList();
    if (_currency == 'USD' && _rate.text.isEmpty) _rate.text = ref.read(usdRateProvider).toStringAsFixed(0);
    final rate = _p(_rate.text) ?? 0;
    return AlertDialog(
      title: const Text('إدخال مواد (شراء)'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _supplier,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'المورد'),
                items: [for (final s in sups) DropdownMenuItem(value: s.id, child: Text(s.name))],
                onChanged: (v) => setState(() => _supplier = v),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _invoice,
                      decoration: const InputDecoration(labelText: 'رقم الفاتورة', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 12),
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
                ],
              ),
              const SizedBox(height: 14),
              Text('المواد', style: t.textTheme.titleSmall),
              for (var i = 0; i < _lines.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: DropdownButtonFormField<String>(
                          initialValue: _lines[i].itemId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'المادة', isDense: true),
                          items: [
                            for (final it in items)
                              DropdownMenuItem(
                                value: it.id,
                                child: Text(it.fullName, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (v) => setState(() {
                            _lines[i].itemId = v;
                            final it = items.firstWhere((x) => x.id == v);
                            if (it.lastUnitPrice != null && it.lastPriceCurrency == _currency)
                              _lines[i].price.text = qty(it.lastUnitPrice!);
                          }),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _lines[i].qty,
                          keyboardType: TextInputType.number,
                          inputFormatters: _num,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(labelText: 'الكمية', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _lines[i].price,
                          keyboardType: TextInputType.number,
                          inputFormatters: _num,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'سعر الوحدة',
                            suffixText: _currency == 'USD' ? '\$' : 'د.ع',
                            isDense: true,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _lines.length == 1 ? null : () => setState(() => _lines.removeAt(i)),
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                    ],
                  ),
                ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => setState(() => _lines.add(_Line(null))),
                  icon: const Icon(Icons.add),
                  label: const Text('سطر آخر'),
                ),
              ),
              Text(
                'المجموع: ${_currency == 'USD' ? '${Fmt.usd(_total)}${rate > 0 ? ' ≈ ${Fmt.iqd((_total * rate).round())}' : ''}' : Fmt.iqd(_total.round())}',
                style: TextStyle(color: t.colorScheme.primary, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'يُسجل الشراء تلقائياً كمصروف (مواد طبية) من الصندوق النقدي حسب العملة.',
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(color: t.colorScheme.error, fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _busy
              ? null
              : () async {
                  final lines = [
                    for (final l in _lines)
                      if (l.itemId != null && (_p(l.qty.text) ?? 0) > 0)
                        (itemId: l.itemId!, quantity: _p(l.qty.text)!, unitPrice: _p(l.price.text) ?? 0),
                  ];
                  if (_supplier == null || lines.isEmpty) {
                    setState(() => _error = 'اختر المورد وأدخل مادة بكمية');
                    return;
                  }
                  setState(() {
                    _busy = true;
                    _error = null;
                  });
                  try {
                    await InventoryRepo.purchase(
                      supplierId: _supplier!,
                      currency: _currency,
                      exchangeRate: _currency == 'USD' ? rate : null,
                      invoiceNo: _invoice.text.trim(),
                      movedOn: _date,
                      lines: lines,
                    );
                    ref.read(inventoryTickProvider.notifier).bump();
                    ref.read(financeTickProvider.notifier).bump();
                    if (context.mounted) {
                      Navigator.pop(context);
                      showSnack(context, 'تم إدخال المواد وتسجيل المصروف');
                    }
                  } catch (e) {
                    setState(() => _error = friendlyError(e));
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                },
          child: const Text('حفظ الإدخال'),
        ),
      ],
    );
  }
}

// ======================================================= إخراج (استخدام)
Future<void> showUsageDialog(BuildContext context, InventoryItem item) => showDialog(
  context: context,
  builder: (_) => _UsageDialog(item: item),
);

class _UsageDialog extends ConsumerStatefulWidget {
  const _UsageDialog({required this.item});
  final InventoryItem item;
  @override
  ConsumerState<_UsageDialog> createState() => _UsageDialogState();
}

class _UsageDialogState extends ConsumerState<_UsageDialog> {
  final _qty = TextEditingController(text: '1');
  final _reason = TextEditingController();
  String? _patientId;
  String? _patientName;
  String? _error;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('إخراج: ${widget.item.fullName}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('المتوفر: ${qty(widget.item.quantity)} ${widget.item.unit}'),
            const SizedBox(height: 12),
            TextField(
              controller: _qty,
              keyboardType: TextInputType.number,
              inputFormatters: _num,
              decoration: InputDecoration(labelText: 'الكمية', suffixText: widget.item.unit),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reason,
              decoration: const InputDecoration(labelText: 'السبب', hintText: 'مثال: جلسات اليوم'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                final p = await showDialog(
                  context: context,
                  builder: (_) => const PatientPickerDialog(title: 'المريض (اختياري)'),
                );
                if (p != null)
                  setState(() {
                    _patientId = p.id;
                    _patientName = p.fullName;
                  });
              },
              icon: const Icon(Icons.person_search_outlined),
              label: Text(_patientName ?? 'ربط بمريض (اختياري)'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () async {
            try {
              await InventoryRepo.usage(widget.item.id, _p(_qty.text) ?? 0, _reason.text.trim(), _patientId);
              ref.read(inventoryTickProvider.notifier).bump();
              if (context.mounted) {
                Navigator.pop(context);
                showSnack(context, 'تم تسجيل الإخراج');
              }
            } catch (e) {
              setState(() => _error = friendlyError(e));
            }
          },
          child: const Text('إخراج'),
        ),
      ],
    );
  }
}

// ======================================================= تسوية جرد
Future<void> showAdjustDialog(BuildContext context, WidgetRef ref, InventoryItem item) async {
  final qtyCtrl = TextEditingController(text: qty(item.quantity));
  final reason = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('تسوية جرد: ${item.fullName}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('الكمية بالنظام: ${qty(item.quantity)} ${item.unit}'),
          const SizedBox(height: 12),
          TextField(
            controller: qtyCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: _num,
            decoration: const InputDecoration(labelText: 'الكمية المعدودة فعلياً'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: reason,
            decoration: const InputDecoration(labelText: 'السبب *'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ التسوية')),
      ],
    ),
  );
  if (ok == true && context.mounted) {
    await runAction(
      context,
      () => InventoryRepo.adjust(item.id, _p(qtyCtrl.text) ?? -1, reason.text.trim()),
      success: 'تمت تسوية الجرد',
    );
    ref.read(inventoryTickProvider.notifier).bump();
  }
}

// ======================================================= مورد
Future<void> showSupplierDialog(BuildContext context, {Supplier? existing}) => showDialog(
  context: context,
  builder: (_) => _SupplierDialog(existing: existing),
);

class _SupplierDialog extends ConsumerStatefulWidget {
  const _SupplierDialog({this.existing});
  final Supplier? existing;
  @override
  ConsumerState<_SupplierDialog> createState() => _SupplierDialogState();
}

class _SupplierDialogState extends ConsumerState<_SupplierDialog> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _phone = TextEditingController(text: widget.existing?.phone ?? '');
  late final _address = TextEditingController(text: widget.existing?.address ?? '');
  late final _notes = TextEditingController(text: widget.existing?.notes ?? '');
  late bool _active = widget.existing?.isActive ?? true;
  String? _error;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'مورد جديد' : 'تعديل المورد'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'الاسم'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'الهاتف'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _address,
              decoration: const InputDecoration(labelText: 'العنوان'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(labelText: 'ملاحظات'),
            ),
            if (widget.existing != null)
              SwitchListTile(value: _active, onChanged: (v) => setState(() => _active = v), title: const Text('فعال')),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () async {
            try {
              final phone = Fmt.toWesternDigits(_phone.text).replaceAll(RegExp(r'[\s-]'), '');
              await InventoryRepo.saveSupplier(widget.existing?.id, {
                'name': _name.text.trim(),
                'phone': phone.isEmpty ? null : phone,
                'address': _address.text.trim().isEmpty ? null : _address.text.trim(),
                'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
                'is_active': _active,
              });
              ref.read(inventoryTickProvider.notifier).bump();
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

/// نص قائمة الطلب للمورد (للواتساب)
String orderListText(String supplierName, List<InventoryItem> items) {
  final b = StringBuffer('السلام عليكم، طلبية من عيادة الدكتور أحمد شيخو لطب الأسنان:\n\n');
  for (final i in items) {
    final need = (i.minQuantity * 2 - i.quantity).clamp(1, double.infinity);
    b.writeln('• ${i.fullName}${i.brand != null ? ' (${i.brand})' : ''}: ${qty(need.ceilToDouble())} ${i.unit}');
  }
  b.write('\nشكراً لكم.');
  return b.toString();
}

/// يستخدمه حقل MoneyField في المالية؛ يبقى متاحاً هنا لتوحيد الإدخال
typedef MoneyInput = MoneyField;
