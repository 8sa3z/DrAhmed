import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/clinical_repo.dart';
import '../../data/repositories.dart';
import '../../models/clinical.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

// =====================================================================
// قائمة الأسعار وخطة علاج المريض (طب الأسنان العام)
// =====================================================================

class PriceItem {
  PriceItem({
    required this.id,
    required this.name,
    required this.category,
    required this.price,
    required this.perTooth,
    required this.resultStatus,
    required this.isActive,
    required this.sortOrder,
  });
  final String id;
  final String name;
  final String category;
  final int price;
  final bool perTooth;
  final String? resultStatus;
  final bool isActive;
  final int sortOrder;

  factory PriceItem.fromJson(Map<String, dynamic> j) => PriceItem(
    id: j['id'] as String,
    name: j['name'] as String,
    category: j['category'] as String,
    price: (j['price'] as num).toInt(),
    perTooth: j['per_tooth'] as bool? ?? true,
    resultStatus: j['result_status'] as String?,
    isActive: j['is_active'] as bool? ?? true,
    sortOrder: (j['sort_order'] as num?)?.toInt() ?? 100,
  );
}

const procedureCategories = <String, String>{
  'diagnosis': 'تشخيص',
  'preventive': 'وقاية وتنظيف',
  'restorative': 'حشوات',
  'endo': 'علاج عصب',
  'surgery': 'قلع وجراحة',
  'prosthetic': 'تعويضات وزراعة',
  'cosmetic': 'تجميل',
  'other': 'أخرى',
};

enum TreatmentItemStatus {
  planned('مخطط', AppColors.info, Icons.schedule),
  done('منجز', AppColors.success, Icons.check_circle),
  cancelled('ملغي', Color(0xFF7A7F87), Icons.cancel_outlined);

  const TreatmentItemStatus(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final IconData icon;
}

class TreatmentItem {
  TreatmentItem({
    required this.id,
    required this.name,
    required this.tooth,
    required this.price,
    required this.status,
    required this.notes,
    required this.doneAt,
    required this.createdAt,
  });
  final String id;
  final String name;
  final int? tooth;
  final int price;
  final TreatmentItemStatus status;
  final String? notes;
  final DateTime? doneAt;
  final DateTime createdAt;

