// Tema renkleri, ozel renk, "okundu" rengi ve klavye akiciligi sinamasi.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/core/theme/chat_theme.dart';
import 'package:flutter_application_1/features/chat/chat_widgets.dart';
import 'package:flutter_application_1/features/chat/conversation_style.dart';
import 'package:flutter_application_1/features/chat/delivery_status.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('hex color input accepts short and long codes and rejects junk', () {
    expect(ChatThemes.parseHexColor('#FF9A76'), 0xffff9a76);
    expect(ChatThemes.parseHexColor('ff9a76'), 0xffff9a76);
    expect(ChatThemes.parseHexColor(' #f97 '), 0xffff9977);
    for (final bad in [
      '',
      '#',
      '#12',
      '#12345',
      '#GGGGGG',
      'red',
      '#FF9A7600',
    ]) {
      expect(ChatThemes.parseHexColor(bad), isNull, reason: bad);
    }
    expect(ChatThemes.hexOf(0xffff9a76), '#FF9A76');
  });

  test('orange theme uses #D46F11 with a matching readable bubble', () {
    final scheme = ChatThemes.theme('orange').colorScheme;
    expect(scheme.primary, const Color(0xffd46f11));
    expect(
      ConversationColors.contrast(
        scheme.onPrimaryContainer,
        scheme.primaryContainer,
      ),
      greaterThanOrEqualTo(4.5),
    );
    final hsv = HSVColor.fromColor(scheme.primaryContainer);
    expect(hsv.hue, inInclusiveRange(15, 30));
    expect(hsv.saturation, greaterThan(.85));
  });

  test(
    'soft themes are light and the custom theme follows the chosen color',
    () async {
      for (final name in ['lilac']) {
        expect(
          ChatThemes.theme(name).colorScheme.brightness,
          Brightness.light,
          reason: name,
        );
      }
      await ChatThemes.chooseCustomColor(0xff9ccbf0);
      final light = ChatThemes.theme('custom').colorScheme;
      expect(light.brightness, Brightness.light);
      await ChatThemes.chooseCustomColor(0xff1b1f3b);
      final dark = ChatThemes.theme('custom').colorScheme;
      expect(dark.brightness, Brightness.dark);
      expect(light.primary, isNot(dark.primary));
      expect(
        (await SharedPreferences.getInstance()).getInt(
          'neural_chat_custom_color',
        ),
        0xff1b1f3b,
      );
      await ChatThemes.chooseCustomColor(ChatThemes.defaultCustomColor);
    },
  );

  test(
    'read receipt color is clearly visible on the sent bubble in every theme',
    () {
      for (final name in ChatThemes.names.keys) {
        final colors = ConversationColors(
          ChatThemes.conversationTheme(name).colorScheme,
        );
        expect(
          ConversationColors.contrast(colors.read, colors.sent),
          greaterThanOrEqualTo(4.5),
          reason: '$name read on sent bubble',
        );
        // Okundu, siradan durum yazisindan farkli gorunur.
        expect(colors.read, isNot(colors.onSent), reason: '$name distinct');
      }
    },
  );

  test('removed themes move saved choices to the nearest remaining one', () {
    expect(ChatThemes.lightThemes, {'lilac'});
    for (final removed in ['dark', 'light', 'purple', 'peach', 'mint']) {
      expect(ChatThemes.names.containsKey(removed), isFalse, reason: removed);
    }
    expect(ChatThemes.validTheme('dark'), 'blue');
    expect(ChatThemes.validTheme('purple'), 'moon');
    for (final light in ['light', 'peach', 'mint', 'mist']) {
      expect(ChatThemes.validTheme(light), 'lilac', reason: light);
    }
    expect(ChatThemes.validTheme('love'), 'love');
    expect(ChatThemes.validTheme('nope'), isNull);
  });

  test('saved removed theme is rewritten on load', () async {
    SharedPreferences.setMockInitialValues({'neural_chat_theme': 'peach'});
    await ChatThemes.reloadForTest();
    expect(ChatThemes.selected.value, 'lilac');
    expect(
      (await SharedPreferences.getInstance()).getString('neural_chat_theme'),
      'lilac',
    );
  });

  test(
    'only the chosen light themes stay light; love follows moon on black',
    () {
      for (final name in ChatThemes.names.keys) {
        final scheme = ChatThemes.theme(name).colorScheme;
        expect(
          scheme.brightness,
          ChatThemes.lightThemes.contains(name)
              ? Brightness.light
              : Brightness.dark,
          reason: name,
        );
        if (!ChatThemes.lightThemes.contains(name)) {
          expect(scheme.surface, const Color(0xff0d0d0e), reason: name);
        }
        // Karanlikta yazilar beyaz, aydinlikta siyah; balon yazisi da ayni.
        final text = ChatThemes.lightThemes.contains(name)
            ? Colors.black
            : Colors.white;
        expect(scheme.onSurface, text, reason: name);
        expect(scheme.onPrimaryContainer, text, reason: name);
        expect(
          ConversationColors.contrast(text, scheme.primaryContainer),
          greaterThanOrEqualTo(4.5),
          reason: '$name bubble',
        );
        // Yazilar zeminde rahat okunur.
        expect(
          ConversationColors.contrast(scheme.onSurface, scheme.surface),
          greaterThanOrEqualTo(7),
          reason: name,
        );
      }
      final love = ChatThemes.theme('love').colorScheme;
      expect(love.primaryContainer, const Color(0xff7a0c17));
      expect(love.primary, const Color(0xffe5586a));
      final hsv = HSVColor.fromColor(love.primaryContainer);
      expect(
        hsv.hue,
        anyOf(lessThan(10), greaterThan(345)),
      ); // kirmizi, mor degil
    },
  );

  testWidgets('read status is drawn in the read color, sent status is not', (
    tester,
  ) async {
    Future<TextSpan?> readSpan(String status) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ChatThemes.conversationTheme('orange'),
          home: Scaffold(
            body: MessageBubble(
              mine: true,
              text: 'Merhaba',
              time: '10:00',
              status: status,
            ),
          ),
        ),
      );
      final rich = tester
          .widgetList<Text>(find.byType(Text))
          .where(
            (text) => text.textSpan?.toPlainText().contains('10:00') == true,
          );
      if (rich.isEmpty) return null;
      final span = rich.single.textSpan! as TextSpan;
      return span.children!.whereType<TextSpan>().firstWhere(
        (child) => child.text == chatReadLabel,
      );
    }

    final read = await readSpan('$chatReadLabel · düzenlendi');
    final colors = ConversationColors(
      ChatThemes.conversationTheme('orange').colorScheme,
    );
    expect(read!.style!.color, colors.read);
    expect(find.text('10:00  ✓✓ Okundu · düzenlendi'), findsOneWidget);
    expect(await readSpan('✓ Gönderildi'), isNull);
    expect(find.text('10:00  ✓ Gönderildi'), findsOneWidget);
  });

  testWidgets('composer follows the keyboard without rebuilding on every frame', (
    tester,
  ) async {
    var insets = 0.0;
    late StateSetter setOuter;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          setOuter = setState;
          return MediaQuery(
            data: MediaQueryData(viewInsets: EdgeInsets.only(bottom: insets)),
            child: MaterialApp(
              home: Scaffold(
                resizeToAvoidBottomInset: false,
                bottomNavigationBar: ChatComposer(onSend: (_, _) async {}),
              ),
            ),
          );
        },
      ),
    );
    TextField field() => tester.widget<TextField>(find.byType(TextField));
    expect(field().maxLines, 5);
    final closedBottom = tester.getBottomLeft(find.byType(TextField)).dy;

    // Klavye acilirken birkac ara kare: alan kayar, satir siniri bir kez degisir.
    for (final value in [80.0, 160.0, 300.0]) {
      setOuter(() => insets = value);
      await tester.pump();
      expect(field().maxLines, 3);
    }
    final openBottom = tester.getBottomLeft(find.byType(TextField)).dy;
    expect(closedBottom - openBottom, greaterThan(250));

    setOuter(() => insets = 0);
    await tester.pump();
    expect(field().maxLines, 5);
  });

  testWidgets('custom color dialog: hex only, dark or light, valid code', (
    tester,
  ) async {
    // Telefon boyu ekran: pencere (renk seciciyle) tam sigar.
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    CustomThemeChoice? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await showCustomColorDialog(context),
            child: const Text('aç'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
    // Hazir renk onerisi yok.
    expect(find.byType(CircleAvatar), findsOneWidget);
    await tester.enterText(find.byKey(const Key('custom-color-hex')), '#zz');
    await tester.pump();
    final apply = find.widgetWithText(FilledButton, 'Kaydet');
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    expect(find.text('Örnek: #FF9A76 veya #F97'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('custom-color-hex')),
      '#B9A6E8',
    );
    await tester.pump();
    // Ad bos: kaydedilemez.
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('custom-theme-name')), 'Gece');
    // Pencere renk seciciyle uzadi; secenek once gorunur alana kaydirilir.
    await tester.ensureVisible(find.text('Karanlık'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Karanlık'), warnIfMissed: true);
    await tester.pump();
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(result!.color, 0xffb9a6e8);
    expect(result!.dark, isTrue);
    expect(result!.name, 'Gece');

    await ChatThemes.chooseCustomColor(result!.color, dark: result!.dark);
    expect(ChatThemes.theme('custom').colorScheme.brightness, Brightness.dark);
    await ChatThemes.chooseCustomColor(0xffb9a6e8, dark: false);
    expect(ChatThemes.theme('custom').colorScheme.brightness, Brightness.light);
    await ChatThemes.chooseCustomColor(ChatThemes.defaultCustomColor);
  });
}
