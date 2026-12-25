import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/features/location/location_share.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('expiry and Google Maps link', () {
    final created = DateTime(2026, 12, 26, 12);
    expect(locationExpiry(created, null), DateTime(2026, 12, 26, 13));
    expect(locationExpiry(created, 15), DateTime(2026, 12, 26, 12, 15));
    expect(locationExpiry(created, 480), DateTime(2026, 12, 26, 20));
    final uri = googleMapsUri(41.5, 29.25);
    expect(uri.host, 'www.google.com');
    expect(uri.queryParameters['query'], '41.5,29.25');
  });

  test('foreground service follows sharing state', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    const channel = MethodChannel('app/location');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final until = DateTime.now().millisecondsSinceEpoch + 60000;

    LocationShares.live.value = {'a': until};
    await LocationShares.syncService();
    expect(calls.last.method, 'startService');
    expect(calls.last.arguments['text'], 'Haberler güncel tutuluyor.');
    expect(calls.last.arguments['millis'], inInclusiveRange(1, 60000));

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notif_disguised', true);
    await prefs.setString('tmpl_live_location_disguised', 'Yedekleniyor.');
    await LocationShares.syncService();
    expect(calls.last.arguments['text'], 'Yedekleniyor.');

    // Firebase yokken silme başarısız olur; servis yine de kapanmalı.
    await LocationShares.shutdown();
    expect(calls.last.method, 'stopService');
    expect(LocationShares.live.value, isEmpty);
    await LocationShares.syncService();
    expect(calls.last.method, 'stopService');
  });

  testWidgets('banner appears only while sharing', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: LiveLocationBanner(child: Text('sayfa'))),
    );
    expect(find.text('Durdur'), findsNothing);
    LocationShares.live.value = {'a': 1};
    await tester.pump();
    expect(find.text('Canlı konum paylaşılıyor'), findsOneWidget);
    expect(find.text('Durdur'), findsOneWidget);
    expect(find.text('sayfa'), findsOneWidget);
    LocationShares.live.value = const {};
    await tester.pumpWidget(const SizedBox());
  });
}
