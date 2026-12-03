import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/providers.dart';
import '../core/push.dart';
import '../core/router.dart';
import '../core/theme.dart';
import '../data/repositories.dart';
import '../models/models.dart';

/// يغلف التطبيق بعد تسجيل الدخول:
/// - اشتراك Realtime لتحديث كل الأجهزة لحظياً
/// - مراقبة حساب الموظف: إيقافه أو تغيير دوره يطبق فوراً
/// - تسجيل خروج تلقائي بعد عدم النشاط
/// - شريط تنبيه عند انقطاع الإنترنت
class SessionGuard extends ConsumerStatefulWidget {
  const SessionGuard({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<SessionGuard> createState() => _SessionGuardState();
}

class _SessionGuardState extends ConsumerState<SessionGuard> with WidgetsBindingObserver {
  RealtimeChannel? _channel;
  String? _subscribedUser;
  Timer? _idleTimer;
  Timer? _pollTimer;
  DateTime _lastActivity = DateTime.now();
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_onKey);
    _connSub = Connectivity().onConnectivityChanged.listen((r) {
      final off = r.isEmpty || r.every((e) => e == ConnectivityResult.none);
      if (off != _offline) {
        setState(() => _offline = off);
        if (!off) _refreshAll();
      }
    });
    Connectivity().checkConnectivity().then((r) {
      if (mounted) setState(() => _offline = r.isEmpty || r.every((e) => e == ConnectivityResult.none));
    });
    _idleTimer = Timer.periodic(const Duration(seconds: 20), (_) => _checkIdle());
    // احتياط إذا انقطع الاتصال اللحظي: تحديث الإشعارات كل دقيقة
    _pollTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (supa.auth.currentSession != null) ref.read(notificationsTickProvider.notifier).bump();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _idleTimer?.cancel();
    _pollTimer?.cancel();
    _connSub?.cancel();
    _unsubscribe();
    super.dispose();
  }

  bool _onKey(KeyEvent _) {
    _lastActivity = DateTime.now();
    return false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkIdle();
      // التحقق من أن الحساب ما زال فعالاً عند الرجوع للتطبيق
      ref.invalidate(currentProfileProvider);
      _refreshAll();
    }
  }

  void _refreshAll() {
    ref.read(appointmentsTickProvider.notifier).bump();
    ref.read(patientsTickProvider.notifier).bump();
    ref.read(paymentsTickProvider.notifier).bump();
    ref.read(sessionsTickProvider.notifier).bump();
    ref.read(mediaTickProvider.notifier).bump();
    ref.read(financeTickProvider.notifier).bump();
    ref.read(inventoryTickProvider.notifier).bump();
    ref.read(notificationsTickProvider.notifier).bump();
    ref.read(messagesTickProvider.notifier).bump();
    ref.read(stagesTickProvider.notifier).bump();
  }

  int get _idleMinutes {
    final s = ref.read(settingsProvider).value;
    final v = s?['security']?['inactivity_minutes'];
    // 0 = متوقف (الافتراضي): ما يصير خروج تلقائي
    return v is num && v > 0 ? v.toInt() : 0;
  }

  Future<void> _checkIdle() async {
    if (supa.auth.currentSession == null || _idleMinutes == 0) return;
    if (DateTime.now().difference(_lastActivity).inMinutes >= _idleMinutes) {
      await AdminRepo.logEvent('auto_logout', 'خروج تلقائي بعد $_idleMinutes دقيقة من عدم النشاط');
      await Push.stop();
      await supa.auth.signOut();
    }
  }

  void _subscribe(String userId) {
    if (_subscribedUser == userId) return;
    _unsubscribe();
    _subscribedUser = userId;
    // إشعارات الموبايل (لا تعمل على الويب)
    Push.start(
      onOpen: (link) => ref.read(routerProvider).go(link),
      onForeground: () => ref.read(notificationsTickProvider.notifier).bump(),
    );
    void bump(NotifierProvider<RealtimeTick, int> p) => ref.read(p.notifier).bump();
    _channel = supa.channel('clinic-changes')
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'appointments',
        callback: (_) => bump(appointmentsTickProvider),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'patients',
        callback: (_) => bump(patientsTickProvider),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'payments',
        callback: (_) => bump(paymentsTickProvider),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'payment_plans',
        callback: (_) => bump(paymentsTickProvider),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'clinical_sessions',
        callback: (_) => bump(sessionsTickProvider),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'patient_media',
        callback: (_) => bump(mediaTickProvider),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'expenses',
        callback: (_) => bump(financeTickProvider),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'account_transfers',
        callback: (_) => bump(financeTickProvider),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'day_closings',
        callback: (_) => bump(financeTickProvider),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'inventory_items',
        callback: (_) => bump(inventoryTickProvider),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'notifications',
        callback: (_) => bump(notificationsTickProvider),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'message_log',
        callback: (_) => bump(messagesTickProvider),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'treatment_stages',
        callback: (_) => bump(stagesTickProvider),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'profiles',
        callback: (payload) {
          ref.invalidate(staffProvider);
          if (payload.newRecord['id'] == userId || payload.oldRecord['id'] == userId) {
            final active = payload.newRecord['is_active'];
            if (active == false) {
              supa.auth.signOut();
            } else {
              ref.invalidate(currentProfileProvider);
            }
          }
        },
      )
      ..subscribe();
  }

  void _unsubscribe() {
    final c = _channel;
    _channel = null;
    _subscribedUser = null;
    if (c != null) supa.removeChannel(c);
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider).value;
    final session = ref.watch(sessionProvider);
    if (session != null && profile != null) {
      _subscribe(profile.id);
    } else if (session == null) {
      _unsubscribe();
    }
    ref.listen<AsyncValue<Profile?>>(currentProfileProvider, (prev, next) {
      // جلسة صالحة لكن الحساب موقوف أو بدون ملف → خروج
      // ننتظر انتهاء التحميل: أثناء إعادة التحميل يحتفظ المزود بالقيمة السابقة (null قبل الدخول)
      if (!next.isLoading && !next.hasError && next.value == null && supa.auth.currentSession != null) {
        supa.auth.signOut();
      }
    });

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _lastActivity = DateTime.now(),
      onPointerSignal: (_) => _lastActivity = DateTime.now(),
      child: Column(
        children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            child: _offline ? const _OfflineBanner() : const SizedBox(width: double.infinity),
          ),
          Expanded(child: widget.child),
        ],
      ),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();
  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.danger,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: const [
              Icon(Icons.wifi_off, color: Colors.white, size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'لا يوجد اتصال بالإنترنت — التطبيق يحتاج الإنترنت للعمل، سيتم التحديث تلقائياً عند عودة الاتصال',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
