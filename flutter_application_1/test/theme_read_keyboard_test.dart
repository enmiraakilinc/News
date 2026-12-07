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

  test('orange theme is the vivid warm Instagram-like orange', () {
    final scheme = ChatThemes.theme('orange').colorScheme;
    expect(scheme.primary, const Color(0xffff7f3f));
    final hsv = HSVColor.fromColor(scheme.primaryContainer);
    expect(hsv.hue, inInclusiveRange(15, 30));
    expect(hsv.saturation, greaterThan(.85));
  });

  test(
    'soft themes are light and the custom theme follows the chosen color',
    () async {
      for (final name in ['peach', 'mint', 'lilac']) {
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
          greaterThanOrEqualTo(3),
          reason: '$name read on sent bubble',
        );
        // Okundu, siradan durum yazisindan farkli gorunur.
        expect(colors.read, isNot(colors.onSent), reason: '$name distinct');
      }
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

  testWidgets('custom color dialog only applies a valid code', (tester) async {
    int? result;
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
    await tester.enterText(find.byKey(const Key('custom-color-hex')), '#zz');
    await tester.pump();
    final apply = find.widgetWithText(FilledButton, 'Uygula');
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    expect(find.text('Örnek: #FF9A76 veya #F97'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('custom-color-hex')),
      '#B9A6E8',
    );
    await tester.pump();
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(result, 0xffb9a6e8);
  });
}
