// İlgili ekran veya kuralın otomatik sınamasıdır.
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/utils/search_text.dart';
import 'package:flutter_application_1/features/chat/search/message_search.dart';
import 'package:flutter_application_1/features/media/message_content.dart';

void main() {
  test(
    'Search handles Turkish letters and does not search attachment binary payloads',
    () {
      expect(searchText('IŞIK İÇİN ÇÖZÜM'), searchText('ışık için çözüm'));
      final message = SearchMessage(
        '1',
        attachmentPrefix +
            jsonEncode({
              'name': 'Ödev.pdf',
              'bytes': 'private-unsearchable-content',
            }),
        DateTime.now(),
        true,
      );
      expect(message.searchable, contains('odev.pdf'));
      expect(
        message.searchable,
        isNot(contains('private-unsearchable-content')),
      );
    },
  );
  test('Future and malformed locked messages stay outside search', () {
    final now = DateTime(2026, 10, 17);
    expect(
      searchableMessageOpen(
        {
          'scheduled': true,
          'openAt': Timestamp.fromDate(now.add(const Duration(days: 1))),
        },
        'openAt',
        now,
      ),
      false,
    );
    expect(searchableMessageOpen({'scheduled': true}, 'openAt', now), false);
    expect(searchableMessageOpen({'scheduled': false}, 'openAt', now), true);
    expect(
      searchableMessageOpen(
        {'openDate': Timestamp.fromDate(now.subtract(const Duration(days: 1)))},
        'openDate',
        now,
      ),
      true,
    );
  });
  test('Delete-for-me hides a message only from the selected account', () {
    final message = {
      'hiddenFor': ['alice'],
    };
    expect(hiddenForUser(message, 'alice'), isTrue);
    expect(hiddenForUser(message, 'bob'), isFalse);
    expect(hiddenForUser({'hiddenFor': 'alice'}, 'alice'), isFalse);
  });
  test('Highlight ranges point into the original Turkish text', () {
    const text = 'Çözüm IŞIK, çözüm';
    expect(searchRanges(text, searchText('cozum')), [(0, 5), (12, 17)]);
    expect(searchRanges(text, searchText('ışık')), [(6, 10)]);
    expect(searchRanges(text, ''), isEmpty);
  });
  test('Typing scans older pages and arrows walk the results', () async {
    final pager = _Pages();
    final search = ChatSearch(() => pager)..open();
    await pumpEventQueue();
    expect(pager.calls, 1);
    search.type('cozum');
    await pumpEventQueue();
    expect(pager.calls, 2);
    expect(search.matches.map((m) => m.id), ['1', '2']);
    expect(search.step(older: true)!.id, '1');
    expect(search.step(older: true)!.id, '2');
    expect(search.step(older: true)!.id, '2');
    expect(search.step(older: false)!.id, '1');
    search.close();
    expect(search.isOpen, isFalse);
    search.dispose();
  });
  testWidgets('Scrolling reaches a message that is not built yet', (
    tester,
  ) async {
    final scroll = ScrollController();
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: ListView.builder(
          controller: scroll,
          reverse: true,
          itemCount: 200,
          itemBuilder: (_, i) =>
              SizedBox(key: i == 150 ? key : null, height: 80),
        ),
      ),
    );
    expect(key.currentContext, isNull);
    final done = scrollToMessage(scroll, key, stale: () => false);
    await tester.pumpAndSettle();
    await done;
    expect(key.currentContext, isNotNull);
    scroll.dispose();
  });
}

class _Pages extends MessageSearchPager {
  _Pages() : super('chat/test');
  int calls = 0;
  @override
  Future<void> next() async {
    calls++;
    scanned += 100;
    messages.add(
      SearchMessage(
        '$calls',
        calls == 1 ? 'Yeni çözüm' : 'Eski çözüm',
        DateTime(2026, 10, 17),
        false,
      ),
    );
    done = calls == 2;
  }
}
