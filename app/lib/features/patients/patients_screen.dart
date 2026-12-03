import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';

class PatientsScreen extends ConsumerStatefulWidget {
  const PatientsScreen({super.key, this.initialFollow});
  final String? initialFollow;
  @override
  ConsumerState<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends ConsumerState<PatientsScreen> {
  late PatientFilter _filter = PatientFilter(followUp: widget.initialFollow);
  final _search = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final profile = ref.watch(currentProfileProvider).value!;
    final async = ref.watch(patientsProvider(_filter));

    return Scaffold(
      appBar: AppBar(title: const Text('المرضى'), actions: const [SearchAction()]),
      floatingActionButton: profile.canEditPatients
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/patients/new'),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('مريض جديد'),
            )
          : null,
      body: PageBody(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _search,
                onChanged: (v) {
                  _debounce?.cancel();
                  _debounce = Timer(
                    const Duration(milliseconds: 300),
                    () => setState(() => _filter = _filter.copyWith(query: v)),
                  );
                },
                decoration: InputDecoration(
                  hintText: 'بحث بالاسم أو رقم الهاتف أو رقم الملف',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _search.clear();
                            setState(() => _filter = _filter.copyWith(query: ''));
                          },
                        ),
                ),
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  _FilterMenu<int>(
                    label: 'المرحلة',
                    value: _filter.stage,
                    display: (v) => TreatmentStage.name(v),
                    items: [for (final s in TreatmentStage.active) s.id],
                    onChanged: (v) => setState(() => _filter = _filter.copyWith(stage: () => v)),
                  ),
                  const SizedBox(width: 8),
                  _FilterMenu<ApplianceType>(
                    label: 'نوع التقويم',
                    value: _filter.appliance,
                    display: (v) => v.label,
                    items: ApplianceType.values,
                    onChanged: (v) => setState(() => _filter = _filter.copyWith(appliance: () => v)),
                  ),
                  const SizedBox(width: 8),
                  _FilterMenu<PaymentState>(
                    label: 'حالة الدفع',
                    value: _filter.paymentState,
                    display: (v) => v.label,
                    items: PaymentState.values,
                    onChanged: (v) => setState(() => _filter = _filter.copyWith(paymentState: () => v)),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    label: const Text('فاتهم موعد'),
                    selected: _filter.followUp == 'missed',
                    onSelected: (s) => setState(() => _filter = _filter.copyWith(followUp: () => s ? 'missed' : null)),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    label: const Text('بدون موعد قادم'),
                    selected: _filter.followUp == 'no_upcoming',
                    onSelected: (s) =>
                        setState(() => _filter = _filter.copyWith(followUp: () => s ? 'no_upcoming' : null)),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    avatar: const Icon(Icons.task_alt, size: 18),
                    label: const Text('الملفات المنتهية'),
                    selected: _filter.includeArchived,
                    onSelected: (s) => setState(() => _filter = _filter.copyWith(includeArchived: s)),
                  ),
                  if (_filter.hasFilters) ...[
                    const SizedBox(width: 8),
                    ActionChip(
                      avatar: const Icon(Icons.filter_alt_off, size: 18),
                      label: const Text('مسح الفلاتر'),
                      onPressed: () => setState(() => _filter = PatientFilter(query: _filter.query)),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: async.when(
                loading: () => const LoadingView(),
                error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(patientsProvider(_filter))),
                data: (list) {
                  if (list.isEmpty) {
                    return EmptyState(
                      message: _filter.query.isEmpty && !_filter.hasFilters
                          ? 'لا يوجد مرضى بعد'
                          : 'لا توجد نتائج مطابقة',
                      icon: Icons.person_off_outlined,
                    );
                  }
                  return RefreshIndicator(
                    onRefresh: () async => ref.invalidate(patientsProvider(_filter)),
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                      itemCount: list.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) => i == 0
                          ? Text(
                              '${list.length} مريض',
                              style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
                            )
                          : PatientCard(patient: list[i - 1]),
                    ),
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

class _FilterMenu<T> extends StatelessWidget {
  const _FilterMenu({
    required this.label,
    required this.value,
    required this.display,
    required this.items,
    required this.onChanged,
  });
  final String label;
  final T? value;
  final String Function(T) display;
  final List<T> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(onPressed: () => onChanged(null), child: const Text('الكل')),
        for (final it in items) MenuItemButton(onPressed: () => onChanged(it), child: Text(display(it))),
      ],
      builder: (context, ctrl, _) => FilterChip(
        label: Text(value == null ? label : '$label: ${display(value as T)}'),
        selected: value != null,
        avatar: const Icon(Icons.arrow_drop_down, size: 18),
        onSelected: (_) => ctrl.isOpen ? ctrl.close() : ctrl.open(),
      ),
    );
  }
}

class PatientCard extends StatelessWidget {
  const PatientCard({super.key, required this.patient});
  final Patient patient;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final p = patient;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/patients/${p.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: t.colorScheme.primary.withValues(alpha: 0.12),
                    foregroundColor: t.colorScheme.primary,
                    child: Text(p.fullName.characters.first, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.fullName, style: t.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(
                          ['ملف ${p.fileNo}', if (p.age != null) '${p.age} سنة', p.phone].join(' · '),
                          style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  if (p.paymentState != PaymentState.noPlan)
                    StatusChip(label: p.paymentState.label, color: p.paymentState.color, dense: true),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${TreatmentStage.name(p.stage)}${p.applianceType != null ? ' · ${p.applianceType!.label}' : ''}',
                          style: t.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(value: p.progress, minHeight: 6),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text('${(p.progress * 100).round()}%', style: t.textTheme.labelMedium),
                ],
              ),
              if (p.nextAppointmentAt != null || p.missedWithoutRebook) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      p.missedWithoutRebook ? Icons.event_busy : Icons.event,
                      size: 16,
                      color: t.colorScheme.outline,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      p.nextAppointmentAt != null
                          ? 'الموعد القادم: ${Fmt.relativeDay(p.nextAppointmentAt!)} ${Fmt.time(p.nextAppointmentAt!)}'
                          : 'فاته موعد ${Fmt.date(p.lastNoShowAt!)}',
                      style: t.textTheme.bodySmall,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
