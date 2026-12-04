import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

/// رابط المريض الخاص (يفتح بدون حساب) — النموذج ب:
/// الباقي عليه بالأعلى، موعده وقسطه، رحلة علاجه، صور قبل وبعد (اللي يختارها الطبيب)، دفعاته، ومعلومات العيادة.
final _portalProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, String>((ref, token) async {
  final r = await supa.rpc('portal_info', params: {'p_token': token});
  return r == null ? null : (r as Map).cast<String, dynamic>();
});

typedef _Photo = ({String role, DateTime takenOn, String url});

final _portalPhotosProvider = FutureProvider.autoDispose.family<List<_Photo>, String>((ref, token) async {
  final r = await supa.functions.invoke('portal-media', body: {'token': token});
  final list = ((r.data as Map?)?['photos'] as List?) ?? const [];
  return [
    for (final e in list.cast<Map>())
      (role: e['role'] as String, takenOn: Baghdad.parseDate(e['taken_on'] as String), url: e['url'] as String),
  ];
});

class PortalScreen extends ConsumerWidget {
  const PortalScreen({super.key, required this.token});
  final String token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(_portalProvider(token));
    return Scaffold(
      backgroundColor: AppColors.lightBg,
      body: info.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(_portalProvider(token))),
        data: (d) {
          if (d == null) {
            return const SafeArea(
              child: EmptyState(
                message: 'الرابط غير صالح أو انتهى. تواصل مع العيادة حتى يدزولك رابط جديد.',
                icon: Icons.link_off,
              ),
            );
          }
          return _PortalBody(token: token, d: d);
        },
      ),
    );
  }
}

