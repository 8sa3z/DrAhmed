import 'package:flutter/material.dart';

import '../../models/clinical.dart';

/// مخطط الأسنان التفاعلي بترقيم FDI.
/// يُرسم دائماً من اليسار لليمين (يمين المريض على يسار الشاشة) كما هو متعارف عليه طبياً.
class DentalChart extends StatelessWidget {
  const DentalChart({
    super.key,
    required this.status,
    this.notes = const {},
    this.changed = const {},
    required this.dentition,
    this.onTap,
  });

  final Map<int, ToothStatus> status;
  final Map<int, List<ToothEvent>> notes;
  final Set<int> changed; // أسنان تغيرت في هذه الجلسة (تُميز بإطار)
  final Dentition dentition;
  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final rows = <(List<int>, bool)>[
      if (dentition != Dentition.deciduous) (Fdi.upperPermanent, true),
      if (dentition != Dentition.permanent) (Fdi.upperDeciduous, true),
      if (dentition != Dentition.permanent) (Fdi.lowerDeciduous, false),
      if (dentition != Dentition.deciduous) (Fdi.lowerPermanent, false),
    ];
    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, c) {
          const gap = 3.0;
          const midGap = 10.0;
          final size = ((c.maxWidth - midGap - gap * 16) / 16).clamp(18.0, 46.0);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text('يمين المريض', style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.outline)),
                  const Spacer(),
                  Text('يسار المريض', style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.outline)),
                ],
              ),
              const SizedBox(height: 4),
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0 && rows[i - 1].$2 && !rows[i].$2)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Divider(height: 1, thickness: 1.5, color: t.colorScheme.outlineVariant),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var k = 0; k < rows[i].$1.length; k++) ...[
                        if (k == rows[i].$1.length ~/ 2) const SizedBox(width: midGap),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: gap / 2),
                          child: _Tooth(
                            number: rows[i].$1[k],
                            upper: rows[i].$2,
                            size: size,
                            status: status[rows[i].$1[k]],
                            hasNote: notes[rows[i].$1[k]]?.isNotEmpty ?? false,
                            changed: changed.contains(rows[i].$1[k]),
                            onTap: onTap == null ? null : () => onTap!(rows[i].$1[k]),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Tooth extends StatelessWidget {
  const _Tooth({
    required this.number,
    required this.upper,
    required this.size,
    this.status,
    this.hasNote = false,
    this.changed = false,
    this.onTap,
  });

  final int number;
  final bool upper;
  final double size;
  final ToothStatus? status;
  final bool hasNote;
  final bool changed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = status;
    final absent = s?.isAbsent ?? false;
    final color = s?.color ?? t.colorScheme.outlineVariant;
    final deciduous = Fdi.isDeciduous(number);
    final h = size * 1.3;

    final toothBox = Container(
      width: size,
      height: h * 0.62,
      decoration: BoxDecoration(
        color: absent ? Colors.transparent : (s == null ? t.colorScheme.surface : color.withValues(alpha: 0.16)),
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(upper ? size * 0.25 : size * 0.45),
          bottom: Radius.circular(upper ? size * 0.45 : size * 0.25),
        ),
        border: Border.all(
          color: changed ? t.colorScheme.primary : (s == null ? t.colorScheme.outlineVariant : color),
          width: changed ? 2.4 : (s == null ? 1 : 1.6),
          style: s == ToothStatus.unerupted ? BorderStyle.solid : BorderStyle.solid,
        ),
      ),
      alignment: Alignment.center,
      child: s == null
          ? null
          : FittedBox(
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Text(
                  s.symbol,
                  style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: size * 0.5, height: 1),
                ),
              ),
            ),
    );

    final label = SizedBox(
      height: h * 0.32,
      child: FittedBox(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$number',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: deciduous ? t.colorScheme.tertiary : t.colorScheme.onSurfaceVariant,
              ),
            ),
            if (hasNote) ...[const SizedBox(width: 1), Icon(Icons.circle, size: 6, color: ToothStatus.note.color)],
          ],
        ),
      ),
    );

    return Tooltip(
      message: '$number — ${Fdi.name(number)}${s != null ? '\n${s.label}' : ''}',
      excludeFromSemantics: true,
      child: Semantics(
        button: onTap != null,
        excludeSemantics: true,
        label: 'سن $number، ${Fdi.name(number)}${s != null ? '، ${s.label}' : ''}${hasNote ? '، عليه ملاحظة' : ''}',
        onTap: onTap,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: h,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: upper ? [label, toothBox] : [toothBox, label],
            ),
          ),
        ),
      ),
    );
  }
}

/// دليل الألوان والرموز
class ChartLegend extends StatelessWidget {
  const ChartLegend({super.key, this.only});
  final Set<ToothStatus>? only;

  @override
  Widget build(BuildContext context) {
    final items = ToothStatus.current.where((s) => only == null || only!.contains(s)).toList();
    return Wrap(
      spacing: 12,
      runSpacing: 6,
      children: [
        for (final s in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 18,
                height: 18,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: s.isAbsent ? null : s.color.withValues(alpha: 0.16),
                  border: Border.all(color: s.color, width: 1.4),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  s.symbol,
                  style: TextStyle(color: s.color, fontSize: 11, fontWeight: FontWeight.w900, height: 1),
                ),
              ),
              const SizedBox(width: 4),
              Text(s.label, style: const TextStyle(fontSize: 12)),
            ],
          ),
      ],
    );
  }
}