  factory TreatmentItem.fromJson(Map<String, dynamic> j) => TreatmentItem(
    id: j['id'] as String,
    name: j['name'] as String,
    tooth: (j['tooth'] as num?)?.toInt(),
    price: (j['price'] as num).toInt(),
    status: TreatmentItemStatus.values.byName(j['status'] as String),
    notes: j['notes'] as String?,
    doneAt: j['done_at'] == null ? null : Baghdad.parseDate(j['done_at'] as String),
    createdAt: DateTime.parse(j['created_at'] as String),
  );
}

final priceListProvider = FutureProvider.autoDispose<List<PriceItem>>((ref) async {
  final rows = await supa.from('price_list').select().order('sort_order').order('name');
  return rows.map(PriceItem.fromJson).toList();
});

final treatmentItemsProvider = FutureProvider.autoDispose.family<List<TreatmentItem>, String>((ref, pid) async {
  final rows = await supa.from('treatment_items').select().eq('patient_id', pid).order('created_at');
  return rows.map(TreatmentItem.fromJson).toList();
});

class TreatmentRepo {
  static Future<void> add(String pid, {String? priceId, String? name, int? tooth, int? price, String? notes}) =>
      supa.rpc(
        'add_treatment_item',
        params: {
          'p_patient_id': pid,
          'p_price_list_id': priceId,
          'p_tooth': tooth,
          'p_price': price,
          'p_notes': notes,
          'p_name': name,
        },
      );
  static Future<void> setStatus(String id, TreatmentItemStatus s) =>
      supa.rpc('set_treatment_item_status', params: {'p_item_id': id, 'p_status': s.name});
  static Future<void> update(String id, int price, String? notes) =>
      supa.rpc('update_treatment_item', params: {'p_item_id': id, 'p_price': price, 'p_notes': notes});
  static Future<void> delete(String id) => supa.rpc('delete_treatment_item', params: {'p_item_id': id});
}

void _refreshPatient(WidgetRef ref, String pid) {
  ref.invalidate(treatmentItemsProvider(pid));
  ref.invalidate(patientBillingProvider(pid));
  ref.invalidate(patientProvider(pid));
  ref.invalidate(patientSessionsProvider(pid));
}

String _toothLabel(int t) => 'سن $t · ${Fdi.name(t)}';

// ---------------------------------------------------------------------
// تبويب خطة العلاج بملف المريض
// ---------------------------------------------------------------------
class TreatmentTab extends ConsumerWidget {
  const TreatmentTab({super.key, required this.patient});
  final Patient patient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final profile = ref.watch(currentProfileProvider).value!;
    final showMoney = !profile.isAssistant;
    final async = ref.watch(treatmentItemsProvider(patient.id));
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showAddTreatmentItem(context, ref, patient, isDoctor: profile.isDoctor),
        icon: const Icon(Icons.add),
        label: const Text('إضافة إجراء'),
      ),
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(treatmentItemsProvider(patient.id))),
        data: (items) {
          if (items.isEmpty) {
            return const EmptyState(
              message: 'ماكو إجراءات بعد.\nاضغط «إضافة إجراء» وسجل اللي يحتاجه المريض: حشوة، عصب، قلع، تنظيف...',
              icon: Icons.medical_services_outlined,
            );
          }
          final planned = items.where((i) => i.status == TreatmentItemStatus.planned).toList();
          final done = items.where((i) => i.status == TreatmentItemStatus.done).toList()
            ..sort((a, b) => (b.doneAt ?? b.createdAt).compareTo(a.doneAt ?? a.createdAt));
          final cancelled = items.where((i) => i.status == TreatmentItemStatus.cancelled).toList();
          final sumPlanned = planned.fold<int>(0, (s, i) => s + i.price);
          final sumDone = done.fold<int>(0, (s, i) => s + i.price);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              PageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _Stat(
                            label: 'مخطط',
                            count: planned.length,
                            amount: showMoney ? sumPlanned : null,
                            color: AppColors.info,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _Stat(
                            label: 'منجز',
                            count: done.length,
                            amount: showMoney ? sumDone : null,
                            color: AppColors.success,
                          ),
                        ),
                        if (showMoney) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: _Stat(
                              label: 'المجموع',
                              count: planned.length + done.length,
                              amount: sumPlanned + sumDone,
                              color: t.colorScheme.primary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (planned.isNotEmpty)
                      SectionCard(
                        title: 'المطلوب (${planned.length})',
                        icon: Icons.schedule,
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                        child: Column(
                          children: [
                            for (final i in planned)
                              _ItemTile(item: i, patient: patient, showMoney: showMoney, profile: profile),
                          ],
                        ),
                      ),
                    if (done.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      SectionCard(
                        title: 'المنجز (${done.length})',
                        icon: Icons.check_circle_outline,
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                        child: Column(
                          children: [
                            for (final i in done)
                              _ItemTile(item: i, patient: patient, showMoney: showMoney, profile: profile),
                          ],
                        ),
                      ),
                    ],
                    if (cancelled.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ExpansionTile(
                        title: Text('الملغي (${cancelled.length})', style: t.textTheme.titleSmall),
                        children: [
                          for (final i in cancelled)
                            _ItemTile(item: i, patient: patient, showMoney: showMoney, profile: profile),
                        ],
                      ),
                    ],
                    if (showMoney) ...[
                      const SizedBox(height: 12),
                      Text(
                        'حساب المريض يتحدث وحده من هاي الخطة. الدفع من تبويب «الدفعات».',
                        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
                        textAlign: TextAlign.center,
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

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.count, required this.amount, required this.color});
  final String label;
  final int count;
  final int? amount;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label · $count', style: t.textTheme.labelLarge?.copyWith(color: color)),
          if (amount != null) ...[
            const SizedBox(height: 4),
            FittedBox(child: Text(Fmt.iqd(amount!), style: t.textTheme.titleMedium)),
          ],
        ],
      ),
    );
  }
}

