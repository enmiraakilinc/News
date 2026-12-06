// İlgili ekran veya kuralın otomatik sınamasıdır.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/features/startup/startup_gate.dart';

void main() {
  testWidgets('Slow initialization draws loading and then the home page', (
    tester,
  ) async {
    final pending = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: StartupGate(
          initialize: () => pending.future,
          child: const Text('Ana sayfa'),
        ),
      ),
    );
    expect(find.text('Yükleniyor…'), findsOneWidget);
    expect(find.text('Ana sayfa'), findsNothing);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('Ana sayfa'), findsOneWidget);
  });

  testWidgets('Plugin failure opens the app and retries quietly', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: StartupGate(
          initialize: () async {
            if (++attempts == 1) throw StateError('plugin');
          },
          retryDelay: const Duration(seconds: 1),
          child: const Text('Ana sayfa'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ana sayfa'), findsOneWidget);
    expect(find.text('Başlatma tamamlanamadı.'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(attempts, 2);
  });

  testWidgets('A stalled plugin times out into the app without a prompt', (
    tester,
  ) async {
    final pending = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: StartupGate(
          initialize: () => pending.future,
          timeout: const Duration(seconds: 1),
          maxRetries: 0,
          child: const Text('Ana sayfa'),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Ana sayfa'), findsOneWidget);
    expect(find.text('Bildirimler olmadan devam et'), findsNothing);
    pending.complete();
    await tester.pump();
  });

  testWidgets('A completed initialization is not awaited again on rebuild', (
    tester,
  ) async {
    Future<void> init() async {}
    await tester.pumpWidget(
      MaterialApp(
        home: StartupGate(initialize: init, child: const Text('Ana sayfa')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        home: StartupGate(initialize: init, child: const Text('Ana sayfa')),
      ),
    );
    expect(find.text('Ana sayfa'), findsOneWidget);
  });
}
