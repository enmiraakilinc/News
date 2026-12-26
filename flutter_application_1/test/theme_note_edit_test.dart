// Özel tema penceresinde Sıfırla ve renk kodu alanları, not düzenleme penceresi.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/core/theme/chat_theme.dart';
import 'package:flutter_application_1/features/home/note_dialog.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ChatThemes.reloadForTest();
  });

  String text(WidgetTester tester, String key) =>
      tester.widget<TextField>(find.byKey(Key(key))).controller!.text;

  bool canSave(WidgetTester tester) =>
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Kaydet'))
          .onPressed !=
      null;

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String key, String value) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.enterText(find.byKey(Key(key)), value);
    await tester.pump();
  }

  testWidgets('reset returns to the colors the dialog opened with', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CustomColorDialog(
            initial: SavedCustomTheme(
              id: 'a',
              name: 'Deniz',
              color: 0xff12406b,
              dark: true,
              details: ThemeDetails(sent: 0xff112233),
            ),
          ),
        ),
      ),
    );
    bool canReset() =>
        tester
            .widget<TextButton>(find.byKey(const Key('custom-theme-reset')))
            .onPressed !=
        null;
    expect(canReset(), isFalse);

    await type(tester, 'custom-color-hex', '#FF0000');
    await tapVisible(tester, find.byKey(const Key('custom-theme-sent')));
    await type(tester, 'custom-theme-sent-hex', '#00FF00');
    expect(canReset(), isTrue);

    await tapVisible(tester, find.byKey(const Key('custom-theme-reset')));
    expect(text(tester, 'custom-color-hex'), '#12406B');
    expect(find.text('#112233'), findsOneWidget);
    expect(canReset(), isFalse);
  });

  testWidgets('detail color codes are validated and follow the picker', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CustomColorDialog())),
    );
    await type(tester, 'custom-theme-name', 'Deneme');
    await tapVisible(tester, find.byKey(const Key('custom-theme-received')));
    await type(tester, 'custom-theme-received-hex', '#12');
    expect(find.text('Örnek: #FF9A76 veya #F97'), findsOneWidget);
    expect(canSave(tester), isFalse);

    await type(tester, 'custom-theme-received-hex', '#336699');
    expect(canSave(tester), isTrue);

    // Acik satirin secicisi, ana secicinin altindaki ikinci secicidir.
    final hue = find.byKey(const Key('custom-color-hue')).last;
    await tester.ensureVisible(hue);
    await tester.pumpAndSettle();
    await tester.drag(hue, const Offset(-120, 0));
    await tester.pump();
    final after = text(tester, 'custom-theme-received-hex');
    expect(after, isNot('#336699'));
    expect(ChatThemes.parseHexColor(after), isNotNull);
  });

  testWidgets('note dialog opens filled and returns the edited entry', (
    tester,
  ) async {
    NoteDraft? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showNoteDialog(
              context,
              initial: (text: 'Tanışma', emoji: '📌', date: '2024-03-05'),
            ),
            child: const Text('aç'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
    expect(find.text('Kaydı Düzenle'), findsOneWidget);
    expect(text(tester, 'note-text'), 'Tanışma');

    await tester.enterText(find.byKey(const Key('note-text')), 'İlk buluşma');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(result, (text: 'İlk buluşma', emoji: '📌', date: '2024-03-05'));
  });
}
