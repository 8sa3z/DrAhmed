import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/notifications_repo.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';

/// تذكير المرضى بالواتساب: مواعيد باجر، اللي فاتهم موعد، والأقساط المتأخرة
class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      initialIndex: initialTab.clamp(0, 2),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('التذكيرات'),
          actions: const [SearchAction()],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.center,
            tabs: [
              Tab(text: 'مواعيد باجر', icon: Icon(Icons.event_note_outlined)),
              Tab(text: 'فاتهم موعد', icon: Icon(Icons.event_busy_outlined)),
              Tab(text: 'أقساط متأخرة', icon: Icon(Icons.schedule_outlined)),
            ],
          ),
        ),
        body: const TabBarView(children: [_TomorrowView(), _MissedView(), _OverdueView()]),
      ),
    );
  }
}

String _template(WidgetRef ref, String key, String fallback) {
  final v = ref.watch(settingsProvider).value?['whatsapp']?[key];
  return v is String && v.trim().isNotEmpty ? v : fallback;
}

/// آخر رسالة من نوع معين لمريض (أو لموعد)
SentMessage? _lastSent(List<SentMessage> log, String patientId, String kind, {String? appointmentId, int days = 14}) {
  final since = Baghdad.now().subtract(Duration(days: days));
  for (final m in log) {
    if (m.patientId != patientId || m.kind != kind || m.sentAt.isBefore(since)) continue;
    if (appointmentId != null && m.appointmentId != appointmentId) continue;
    return m;
  }
  return null;
}

class _Intro extends StatelessWidget {
  const _Intro({required this.total, required this.sent, required this.text});
  final int total;
  final int sent;
  final String text;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final done = total > 0 && sent >= total;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: (done ? AppColors.success : AppColors.gold).withValues(alpha: 0.15),
              child: Icon(
                done ? Icons.check : Icons.chat_outlined,
                color: done ? AppColors.success : AppColors.goldDeep,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: t.textTheme.bodyMedium)),
            const SizedBox(width: 8),
            Text('\u2066$sent / $total\u2069', style: t.textTheme.titleLarge?.copyWith(color: t.colorScheme.primary)),
          ],
        ),
      ),
    );
  }
}

/// سطر مريض مع زر إرسال واتساب يفتح الرسالة جاهزة ويسجل الإرسال
class _ReminderTile extends ConsumerWidget {
  const _ReminderTile({
    required this.patientId,
    required this.name,
    required this.phone,
    required this.subtitle,
    required this.message,
    required this.kind,
    this.appointmentId,
    this.sent,
    this.leading,
  });
  final String patientId;
  final String name;
  final String? phone;
  final String subtitle;
  final String message;
  final String kind;
  final String? appointmentId;
  final SentMessage? sent;
  final Widget? leading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final canSend = ref.watch(currentProfileProvider).value?.canSendWhatsApp ?? false;
    final s = sent;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          children: [
            leading ?? CircleAvatar(child: Text(name.characters.first)),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                onTap: () => context.go('/patients/$patientId'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: t.textTheme.titleSmall),
                    Text(subtitle, style: t.textTheme.bodySmall),
                    if (s != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '✓ أُرسل ${Fmt.relativeDay(s.sentAt)} ${Fmt.time(s.sentAt)}${s.sentByName == null ? '' : ' · ${s.sentByName}'}',
                          style: t.textTheme.labelSmall?.copyWith(color: AppColors.success),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (canSend && phone != null && phone!.isNotEmpty)
              s == null
                  ? FilledButton.icon(
                      onPressed: () => _send(context, ref),
                      icon: const Icon(Icons.chat_outlined, size: 18),
                      label: const Text('إرسال'),
                    )
                  : OutlinedButton.icon(
                      onPressed: () => _send(context, ref),
                      icon: const Icon(Icons.replay, size: 18),
                      label: const Text('مرة ثانية'),
                    ),
          ],
        ),
      ),
    );
  }

  Future<void> _send(BuildContext context, WidgetRef ref) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _PreviewDialog(name: name, phone: phone!, message: message),
    );
    if (text == null) return;
    await openWhatsApp(phone!, text);
    try {
      await NotificationsRepo.logMessage(patientId, kind, appointmentId: appointmentId);
      ref.read(messagesTickProvider.notifier).bump();
    } catch (e) {
      if (context.mounted) showSnack(context, 'انفتح الواتساب، بس ما انحفظ بالسجل', error: true);
    }
  }
}

class _PreviewDialog extends StatefulWidget {
  const _PreviewDialog({required this.name, required this.phone, required this.message});
  final String name;
  final String phone;
  final String message;
  @override
  State<_PreviewDialog> createState() => _PreviewDialogState();
}

class _PreviewDialogState extends State<_PreviewDialog> {
  late final _c = TextEditingController(text: widget.message);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('رسالة إلى ${widget.name}'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.phone, textDirection: TextDirection.ltr, textAlign: TextAlign.end),
            const SizedBox(height: 10),
            TextField(controller: _c, maxLines: 7, minLines: 4),
            const SizedBox(height: 6),
            Text('تكدر تعدل الرسالة قبل الإرسال', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context, _c.text.trim()),
          icon: const Icon(Icons.send),
          label: const Text('فتح الواتساب'),
        ),
      ],
    );
  }
}

Widget _list(BuildContext context, List<Widget> children) => ListView(
  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
  children: [
    PageBody(
      maxWidth: 820,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final c in children) Padding(padding: const EdgeInsets.only(bottom: 8), child: c)],
      ),
    ),
  ],
);

