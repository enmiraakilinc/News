// İlgili ekran veya kuralın otomatik sınamasıdır.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/core/notifications/notif_prefs.dart';
import 'package:flutter_application_1/core/notifications/incoming_call_settings.dart';
import 'package:flutter_application_1/core/data/neural_endpoint.dart';

void main() {
  // Bu testler yerel (Oracle dışı) not/bildirim davranışını sınar.
  setUpAll(() => neuralPostgresPrimaryForTesting = false);
  tearDownAll(() => neuralPostgresPrimaryForTesting = null);
  test(
    'Private defaults hide ordinary content once and retain later choices',
    () async {
      SharedPreferences.setMockInitialValues({
        'content_notification_chats': true,
        'alarm_notifications_enabled': true,
      });
      final preferences = await SharedPreferences.getInstance();
      await applyPrivateContentDefaults(preferences);
      expect(await chatNotificationsEnabled(), false);
      expect(await contentNotificationEnabled(kNotifNews), false);
      expect(preferences.getBool('alarm_notifications_enabled'), true);
      await preferences.setBool('content_notification_chats', true);
      await applyPrivateContentDefaults(preferences);
      expect(await chatNotificationsEnabled(), true);
    },
  );
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (_) async => null,
    );
  });
  setUp(
    () => SharedPreferences.setMockInitialValues({
      kPushBarKey: true,
      'alarm_notifications_enabled': true,
    }),
  );
  test(
    'Voice and video calls inherit old preference once but can be changed independently',
    () async {
      final p = await SharedPreferences.getInstance();
      await p.setBool('call_notifications_enabled', false);
      // Okuma sirasinda eski ortak arama ayarina geri dusulmez...
      expect(await incomingCallsEnabled(), isTrue);
      // ...eski secim yalnizca bir kerelik tasimayla aktarilir.
      await migrateNotificationPreferences();
      expect(await incomingCallsEnabled(), isFalse);
      expect(await incomingCallsEnabled(video: true), isFalse);
      await p.setBool('video_call_notifications_enabled', true);
      expect(await incomingCallsEnabled(), isFalse);
      expect(await incomingCallsEnabled(video: true), isTrue);
      await setAlarmOnlyPreferences();
      expect(await incomingCallsEnabled(video: true), isFalse);
    },
  );
  test('Heart reminder is separate, disguisable and off in alarm-only', () async {
    final p = await SharedPreferences.getInstance();
    expect((await heartNotif()).defaultText, 'Aklımdasın ❤️');
    await p.setBool('notif_disguised', true);
    expect((await heartNotif()).defaultText, kNotifUpdates.defaultText);
    await setAlarmOnlyPreferences();
    expect(await contentNotificationEnabled(kNotifHeart), isFalse);
  });
  testWidgets('Background call notification text persists after editing', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CallNotificationTextSetting())),
    );
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Benim başlığım');
    await tester.enterText(find.byType(TextField).at(1), 'Benim yazım');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    final p = await SharedPreferences.getInstance();
    expect(p.getString('incoming_call_title'), 'Benim başlığım');
    expect(p.getString('incoming_call_body'), 'Benim yazım');
  });
  test(
    'Preference migration preserves choices and prevents the legacy master changing other features',
    () async {
      final p = await SharedPreferences.getInstance();
      await p.setBool('content_notification_timeline', false);
      await migrateNotificationPreferences();
      await p.setBool(kPushBarKey, false);
      await setChatNotifications(false);
      expect(await contentNotificationEnabled(kNotifTimeline), isFalse);
      expect(await contentNotificationEnabled(kNotifQuestions), isTrue);
      expect(await contentNotificationEnabled(kNotifLetters), isTrue);
      await migrateNotificationPreferences();
      expect(await contentNotificationEnabled(kNotifQuestions), isTrue);
    },
  );
  test(
    'Alarm-only mode disables every content source and calls without changing personal wake consents',
    () async {
      final p = await SharedPreferences.getInstance();
      await p.setBool('wakeup_disabled_example', false);
      await setAlarmOnlyPreferences();
      for (final kind in [
        kNotifChats,
        ...kAllContentNotifs,
        kNotifUpdates,
        kNotifStorage,
      ]) {
        expect(
          await contentNotificationEnabled(kind),
          isFalse,
          reason: kind.label,
        );
      }
      expect(await incomingCallsEnabled(), isFalse);
      expect(await contentNotificationEnabled(kNotifNews), isTrue);
      expect(p.getBool('alarm_notifications_enabled'), isTrue);
      expect(p.getBool('wakeup_disabled_example'), isFalse);
      expect(p.getBool('notif_active'), isFalse);
    },
  );
  testWidgets(
    'Turning off persists and stays visibly off even if notification cleanup fails',
    (tester) async {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        (call) async {
          if (call.method == 'cancel') {
            throw PlatformException(code: 'cleanup_failed');
          }
          return true;
        },
      );
      Future<void> open() => tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: FeatureNotificationSwitch(kind: kNotifTimeline)),
        ),
      );
      await open();
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isTrue,
      );
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      expect(await contentNotificationEnabled(kNotifTimeline), isFalse);
      await tester.pumpWidget(const SizedBox());
      await open();
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
    },
  );
  testWidgets(
    'Suspended kinds are hidden and stay off; remaining switches work independently',
    (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        (_) async => null,
      );
      final p = await SharedPreferences.getInstance();
      // Eskiden acik birakilmis olsa da kapali sayilir.
      for (final kind in [kNotifWishes, kNotifHidden, kNotifNotes]) {
        await p.setBool('content_notification_${kind.collection}', true);
      }
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: ContentNotificationSettings()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in [
        'Ortak Dilekler',
        'Gizli Resimler',
        'Özel Günler & Notlar',
      ]) {
        expect(find.widgetWithText(SwitchListTile, label), findsNothing);
      }
      for (final kind in [kNotifWishes, kNotifHidden, kNotifNotes]) {
        expect(await contentNotificationEnabled(kind), isFalse);
      }
      for (final label in [
        'Mektuplar',
        'Günün Sorusu',
        kNotifUpdates.label,
        kNotifStorage.label,
      ]) {
        expect(find.widgetWithText(SwitchListTile, label), findsOneWidget);
      }
      final before = await contentNotificationEnabled(kNotifQuestions);
      await tester.ensureVisible(
        find.widgetWithText(SwitchListTile, kNotifStorage.label),
      );
      await tester.tap(
        find.widgetWithText(SwitchListTile, kNotifStorage.label),
      );
      await tester.pumpAndSettle();
      expect(await contentNotificationEnabled(kNotifQuestions), before);
      expect(
        (await SharedPreferences.getInstance()).getBool(
          'alarm_notifications_enabled',
        ),
        isTrue,
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        null,
      );
    },
  );
}
