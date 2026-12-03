import 'package:intl/intl.dart';

/// تنسيقات العرض: الدينار العراقي بفواصل آلاف، والتواريخ بأسماء الأشهر العراقية،
/// وكل الأوقات بتوقيت بغداد (UTC+3 بدون توقيت صيفي).
class Fmt {
  static final _num = NumberFormat('#,##0', 'en');
  static final _usd = NumberFormat('#,##0.00', 'en');

  static String number(num v) => _num.format(v);
  static String iqd(num v) => '${_num.format(v)} د.ع';
  static String usd(num v) => '\$${_usd.format(v)}';

  /// يحوّل نص مُدخل مثل "1,500,000" إلى رقم
  static int? parseAmount(String s) {
    final cleaned = toWesternDigits(s).replaceAll(RegExp(r'[^0-9]'), '');
    return cleaned.isEmpty ? null : int.tryParse(cleaned);
  }

  static String toWesternDigits(String s) {
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    final b = StringBuffer();
    for (final ch in s.split('')) {
      final i = arabic.indexOf(ch);
      final j = persian.indexOf(ch);
      b.write(i >= 0 ? '$i' : (j >= 0 ? '$j' : ch));
    }
    return b.toString();
  }

  static const months = [
    'كانون الثاني',
    'شباط',
    'آذار',
    'نيسان',
    'أيار',
    'حزيران',
    'تموز',
    'آب',
    'أيلول',
    'تشرين الأول',
    'تشرين الثاني',
    'كانون الأول',
  ];
  // DateTime.weekday: 1 = الاثنين ... 7 = الأحد
  static const weekdays = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
  static const weekdaysShort = ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'];

  /// تاريخ كامل: الأحد 5 كانون الثاني 2027
  static String dateLong(DateTime d) => '${weekdays[d.weekday - 1]} ${d.day} ${months[d.month - 1]} ${d.year}';

  /// تاريخ متوسط: 5 كانون الثاني 2027
  static String date(DateTime d) => '${d.day} ${months[d.month - 1]} ${d.year}';

  /// تاريخ رقمي: 2027/01/05
  static String dateNumeric(DateTime d) =>
      '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

  static String monthYear(DateTime d) => '${months[d.month - 1]} ${d.year}';

  /// وقت بنظام 12 ساعة: 3:30 م
  static String time(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final suffix = d.hour < 12 ? 'ص' : 'م';
    return '$h:${d.minute.toString().padLeft(2, '0')} $suffix';
  }

  static String dateTime(DateTime d) => '${date(d)} — ${time(d)}';

  /// "اليوم" / "غداً" / "أمس" أو التاريخ
  static String relativeDay(DateTime d) {
    final today = Baghdad.today();
    final diff = DateTime.utc(d.year, d.month, d.day).difference(today).inDays;
    if (diff == 0) return 'اليوم';
    if (diff == 1) return 'غداً';
    if (diff == -1) return 'أمس';
    return dateLong(d);
  }

  static String dbDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// توقيت بغداد ثابت UTC+3. نمثّل "وقت الساعة في بغداد" بقيم DateTime.utc
/// حتى لا تتأثر الحسابات بتوقيت الجهاز.
class Baghdad {
  static const offset = Duration(hours: 3);

  /// من لحظة زمنية (من قاعدة البيانات) إلى وقت الساعة في بغداد
  static DateTime fromInstant(DateTime instant) {
    final u = instant.toUtc().add(offset);
    return DateTime.utc(u.year, u.month, u.day, u.hour, u.minute, u.second);
  }

  /// من وقت الساعة في بغداد إلى لحظة UTC لحفظها بقاعدة البيانات
  static DateTime toInstant(DateTime wall) =>
      DateTime.utc(wall.year, wall.month, wall.day, wall.hour, wall.minute).subtract(offset);

  static DateTime now() => fromInstant(DateTime.now());

  static DateTime today() {
    final n = now();
    return DateTime.utc(n.year, n.month, n.day);
  }

  static DateTime parseInstant(String s) => fromInstant(DateTime.parse(s));

  /// تاريخ بدون وقت من قاعدة البيانات (yyyy-mm-dd)
  static DateTime parseDate(String s) {
    final p = s.split('-').map(int.parse).toList();
    return DateTime.utc(p[0], p[1], p[2]);
  }

  static String isoInstant(DateTime wall) => toInstant(wall).toIso8601String();

  static DateTime startOfWeek(DateTime d) {
    // الأسبوع يبدأ السبت
    final day = DateTime.utc(d.year, d.month, d.day);
    final back = (day.weekday + 1) % 7; // السبت=0
    return day.subtract(Duration(days: back));
  }
}