// ───────────────────── مواعيد باجر ─────────────────────

class _TomorrowView extends ConsumerWidget {
  const _TomorrowView();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tomorrow = Baghdad.today().add(const Duration(days: 1));
    final appts = ref.watch(appointmentsInRangeProvider(DateRange(tomorrow, tomorrow.add(const Duration(days: 1)))));
    final log = ref.watch(recentMessagesProvider).value ?? const <SentMessage>[];
    final tpl = _template(ref, 'reminder_template', MessageTemplates.reminder);
    return appts.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(appointmentsInRangeProvider)),
      data: (all) {
        final list = all
            .where((a) => a.status == AppointmentStatus.booked || a.status == AppointmentStatus.confirmed)
            .toList();
        if (list.isEmpty) {
          return const EmptyState(message: 'ماكو مواعيد باجر', icon: Icons.event_available);
        }
        final sentCount = list
            .where((a) => _lastSent(log, a.patientId, 'appointment_reminder', appointmentId: a.id) != null)
            .length;
        return _list(context, [
          _Intro(
            total: list.length,
            sent: sentCount,
            text: 'مواعيد ${Fmt.dateLong(tomorrow)}. اضغط «إرسال» حتى ينفتح الواتساب والرسالة جاهزة.',
          ),
          for (final a in list)
            _ReminderTile(
              patientId: a.patientId,
              name: a.patientName ?? '—',
              phone: a.patientPhone,
              subtitle:
                  '${Fmt.time(a.startsAt)} · ${a.type.label}${a.status == AppointmentStatus.confirmed ? ' · مؤكد' : ''}',
              message: MessageTemplates.fill(tpl, name: a.patientName ?? '', at: a.startsAt),
              kind: 'appointment_reminder',
              appointmentId: a.id,
              sent: _lastSent(log, a.patientId, 'appointment_reminder', appointmentId: a.id),
              leading: CircleAvatar(
                backgroundColor: AppColors.info.withValues(alpha: 0.12),
                child: Text(
                  Fmt.time(a.startsAt).split(' ').first,
                  style: const TextStyle(fontSize: 12, color: AppColors.info, fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ]);
      },
    );
  }
}

// ───────────────────── فاتهم موعد ─────────────────────

class _MissedView extends ConsumerWidget {
  const _MissedView();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final patients = ref.watch(patientsProvider(const PatientFilter()));
    final log = ref.watch(recentMessagesProvider).value ?? const <SentMessage>[];
    final tpl = _template(ref, 'missed_template', MessageTemplates.missed);
    return patients.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(patientsProvider)),
      data: (all) {
        final list = all.where((p) => p.missedWithoutRebook).toList();
        if (list.isEmpty) {
          return const EmptyState(message: 'كل اللي فاتهم موعد حجزوا من جديد 👌', icon: Icons.verified_outlined);
        }
        final sentCount = list.where((p) => _lastSent(log, p.id, 'missed_appointment', days: 7) != null).length;
        return _list(context, [
          _Intro(total: list.length, sent: sentCount, text: 'مرضى ما حضروا موعدهم الأخير وما حجزوا موعد جديد.'),
          for (final p in list)
            _ReminderTile(
              patientId: p.id,
              name: p.fullName,
              phone: p.guardianPhone ?? p.phone,
              subtitle: 'فاته موعد ${p.lastNoShowAt == null ? '' : Fmt.date(p.lastNoShowAt!)}',
              message: MessageTemplates.fill(tpl, name: p.fullName),
              kind: 'missed_appointment',
              sent: _lastSent(log, p.id, 'missed_appointment', days: 7),
              leading: CircleAvatar(
                backgroundColor: AppColors.warning.withValues(alpha: 0.14),
                child: const Icon(Icons.event_busy, color: AppColors.warning),
              ),
            ),
        ]);
      },
    );
  }
}

// ───────────────────── أقساط متأخرة ─────────────────────

class _OverdueView extends ConsumerWidget {
  const _OverdueView();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final patients = ref.watch(overduePatientsProvider);
    final log = ref.watch(recentMessagesProvider).value ?? const <SentMessage>[];
    final tpl = _template(ref, 'overdue_template', MessageTemplates.overdue);
    return patients.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(overduePatientsProvider)),
      data: (list) {
        if (list.isEmpty) {
          return const EmptyState(message: 'ماكو أقساط متأخرة 👌', icon: Icons.verified_outlined);
        }
        final sentCount = list.where((p) => _lastSent(log, p.id, 'overdue_payment', days: 7) != null).length;
        return _list(context, [
          _Intro(
            total: list.length,
            sent: sentCount,
            text: 'مرضى عليهم أقساط فات موعدها. «أُرسل» يعني تذكروا خلال آخر 7 أيام.',
          ),
          for (final p in list)
            _ReminderTile(
              patientId: p.id,
              name: p.fullName,
              phone: p.guardianPhone ?? p.phone,
              subtitle:
                  '${p.overdueCount} ${p.overdueCount == 1 ? 'قسط متأخر' : 'أقساط متأخرة'} · ${Fmt.iqd(p.overdueAmount)}',
              message: MessageTemplates.fill(tpl, name: p.fullName, amount: p.overdueAmount),
              kind: 'overdue_payment',
              sent: _lastSent(log, p.id, 'overdue_payment', days: 7),
              leading: CircleAvatar(
                backgroundColor: AppColors.danger.withValues(alpha: 0.12),
                child: const Icon(Icons.schedule, color: AppColors.danger),
              ),
            ),
        ]);
      },
    );
  }
}
