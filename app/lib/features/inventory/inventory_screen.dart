import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/inventory_repo.dart';
import '../../models/inventory.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';
import 'inventory_dialogs.dart';

/// المخزن والموردين (الطبيب والمساعد)
class InventoryScreen extends StatelessWidget {
  const InventoryScreen({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      initialIndex: initialTab.clamp(0, 3),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المخزن'),
          actions: const [SearchAction()],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.center,
            tabs: [
              Tab(text: 'المواد', icon: Icon(Icons.inventory_2_outlined)),
              Tab(text: 'تحتاج طلب', icon: Icon(Icons.production_quantity_limits)),
              Tab(text: 'الموردين', icon: Icon(Icons.local_shipping_outlined)),
              Tab(text: 'الحركات', icon: Icon(Icons.swap_vert)),
            ],
          ),
        ),
        body: const TabBarView(children: [_ItemsView(), _ReorderView(), _SuppliersView(), _MovesView()]),
      ),
    );
  }
}

String _price(double v, String? cur) => cur == 'USD' ? Fmt.usd(v) : Fmt.iqd(v.round());

Color _moveColor(MoveKind k) => switch (k) {
  MoveKind.purchase => AppColors.success,
  MoveKind.usage => AppColors.info,
  MoveKind.adjustment => AppColors.warning,
};

IconData _moveIcon(MoveKind k) => switch (k) {
  MoveKind.purchase => Icons.south_west,
  MoveKind.usage => Icons.north_east,
  MoveKind.adjustment => Icons.tune,
};

// ───────────────────────── المواد ─────────────────────────

class _ItemsView extends ConsumerStatefulWidget {
  const _ItemsView();
  @override
  ConsumerState<_ItemsView> createState() => _ItemsViewState();
}

