/// تحويل المبالغ إلى كتابة عربية للوصولات، مثال:
/// 1500000 → "مليون وخمسمائة ألف دينار عراقي لا غير"
class ArabicWords {
  static const _ones = ['', 'واحد', 'اثنان', 'ثلاثة', 'أربعة', 'خمسة', 'ستة', 'سبعة', 'ثمانية', 'تسعة'];
  static const _teens = [
    'عشرة',
    'أحد عشر',
    'اثنا عشر',
    'ثلاثة عشر',
    'أربعة عشر',
    'خمسة عشر',
    'ستة عشر',
    'سبعة عشر',
    'ثمانية عشر',
    'تسعة عشر',
  ];
  static const _tens = ['', '', 'عشرون', 'ثلاثون', 'أربعون', 'خمسون', 'ستون', 'سبعون', 'ثمانون', 'تسعون'];
  static const _hundreds = [
    '',
    'مائة',
    'مائتان',
    'ثلاثمائة',
    'أربعمائة',
    'خمسمائة',
    'ستمائة',
    'سبعمائة',
    'ثمانمائة',
    'تسعمائة',
  ];

  // [مفرد، مثنى، جمع (3-10)، تمييز (11+)]
  static const _scales = [
    ['', '', '', ''],
    ['ألف', 'ألفان', 'آلاف', 'ألف'],
    ['مليون', 'مليونان', 'ملايين', 'مليون'],
    ['مليار', 'ملياران', 'مليارات', 'مليار'],
  ];

  static String _below1000(int n) {
    final parts = <String>[];
    final h = n ~/ 100;
    final r = n % 100;
    if (h > 0) parts.add(_hundreds[h]);
    if (r > 0) {
      if (r < 10) {
        parts.add(_ones[r]);
      } else if (r < 20) {
        parts.add(_teens[r - 10]);
      } else {
        final o = r % 10;
        final t = r ~/ 10;
        parts.add(o > 0 ? '${_ones[o]} و${_tens[t]}' : _tens[t]);
      }
    }
    return parts.join(' و');
  }

  static String _group(int n, int scale) {
    if (scale == 0) return _below1000(n);
    final s = _scales[scale];
    if (n == 1) return s[0];
    if (n == 2) return s[1];
    if (n >= 3 && n <= 10) return '${_below1000(n)} ${s[2]}';
    return '${_below1000(n)} ${s[3]}';
  }

  static String number(int n) {
    if (n == 0) return 'صفر';
    if (n < 0) return 'سالب ${number(-n)}';
    final groups = <int>[];
    var v = n;
    while (v > 0) {
      groups.add(v % 1000);
      v ~/= 1000;
    }
    final parts = <String>[];
    for (var i = groups.length - 1; i >= 0; i--) {
      if (groups[i] == 0) continue;
      parts.add(_group(groups[i], i));
    }
    return parts.join(' و');
  }

  static String iqd(int amount) => '${number(amount)} دينار عراقي لا غير';
}