class _ItemTile extends ConsumerWidget {
  const _ItemTile({required this.item, required this.patient, required this.showMoney, required this.profile});
  final TreatmentItem item;
  final Patient patient;
  final bool showMoney;
  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final i = item;
    Future<void> act(Future<void> Function() f, [String? ok]) async {
      if (await runAction(context, f, success: ok)) _refreshPatient(ref, patient.id);
    }

    final sub = [
      if (i.tooth != null) _toothLabel(i.tooth!),
      if (i.status == TreatmentItemStatus.done && i.doneAt != null) 'انعمل ${Fmt.date(i.doneAt!)}',
      if (i.notes != null) i.notes!,
    ].join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: i.status.color.withValues(alpha: 0.12),
        child: i.tooth != null
            ? Text('${i.tooth}', style: TextStyle(color: i.status.color, fontWeight: FontWeight.w700, fontSize: 13))
            : Icon(i.status.icon, color: i.status.color, size: 20),
      ),
      title: Text(
        i.name,
        style: i.status == TreatmentItemStatus.cancelled
            ? t.textTheme.bodyLarge?.copyWith(decoration: TextDecoration.lineThrough)
            : t.textTheme.bodyLarge,
      ),
      subtitle: sub.isEmpty ? null : Text(sub),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showMoney) Text(Fmt.iqd(i.price), style: t.textTheme.labelLarge),
          if (i.status == TreatmentItemStatus.planned)
            IconButton(
              tooltip: 'انعمل',
              icon: const Icon(Icons.check_circle_outline, color: AppColors.success),
              onPressed: () => act(() => TreatmentRepo.setStatus(i.id, TreatmentItemStatus.done), 'تم ✓'),
            ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'cancel':
                  if (await confirmDialog(context, 'إلغاء الإجراء', 'يتشال «${i.name}» من حساب المريض. متأكد؟')) {
                    await act(() => TreatmentRepo.setStatus(i.id, TreatmentItemStatus.cancelled));
                  }
                case 'planned':
                  await act(() => TreatmentRepo.setStatus(i.id, TreatmentItemStatus.planned));
                case 'edit':
                  if (context.mounted) await _editItem(context, ref, i, patient, profile.isDoctor);
                case 'delete':
                  if (await confirmDialog(context, 'حذف الإجراء', 'ينحذف «${i.name}» نهائياً.', danger: true)) {
                    await act(() => TreatmentRepo.delete(i.id));
                  }
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('تعديل')),
              if (i.status == TreatmentItemStatus.planned) const PopupMenuItem(value: 'cancel', child: Text('إلغاء')),
              if (i.status != TreatmentItemStatus.planned && (profile.isDoctor || i.status == TreatmentItemStatus.cancelled))
                const PopupMenuItem(value: 'planned', child: Text('رجّعه مخطط')),
              if (profile.isDoctor) const PopupMenuItem(value: 'delete', child: Text('حذف')),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> _editItem(BuildContext context, WidgetRef ref, TreatmentItem i, Patient p, bool isDoctor) async {
  final price = TextEditingController(text: i.price.toString());
  final notes = TextEditingController(text: i.notes ?? '');
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(i.name),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: price,
            enabled: isDoctor,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩]'))],
            decoration: InputDecoration(
              labelText: 'السعر',
              suffixText: 'د.ع',
              helperText: isDoctor ? null : 'تغيير السعر للطبيب فقط',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: notes,
            decoration: const InputDecoration(labelText: 'ملاحظة'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final v = int.tryParse(Fmt.toWesternDigits(price.text.trim())) ?? i.price;
  if (await runAction(context, () => TreatmentRepo.update(i.id, v, notes.text), success: 'انحفظ')) {
    _refreshPatient(ref, p.id);
  }
}

// ---------------------------------------------------------------------
// إضافة إجراء: يختار من قائمة الأسعار، ويحدد السن (إذا الإجراء على سن)
// ---------------------------------------------------------------------
Future<void> showAddTreatmentItem(
  BuildContext context,
  WidgetRef ref,
  Patient patient, {
  required bool isDoctor,
  int? tooth,
}) async {
  final list = await ref.read(priceListProvider.future);
  if (!context.mounted) return;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => _AddItemSheet(patient: patient, prices: list.where((p) => p.isActive).toList(), isDoctor: isDoctor, tooth: tooth),
  );
  if (ok == true) _refreshPatient(ref, patient.id);
}