class _PortalBody extends ConsumerWidget {
  const _PortalBody({required this.token, required this.d});
  final String token;
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final clinic = (d['clinic'] as Map?)?.cast<String, dynamic>() ?? {};
    final phone = ((clinic['phone'] as String?) ?? '').trim();
    final address = ((clinic['address'] as String?) ?? '').trim();
    final hours = ((clinic['hours'] as String?) ?? '').trim();
    final next = d['next_appointment'] == null ? null : Baghdad.parseInstant(d['next_appointment'] as String);
    final total = (d['total_cost'] as num?)?.toInt();
    final paid = (d['paid'] as num?)?.toInt() ?? 0;
    final remaining = (d['remaining'] as num?)?.toInt();
    final inst = (d['next_installment'] as Map?)?.cast<String, dynamic>();
    final items = ((d['items'] as List?) ?? const []).cast<Map>();
    final payments = ((d['payments'] as List?) ?? const []).cast<Map>();
    final photosCount = (d['photos_count'] as num?)?.toInt() ?? 0;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ---------------- الترحيب + الباقي عليه
                Stack(
                  children: [
                    Padding(
                      padding: EdgeInsets.only(bottom: total != null ? 76 : 0),
                      child: _Header(
                        firstName: '${d['first_name'] ?? ''}',
                        clinicName: (clinic['name'] as String?) ?? AppConfig.clinicName,
                        extraBottom: total != null,
                      ),
                    ),
                    if (total != null)
                      Positioned(
                        left: 14,
                        right: 14,
                        bottom: 0,
                        child: _BalanceCard(total: total, paid: paid, remaining: remaining ?? 0),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                // ---------------- الموعد والقسط
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _Chip(
                            icon: Icons.event_available,
                            label: 'موعدك القادم',
                            value: next == null
                                ? (phone.isEmpty ? 'ماكو موعد محجوز' : 'احجز موعد ←')
                                : '${Fmt.dateLong(next)} · ${Fmt.time(next)}',
                            onTap: next == null && phone.isNotEmpty
                                ? () => openWhatsApp(phone, 'مرحباً، أريد أحجز موعد بالعيادة')
                                : null,
                          ),
                        ),
                        if (inst != null) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: _Chip(
                              icon: Icons.credit_card,
                              label: 'القسط الجاي',
                              value:
                                  '${Fmt.iqd((inst['amount'] as num).toInt())}\n${Fmt.date(Baghdad.parseDate(inst['due_date'] as String))}',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // ---------------- رحلة العلاج
                      if (items.isNotEmpty)
                        _Section(
                          icon: Icons.medical_services_outlined,
                          title: 'رحلة علاجك',
                          child: Column(
                            children: [
                              for (var i = 0; i < items.length; i++)
                                _Step(
                                  item: items[i].cast<String, dynamic>(),
                                  first: i == 0,
                                  last: i == items.length - 1,
                                ),
                            ],
                          ),
                        )
                      else if (d['stage'] != null)
                        _Section(
                          icon: Icons.medical_services_outlined,
                          title: 'مرحلة علاجك',
                          child: Text('${d['stage']}', style: t.textTheme.titleMedium),
                        ),
                      // ---------------- قبل وبعد
                      if (photosCount > 0) _BeforeAfterSection(token: token),
                      // ---------------- الدفعات
                      if (payments.isNotEmpty)
                        _Section(
                          icon: Icons.receipt_long_outlined,
                          title: 'دفعاتك',
                          child: Column(
                            children: [
                              for (final p in payments)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 4),
                                  child: Row(
                                    children: [
                                      Expanded(child: Text(Fmt.date(Baghdad.parseDate(p['paid_on'] as String)))),
                                      Text(Fmt.iqd((p['amount'] as num).toInt()), style: t.textTheme.titleSmall),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      // ---------------- العيادة
                      if (phone.isNotEmpty || address.isNotEmpty || hours.isNotEmpty)
                        _Section(
                          icon: Icons.local_hospital_outlined,
                          title: 'العيادة',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (hours.isNotEmpty) _InfoLine(icon: Icons.schedule, text: hours),
                              if (address.isNotEmpty) _InfoLine(icon: Icons.place_outlined, text: address),
                              if (phone.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: FilledButton.icon(
                                        style: FilledButton.styleFrom(
                                          backgroundColor: const Color(0xFF1FA855),
                                          padding: const EdgeInsets.symmetric(vertical: 12),
                                        ),
                                        onPressed: () => openWhatsApp(phone),
                                        icon: const Icon(Icons.chat_outlined),
                                        label: const Text('واتساب'),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: FilledButton.tonalIcon(
                                        style: FilledButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(vertical: 12),
                                        ),
                                        onPressed: () => callPhone(phone),
                                        icon: const Icon(Icons.call_outlined),
                                        label: const Text('اتصال'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      const SizedBox(height: 16),
                      Text(
                        'هذا الرابط خاص بيك، لا تشاركه ويا أحد 🔒',
                        textAlign: TextAlign.center,
                        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
                      ),
                    ],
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

class _Header extends StatelessWidget {
  const _Header({required this.firstName, required this.clinicName, required this.extraBottom});
  final String firstName;
  final String clinicName;
  final bool extraBottom;
  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      padding: EdgeInsets.fromLTRB(18, top + 20, 18, extraBottom ? 76 : 24),
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(-0.4, -0.6),
          radius: 1.4,
          colors: [Color(0xFF0A6B6C), AppColors.charcoalDeep],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipOval(child: Image.asset('assets/images/logo.png', width: 40, height: 40)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(clinicName, style: const TextStyle(color: Color(0xFFCFE9EA), fontSize: 12.5)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'أهلاً '),
                TextSpan(
                  text: firstName,
                  style: const TextStyle(color: AppColors.lilac),
                ),
                const TextSpan(text: ' 👋'),
              ],
            ),
            style: const TextStyle(
              fontFamily: 'Zain',
              fontVariations: [FontVariation('wght', 600)],
              fontSize: 30,
              height: 1.3,
              color: Colors.white,
            ),
          ),
          const Text('هنا تلكى كل شي عن علاجك وحسابك', style: TextStyle(color: Color(0xFFD5ECEC), fontSize: 14)),
        ],
      ),
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.total, required this.paid, required this.remaining});
  final int total;
  final int paid;
  final int remaining;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final ratio = total <= 0 ? 1.0 : (paid / total).clamp(0.0, 1.0);
    final settled = remaining <= 0;
    return Container(
      height: 128,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [BoxShadow(color: Color(0x26055B5C), blurRadius: 26, offset: Offset(0, 12))],
      ),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            height: 92,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: ratio,
                  strokeWidth: 11,
                  strokeCap: StrokeCap.round,
                  backgroundColor: const Color(0xFFEEE8F4),
                  color: AppColors.gold,
                ),
                Center(
                  child: Text(
                    '${(ratio * 100).round()}%',
                    style: t.textTheme.titleMedium?.copyWith(color: AppColors.goldDeep, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  settled ? 'حسابك' : 'الباقي عليك',
                  style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    settled ? 'مسدد بالكامل ✓' : Fmt.iqd(remaining),
                    style: t.textTheme.headlineSmall?.copyWith(
                      color: settled ? AppColors.success : AppColors.goldDeep,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text('دفعت ${Fmt.iqd(paid)} من ${Fmt.iqd(total)}', style: t.textTheme.bodySmall, maxLines: 2),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.label, required this.value, this.onTap});
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFECE4F2)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 15, color: AppColors.gold),
                  const SizedBox(width: 5),
                  Text(label, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: t.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: onTap != null ? AppColors.goldDeep : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.icon, required this.title, required this.child});
  final IconData icon;
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: SectionCard(title: title, icon: icon, child: child),
  );
}

/// خطوة بخط رحلة العلاج: المنجز بنقطة ملونة، والباقي بنقطة فارغة
class _Step extends StatelessWidget {
  const _Step({required this.item, required this.first, required this.last});
  final Map<String, dynamic> item;
  final bool first;
  final bool last;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final done = item['status'] == 'done';
    final tooth = item['tooth'];
    final doneAt = item['done_at'] == null ? null : Baghdad.parseDate(item['done_at'] as String);
    const lineDone = AppColors.gold;
    const lineTodo = Color(0xFFDCD2E6);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 22,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                if (!(first && last))
                  Positioned(
                    top: first ? 14 : 0,
                    bottom: last ? null : 0,
                    height: last ? 14 : null,
                    child: Container(width: 2, color: done ? lineDone : lineTodo),
                  ),
                Positioned(
                  top: 8,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: done ? lineDone : Colors.white,
                      border: Border.all(color: done ? lineDone : lineTodo, width: 3),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${item['name']}${tooth == null ? '' : ' · سن $tooth'}',
                    style: t.textTheme.bodyLarge?.copyWith(color: done ? t.colorScheme.onSurfaceVariant : null),
                  ),
                  Text(
                    done ? (doneAt == null ? 'انعمل' : 'انعمل ${Fmt.date(doneAt)}') : 'باقي',
                    style: t.textTheme.bodySmall?.copyWith(color: done ? AppColors.success : AppColors.purple),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(Fmt.iqd((item['price'] as num).toInt()), style: t.textTheme.labelLarge),
          ),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.gold),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: const TextStyle(height: 1.5))),
      ],
    ),
  );
}

