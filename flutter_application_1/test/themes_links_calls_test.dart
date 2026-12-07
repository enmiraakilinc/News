// Kaydedilen ozel temalar, renk secici, uygulama baglantisi, cevapsiz arama
// kurali ve ders notu baglantilari.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/core/theme/chat_theme.dart';
import 'package:flutter_application_1/core/widgets/in_app_browser.dart';
import 'package:flutter_application_1/features/calls/call_state.dart';
import 'package:flutter_application_1/features/study/course_screen.dart';
import 'package:flutter_application_1/features/settings/app_settings_screen.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ChatThemes.reloadForTest();
  });

  test('saved custom themes keep their name, mode and color', () async {
    final key = await ChatThemes.saveCustomTheme(
      name: 'Gece turuncusu',
      color: 0xffff7700,
      dark: true,
    );
    expect(ChatThemes.displayName(key), 'Gece turuncusu');
    final dark = ChatThemes.theme(key).colorScheme;
    expect(dark.brightness, Brightness.dark);
    expect(dark.onSurface, Colors.white);

    // Duzenleme ayni anahtari korur; tema yeniden kurulur.
    final same = await ChatThemes.saveCustomTheme(
      id: ChatThemes.customTheme(key)!.id,
      name: 'Sabah',
      color: 0xffffd0a0,
      dark: false,
    );
    expect(same, key);
    final light = ChatThemes.theme(key).colorScheme;
    expect(light.brightness, Brightness.light);
    expect(light.onSurface, Colors.black);

    // Uygulama yeniden acilinca liste geri gelir.
    await ChatThemes.reloadForTest();
    expect(ChatThemes.customTheme(key)?.name, 'Sabah');
    expect(ChatThemes.validTheme(key), key);

    await ChatThemes.choose(key);
    await ChatThemes.deleteCustomTheme(ChatThemes.customTheme(key)!.id);
    expect(ChatThemes.customTheme(key), isNull);
    expect(ChatThemes.selected.value, ChatThemes.fallbackTheme);
    expect(ChatThemes.validTheme(key), isNull);
  });

  test('old single custom color becomes a saved "Özel renk" theme', () async {
    SharedPreferences.setMockInitialValues({
      'neural_chat_theme': 'custom',
      'neural_chat_custom_color': 0xff1b1f3b,
      'neural_chat_custom_dark': true,
    });
    await ChatThemes.reloadForTest();
    expect(ChatThemes.selected.value, 'custom:legacy');
    expect(ChatThemes.displayName('custom:legacy'), 'Özel renk');
    expect(ChatThemes.customTheme('custom:legacy')!.dark, isTrue);
  });

  testWidgets('picker lists saved themes under the right heading', (
    tester,
  ) async {
    final darkKey = await ChatThemes.saveCustomTheme(
      name: 'Koyu deniz',
      color: 0xff12406b,
      dark: true,
    );
    await ChatThemes.saveCustomTheme(
      name: 'Açık şeftali',
      color: 0xffffc0a0,
      dark: false,
    );
    final chosen = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ListView(
              children: themePickerOptions(
                context,
                selected: darkKey,
                onChoose: (value) async => chosen.add(value),
              ),
            ),
          ),
        ),
      ),
    );
    double y(String text) => tester.getCenter(find.textContaining(text)).dy;
    final lightHeader = y('Aydınlık Temalar'),
        darkHeader = y('Karanlık Temalar');
    expect(y('Açık şeftali'), inExclusiveRange(lightHeader, darkHeader));
    expect(y('Koyu deniz'), greaterThan(darkHeader));
    expect(find.text('✓ Koyu deniz'), findsOneWidget);
    expect(find.text('Yeni özel tema'), findsOneWidget);
    await tester.tap(
      find.byKey(Key('theme-edit-${ChatThemes.customTheme(darkKey)!.id}')),
    );
    expect(chosen, ['edit:${ChatThemes.customTheme(darkKey)!.id}']);
  });

  testWidgets('visual color picker updates the hex code', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CustomColorDialog())),
    );
    final before = tester
        .widget<TextField>(find.byKey(const Key('custom-color-hex')))
        .controller!
        .text;
    await tester.drag(
      find.byKey(const Key('custom-color-hue')),
      const Offset(-120, 0),
    );
    await tester.pump();
    final after = tester
        .widget<TextField>(find.byKey(const Key('custom-color-hex')))
        .controller!
        .text;
    expect(after, isNot(before));
    expect(ChatThemes.parseHexColor(after), isNotNull);
  });

  test('"Uygulamaya geç" link is recognised as our own app', () {
    expect(isOwnAppLink(Uri.parse('neuralscope://open')), isTrue);
    expect(
      isOwnAppLink(
        Uri.parse(
          'intent://open#Intent;scheme=neuralscope;package=com.melek.stargaleri;'
          'S.browser_fallback_url=https%3A%2F%2Fx%2Fadmin%2F%23uygulama-acilamadi;end',
        ),
      ),
      isTrue,
    );
    expect(isOwnAppLink(Uri.parse('https://example.com')), isFalse);
    expect(
      intentTarget(
        Uri.parse('intent://maps/place#Intent;scheme=geo;package=x;end'),
      ),
      Uri.parse('geo://maps/place'),
    );
    expect(
      intentTarget(Uri.parse('intent://x#Intent;scheme=javascript;end')),
      isNull,
    );
  });

  test('only unanswered or cancelled outgoing calls are missed', () async {
    for (final reason in ['unanswered', 'caller_cancelled']) {
      expect(
        isMissedCall(incoming: false, answered: false, reason: reason),
        isTrue,
      );
    }
    expect(
      isMissedCall(incoming: false, answered: true, reason: 'call_ended'),
      isFalse,
    );
    expect(
      isMissedCall(incoming: true, answered: false, reason: 'rejected'),
      isFalse,
    );
    expect(
      isMissedCall(incoming: false, answered: false, reason: 'rejected'),
      isFalse,
    );
    expect(
      voiceCallEventText(video: false, reason: 'missed'),
      '📞 Sesli arama · Cevapsız arama',
    );
    expect(await missedCallLogEnabled('chat/a'), isTrue);
    await setMissedCallLog('chat/a', false);
    expect(await missedCallLogEnabled('chat/a'), isFalse);
    expect(await missedCallLogEnabled('chat/b'), isTrue);
  });

  testWidgets('exit reasons are hidden from settings but open on long press', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: AppSettingsScreen()));
    await tester.pump();
    expect(find.text('Son kapanma nedenleri'), findsNothing);
    await tester.longPress(find.byKey(const Key('settings-title')));
    // Yerel kanal cagrisi gercek zamanli; kisa bir gercek bekleme.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Son kapanma nedenleri'), findsOneWidget);
  });

  test('links in a course note are found for copying', () {
    expect(
      courseNoteLinks(
        'Ders: https://okul.edu/ders?id=3. Ek: www.ornek.com, tekrar https://okul.edu/ders?id=3',
      ),
      ['https://okul.edu/ders?id=3', 'www.ornek.com'],
    );
    expect(courseNoteLinks('bağlantı yok'), isEmpty);
  });
}
