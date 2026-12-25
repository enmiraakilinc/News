// Profil sayfasının otomatik sınamasıdır.
import 'package:flutter/material.dart';
import 'package:flutter_application_1/features/account/profile_screen.dart';
import 'package:flutter_application_1/features/chat/chat_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> open(
    WidgetTester tester, {
    required bool active,
    List<String> blocked = const [],
  }) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileScreen(
          loader: () async => (
            uid: 'me',
            active: active,
            username: active ? 'melek' : null,
            email: null,
          ),
          profiles: (uid) =>
              Stream.value(ChatProfile(name: uid == 'me' ? 'Melek' : 'Ayşe')),
          blocked: (_) => Stream.value(blocked),
          lastSeen: const SizedBox.shrink(),
          extraTiles: const [ListTile(title: Text('Yönetim'))],
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Signed-in profile shows account rows and blocked people', (
    tester,
  ) async {
    await open(tester, active: true, blocked: ['ayse']);
    for (final text in [
      'Melek',
      'melek',
      'Şifre ve giriş',
      'Hesabımı sil',
      'Yönetim',
      '1 kişi',
    ]) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.byTooltip('Profil resmini değiştir'), findsOneWidget);
    expect(find.text('Eklemek için dokun'), findsNothing);
    expect(find.text('Kayıtlı değil'), findsOneWidget);
    await tester.tap(find.text('Engellediklerim'));
    await tester.pumpAndSettle();
    expect(find.text('Ayşe'), findsOneWidget);
    expect(find.text('Engeli kaldır'), findsOneWidget);
  });

  testWidgets('Without an account the profile offers sign in', (tester) async {
    await open(tester, active: false);
    expect(find.text('Giriş yap veya hesap oluştur'), findsOneWidget);
    expect(find.text('Hesabımı sil'), findsNothing);
    expect(find.text('Kimseyi engellemedin.'), findsOneWidget);
  });
}
