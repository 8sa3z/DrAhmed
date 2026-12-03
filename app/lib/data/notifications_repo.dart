import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format.dart';
import '../core/providers.dart';

class AppNotification {
  AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.createdAt,
    this.body,
    this.link,
    this.readAt,
  });
  final String id;
  final String kind;
  final String title;
  final String? body;
  final String? link;
  final DateTime createdAt; // وقت بغداد
  final DateTime? readAt;
  bool get isRead => readAt != null;

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
    id: j['id'] as String,
    kind: j['kind'] as String,
    title: j['title'] as String,
    body: j['body'] as String?,
    link: j['link'] as String?,
    createdAt: Baghdad.parseInstant(j['created_at'] as String),
    readAt: j['read_at'] == null ? null : Baghdad.parseInstant(j['read_at'] as String),
  );
}

final notificationsProvider = FutureProvider.autoDispose<List<AppNotification>>((ref) async {
  ref.watch(notificationsTickProvider);
  if (ref.watch(sessionProvider) == null) return [];
  final rows = await supa.from('notifications').select().order('created_at', ascending: false).limit(60);
  return rows.map(AppNotification.fromJson).toList();
});

final unreadCountProvider = Provider.autoDispose<int>(
  (ref) => ref.watch(notificationsProvider).value?.where((n) => !n.isRead).length ?? 0,
);

/// سجل رسائل الواتساب (آخر 14 يوماً) — لمعرفة من تم تذكيره
class SentMessage {
  SentMessage(this.patientId, this.kind, this.appointmentId, this.sentAt, this.sentByName);
  final String patientId;
  final String kind;
  final String? appointmentId;
  final DateTime sentAt;
  final String? sentByName;
}

final recentMessagesProvider = FutureProvider.autoDispose<List<SentMessage>>((ref) async {
  ref.watch(messagesTickProvider);
  final since = Baghdad.today().subtract(const Duration(days: 14));
  final rows = await supa
      .from('message_log_details')
      .select('patient_id, kind, appointment_id, sent_at, sent_by_name')
      .gte('sent_at', Baghdad.isoInstant(since))
      .order('sent_at', ascending: false)
      .limit(500);
  return rows
      .map(
        (r) => SentMessage(
          r['patient_id'] as String,
          r['kind'] as String,
          r['appointment_id'] as String?,
          Baghdad.parseInstant(r['sent_at'] as String),
          r['sent_by_name'] as String?,
        ),
      )
      .toList();
});

class NotificationsRepo {
  static Future<void> markRead([List<String>? ids]) => supa.rpc('mark_notifications_read', params: {'p_ids': ids});

  static Future<void> logMessage(String patientId, String kind, {String? appointmentId}) =>
      supa.rpc('log_message', params: {'p_patient_id': patientId, 'p_kind': kind, 'p_appointment_id': appointmentId});

  static Future<void> registerDevice(String token, String platform) =>
      supa.rpc('register_device_token', params: {'p_token': token, 'p_platform': platform});

  static Future<void> unregisterDevice(String token) => supa.rpc('unregister_device_token', params: {'p_token': token});
}

/// القوالب الافتراضية لرسائل الواتساب (تُستبدل بما يحفظه الطبيب بالإعدادات)
class MessageTemplates {
  static const reminder =
      'مرحباً {name}، نذكّركم بموعدكم في عيادة الدكتور أحمد شيخو لطب الأسنان يوم {date} الساعة {time}. للتأجيل يرجى التواصل معنا.';
  static const missed =
      'مرحباً {name}، لاحظنا أنكم لم تحضروا موعدكم الأخير في عيادة الدكتور أحمد شيخو لطب الأسنان. انتظام المراجعات مهم لنجاح العلاج، يرجى التواصل معنا لحجز موعد جديد.';
  static const overdue =
      'مرحباً {name}، نود تذكيركم بوجود قسط مستحق بمبلغ {amount} لعيادة الدكتور أحمد شيخو لطب الأسنان. شكراً لتعاونكم.';

  static String fill(String tpl, {required String name, DateTime? at, int? amount}) {
    var s = tpl.replaceAll('{name}', name);
    if (at != null) {
      s = s.replaceAll('{date}', Fmt.dateLong(at)).replaceAll('{time}', Fmt.time(at));
    }
    if (amount != null) s = s.replaceAll('{amount}', Fmt.iqd(amount));
    return s;
  }
}
