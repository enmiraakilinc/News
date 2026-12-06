// Internetsiz kullanim icin medya onbellegi ve onceden indirme kurallari.
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/widgets/pdf_viewer_screen.dart';
import 'package:flutter_application_1/features/media/chat_media.dart';
import 'dart:io';

void main() {
  test('encrypted disk cache round-trips and rejects a wrong key', () {
    final key = Uint8List.fromList(List.generate(32, (i) => i));
    final iv = Uint8List.fromList(List.generate(12, (i) => 100 + i));
    final data = Uint8List.fromList(List.generate(5000, (i) => i % 251));
    final sealed = diskCacheCrypt({
      'key': key,
      'iv': iv,
      'data': data,
      'encrypt': true,
    });
    expect(sealed, isNot(equals(data)));
    final opened = diskCacheCrypt({
      'key': key,
      'iv': iv,
      'data': sealed,
      'encrypt': false,
    });
    expect(opened, data);
    Object? wrong;
    try {
      wrong = diskCacheCrypt({
        'key': Uint8List(32),
        'iv': iv,
        'data': sealed,
        'encrypt': false,
      });
    } catch (error) {
      wrong = error;
    }
    expect(wrong, isNot(equals(data)));
  });

  group('prefetch for offline use', () {
    bool allowed(String kind, int mb, {bool metered = false}) =>
        ChatMedia.prefetchAllowed(
          kind: kind,
          size: mb * 1024 * 1024,
          limit: metered
              ? kPrefetchMaxBytesMetered
              : kPrefetchMaxBytesUnmetered,
          metered: metered,
        );

    test('Wi-Fi keeps photos, voice, documents and videos up to 25 MB', () {
      for (final kind in ['photo', 'audio', 'file', 'video']) {
        expect(allowed(kind, 20), isTrue, reason: kind);
        expect(allowed(kind, 26), isFalse, reason: kind);
      }
    });

    test('mobile data keeps only small photos, voice and documents', () {
      expect(allowed('photo', 4, metered: true), isTrue);
      expect(allowed('audio', 4, metered: true), isTrue);
      expect(allowed('file', 4, metered: true), isTrue);
      expect(allowed('video', 4, metered: true), isFalse);
      expect(allowed('photo', 6, metered: true), isFalse);
    });

    test('unknown kinds and empty files are skipped', () {
      expect(allowed('sticker', 1), isFalse);
      expect(
        ChatMedia.prefetchAllowed(
          kind: 'photo',
          size: 0,
          limit: kPrefetchMaxBytesUnmetered,
          metered: false,
        ),
        isFalse,
      );
    });
  });

  testWidgets('PDF viewer shows every page from the native renderer', (
    tester,
  ) async {
    const channel = MethodChannel('test/pdf');
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call.method);
      if (call.method == 'pdfPageCount') return 2;
      return Uint8List.fromList(_png);
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('app/secure_screen'),
      (_) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PdfViewerScreen(
          file: File('/tmp/123_rapor.pdf'),
          source: const PdfPageSource(channel: channel),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('rapor.pdf'), findsOneWidget);
    expect(calls.first, 'pdfPageCount');
    expect(calls.where((c) => c == 'renderPdfPage'), isNotEmpty);
    expect(find.byType(Image), findsWidgets);
  });

  testWidgets('a broken PDF shows a clear message', (tester) async {
    const channel = MethodChannel('test/pdf-broken');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'pdf_unavailable'),
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('app/secure_screen'),
      (_) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PdfViewerScreen(
          file: File('/tmp/bozuk.pdf'),
          source: const PdfPageSource(channel: channel),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('PDF açılamadı'), findsOneWidget);
  });
}

// 1x1 seffaf PNG.
const _png = <int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
];
