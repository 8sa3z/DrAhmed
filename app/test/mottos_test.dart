import 'package:dr_ahmed_general/features/home/mottos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('signature in brackets is split from the motto', () {
    final m = splitMotto('فخور بيك يا دكتور، كمّل ( اخوك صابر )');
    expect(m.text, 'فخور بيك يا دكتور، كمّل');
    expect(m.signature, 'اخوك صابر');
    final n = splitMotto('بسم الله… وعلى بركة الله نبدي');
    expect(n.signature, isNull);
  });

  test('daily index stays in range', () {
    expect(todayMottoIndex(0), -1);
    for (final len in [1, 8, 14]) {
      final i = todayMottoIndex(len);
      expect(i >= 0 && i < len, isTrue);
    }
  });

  test('mottos come from settings, defaults when missing', () {
    expect(mottosFor({}, MottoAudience.staff), isNotEmpty);
    expect(mottosFor({'mottos': {'staff': ['أ', ' ', 'ب']}}, MottoAudience.staff), ['أ', 'ب']);
  });
}