class _AddItemSheet extends StatefulWidget {
  const _AddItemSheet({required this.patient, required this.prices, required this.isDoctor, this.tooth});
  final Patient patient;
  final List<PriceItem> prices;
  final bool isDoctor;
  final int? tooth;
  @override
  State<_AddItemSheet> createState() => _AddItemSheetState();
}

class _AddItemSheetState extends State<_AddItemSheet> {
  PriceItem? _sel;
  final Set<int> _teeth = {};
  final _price = TextEditingController();
  final _notes = TextEditingController();
  final _custom = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.tooth != null) _teeth.add(widget.tooth!);
  }

  void _pick(PriceItem p) => setState(() {
    _sel = p;
    _price.text = p.price.toString();
  });

  Future<void> _save() async {
    final custom = _sel == null;
    if (custom && _custom.text.trim().length < 2) return showSnack(context, 'اختار إجراء أو اكتب اسمه', error: true);
    final needsTooth = custom ? false : _sel!.perTooth;
    if (needsTooth && _teeth.isEmpty) return showSnack(context, 'اختار السن من المخطط', error: true);
    final price = int.tryParse(Fmt.toWesternDigits(_price.text.trim()));
    setState(() => _busy = true);
    final teeth = _teeth.isEmpty ? <int?>[null] : _teeth.toList();
    final ok = await runAction(context, () async {
      for (final tooth in teeth) {
        await TreatmentRepo.add(
          widget.patient.id,
          priceId: _sel?.id,
          name: custom ? _custom.text.trim() : null,
          tooth: tooth,
          price: widget.isDoctor ? price : null,
          notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        );
      }
    }, success: teeth.length > 1 ? 'انضاف على ${teeth.length} أسنان' : 'انضاف');
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final byCat = <String, List<PriceItem>>{};
    for (final p in widget.prices) {
      byCat.putIfAbsent(p.category, () => []).add(p);
    }
    final perTooth = _sel?.perTooth ?? true;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            children: [
              Text('إضافة إجراء · ${widget.patient.fullName}', style: t.textTheme.titleMedium),
              const SizedBox(height: 12),
              for (final e in byCat.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Text(procedureCategories[e.key] ?? e.key, style: t.textTheme.labelLarge),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in e.value)
                      ChoiceChip(
                        label: Text(p.name),
                        selected: _sel?.id == p.id,
                        onSelected: (_) => _pick(p),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              ChoiceChip(
                label: const Text('إجراء ثاني (أكتب اسمه)'),
                selected: _sel == null,
                onSelected: (_) => setState(() {
                  _sel = null;
                  _price.text = '';
                }),
              ),
              if (_sel == null) ...[
                const SizedBox(height: 8),
                TextField(controller: _custom, decoration: const InputDecoration(labelText: 'اسم الإجراء')),
              ],
              if (perTooth) ...[
                const SizedBox(height: 16),
                Text(
                  _teeth.isEmpty ? 'اختار السن (أو أكثر من سن)' : 'الأسنان: ${(_teeth.toList()..sort()).join('، ')}',
                  style: t.textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                ToothPicker(
                  selected: _teeth,
                  deciduous: (widget.patient.age ?? 99) < 12,
                  onToggle: (n) => setState(() => _teeth.contains(n) ? _teeth.remove(n) : _teeth.add(n)),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _price,
                      enabled: widget.isDoctor || _sel == null,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩]'))],
                      decoration: InputDecoration(
                        labelText: _teeth.length > 1 ? 'السعر لكل سن' : 'السعر',
                        suffixText: 'د.ع',
                        helperText: widget.isDoctor ? null : 'من قائمة الأسعار',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(controller: _notes, decoration: const InputDecoration(labelText: 'ملاحظة')),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _busy ? null : _save,
                icon: const Icon(Icons.add),
                label: const Text('إضافة للخطة'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// اختيار الأسنان بترقيم FDI (فك علوي وسفلي)
class ToothPicker extends StatelessWidget {
  const ToothPicker({super.key, required this.selected, required this.onToggle, this.deciduous = false});
  final Set<int> selected;
  final ValueChanged<int> onToggle;
  final bool deciduous;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget row(List<int> teeth) => Directionality(
      textDirection: TextDirection.ltr,
      child: FittedBox(
        child: Row(
          children: [
            for (final n in teeth)
              Padding(
                padding: const EdgeInsets.all(2),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onToggle(n),
                  child: Container(
                    width: 34,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected.contains(n) ? t.colorScheme.primary : t.colorScheme.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: t.colorScheme.outlineVariant),
                    ),
                    child: Text(
                      '$n',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: selected.contains(n) ? t.colorScheme.onPrimary : t.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    return Column(
      children: [
        row(deciduous ? Fdi.upperDeciduous : Fdi.upperPermanent),
        const SizedBox(height: 4),
        row(deciduous ? Fdi.lowerDeciduous : Fdi.lowerPermanent),
        Text('يمين المريض ← → يسار المريض', style: t.textTheme.bodySmall),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// قائمة الأسعار (الطبيب)
// ---------------------------------------------------------------------
class PriceListScreen extends ConsumerWidget {
  const PriceListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final async = ref.watch(priceListProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('قائمة الأسعار')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editPrice(context, ref, null),
        icon: const Icon(Icons.add),
        label: const Text('إجراء جديد'),
      ),
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(priceListProvider)),
        data: (list) {
          final byCat = <String, List<PriceItem>>{};
          for (final p in list) {
            byCat.putIfAbsent(p.category, () => []).add(p);
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              PageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'هاي الأسعار تنحط تلقائياً من تضيف إجراء لخطة علاج المريض. تكدر تغير سعر مريض معين من خطته.',
                      style: t.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    for (final cat in procedureCategories.keys)
                      if (byCat[cat] != null) ...[
                        SectionCard(
                          title: procedureCategories[cat],
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                          child: Column(
                            children: [
                              for (final p in byCat[cat]!)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    p.name,
                                    style: p.isActive ? null : TextStyle(color: t.colorScheme.outline),
                                  ),
                                  subtitle: Text(
                                    [
                                      p.perTooth ? 'لكل سن' : 'للجلسة',
                                      if (!p.isActive) 'موقوف',
                                    ].join(' · '),
                                  ),
                                  trailing: Text(
                                    p.price == 0 ? 'حدد السعر' : Fmt.iqd(p.price),
                                    style: t.textTheme.titleSmall?.copyWith(
                                      color: p.price == 0 ? AppColors.warning : null,
                                    ),
                                  ),
                                  onTap: () => _editPrice(context, ref, p),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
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

Future<void> _editPrice(BuildContext context, WidgetRef ref, PriceItem? p) async {
  final name = TextEditingController(text: p?.name ?? '');
  final price = TextEditingController(text: p == null ? '' : p.price.toString());
  var cat = p?.category ?? 'other';
  var perTooth = p?.perTooth ?? true;
  var active = p?.isActive ?? true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        title: Text(p == null ? 'إجراء جديد' : 'تعديل الإجراء'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: name, decoration: const InputDecoration(labelText: 'الاسم')),
              const SizedBox(height: 12),
              TextField(
                controller: price,
                autofocus: p != null,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩]'))],
                decoration: const InputDecoration(labelText: 'السعر', suffixText: 'د.ع'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: cat,
                decoration: const InputDecoration(labelText: 'القسم'),
                items: [
                  for (final e in procedureCategories.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setS(() => cat = v ?? cat),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('على سن معين'),
                subtitle: const Text('مثل الحشوة والعصب. التنظيف والكشف لا'),
                value: perTooth,
                onChanged: (v) => setS(() => perTooth = v),
              ),
              if (p != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('فعّال'),
                  value: active,
                  onChanged: (v) => setS(() => active = v),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final data = {
    'name': name.text.trim(),
    'price': int.tryParse(Fmt.toWesternDigits(price.text.trim())) ?? 0,
    'category': cat,
    'per_tooth': perTooth,
    'is_active': active,
  };
  final done = await runAction(context, () async {
    if (p == null) {
      await supa.from('price_list').insert(data);
    } else {
      await supa.from('price_list').update(data).eq('id', p.id);
    }
  }, success: 'انحفظ');
  if (done) ref.invalidate(priceListProvider);
}
