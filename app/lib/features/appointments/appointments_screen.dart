import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';
import 'appointment_form.dart';
import 'appointment_widgets.dart';

enum CalView { day, week, month }

class AppointmentsScreen extends ConsumerStatefulWidget {
  const AppointmentsScreen({super.key});
  @override
  ConsumerState<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends ConsumerState<AppointmentsScreen> {
  CalView _view = CalView.day;
  DateTime _anchor = Baghdad.today();
  bool _hideCancelled = false;

  DateRange get _range {
    switch (_view) {
      case CalView.day:
        return DateRange(_anchor, _anchor.add(const Duration(days: 1)));
      case CalView.week:
        final s = Baghdad.startOfWeek(_anchor);
        return DateRange(s, s.add(const Duration(days: 7)));
      case CalView.month:
        final first = DateTime.utc(_anchor.year, _anchor.month, 1);
        final gridStart = Baghdad.startOfWeek(first);
        return DateRange(gridStart, gridStart.add(const Duration(days: 42)));
    }
  }

  void _shift(int dir) {
    setState(() {
      _anchor = switch (_view) {
        CalView.day => _anchor.add(Duration(days: dir)),
        CalView.week => _anchor.add(Duration(days: 7 * dir)),
        CalView.month => DateTime.utc(_anchor.year, _anchor.month + dir, 1),
      };
    });
  }

  String get _title => switch (_view) {
    CalView.day => Fmt.relativeDay(_anchor) == 'اليوم' ? 'اليوم — ${Fmt.date(_anchor)}' : Fmt.dateLong(_anchor),
    CalView.week => () {
      final s = Baghdad.startOfWeek(_anchor);
      final e = s.add(const Duration(days: 6));
      return '${s.day} ${Fmt.months[s.month - 1]} – ${e.day} ${Fmt.months[e.month - 1]} ${e.year}';
    }(),
    CalView.month => Fmt.monthYear(_anchor),
  };

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider).value;
    final async = ref.watch(appointmentsInRangeProvider(_range));
    final wide = MediaQuery.sizeOf(context).width >= 700;

