import 'package:flutter/material.dart';
import 'package:flutter_application_1/features/chat/chat_widgets.dart';
import 'package:flutter_application_1/features/chat/secret_code.dart';
import 'package:flutter_application_1/features/contacts/news_send.dart';
import 'package:flutter_application_1/features/home/entry_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('gizli kod: harfli ve karisik kodlar, eski rakam kodlari', () {
    final word = hashPin(normalizeSecretCode('Mavi kedi7'));
    expect(secretCodeMatches('Mavikedi7', word), isTrue);
    expect(secretCodeMatches('Mavi kedi7\u200B', word), isTrue);
    expect(secretCodeMatches('mavikedi7', word), isFalse);
    expect(secretCodeMatches('7', word), isFalse);
    // Onceki surumun kaydettigi rakam kodu.
    final old = hashPin('2468');
    expect(secretCodeMatches(' 2468 ', old), isTrue);
    expect(secretCodeMatches('٢٤٦٨', old), isTrue);
    expect(secretCodeMatches('2468a', old), isFalse);
    expect(secretCodeMatches('', old), isFalse);
  });

  testWidgets('haberlere gonder hedefi secilir ve saklanir', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: NewsSendTargetTile(chatId: 'c')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Haberler'), findsOneWidget);
    await tester.tap(find.byKey(const Key('news-send-target')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sudoku'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(NewsSend.targetKey('c')), 'sudoku');
  });

  testWidgets('kisa mesaj balonu dar kalir', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MessageBubble(mine: true, text: 'ok', time: '14:32'),
        ),
      ),
    );
    final bubble = find
        .descendant(
          of: find.byType(MessageBubble),
          matching: find.byType(InkWell),
        )
        .first;
    expect(tester.getSize(bubble).width, lessThan(200));
  });
}
