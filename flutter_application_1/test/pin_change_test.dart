// Yeni PIN penceresinin otomatik sinamasidir.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/features/home/private_home.dart';
import 'package:flutter_application_1/features/home/entry_screen.dart';

void main() {
  test('only exactly four digits are a valid PIN', () {
    expect(isValidPin('1703'), isTrue);
    expect(isValidPin('0000'), isTrue);
    for (final bad in [
      '170',
      '17035',
      '12.3',
      '1-23',
      '12 3',
      '',
      'abcd',
      '١٧٠٣',
    ]) {
      expect(isValidPin(bad), isFalse, reason: bad);
    }
  });

  Future<String?> open(WidgetTester tester, String typed) async {
    String? result = 'not-closed';
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<String>(
                context: context,
                builder: (_) => const PinChangeDialog(),
              );
            },
            child: const Text('aç'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), typed);
    await tester.pump();
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('four digits are saved and still open the private area', (
    tester,
  ) async {
    final pin = await open(tester, '4821');
    expect(pin, '4821');
    expect(pinMatches('4821', pin!), isTrue);
    expect(pinMatches('1703', pin), isFalse);
  });

  testWidgets('dots, dashes and letters are filtered out while typing', (
    tester,
  ) async {
    final pin = await open(tester, '1.2-3a4');
    expect(pin, '1234');
  });

  testWidgets('more than four digits are cut to four', (tester) async {
    expect(await open(tester, '123456'), '1234');
  });

  testWidgets('fewer than four digits are not saved and show a warning', (
    tester,
  ) async {
    final pin = await open(tester, '12.');
    expect(pin, 'not-closed');
    expect(find.text('PIN tam 4 rakam olmalı.'), findsOneWidget);
    expect(find.byType(PinChangeDialog), findsOneWidget);
  });
}
