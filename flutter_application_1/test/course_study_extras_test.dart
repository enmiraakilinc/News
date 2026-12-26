// Not tarama PDF'i, süre hatırlatması ve internetsiz kopya sınamaları.
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_application_1/features/study/course_expiry.dart';
import 'package:flutter_application_1/features/study/course_offline.dart';
import 'package:flutter_application_1/features/study/course_repository.dart';
import 'package:flutter_application_1/features/study/course_scan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Yalnızca boyut başlığı olan küçük bir JPEG iskeleti.
Uint8List _jpeg(int width, int height) => Uint8List.fromList([
  0xff, 0xd8, 0xff, 0xc0, 0x00, 0x11, 0x08, //
  height >> 8, height & 0xff, width >> 8, width & 0xff, 0x03,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xd9,
]);

void main() {
  test('Taranan sayfalar sırayla tek PDF olur', () {
    expect(jpegInfo(_jpeg(1200, 1600)), (1200, 1600, 3));
    final pdf = String.fromCharCodes(
      buildScanPdf([_jpeg(1200, 1600), _jpeg(1600, 1200)]),
    );
    expect(pdf.startsWith('%PDF-1.4'), isTrue);
    expect(pdf, contains('/Count 2'));
    expect(pdf.indexOf('/Width 1200'), lessThan(pdf.indexOf('/Width 1600')));
    // xref konumları gerçek nesne başlangıçlarını göstermeli.
    final offsets = RegExp(r'(\d{10}) 00000 n').allMatches(pdf).toList();
    for (var i = 0; i < offsets.length; i++) {
      expect(
        pdf.substring(int.parse(offsets[i].group(1)!)),
        startsWith('${i + 1} 0 obj'),
      );
    }
    expect(() => jpegInfo(Uint8List.fromList([1, 2, 3, 4])), throwsException);
  });

  test('Hatırlatıcı dolmadan 1 gün önceye kurulur ve ayarla kapanır', () async {
    SharedPreferences.setMockInitialValues({kCourseExpiryEnabledKey: true});
    final planned = <int, DateTime>{};
    CourseExpiry.schedule = (id, at) async => planned[id] = at;
    CourseExpiry.unschedule = (id) async => planned.remove(id);
    final created = DateTime.now();
    final video = LessonNote(
      id: 'video',
      kind: 'video',
      text: 'gizli başlık',
      videoChunks: 1,
      created: created,
    );
    final forever = LessonNote(
      id: 'forever',
      kind: 'document',
      text: '',
      keepDays: 0,
      videoChunks: 1,
      created: created,
    );
    await CourseExpiry.sync('ders', [video, forever], shared: true);
    expect(planned.keys, [courseExpiryId('video')]);
    expect(
      planned.values.single.difference(created).inMinutes,
      closeTo(6 * 24 * 60, 1),
    );
    await CourseExpiry.setEnabled(false);
    expect(planned, isEmpty);
    await CourseExpiry.setEnabled(true);
    expect(planned, hasLength(1));
    // Kısmi tarama mevcut hatırlatıcıyı silmez, tam liste siler.
    await CourseExpiry.sync('ders', [], shared: true, complete: false);
    expect(planned, hasLength(1));
    await CourseExpiry.sync('ders', [], shared: true);
    expect(planned, isEmpty);
  });

  test('Kişisel belge kalıcıdır, ortak belge süresine uyar', () {
    final note = LessonNote(
      id: 'd',
      kind: 'document',
      text: '',
      keepDays: 30,
      created: DateTime(2026, 1, 1),
    );
    expect(courseExpiresAt(note, shared: false), isNull);
    expect(courseExpiresAt(note, shared: true), DateTime(2026, 1, 31));
  });

  test('İndirilen klasör boyut verir, süresi dolanı siler, kaldırılır', () async {
    final root = await Directory.systemTemp.createTemp('neural_offline_test_');
    addTearDown(() => root.delete(recursive: true));
    final store = CourseOffline(root);
    final iv = Uint8List(16);
    await store.writeChunk('ders', 'belge', 0, iv, Uint8List.fromList([1, 2]));
    await store.save({
      'id': 'ders',
      'parent': null,
      'rows': [
        {'id': 'belge', 'chunks': 1, 'expires': 1000},
      ],
    });
    await store.save({'id': 'konu', 'parent': 'ders', 'rows': []});
    expect(await store.tree('ders'), {'ders', 'konu'});
    expect((await store.chunks('ders', 'belge', 1))!.single.$2, [1, 2]);
    expect(await store.size('ders'), greaterThan(18));
    await store.purgeExpired();
    expect(await store.chunks('ders', 'belge', 1), isNull);
    await store.remove('ders');
    expect(await store.all(), isEmpty);
  });

  test('Ekleyen ve eklenme anı şifreli kayda yazılmaz', () {
    final note = LessonNote(
      id: 'n',
      kind: 'text',
      text: 't',
      owner: 'u',
      added: DateTime(2026),
      created: DateTime(2026),
    );
    expect(note.toJson().keys, isNot(contains('owner')));
    expect(note.toJson().keys, isNot(contains('added')));
  });
}
