import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

/// تحويل أخطاء الخادم والشبكة إلى رسائل عربية مفهومة
String friendlyError(Object e) {
  if (e is AuthException) {
    final m = e.message.toLowerCase();
    if (e is AuthRetryableFetchException ||
        m.contains('clientexception') ||
        m.contains('failed to fetch') ||
        m.contains('socketexception')) {
      return 'تعذر الاتصال بالخادم، تحقق من الإنترنت';
    }
    if (m.contains('invalid login') || m.contains('invalid credentials')) {
      return 'البريد الإلكتروني أو كلمة السر غير صحيحة';
    }
    if (m.contains('banned')) return 'هذا الحساب موقوف، راجع الطبيب';
    if (m.contains('email not confirmed')) return 'الحساب غير مفعّل بعد';
    if (m.contains('rate limit') || m.contains('too many')) return 'محاولات كثيرة، انتظر قليلاً ثم حاول مجدداً';
    return 'خطأ في تسجيل الدخول: ${e.message}';
  }
  if (e is PostgrestException) {
    switch (e.code) {
      case '23P01':
        return 'تعارض بالبيانات، حاول مرة ثانية';
      case '42501':
        return _isArabic(e.message) ? e.message : 'ليس لديك صلاحية لهذه العملية';
      case '23505':
        return 'هذه البيانات مسجلة مسبقاً';
      case '23503':
        return 'لا يمكن الحذف لوجود بيانات مرتبطة (مثل دفعات أو مواعيد)';
      case 'PGRST301':
      case 'PGRST303':
        return 'انتهت الجلسة، سجّل الدخول مجدداً';
    }
    if (_isArabic(e.message)) return e.message;
    if (e.message.contains('check constraint')) return 'بعض البيانات المدخلة غير صالحة';
    return 'حدث خطأ: ${e.message}';
  }
  if (e is FunctionException) {
    final d = e.details;
    if (d is Map && d['error'] is String) return d['error'] as String;
    return 'تعذر تنفيذ العملية';
  }
  if (e is TimeoutException) return 'انتهت مهلة الاتصال، تحقق من الإنترنت';
  final s = e.toString();
  if (s.contains('SocketException') ||
      s.contains('ClientException') ||
      s.contains('Failed to fetch') ||
      s.contains('XMLHttpRequest') ||
      s.contains('Network')) {
    return 'لا يوجد اتصال بالإنترنت';
  }
  return 'حدث خطأ غير متوقع';
}

bool _isArabic(String s) => RegExp(r'[؀-ۿ]').hasMatch(s);
