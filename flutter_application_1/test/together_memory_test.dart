// Sayaç kartı, sabitleme sınırı, anı defteri ve tema silme onayı.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/theme/chat_theme.dart';
import 'package:flutter_application_1/features/home/together.dart';
import 'package:flutter_application_1/features/pair/couple_service.dart';
import 'package:flutter_application_1/features/wishes/memory_book.dart';

Widget app(Widget body) => MaterialApp(home: Scaffold(body: body));

Widget card({required bool disguised}) => app(
  TogetherCard(
    start: DateTime(2026, 1, 1),
    days: const [
      (title: 'Yıl dönümü', emoji: '💍', date: '2020-01-05'),
      (title: 'Tatil', emoji: '🏖️', date: '2026-06-01'),
    ],
    disguised: disguised,
    disguisedTemplate: 'Yedekleme {gun} gün önce yapıldı.',
    onPick: () {},
    now: DateTime(2026, 1, 3),
  ),
);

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

  test('shared start date wins, local one moves only into an empty record', () {
    expect(resolveTogetherStart('2024-02-14', '2025-01-01'), (
      start: DateTime(2024, 2, 14),
      upload: null,
    ));
    expect(resolveTogetherStart(null, '2025-01-01'), (
      start: DateTime(2025, 1, 1),
      upload: DateTime(2025, 1, 1),
    ));
    expect(resolveTogetherStart(null, null), (start: null, upload: null));
  });

  testWidgets('card shows day number and nearest countdown', (tester) async {
    await tester.pumpWidget(card(disguised: false));
    expect(find.text('Birlikte 3. gün'), findsOneWidget);
    expect(find.text('💍 Yıl dönümü · 2 gün kaldı'), findsOneWidget);
  });

  testWidgets('disguised card hides names', (tester) async {
    await tester.pumpWidget(card(disguised: true));
    expect(find.text('Yedekleme 2 gün önce yapıldı.'), findsOneWidget);
    expect(find.textContaining('Birlikte'), findsNothing);
    expect(find.textContaining('Yıl dönümü'), findsNothing);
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
