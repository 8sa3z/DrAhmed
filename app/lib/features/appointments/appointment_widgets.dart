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
import 'appointment_form.dart';

/// بطاقة موعد مع تغيير الحالة السريع
class AppointmentTile extends ConsumerWidget {
  const AppointmentTile({super.key, required this.appt, this.showDate = false, this.showPatient = true});
  final Appointment appt;
  final bool showDate;
  final bool showPatient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final profile = ref.watch(currentProfileProvider).value;
    final canManage = profile?.canManageAppointments ?? false;
    final faded = appt.status == AppointmentStatus.cancelled;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showAppointmentSheet(context, ref, appt),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 5, color: appt.status.color),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [Text(Fmt.time(appt.startsAt), style: t.textTheme.titleSmall)],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (showPatient)
                        Text(
                          appt.patientName ?? '—',
                          style: t.textTheme.titleSmall?.copyWith(
                            decoration: faded ? TextDecoration.lineThrough : null,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (showDate) Text(Fmt.dateLong(appt.startsAt), style: t.textTheme.bodySmall),
                          StatusChip(
                            label: appt.type.label,
                            color: t.colorScheme.secondary,
                            icon: appt.type.icon,
                            dense: true,
                          ),
                          StatusChip(label: appt.status.label, color: appt.status.color, dense: true),
                        ],
                      ),
                      if ((appt.notes ?? '').isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            appt.notes!,
                            style: t.textTheme.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (canManage && appt.status.isActive)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Center(
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: () => runAction(
                        context,
                        () => AppointmentsRepo.setStatus(appt.id, AppointmentStatus.attended),
                        success: 'تم تسجيل حضور ${appt.patientName ?? ''}',
                      ),
                      icon: const Icon(Icons.how_to_reg, size: 18),
                      label: const Text('حضر'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showAppointmentSheet(BuildContext context, WidgetRef ref, Appointment appt) async {
  final profile = ref.read(currentProfileProvider).value;
  final canManage = profile?.canManageAppointments ?? false;
  await showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) {
      final t = Theme.of(c);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(appt.patientName ?? '', style: t.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text('${Fmt.dateLong(appt.startsAt)} · الساعة ${Fmt.time(appt.startsAt)}'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  StatusChip(label: appt.type.label, color: t.colorScheme.secondary, icon: appt.type.icon),
                  StatusChip(label: appt.status.label, color: appt.status.color),
                ],
              ),
              if ((appt.notes ?? '').isNotEmpty) ...[const SizedBox(height: 12), Text(appt.notes!)],
              if ((appt.cancelReason ?? '').isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('سبب الإلغاء: ${appt.cancelReason}'),
              ],
              const SizedBox(height: 16),
              if (canManage) ...[
                Text('تغيير الحالة', style: t.textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in AppointmentStatus.values)
                      if (s != appt.status)
                        ActionChip(
                          avatar: Icon(Icons.circle, size: 12, color: s.color),
                          label: Text(s.label),
                          onPressed: () async {
                            String? reason;
                            if (s == AppointmentStatus.cancelled) {
                              reason = await askReason(c, 'سبب إلغاء الموعد');
                              if (reason == null) return;
                            }
                            if (!c.mounted) return;
                            final ok = await runAction(
                              c,
                              () => AppointmentsRepo.setStatus(appt.id, s, reason: reason),
                              success: 'تم تحديث الحالة إلى "${s.label}"',
                            );
                            if (ok && c.mounted) Navigator.pop(c);
                          },
                        ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(c);
                        context.push('/patients/${appt.patientId}');
                      },
                      icon: const Icon(Icons.person_outline),
                      label: const Text('ملف المريض'),
                    ),
                  ),
                  if (appt.patientPhone != null) ...[
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: 'اتصال',
                      onPressed: () => callPhone(appt.patientPhone!),
                      icon: const Icon(Icons.call_outlined),
                    ),
                    const SizedBox(width: 4),
                    IconButton.outlined(
                      tooltip: 'واتساب',
                      onPressed: () => openWhatsApp(appt.patientPhone!),
                      icon: const Icon(Icons.chat_outlined),
                    ),
                  ],
                ],
              ),
              if (canManage) ...[
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(c);
                    showAppointmentForm(context, existing: appt);
                  },
                  icon: const Icon(Icons.edit_calendar_outlined),
                  label: const Text('تعديل الموعد'),
                ),
                const SizedBox(height: 4),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                  onPressed: () async {
                    final ok = await confirmDialog(
                      c,
                      'حذف الموعد',
                      'ينحذف موعد ${appt.patientName ?? ''} (${Fmt.dateLong(appt.startsAt)} الساعة ${Fmt.time(appt.startsAt)}) نهائياً. '
                          'إذا المريض بس اعتذر، الأفضل «إلغاء» حتى يبقى بالسجل.',
                      confirm: 'حذف',
                      danger: true,
                    );
                    if (!ok || !c.mounted) return;
                    final done = await runAction(c, () => AppointmentsRepo.delete(appt.id), success: 'انحذف الموعد');
                    if (done) {
                      ref.read(appointmentsTickProvider.notifier).bump();
                      if (c.mounted) Navigator.pop(c);
                    }
                  },
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('حذف الموعد'),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
