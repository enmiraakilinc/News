// Özel gün sayacı, sabitleme sınırı, anı defteri ve tema silme onayı.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/theme/chat_theme.dart';
import 'package:flutter_application_1/features/home/together.dart';
import 'package:flutter_application_1/features/pair/couple_service.dart';
import 'package:flutter_application_1/features/wishes/memory_book.dart';

Widget app(Widget body) => MaterialApp(home: Scaffold(body: body));

void main() {
  test('pins: toggle, order and limit of three', () {
    expect(togglePin([], 'a'), ['a']);
    expect(togglePin(['a', 'b'], 'a'), ['b']);
    expect(togglePin(['a', 'b', 'c'], 'd'), isNull);
    expect(togglePin(['a', 'b', 'c'], 'c'), ['a', 'b']);
  });

  test('past special days repeat every year', () {
    final now = DateTime(2026, 12, 26);
    expect(nextOccurrence(DateTime(2020, 1, 5), now), DateTime(2027, 1, 5));
    expect(nextOccurrence(DateTime(2020, 12, 26), now), DateTime(2026, 12, 26));
    expect(nextOccurrence(DateTime(2028, 3, 1), now), DateTime(2028, 3, 1));
  });

  test('special day row text for past, future and today', () {
    final now = DateTime(2026, 12, 26, 23, 30);
    expect(
      dayCountText(DateTime(2025, 11, 9), now),
      '412 gün oldu · yıl dönümüne 318 gün',
    );
    expect(
      dayCountText(DateTime(2020, 12, 26), now),
      '2191 gün oldu · yıl dönümü bugün',
    );
    expect(dayCountText(DateTime(2027, 1, 5), now), '10 gün kaldı');
    expect(dayCountText(DateTime(2026, 12, 26), now), 'Bugün');
  });

  testWidgets('memory book lists only fulfilled wishes', (tester) async {
    Wish wish(String id, bool done) => Wish(
      id: id,
      fromMe: true,
      text: id,
      done: done,
      doneByMe: done,
      createdAt: null,
      doneAt: null,
    );
    await tester.pumpWidget(
      app(
        MemoryBook(
          wishes: [wish('balon', true), wish('bekleyen', false)],
          loadPhoto: (_) async => null,
          onDate: (_) {},
          onPhoto: (_) {},
        ),
      ),
    );
    expect(find.text('balon'), findsOneWidget);
    expect(find.text('bekleyen'), findsNothing);
    expect(find.text('Fotoğraf ekle'), findsOneWidget);
  });

  testWidgets('theme delete asks first', (tester) async {
    bool? result;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await confirmThemeDelete(context, 'Deniz'),
            child: const Text('aç'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });
}
