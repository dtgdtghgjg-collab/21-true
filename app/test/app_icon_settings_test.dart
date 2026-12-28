import 'package:app21/app_icon_settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/app21/icon');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('Unsupported desktop does not contact native channel', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      throw PlatformException(code: 'Unexpected');
    });
    final gateway =
        NativeAppIconGateway(platformAvailable: false, channel: channel);
    final state = await gateway.read();
    expect(state.platformAvailable, isFalse);
    expect(state.supported, isFalse);
    expect(state.variants, isEmpty);
    await expectLater(gateway.select('other'), throwsStateError);
    expect(calls, 0);
  });

  test('Only bundled variants are sent; actual native state is read back',
      () async {
    String? current;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'select') {
        current = (call.arguments as Map)['name'] as String?;
      }
      return {
        'supported': true,
        'current': current,
        'variants': ['Bundled']
      };
    });
    final gateway =
        NativeAppIconGateway(platformAvailable: true, channel: channel);
    expect((await gateway.read()).current, isNull);
    await expectLater(gateway.select('unbundled'), throwsStateError);
    expect(calls.where((e) => e == 'select'), isEmpty);
    expect((await gateway.select('Bundled')).current, 'Bundled');
    expect((await gateway.read()).current, 'Bundled');
    expect((await gateway.select(null)).current, isNull);
    expect(calls.where((e) => e == 'select'), hasLength(2));
  });

  testWidgets('Native failure preserves previous icon; no fake selection',
      (tester) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'select') {
        throw PlatformException(code: 'ICON_CHANGE_FAILED');
      }
      return {
        'supported': true,
        'current': null,
        'variants': ['RedBlueIcon'],
      };
    });
    final gateway =
        NativeAppIconGateway(platformAvailable: true, channel: channel);
    await tester
        .pumpWidget(MaterialApp(home: AppIconSettingsPage(gateway: gateway)));
    await tester.pumpAndSettle();
    expect(find.text('Текущая иконка'), findsOneWidget);
    expect(find.text('Красно-синяя'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-icon-RedBlueIcon')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Не удалось подтвердить смену'), findsOneWidget);
    final primary =
        tester.widget<ListTile>(find.byKey(const ValueKey('app-icon-primary')));
    expect(primary.subtitle, isNotNull);
    final alternate = tester
        .widget<ListTile>(find.byKey(const ValueKey('app-icon-RedBlueIcon')));
    expect(alternate.subtitle, isNull);
  });

  testWidgets('No bundled variants: honest default, no selectable alternates',
      (tester) async {
    messenger.setMockMethodCallHandler(
        channel,
        (call) async => {
              'supported': false,
              'current': null,
              'variants': <String>[],
            });
    final gateway =
        NativeAppIconGateway(platformAvailable: true, channel: channel);
    await tester
        .pumpWidget(MaterialApp(home: AppIconSettingsPage(gateway: gateway)));
    await tester.pumpAndSettle();
    expect(
        find.text('В этой сборке нет дополнительных иконок.'), findsOneWidget);
    final primary =
        tester.widget<ListTile>(find.byKey(const ValueKey('app-icon-primary')));
    expect(primary.onTap, isNull);
  });
}
