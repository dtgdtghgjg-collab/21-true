import 'package:app21/journal.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Все отметки одного локального дня используют один ключ', () {
    expect(dayKey(DateTime(2026, 12, 31, 23, 59)), '2026-12-31');
    expect(dayKey(DateTime(2027)), '2027-01-01');
  });
}
