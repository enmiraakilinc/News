// Sunucuya ulaşılamazken veri kaybı olmamasını sınar.
import 'dart:async';

import 'package:flutter_application_1/core/data/oracle_client.dart';
import 'package:flutter_application_1/core/utils/user_errors.dart';
import 'package:flutter_application_1/features/chat/chat_service.dart';
import 'package:flutter_application_1/features/pair/couple_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String id(String value) => value;

  test('Eksik çevrimdışı liste telefondaki kopyayı silmez', () {
    expect(ChatService.keepKnown(['a', 'b'], <String>[], id), ['a', 'b']);
    expect(ChatService.keepKnown(['a', 'b'], ['c', 'a'], id), ['c', 'a', 'b']);
    expect(
      ChatService.keepKnown(['a', 'b'], <String>[], id, hidden: {'a'}),
      ['b'],
    );
    expect(ChatService.keepKnown(null, ['c'], id), ['c']);
  });

  test('Başka üyesi olan ortak alan silinmez', () {
    expect(CoupleService.othersRemain(['me', 'peer'], 'me'), true);
    expect(CoupleService.othersRemain(['me'], 'me'), false);
    expect(CoupleService.othersRemain(null, 'me'), false);
  });

  test('Yetki hatası sunucu kesintisi sayılmaz', () {
    expect(isServerUnreachable(TimeoutException('x')), true);
    expect(isServerUnreachable(OracleApiException(503, 'unavailable')), true);
    expect(isServerUnreachable(OracleApiException(403, 'denied')), false);
  });
}
