import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../appointments/appointment_form.dart';
import '../appointments/appointment_widgets.dart';
import '../clinical/clinical_tab.dart';
import '../media/media_tab.dart';
import '../portal/portal_screen.dart';
import '../quotes/quotes.dart';
import '../payments/patient_billing_tab.dart';

class PatientDetailScreen extends ConsumerWidget {
  const PatientDetailScreen({super.key, required this.patientId, this.initialTab = 0});
  final String patientId;
  final int initialTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(patientProvider(patientId));
    final profile = ref.watch(currentProfileProvider).value!;
    return async.when(
      loading: () => Scaffold(appBar: AppBar(), body: const LoadingView()),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorView(error: e, onRetry: () => ref.invalidate(patientProvider(patientId))),
      ),
      data: (p) => DefaultTabController(
        length: 5,
        initialIndex: initialTab.clamp(0, 4),
        child: Scaffold(
          appBar: AppBar(
            title: Text(p.fullName),
            actions: [
              if (profile.canEditPatients)
                IconButton(
                  tooltip: 'تعديل',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => context.push('/patients/${p.id}/edit'),
                ),
              if (profile.canEditPatients)
                PopupMenuButton<String>(
                  tooltip: 'خيارات',
                  onSelected: (v) => switch (v) {
                    'quote' => showNewQuoteDialog(context, ref, p),
                    'portal' => showPortalLinkSheet(context, p),
                    'archive' => finishPatientFile(context, p),
                    'unarchive' => reopenPatientFile(context, p),
                    _ => deletePatientFile(context, p),
                  },
                  itemBuilder: (_) => [
                    if (!p.isArchived)
                      const PopupMenuItem(
                        value: 'portal',
                        child: ListTile(leading: Icon(Icons.link), title: Text('رابط المريض')),
                      ),
                    if (profile.isDoctor)
                      const PopupMenuItem(
                        value: 'quote',
                        child: ListTile(leading: Icon(Icons.description_outlined), title: Text('خطة علاج وعرض سعر')),
                      ),
                    if (!p.isArchived)
                      const PopupMenuItem(
                        value: 'archive',
                        child: ListTile(leading: Icon(Icons.task_alt), title: Text('إنهاء ملف المريض')),
                      )
                    else
                      const PopupMenuItem(
                        value: 'unarchive',
                        child: ListTile(
                          leading: Icon(Icons.unarchive_outlined),
                          title: Text('إرجاع الملف للمرضى الحاليين'),
                        ),
                      ),
                    if (profile.canDeletePatients)
                      const PopupMenuItem(
                        value: 'delete',
                        child: ListTile(
                          leading: Icon(Icons.delete_forever_outlined, color: Colors.red),
                          title: Text('حذف المريض نهائياً', style: TextStyle(color: Colors.red)),
                        ),
                      ),
                  ],
                ),
            ],
            bottom: const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.center,
              tabs: [
                Tab(text: 'الملف', icon: Icon(Icons.person_outline)),
                Tab(text: 'السجل السريري', icon: Icon(Icons.assignment_outlined)),
                Tab(text: 'الصور والأشعة', icon: Icon(Icons.photo_library_outlined)),
                Tab(text: 'المواعيد', icon: Icon(Icons.event_outlined)),
                Tab(text: 'الدفعات', icon: Icon(Icons.payments_outlined)),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              _InfoTab(patient: p),
              ClinicalTab(patient: p),
              MediaTab(patient: p),
              _AppointmentsTab(patient: p),
              PatientBillingTab(patient: p),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoTab extends ConsumerWidget {
  const _InfoTab({required this.patient});
  final Patient patient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final p = patient;
    final profile = ref.watch(currentProfileProvider).value!;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        PageBody(
          maxWidth: 900,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 28,
                            backgroundColor: t.colorScheme.primary.withValues(alpha: 0.12),
                            foregroundColor: t.colorScheme.primary,
                            child: Text(
                              p.fullName.characters.first,
                              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(p.fullName, style: t.textTheme.titleLarge),
                                Text(
                                  [
                                    'ملف رقم ${p.fileNo}',
                                    p.gender.label,
                                    if (p.age != null) '${p.age} سنة',
                                    if (p.isArchived) 'ملف منتهي',
                                  ].join(' · '),
                                  style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: () => callPhone(p.phone),
                            icon: const Icon(Icons.call_outlined),
                            label: const Text('اتصال'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () => openWhatsApp(p.phone),
                            icon: const Icon(Icons.chat_outlined),
                            label: const Text('واتساب'),
                          ),
                          if (p.guardianPhone != null)
                            OutlinedButton.icon(
                              onPressed: () => callPhone(p.guardianPhone!),
                              icon: const Icon(Icons.family_restroom),
                              label: const Text('ولي الأمر'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if ((p.medicalNotes ?? '').isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.medical_information, color: AppColors.danger),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'ملاحظات طبية',
                              style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.danger),
                            ),
                            const SizedBox(height: 4),
                            Text(p.medicalNotes!),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (p.isArchived) ...[
                const SizedBox(height: 12),
                Card(
                  color: t.colorScheme.secondaryContainer,
                  child: ListTile(
                    leading: const Icon(Icons.task_alt),
                    title: const Text('ملف منتهي'),
                    subtitle: const Text('ما يطلع بقائمة المرضى ولا بالتذكيرات'),
                    trailing: profile.canEditPatients
                        ? TextButton(onPressed: () => reopenPatientFile(context, p), child: const Text('إرجاع'))
                        : null,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SectionCard(
                title: 'مرحلة العلاج',
                icon: Icons.timeline,
                trailing: profile.canEditPatients
                    ? TextButton.icon(
                        onPressed: () => _changeStage(context, p),
                        icon: const Icon(Icons.swap_vert, size: 18),
                        label: const Text('تغيير'),
                      )
                    : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(TreatmentStage.label(p.stage), style: t.textTheme.titleSmall)),
                        Text(
                          '${(p.progress * 100).round()}%',
                          style: t.textTheme.titleSmall?.copyWith(color: t.colorScheme.primary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(value: p.progress, minHeight: 10),
                    ),
                    const SizedBox(height: 14),
                    _StageStepper(current: p.stage),
                    if (TreatmentStage.isFinal(p.stage) && !p.isArchived && profile.canEditPatients) ...[
                      const SizedBox(height: 12),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: OutlinedButton.icon(
                          onPressed: () => finishPatientFile(context, p),
                          icon: const Icon(Icons.task_alt),
                          label: const Text('العلاج خلص؟ إنهاء ملف المريض'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: 'التفاصيل',
                icon: Icons.info_outline,
                child: Column(
                  children: [
                    InfoRow(label: 'الهاتف', value: p.phone, icon: Icons.phone_outlined),
                    if (p.guardianPhone != null)
                      InfoRow(label: 'ولي الأمر', value: p.guardianPhone!, icon: Icons.family_restroom),
                    InfoRow(label: 'العنوان', value: p.address ?? '—', icon: Icons.place_outlined),
                    InfoRow(
                      label: 'نوع التقويم',
                      value: p.applianceType?.label ?? '—',
                      icon: Icons.medical_services_outlined,
                    ),
                    InfoRow(label: 'الفك', value: p.jaw?.label ?? '—', icon: Icons.unfold_more),
                    InfoRow(
                      label: 'المدة المتوقعة',
                      value: p.expectedDurationMonths == null ? '—' : '${p.expectedDurationMonths} شهر',
                      icon: Icons.hourglass_bottom,
                    ),
                    InfoRow(
                      label: 'تاريخ البدء',
                      value: p.treatmentStartDate == null ? '—' : Fmt.date(p.treatmentStartDate!),
                      icon: Icons.event,
                    ),
                    InfoRow(
                      label: 'الموعد القادم',
                      value: p.nextAppointmentAt == null
                          ? 'لا يوجد'
                          : '${Fmt.relativeDay(p.nextAppointmentAt!)} ${Fmt.time(p.nextAppointmentAt!)}',
                      icon: Icons.event_available,
                    ),
                    InfoRow(
                      label: 'آخر زيارة',
                      value: p.lastVisitAt == null ? '—' : Fmt.date(p.lastVisitAt!),
                      icon: Icons.history,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _changeStage(BuildContext context, Patient p) async {
    final s = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('تغيير مرحلة العلاج'),
        children: [
          for (final st in TreatmentStage.active)
            ListTile(
              leading: CircleAvatar(
                radius: 14,
                child: Text('${TreatmentStage.position(st.id)}', style: const TextStyle(fontSize: 13)),
              ),
              title: Text(st.name),
              selected: st.id == p.stage,
              trailing: st.id == p.stage ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(c, st.id),
            ),
        ],
      ),
    );
    if (s != null && s != p.stage && context.mounted) {
      await runAction(context, () => PatientsRepo.setStage(p.id, s), success: 'تم تحديث المرحلة');
    }
  }
}

class _StageStepper extends StatelessWidget {
  const _StageStepper({required this.current});
  final int current;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final currentPos = TreatmentStage.position(current);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final (i, st) in TreatmentStage.active.indexed.map((e) => (e.$1 + 1, e.$2)))
          Tooltip(
            message: st.name,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: i < currentPos
                    ? t.colorScheme.primary.withValues(alpha: 0.15)
                    : i == currentPos
                    ? t.colorScheme.primary
                    : t.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (i < currentPos) Icon(Icons.check, size: 14, color: t.colorScheme.primary),
                  if (i < currentPos) const SizedBox(width: 4),
                  Text(
                    MediaQuery.sizeOf(context).width < 600 && i != currentPos ? '$i' : '$i. ${st.name}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: i == currentPos ? FontWeight.w700 : FontWeight.w500,
                      color: i == currentPos ? t.colorScheme.onPrimary : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _AppointmentsTab extends ConsumerWidget {
  const _AppointmentsTab({required this.patient});
  final Patient patient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider).value!;
    final async = ref.watch(patientAppointmentsProvider(patient.id));
    return Scaffold(
      floatingActionButton: profile.canManageAppointments
          ? FloatingActionButton.extended(
              heroTag: 'appt-${patient.id}',
              onPressed: () => showAppointmentForm(context, patientId: patient.id, patientName: patient.fullName),
              icon: const Icon(Icons.add),
              label: const Text('حجز موعد'),
            )
          : null,
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e),
        data: (list) {
          if (list.isEmpty) return const EmptyState(message: 'لا توجد مواعيد لهذا المريض', icon: Icons.event_busy);
          final now = Baghdad.now();
          final upcoming = list.where((a) => a.startsAt.isAfter(now)).toList().reversed.toList();
          final past = list.where((a) => !a.startsAt.isAfter(now)).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              PageBody(
                maxWidth: 900,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (upcoming.isNotEmpty) ...[
                      Text('القادمة', style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 8),
                      for (final a in upcoming)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: AppointmentTile(appt: a, showDate: true, showPatient: false),
                        ),
                      const SizedBox(height: 8),
                    ],
                    Text('السابقة (${past.length})', style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 8),
                    for (final a in past)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: AppointmentTile(appt: a, showDate: true, showPatient: false),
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
}

/// إنهاء ملف المريض (بعد ما يخلص علاجه)
Future<void> finishPatientFile(BuildContext context, Patient p) async {
  final reason = TextEditingController(text: 'انتهى العلاج');
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.task_alt, size: 36),
      title: Text('إنهاء ملف ${p.fullName}'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'المريض يختفي من قائمة المرضى والتذكيرات، ومواعيده القادمة تنلغي. '
              'ملفه وصوره ودفعاته تبقى محفوظة، وتكدر ترجعه بأي وقت من «الملفات المنتهية».',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reason,
              decoration: const InputDecoration(labelText: 'السبب (اختياري)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('إنهاء الملف')),
      ],
    ),
  );
  final text = reason.text;
  reason.dispose();
  if (ok == true && context.mounted) {
    await runAction(context, () => PatientsRepo.archive(p.id, text), success: 'تم إنهاء الملف');
  }
}

Future<void> reopenPatientFile(BuildContext context, Patient p) async {
  final ok = await confirmDialog(
    context,
    'إرجاع الملف',
    'يرجع ${p.fullName} لقائمة المرضى الحاليين؟',
    confirm: 'إرجاع',
  );
  if (ok && context.mounted) await runAction(context, () => PatientsRepo.unarchive(p.id), success: 'رجع الملف');
}

/// حذف نهائي: للطبيب فقط، ولمن ما عنده دفعات
Future<void> deletePatientFile(BuildContext context, Patient p) async {
  if (p.paid > 0) {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.info_outline, size: 36),
        title: const Text('ما ينحذف'),
        content: const Text(
          'المريض عنده دفعات مسجلة، وحذفه يخرب حسابات الصندوق والتقارير. '
          'استخدم «إنهاء ملف المريض» حتى يختفي من القوائم ويبقى محفوظ.',
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('تمام'))],
      ),
    );
    return;
  }
  final ok = await confirmDialog(
    context,
    'حذف ${p.fullName} نهائياً',
    'ينحذف الملف وكل المواعيد والجلسات والصور، وما يرجع أبداً.',
    confirm: 'حذف نهائي',
    danger: true,
  );
  if (!ok || !context.mounted) return;
  final done = await runAction(context, () => PatientsRepo.deletePermanently(p.id), success: 'انحذف الملف');
  if (done && context.mounted) context.go('/patients');
}
