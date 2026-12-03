import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config.dart';
import 'core/device.dart';
import 'core/providers.dart';
import 'core/router.dart';
import 'core/theme.dart';
import 'widgets/logo_intro.dart';
import 'widgets/session_guard.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar');
  if (!AppConfig.isConfigured) {
    runApp(const _MisconfiguredApp());
    return;
  }
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabaseAnonKey,
    headers: {'x-device': await DeviceInfo.describe()},
  );
  runApp(
    ProviderScope(
      // لا نعيد المحاولة تلقائياً عند أخطاء الصلاحيات؛ المستخدم يعيد المحاولة يدوياً
      retry: (count, error) => null,
      child: const ClinicApp(),
    ),
  );
}

class ClinicApp extends ConsumerWidget {
  const ClinicApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: AppConfig.clinicShortName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      locale: const Locale('ar', 'IQ'),
      supportedLocales: const [Locale('ar', 'IQ'), Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: IntroOverlay(child: SessionGuard(child: child ?? const SizedBox())),
      ),
    );
  }
}

class _MisconfiguredApp extends StatelessWidget {
  const _MisconfiguredApp();
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    home: const Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'لم يتم ضبط الاتصال بالخادم.\nشغّل التطبيق مع --dart-define=SUPABASE_URL و SUPABASE_ANON_KEY',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    ),
  );
}