// ---------------------------------------------------------------------
// قبل وبعد: كل «قبل» ينربط ويا «بعد» بالترتيب، ويقارن بخط يتحرك
// ---------------------------------------------------------------------
class _BeforeAfterSection extends ConsumerWidget {
  const _BeforeAfterSection({required this.token});
  final String token;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final async = ref.watch(_portalPhotosProvider(token));
    return _Section(
      icon: Icons.auto_awesome_outlined,
      title: 'قبل وبعد',
      child: async.when(
        loading: () => const SizedBox(height: 160, child: LoadingView()),
        error: (e, _) => TextButton.icon(
          onPressed: () => ref.invalidate(_portalPhotosProvider(token)),
          icon: const Icon(Icons.refresh),
          label: const Text('تعذر تحميل الصور، اضغط للمحاولة'),
        ),
        data: (photos) {
          final before = photos.where((p) => p.role == 'before').toList();
          final after = photos.where((p) => p.role == 'after').toList();
          final pairs = <Widget>[];
          final n = before.length < after.length ? before.length : after.length;
          for (var i = 0; i < n; i++) {
            pairs.add(_CompareSlider(before: before[i], after: after[i]));
          }
          for (final p in [...before.skip(n), ...after.skip(n)]) {
            pairs.add(_SinglePhoto(photo: p));
          }
          if (pairs.isEmpty) return const Text('ماكو صور بعد');
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < pairs.length; i++) ...[if (i > 0) const SizedBox(height: 12), pairs[i]],
              if (n > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'حرّك الخط يمين ويسار حتى تقارن',
                    textAlign: TextAlign.center,
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

Widget _photo(String url) => Image.network(
  url,
  fit: BoxFit.cover,
  loadingBuilder: (c, child, p) => p == null
      ? child
      : const ColoredBox(
          color: Color(0xFFEDE8F2),
          child: Center(child: CircularProgressIndicator()),
        ),
  errorBuilder: (c, e, s) => const ColoredBox(
    color: Color(0xFFEDE8F2),
    child: Center(child: Icon(Icons.broken_image_outlined)),
  ),
);

Widget _label(String text, Color bg) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
  child: Text(
    text,
    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
  ),
);

class _CompareSlider extends StatefulWidget {
  const _CompareSlider({required this.before, required this.after});
  final _Photo before;
  final _Photo after;
  @override
  State<_CompareSlider> createState() => _CompareSliderState();
}

class _CompareSliderState extends State<_CompareSlider> {
  double _pos = 0.5; // موضع الخط من اليسار (0..1)

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth;
            void move(double dx) => setState(() => _pos = (dx / w).clamp(0.0, 1.0));
            return GestureDetector(
              onHorizontalDragUpdate: (e) => move(e.localPosition.dx),
              onTapDown: (e) => move(e.localPosition.dx),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _photo(widget.after.url),
                  // «قبل» على اليمين (اتجاه القراءة)
                  ClipRect(clipper: _RightOf(_pos), child: _photo(widget.before.url)),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: _label('قبل · ${Fmt.date(widget.before.takenOn)}', const Color(0x8C000000)),
                  ),
                  Positioned(top: 8, left: 8, child: _label('بعد · ${Fmt.date(widget.after.takenOn)}', AppColors.gold)),
                  Positioned(
                    left: w * _pos - 1.5,
                    top: 0,
                    bottom: 0,
                    child: Container(
                      width: 3,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 8)],
                      ),
                    ),
                  ),
                  Positioned(
                    left: w * _pos - 18,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: Color(0x4D000000), blurRadius: 8)],
                        ),
                        child: const Icon(Icons.compare_arrows, color: AppColors.goldDeep, size: 20),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RightOf extends CustomClipper<Rect> {
  _RightOf(this.pos);
  final double pos;
  @override
  Rect getClip(Size size) => Rect.fromLTRB(size.width * pos, 0, size.width, size.height);
  @override
  bool shouldReclip(_RightOf old) => old.pos != pos;
}

class _SinglePhoto extends StatelessWidget {
  const _SinglePhoto({required this.photo});
  final _Photo photo;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: AspectRatio(
      aspectRatio: 4 / 3,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _photo(photo.url),
          Positioned(
            top: 8,
            right: 8,
            child: _label(
              '${photo.role == 'before' ? 'قبل' : 'بعد'} · ${Fmt.date(photo.takenOn)}',
              photo.role == 'before' ? const Color(0x8C000000) : AppColors.gold,
            ),
          ),
        ],
      ),
    ),
  );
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
              const Text(
                'المريض يفتحه بدون حساب ويشوف موعده القادم، وخطة علاجه، وحسابه ودفعاته، وصور قبل وبعد اللي تختارها.',
              ),
              const SizedBox(height: 10),
              SelectableText(link!, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => openWhatsApp(
                  p.guardianPhone ?? p.phone,
                  'مرحباً ${p.fullName}، هذا رابطك الخاص بعيادة الدكتور أحمد شيخو لطب الأسنان، تكدر تشوف بيه موعدك القادم وخطة علاجك وحسابك:\n$link',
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
