import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/repositories.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  /// دخول سريع بالنسخة التجريبية فقط
  Future<void> _demoLogin(String email) async {
    _email.text = email;
    _password.text = 'Demo@12345';
    await _submit();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // كيبورد الآيفون/الآيباد العربي يكتب الأرقام هكذا ١٢٣، فنحولها لإنكليزية
      await supa.auth.signInWithPassword(
        email: Fmt.toWesternDigits(_email.text.trim().toLowerCase()),
        password: Fmt.toWesternDigits(_password.text),
      );
      final active = await supa.rpc('is_staff') as bool? ?? false;
      if (!active) {
        await supa.auth.signOut();
        throw Exception('inactive');
      }
      await AdminRepo.logEvent('login');
    } catch (e) {
      setState(
        () => _error = e.toString().contains('inactive')
            ? 'هذا الحساب غير مفعّل أو موقوف، راجع الطبيب'
            : friendlyError(e),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      backgroundColor: AppColors.charcoalDeep,
      body: DecoratedBox(
        // خلفية بهوية الشعار: فحمي متدرج مع توهج ذهبي خفيف
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.75),
            radius: 1.3,
            colors: [Color(0xFF2F4A47), AppColors.charcoal, AppColors.charcoalDeep],
            stops: [0, 0.45, 1],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.gold, width: 2),
                        boxShadow: [BoxShadow(color: AppColors.gold.withValues(alpha: 0.25), blurRadius: 32)],
                      ),
                      child: ClipOval(
                        child: Image.asset('assets/images/logo.png', width: 128, height: 128, fit: BoxFit.cover),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      AppConfig.clinicName,
                      textAlign: TextAlign.center,
                      style: t.textTheme.titleLarge?.copyWith(color: Colors.white, height: 1.5),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(width: 28, height: 1, color: AppColors.gold),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10),
                          child: Text(
                            'نظام الإدارة الداخلي — للكادر فقط',
                            style: TextStyle(color: AppColors.goldBright, fontSize: 13),
                          ),
                        ),
                        Container(width: 28, height: 1, color: AppColors.gold),
                      ],
                    ),
                    const SizedBox(height: 26),
                    Card(
                      elevation: 12,
                      shadowColor: Colors.black54,
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Form(
                          key: _form,
                          child: AutofillGroup(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text('تسجيل الدخول', style: t.textTheme.titleLarge),
                                const SizedBox(height: 4),
                                Text(
                                  'أدخل بيانات حسابك للمتابعة',
                                  style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                                ),
                                const SizedBox(height: 22),
                                TextFormField(
                                  controller: _email,
                                  keyboardType: TextInputType.emailAddress,
                                  textDirection: TextDirection.ltr,
                                  autofillHints: const [AutofillHints.email],
                                  decoration: const InputDecoration(
                                    labelText: 'البريد الإلكتروني',
                                    prefixIcon: Icon(Icons.alternate_email),
                                  ),
                                  validator: (v) => (v ?? '').contains('@') ? null : 'أدخل بريداً صحيحاً',
                                ),
                                const SizedBox(height: 14),
                                TextFormField(
                                  controller: _password,
                                  obscureText: _obscure,
                                  textDirection: TextDirection.ltr,
                                  autofillHints: const [AutofillHints.password],
                                  onFieldSubmitted: (_) => _submit(),
                                  decoration: InputDecoration(
                                    labelText: 'كلمة السر',
                                    prefixIcon: const Icon(Icons.lock_outline),
                                    suffixIcon: IconButton(
                                      tooltip: _obscure ? 'إظهار' : 'إخفاء',
                                      icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                      onPressed: () => setState(() => _obscure = !_obscure),
                                    ),
                                  ),
                                  validator: (v) => (v ?? '').isEmpty ? 'أدخل كلمة السر' : null,
                                ),
                                if (_error != null) ...[
                                  const SizedBox(height: 14),
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: t.colorScheme.error.withValues(alpha: 0.08),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(_error!, style: TextStyle(color: t.colorScheme.error)),
                                  ),
                                ],
                                const SizedBox(height: 22),
                                FilledButton(
                                  onPressed: _busy ? null : _submit,
                                  child: _busy
                                      ? const SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(strokeWidth: 2.5),
                                        )
                                      : const Text('تسجيل الدخول'),
                                ),
                                if (AppConfig.isDemo) ...[
                                  const SizedBox(height: 18),
                                  Row(
                                    children: [
                                      const Expanded(child: Divider()),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 10),
                                        child: Text('أو ادخل مباشرة (نسخة تجريبية)', style: t.textTheme.bodySmall),
                                      ),
                                      const Expanded(child: Divider()),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      for (final (label, email, icon) in const [
                                        ('الطبيب', 'doctor@demo.clinic', Icons.medical_services_outlined),
                                        ('السكرتارية', 'secretary1@demo.clinic', Icons.support_agent),
                                        ('المساعد', 'assistant1@demo.clinic', Icons.health_and_safety_outlined),
                                      ]) ...[
                                        Expanded(
                                          child: OutlinedButton(
                                            style: OutlinedButton.styleFrom(
                                              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                                            ),
                                            onPressed: _busy ? null : () => _demoLogin(email),
                                            child: Column(
                                              children: [Icon(icon, size: 22), const SizedBox(height: 4), Text(label)],
                                            ),
                                          ),
                                        ),
                                        if (email != 'assistant1@demo.clinic') const SizedBox(width: 8),
                                      ],
                                    ],
                                  ),
                                ],
                                const SizedBox(height: 16),
                                Text(
                                  'لا يوجد تسجيل حساب من التطبيق. الحسابات يضيفها الطبيب فقط.',
                                  textAlign: TextAlign.center,
                                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.outline),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: Colors.white70),
                      onPressed: () => launchUrl(Uri.parse(AppConfig.privacyPolicyUrl)),
                      child: const Text('سياسة الخصوصية'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
