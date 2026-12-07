// İlgili ekran veya kuralın otomatik sınamasıdır.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/features/chat/chat_widgets.dart';

void main() {
  testWidgets(
    'Reactions open from action and personalized emoji list survives reopening',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      String? reacted;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: MessageBubble(
                mine: false,
                text: 'Merhaba',
                time: '12:00',
                onReact: (emoji) => reacted = emoji,
              ),
            ),
          ),
        ),
      );
      await tester.longPress(find.text('Merhaba'));
      await tester.pumpAndSettle();
      // Hizli ifade bari mesajin ustunde; sonda duzenleme kalemi var.
      expect(find.text('❤️'), findsOneWidget);
      await tester.tap(find.byKey(const Key('quick-reaction-edit')));
      await tester.pumpAndSettle();
      // Duzenleyicide dokunarak cikar / ekle; secim hemen kaydedilir.
      await tester.tap(find.text('❤️').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('🥰').last);
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Hızlı ifadeler'))).pop();
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Merhaba'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('🥰 ifadesini bırak'), findsOneWidget);
      expect(find.byTooltip('❤️ ifadesini bırak'), findsNothing);
      await tester.tap(find.byTooltip('🥰 ifadesini bırak'));
      await tester.pumpAndSettle();
      expect(reacted, '🥰');

      // "Ifade birak" penceresi de ayni listeyi ve klavye secenegini gosterir.
      await tester.longPress(find.text('Merhaba'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('İfade bırak'));
      await tester.pumpAndSettle();
      expect(find.text('Klavyeden emoji seç'), findsOneWidget);
      expect(find.text('Hızlı ifadeleri düzenle'), findsOneWidget);
    },
  );
}
