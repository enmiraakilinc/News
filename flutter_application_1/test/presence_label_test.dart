// Durum etiketlerinin otomatik sinamasidir.
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/features/contacts/chat_presence.dart';

void main() {
  final now = DateTime(2026, 12, 6, 22, 0, 0);
  String label({bool online = true, int ageSec = 5, String? activity}) =>
      presenceLabel(
        online: online,
        seenAt: now.subtract(Duration(seconds: ageSec)),
        activity: activity,
        fallback: 'Sohbet',
        now: now,
      );

  test('online without activity shows online', () {
    expect(label(), 'Çevrimiçi');
  });

  test('entry page shows Giriste', () {
    expect(label(activity: kEntryActivity), 'Giriste');
  });

  test('games show playing label', () {
    expect(label(activity: 'Sudoku'), 'Sudoku oynuyor');
    expect(label(activity: '15 Taş'), '15 Taş oynuyor');
    expect(label(activity: 'Block Blast'), 'Block Blast oynuyor');
  });

  test('unknown activity never shows a playing label', () {
    expect(label(activity: 'Haberler'), 'Çevrimiçi');
  });

  test('offline or stale record shows last seen, never a game', () {
    expect(label(online: false, activity: 'Sudoku'), 'Az önce');
    expect(label(ageSec: 135, activity: 'Sudoku'), '2 dk önce');
    expect(label(ageSec: 600, activity: kEntryActivity), '10 dk önce');
  });

  test('missing record falls back', () {
    expect(
      presenceLabel(
        online: false,
        seenAt: null,
        activity: null,
        fallback: 'Sohbet',
        now: now,
      ),
      'Sohbet',
    );
  });

  test('game takes priority over the entry page', () {
    ChatPresence.activity.value = null;
    ChatPresence.onEntry.value = true;
    expect(ChatPresence.currentActivity, kEntryActivity);
    ChatPresence.activity.value = 'Sudoku';
    expect(ChatPresence.currentActivity, 'Sudoku');
    ChatPresence.activity.value = null;
    ChatPresence.onEntry.value = false;
    expect(ChatPresence.currentActivity, isNull);
  });
}
