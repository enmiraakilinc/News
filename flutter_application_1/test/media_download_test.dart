// Dokununca indirme, indirme iptali ve video kucultme kurallari.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_application_1/features/media/chat_media.dart';
import 'package:flutter_application_1/features/media/message_content.dart';
import 'package:flutter_application_1/features/media/private_media_stream.dart';
import 'package:flutter_application_1/features/media/video_parts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a photo without a local copy waits for a tap', (tester) async {
    var downloads = 0;
    final text =
        mediaPrefix +
        jsonEncode({
          'id': 'abcdefghijklmnopqrst',
          'kind': 'photo',
          'name': 'Deniz',
          'size': 2 * 1024 * 1024,
        });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageContent(
            text: text,
            previewLoader: (_) async => null,
            mediaLoader: (_) async {
              downloads++;
              return Uint8List(0);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.download), findsOneWidget);
    expect(find.text('2.0 MB'), findsOneWidget);
    expect(downloads, 0);
  });

  test('unknown size is left blank', () {
    expect(mediaSizeLabel(null), '');
    expect(mediaSizeLabel(1500), '2 KB');
  });

  MediaDownload download(
    Future<List<Uint8List>> Function(int, int, Future<void>) fetch,
    List<int> saved,
  ) => MediaDownload(
    id: 'video',
    size: 40 * mediaChunkBytes,
    fetch: fetch,
    save: (bytes) async => saved.add(bytes.length),
  )..register();

  List<Uint8List> pieces(int n) => [
    for (var i = 0; i < n; i++) Uint8List(mediaChunkBytes),
  ];

  test('a finished download is saved and leaves the active list', () async {
    final saved = <int>[];
    final item = download((start, n, _) async => pieces(n), saved);
    await item.finish();
    expect(saved, [40 * mediaChunkBytes]);
    expect(MediaDownload.active.value, isEmpty);
  });

  test('cancel aborts the request in flight and asks for nothing more', () async {
    final saved = <int>[];
    var calls = 0;
    var aborted = false;
    final item = download((start, n, abort) async {
      calls++;
      await abort;
      aborted = true;
      throw const SocketException('aborted');
    }, saved);
    final running = item.finish();
    item.cancel();
    await running;
    expect(aborted, isTrue);
    expect(calls, 1);
    expect(saved, isEmpty);
    expect(MediaDownload.active.value, isEmpty);
    await expectLater(item.load(0, 1), throwsA(isA<SocketException>()));
  });

  test('video is shrunk only when the result is really smaller', () async {
    const channel = MethodChannel('app/video_parts');
    final folder = await Directory.systemTemp.createTemp('shrink_test');
    addTearDown(() => folder.delete(recursive: true));
    Future<File> sized(String name, int bytes) async {
      final file = File('${folder.path}/$name');
      final handle = await file.open(mode: FileMode.write);
      await handle.truncate(bytes);
      await handle.close();
      return file;
    }

    final source = await sized('source.mp4', 20 * 1024 * 1024);
    var outputBytes = 5 * 1024 * 1024;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (_) async => (await sized('out.mp4', outputBytes)).path,
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final parts = await VideoParts.prepareForSend(XFile(source.path));
    expect(parts.single.path, '${folder.path}/out.mp4');
    outputBytes = 19 * 1024 * 1024;
    expect((await VideoParts.shrink(XFile(source.path))).path, source.path);
    expect(await File('${folder.path}/out.mp4').exists(), isFalse);
    expect(await source.exists(), isTrue);
  });
}
