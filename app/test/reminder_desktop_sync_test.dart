import 'dart:io';

import 'package:app21/reminders.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final native = Platform.isIOS || Platform.isAndroid;

  Future<void> expectDesktopSync(WidgetTester tester) async {
    ReminderSyncReport? result;
    final pending = syncReminderRules().then((report) => result = report);
    await tester.pump();
    expect(result, isNotNull);
    expect(result!.warning, 'Доставка напоминаний проверяется на телефоне.');
    expect(result!.permission, isNull);
    await pending;
  }

  testWidgets('Desktop lifecycle reminder refresh is independent of a database',
      expectDesktopSync,
      skip: native);

  testWidgets('Next widget zone can refresh desktop reminders without hanging',
      expectDesktopSync,
      skip: native);
}
