import 'dart:ui' as ui;
import 'package:app21/character_catalog_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Три существующих арта имеют согласованные размеры', () async {
    final expected = <String, (int, int)>{
      ayanaMiniIcon: (32, 32),
      ayanaFrontIdle: (16, 32),
      ayanaPortrait: (125, 125),
    };
    for (final entry in expected.entries) {
      final data = await rootBundle.load(entry.key);
      final codec = await ui.instantiateImageCodec(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      try {
        expect(codec.frameCount, 1);
        final image = (await codec.getNextFrame()).image;
        try {
          expect((image.width, image.height), entry.value);
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    }
  });

  testWidgets('375 px: каталог позволяет просмотр, но не выдаёт облик',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const MaterialApp(home: CharacterCatalogPage()));
    await tester.pumpAndSettle();
    expect(find.text('Отонаши Аяна'), findsOneWidget);
    expect(
        find.text('Не получена · условие открытия не задано'), findsOneWidget);
    await tester.tap(find.text('Отонаши Аяна'));
    await tester.pumpAndSettle();
    expect(find.text('Условие открытия не задано'), findsOneWidget);
    expect(find.text('Не получена'), findsOneWidget);
    expect(find.text('Портрет · 125 × 125'), findsOneWidget);
    expect(find.text('Спрайт · 16 × 32'), findsOneWidget);
    expect(find.text('Иконка · 32 × 32'), findsOneWidget);
    expect(find.text('Получить'), findsNothing);
    expect(find.text('Экипировать'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
