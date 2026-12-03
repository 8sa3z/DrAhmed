import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

/// رابط المريض الخاص (يفتح بدون حساب): الموعد القادم، المرحلة، المتبقي والقسط القادم
final _portalProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, String>((ref, token) async {
  final r = await supa.rpc('portal_info', params: {'p_token': token});
  return r == null ? null : (r as Map).cast<String, dynamic>();
});

class PortalScreen extends ConsumerWidget {
  const PortalScreen({super.key, required this.token});
  final String token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final info = ref.watch(_portalProvider(token));
    return Scaffold(
      backgroundColor: AppColors.lightBg,
      body: SafeArea(
        child: info.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(_portalProvider(token))),
          data: (d) {
            if (d == null) {
              return const EmptyState(
                message: 'الرابط غير صالح أو انتهى. تواصل مع العيادة حتى يدزولك رابط جديد.',
                icon: Icons.link_off,
              );
            }
            final clinic = (d['clinic'] as Map?)?.cast<String, dynamic>() ?? {};
            final next = d['next_appointment'] == null ? null : Baghdad.parseInstant(d['next_appointment'] as String);
            final pos = (d['stage_position'] as num?)?.toInt() ?? 0;
            final count = (d['stage_count'] as num?)?.toInt() ?? 0;
            final progress = d['is_final'] == true ? 1.0 : (count == 0 ? 0.0 : ((pos - 1) / count).clamp(0.0, 1.0));
            final total = (d['total_cost'] as num?)?.toInt();
            final remaining = (d['remaining'] as num?)?.toInt();
            final inst = (d['next_installment'] as Map?)?.cast<String, dynamic>();
            final phone = (clinic['phone'] as String?) ?? '';
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                PageBody(
                  maxWidth: 560,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [AppColors.charcoal, AppColors.charcoalDeep]),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          children: [
                            ClipOval(child: Image.asset('assets/images/logo.png', width: 64, height: 64)),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'أهلاً ${d['first_name']} 👋',
                                    style: t.textTheme.titleLarge?.copyWith(color: AppColors.goldBright),
                                  ),
                                  Text(
                                    (clinic['name'] as String?) ?? AppConfig.clinicName,
                                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      _Card(
                        icon: Icons.event_available,
                        title: 'موعدك القادم',
                        child: Text(
                          next == null
                              ? 'ماكو موعد محجوز. تواصل مع العيادة حتى تحجز.'
                              : '${Fmt.dateLong(next)}\nالساعة ${Fmt.time(next)}',
                          style: t.textTheme.titleMedium?.copyWith(height: 1.6),
                        ),
                      ),
                      _Card(
                        icon: Icons.timeline,
                        title: 'مرحلة العلاج',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('${d['stage'] ?? ''}', style: t.textTheme.titleMedium),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(value: progress, minHeight: 10),
                            ),
                            const SizedBox(height: 4),
                            Text('${(progress * 100).round()}% من العلاج', style: t.textTheme.bodySmall),
                          ],
                        ),
                      ),
                      if (total != null)
                        _Card(
                          icon: Icons.payments_outlined,
                          title: 'الحساب',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _Line('المتبقي', Fmt.iqd(remaining ?? 0), strong: true),
                              if (inst != null) ...[
                                const SizedBox(height: 6),
                                _Line('القسط القادم', Fmt.iqd((inst['amount'] as num).toInt())),
                                _Line('موعده', Fmt.date(Baghdad.parseDate(inst['due_date'] as String))),
                              ] else if ((remaining ?? 0) == 0)
                                const Padding(
                                  padding: EdgeInsets.only(top: 6),
                                  child: Text('الحساب مسدد بالكامل ✓', style: TextStyle(color: AppColors.success)),
                                ),
                            ],
                          ),
                        ),
                      if (phone.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () => openWhatsApp(phone),
                                icon: const Icon(Icons.chat_outlined),
                                label: const Text('واتساب العيادة'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => callPhone(phone),
                                icon: const Icon(Icons.call_outlined),
                                label: const Text('اتصال'),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),
                      Text(
                        'هذا الرابط خاص بيك، لا تشاركه مع أحد.',
                        textAlign: TextAlign.center,
                        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.icon, required this.title, required this.child});
  final IconData icon;
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: SectionCard(title: title, icon: icon, child: child),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.k, this.v, {this.strong = false});
  final String k;
  final String v;
  final bool strong;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Row(
      children: [
        Expanded(child: Text(k, style: t.textTheme.bodyMedium)),
        Text(v, style: strong ? t.textTheme.titleMedium : t.textTheme.bodyLarge),
      ],
    );
  }
}

/// إرسال رابط المريض (الطبيب والسكرتارية)
Future<void> showPortalLinkSheet(BuildContext context, Patient p) async {
  String? link;
  Future<String> make({bool renew = false}) async {
    final token = await supa.rpc('portal_link_token', params: {'p_patient_id': p.id, 'p_renew': renew}) as String;
    return '${AppConfig.portalBaseUrl}#/p/$token';
  }

  try {
    link = await make();
  } catch (e) {
    if (context.mounted) showSnack(context, 'تعذر إنشاء الرابط', error: true);
    return;
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('رابط ${p.fullName}', style: Theme.of(c).textTheme.titleMedium),
              const SizedBox(height: 4),
              const Text('المريض يفتحه بدون حساب ويشوف موعده القادم ومرحلة علاجه والمتبقي عليه والقسط القادم.'),
              const SizedBox(height: 10),
              SelectableText(link!, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => openWhatsApp(
                  p.guardianPhone ?? p.phone,
                  'مرحباً ${p.fullName}، هذا رابطك الخاص بعيادة الدكتور أحمد شيخو لطب الأسنان، تكدر تشوف بيه موعدك القادم ومرحلة علاجك وحسابك:\n$link',
                ),
                icon: const Icon(Icons.chat_outlined),
                label: const Text('إرسال بالواتساب'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: link!));
                        if (c.mounted) showSnack(c, 'تم نسخ الرابط');
                      },
                      icon: const Icon(Icons.copy_outlined),
                      label: const Text('نسخ'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final l = await make(renew: true);
                        setS(() => link = l);
                        if (c.mounted) showSnack(c, 'انعمل رابط جديد، والقديم ما يشتغل بعد');
                      },
                      icon: const Icon(Icons.autorenew),
                      label: const Text('رابط جديد'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
