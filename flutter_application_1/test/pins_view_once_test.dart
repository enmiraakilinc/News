import 'package:flutter/material.dart';
import 'package:flutter_application_1/features/chat/pinned_messages.dart';
import 'package:flutter_application_1/features/media/chat_media.dart';
import 'package:flutter_application_1/features/media/message_content.dart';
import 'package:flutter_application_1/features/media/view_once.dart';
import 'package:flutter_test/flutter_test.dart';

const once =
    '$mediaPrefix{"id":"abcdefghij0123456789","name":"Foto","kind":"photo","once":true}';

void main() {
  test('en fazla 3 sabit mesaj', () {
    expect(nextPins(['a'], 'b'), ['a', 'b']);
    expect(nextPins(['a', 'b', 'c'], 'b'), ['a', 'c']);
    expect(() => nextPins(['a', 'b', 'c'], 'd'), throwsException);
  });

  test('bir kez acilan fotograf onizlemede adini vermez', () {
    expect(isViewOnce(once), isTrue);
    expect(isViewOnce('$mediaPrefix{"kind":"photo"}'), isFalse);
    expect(isViewOnce('once'), isFalse);
    expect(messagePreview(once), '📷 $viewOnceLabel');
  });

  test('acilinca iki tarafta da Acildi', () {
    final data = <String, dynamic>{'owner': 'alice'};
    expect(viewOnceStatus(data, 'bob'), viewOnceLabel);
    data['opened'] = {'bob': 1};
    expect(viewOnceStatus(data, 'bob'), 'Açıldı');
    expect(viewOnceStatus(data, 'alice'), 'Açıldı');
    expect(viewOnceStatus(data, 'cara'), viewOnceLabel);
  });

  testWidgets('gonderen acamaz', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ViewOnceContent(
            id: 'x',
            uid: 'alice',
            state: Stream.value({'owner': 'alice'}),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      tester.widget<ButtonStyleButton>(find.bySubtype<ButtonStyleButton>())
          .onPressed,
      isNull,
    );
  });

  testWidgets('silinmis sabit mesaj seritte gorunmez', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PinnedStrip(
            ids: const ['a', 'silindi'],
            loaded: (id) => id == 'a' ? 'merhaba' : null,
            fetch: (_) async => null,
            onTap: (_, _) {},
            onUnpin: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('merhaba'), findsOneWidget);
    expect(find.byType(ListTile), findsOneWidget);
  });
}