class _ItemsViewState extends ConsumerState<_ItemsView> {
  final _search = TextEditingController();
  String? _category;
  bool _lowOnly = false;
  bool _showInactive = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(inventoryProvider);
    final cats = ref.watch(invCategoriesProvider).value ?? const <InvCategory>[];
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'inv-add',
        onPressed: () => _addMenu(context),
        icon: const Icon(Icons.add),
        label: const Text('إضافة'),
      ),
      body: items.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(inventoryProvider)),
        data: (all) {
          final q = Fmt.toWesternDigits(_search.text.trim().toLowerCase());
          final list = all.where((i) {
            if (!_showInactive && !i.isActive) return false;
            if (_category != null && i.categoryId != _category) return false;
            if (_lowOnly && !i.isLow) return false;
            if (q.isEmpty) return true;
            return '${i.name} ${i.variant ?? ''} ${i.brand ?? ''} ${i.supplierName ?? ''}'.toLowerCase().contains(q);
          }).toList();
          final active = all.where((i) => i.isActive);
          final low = active.where((i) => i.isLow).length;
          final out = active.where((i) => i.quantity <= 0).length;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              PageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ResponsiveGrid(
                      minItemWidth: 160,
                      children: [
                        StatTile(
                          label: 'المواد الفعالة',
                          value: Fmt.number(active.length),
                          icon: Icons.inventory_2_outlined,
                        ),
                        StatTile(
                          label: 'تحتاج طلب',
                          value: Fmt.number(low),
                          icon: Icons.production_quantity_limits,
                          color: AppColors.warning,
                          onTap: () => DefaultTabController.of(context).animateTo(1),
                        ),
                        StatTile(
                          label: 'نافدة',
                          value: Fmt.number(out),
                          icon: Icons.remove_shopping_cart_outlined,
                          color: AppColors.danger,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'بحث بالاسم أو الماركة أو المورد',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _search.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'مسح',
                                icon: const Icon(Icons.close),
                                onPressed: () => setState(_search.clear),
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('الكل'),
                          selected: _category == null,
                          onSelected: (_) => setState(() => _category = null),
                        ),
                        for (final c in cats)
                          ChoiceChip(
                            label: Text(c.name),
                            selected: _category == c.id,
                            onSelected: (_) => setState(() => _category = _category == c.id ? null : c.id),
                          ),
                        FilterChip(
                          avatar: const Icon(Icons.warning_amber_rounded, size: 18),
                          label: const Text('القليلة فقط'),
                          selected: _lowOnly,
                          onSelected: (v) => setState(() => _lowOnly = v),
                        ),
                        FilterChip(
                          label: const Text('عرض الموقوفة'),
                          selected: _showInactive,
                          onSelected: (v) => setState(() => _showInactive = v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('${Fmt.number(list.length)} مادة', style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 6),
                    if (list.isEmpty)
                      const EmptyState(message: 'لا توجد مواد مطابقة', icon: Icons.inventory_2_outlined)
                    else
                      for (final i in list)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: ItemCard(item: i),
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

  void _addMenu(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.add_shopping_cart),
              title: const Text('فاتورة شراء (إدخال للمخزن)'),
              subtitle: const Text('تُسجل تلقائياً كمصروف «مواد طبية»'),
              onTap: () {
                Navigator.pop(ctx);
                showPurchaseDialog(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add),
              title: const Text('مادة جديدة'),
              onTap: () {
                Navigator.pop(ctx);
                showItemDialog(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.local_shipping_outlined),
              title: const Text('مورد جديد'),
              onTap: () {
                Navigator.pop(ctx);
                showSupplierDialog(context);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// بطاقة مادة: الكمية مقابل الحد الأدنى + إجراءات سريعة
class ItemCard extends ConsumerWidget {
  const ItemCard({super.key, required this.item});
  final InventoryItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final i = item;
    final color = i.quantity <= 0
        ? AppColors.danger
        : i.isLow
        ? AppColors.warning
        : AppColors.success;
    final ratio = i.minQuantity <= 0 ? 1.0 : (i.quantity / (i.minQuantity * 2)).clamp(0.0, 1.0);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go('/inventory/items/${i.id}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.12),
                child: Icon(Icons.medical_services_outlined, color: color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            i.fullName,
                            style: t.textTheme.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (!i.isActive) ...[
                          const SizedBox(width: 6),
                          const StatusChip(label: 'موقوفة', color: Colors.grey, dense: true),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [i.categoryName, ?i.brand, ?i.supplierName].join(' · '),
                      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 6,
                        color: color,
                        backgroundColor: color.withValues(alpha: 0.12),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(qty(i.quantity), style: t.textTheme.titleLarge?.copyWith(color: color, height: 1.1)),
                  Text(i.unit, style: t.textTheme.bodySmall),
                  Text(
                    'الحد ${qty(i.minQuantity)}',
                    style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.outline),
                  ),
                ],
              ),
              PopupMenuButton<String>(
                tooltip: 'إجراءات',
                onSelected: (v) => _action(context, ref, v),
                itemBuilder: (_) => [
                  if (i.isActive) ...[
                    const PopupMenuItem(
                      value: 'use',
                      child: ListTile(leading: Icon(Icons.outbox_outlined), title: Text('صرف / استخدام')),
                    ),
                    const PopupMenuItem(
                      value: 'buy',
                      child: ListTile(leading: Icon(Icons.add_shopping_cart), title: Text('شراء')),
                    ),
                  ],
                  const PopupMenuItem(
                    value: 'adjust',
                    child: ListTile(leading: Icon(Icons.fact_check_outlined), title: Text('جرد / تسوية')),
                  ),
                  const PopupMenuItem(
                    value: 'edit',
                    child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('تعديل')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _action(BuildContext context, WidgetRef ref, String v) {
    switch (v) {
      case 'use':
        showUsageDialog(context, item);
      case 'buy':
        showPurchaseDialog(context, item: item, supplierId: item.supplierId);
      case 'adjust':
        showAdjustDialog(context, ref, item);
      case 'edit':
        showItemDialog(context, existing: item);
    }
  }
}

// ───────────────────────── تحتاج طلب ─────────────────────────

class _ReorderView extends ConsumerWidget {
  const _ReorderView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(inventoryProvider);
    final suppliers = ref.watch(suppliersProvider).value ?? const <Supplier>[];
    return items.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(inventoryProvider)),
      data: (all) {
        final low = all.where((i) => i.isActive && i.isLow).toList();
        if (low.isEmpty) {
          return const EmptyState(message: 'كل المواد فوق الحد الأدنى 👌', icon: Icons.verified_outlined);
        }
        // تجميع حسب المورد الافتراضي
        final groups = <String?, List<InventoryItem>>{};
        for (final i in low) {
          groups.putIfAbsent(i.supplierId, () => []).add(i);
        }
        final keys = groups.keys.toList()..sort((a, b) => a == null ? 1 : (b == null ? -1 : 0));
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            PageBody(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${Fmt.number(low.length)} مادة وصلت للحد الأدنى أو أقل. الكمية المقترحة توصل المادة لضعف الحد الأدنى.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  for (final k in keys) ...[
                    _SupplierOrderCard(
                      supplier: suppliers.where((s) => s.id == k).firstOrNull,
                      supplierName: groups[k]!.first.supplierName,
                      supplierPhone: groups[k]!.first.supplierPhone,
                      items: groups[k]!,
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SupplierOrderCard extends StatelessWidget {
  const _SupplierOrderCard({
    required this.supplier,
    required this.supplierName,
    required this.supplierPhone,
    required this.items,
  });
  final Supplier? supplier;
  final String? supplierName;
  final String? supplierPhone;
  final List<InventoryItem> items;

  double _need(InventoryItem i) => (i.minQuantity * 2 - i.quantity).clamp(1, double.infinity).ceilToDouble();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final name = supplier?.name ?? supplierName;
    final phone = supplier?.phone ?? supplierPhone;
    final text = orderListText(name ?? 'المورد', items);
    return SectionCard(
      title: name ?? 'بدون مورد محدد',
      icon: Icons.local_shipping_outlined,
      trailing: Text('${items.length} مادة', style: t.textTheme.bodySmall),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final i in items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(
                i.quantity <= 0 ? Icons.error_outline : Icons.warning_amber_rounded,
                color: i.quantity <= 0 ? AppColors.danger : AppColors.warning,
              ),
              title: Text(i.fullName),
              subtitle: Text('المتوفر ${qty(i.quantity)} · الحد ${qty(i.minQuantity)} ${i.unit}'),
              trailing: Text(
                'اطلب ${qty(_need(i))} ${i.unit}',
                style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary),
              ),
              onTap: () => context.go('/inventory/items/${i.id}'),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (phone != null && phone.isNotEmpty)
                FilledButton.icon(
                  onPressed: () => openWhatsApp(phone, text),
                  icon: const Icon(Icons.chat_outlined),
                  label: const Text('إرسال الطلب بالواتساب'),
                ),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: text));
                  if (context.mounted) showSnack(context, 'تم نسخ قائمة الطلب');
                },
                icon: const Icon(Icons.copy_outlined),
                label: const Text('نسخ القائمة'),
              ),
              if (supplier != null)
                OutlinedButton.icon(
                  onPressed: () => showPurchaseDialog(context, supplierId: supplier!.id),
                  icon: const Icon(Icons.add_shopping_cart),
                  label: const Text('وصلت الطلبية؟ سجل الفاتورة'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── الموردين ─────────────────────────

class _SuppliersView extends ConsumerWidget {
  const _SuppliersView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suppliers = ref.watch(suppliersProvider);
    final profile = ref.watch(currentProfileProvider).value;
    final t = Theme.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'sup-add',
        onPressed: () => showSupplierDialog(context),
        icon: const Icon(Icons.add_business_outlined),
        label: const Text('مورد جديد'),
      ),
      body: suppliers.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(suppliersProvider)),
        data: (list) {
          if (list.isEmpty) return const EmptyState(message: 'لا يوجد موردين بعد', icon: Icons.local_shipping_outlined);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              PageBody(
                child: ResponsiveGrid(
                  minItemWidth: 320,
                  children: [
                    for (final s in list)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: AppColors.gold.withValues(alpha: 0.15),
                                    child: const Icon(Icons.local_shipping_outlined, color: AppColors.goldDeep),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(s.name, style: t.textTheme.titleMedium),
                                        if (s.phone != null)
                                          Text(
                                            s.phone!,
                                            textDirection: TextDirection.ltr,
                                            style: t.textTheme.bodySmall,
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (!s.isActive) const StatusChip(label: 'موقوف', color: Colors.grey, dense: true),
                                  IconButton(
                                    tooltip: 'تعديل',
                                    icon: const Icon(Icons.edit_outlined),
                                    onPressed: () => showSupplierDialog(context, existing: s),
                                  ),
                                ],
                              ),
                              if (s.address != null) ...[
                                const SizedBox(height: 8),
                                InfoRow(label: 'العنوان', value: s.address!, icon: Icons.place_outlined),
                              ],
                              const Divider(height: 20),
                              Wrap(
                                spacing: 16,
                                runSpacing: 6,
                                children: [
                                  _kv(t, 'المواد', Fmt.number(s.itemsCount)),
                                  _kv(t, 'الفواتير', Fmt.number(s.purchasesCount)),
                                  if (profile?.isDoctor ?? false)
                                    _kv(t, 'مجموع المشتريات', Fmt.iqd(s.totalPurchasesIqd)),
                                  _kv(t, 'آخر شراء', s.lastPurchaseOn == null ? '—' : Fmt.date(s.lastPurchaseOn!)),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (s.phone != null) ...[
                                    OutlinedButton.icon(
                                      onPressed: () => callPhone(s.phone!),
                                      icon: const Icon(Icons.call_outlined, size: 18),
                                      label: const Text('اتصال'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () => openWhatsApp(s.phone!),
                                      icon: const Icon(Icons.chat_outlined, size: 18),
                                      label: const Text('واتساب'),
                                    ),
                                  ],
                                  OutlinedButton.icon(
                                    onPressed: () => _showSupplierMoves(context, s),
                                    icon: const Icon(Icons.history, size: 18),
                                    label: const Text('المشتريات'),
                                  ),
                                ],
                              ),
                            ],
                          ),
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

  Widget _kv(ThemeData t, String k, String v) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(k, style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
      Text(v, style: t.textTheme.titleSmall),
    ],
  );

  void _showSupplierMoves(BuildContext context, Supplier s) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (ctx, controller) => Consumer(
          builder: (ctx, ref, _) {
            final moves = ref.watch(movesProvider(MovesQuery(supplierId: s.id)));
            return moves.when(
              loading: () => const LoadingView(),
              error: (e, _) => ErrorView(error: e),
              data: (list) => ListView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  Text('مشتريات من ${s.name}', style: Theme.of(ctx).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (list.isEmpty)
                    const EmptyState(message: 'لا توجد مشتريات مسجلة')
                  else
                    for (final m in list) MoveTile(move: m, showItem: true),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

// ───────────────────────── الحركات ─────────────────────────

class _MovesView extends ConsumerStatefulWidget {
  const _MovesView();
  @override
  ConsumerState<_MovesView> createState() => _MovesViewState();
}

class _MovesViewState extends ConsumerState<_MovesView> {
  MoveKind? _kind;

  @override
  Widget build(BuildContext context) {
    final moves = ref.watch(movesProvider(const MovesQuery()));
    return moves.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(movesProvider)),
      data: (all) {
        final list = _kind == null ? all : all.where((m) => m.kind == _kind).toList();
        // تجميع حسب اليوم
        final days = <DateTime, List<StockMove>>{};
        for (final m in list) {
          days.putIfAbsent(m.movedOn, () => []).add(m);
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            PageBody(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('الكل'),
                        selected: _kind == null,
                        onSelected: (_) => setState(() => _kind = null),
                      ),
                      for (final k in MoveKind.values)
                        ChoiceChip(
                          avatar: Icon(_moveIcon(k), size: 18, color: _moveColor(k)),
                          label: Text(k.label),
                          selected: _kind == k,
                          onSelected: (_) => setState(() => _kind = _kind == k ? null : k),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (list.isEmpty) const EmptyState(message: 'لا توجد حركات', icon: Icons.swap_vert),
                  for (final e in days.entries) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 6),
                      child: Text(
                        Fmt.relativeDay(e.key),
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(color: Theme.of(context).colorScheme.primary),
                      ),
                    ),
                    Card(
                      child: Column(
                        children: [
                          for (var i = 0; i < e.value.length; i++) ...[
                            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              child: MoveTile(move: e.value[i], showItem: true),
                            ),
                          ],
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
    );
  }
}

/// سطر حركة مخزون
class MoveTile extends StatelessWidget {
  const MoveTile({super.key, required this.move, this.showItem = false});
  final StockMove move;
  final bool showItem;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final m = move;
    final c = _moveColor(m.kind);
    final sign = m.quantity > 0 ? '+' : '';
    final title = showItem ? (m.itemVariant == null ? m.itemName : '${m.itemName} — ${m.itemVariant}') : m.kind.label;
    final details = <String>[
      if (showItem) m.kind.label,
      if (m.supplierName != null) m.supplierName!,
      if (m.invoiceNo != null) 'فاتورة ${m.invoiceNo}',
      if (m.unitPrice != null) 'سعر الوحدة ${_price(m.unitPrice!, m.currency)}',
      if (m.patientName != null) 'للمريض ${m.patientName}',
      if (m.reason != null) m.reason!,
      if (m.createdByName != null) m.createdByName!,
      if (!showItem) Fmt.date(m.movedOn),
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: c.withValues(alpha: 0.12),
        child: Icon(_moveIcon(m.kind), color: c, size: 20),
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(details.join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '\u2066$sign${qty(m.quantity)}\u2069 ${m.itemUnit ?? ''}',
            style: t.textTheme.titleSmall?.copyWith(color: c),
          ),
          Text('الرصيد ${qty(m.balanceAfter)}', style: t.textTheme.labelSmall),
        ],
      ),
    );
  }
}

// ───────────────────────── تفاصيل مادة ─────────────────────────

class InventoryItemScreen extends ConsumerWidget {
  const InventoryItemScreen({super.key, required this.itemId});
  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(inventoryProvider);
    final t = Theme.of(context);
    return items.when(
      loading: () => const Scaffold(body: LoadingView()),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorView(error: e),
      ),
      data: (all) {
        final i = all.where((x) => x.id == itemId).firstOrNull;
        if (i == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(message: 'المادة غير موجودة'),
          );
        }
        final color = i.quantity <= 0
            ? AppColors.danger
            : i.isLow
            ? AppColors.warning
            : AppColors.success;
        final moves = ref.watch(movesProvider(MovesQuery(itemId: i.id)));
        return Scaffold(
          appBar: AppBar(
            leading: BackButton(onPressed: () => context.canPop() ? context.pop() : context.go('/inventory')),
            title: Text(i.fullName),
            actions: [
              IconButton(
                tooltip: 'تعديل',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => showItemDialog(context, existing: i),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              PageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('الكمية المتوفرة', style: t.textTheme.bodySmall),
                                      Text.rich(
                                        TextSpan(
                                          children: [
                                            TextSpan(
                                              text: qty(i.quantity),
                                              style: t.textTheme.displaySmall?.copyWith(color: color),
                                            ),
                                            TextSpan(text: '  ${i.unit}', style: t.textTheme.titleMedium),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                StatusChip(
                                  label: i.quantity <= 0
                                      ? 'نافدة'
                                      : i.isLow
                                      ? 'تحتاج طلب'
                                      : 'متوفرة',
                                  color: color,
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (i.isActive) ...[
                                  FilledButton.icon(
                                    onPressed: () => showUsageDialog(context, i),
                                    icon: const Icon(Icons.outbox_outlined),
                                    label: const Text('صرف'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => showPurchaseDialog(context, item: i, supplierId: i.supplierId),
                                    icon: const Icon(Icons.add_shopping_cart),
                                    label: const Text('شراء'),
                                  ),
                                ],
                                OutlinedButton.icon(
                                  onPressed: () => showAdjustDialog(context, ref, i),
                                  icon: const Icon(Icons.fact_check_outlined),
                                  label: const Text('جرد'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SectionCard(
                      title: 'معلومات المادة',
                      icon: Icons.info_outline,
                      child: Column(
                        children: [
                          InfoRow(label: 'الصنف', value: i.categoryName, icon: Icons.category_outlined),
                          if (i.brand != null) InfoRow(label: 'الماركة', value: i.brand!, icon: Icons.sell_outlined),
                          InfoRow(
                            label: 'الحد الأدنى',
                            value: '${qty(i.minQuantity)} ${i.unit}',
                            icon: Icons.low_priority,
                          ),
                          if (i.supplierName != null)
                            InfoRow(label: 'المورد', value: i.supplierName!, icon: Icons.local_shipping_outlined),
                          if (i.lastUnitPrice != null)
                            InfoRow(
                              label: 'آخر سعر شراء',
                              value: '${_price(i.lastUnitPrice!, i.lastPriceCurrency)} / ${i.unit}',
                              icon: Icons.payments_outlined,
                            ),
                          if (i.notes != null) InfoRow(label: 'ملاحظات', value: i.notes!, icon: Icons.notes),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    SectionCard(
                      title: 'سجل الحركات',
                      icon: Icons.history,
                      child: moves.when(
                        loading: () => const LoadingView(),
                        error: (e, _) => ErrorView(error: e),
                        data: (list) => list.isEmpty
                            ? const EmptyState(message: 'لا توجد حركات بعد')
                            : Column(children: [for (final m in list) MoveTile(move: m)]),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
