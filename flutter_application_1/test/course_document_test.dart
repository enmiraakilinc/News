// Ders notlarina PDF ve diger belgelerin eklenmesi, saklanmasi ve acilmasi.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_application_1/features/study/course_repository.dart';
import 'package:flutter_application_1/features/study/course_video.dart';

void main() {
  test('supported document types', () {
    expect(courseDocumentExtension('Ders 1.PDF'), 'pdf');
    expect(courseDocumentExtension('ozet.docx'), 'docx');
    expect(courseDocumentExtension('tablo.xlsx'), 'xlsx');
    expect(courseDocumentExtension('sunum.pptx'), 'pptx');
    expect(courseDocumentExtension('not.txt'), 'txt');
    for (final bad in ['virus.apk', 'resim.jpg', 'uzantisiz', '', null]) {
      expect(courseDocumentExtension(bad), isNull, reason: '$bad');
    }
  });

  test('document note keeps its file name and part count', () {
    final note = LessonNote(
      id: 'a',
      kind: 'document',
      text: 'Hafta 3',
      fileName: 'Hafta 3.pdf',
      videoChunks: 4,
      created: DateTime(2026, 12, 7),
    );
    final back = LessonNote.fromJson(note.toJson());
    expect(back.kind, 'document');
    expect(back.fileName, 'Hafta 3.pdf');
    expect(back.videoChunks, 4);
    expect(courseMediaExtension(note.toJson()), 'pdf');
    expect(courseMediaExtension({'kind': 'video'}), 'mp4');
  });

  test('personal documents are permanent, shared ones last one week', () {
    final old = LessonNote(
      id: 'a',
      kind: 'document',
      text: '',
      fileName: 'eski.pdf',
      created: DateTime.now().subtract(const Duration(days: 30)),
    );
    expect(courseVideoExpired(old, shared: false), isFalse);
    expect(courseVideoExpired(old, shared: true), isTrue);
    final video = LessonNote(
      id: 'b',
      kind: 'video',
      text: '',
      created: old.created,
    );
    expect(courseVideoExpired(video, shared: false), isTrue);
  });

  test('personal course stores, lists, opens and deletes a PDF', () async {
    final root = await Directory.systemTemp.createTemp('course_doc_');
    addTearDown(() => root.delete(recursive: true));
    final repo = LocalCourseRepository('owner', root: root);
    await repo.create('Fizik');
    final folder = (await repo.folders().first).single;
    final source = File('${root.path}/picked.pdf')
      ..writeAsBytesSync([0x25, 0x50, 0x44, 0x46, 0x2d, 0x31]); // %PDF-1
    const id = '0f8fad5b-d9cb-469f-a165-70867728950e';
    final chunks = await CourseVideo.save(
      repo,
      folder.id,
      id,
      XFile(source.path, name: 'Ders.pdf'),
      kind: 'document',
      extension: 'pdf',
      fileName: 'Ders.pdf',
    );
    await repo.add(
      folder.id,
      LessonNote(
        id: id,
        kind: 'document',
        text: 'Ders.pdf',
        fileName: 'Ders.pdf',
        videoChunks: chunks,
        created: DateTime.now().subtract(const Duration(days: 20)),
      ),
    );
    final note = (await repo.notes(folder.id).last).single;
    expect(note.fileName, 'Ders.pdf');
    final opened = await CourseVideo.load(
      repo,
      folder.id,
      note,
      File('${root.path}/view.pdf'),
    );
    expect(opened.readAsBytesSync(), source.readAsBytesSync());
    await repo.removeNote(folder.id, id);
    expect(await opened.exists(), isFalse);
  });

  test('unsupported file types are refused', () async {
    final root = await Directory.systemTemp.createTemp('course_doc_');
    addTearDown(() => root.delete(recursive: true));
    final repo = LocalCourseRepository('owner', root: root);
    expect(
      () => CourseVideo.localFile(
        repo,
        '0f8fad5b-d9cb-469f-a165-70867728950e',
        extension: 'apk',
      ),
      throwsException,
    );
  });
}
