// İlgili ekran veya kuralın otomatik sınamasıdır.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/features/contacts/contact_details_screen.dart';

void main() {
  testWidgets('Clear-chat action is in chat details and asks before deleting', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ContactDetailsScreen(
          contactId: 'peer',
          fallbackName: 'Arkadaş',
          sourceKey: 'chat/direct',
        ),
      ),
    );
    await tester.pumpAndSettle();

    final clearAction = find.text('Sohbet içeriğini temizle');
    expect(clearAction, findsOneWidget);
    await tester.tap(clearAction);
    await tester.pumpAndSettle();
    expect(find.text('Sohbet içeriğini temizle?'), findsOneWidget);
    expect(
      find.textContaining('tüm katılımcıların cihazlarından'),
      findsOneWidget,
    );
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(find.text('Sohbet içeriğini temizle?'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Clear-chat action is hidden for couple conversations', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ContactDetailsScreen(
          contactId: 'peer',
          fallbackName: 'Arkadaş',
          sourceKey: 'couple/pair',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sohbet içeriğini temizle'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('missed-call message switch is available in one-to-one details', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      const MaterialApp(
        home: ContactDetailsScreen(
          contactId: 'peer',
          fallbackName: 'Arkadaş',
          sourceKey: 'chat/direct',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('missed-call-log')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Cevapsız aramaları sohbete yaz'), findsOneWidget);
    // Eski, gercegi yansitmayan aciklama satiri kalkti.
    expect(find.text('Arama sonuçları sohbete eklenir'), findsNothing);
    final tile = tester.widget<SwitchListTile>(
      find.byKey(const Key('missed-call-log')),
    );
    expect(tile.value, isTrue); // varsayilan acik
    await tester.ensureVisible(find.byKey(const Key('missed-call-log')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('missed-call-log')),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const Key('missed-call-log')))
          .value,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });
}
