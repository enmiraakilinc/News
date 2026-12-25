import 'package:flutter/material.dart';
import 'package:flutter_application_1/features/account/ban_gate.dart';
import 'package:flutter_application_1/features/news/news_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('ban covers only the private area and shows the reason', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    BanRecord? record = (banned: true, reason: 'spam', until: null);
    banProbe = () async => record;
    banUser = () => (uid: 'u', hasPassword: true);
    privateAreaOpen.value = false;
    addTearDown(() => privateAreaOpen.value = false);

    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => BanGate(onLeave: () {}, child: child!),
        home: const Scaffold(body: Text('icerik')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hesabın engellendi'), findsNothing);

    privateAreaOpen.value = true;
    await tester.pumpAndSettle();
    expect(find.text('Sebep: spam'), findsOneWidget);
    expect(find.text('Hesabımı sil'), findsOneWidget);
    expect(find.text('Hesap kalıcı olarak kapatıldı.'), findsOneWidget);

    // Sunucuya ulaşılamazsa engel kalkmaz.
    record = null;
    await tester.pump(const Duration(seconds: 21));
    await tester.pumpAndSettle();
    expect(find.text('Sebep: spam'), findsOneWidget);

    record = (banned: false, reason: '', until: null);
    await tester.pump(const Duration(seconds: 21));
    await tester.pumpAndSettle();
    expect(find.text('Hesabın engellendi'), findsNothing);
    expect(find.text('icerik'), findsOneWidget);

    privateAreaOpen.value = false;
    await tester.pumpAndSettle();
  });
}