    return Scaffold(
      appBar: AppBar(
        title: const Text('المواعيد'),
        actions: [
          IconButton(
            tooltip: _hideCancelled ? 'إظهار الملغاة' : 'إخفاء الملغاة',
            icon: Icon(_hideCancelled ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            onPressed: () => setState(() => _hideCancelled = !_hideCancelled),
          ),
          const SearchAction(),
        ],
      ),
      floatingActionButton: (profile?.canManageAppointments ?? false)
          ? FloatingActionButton.extended(
              onPressed: () => showAppointmentForm(context, initialDate: _view == CalView.day ? _anchor : null),
              icon: const Icon(Icons.add),
              label: const Text('موعد جديد'),
            )
          : null,
      body: PageBody(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 8,
                spacing: 8,
                children: [
                  SegmentedButton<CalView>(
                    segments: const [
                      ButtonSegment(value: CalView.day, label: Text('يومي'), icon: Icon(Icons.view_day_outlined)),
                      ButtonSegment(value: CalView.week, label: Text('أسبوعي'), icon: Icon(Icons.view_week_outlined)),
                      ButtonSegment(
                        value: CalView.month,
                        label: Text('شهري'),
                        icon: Icon(Icons.calendar_view_month_outlined),
                      ),
                    ],
                    selected: {_view},
                    onSelectionChanged: (s) => setState(() => _view = s.first),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // في RTL: السهم لليمين = السابق
                      IconButton(tooltip: 'السابق', onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_right)),
                      TextButton(
                        onPressed: () => setState(() => _anchor = Baghdad.today()),
                        child: const Text('اليوم'),
                      ),
                      IconButton(tooltip: 'التالي', onPressed: () => _shift(1), icon: const Icon(Icons.chevron_left)),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  Expanded(child: Text(_title, style: Theme.of(context).textTheme.titleMedium)),
                  if (async.hasValue)
                    Text(
                      '${async.value!.where((a) => a.status != AppointmentStatus.cancelled).length} موعد',
                      style: TextStyle(color: Theme.of(context).colorScheme.outline),
                    ),
                ],
              ),
            ),
            Expanded(
              child: async.when(
                loading: () => const LoadingView(),
                error: (e, _) =>
                    ErrorView(error: e, onRetry: () => ref.invalidate(appointmentsInRangeProvider(_range))),
                data: (all) {
                  final list = _hideCancelled
                      ? all.where((a) => a.status != AppointmentStatus.cancelled).toList()
                      : all;
                  return RefreshIndicator(
                    onRefresh: () async => ref.invalidate(appointmentsInRangeProvider(_range)),
                    child: switch (_view) {
                      CalView.day => _DayList(list: list),
                      CalView.week => _WeekView(
                        start: _range.from,
                        list: list,
                        wide: wide,
                        onDay: (d) => setState(() {
                          _anchor = d;
                          _view = CalView.day;
                        }),
                      ),
                      CalView.month => _MonthGrid(
                        anchor: _anchor,
                        gridStart: _range.from,
                        list: list,
                        onDay: (d) => setState(() {
                          _anchor = d;
                          _view = CalView.day;
                        }),
                      ),
                    },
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

class _DayList extends StatelessWidget {
  const _DayList({required this.list});
  final List<Appointment> list;

  @override
  Widget build(BuildContext context) {
    if (list.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 60),
          EmptyState(message: 'لا توجد مواعيد في هذا اليوم', icon: Icons.event_available),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      itemCount: list.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) => AppointmentTile(appt: list[i]),
    );
  }
}

class _WeekView extends StatelessWidget {
  const _WeekView({required this.start, required this.list, required this.wide, required this.onDay});
  final DateTime start;
  final List<Appointment> list;
  final bool wide;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final days = List.generate(7, (i) => start.add(Duration(days: i)));
    final today = Baghdad.today();
    List<Appointment> forDay(DateTime d) =>
        list.where((a) => a.startsAt.year == d.year && a.startsAt.month == d.month && a.startsAt.day == d.day).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        for (final d in days)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onDay(d),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: d == today ? t.colorScheme.primary : t.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            Fmt.weekdays[d.weekday - 1],
                            style: TextStyle(
                              color: d == today ? t.colorScheme.onPrimary : null,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(Fmt.date(d), style: t.textTheme.bodyMedium),
                        const Spacer(),
                        Text(
                          '${forDay(d).where((a) => a.status != AppointmentStatus.cancelled).length} موعد',
                          style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
                        ),
                      ],
                    ),
                  ),
                ),
                if (d.weekday == DateTime.friday && forDay(d).isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text('عطلة', style: TextStyle(color: t.colorScheme.outline)),
                  ),
                for (final a in forDay(d))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: AppointmentTile(appt: a),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.anchor, required this.gridStart, required this.list, required this.onDay});
  final DateTime anchor;
  final DateTime gridStart;
  final List<Appointment> list;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final today = Baghdad.today();
    final counts = <DateTime, Map<AppointmentStatus, int>>{};
    for (final a in list) {
      final d = DateTime.utc(a.startsAt.year, a.startsAt.month, a.startsAt.day);
      counts.putIfAbsent(d, () => {});
      counts[d]![a.status] = (counts[d]![a.status] ?? 0) + 1;
    }
    // السبت أول الأسبوع
    const headers = ['السبت', 'الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة'];
    const short = ['س', 'ح', 'ن', 'ث', 'ر', 'خ', 'ج'];
    final narrow = MediaQuery.sizeOf(context).width < 600;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
      children: [
        Row(
          children: [
            for (var hi = 0; hi < 7; hi++)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      narrow ? short[hi] : headers[hi],
                      style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.outline),
                    ),
                  ),
                ),
              ),
          ],
        ),
        for (var w = 0; w < 6; w++)
          Row(
            children: [
              for (var dIdx = 0; dIdx < 7; dIdx++)
                Expanded(
                  child: () {
                    final d = gridStart.add(Duration(days: w * 7 + dIdx));
                    final inMonth = d.month == anchor.month;
                    final c = counts[d] ?? {};
                    final active = (c[AppointmentStatus.booked] ?? 0) + (c[AppointmentStatus.confirmed] ?? 0);
                    final attended = c[AppointmentStatus.attended] ?? 0;
                    final missed = c[AppointmentStatus.noShow] ?? 0;
                    final total = active + attended + missed;
                    return Padding(
                      padding: const EdgeInsets.all(2),
                      child: Material(
                        color: d == today
                            ? t.colorScheme.primary.withValues(alpha: 0.14)
                            : (inMonth ? t.colorScheme.surface : Colors.transparent),
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => onDay(d),
                          child: SizedBox(
                            height: narrow ? 58 : 82,
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${d.day}',
                                    style: TextStyle(
                                      fontWeight: d == today ? FontWeight.w800 : FontWeight.w500,
                                      color: inMonth ? null : t.colorScheme.outline.withValues(alpha: 0.6),
                                    ),
                                  ),
                                  const Spacer(),
                                  if (total > 0)
                                    narrow
                                        ? Align(
                                            alignment: AlignmentDirectional.centerEnd,
                                            child: CircleAvatar(
                                              radius: 10,
                                              backgroundColor: t.colorScheme.primary,
                                              child: Text(
                                                '$total',
                                                style: TextStyle(fontSize: 10, color: t.colorScheme.onPrimary),
                                              ),
                                            ),
                                          )
                                        : Wrap(
                                            spacing: 4,
                                            runSpacing: 2,
                                            children: [
                                              if (active > 0) _dot(AppointmentStatus.booked.color, active),
                                              if (attended > 0) _dot(AppointmentStatus.attended.color, attended),
                                              if (missed > 0) _dot(AppointmentStatus.noShow.color, missed),
                                            ],
                                          ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }(),
                ),
            ],
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            _legend(AppointmentStatus.booked.color, 'قادم (محجوز/مؤكد)'),
            _legend(AppointmentStatus.attended.color, 'حضر'),
            _legend(AppointmentStatus.noShow.color, 'ما حضر'),
          ],
        ),
      ],
    );
  }

  Widget _dot(Color c, int n) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(color: c.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
    child: Text(
      '$n',
      style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w700),
    ),
  );

  Widget _legend(Color c, String l) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.circle, size: 10, color: c),
      const SizedBox(width: 4),
      Text(l, style: const TextStyle(fontSize: 12)),
    ],
  );
}
