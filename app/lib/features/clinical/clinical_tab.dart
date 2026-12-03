import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../data/clinical_repo.dart';
import '../../models/clinical.dart';
import '../../models/media.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../data/media_repo.dart';
import '../media/media_tab.dart';
import '../media/media_viewer.dart';
import '../media/media_widgets.dart';
import 'dental_chart.dart';
import 'record_pdf.dart';

enum TimelineFilter {
  all('الكل'),
  sessions('الجلسات'),
  teeth('تغييرات الأسنان'),
  notes('الملاحظات'),
  photos('الصور'),
  xrays('الأشعة');

  const TimelineFilter(this.label);
  final String label;
}

/// تبويب السجل السريري: مخطط الأسنان مع سلايدر زمني + التسلسل الزمني للجلسات
class ClinicalTab extends ConsumerStatefulWidget {
  const ClinicalTab({super.key, required this.patient});
  final Patient patient;
  @override
  ConsumerState<ClinicalTab> createState() => _ClinicalTabState();
}

class _ClinicalTabState extends ConsumerState<ClinicalTab> {
  int? _sliderIndex; // null = أحدث جلسة
  late Dentition _dentition = Dentition.forAge(widget.patient.age);
  TimelineFilter _filter = TimelineFilter.all;

  bool _canEdit(Profile p) => p.isDoctor || p.isAssistant;

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider).value!;
    final async = ref.watch(patientSessionsProvider(widget.patient.id));
    return Scaffold(
      floatingActionButton: _canEdit(profile)
          ? FloatingActionButton.extended(
              heroTag: 'session-${widget.patient.id}',
              onPressed: () => context.push('/patients/${widget.patient.id}/sessions/new'),
              icon: const Icon(Icons.add),
              label: const Text('جلسة جديدة'),
            )
          : null,
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(patientSessionsProvider(widget.patient.id))),
        data: (sessionsDesc) {
          final asc = sessionsDesc.reversed.toList();
          final idx = asc.isEmpty ? -1 : (_sliderIndex ?? asc.length - 1).clamp(0, asc.length - 1);
          final state = ChartState.compute(asc, idx);
          final atSession = idx >= 0 ? asc[idx] : null;
          final changedHere = atSession?.teeth.map((e) => e.tooth).toSet() ?? <int>{};
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              PageBody(
                maxWidth: 900,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionCard(
                      title: 'مخطط الأسنان',
                      icon: Icons.grid_view,
                      trailing: IconButton(
                        tooltip: 'تصدير السجل الكامل PDF',
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        onPressed: asc.isEmpty
                            ? null
                            : () => runAction(
                                context,
                                () => RecordPdf.share(widget.patient, sessionsDesc, profile.isDoctor),
                              ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: SegmentedButton<Dentition>(
                              segments: [
                                for (final d in Dentition.values) ButtonSegment(value: d, label: Text(d.label)),
                              ],
                              selected: {_dentition},
                              onSelectionChanged: (s) => setState(() => _dentition = s.first),
                            ),
                          ),
                          const SizedBox(height: 12),
                          DentalChart(
                            status: state.status,
                            notes: state.notes,
                            changed: changedHere,
                            dentition: _dentition,
                            onTap: (t) => _showToothHistory(context, t, asc),
                          ),
                          const SizedBox(height: 8),
                          if (asc.length > 1) ...[
                            Row(
                              children: [
                                const Icon(Icons.history, size: 18),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'المخطط كما كان في جلسة ${Fmt.date(atSession!.date)} (${idx + 1} من ${asc.length})',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                                if (idx != asc.length - 1)
                                  TextButton(
                                    onPressed: () => setState(() => _sliderIndex = null),
                                    child: const Text('الأحدث'),
                                  ),
                              ],
                            ),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Slider(
                                value: idx.toDouble(),
                                min: 0,
                                max: (asc.length - 1).toDouble(),
                                divisions: asc.length - 1,
                                label: Fmt.date(atSession.date),
                                onChanged: (v) => setState(() => _sliderIndex = v.round()),
                              ),
                            ),
                          ] else if (asc.isEmpty)
                            Text(
                              'لا توجد جلسات مسجلة بعد',
                              style: TextStyle(color: Theme.of(context).colorScheme.outline),
                            ),
                          const SizedBox(height: 4),
                          ChartLegend(only: {...state.status.values, if (state.notes.isNotEmpty) ToothStatus.note}),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Text('التسلسل الزمني', style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(width: 8),
                        Text('(${asc.length} جلسة)', style: TextStyle(color: Theme.of(context).colorScheme.outline)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final f in TimelineFilter.values) ...[
                            ChoiceChip(
                              label: Text(f.label),
                              selected: _filter == f,
                              onSelected: (_) => setState(() => _filter = f),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    ..._timeline(sessionsDesc, profile),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _timeline(List<ClinicalSession> desc, Profile profile) {
    if (_filter == TimelineFilter.photos || _filter == TimelineFilter.xrays) {
      return [_MediaTimeline(patientId: widget.patient.id, xrays: _filter == TimelineFilter.xrays)];
    }
    final list = desc.where(
      (s) => switch (_filter) {
        TimelineFilter.all || TimelineFilter.sessions => true,
        TimelineFilter.teeth => s.teeth.isNotEmpty,
        TimelineFilter.notes => s.hasNotes,
        TimelineFilter.photos || TimelineFilter.xrays => false,
      },
    );
    if (list.isEmpty) return [const EmptyState(message: 'لا يوجد شيء لعرضه', icon: Icons.timeline)];
    return [
      for (final s in list)
        _SessionCard(
          session: s,
          filter: _filter,
          canEdit: _canEdit(profile),
          canDelete: profile.isDoctor,
          onEdit: () => context.push('/patients/${widget.patient.id}/sessions/${s.id}'),
          onDelete: () async {
            final ok = await confirmDialog(
              context,
              'حذف الجلسة',
              'سيتم حذف الجلسة وكل تغييرات الأسنان المرتبطة بها. يبقى ذلك مسجلاً في سجل النشاط.',
              danger: true,
              confirm: 'حذف',
            );
            if (ok && mounted) {
              await runAction(context, () => ClinicalRepo.deleteSession(s.id), success: 'تم حذف الجلسة');
              ref.read(sessionsTickProvider.notifier).bump();
            }
          },
        ),
    ];
  }

  void _showToothHistory(BuildContext context, int tooth, List<ClinicalSession> asc) {
    final events = [
      for (final s in asc.reversed)
        for (final e in s.teeth)
          if (e.tooth == tooth) (s, e),
    ];
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('سجل السن $tooth', style: Theme.of(c).textTheme.titleLarge),
                Text(Fdi.name(tooth), style: TextStyle(color: Theme.of(c).colorScheme.outline)),
                const SizedBox(height: 12),
                if (events.isEmpty)
                  const Padding(padding: EdgeInsets.all(16), child: Text('لا توجد تغييرات مسجلة على هذا السن'))
                else
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final (s, e) in events)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: CircleAvatar(
                              backgroundColor: e.status.color.withValues(alpha: 0.14),
                              child: Text(
                                e.status.symbol,
                                style: TextStyle(color: e.status.color, fontWeight: FontWeight.w900),
                              ),
                            ),
                            title: Text(e.status == ToothStatus.note ? (e.note ?? '') : e.status.label),
                            subtitle: Text(
                              [
                                Fmt.date(s.date),
                                TreatmentStage.name(s.stage),
                                if (e.status != ToothStatus.note && (e.note ?? '').isNotEmpty) e.note!,
                                if (s.createdByName != null) 'سجلها: ${s.createdByName}',
                              ].join(' · '),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.session,
    required this.filter,
    required this.canEdit,
    required this.canDelete,
    required this.onEdit,
    required this.onDelete,
  });

  final ClinicalSession session;
  final TimelineFilter filter;
  final bool canEdit;
  final bool canDelete;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = session;
    final showDetails = filter == TimelineFilter.all || filter == TimelineFilter.sessions;
    final showTeeth = filter != TimelineFilter.notes;
    final showNotes = filter != TimelineFilter.teeth;
    final changes = s.teeth.where((e) => e.status != ToothStatus.note).toList();
    final toothNotes = s.teeth.where((e) => e.status == ToothStatus.note).toList();

    Widget line(IconData icon, String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: t.colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text('$label: ', style: t.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
          Expanded(child: Text(value, style: t.textTheme.bodySmall)),
        ],
      ),
    );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // خط الزمن
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.only(top: 18),
                  decoration: BoxDecoration(color: t.colorScheme.primary, shape: BoxShape.circle),
                ),
                Expanded(child: Container(width: 2, color: t.colorScheme.primary.withValues(alpha: 0.25))),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(Fmt.dateLong(s.date), style: t.textTheme.titleSmall),
                                Text(
                                  [
                                    TreatmentStage.name(s.stage),
                                    if (s.doctorName != null) s.doctorName!,
                                    if (s.assistantName != null) 'المساعد: ${s.assistantName}',
                                  ].join(' · '),
                                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          if (canEdit)
                            IconButton(
                              tooltip: 'تعديل',
                              icon: const Icon(Icons.edit_outlined, size: 20),
                              onPressed: onEdit,
                            ),
                          if (canDelete)
                            IconButton(
                              tooltip: 'حذف',
                              icon: const Icon(Icons.delete_outline, size: 20),
                              onPressed: onDelete,
                            ),
                        ],
                      ),
                      if (showDetails) ...[
                        for (final w in s.wires) line(Icons.linear_scale, 'سلك ${w.jawLabel}', w.summary),
                        for (final e in s.elastics) ...[
                          line(Icons.all_inclusive, 'مطاط', e.summary),
                          if ((e.instructions ?? '').isNotEmpty)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(start: 22, top: 2),
                              child: Text(
                                'التعليمات: ${e.instructions}',
                                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
                              ),
                            ),
                        ],
                        if (s.procedures.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final p in s.procedures)
                                  StatusChip(label: p.name, color: t.colorScheme.secondary, dense: true),
                              ],
                            ),
                          ),
                      ],
                      if (showTeeth && changes.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final e in changes)
                                StatusChip(label: '${e.tooth}: ${e.status.label}', color: e.status.color, dense: true),
                            ],
                          ),
                        ),
                      if (showNotes) ...[
                        for (final n in toothNotes) line(Icons.sticky_note_2_outlined, 'سن ${n.tooth}', n.note ?? ''),
                        if ((s.assistantNotes ?? '').isNotEmpty)
                          line(Icons.notes, 'ملاحظات المساعد', s.assistantNotes!),
                        if ((s.doctorNotes ?? '').isNotEmpty)
                          line(Icons.medical_services_outlined, 'ملاحظات الطبيب', s.doctorNotes!),
                        if ((s.privateNote ?? '').isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(top: 8),
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: t.colorScheme.primary.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.lock_outline, size: 16, color: t.colorScheme.primary),
                                const SizedBox(width: 6),
                                Expanded(child: Text('خاصة: ${s.privateNote}', style: t.textTheme.bodySmall)),
                              ],
                            ),
                          ),
                      ],
                      if (showDetails) SessionMediaStrip(patientId: s.patientId, sessionId: s.id),
                      if (showDetails && s.nextAppointmentAt != null)
                        line(
                          Icons.event_repeat,
                          'الموعد القادم',
                          '${Fmt.date(s.nextAppointmentAt!)} ${Fmt.time(s.nextAppointmentAt!)}',
                        ),
                      const SizedBox(height: 6),
                      Text(
                        'سجلها: ${s.createdByName ?? '—'}',
                        style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.outline),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// عرض الصور أو الأشعة ضمن التسلسل الزمني مرتبة حسب التاريخ
class _MediaTimeline extends ConsumerWidget {
  const _MediaTimeline({required this.patientId, required this.xrays});
  final String patientId;
  final bool xrays;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final all = ref.watch(patientMediaProvider(patientId));
    return all.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorView(error: e),
      data: (media) {
        final list = media.where((m) => m.kind.isXray == xrays).toList();
        if (list.isEmpty) {
          return EmptyState(message: xrays ? 'لا توجد أشعة' : 'لا توجد صور', icon: Icons.photo_library_outlined);
        }
        final byDate = <DateTime, List<PatientMedia>>{};
        for (final m in list) {
          byDate.putIfAbsent(m.takenOn, () => []).add(m);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final e in byDate.entries)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(Fmt.dateLong(e.key), style: t.textTheme.titleSmall),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final m in e.value)
                            MediaThumb(
                              media: m,
                              size: 110,
                              onTap: () => openMediaViewer(context, list, list.indexOf(m)),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
