// Özel temanın düğme, çubuk, geçiş ve balon şeffaflığı ayarları.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/core/theme/chat_theme.dart';
import 'package:flutter_application_1/features/chat/conversation_style.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ChatThemes.reloadForTest();
  });

  test('unset settings leave the theme as before', () async {
    final key = await ChatThemes.saveCustomTheme(
      name: 'Sade',
      color: 0xff12406b,
      dark: true,
    );
    final style = ChatThemes.theme(key).extension<BubbleStyle>()!;
    expect(style.button, isNull);
    expect(style.bar, isNull);
    expect(style.gradient, isNull);
    expect(style.bubbleOpacity, isNull);
  });

  for (final dark in [true, false]) {
    test('new settings are saved and stay readable (dark: $dark)', () async {
      final key = await ChatThemes.saveCustomTheme(
        name: 'Renkli',
        color: 0xff12406b,
        dark: dark,
        details: const ThemeDetails(
          button: 0xffffff00,
          bar: 0xff808080,
          chatBackground: 0xffff0000,
          chatBackground2: 0xff0000ff,
          bubbleOpacity: .5,
        ),
      );
      await ChatThemes.reloadForTest();
      final theme = ChatThemes.conversationTheme(key);
      final style = theme.extension<BubbleStyle>()!;
      final scheme = theme.colorScheme;
      expect(style.button, const Color(0xffffff00));
      expect(theme.appBarTheme.backgroundColor, style.bar);
      expect(
        ConversationColors.contrast(style.bar!, scheme.onSurfaceVariant),
        greaterThanOrEqualTo(4.5),
      );
      final colors = ConversationColors(scheme, style.received);
      for (final behind in style.gradient!) {
        for (final bubble in [colors.sent, colors.received]) {
          expect(
            ConversationColors.contrast(
              Color.alphaBlend(
                bubble.withValues(alpha: style.bubbleOpacity),
                behind,
              ),
              scheme.onSurface,
            ),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    });
  }

  testWidgets('new color codes can be typed and reset', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CustomColorDialog())),
    );
    for (final id in ['button', 'bar', 'chat-background2']) {
      final row = find.byKey(Key('custom-theme-$id'));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(Key('custom-theme-$id-hex')), '#336699');
      await tester.pump();
    }
    expect(find.text('#336699'), findsWidgets);

    await tester.tap(find.byKey(const Key('custom-theme-reset')));
    await tester.pumpAndSettle();
    expect(find.text('#336699'), findsNothing);
  });
}
