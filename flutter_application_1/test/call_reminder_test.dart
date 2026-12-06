// Arama hatırlatıcısı ayarının varsayılanını ve kalıcılığını sınar.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/core/notifications/incoming_call_settings.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (call) async => true,
    );
  });
  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      null,
    );
  });

  test(
    'Call reminder is off by default and falls back to Hatırlatıcı',
    () async {
      SharedPreferences.setMockInitialValues({});
      expect(await callReminderEnabled(), isFalse);
      expect(await callReminderText(), kDefaultCallReminderText);
    },
  );

  testWidgets('Switch and custom text persist across reopening', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({kCallReminderEnabledKey: false});
    Widget panel() => const MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: CallReminderSetting())),
    );
    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(await callReminderEnabled(), isTrue);

    await tester.tap(find.text('Hatırlatıcı yazısı'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Beni ara');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(await callReminderText(), 'Beni ara');
    expect(find.text('Beni ara'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
    expect(find.text('Beni ara'), findsOneWidget);
  });

  testWidgets('Blank reminder text returns to the default', (tester) async {
    SharedPreferences.setMockInitialValues({kCallReminderTextKey: 'Özel'});
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: CallReminderSetting()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hatırlatıcı yazısı'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '   ');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(await callReminderText(), kDefaultCallReminderText);
  });

  test('Alarm-only mode also disables the optional call reminder', () async {
    SharedPreferences.setMockInitialValues({kCallReminderEnabledKey: true});
    await setAlarmOnlyPreferences();
    expect(await callReminderEnabled(), isFalse);
  });
}
