import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// وصف مختصر للجهاز يُرسل مع كل طلب (ترويسة x-device) ليظهر في سجل النشاط.
/// يجب أن يكون بأحرف ASCII فقط لأن ترويسات HTTP لا تقبل الأحرف العربية.
class DeviceInfo {
  static Future<String> describe() async {
    String installId = '------';
    try {
      final prefs = await SharedPreferences.getInstance();
      installId = prefs.getString('install_id') ?? _newId();
      await prefs.setString('install_id', installId);
    } catch (_) {}
    final platform = kIsWeb
        ? 'Web'
        : switch (defaultTargetPlatform) {
            TargetPlatform.android => 'Android',
            TargetPlatform.iOS => 'iOS',
            TargetPlatform.macOS => 'macOS',
            TargetPlatform.windows => 'Windows',
            TargetPlatform.linux => 'Linux',
            _ => 'Device',
          };
    return '$platform / $installId';
  }

  static String _newId() {
    const chars = 'abcdefghjkmnpqrstuvwxyz23456789';
    final r = Random.secure();
    return List.generate(6, (_) => chars[r.nextInt(chars.length)]).join();
  }
}
