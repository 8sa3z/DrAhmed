import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../data/finance_repo.dart';

/// حقل مبلغ يقبل الكسور للدولار وفواصل الآلاف للدينار
class MoneyField extends StatelessWidget {
  const MoneyField({
    super.key,
    required this.controller,
    required this.label,
    required this.currency,
    this.onChanged,
    this.validator,
  });
  final TextEditingController controller;
  final String label;
  final String currency;
  final ValueChanged<double?>? onChanged;
  final String? Function(double?)? validator;

  static double? parse(String s) {
    final t = Fmt.toWesternDigits(s).replaceAll(',', '').replaceAll('٫', '.').trim();
    return t.isEmpty ? null : double.tryParse(t);
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      textDirection: TextDirection.ltr,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩.,٫]'))],
      decoration: InputDecoration(labelText: label, suffixText: currency == 'USD' ? '\$' : 'د.ع'),
      onChanged: (v) => onChanged?.call(parse(v)),
      validator: (v) => validator?.call(parse(v ?? '')),
    );
  }
}

/// فترة زمنية: اليوم، الأسبوع، الشهر، السنة، مخصصة
class PeriodPicker extends StatelessWidget {
  const PeriodPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.options = const ['today', 'week', 'month', 'year'],
  });
  final DateSpan value;
  final ValueChanged<DateSpan> onChanged;
  final List<String> options;

  static DateSpan of(String key) {
    final t = Baghdad.today();
    return switch (key) {
      'today' => DateSpan(t, t),
      'week' => DateSpan(Baghdad.startOfWeek(t), t),
      'month' => DateSpan(DateTime.utc(t.year, t.month, 1), t),
      'last_month' => DateSpan(DateTime.utc(t.year, t.month - 1, 1), DateTime.utc(t.year, t.month, 0)),
      'year' => DateSpan(DateTime.utc(t.year, 1, 1), t),
      _ => DateSpan(t, t),
    };
  }

  static const labels = {
    'today': 'اليوم',
    'week': 'هذا الأسبوع',
    'month': 'هذا الشهر',
    'last_month': 'الشهر الماضي',
    'year': 'هذه السنة',
  };

  @override
  Widget build(BuildContext context) {
    final selectedKey = options.where((k) => of(k) == value).firstOrNull;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final k in options) ...[
            ChoiceChip(label: Text(labels[k]!), selected: selectedKey == k, onSelected: (_) => onChanged(of(k))),
            const SizedBox(width: 8),
          ],
          ChoiceChip(
            avatar: const Icon(Icons.date_range, size: 18),
            label: Text(
              selectedKey == null ? '${Fmt.dateNumeric(value.from)} – ${Fmt.dateNumeric(value.to)}' : 'فترة مخصصة',
            ),
            selected: selectedKey == null,
            onSelected: (_) async {
              final r = await showDateRangePicker(
                context: context,
                firstDate: DateTime(2020),
                lastDate: Baghdad.today(),
                initialDateRange: DateTimeRange(start: value.from, end: value.to),
              );
              if (r != null) {
                onChanged(
                  DateSpan(
                    DateTime.utc(r.start.year, r.start.month, r.start.day),
                    DateTime.utc(r.end.year, r.end.month, r.end.day),
                  ),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}
