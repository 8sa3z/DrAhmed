import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors.dart';
import '../../core/format.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/push.dart';
import '../../data/notifications_repo.dart';
import '../../data/repositories.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/common.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final profile = ref.watch(currentProfileProvider).value!;
    final settings = ref.watch(settingsProvider).value ?? {};
    final mode = ref.watch(themeModeProvider);
    final idle = (settings['security']?['inactivity_minutes'] as num?)?.toInt() ?? 0;
    final narrow = MediaQuery.sizeOf(context).width < 900;

    return Scaffold(
      appBar: AppBar(title: Text(narrow ? 'المزيد' : 'الإعدادات'), actions: const [SearchAction()]),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PageBody(
            maxWidth: 760,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  child: ListTile(
                    leading: CircleAvatar(child: Icon(profile.role.icon)),
                    title: Text(profile.fullName),
                    subtitle: Text('${profile.role.label} · ${profile.email}'),
                  ),
                ),
                if (narrow && profile.isDoctor) ...[
                  const SizedBox(height: 12),
                  SectionCard(
                    title: 'الإدارة',
                    icon: Icons.admin_panel_settings_outlined,
                    padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.mark_chat_unread_outlined),
                          title: const Text('تذكير المرضى بالواتساب'),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () => context.go('/reminders'),
                        ),
                        ListTile(
                          leading: const Icon(Icons.inventory_2_outlined),
                          title: const Text('المخزن والموردين'),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () => context.go('/inventory'),
                        ),
                        ListTile(
                          leading: const Icon(Icons.insights_outlined),
                          title: const Text('الأرقام'),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () => context.go('/stats'),
                        ),
                        ListTile(
                          leading: const Icon(Icons.account_balance_outlined),
                          title: const Text('المالية والصندوق'),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () => context.go('/finance'),
                        ),
                        ListTile(
                          leading: const Icon(Icons.manage_accounts_outlined),
                          title: const Text('حسابات الكادر'),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () => context.go('/admin/users'),
                        ),
                        ListTile(
                          leading: const Icon(Icons.history),
                          title: const Text('سجل النشاط'),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () => context.go('/admin/audit'),
                        ),
                      ],
                    ),
                  ),
                ],
                if (narrow && profile.isSecretary) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.mark_chat_unread_outlined),
                          title: const Text('تذكير المرضى بالواتساب'),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () => context.go('/reminders'),
                        ),
                        ListTile(
                          leading: const Icon(Icons.receipt_outlined),
                          title: const Text('المصروفات'),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () => context.go('/expenses'),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                SectionCard(
                  title: 'المظهر',
                  icon: Icons.palette_outlined,
                  child: SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(value: ThemeMode.light, label: Text('فاتح'), icon: Icon(Icons.light_mode_outlined)),
                      ButtonSegment(value: ThemeMode.dark, label: Text('ليلي'), icon: Icon(Icons.dark_mode_outlined)),
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('تلقائي'),
                        icon: Icon(Icons.brightness_auto_outlined),
                      ),
                    ],
                    selected: {mode},
                    onSelectionChanged: (s) => ref.read(themeModeProvider.notifier).set(s.first),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.password),
                    title: const Text('تغيير كلمة السر'),
                    subtitle: Text(profile.email, textDirection: TextDirection.ltr, textAlign: TextAlign.end),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => _changePassword(context, profile.email),
                  ),
                ),
                if (profile.canEditSettings) ...[
                  const SizedBox(height: 12),
                  _ClinicInfoCard(clinic: settings['clinic'] ?? const {}),
                ],
                const SizedBox(height: 12),
                SectionCard(
                  title: 'الأمان',
                  icon: Icons.shield_outlined,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        idle == 0
                            ? 'تسجيل الخروج التلقائي: متوقف (الحساب يبقى مفتوح لحد ما تطلع بنفسك)'
                            : 'تسجيل الخروج التلقائي بعد $idle دقيقة من عدم النشاط',
                      ),
                      if (profile.canEditSettings) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final m in const [0, 15, 30, 60, 120, 480])
                              ChoiceChip(
                                label: Text(m == 0 ? 'متوقف' : (m >= 60 ? '${m ~/ 60} ساعة' : '$m د')),
                                selected: idle == m,
                                onSelected: (_) async {
                                  await runAction(
                                    context,
                                    () => AdminRepo.updateSetting('security', {'inactivity_minutes': m}),
                                    success: 'تم الحفظ',
                                  );
                                  ref.invalidate(settingsProvider);
                                },
                              ),
                          ],
                        ),
                      ] else
                        Text('يحددها الطبيب', style: TextStyle(color: t.colorScheme.outline)),
                    ],
                  ),
                ),
                if (profile.isDoctor) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.backup_outlined),
                      title: const Text('النسخ الاحتياطي والاسترجاع'),
                      subtitle: const Text('نسخة تلقائية كل ليلة · تنزيل واسترجاع'),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => context.go('/backup'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.timeline),
                      title: const Text('مراحل العلاج'),
                      subtitle: const Text('إضافة مراحل وترتيبها حسب تسلسل العلاج بعيادتك'),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => context.go('/settings/stages'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.price_change_outlined),
                      title: const Text('قائمة الأسعار'),
                      subtitle: const Text('سعر الحشوة، العصب، القلع، التنظيف وباقي الإجراءات'),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => context.go('/settings/prices'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.format_quote),
                      title: const Text('جمل الواجهة'),
                      subtitle: const Text('جملة اليوم للطبيب، وتحية اليوم للسكرتير والمساعد'),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => context.go('/settings/mottos'),
                    ),
                  ),
                ],
                if (profile.canEditSettings) ...[
                  const SizedBox(height: 12),
                  _TemplatesCard(settings: settings['whatsapp'] ?? const {}),
                ],
                const SizedBox(height: 12),
                SectionCard(
                  title: 'حول التطبيق',
                  icon: Icons.info_outline,
                  padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                  child: Column(
                    children: [
                      ListTile(
                        leading: Image.asset('assets/images/logo.png', width: 36),
                        title: const Text(AppConfig.clinicName),
                        subtitle: const Text('نظام إدارة داخلي للكادر الطبي فقط · الإصدار 1.0'),
                      ),
                      ListTile(
                        leading: const Icon(Icons.privacy_tip_outlined),
                        title: const Text('سياسة الخصوصية'),
                        onTap: () => launchUrl(Uri.parse(AppConfig.privacyPolicyUrl)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: t.colorScheme.error),
                  onPressed: () async {
                    final ok = await confirmDialog(context, 'تسجيل الخروج', 'هل تريد تسجيل الخروج؟', confirm: 'خروج');
                    if (ok) {
                      await AdminRepo.logEvent('logout');
                      await Push.stop();
                      await supa.auth.signOut();
                    }
                  },
                  icon: const Icon(Icons.logout),
                  label: const Text('تسجيل الخروج'),
                ),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// قوالب رسائل الواتساب (الطبيب)
class _TemplatesCard extends ConsumerWidget {
  const _TemplatesCard({required this.settings});
  final Map<String, dynamic> settings;

  static const _items = [
    ('reminder_template', 'تذكير بموعد', Icons.event_note_outlined, MessageTemplates.reminder),
    ('missed_template', 'فاته موعد', Icons.event_busy_outlined, MessageTemplates.missed),
    ('overdue_template', 'قسط متأخر', Icons.schedule_outlined, MessageTemplates.overdue),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SectionCard(
      title: 'رسائل الواتساب',
      icon: Icons.chat_outlined,
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
      child: Column(
        children: [
          for (final (key, label, icon, fallback) in _items)
            ListTile(
              leading: Icon(icon),
              title: Text(label),
              subtitle: Text(
                (settings[key] as String?)?.trim().isNotEmpty == true ? settings[key] as String : fallback,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _edit(context, ref, key, label, (settings[key] as String?) ?? fallback, fallback),
            ),
        ],
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    String key,
    String label,
    String current,
    String fallback,
  ) async {
    final c = TextEditingController(text: current);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('رسالة: $label'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(controller: c, maxLines: 7, minLines: 4),
              const SizedBox(height: 8),
              Text(
                'الكلمات اللي تتبدل تلقائياً: {name} اسم المريض · {date} التاريخ · {time} الوقت · {amount} المبلغ',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => c.text = fallback, child: const Text('الرسالة الأصلية')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    c.dispose();
    if (saved == null || saved.isEmpty || !context.mounted) return;
    await runAction(context, () => AdminRepo.updateSetting('whatsapp', {key: saved}), success: 'تم الحفظ');
    ref.invalidate(settingsProvider);
  }
}

/// تغيير كلمة السر من الموظف نفسه (يتأكد من الحالية أولاً)
Future<void> _changePassword(BuildContext context, String email) async {
  final current = TextEditingController();
  final next = TextEditingController();
  final again = TextEditingController();
  String? error;
  var busy = false;
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setD) {
        Future<void> save() async {
          final cur = Fmt.toWesternDigits(current.text);
          final pw = Fmt.toWesternDigits(next.text);
          if (pw.length < 8) return setD(() => error = 'كلمة السر الجديدة لازم تكون 8 أحرف أو أكثر');
          if (pw != Fmt.toWesternDigits(again.text)) return setD(() => error = 'كلمتا السر غير متطابقتين');
          setD(() {
            busy = true;
            error = null;
          });
          try {
            await supa.auth.signInWithPassword(email: email, password: cur);
          } catch (_) {
            return setD(() {
              busy = false;
              error = 'كلمة السر الحالية غير صحيحة';
            });
          }
          try {
            await supa.auth.updateUser(UserAttributes(password: pw));
            await AdminRepo.logEvent('change_own_password', 'غيّر كلمة السر');
            if (c.mounted) Navigator.pop(c);
            if (context.mounted) showSnack(context, 'تم تغيير كلمة السر');
          } catch (e) {
            setD(() {
              busy = false;
              error = friendlyError(e);
            });
          }
        }

        InputDecoration dec(String l) => InputDecoration(labelText: l);
        return AlertDialog(
          title: const Text('تغيير كلمة السر'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: current,
                  obscureText: true,
                  textDirection: TextDirection.ltr,
                  decoration: dec('كلمة السر الحالية'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: next,
                  obscureText: true,
                  textDirection: TextDirection.ltr,
                  decoration: dec('كلمة السر الجديدة'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: again,
                  obscureText: true,
                  textDirection: TextDirection.ltr,
                  decoration: dec('أعد كتابة الجديدة'),
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
            FilledButton(onPressed: busy ? null : save, child: const Text('حفظ')),
          ],
        );
      },
    ),
  );
  for (final ctl in [current, next, again]) {
    ctl.dispose();
  }
}

/// معلومات العيادة (الطبيب): تطلع بالوصل ورابط المريض
class _ClinicInfoCard extends ConsumerWidget {
  const _ClinicInfoCard({required this.clinic});
  final Map<String, dynamic> clinic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = (clinic['phone'] as String?) ?? '';
    final address = (clinic['address'] as String?) ?? '';
    return SectionCard(
      title: 'معلومات العيادة',
      icon: Icons.local_hospital_outlined,
      trailing: TextButton.icon(
        onPressed: () => _edit(context, ref),
        icon: const Icon(Icons.edit_outlined, size: 18),
        label: const Text('تعديل'),
      ),
      child: Column(
        children: [
          InfoRow(label: 'الهاتف', value: phone.isEmpty ? 'غير مضاف' : phone, icon: Icons.call_outlined),
          InfoRow(label: 'العنوان', value: address.isEmpty ? 'غير مضاف' : address, icon: Icons.place_outlined),
          InfoRow(
            label: 'الدوام',
            value: ((clinic['hours'] as String?) ?? '').isEmpty ? 'غير مضاف' : clinic['hours'] as String,
            icon: Icons.schedule,
          ),
          InfoRow(
            label: 'تذييل الوصل',
            value: (clinic['receipt_footer'] as String?) ?? '',
            icon: Icons.receipt_long_outlined,
          ),
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final phone = TextEditingController(text: (clinic['phone'] as String?) ?? '');
    final address = TextEditingController(text: (clinic['address'] as String?) ?? '');
    final footer = TextEditingController(text: (clinic['receipt_footer'] as String?) ?? '');
    final hours = TextEditingController(text: (clinic['hours'] as String?) ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('معلومات العيادة'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(labelText: 'رقم العيادة (واتساب)', hintText: '07XX XXX XXXX'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: address,
                decoration: const InputDecoration(labelText: 'العنوان'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: hours,
                decoration: const InputDecoration(labelText: 'الدوام', hintText: 'السبت – الخميس · 2:30 – 7:00 مساءً'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: footer,
                decoration: const InputDecoration(labelText: 'جملة بآخر الوصل'),
              ),
              const SizedBox(height: 8),
              const Text('الرقم والعنوان يطلعون بالوصل المطبوع، والرقم والعنوان والدوام يطلعون بصفحة المريض.', style: TextStyle(fontSize: 12)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
        ],
      ),
    );
    final data = {
      'phone': Fmt.toWesternDigits(phone.text.trim()).replaceAll(' ', ''),
      'address': address.text.trim(),
      'receipt_footer': footer.text.trim(),
      'hours': hours.text.trim(),
    };
    for (final ctl in [phone, address, footer, hours]) {
      ctl.dispose();
    }
    if (ok != true || !context.mounted) return;
    await runAction(context, () => AdminRepo.updateSetting('clinic', data), success: 'تم الحفظ');
    ref.invalidate(settingsProvider);
  }
}
