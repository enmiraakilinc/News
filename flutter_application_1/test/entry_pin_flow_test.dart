// Haber yorumundan gizli girise gecis akisinin otomatik sinamasidir.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/features/home/entry_screen.dart';
import 'package:flutter_application_1/features/home/private_home.dart';
import 'package:flutter_application_1/features/contacts/chat_presence.dart';
import 'package:flutter_application_1/features/news/news_screen.dart';
import 'package:flutter_application_1/features/settings/exit_reasons.dart';

void main() {
  setUp(() {
    EntryScreen.resetForTesting();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (_) async => null,
        );
  });

  testWidgets('1703 + Yorum yap opens the counter from the entry screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ChatPresenceSession(child: child!),
        home: const EntryScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(ChatPresence.onEntry.value, isTrue);
    await tester.tap(
      find.text('Webb, gezegen çarpışmalarının izlerini araştırdı'),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1703');
    await tester.tap(find.text('Yorum yap'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.text('Yorum yap'), findsNothing);
    expect(find.byType(CounterScreen), findsOneWidget);
    expect(ChatPresence.onEntry.value, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('neural_comments_0'), isNull);
    // Arka plandaki sohbet okumalari bitsin.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('double tap on a news card opens a single comment page', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ChatPresenceSession(child: child!),
        home: const EntryScreen(),
      ),
    );
    await tester.pumpAndSettle();
    final card = find.text('Webb, gezegen çarpışmalarının izlerini araştırdı');
    await tester.tap(card);
    await tester.tap(card, warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1703');
    await tester.tap(find.text('Yorum yap'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(CounterScreen), findsOneWidget);
    expect(find.text('Yorum yap'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('PIN from a page tied to an old entry screen still unlocks', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ChatPresenceSession(child: child!),
        home: const EntryScreen(),
      ),
    );
    await tester.pumpAndSettle();
    // Eski giris ekranindan kalmis bir yorum sayfasi: yalnizca onComment'i
    // ayni tutulur, giris ekrani yeniden kurulur.
    late bool Function(String) staleOnComment;
    staleOnComment = tester
        .widget<NewsScreen>(find.byType(NewsScreen))
        .onComment;
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        builder: (context, child) => ChatPresenceSession(child: child!),
        home: const EntryScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(staleOnComment('1703'), isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CounterScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  test('exit reasons are explained in plain words', () {
    expect(exitReasonText(3), contains('belleği'));
    expect(exitReasonText(4), contains('çöktü'));
    expect(exitReasonText(10), contains('Kullanıcı'));
    expect(exitReasonText(99), 'Bilinmiyor');
  });

  testWidgets('a comment page left above the private area closes itself', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        builder: (context, child) => ChatPresenceSession(child: child!),
        home: const EntryScreen(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.text('Webb, gezegen çarpışmalarının izlerini araştırdı'),
    );
    await tester.pumpAndSettle();
    // Ornek: baska bir yoldan gizli alan acildi, yorum sayfasi ustte kaldi.
    privateAreaOpen.value = true;
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Yorum yap'), findsNothing);
    expect(navigator.currentState!.canPop(), isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('PIN typed in a comment edit dialog also opens the counter', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'neural_comments_0': ['Eski yorum'],
    });
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ChatPresenceSession(child: child!),
        home: const EntryScreen(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.text('Webb, gezegen çarpışmalarının izlerini araştırdı'),
    );
    await tester.pumpAndSettle();
    final options = find.byTooltip('Yorum seçenekleri');
    await tester.scrollUntilVisible(
      options,
      300,
      scrollable: find
          .descendant(
            of: find.byType(Scaffold).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(options);
    await tester.pumpAndSettle();
    await tester.tap(options);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Düzenle'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '1703',
    );
    await tester.tap(find.text('Kaydet'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(CounterScreen), findsOneWidget);
    expect(find.text('Yorum yap'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('neural_comments_0'), ['Eski yorum']);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('account sign-in rebuild keeps the private area open', (
    tester,
  ) async {
    Widget app(int revision) => MaterialApp(
      key: ValueKey(revision),
      builder: (context, child) => ChatPresenceSession(child: child!),
      home: const EntryScreen(),
    );
    await tester.pumpWidget(app(0));
    await tester.pumpAndSettle();
    await tester.tap(
      find.text('Webb, gezegen çarpışmalarının izlerini araştırdı'),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1703');
    await tester.tap(find.text('Yorum yap'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CounterScreen), findsOneWidget);
    // Sohbetlerden sifreyle giris: ChatAccount.revision artar.
    await tester.pumpWidget(app(1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CounterScreen), findsOneWidget);
    expect(ChatPresence.onEntry.value, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  test('PIN survives keyboard spaces and other digit forms', () {
    expect(pinMatches('1703', '1703'), isTrue);
    final stored = hashPin('1703');
    expect(stored, isNot(contains(':1703')));
    expect(pinMatches('1703', stored), isTrue);
    expect(pinMatches('1704', stored), isFalse);
    expect(pinMatches(' 1703 \n', '1703'), isTrue);
    expect(pinMatches('17\u200B03', '1703'), isTrue);
    expect(pinMatches('\u0661\u0667\u0660\u0663', '1703'), isTrue);
    expect(pinMatches('\uFF11\uFF17\uFF10\uFF13', '1703'), isTrue);
    expect(pinMatches('1704', '1703'), isFalse);
    expect(pinMatches('1703a', '1703'), isFalse);
    expect(pinMatches('', '1703'), isFalse);
    expect(pinMatches('Güzel yazı 1703', '1703'), isFalse);
  });
}
