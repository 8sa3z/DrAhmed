import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/finance_repo.dart';
import '../../models/finance.dart';
import '../../widgets/common.dart';
import 'finance_common.dart';
import 'report_export.dart';

/// ألوان الرسوم: لوحة فئوية مُتحقق منها (ترتيب ثابت، نسخة خاصة بالوضع الليلي)
class ChartPalette {
  static const light = [
    Color(0xFF257DE0),
    Color(0xFFF47230),
    Color(0xFF00B894),
    Color(0xFFF2A600),
    Color(0xFFEE7FAC),
    Color(0xFF008A17),
    Color(0xFF6A4CE2),
    Color(0xFFEC4647),
  ];
  static const dark = [
    Color(0xFF338CED),
    Color(0xFFE76624),
    Color(0xFF00A888),
    Color(0xFFD28E05),
    Color(0xFFE24D8B),
    Color(0xFF0AAC23),
    Color(0xFF9887EF),
    Color(0xFFEB6263),
  ];
  static List<Color> of(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? dark : light;
}

class ReportsView extends ConsumerStatefulWidget {
  const ReportsView({super.key});
  @override
  ConsumerState<ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends ConsumerState<ReportsView> {
  DateSpan _span = PeriodPicker.of('month');

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(financeReportProvider(_span));
    final balances = ref.watch(accountBalancesProvider).value ?? [];
    return PageBody(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Row(
            children: [
              Expanded(
                child: PeriodPicker(
                  value: _span,
                  onChanged: (s) => setState(() => _span = s),
                  options: const ['today', 'month', 'last_month', 'year'],
                ),
              ),
              const SizedBox(width: 8),
              if (async.hasValue) ...[
                IconButton.outlined(
                  tooltip: 'تصدير PDF',
                  onPressed: () => runAction(context, () => ReportExport.pdf(async.value!, balances)),
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                ),
                const SizedBox(width: 4),
                IconButton.outlined(
                  tooltip: 'تصدير Excel',
                  onPressed: () => runAction(context, () => ReportExport.excel(async.value!, balances)),
                  icon: const Icon(Icons.table_view_outlined),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          async.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(financeReportProvider(_span))),
            data: (r) => _Report(report: r),
          ),
        ],
      ),
    );
  }
}

class _Report extends StatelessWidget {
  const _Report({required this.report});
  final FinanceReport report;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final r = report;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ResponsiveGrid(
          minItemWidth: 200,
          children: [
            StatTile(
              label: 'المقبوضات (${r.receiptsCount})',
              value: Fmt.iqd(r.receipts.round()),
              icon: Icons.trending_up,
              color: AppColors.success,
            ),
            StatTile(
              label: 'المصروفات (${r.expensesCount})',
              value: Fmt.iqd(r.expenses.round()),
              icon: Icons.trending_down,
              color: AppColors.danger,
            ),
            StatTile(
              label: 'صافي الربح',
              value: Fmt.iqd(r.net.round()),
              icon: Icons.account_balance_wallet_outlined,
              color: r.net >= 0 ? AppColors.goldDeep : AppColors.danger,
            ),
            StatTile(
              label: 'ديون المرضى المتبقية',
              value: Fmt.iqd(r.debtsTotal.round()),
              icon: Icons.hourglass_bottom,
              color: AppColors.info,
              onTap: () => context.go('/payments'),
            ),
            StatTile(
              label: 'متأخرات (${r.overduePatients} مريض)',
              value: Fmt.iqd(r.overdueTotal.round()),
              icon: Icons.warning_amber_rounded,
              color: AppColors.warning,
              onTap: () => context.go('/payments'),
            ),
            if (r.closingDifferences != 0)
              StatTile(
                label: 'فروقات الإغلاق',
                value: Fmt.iqd(r.closingDifferences.round()),
                icon: Icons.rule,
                color: AppColors.warning,
              ),
          ],
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'الإيراد الشهري مقارنة بالسنة السابقة',
          icon: Icons.bar_chart,
          child: _MonthlyChart(report: r),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth > 760;
            final cat = SectionCard(
              title: 'المصروفات حسب التصنيف',
              icon: Icons.pie_chart_outline,
              child: _CategoryChart(report: r),
            );
            final method = SectionCard(
              title: 'المقبوضات حسب طريقة الدفع',
              icon: Icons.payments_outlined,
              child: _MethodBars(report: r),
            );
            return wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: cat),
                      const SizedBox(width: 16),
                      Expanded(child: method),
                    ],
                  )
                : Column(children: [cat, const SizedBox(height: 16), method]);
          },
        ),
        const SizedBox(height: 8),
        Text(
          'المصروفات بالدولار محوّلة للدينار بسعر الصرف المسجل وقت كل عملية.',
          style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
        ),
      ],
    );
  }
}

