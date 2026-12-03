import 'package:dr_ahmed_general/data/notifications_repo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reminder template fills name, Arabic date and time', () {
    final s = MessageTemplates.fill(MessageTemplates.reminder, name: 'زينب', at: DateTime.utc(2026, 12, 3, 16, 30));
    expect(s, contains('زينب'));
    expect(s, contains('3 كانون الأول 2026'));
    expect(s, contains('4:30'));
    expect(s, isNot(contains('{')));
  });

  test('overdue template formats IQD amount', () {
    final s = MessageTemplates.fill(MessageTemplates.overdue, name: 'علي', amount: 250000);
    expect(s, contains('250,000 د.ع'));
  });
}
