import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../data/media_repo.dart';
import '../../models/media.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import 'compare_screen.dart';
import 'media_widgets.dart';

/// عارض الصور بملء الشاشة مع التكبير بالأصابع والتنقل بين الصور
Future<void> openMediaViewer(BuildContext context, List<PatientMedia> items, int index) => Navigator.of(context).push(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => MediaViewer(items: items, initial: index),
  ),
);

class MediaViewer extends ConsumerStatefulWidget {
  const MediaViewer({super.key, required this.items, required this.initial});
  final List<PatientMedia> items;
  final int initial;
  @override
  ConsumerState<MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends ConsumerState<MediaViewer> {
  late final _pc = PageController(initialPage: widget.initial);
  late int _index = widget.initial;
  late List<PatientMedia> _items = widget.items;
  bool _zoomed = false;

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider).value!;
    final m = _items[_index];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          '${m.kind.label} — ${Fmt.date(m.takenOn)}',
          style: const TextStyle(color: Colors.white, fontSize: 17),
        ),
        actions: [
          IconButton(
            tooltip: 'مقارنة',
            icon: const Icon(Icons.compare),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CompareScreen(patientId: m.patientId, initialAfter: m),
              ),
            ),
          ),
          if (profile.isDoctor)
            PopupMenuButton<String>(
              tooltip: 'تظهر للمريض؟',
              icon: Icon(m.portalRole == null ? Icons.share_outlined : Icons.visibility, color: Colors.white),
              initialValue: m.portalRole ?? 'none',
              onSelected: (v) async {
                final role = v == 'none' ? null : v;
                final done = await runAction(
                  context,
                  () => MediaRepo.setPortalRole(m.id, role),
                  success: role == null
                      ? 'الصورة صارت مخفية عن المريض'
                      : 'الصورة تطلع للمريض كـ«${role == 'before' ? 'قبل' : 'بعد'}»',
                );
                if (!done || !mounted) return;
                ref.read(mediaTickProvider.notifier).bump();
                setState(() {
                  _items = [..._items];
                  _items[_index] = m.withPortalRole(role);
                });
              },
              itemBuilder: (_) => const [
                PopupMenuItem(enabled: false, child: Text('تظهر للمريض بصفحته؟')),
                PopupMenuItem(value: 'none', child: Text('لا (مخفية)')),
                PopupMenuItem(value: 'before', child: Text('نعم، كصورة «قبل»')),
                PopupMenuItem(value: 'after', child: Text('نعم، كصورة «بعد»')),
              ],
            ),
          if (profile.isDoctor)
            IconButton(
              tooltip: 'حذف',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final ok = await confirmDialog(
                  context,
                  'حذف الصورة',
                  'سيتم حذف الصورة نهائياً من التخزين. تبقى العملية مسجلة في سجل النشاط.',
                  danger: true,
                  confirm: 'حذف',
                );
                if (!ok || !context.mounted) return;
                final done = await runAction(context, () => MediaRepo.delete(m), success: 'تم حذف الصورة');
                if (!done || !context.mounted) return;
                ref.read(mediaTickProvider.notifier).bump();
                if (_items.length == 1) {
                  Navigator.pop(context);
                } else {
                  setState(() {
                    _items = [..._items]..removeAt(_index);
                    _index = _index.clamp(0, _items.length - 1);
                  });
                }
              },
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _pc,
              physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
              itemCount: _items.length,
              onPageChanged: (i) => setState(() {
                _index = i;
                _zoomed = false;
              }),
              itemBuilder: (_, i) => _ZoomableImage(
                key: ValueKey(_items[i].id),
                media: _items[i],
                onZoomChanged: (z) => setState(() => _zoomed = z),
              ),
            ),
          ),
          Container(
            width: double.infinity,
            color: const Color(0xFF111111),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: SafeArea(
              top: false,
              child: DefaultTextStyle(
                style: const TextStyle(color: Colors.white70, fontSize: 13, fontFamily: 'Tajawal'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        TreatmentStage.name(m.stage),
                        if (m.sessionDate != null) 'جلسة ${Fmt.date(m.sessionDate!)}',
                        if (m.width != null) '\u2066${m.width}×${m.height}\u2069',
                        '\u2066${m.sizeLabel}\u2069',
                        if (m.createdByName != null) 'رفعها: ${m.createdByName}',
                      ].join(' · '),
                    ),
                    if ((m.notes ?? '').isNotEmpty)
                      Padding(padding: const EdgeInsets.only(top: 4), child: Text(m.notes!)),
                    if (m.portalLabel != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'تطلع للمريض بصفحته كصورة «${m.portalLabel}»',
                          style: const TextStyle(color: Color(0xFF6EC6CA)),
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      '${_index + 1} / ${_items.length}',
                      style: const TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ZoomableImage extends StatefulWidget {
  const _ZoomableImage({super.key, required this.media, required this.onZoomChanged});
  final PatientMedia media;
  final ValueChanged<bool> onZoomChanged;
  @override
  State<_ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<_ZoomableImage> {
  final _tc = TransformationController();
  TapDownDetails? _tap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: (d) => _tap = d,
      onDoubleTap: () {
        // نقر مزدوج: تكبير ×2.5 عند موضع النقر أو إرجاع
        if (_tc.value.getMaxScaleOnAxis() > 1.01) {
          _tc.value = Matrix4.identity();
          widget.onZoomChanged(false);
        } else if (_tap != null) {
          final p = _tap!.localPosition;
          _tc.value = Matrix4.identity()
            ..translateByDouble(-p.dx * 1.5, -p.dy * 1.5, 0, 1)
            ..scaleByDouble(2.5, 2.5, 1, 1);
          widget.onZoomChanged(true);
        }
      },
      child: InteractiveViewer(
        transformationController: _tc,
        minScale: 1,
        maxScale: 8,
        onInteractionEnd: (_) => widget.onZoomChanged(_tc.value.getMaxScaleOnAxis() > 1.01),
        child: Center(child: MediaFullImage(media: widget.media)),
      ),
    );
  }
}
