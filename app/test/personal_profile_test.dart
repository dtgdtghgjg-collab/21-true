import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:app21/avatar_crop.dart';
import 'package:app21/journal.dart';
import 'package:app21/personal_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late Database db;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-personal-profile');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
  });
  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  test('Личный профиль по умолчанию пуст; незаполненные поля не сохраняются',
      () async {
    expect((await readPersonalProfile(db)).firstName, '');
    expect((await readPersonalProfile(db)).fields, isEmpty);
    await savePersonalProfile(
        db,
        const PersonalProfileData(firstName: ' Аня ', lastName: ' ', fields: [
          (label: ' Любимая игра ', value: '  Шахматы '),
          (label: 'Учёба', value: '  '),
          (label: ' ', value: 'Лишнее')
        ]));
    final result = await readPersonalProfile(db);
    expect(result.firstName, 'Аня');
    expect(result.lastName, '');
    expect(result.patronymic, '');
    expect(result.fields, [(label: 'Любимая игра', value: 'Шахматы')]);
    await savePersonalProfile(db,
        const PersonalProfileData(fields: [(label: 'Манга', value: 'Пример')]));
    expect((await db.query('user_profile')), isEmpty);
    expect((await readPersonalProfile(db)).fields,
        [(label: 'Манга', value: 'Пример')]);
    await savePersonalProfile(db, const PersonalProfileData());
    expect((await db.query('user_profile_fields')), isEmpty);
  });

  test('Кадрированный PNG 384×384 хранится в профиле и удаляется', () async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
        const Rect.fromLTWH(0, 0, 800, 400), Paint()..color = Colors.blue);
    canvas.drawRect(const Rect.fromLTWH(0, 200, 200, 200),
        Paint()..color = const Color(0xffff0000));
    final picture = recorder.endRecording();
    final image = await picture.toImage(800, 400);
    picture.dispose();
    try {
      final rect = avatarCropRect(image, const Offset(0, 500), 2);
      expect(rect, const Rect.fromLTWH(0, 200, 200, 200));
      final png = await renderAvatarCrop(image, rect);
      expect(png.length, lessThan(1024 * 1024));
      final encoded = base64Encode(png);
      expect(avatarBytes(encoded), png);
      final decoded = await decodeAvatarPhoto(png);
      expect(decoded.width, 384);
      expect(decoded.height, 384);
      try {
        final pixels =
            (await decoded.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        final i = (192 * 384 + 192) * 4;
        expect([
          for (var offset = 0; offset < 4; offset++) pixels.getUint8(i + offset)
        ], [
          255,
          0,
          0,
          255
        ]);
      } finally {
        decoded.dispose();
      }
      expect(await isValidAvatar(encoded), isTrue);
      expect(await isValidAvatar(''), isTrue);
      await savePersonalProfile(
          db, PersonalProfileData(firstName: 'Ая', avatarBase64: encoded));
      expect((await readPersonalProfile(db)).avatarBase64, encoded);
      final headerOnly = base64Encode(png.sublist(0, 33));
      final badCrc = Uint8List.fromList(png);
      badCrc[29] ^= 1; // Keep header and chunk structure, but corrupt IHDR CRC.
      final missingEnd = base64Encode(png.sublist(0, png.length - 12));
      for (final invalid in [
        'broken',
        headerOnly,
        missingEnd,
        base64Encode(badCrc)
      ]) {
        expect(await isValidAvatar(invalid), isFalse);
        await expectLater(
            savePersonalProfile(
                db,
                PersonalProfileData(
                    firstName: 'Не сохранять', avatarBase64: invalid)),
            throwsFormatException);
        final preserved = await readPersonalProfile(db);
        expect(preserved.firstName, 'Ая');
        expect(preserved.avatarBase64, encoded);
      }
      await savePersonalProfile(
          db, const PersonalProfileData(firstName: 'Имя'));
      expect((await readPersonalProfile(db)).avatarBase64, '');
    } finally {
      image.dispose();
    }
  });

  testWidgets('Свой текст и пустые поля: сохранить, открыть и удалить',
      (tester) async {
    Future<void> tapFormButton(Finder target) async {
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final scrollable = find
          .descendant(
              of: find.byType(ListView), matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(target, 150, scrollable: scrollable);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      expect(target.hitTestable(), findsOneWidget);
      await tester.tap(target.hitTestable());
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView(children: [
      PersonalProfileCard(openProfile: () async => db)
    ]))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Редактировать профиль'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Имя'), ' Ая ');
    final add = find.text('Добавить поле');
    await tapFormButton(add);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Название поля'), ' Любимая манга ');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Значение'), 'Моя история');
    await tapFormButton(add);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Название поля').last,
        'Пустое поле');
    final save = find.text('Сохранить профиль');
    await tapFormButton(save);
    expect(find.text('Ая'), findsOneWidget);
    expect(find.text('Любимая манга'), findsOneWidget);
    expect(find.text('Моя история'), findsOneWidget);
    expect(find.text('Пустое поле'), findsNothing);
    expect(find.text('Фамилия'), findsNothing);
    await tester.tap(find.byTooltip('Редактировать профиль'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Имя'), 'Не сохранять');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Ая'), findsOneWidget);
    expect(find.text('Не сохранять'), findsNothing);
    await tester.tap(find.byTooltip('Редактировать профиль'));
    await tester.pumpAndSettle();
    await tapFormButton(find.text('Удалить поле'));
    await tapFormButton(save);
    expect(find.text('Любимая манга'), findsNothing);
  });
}
