import 'package:dr_ahmed_general/core/arabic_words.dart';
import 'package:dr_ahmed_general/core/format.dart';
import 'package:dr_ahmed_general/models/models.dart';
import 'package:dr_ahmed_general/widgets/common.dart' show normalizeIraqiPhone;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ArabicWords', () {
    final cases = {
      1: 'واحد',
      11: 'أحد عشر',
      21: 'واحد وعشرون',
      100: 'مائة',
      250: 'مائتان وخمسون',
      1000: 'ألف',
      2000: 'ألفان',
      3000: 'ثلاثة آلاف',
      25000: 'خمسة وعشرون ألف',
      75000: 'خمسة وسبعون ألف',
      150000: 'مائة وخمسون ألف',
      250000: 'مائتان وخمسون ألف',
      1000000: 'مليون',
      1500000: 'مليون وخمسمائة ألف',
      2750000: 'مليونان وسبعمائة وخمسون ألف',
      12000000: 'اثنا عشر مليون',
    };
    cases.forEach((n, words) => test('$n', () => expect(ArabicWords.number(n), words)));
    test('iqd suffix', () => expect(ArabicWords.iqd(1500000), 'مليون وخمسمائة ألف دينار عراقي لا غير'));
  });

  group('Fmt', () {
    test('iqd thousands separators', () => expect(Fmt.iqd(1500000), '1,500,000 د.ع'));
    test('parse amount with Arabic digits and commas', () => expect(Fmt.parseAmount('١,٥٠٠,٠٠٠'), 1500000));
    test('Iraqi month names', () => expect(Fmt.date(DateTime.utc(2027, 1, 5)), '5 كانون الثاني 2027'));
    test('12h time', () {
      expect(Fmt.time(DateTime.utc(2027, 1, 5, 15, 30)), '3:30 م');
      expect(Fmt.time(DateTime.utc(2027, 1, 5, 0, 5)), '12:05 ص');
    });
  });

  group('Baghdad time', () {
    test('instant to wall clock is UTC+3', () {
      final wall = Baghdad.fromInstant(DateTime.utc(2026, 12, 1, 21, 30));
      expect(wall, DateTime.utc(2026, 12, 2, 0, 30));
    });
    test('round trip', () {
      final wall = DateTime.utc(2026, 12, 20, 15, 0);
      expect(Baghdad.fromInstant(Baghdad.toInstant(wall)), wall);
    });
    test('week starts Saturday', () {
      // 2026-12-02 الأربعاء
      expect(Baghdad.startOfWeek(DateTime.utc(2026, 12, 2)), DateTime.utc(2026, 11, 28));
      expect(Baghdad.startOfWeek(DateTime.utc(2026, 11, 28)), DateTime.utc(2026, 11, 28));
    });
  });

  group('installment allocation', () {
    test('partial and overdue states', () {
      final past = Baghdad.today().subtract(const Duration(days: 40));
      final items = [
        Installment(seq: 0, dueDate: past, amount: 300000),
        Installment(seq: 1, dueDate: past.add(const Duration(days: 10)), amount: 100000),
        Installment(seq: 2, dueDate: Baghdad.today().add(const Duration(days: 20)), amount: 100000),
      ];
      final v = allocateInstallments(items, 350000);
      expect(v.map((e) => e.state).toList(), [
        InstallmentState.paid,
        InstallmentState.overdue,
        InstallmentState.upcoming,
      ]);
      expect(v[1].covered, 50000);
    });
  });

  test('Iraqi phone normalization for WhatsApp', () {
    expect(normalizeIraqiPhone('07701234567'), '9647701234567');
    expect(normalizeIraqiPhone('+9647701234567'), '9647701234567');
  });
}
