import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/features/account/admin_only.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('giriş kodu penceresi adresi kopyalatır', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPanelCode(
              context,
              code: 'ABCD-EFGH-JKMN',
              address: 'https://ornek.test/admin/',
            ),
            child: const Text('aç'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
    expect(find.text('ABCD-EFGH-JKMN'), findsOneWidget);
    await tester.tap(find.text('Adresi kopyala'));
    expect(copied, 'https://ornek.test/admin/');
  });
}
