import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// أدوات PDF مشتركة (الوصل والسجل السريري).
/// الخطوط نسخ خاصة بالـ PDF (scripts/patch_fonts_for_pdf.py) لأن مكتبة pdf لا تستخدم HarfBuzz.
class PdfKit {
  static pw.Font? regular;
  static pw.Font? bold;
  static pw.Font? heading;
  static pw.MemoryImage? logo;
  static final gold = PdfColor.fromHex('#2F6F6B');

  static Future<void> load() async {
    regular ??= pw.Font.ttf(await rootBundle.load('assets/fonts/pdf/Tajawal-400-pdf.ttf'));
    bold ??= pw.Font.ttf(await rootBundle.load('assets/fonts/pdf/Tajawal-700-pdf.ttf'));
    heading ??= pw.Font.ttf(await rootBundle.load('assets/fonts/pdf/Cairo-700-pdf.ttf'));
    logo ??= pw.MemoryImage((await rootBundle.load('assets/images/logo_small.png')).buffer.asUint8List());
  }

  static pw.ThemeData theme() => pw.ThemeData.withFont(base: regular!, bold: bold!);

  /// مكتبة pdf تُخطئ في موضع المسافة بين الكلمات العربية أحياناً،
  /// لذلك نرسم كل كلمة كعنصر مستقل داخل Wrap من اليمين لليسار.
  static pw.Widget words(String text, pw.TextStyle style, {bool center = false}) {
    final tokens = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    // الكلمات اللاتينية والأرقام المتتالية تُجمع في مقطع واحد يُكتب من اليسار لليمين (مثل Class II أو NiTi 0.014)
    final latin = RegExp(r'[A-Za-z]');
    final number = RegExp(r'^[0-9][0-9.,×x/"]*$');
    final runs = <(String, bool)>[];
    for (final t in tokens) {
      final isLatin = latin.hasMatch(t);
      final extendsRun = runs.isNotEmpty && runs.last.$2 && (isLatin || number.hasMatch(t));
      if (extendsRun) {
        runs[runs.length - 1] = ('${runs.last.$1} $t', true);
      } else {
        runs.add((t, isLatin));
      }
    }
    return pw.Wrap(
      spacing: (style.fontSize ?? 11) * 0.3,
      runSpacing: 2,
      alignment: center ? pw.WrapAlignment.center : pw.WrapAlignment.start,
      children: [
        for (final r in runs)
          pw.Text(r.$1, style: style, textDirection: r.$2 ? pw.TextDirection.ltr : pw.TextDirection.rtl),
      ],
    );
  }
}
