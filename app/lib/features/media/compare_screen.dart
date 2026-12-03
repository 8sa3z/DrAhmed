import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../data/media_repo.dart';
import '../../models/media.dart';
import '../../widgets/common.dart';
import 'media_widgets.dart';
import 'social_collage.dart';

enum CompareMode { sideBySide, slider }

/// مقارنة قبل/بعد: صورتين جنب بعض، أو سلايدر سحب فوق بعض
class CompareScreen extends ConsumerStatefulWidget {
  const CompareScreen({super.key, required this.patientId, this.initialAfter});
  final String patientId;
  final PatientMedia? initialAfter;
  @override
  ConsumerState<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends ConsumerState<CompareScreen> {
  PatientMedia? _before;
  PatientMedia? _after;
  CompareMode _mode = CompareMode.sideBySide;
  double _split = 0.5;

  void _initDefaults(List<PatientMedia> all) {
    if (_after != null || all.isEmpty) return;
    _after = widget.initialAfter ?? all.first;
    // "قبل" الافتراضية: أقدم صورة من نفس النوع
    final sameKind = all.where((m) => m.kind == _after!.kind && m.id != _after!.id).toList();
    _before = sameKind.isNotEmpty ? sameKind.last : all.where((m) => m.id != _after!.id).lastOrNull;
  }

  Future<void> _pick(bool before, List<PatientMedia> all) async {
    final current = before ? _before : _after;
    final chosen = await showModalBottomSheet<PatientMedia>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(c).height * 0.7,
          child: GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 140,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: all.length,
            itemBuilder: (_, i) => Column(
              children: [
                Expanded(
                  child: MediaThumb(
                    media: all[i],
                    selected: all[i].id == current?.id,
                    onTap: () => Navigator.pop(c, all[i]),
                  ),
                ),
                Text(Fmt.dateNumeric(all[i].takenOn), style: const TextStyle(fontSize: 11)),
              ],
            ),
          ),
        ),
      ),
    );
    if (chosen != null) setState(() => before ? _before = chosen : _after = chosen);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(patientMediaProvider(widget.patientId));
    // نحدد الصورتين قبل بناء شريط العنوان حتى يظهر زر «صورة للنشر»
    final loaded = async.value;
    if (loaded != null && loaded.length >= 2) _initDefaults(loaded);
    return Scaffold(
      appBar: AppBar(
        title: const Text('مقارنة قبل / بعد'),
        actions: [
          if (_before != null && _after != null)
            TextButton.icon(
              onPressed: () => showSocialCollage(context, _before!, _after!),
              icon: const Icon(Icons.auto_awesome_outlined),
              label: const Text('صورة للنشر'),
            ),
        ],
      ),
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e),
        data: (all) {
          if (all.length < 2) return const EmptyState(message: 'تحتاج صورتين على الأقل للمقارنة', icon: Icons.compare);
          _initDefaults(all);
          final b = _before!, a = _after!;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: _Picker(label: 'قبل', media: b, onTap: () => _pick(true, all)),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'تبديل',
                      onPressed: () => setState(() {
                        _before = a;
                        _after = b;
                      }),
                      icon: const Icon(Icons.swap_horiz),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _Picker(label: 'بعد', media: a, onTap: () => _pick(false, all)),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: SegmentedButton<CompareMode>(
                  segments: const [
                    ButtonSegment(
                      value: CompareMode.sideBySide,
                      icon: Icon(Icons.view_column_outlined),
                      label: Text('جنب بعض'),
                    ),
                    ButtonSegment(value: CompareMode.slider, icon: Icon(Icons.compare), label: Text('سلايدر')),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (s) => setState(() => _mode = s.first),
                ),
              ),
              Expanded(
                child: Container(
                  color: Colors.black,
                  child: _mode == CompareMode.sideBySide
                      ? Row(
                          children: [
                            Expanded(
                              child: _Labeled(label: 'قبل', media: b),
                            ),
                            const VerticalDivider(width: 2, color: Colors.white24),
                            Expanded(
                              child: _Labeled(label: 'بعد', media: a),
                            ),
                          ],
                        )
                      : _SliderCompare(
                          before: b,
                          after: a,
                          split: _split,
                          onChanged: (v) => setState(() => _split = v),
                        ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Picker extends StatelessWidget {
  const _Picker({required this.label, required this.media, required this.onTap});
  final String label;
  final PatientMedia media;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
      child: Row(
        children: [
          MediaThumb(media: media, size: 40, showLabel: false),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(
                  '${media.kind.label} · ${Fmt.date(media.takenOn)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Labeled extends StatelessWidget {
  const _Labeled({required this.label, required this.media});
  final String label;
  final PatientMedia media;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: InteractiveViewer(
          maxScale: 6,
          child: Center(child: MediaFullImage(media: media)),
        ),
      ),
      PositionedDirectional(top: 10, start: 10, child: _Badge('$label · ${Fmt.date(media.takenOn)}')),
    ],
  );
}

class _Badge extends StatelessWidget {
  const _Badge(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(20)),
    child: Text(
      text,
      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
    ),
  );
}

class _SliderCompare extends StatelessWidget {
  const _SliderCompare({required this.before, required this.after, required this.split, required this.onChanged});
  final PatientMedia before;
  final PatientMedia after;
  final double split;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    // اتجاه ثابت: "قبل" يسار و"بعد" يمين ليسهل السحب
    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, c) {
          final x = c.maxWidth * split;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (d) => onChanged((d.localPosition.dx / c.maxWidth).clamp(0.0, 1.0)),
            onTapDown: (d) => onChanged((d.localPosition.dx / c.maxWidth).clamp(0.0, 1.0)),
            child: Stack(
              children: [
                Positioned.fill(child: MediaFullImage(media: after)),
                Positioned.fill(
                  child: ClipRect(
                    clipper: _LeftClipper(x),
                    child: MediaFullImage(media: before),
                  ),
                ),
                Positioned(
                  left: x - 1.5,
                  top: 0,
                  bottom: 0,
                  child: Container(width: 3, color: Colors.white),
                ),
                Positioned(
                  left: x - 20,
                  top: c.maxHeight / 2 - 20,
                  child: const CircleAvatar(
                    radius: 20,
                    backgroundColor: Colors.white,
                    child: Icon(Icons.unfold_more, color: Colors.black, size: 22),
                  ),
                ),
                Positioned(left: 10, top: 10, child: _Badge('قبل · ${Fmt.date(before.takenOn)}')),
                Positioned(right: 10, top: 10, child: _Badge('بعد · ${Fmt.date(after.takenOn)}')),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LeftClipper extends CustomClipper<Rect> {
  _LeftClipper(this.x);
  final double x;
  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, x, size.height);
  @override
  bool shouldReclip(_LeftClipper old) => old.x != x;
}