String _short(double v) {
  if (v.abs() >= 1000000) return '${(v / 1000000).toStringAsFixed(v.abs() >= 10000000 ? 0 : 1)}M';
  if (v.abs() >= 1000) return '${(v / 1000).round()}K';
  return v.round().toString();
}

class _Legend extends StatelessWidget {
  const _Legend(this.items);
  final List<(Color, String)> items;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16,
    runSpacing: 6,
    children: [
      for (final (c, l) in items)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(width: 6),
            Text(l, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
    ],
  );
}

class _MonthlyChart extends StatefulWidget {
  const _MonthlyChart({required this.report});
  final FinanceReport report;
  @override
  State<_MonthlyChart> createState() => _MonthlyChartState();
}

class _MonthlyChartState extends State<_MonthlyChart> {
  bool _table = false;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final pal = ChartPalette.of(context);
    final data = widget.report.monthly;
    final maxV = data.fold<double>(0, (m, e) => [m, e.receipts, e.prevYear].reduce((a, b) => a > b ? a : b));
    final muted = t.colorScheme.onSurfaceVariant;
    const short = ['ك2', 'شباط', 'آذار', 'نيسان', 'أيار', 'حزيران', 'تموز', 'آب', 'أيلول', 'ت1', 'ت2', 'ك1'];
    String monthLabel(String ym) => short[int.parse(ym.substring(5)) - 1];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _Legend([(pal[0], 'هذه السنة'), (pal[1], 'نفس الشهر من السنة السابقة')])),
            TextButton.icon(
              onPressed: () => setState(() => _table = !_table),
              icon: Icon(_table ? Icons.bar_chart : Icons.table_rows_outlined, size: 18),
              label: Text(_table ? 'رسم' : 'جدول'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_table)
          _MonthlyTable(data: data)
        else
          // الرسم من اليسار لليمين (الزمن يتقدم لليمين كما في المحاور الرقمية)
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              height: 260,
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
                        reservedSize: 44,
                        interval: maxV == 0 ? 1 : maxV / 4,
                        getTitlesWidget: (v, _) => Text(_short(v), style: TextStyle(fontSize: 10, color: muted)),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        getTitlesWidget: (v, _) => Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(monthLabel(data[v.toInt()].month), style: TextStyle(fontSize: 10, color: muted)),
                        ),
                      ),
                    ),
                  ),
                  barTouchData: BarTouchData(
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => t.colorScheme.inverseSurface,
                      getTooltipItem: (g, _, rod, i) => BarTooltipItem(
                        '${Fmt.monthYear(DateTime.utc(int.parse(data[g.x].month.substring(0, 4)) - i, int.parse(data[g.x].month.substring(5))))}\n${Fmt.iqd(rod.toY.round())}',
                        TextStyle(color: t.colorScheme.onInverseSurface, fontSize: 12, fontFamily: 'Tajawal'),
                      ),
                    ),
                  ),
                  barGroups: [
                    for (var i = 0; i < data.length; i++)
                      BarChartGroupData(
                        x: i,
                        barsSpace: 2,
                        barRods: [
                          BarChartRodData(
                            toY: data[i].receipts,
                            color: pal[0],
                            width: 9,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                          ),
                          BarChartRodData(
                            toY: data[i].prevYear,
                            color: pal[1],
                            width: 9,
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

class _MonthlyTable extends StatelessWidget {
  const _MonthlyTable({required this.data});
  final List<({String month, double receipts, double expenses, double prevYear})> data;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    TableRow row(List<String> cells, {bool head = false}) => TableRow(
      decoration: head ? BoxDecoration(color: t.colorScheme.surfaceContainerHighest) : null,
      children: [
        for (final c in cells)
          Padding(
            padding: const EdgeInsets.all(6),
            child: Text(c, style: TextStyle(fontWeight: head ? FontWeight.w700 : null, fontSize: 12)),
          ),
      ],
    );
    return Table(
      border: TableBorder.all(color: t.dividerColor),
      children: [
        row(['الشهر', 'المقبوضات', 'المصروفات', 'الصافي', 'السنة السابقة'], head: true),
        for (final d in data.reversed)
          row([
            Fmt.monthYear(DateTime.utc(int.parse(d.month.substring(0, 4)), int.parse(d.month.substring(5)))),
            Fmt.number(d.receipts),
            Fmt.number(d.expenses),
            Fmt.number(d.receipts - d.expenses),
            Fmt.number(d.prevYear),
          ]),
      ],
    );
  }
}

class _CategoryChart extends StatelessWidget {
  const _CategoryChart({required this.report});
  final FinanceReport report;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final pal = ChartPalette.of(context);
    var items = report.byCategory;
    if (items.isEmpty) return const EmptyState(message: 'لا توجد مصروفات في هذه الفترة', icon: Icons.pie_chart_outline);
    // أكثر من 7 تصنيفات تُجمع تحت "أخرى" بدل توليد ألوان جديدة
    if (items.length > 8) {
      final rest = items.skip(7).fold<double>(0, (s, e) => s + e.$2);
      items = [...items.take(7), ('تصنيفات أخرى', rest)];
    }
    final total = items.fold<double>(0, (s, e) => s + e.$2);
    return Column(
      children: [
        SizedBox(
          height: 200,
          child: PieChart(
            PieChartData(
              sectionsSpace: 2,
              centerSpaceRadius: 54,
              sections: [
                for (var i = 0; i < items.length; i++)
                  PieChartSectionData(
                    value: items[i].$2,
                    color: pal[i],
                    radius: 36,
                    showTitle: false,
                    borderSide: BorderSide(color: t.colorScheme.surface, width: 2),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // جدول القيم (هوية اللون مع الاسم والقيمة والنسبة — اللون ليس وحده)
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(color: pal[i], borderRadius: BorderRadius.circular(3)),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(items[i].$1)),
                Text(
                  '${(items[i].$2 / total * 100).round()}%',
                  style: TextStyle(color: t.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 120,
                  child: Text(
                    Fmt.iqd(items[i].$2.round()),
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MethodBars extends StatelessWidget {
  const _MethodBars({required this.report});
  final FinanceReport report;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final items = report.byMethod;
    if (items.isEmpty) return const EmptyState(message: 'لا توجد مقبوضات في هذه الفترة', icon: Icons.payments_outlined);
    final maxV = items.map((e) => e.$2).reduce((a, b) => a > b ? a : b);
    final color = ChartPalette.of(context)[0];
    // سلسلة واحدة: لون واحد، والاسم والقيمة مكتوبة على كل شريط
    return Column(
      children: [
        for (final (m, v, n) in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(m.icon, size: 16, color: t.colorScheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Expanded(child: Text('${m.label} ($n)')),
                    Text(Fmt.iqd(v.round()), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: maxV == 0 ? 0 : v / maxV,
                    minHeight: 10,
                    color: color,
                    backgroundColor: t.colorScheme.surfaceContainerHighest,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
