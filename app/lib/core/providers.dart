import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';

import '../models/models.dart';

SupabaseClient get supa => Supabase.instance.client;

/// حالة المصادقة (تسجيل دخول/خروج)
final authStateProvider = StreamProvider<AuthState>((ref) => supa.auth.onAuthStateChange);

final sessionProvider = Provider<Session?>((ref) {
  ref.watch(authStateProvider);
  return supa.auth.currentSession;
});

/// ملف الموظف الحالي. يرجع null إذا الحساب بدون ملف أو موقوف.
final currentProfileProvider = FutureProvider<Profile?>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return null;
  final row = await supa.from('profiles').select().eq('id', session.user.id).maybeSingle();
  if (row == null) return null;
  final p = Profile.fromJson(row);
  return p.isActive ? p : null;
});

/// كل الموظفين (للعرض في القوائم مثل "المستلم")
final staffProvider = FutureProvider<List<Profile>>((ref) async {
  ref.watch(sessionProvider);
  final rows = await supa.from('profiles').select().order('role', ascending: true).order('full_name', ascending: true);
  return rows.map(Profile.fromJson).toList();
});

/// الإعدادات العامة من قاعدة البيانات
final settingsProvider = FutureProvider<Map<String, Map<String, dynamic>>>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return {};
  final rows = await supa.from('app_settings').select('key, value');
  final map = {for (final r in rows) r['key'] as String: (r['value'] as Map).cast<String, dynamic>()};
  ClinicInfo.update(map['clinic']);
  return map;
});

/// الوضع الليلي (يحفظ على الجهاز)
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    _load();
    return ThemeMode.system;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString('theme_mode');
      if (v != null) state = ThemeMode.values.byName(v);
    } catch (_) {}
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('theme_mode', mode.name);
    } catch (_) {}
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

/// إشارة تتغير عند وصول تحديث لحظي لجدول معين، تراقبها المزودات لإعادة التحميل
class RealtimeTick extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final appointmentsTickProvider = NotifierProvider<RealtimeTick, int>(RealtimeTick.new);
final patientsTickProvider = NotifierProvider<RealtimeTick, int>(RealtimeTick.new);
final paymentsTickProvider = NotifierProvider<RealtimeTick, int>(RealtimeTick.new);
final staffTickProvider = NotifierProvider<RealtimeTick, int>(RealtimeTick.new);
final sessionsTickProvider = NotifierProvider<RealtimeTick, int>(RealtimeTick.new);
final mediaTickProvider = NotifierProvider<RealtimeTick, int>(RealtimeTick.new);
final financeTickProvider = NotifierProvider<RealtimeTick, int>(RealtimeTick.new);
final inventoryTickProvider = NotifierProvider<RealtimeTick, int>(RealtimeTick.new);
final notificationsTickProvider = NotifierProvider<RealtimeTick, int>(RealtimeTick.new);
final messagesTickProvider = NotifierProvider<RealtimeTick, int>(RealtimeTick.new);
final stagesTickProvider = NotifierProvider<RealtimeTick, int>(RealtimeTick.new);
