import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../data/media_repo.dart';
import '../../models/media.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import 'compare_screen.dart';
import 'media_viewer.dart';
import 'media_widgets.dart';
import 'upload_dialog.dart';

/// معرض صور وأشعة المريض مرتب حسب التاريخ
class MediaTab extends ConsumerStatefulWidget {
  const MediaTab({super.key, required this.patient});
  final Patient patient;
  @override
  ConsumerState<MediaTab> createState() => _MediaTabState();
}

class _MediaTabState extends ConsumerState<MediaTab> {
  MediaGroup? _group;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final profile = ref.watch(currentProfileProvider).value!;
    final async = ref.watch(patientMediaProvider(widget.patient.id));
    return Scaffold(
      floatingActionButton: profile.canEditClinical
          ? FloatingActionButton.extended(
              heroTag: 'media-${widget.patient.id}',
              onPressed: () => showMediaUploadDialog(context, widget.patient),
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('إضافة صور'),
            )
          : null,
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(patientMediaProvider(widget.patient.id))),
        data: (all) {
          final list = _group == null ? all : all.where((m) => m.kind.group == _group).toList();
          // تجميع حسب التاريخ
          final byDate = <DateTime, List<PatientMedia>>{};
          for (final m in list) {
            byDate.putIfAbsent(m.takenOn, () => []).add(m);
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              PageBody(
                maxWidth: 1000,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                ChoiceChip(
                                  label: Text('الكل (${all.length})'),
                                  selected: _group == null,
                                  onSelected: (_) => setState(() => _group = null),
                                ),
                                for (final g in MediaGroup.values)
                                  if (all.any((m) => m.kind.group == g))
                                    Padding(
                                      padding: const EdgeInsetsDirectional.only(start: 8),
                                      child: ChoiceChip(
                                        avatar: Icon(g.icon, size: 16),
                                        label: Text('${g.label} (${all.where((m) => m.kind.group == g).length})'),
                                        selected: _group == g,
                                        onSelected: (_) => setState(() => _group = g),
                                      ),
                                    ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: all.length < 2
                              ? null
                              : () => Navigator.of(
                                  context,
                                ).push(MaterialPageRoute(builder: (_) => CompareScreen(patientId: widget.patient.id))),
                          icon: const Icon(Icons.compare),
                          label: const Text('مقارنة قبل/بعد'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (list.isEmpty)
                      const EmptyState(message: 'لا توجد صور بعد', icon: Icons.photo_library_outlined)
                    else
                      for (final e in byDate.entries) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 8),
                          child: Row(
                            children: [
                              Text(Fmt.dateLong(e.key), style: t.textTheme.titleSmall),
                              const SizedBox(width: 8),
                              Text(
                                '· ${TreatmentStage.name(e.value.first.stage)}',
                                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
                              ),
                            ],
                          ),
                        ),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 170,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                          ),
                          itemCount: e.value.length,
                          itemBuilder: (_, i) => MediaThumb(
                            media: e.value[i],
                            onTap: () => openMediaViewer(context, list, list.indexOf(e.value[i])),
                          ),
                        ),
                      ],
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

/// شريط صور مصغرة لجلسة (يظهر في التسلسل الزمني)
class SessionMediaStrip extends ConsumerWidget {
  const SessionMediaStrip({super.key, required this.patientId, required this.sessionId});
  final String patientId;
  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(patientMediaProvider(patientId)).value ?? const [];
    final items = all.where((m) => m.sessionId == sessionId).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        height: 64,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) =>
              MediaThumb(media: items[i], size: 64, showLabel: false, onTap: () => openMediaViewer(context, items, i)),
        ),
      ),
    );
  }
}
