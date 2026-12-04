import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/repositories.dart';
import '../../widgets/common.dart';

// =====================================================================
// جملة اليوم بالواجهة الرئيسية: قائمة للطبيب وقائمة للكادر.
// كل يوم تطلع جملة، والطبيب يعدل القائمتين من الإعدادات.
// =====================================================================

const _defaultDoctor = [
  'كل ابتسامة تطلع من عيادتك… هي توقيعك',
  'إيدك ترجّع الابتسامة لأصحابها',
  'توكلت على الله… يوم موفق دكتور ( اخوك صابر )',
  'اتعب اليوم حتى باجر تصعد لتاهو',
  'فخور بيك يا دكتور، كمّل ( اخوك صابر )',
];
const _defaultStaff = [
  'لا تنسون تشربون ماي 💧',
  'ابتسموا، اليوم يمشي أسرع 😊',
  'نفس عميق… واليوم يعدّي على خير',
];

enum MottoAudience {
  doctor('doctor', 'جمل الطبيب'),
  staff('staff', 'جمل الكادر');

  const MottoAudience(this.key, this.label);
  final String key;
  final String label;
}

/// القائمة الحالية (من الإعدادات، أو الافتراضية إذا ما موجودة)
List<String> mottosFor(Map<String, Map<String, dynamic>> settings, MottoAudience a) {
  final raw = settings['mottos']?[a.key];
  if (raw is List) {
    final l = raw.whereType<String>().map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    return l;
  }
  return a == MottoAudience.doctor ? _defaultDoctor : _defaultStaff;
}

/// رقم جملة اليوم: يتغير كل يوم بتوقيت بغداد، ويلف على القائمة
int todayMottoIndex(int length) {
  if (length == 0) return -1;
  final d = Baghdad.today();
  final days = DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(2026)).inDays;
  return days % length;
}

/// يفصل التوقيع اللي بين قوسين بآخر الجملة، مثل «( اخوك صابر )»
({String text, String? signature}) splitMotto(String m) {
  final match = RegExp(r'\(\s*([^()]+?)\s*\)\s*$').firstMatch(m);
  if (match == null) return (text: m.trim(), signature: null);
  return (text: m.substring(0, match.start).trim(), signature: match.group(1));
}

final todayMottoProvider = FutureProvider.autoDispose.family<String?, MottoAudience>((ref, a) async {
  final settings = await ref.watch(settingsProvider.future);
  final list = mottosFor(settings, a);
  final i = todayMottoIndex(list.length);
  return i < 0 ? null : list[i];
});

// ---------------------------------------------------------------------
// شاشة تعديل الجمل (الطبيب)
// ---------------------------------------------------------------------
class MottosScreen extends ConsumerWidget {
  const MottosScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(settingsProvider);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('جمل الواجهة'),
          bottom: TabBar(
            tabs: [
              for (final a in MottoAudience.values)
                Tab(text: '${a.label} (${async.whenOrNull(data: (s) => mottosFor(s, a).length) ?? '…'})'),
            ],
          ),
        ),
        body: async.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(settingsProvider)),
          data: (s) => TabBarView(
            children: [for (final a in MottoAudience.values) _MottoList(audience: a, items: mottosFor(s, a))],
          ),
        ),
      ),
    );
  }
}

class _MottoList extends ConsumerWidget {
  const _MottoList({required this.audience, required this.items});
  final MottoAudience audience;
  final List<String> items;

  Future<void> _save(BuildContext context, WidgetRef ref, List<String> next, String ok) async {
    final done = await runAction(
      context,
      () => AdminRepo.updateSetting('mottos', {audience.key: next}),
      success: ok,
    );
    if (done) ref.invalidate(settingsProvider);
  }

  Future<String?> _ask(BuildContext context, {String initial = ''}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(initial.isEmpty ? 'جملة جديدة' : 'تعديل الجملة'),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLines: 3,
          maxLength: 120,
          decoration: const InputDecoration(
            hintText: 'اكتب الجملة',
            helperText: 'تكدر تضيف توقيع بآخرها بين قوسين، مثل ( اخوك صابر )',
            helperMaxLines: 2,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final today = todayMottoIndex(items.length);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: audience.key,
        onPressed: () async {
          final v = await _ask(context);
          if (v == null || v.isEmpty || !context.mounted) return;
          await _save(context, ref, [...items, v], 'انضافت');
        },
        icon: const Icon(Icons.add),
        label: const Text('إضافة جملة'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          PageBody(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  audience == MottoAudience.doctor
                      ? 'تطلع إلك بالواجهة الرئيسية تحت التحية. كل يوم جملة، والإطار الملون هو جملة اليوم.'
                      : 'تطلع للسكرتير والمساعد كتحية: «صباح/مساء الخير… الجملة». كل يوم جملة، والإطار الملون هو جملة اليوم.',
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                if (items.isEmpty)
                  const EmptyState(message: 'ماكو جمل. ضيف جملة حتى تطلع بالواجهة.', icon: Icons.format_quote),
                for (var i = 0; i < items.length; i++)
                  Card(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: i == today
                          ? const BorderSide(color: AppColors.gold, width: 1.6)
                          : BorderSide(color: t.colorScheme.outlineVariant),
                    ),
                    color: i == today ? AppColors.gold.withValues(alpha: 0.06) : null,
                    child: ListTile(
                      leading: CircleAvatar(
                        radius: 13,
                        backgroundColor: i == today ? AppColors.gold : AppColors.gold.withValues(alpha: 0.12),
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: i == today ? Colors.white : AppColors.goldDeep,
                          ),
                        ),
                      ),
                      title: Text(items[i]),
                      subtitle: i == today ? const Text('جملة اليوم') : null,
                      onTap: () async {
                        final v = await _ask(context, initial: items[i]);
                        if (v == null || v.isEmpty || v == items[i] || !context.mounted) return;
                        await _save(context, ref, [...items]..[i] = v, 'انحفظت');
                      },
                      trailing: IconButton(
                        tooltip: 'حذف',
                        icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                        onPressed: () async {
                          if (!await confirmDialog(context, 'حذف الجملة', items[i], danger: true)) return;
                          if (!context.mounted) return;
                          await _save(context, ref, [...items]..removeAt(i), 'انحذفت');
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
