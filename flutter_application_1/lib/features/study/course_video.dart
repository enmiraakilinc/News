// Ders notuna bağlı videoyu açar.
import 'dart:io';
import '../../core/data/oracle_media_batch.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import '../media/chat_media.dart';
import 'course_repository.dart';
import '../media/audio_file_types.dart';

const courseVideoLifetime = Duration(days: 7);

/// Video ve ses 1 hafta saklanir. Belgeler kisisel derslerde kalicidir;
/// ortak derslerde sunucu dosya parcalarini 1 hafta tuttugu icin onlar da 1 hafta.
bool courseVideoExpired(LessonNote note, {bool shared = true}) =>
    !(note.kind == 'document' && !shared) &&
    !note.created.add(courseVideoLifetime).isAfter(DateTime.now());

class CourseVideo {
  static int _limit(String kind) =>
      kind == 'video' ? maxChatVideoBytes : maxChatAudioBytes;
  static DocumentReference<Map<String, dynamic>> _entry(
    SharedCourseRepository repo,
    String folder,
    String id,
  ) => FirebaseFirestore.instance
      .collection('couples')
      .doc(repo.coupleId)
      .collection('courses')
      .doc(folder)
      .collection('entries')
      .doc(id);
  static Future<File> localFile(
    LocalCourseRepository repo,
    String id, {
    String extension = 'mp4',
  }) async {
    if (extension != 'mp4' &&
        !AudioFileTypes.mimeTypes.containsKey(extension) &&
        !courseDocumentTypes.containsKey(extension)) {
      throw Exception('Dosyanın türü desteklenmiyor.');
    }
    if (!RegExp(r'^[a-f0-9-]{36}$').hasMatch(id)) {
      throw Exception('Dosya kaydı geçersiz.');
    }
    return File('${(await repo.directory()).path}/$id.$extension');
  }

  static Future<int> save(
    CourseRepository repo,
    String folder,
    String id,
    XFile source, {
    String kind = 'video',
    String extension = 'mp4',
    String? fileName,
  }) async {
    final size = await source.length();
    if (!courseFileKinds.contains(kind)) {
      throw ArgumentError('Unsupported course media');
    }
    final limit = _limit(kind);
    if (size < 1 || size > limit) {
      throw Exception(switch (kind) {
        'audio' => 'Ses dosyası en fazla 100 MB olabilir.',
        'document' => 'Belge en fazla 100 MB olabilir.',
        _ => 'Ders videosu en fazla 100 MB olabilir.',
      });
    }
    if (repo is LocalCourseRepository) {
      await File(
        source.path,
      ).copy((await localFile(repo, id, extension: extension)).path);
      return 0;
    }
    final shared = repo as SharedCourseRepository;
    // Keep an expiring parent record even if the app stops during upload.
    await shared.add(
      folder,
      LessonNote(
        id: id,
        kind: kind,
        audioExtension: kind == 'audio' ? extension : 'm4a',
        fileName: fileName,
        text: switch (kind) {
          'audio' => 'Ses yükleniyor…',
          'document' => 'Belge yükleniyor…',
          _ => 'Video yükleniyor…',
        },
        created: DateTime.now(),
      ),
    );
    final input = await File(source.path).open();
    var count = 0;
    try {
      while (true) {
        final bytes = await input.read(mediaChunkBytes);
        if (bytes.isEmpty) break;
        final encrypted = await compute(transformMediaChunk, {
          'bytes': bytes,
          'secret': shared.secret,
        });
        await _entry(
          shared,
          folder,
          id,
        ).collection('chunks').doc('$count').set({
          'bytes': Blob(encrypted['bytes'] as Uint8List),
          'iv': Blob(encrypted['iv'] as Uint8List),
        });
        count++;
      }
      return count;
    } catch (_) {
      final rows = await _entry(shared, folder, id).collection('chunks').get();
      for (final row in rows.docs) {
        await row.reference.delete();
      }
      await shared.removeNote(folder, id);
      rethrow;
    } finally {
      await input.close();
    }
  }

  static Future<void> remove(
    CourseRepository repo,
    String folder,
    LessonNote note,
  ) async {
    if (repo is LocalCourseRepository) {
      final file = await localFile(
        repo,
        note.id,
        extension: courseMediaExtension(note.toJson()),
      );
      if (await file.exists()) await file.delete();
    } else {
      final rows = await _entry(
        repo as SharedCourseRepository,
        folder,
        note.id,
      ).collection('chunks').get();
      for (final row in rows.docs) {
        await row.reference.delete();
      }
    }
  }

  static Future<File> load(
    CourseRepository repo,
    String folder,
    LessonNote note,
    File destination,
  ) async {
    if (courseVideoExpired(note, shared: repo.shared)) {
      throw Exception('Dosyanın bir haftalık erişim süresi doldu.');
    }
    if (repo is LocalCourseRepository) {
      final file = await localFile(
        repo,
        note.id,
        extension: courseMediaExtension(note.toJson()),
      );
      await repo.restoreMedia(note, file);
      if (!await file.exists()) throw Exception('Dosya artık bulunamıyor.');
      return file;
    }
    if (note.videoChunks < 1 ||
        note.videoChunks > (_limit(note.kind) / mediaChunkBytes).ceil()) {
      throw Exception('Dosya kaydı geçersiz.');
    }
    final shared = repo as SharedCourseRepository;
    final output = destination.openWrite();
    try {
      final chunks = _entry(shared, folder, note.id).collection('chunks');
      for (var start = 0; start < note.videoChunks; start += 16) {
        final end = (start + 16).clamp(0, note.videoChunks);
        final paths = [for (var i = start; i < end; i++) chunks.doc('$i').path];
        final batch = await readOracleMediaChunks(paths);
        for (var i = start; i < end; i++) {
          final data = batch == null
              ? (await chunks.doc('$i').get()).data()
              : batch[i - start];
          if (data == null) throw Exception('Dosya eksik veya silinmiş.');
          final decoded = await compute(transformMediaChunk, {
            'bytes': (data['bytes'] as Blob).bytes,
            'iv': (data['iv'] as Blob).bytes,
            'secret': shared.secret,
            'decrypt': true,
          });
          output.add(decoded['bytes'] as Uint8List);
        }
      }
    } finally {
      await output.close();
    }
    return destination;
  }
}
