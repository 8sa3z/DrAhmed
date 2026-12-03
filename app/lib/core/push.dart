import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../data/notifications_repo.dart';
import 'firebase_options.dart';

/// إشعارات الموبايل (FCM). على الويب لا شيء — الجرس داخل التطبيق يكفي.
class Push {
  static bool _ready = false;
  static String? _token;
  static StreamSubscription<String>? _refreshSub;

  /// يُستدعى بعد تسجيل الدخول. [onOpen] يفتح رابط الإشعار داخل التطبيق، [onForeground] لتحديث الجرس.
  static Future<void> start({required void Function(String link) onOpen, required void Function() onForeground}) async {
    final options = DefaultFirebaseOptions.currentPlatform;
    if (options == null) return;
    try {
      if (!_ready) {
        await Firebase.initializeApp(options: options);
        _ready = true;
        FirebaseMessaging.onMessage.listen((_) => onForeground());
        FirebaseMessaging.onMessageOpenedApp.listen((m) {
          final link = m.data['link'];
          if (link is String && link.startsWith('/')) onOpen(link);
        });
        final initial = await FirebaseMessaging.instance.getInitialMessage();
        final link = initial?.data['link'];
        if (link is String && link.startsWith('/')) onOpen(link);
      }
      final fm = FirebaseMessaging.instance;
      final perm = await fm.requestPermission();
      if (perm.authorizationStatus == AuthorizationStatus.denied) return;
      final platform = defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
      if (platform == 'ios') await fm.getAPNSToken();
      _token = await fm.getToken();
      if (_token != null) await NotificationsRepo.registerDevice(_token!, platform);
      await _refreshSub?.cancel();
      _refreshSub = fm.onTokenRefresh.listen((t) {
        _token = t;
        NotificationsRepo.registerDevice(t, platform).ignore();
      });
    } catch (e) {
      debugPrint('push init failed: $e');
    }
  }

  /// قبل تسجيل الخروج: الجهاز ما يستلم إشعارات الحساب بعد الآن
  static Future<void> stop() async {
    await _refreshSub?.cancel();
    _refreshSub = null;
    final t = _token;
    _token = null;
    if (t == null) return;
    try {
      await NotificationsRepo.unregisterDevice(t);
    } catch (_) {}
  }
}
