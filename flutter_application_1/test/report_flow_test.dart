import 'package:flutter/material.dart';
import 'package:flutter_application_1/features/chat/chat_widgets.dart';
import 'package:flutter_application_1/features/chat/report_flow.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Only received messages offer report', (tester) async {
    for (final mine in [false, true]) {
      var reported = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              mine: mine,
              text: 'Merhaba',
              time: '12:00',
              onReport: () => reported = true,
            ),
          ),
        ),
      );
      await tester.longPress(find.text('Merhaba'));
      await tester.pumpAndSettle();
      if (mine) {
        expect(find.text('Şikâyet et'), findsNothing);
      } else {
        await tester.tap(find.text('Şikâyet et'));
        await tester.pumpAndSettle();
        expect(reported, isTrue);
      }
    }
  });

  testWidgets('Report dialog needs a reason and can be cancelled', (
    tester,
  ) async {
    bool? blocked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => blocked = await reportChat(
                context,
                chatId: 'chat',
                group: false,
              ),
              child: const Text('Aç'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Aç'));
    await tester.pumpAndSettle();
    expect(find.textContaining('son mesajlar'), findsOneWidget);
    for (final reason in reportReasons) {
      expect(find.text(reason), findsOneWidget);
    }
    FilledButton send() => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Gönder'),
    );
    expect(send().onPressed, isNull);
    await tester.tap(find.text('Diğer'));
    await tester.pump();
    expect(send().onPressed, isNotNull);
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(blocked, isFalse);
  });
}
