// Gonderim onizlemesi (indirme secimi, buyutme), fotograf kucultme,
// goruntulu arama veri siniri ve arka plan dugmeleri.
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:flutter_application_1/features/calls/call_controls.dart';
import 'package:flutter_application_1/features/calls/voice_call.dart';
import 'package:flutter_application_1/features/media/chat_media.dart';
import 'package:flutter_application_1/features/media/full_image_screen.dart';
import 'package:flutter_application_1/features/media/media_names_screen.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl6rJQAAAAASUVORK5CYII=',
);

void main() {
  testWidgets(
    'preview lets the sender choose downloadable and zoom the photo',
    (tester) async {
      final downloadable = ValueNotifier(true);
      List<String>? names;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => names = await Navigator.push<List<String>>(
                context,
                MaterialPageRoute(
                  builder: (_) => MediaNamesScreen(
                    names: const ['Foto'],
                    photo: _png,
                    downloadable: downloadable,
                  ),
                ),
              ),
              child: const Text('aç'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('aç'));
      await tester.pumpAndSettle();

      expect(find.text('İndirilebilir'), findsOneWidget);
      await tester.tap(find.text('İndirilemez'));
      await tester.pumpAndSettle();
      expect(downloadable.value, isFalse);
      expect(
        find.text('Karşı taraf yalnızca izleyebilir, indiremez.'),
        findsOneWidget,
      );

      // Dokununca tam ekran, iki parmakla buyutulebilir gorunum.
      await tester.tap(find.byKey(const Key('media-preview-0')));
      await tester.pumpAndSettle();
      expect(find.byType(FullImageScreen), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Gönder'));
      await tester.pumpAndSettle();
      expect(names, ['Foto']);
      expect(downloadable.value, isFalse);
    },
  );

  testWidgets('without a downloadable notifier the choice is hidden', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: MediaNamesScreen(names: ['Ses'])),
    );
    expect(find.byKey(const Key('media-downloadable')), findsNothing);
  });

  group('photo compaction', () {
    final original = ChatMedia.photoCompressor;
    tearDown(() => ChatMedia.photoCompressor = original);
    Uint8List big([int first = 0xff]) => Uint8List(600 * 1024)..[0] = first;

    test('the long edge ends up at 1920 in either orientation', () {
      expect(ChatMedia.photoMinSide(4000, 3000), 1440);
      expect(ChatMedia.photoMinSide(3000, 4000), 1440);
      expect(ChatMedia.photoMinSide(2000, 2000), 1920);
      expect(ChatMedia.photoMinSide(0, 0), 1920);
    });

    test('a large photo is replaced by its smaller copy', () async {
      ChatMedia.photoCompressor = (bytes) async => Uint8List(100 * 1024);
      expect((await ChatMedia.compactPhoto(big())).length, 100 * 1024);
    });

    test('original stays when compression fails or does not help', () async {
      ChatMedia.photoCompressor = (bytes) async => throw Exception('heic');
      expect((await ChatMedia.compactPhoto(big())).length, 600 * 1024);
      ChatMedia.photoCompressor = (bytes) async => Uint8List(590 * 1024);
      expect((await ChatMedia.compactPhoto(big())).length, 600 * 1024);
    });

    test('GIF and small photos are never touched', () async {
      var calls = 0;
      ChatMedia.photoCompressor = (bytes) async {
        calls++;
        return Uint8List(1);
      };
      final gif = big()
        ..[0] = 0x47
        ..[1] = 0x49
        ..[2] = 0x46;
      expect(await ChatMedia.compactPhoto(gif), same(gif));
      final small = Uint8List(100 * 1024);
      expect(await ChatMedia.compactPhoto(small), same(small));
      expect(calls, 0);
    });
  });

  test('video sender is capped for low data use', () {
    final parameters = RTCRtpParameters(
      encodings: [RTCRtpEncoding(maxBitrate: 2500000)],
    );
    limitCallVideoParameters(parameters);
    expect(parameters.encodings!.single.maxBitrate, kCallVideoMaxBitrate);
    expect(parameters.encodings!.single.maxFramerate, 15);
    expect(kCallVideoMaxBitrate, lessThanOrEqualTo(600000));
    expect(parameters.degradationPreference, RTCDegradationPreference.BALANCED);
  });

  testWidgets('call menu has blur toggle and background choices', (
    tester,
  ) async {
    var blur = 0, options = 0;
    Widget controls(bool blurOn) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CallControls(
            muted: false,
            speakerOn: false,
            receiveMuted: false,
            video: true,
            cameraOff: false,
            audioBusy: false,
            enabled: true,
            audioRouteLabel: 'Ses çıkışı',
            onMicrophone: () {},
            onSpeaker: () {},
            onReceive: () {},
            onAudioRoute: null,
            backgroundBlur: blurOn,
            onBlur: () => blur++,
            onBackgroundOptions: () => options++,
          ),
        ),
      ),
    );
    await tester.pumpWidget(controls(false));
    await tester.tap(find.byTooltip('Arka planı bulanıklaştır'));
    await tester.tap(find.byTooltip('Beyaz veya görsel arka plan seç'));
    expect((blur, options), (1, 1));
    await tester.pumpWidget(controls(true));
    expect(find.byTooltip('Arka plan bulanıklığını kapat'), findsOneWidget);
  });
}
