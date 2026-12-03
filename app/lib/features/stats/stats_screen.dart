import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';

final _monthsProvider = NotifierProvider<_Months, int>(_Months.new);

class _Months extends Notifier<int> {
  @override
  int build() => 6;
  void set(int v) => state = v;
}

final clinicStatsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  ref.watch(paymentsTickProvider);
  ref.watch(patientsTickProvider);
  final months = ref.watch(_monthsProvider);
  final r = await supa.rpc('clinic_stats', params: {'p_months': months});
  return (r as Map).cast<String, dynamic>();
});

const _short = ['ك2', 'شباط', 'آذار', 'نيسان', 'أيار', 'حزيران', 'تموز', 'آب', 'أيلول', 'ت1', 'ت2', 'ك1'];
String _monthLabel(String ym) => _short[int.parse(ym.substring(5)) - 1];
int _n(dynamic v) => (v as num?)?.toInt() ?? 0;

String _compact(num v) {
  if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(v % 1000000 == 0 ? 0 : 1)}م';
  if (v >= 1000) return '${(v / 1000).round()}ألف';
  return Fmt.number(v);
}

/// لوحة الأرقام (الطبيب): المرضى الجدد، نسبة البدء بالعلاج، الغياب، الدخل والمتوقع، مصادر المرضى
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final stats = ref.watch(clinicStatsProvider);
    final months = ref.watch(_monthsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('الأرقام'), actions: const [SearchAction()]),
      body: stats.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(clinicStatsProvider)),
        data: (s) {
          final rows = (s['months'] as List).cast<Map<String, dynamic>>();
          final expected = (s['expected'] as List).cast<Map<String, dynamic>>();
          final sources = (s['sources'] as List).cast<Map<String, dynamic>>();
          final newPatients = rows.fold<int>(0, (a, r) => a + _n(r['new_patients']));
          final started = rows.fold<int>(0, (a, r) => a + _n(r['started']));
          final consultations = rows.fold<int>(0, (a, r) => a + _n(r['consultations']));
          final attended = rows.fold<int>(0, (a, r) => a + _n(r['attended']));
          final noShow = rows.fold<int>(0, (a, r) => a + _n(r['no_show']));
          final conversion = consultations == 0 ? null : (started / consultations * 100).clamp(0, 100).round();
          final noShowRate = attended + noShow == 0 ? 0 : (noShow / (attended + noShow) * 100).round();
          final expectedSum = expected.fold<int>(0, (a, r) => a + _n(r['amount']));
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              PageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final m in const [3, 6, 12])
                          ChoiceChip(
                            label: Text('آخر $m أشهر'),
                            selected: months == m,
                            onSelected: (_) => ref.read(_monthsProvider.notifier).set(m),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ResponsiveGrid(
                      minItemWidth: 190,
                      children: [
                        StatTile(label: 'مرضى جدد', value: Fmt.number(newPatients), icon: Icons.person_add_alt),
                        StatTile(
                          label: 'بدؤوا العلاج',
                          value: conversion == null ? Fmt.number(started) : '${Fmt.number(started)} · $conversion%',
                          icon: Icons.trending_up,
                          color: AppColors.success,
                        ),
                        StatTile(
                          label: 'نسبة الغياب',
                          value: '$noShowRate%',
                          icon: Icons.event_busy_outlined,
                          color: noShowRate > 15 ? AppColors.danger : AppColors.warning,
                        ),
                        StatTile(
                          label: 'متوقع خلال 6 أشهر',
                          value: Fmt.iqd(expectedSum),
                          icon: Icons.savings_outlined,
                          color: AppColors.info,
                        ),
                        StatTile(
                          label: 'أقساط متأخرة',
                          value: Fmt.iqd(_n(s['overdue_total'])),
                          icon: Icons.warning_amber_rounded,
                          color: AppColors.danger,
                        ),
                        StatTile(
                          label: 'مرضى حاليين',
                          value:
                              '${Fmt.number(_n(s['active_patients']))} (${Fmt.number(_n(s['in_treatment']))} بالعلاج)',
                          icon: Icons.groups_outlined,
                        ),
                      ],
                    ),
                    if (conversion != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        '«بدؤوا العلاج» = خطط دفع جديدة، والنسبة مقارنة بعدد الاستشارات اللي حضرت ($consultations).',
                        style: t.textTheme.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 16),
                    SectionCard(
                      title: 'المرضى الجدد والبدء بالعلاج',
                      icon: Icons.bar_chart,
                      child: _Bars(
                        labels: [for (final r in rows) _monthLabel(r['month'] as String)],
                        series: [
                          ('مرضى جدد', AppColors.gold, [for (final r in rows) _n(r['new_patients']).toDouble()]),
                          ('بدؤوا العلاج', AppColors.success, [for (final r in rows) _n(r['started']).toDouble()]),
                        ],
                        format: (v) => Fmt.number(v.round()),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SectionCard(
                      title: 'الدخل الشهري',
                      icon: Icons.payments_outlined,
                      child: _Bars(
                        labels: [for (final r in rows) _monthLabel(r['month'] as String)],
                        series: [
                          ('المقبوض', AppColors.goldDeep, [for (final r in rows) _n(r['income']).toDouble()]),
                        ],
                        format: (v) => Fmt.iqd(v.round()),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SectionCard(
                      title: 'الدخل المتوقع من الأقساط',
                      icon: Icons.savings_outlined,
                      child: _Bars(
                        labels: [for (final r in expected) _monthLabel(r['month'] as String)],
                        series: [
                          ('متوقع', AppColors.info, [for (final r in expected) _n(r['amount']).toDouble()]),
                        ],
                        format: (v) => Fmt.iqd(v.round()),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SectionCard(
                      title: 'من وين يجون المرضى',
                      icon: Icons.campaign_outlined,
                      child: sources.isEmpty
                          ? const EmptyState(message: 'ماكو بيانات بعد')
                          : Column(
                              children: [
                                for (final src in sources)
                                  _SourceRow(
                                    label: src['source'] as String,
                                    count: _n(src['count']),
                                    total: sources.fold<int>(0, (a, r) => a + _n(r['count'])),
                                  ),
                                const SizedBox(height: 6),
                                Text(
                                  'سجّل «شلون سمع بالعيادة؟» بملف كل مريض جديد حتى تصير الأرقام أدق.',
                                  style: t.textTheme.bodySmall,
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.label, required this.count, required this.total});
  final String label;
  final int count;
  final int total;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final f = total == 0 ? 0.0 : count / total;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(width: 120, child: Text(label)),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: f, minHeight: 10, color: AppColors.gold),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 70,
            child: Text('$count · ${(f * 100).round()}%', style: t.textTheme.labelMedium, textAlign: TextAlign.end),
          ),
        ],
      ),
    );
  }
}

/// أعمدة بسيطة لسلسلة أو سلسلتين
class _Bars extends StatelessWidget {
  const _Bars({required this.labels, required this.series, required this.format});
  final List<String> labels;
  final List<(String, Color, List<double>)> series;
  final String Function(double) format;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    var maxV = 0.0;
    for (final s in series) {
      for (final v in s.$3) {
        if (v > maxV) maxV = v;
      }
    }
    return Column(
      children: [
        if (series.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 16,
              children: [
                for (final s in series)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(color: s.$2, borderRadius: BorderRadius.circular(3)),
                      ),
                      const SizedBox(width: 6),
                      Text(s.$1, style: t.textTheme.bodySmall),
                    ],
                  ),
              ],
            ),
          ),
        SizedBox(
          height: 220,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: BarChart(
              BarChartData(
                maxY: maxV == 0 ? 1 : maxV * 1.15,
                alignment: BarChartAlignment.spaceAround,
                gridData: FlGridData(
                  drawVerticalLine: false,
                  horizontalInterval: maxV == 0 ? 1 : maxV / 4,
                  getDrawingHorizontalLine: (_) => FlLine(color: t.dividerColor, strokeWidth: 1),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 48,
                      interval: maxV == 0 ? 1 : maxV / 4,
                      getTitlesWidget: (v, _) => Text(_compact(v), style: TextStyle(fontSize: 10, color: muted)),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 26,
                      getTitlesWidget: (v, _) => Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(labels[v.toInt()], style: TextStyle(fontSize: 10, color: muted)),
                      ),
                    ),
                  ),
                ),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => t.colorScheme.inverseSurface,
                    getTooltipItem: (g, _, rod, i) => BarTooltipItem(
                      '${series[i].$1}\n${format(rod.toY)}',
                      TextStyle(color: t.colorScheme.onInverseSurface, fontSize: 12, fontFamily: 'Tajawal'),
                    ),
                  ),
                ),
                barGroups: [
                  for (var x = 0; x < labels.length; x++)
                    BarChartGroupData(
                      x: x,
                      barsSpace: 4,
                      barRods: [
                        for (final s in series)
                          BarChartRodData(
                            toY: s.$3[x],
                            color: s.$2,
                            width: series.length > 1 ? 10 : 18,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
