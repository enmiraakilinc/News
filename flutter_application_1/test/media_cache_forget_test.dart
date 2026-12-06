// Silinen medya mesajlarinin yerel kopyalarinin aninda birakilmasini sinar.
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/features/chat/chat_service.dart';
import 'package:flutter_application_1/features/media/chat_media.dart';

ChatMessage _message(String id, String text, DateTime at) => ChatMessage(
  id: id,
  sender: 'u1',
  text: text,
  sentAt: at,
  openAt: at,
  readBy: const ['u1'],
);

String _media(String id) =>
    mediaPrefix + jsonEncode({'id': id, 'name': 'v.mp4', 'kind': 'video'});

void main() {
  final base = DateTime(2026, 12, 6, 12);
  final a = 'A' * 20, b = 'B' * 20;

  test('deleted media message drops its local copy at once', () {
    final before = [
      _message('m2', _media(b), base.add(const Duration(minutes: 2))),
      _message('m1', _media(a), base.add(const Duration(minutes: 1))),
      _message('t1', 'merhaba', base),
    ];
    final after = [before[0], before[2]];
    final forgotten = <String>[];
    final removed = ChatService.forgetRemovedMedia(
      before,
      after,
      200,
      forget: (id) async => forgotten.add(id),
    );
    expect(removed, [a]);
    expect(forgotten, [a]);
  });

  test('messages pushed out of the window are not treated as deleted', () {
    final old = _message('m0', _media(a), base);
    final newer = [
      for (var i = 1; i <= 3; i++)
        _message('n$i', 'yazi $i', base.add(Duration(minutes: i))),
    ];
    // Pencere 3 mesaj: en eski medya mesaji pencereden tasti, silinmedi.
    final removed = ChatService.forgetRemovedMedia(
      [...newer, old],
      newer,
      3,
      forget: (_) async {},
    );
    expect(removed, isEmpty);
  });

  test('broken media text is ignored instead of throwing', () {
    final broken = _message('x', '$mediaPrefix{"id":"kisa"}', base);
    expect(
      ChatService.forgetRemovedMedia(
        [broken],
        const [],
        200,
        forget: (_) async {},
      ),
      isEmpty,
    );
  });

  test('downloadable flag and unlimited expiry helpers', () {
    expect(chatMediaDownloadable({}), isTrue);
    expect(chatMediaDownloadable({'downloadable': false}), isFalse);
    expect(chatMediaUnlimited(kUnlimitedMediaUntil), isTrue);
    expect(chatMediaUnlimited(DateTime(2100)), isFalse);
  });
}
