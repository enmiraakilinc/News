// Hizli ifade bari: varsayilan 6 emoji, en fazla 8, sonda duzenleme kalemi.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/features/chat/conversation_style.dart';
import 'package:flutter_application_1/features/chat/reaction_picker.dart';

const _key = 'reaction_favorites_local';

Future<String?> _openActions(WidgetTester tester) async {
  String? result;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showConversationActions(
            context,
            preview: 'Merhaba',
            mine: false,
            reactions: true,
            actions: const [],
          ),
          child: const Text('aç'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('aç'));
  await tester.pumpAndSettle();
  return result;
}

int _barEmojis(WidgetTester tester) => tester
    .widgetList<Tooltip>(find.byType(Tooltip))
    .where((tip) => tip.message?.endsWith('ifadesini bırak') == true)
    .length;

void main() {
  test('quick reactions keep at most 8 unique emojis', () {
    expect(kQuickReactionMax, 8);
    expect(kDefaultQuickReactions, ['👍', '❤️', '😂', '😮', '😢', '🙏']);
    expect(
      normalizeQuickReactions([
        '👍',
        '👍',
        ' ',
        '❤️',
        '😂',
        '😮',
        '😢',
        '🙏',
        '🔥',
        '👏',
        '🎉',
        '💯',
      ]),
      ['👍', '❤️', '😂', '😮', '😢', '🙏', '🔥', '👏'],
    );
  });

  testWidgets('bar shows the 6 defaults and the edit pencil', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await _openActions(tester);
    expect(_barEmojis(tester), 6);
    expect(find.byKey(const Key('quick-reaction-edit')), findsOneWidget);
  });

  testWidgets('an older 12-emoji list is shown as its first 8 on one line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      _key: [
        '❤️',
        '😂',
        '👍',
        '😮',
        '😢',
        '🙏',
        '🔥',
        '👏',
        '🎉',
        '💯',
        '🥰',
        '😍',
      ],
    });
    await _openActions(tester);
    expect(_barEmojis(tester), 8);
    expect(find.byTooltip('🎉 ifadesini bırak'), findsNothing);
    // Tek satir: ilk emoji ile kalem ayni yukseklikte.
    final first = tester.getCenter(find.byTooltip('❤️ ifadesini bırak')).dy;
    final pencil = tester
        .getCenter(find.byKey(const Key('quick-reaction-edit')))
        .dy;
    expect((first - pencil).abs(), lessThan(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('editor adds and removes emojis and stops at 8', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: QuickReactionEditor())),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Mesaja basılı tutunca üstteki barda görünür. '
        '6/8 seçili. Dokunarak ekle veya çıkar.',
      ),
      findsOneWidget,
    );

    Future<void> tapCatalog(String emoji) async {
      await tester.tap(find.text(emoji).last);
      await tester.pumpAndSettle();
    }

    await tapCatalog('🔥');
    await tapCatalog('👏');
    await tapCatalog('🎉'); // 9. secilemez
    expect(find.text('En fazla 8 hızlı ifade seçebilirsin.'), findsOneWidget);
    var saved = (await SharedPreferences.getInstance()).getStringList(_key);
    expect(saved, ['👍', '❤️', '😂', '😮', '😢', '🙏', '🔥', '👏']);

    await tapCatalog('😮'); // cikar
    saved = (await SharedPreferences.getInstance()).getStringList(_key);
    expect(saved, ['👍', '❤️', '😂', '😢', '🙏', '🔥', '👏']);
    expect(await loadReactionFavorites(), saved);
  });
}
