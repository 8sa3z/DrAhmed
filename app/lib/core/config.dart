/// إعدادات الاتصال تُمرر وقت البناء:
/// flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
/// معلومات العيادة اللي يعدلها الطبيب من الإعدادات (تطلع بالوصل ورابط المريض)
class ClinicInfo {
  static String phone = '';
  static String address = '';
  static String receiptFooter = 'شكراً لثقتكم — نتمنى لكم ابتسامة جميلة';

  static void update(Map<String, dynamic>? clinic) {
    if (clinic == null) return;
    phone = (clinic['phone'] as String?)?.trim() ?? '';
    address = (clinic['address'] as String?)?.trim() ?? '';
    final f = (clinic['receipt_footer'] as String?)?.trim() ?? '';
    if (f.isNotEmpty) receiptFooter = f;
  }
}

class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const privacyPolicyUrl = String.fromEnvironment('PRIVACY_URL', defaultValue: 'https://example.com/privacy');

  /// نسخة الموقع التجريبي (قاعدة بيانات داخل المتصفح)
  static bool get isDemo => supabaseUrl == 'https://demo.clinic.local';

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// رابط التطبيق على الويب (لروابط المرضى)
  static const portalBaseUrl = String.fromEnvironment(
    'PORTAL_BASE_URL',
    defaultValue: 'https://8sa3z.github.io/DrAhmed/',
  );

  static const clinicName = 'عيادة الدكتور أحمد عبدالواحد شيخو لطب الأسنان';
  static const clinicShortName = 'DR.AHMED';
}
