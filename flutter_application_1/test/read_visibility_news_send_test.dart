// Sohbet ustunde baska sayfa (tarayici, haber) varken veya uygulama arka
// plandayken mesaj "goruldu" sayilmaz; "Haberlere gonder" sinyal kurali.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/features/chat/chat_unread.dart';
import 'package:flutter_application_1/features/contacts/news_send.dart';

void main() {
  testWidgets('chat counts as visible only when it is the top page', (
    tester,
  ) async {
    final seen = <bool>[];
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: Builder(
          builder: (context) {
            seen.add(chatVisibleForReading(context));
            return const Text('sohbet');
          },
        ),
      ),
    );
    expect(seen.last, isTrue);

    // Ustune tarayici / haber sayfasi acilir: sohbet yeniden cizilir, gorunmez.
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Text('tarayıcı')),
    );
    await tester.pumpAndSettle();
    expect(seen.last, isFalse);

    // Geri donulunce yeniden gorunur (okundu o zaman isaretlenir).
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(seen.last, isTrue);
  });

  testWidgets('chat is not visible while the app is in the background', (
    tester,
  ) async {
    late BuildContext chat;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            chat = context;
            return const SizedBox();
          },
        ),
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(chatVisibleForReading(chat), isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(chatVisibleForReading(chat), isTrue);
  });

  testWidgets('a hidden (offstage) chat tab does not count as seen', (
    tester,
  ) async {
    late BuildContext chat;
    await tester.pumpWidget(
      MaterialApp(
        home: TickerMode(
          enabled: false,
          child: Builder(
            builder: (context) {
              chat = context;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(chatVisibleForReading(chat), isFalse);
  });

  group('news send signal', () {
    final now = DateTime(2026, 12, 7, 12);
    test('needs my permission and a newer signal', () {
      final sent = now.subtract(const Duration(seconds: 5));
      expect(
        NewsSend.shouldTrip(sentAt: sent, allowed: false, seen: 0, now: now),
        isFalse,
      );
      expect(
        NewsSend.shouldTrip(sentAt: sent, allowed: true, seen: 0, now: now),
        isTrue,
      );
      expect(
        NewsSend.shouldTrip(
          sentAt: sent,
          allowed: true,
          seen: sent.millisecondsSinceEpoch,
          now: now,
        ),
        isFalse,
      );
    });

    test('on a fresh install only a recent signal counts', () {
      expect(
        NewsSend.shouldTrip(
          sentAt: now.subtract(const Duration(minutes: 1)),
          allowed: true,
          seen: null,
          now: now,
        ),
        isTrue,
      );
      expect(
        NewsSend.shouldTrip(
          sentAt: now.subtract(const Duration(hours: 3)),
          allowed: true,
          seen: null,
          now: now,
        ),
        isFalse,
      );
    });

    test('only one-to-one chats get the button', () {
      expect(NewsSend.chatIdOf('chat/abc'), 'abc');
      expect(NewsSend.chatIdOf('chat/abc', group: true), isNull);
      expect(NewsSend.chatIdOf('couple/abc'), isNull);
    });
  });
}
