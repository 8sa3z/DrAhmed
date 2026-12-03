import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';

/// مراحل العلاج من قاعدة البيانات؛ تحدّث القائمة المشتركة TreatmentStage عند كل تحميل
final stagesProvider = FutureProvider<List<StageInfo>>((ref) async {
  ref.watch(stagesTickProvider);
  if (ref.watch(sessionProvider) == null) return TreatmentStage.all;
  final rows = await supa.from('treatment_stages').select().order('sort_order', ascending: true);
  final list = rows.map(StageInfo.fromJson).toList();
  TreatmentStage.update(list);
  return list;
});

class StagesRepo {
  static Future<void> add(String name, int? position) =>
      supa.rpc('add_stage', params: {'p_name': name, 'p_position': position});
  static Future<void> rename(int id, String name) => supa.rpc('rename_stage', params: {'p_id': id, 'p_name': name});
  static Future<void> reorder(List<int> ids) => supa.rpc('reorder_stages', params: {'p_ids': ids});
  static Future<String> delete(int id) async => await supa.rpc('delete_stage', params: {'p_id': id}) as String;
  static Future<void> restore(int id) => supa.rpc('restore_stage', params: {'p_id': id});
}

/// شاشة مراحل العلاج (الطبيب): إضافة، تسمية، ترتيب بالسحب أو بالأسهم، حذف
class StagesScreen extends ConsumerStatefulWidget {
  const StagesScreen({super.key});
  @override
  ConsumerState<StagesScreen> createState() => _StagesScreenState();
}

class _StagesScreenState extends ConsumerState<StagesScreen> {
  List<StageInfo>? _local; // ترتيب مؤقت أثناء السحب حتى ما ترجف القائمة

  void _refresh() {
    _local = null;
    ref.read(stagesTickProvider.notifier).bump();
  }

  Future<void> _saveOrder(List<StageInfo> active, List<StageInfo> inactive) async {
    setState(() => _local = [...active, ...inactive]);
    final ok = await runAction(
      context,
      () => StagesRepo.reorder([
        for (final s in [...active, ...inactive]) s.id,
      ]),
    );
    if (mounted) setState(_refresh);
    if (!ok && mounted) showSnack(context, 'ما انحفظ الترتيب', error: true);
  }

  Future<void> _move(List<StageInfo> active, List<StageInfo> inactive, int from, int to) async {
    if (to < 0 || to >= active.length) return;
    final list = [...active];
    final s = list.removeAt(from);
    list.insert(to, s);
    await _saveOrder(list, inactive);
  }

  Future<void> _add(List<StageInfo> active) async {
    final name = TextEditingController();
    int? position; // null = قبل المرحلة الأخيرة
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('مرحلة جديدة'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: name,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'اسم المرحلة', hintText: 'مثال: تنظيف وتلميع'),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<int?>(
                  initialValue: position,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'مكانها'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('قبل المرحلة الأخيرة (تلقائي)')),
                    const DropdownMenuItem(value: 1, child: Text('بالأول (المرحلة 1)')),
                    for (var i = 0; i < active.length; i++)
                      DropdownMenuItem(
                        value: active[i].order + 1,
                        child: Text('بعد: ${i + 1}. ${active[i].name}', overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setD(() => position = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('إضافة')),
          ],
        ),
      ),
    );
    final text = name.text.trim();
    name.dispose();
    if (ok != true || !mounted) return;
    await runAction(context, () => StagesRepo.add(text, position), success: 'انضافت المرحلة');
    if (mounted) setState(_refresh);
  }

  Future<void> _rename(StageInfo s) async {
    final c = TextEditingController(text: s.name);
    final v = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('تغيير اسم المرحلة'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'الاسم'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    c.dispose();
    if (v == null || v.isEmpty || v == s.name || !mounted) return;
    await runAction(context, () => StagesRepo.rename(s.id, v), success: 'تم الحفظ');
    if (mounted) setState(_refresh);
  }

  Future<void> _delete(StageInfo s) async {
    final ok = await confirmDialog(
      context,
      'حذف «${s.name}»',
      'إذا المرحلة مستخدمة بجلسات أو صور قديمة، تنوقف بس (تختفي من الاختيار وتبقى بالسجلات القديمة).',
      confirm: 'حذف',
      danger: true,
    );
    if (!ok || !mounted) return;
    String? result;
    await runAction(context, () async => result = await StagesRepo.delete(s.id));
    if (!mounted) return;
    if (result != null) {
      showSnack(context, result == 'deleted' ? 'انحذفت المرحلة' : 'المرحلة مستخدمة سابقاً، فتوقفت بدل الحذف');
    }
    setState(_refresh);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final async = ref.watch(stagesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('مراحل العلاج'), actions: const [SearchAction()]),
      floatingActionButton: async.hasValue
          ? FloatingActionButton.extended(
              onPressed: () => _add(async.value!.where((s) => s.active).toList()),
              icon: const Icon(Icons.add),
              label: const Text('مرحلة جديدة'),
            )
          : null,
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(stagesProvider)),
        data: (all) {
          final source = _local ?? all;
          final active = source.where((s) => s.active).toList();
          final inactive = source.where((s) => !s.active).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              PageBody(
                maxWidth: 760,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'رتّب المراحل حسب تسلسل العلاج بعيادتك: اسحب من ☰ أو استخدم الأسهم. '
                      'الترتيب يحدد نسبة التقدم بملف كل مريض.',
                      style: t.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        itemCount: active.length,
                        onReorder: (from, to) {
                          if (to > from) to -= 1;
                          _move(active, inactive, from, to);
                        },
                        itemBuilder: (c, i) {
                          final s = active[i];
                          return Material(
                            key: ValueKey(s.id),
                            color: t.colorScheme.surface,
                            child: Column(
                              children: [
                                if (i > 0) const Divider(height: 1),
                                ListTile(
                                  contentPadding: const EdgeInsetsDirectional.only(start: 12, end: 4),
                                  leading: ReorderableDragStartListener(
                                    index: i,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.drag_indicator, color: t.colorScheme.outline),
                                        const SizedBox(width: 6),
                                        CircleAvatar(
                                          radius: 15,
                                          backgroundColor: AppColors.gold.withValues(alpha: 0.15),
                                          child: Text(
                                            '${i + 1}',
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.goldDeep,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  title: Text(s.name),
                                  subtitle: s.kind == 'normal'
                                      ? null
                                      : Text(
                                          s.kind == 'adjustment'
                                              ? 'مرحلة جلسات الشد (التقدم يتحسب حسب الجلسات)'
                                              : 'المرحلة الأخيرة (العلاج منتهي)',
                                          style: t.textTheme.bodySmall,
                                        ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'لفوك',
                                        onPressed: i == 0 ? null : () => _move(active, inactive, i, i - 1),
                                        icon: const Icon(Icons.arrow_upward),
                                      ),
                                      IconButton(
                                        tooltip: 'لجوه',
                                        onPressed: i == active.length - 1
                                            ? null
                                            : () => _move(active, inactive, i, i + 1),
                                        icon: const Icon(Icons.arrow_downward),
                                      ),
                                      PopupMenuButton<String>(
                                        tooltip: 'خيارات',
                                        onSelected: (v) => v == 'rename' ? _rename(s) : _delete(s),
                                        itemBuilder: (_) => [
                                          const PopupMenuItem(value: 'rename', child: Text('تغيير الاسم')),
                                          if (active.length > 1)
                                            const PopupMenuItem(
                                              value: 'delete',
                                              child: Text('حذف', style: TextStyle(color: Colors.red)),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    if (inactive.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Text('مراحل موقوفة', style: t.textTheme.titleSmall),
                      const SizedBox(height: 4),
                      Text('ما تطلع بالاختيار، وتبقى ظاهرة بالجلسات والصور القديمة.', style: t.textTheme.bodySmall),
                      const SizedBox(height: 8),
                      Card(
                        child: Column(
                          children: [
                            for (final s in inactive)
                              ListTile(
                                leading: Icon(Icons.pause_circle_outline, color: t.colorScheme.outline),
                                title: Text(s.name, style: TextStyle(color: t.colorScheme.outline)),
                                trailing: TextButton(
                                  onPressed: () async {
                                    await runAction(context, () => StagesRepo.restore(s.id), success: 'رجعت المرحلة');
                                    if (mounted) setState(_refresh);
                                  },
                                  child: const Text('إرجاع'),
                                ),
                              ),
                          ],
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
