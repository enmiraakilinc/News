// Ders notlarını okur ve kaydeder.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../../core/data/oracle_media_batch.dart';
import '../pair/couple_service.dart';
import 'course_expiry.dart';
import 'course_offline.dart';
import '../../core/utils/open_stream.dart';
import '../../core/utils/search_text.dart';
import '../media/audio_file_types.dart';
import '../../core/data/personal_cloud.dart';

class LessonFolder {
  final String id, title;
  final bool pinned;
  final String? color;
  const LessonFolder(this.id, this.title, {this.pinned = false, this.color});
}

/// Ders notuna eklenebilen belge turleri (uzanti -> MIME).
const courseDocumentTypes = {
  'pdf': 'application/pdf',
  'doc': 'application/msword',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'ppt': 'application/vnd.ms-powerpoint',
  'pptx':
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'odt': 'application/vnd.oasis.opendocument.text',
  'ods': 'application/vnd.oasis.opendocument.spreadsheet',
  'odp': 'application/vnd.oasis.opendocument.presentation',
  'rtf': 'application/rtf',
  'txt': 'text/plain',
  'csv': 'text/csv',
};

/// Dosya adindan desteklenen belge uzantisi; desteklenmiyorsa null.
String? courseDocumentExtension(String? name) {
  final parts = (name ?? '').trim().toLowerCase().split('.');
  if (parts.length < 2) return null;
  return courseDocumentTypes.containsKey(parts.last) ? parts.last : null;
}

/// Dosyali notun (video, ses, belge) telefondaki uzantisi.
String courseMediaExtension(Map note) => switch (note['kind']) {
  'audio' => AudioFileTypes.extension(
    'file.${note['audioExtension'] ?? 'm4a'}',
  ),
  'document' => courseDocumentExtension(note['fileName'] as String?) ?? 'pdf',
  _ => 'mp4',
};

/// Dosyasi parca parca saklanan not turleri.
const courseFileKinds = {'video', 'audio', 'document'};

class LessonNote {
  final String id, kind, text;
  final String? image;
  final String? fileName;
  final String? albumId;
  final int videoChunks;
  final String audioExtension;
  final DateTime created;
  final bool pinned;

  /// Ortak dosyanin saklama suresi (gun): 7, 30 veya 0 (suresiz).
  final int keepDays;

  /// Ortak notu ekleyen ve sunucuya eklenme anı. Yalnızca bellekte tutulur,
  /// şifreli kayda yazılmaz.
  final String? owner;
  final DateTime? added;
  const LessonNote({
    this.owner,
    this.added,
    this.keepDays = 7,
    required this.id,
    required this.kind,
    required this.text,
    this.image,
    this.albumId,
    this.videoChunks = 0,
    this.audioExtension = 'm4a',
    this.fileName,
    required this.created,
    this.pinned = false,
  });
  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'text': text,
    if (image != null) 'image': image,
    if (albumId != null) 'albumId': albumId,
    if (courseFileKinds.contains(kind)) 'videoChunks': videoChunks,
    if (kind == 'audio') 'audioExtension': audioExtension,
    if (fileName != null) 'fileName': fileName,
    'created': created.toIso8601String(),
    'pinned': pinned,
    if (keepDays != 7) 'keepDays': keepDays,
  };
  factory LessonNote.fromJson(
    Map<String, dynamic> d, {
    String? owner,
    DateTime? added,
  }) => LessonNote(
    owner: owner,
    added: added,
    id: d['id'] as String,
    kind: d['kind'] as String,
    text: d['text'] as String,
    image: d['image'] as String?,
    albumId: d['albumId'] as String?,
    videoChunks: (d['videoChunks'] as num?)?.toInt() ?? 0,
    audioExtension: d['audioExtension'] as String? ?? 'm4a',
    fileName: d['fileName'] as String?,
    created: DateTime.parse(d['created'] as String),
    pinned: d['pinned'] == true,
    keepDays: (d['keepDays'] as num?)?.toInt() ?? 7,
  );
}

abstract class CourseRepository {
  bool get shared;
  Stream<List<LessonFolder>> folders({String? parent});
  Stream<List<LessonNote>> notes(String course);
  Future<void> create(String title, {String? parent});
  Future<void> add(String course, LessonNote note);
  Future<void> removeNote(String course, String note);
  Future<void> removeCourse(String course);
  Future<void> pinFolder(String id, bool pinned);
  Future<void> renameFolder(String id, String title) =>
      Future.error(UnsupportedError('Klasör adı değiştirilemiyor.'));
  Future<void> pinNote(String course, String note, bool pinned);
  Future<void> colorFolder(String id, String? color) =>
      Future.error(UnsupportedError('Klasör rengi değiştirilemiyor.'));
  Future<void> editText(String course, String note, String text) =>
      Future.error(UnsupportedError('Not düzenlenemiyor.'));

  // "Yeni" işareti yalnızca ortak derslerde anlamlıdır.
  Future<DateTime?> seenMark(String course) async => null;
  Future<void> markSeen(String course, DateTime latest) async {}
  bool isNew(LessonNote note, DateTime? mark) => false;

  /// Klasörde veya konu klasörlerinde görülmemiş not var mı?
  Future<bool> hasUnseen(String course) async => false;

  Future<List<CourseSearchHit>> search(
    String query, {
    LessonFolder? root,
  }) async {
    final term = searchText(query.trim());
    if (term.isEmpty) return [];
    final pending = root == null ? [...await folders().first] : [root];
    final visited = <String>{};
    final results = <CourseSearchHit>[];
    while (pending.isNotEmpty) {
      final folder = pending.removeLast();
      if (!visited.add(folder.id)) continue;
      if (searchText(folder.title).contains(term)) {
        results.add(CourseSearchHit(folder));
      }
      for (final note in await notes(folder.id).first) {
        if (searchText(note.text).contains(term)) {
          results.add(CourseSearchHit(folder, note));
        }
      }
      pending.addAll(await folders(parent: folder.id).first);
    }
    return results;
  }
}

class CourseSearchHit {
  final LessonFolder folder;
  final LessonNote? note;
  CourseSearchHit(this.folder, [this.note]);
}

class LocalCourseRepository extends CourseRepository {
  final String owner;
  final Directory? root;
  LocalCourseRepository(this.owner, {this.root});
  late final PersonalCloud? _cloud = PersonalCloud.enabled && root == null
      ? PersonalCloud(owner)
      : null;
  Map<String, Map<String, dynamic>> _baseFolders = {}, _baseNotes = {};
  Future<File> imageFile(String id) async {
    if (!RegExp(r'^[a-f0-9-]{36}$').hasMatch(id)) {
      throw Exception('Geçersiz görsel.');
    }
    final file = File('${(await directory()).path}/$id.jpg');
    if (_cloud != null && !await file.exists()) {
      await _cloud.restoreFile('course_image_$id', file);
    }
    return file;
  }

  @override
  bool get shared => false;
  Future<Directory> directory() async {
    final app = root ?? await getApplicationSupportDirectory();
    final account = sha256.convert(utf8.encode(owner)).toString();
    return Directory(
      '${app.path}/personal_courses/$account',
    ).create(recursive: true);
  }

  Future<Map<String, dynamic>> _read() async {
    final file = File('${(await directory()).path}/courses.json');
    final local = await file.exists()
        ? jsonDecode(await file.readAsString()) as Map<String, dynamic>
        : <String, dynamic>{};
    if (_cloud == null) return local;
    _baseFolders = await _cloud.records('courseFolder');
    _baseNotes = await _cloud.records('courseNote');
    final data = <String, dynamic>{};
    for (final entry in _baseFolders.entries) {
      data[entry.key.substring('courseFolder_'.length)] = {
        ...entry.value,
        'notes': <dynamic>[],
      };
    }
    for (final entry in _baseNotes.entries) {
      final parent = data[entry.value['folderId']] as Map?;
      if (parent != null) {
        (parent['notes'] as List).add({...entry.value}..remove('folderId'));
      }
    }
    final marker = File('${(await directory()).path}/cloud-migrated');
    if (!await marker.exists()) {
      for (final entry in local.entries) {
        if (!data.containsKey(entry.key)) {
          data[entry.key] = entry.value;
          continue;
        }
        final notes = (data[entry.key] as Map)['notes'] as List;
        for (final note in (entry.value as Map)['notes'] as List) {
          if (!notes.any((n) => (n as Map)['id'] == (note as Map)['id'])) {
            notes.add(note);
          }
        }
      }
      await _write(data);
      await marker.writeAsString('1', flush: true);
    }
    return data;
  }

  Future<void> _write(Map<String, dynamic> data) async {
    // Degisiklikten sonra ekranlar bulutu yeniden okur.
    _cloudRead = null;
    _cloudReadAt = null;
    if (_cloud != null) {
      final folders = <String, Map<String, dynamic>>{},
          notes = <String, Map<String, dynamic>>{};
      for (final folder in data.entries) {
        final value = Map<String, dynamic>.from(folder.value as Map),
            children = value.remove('notes') as List? ?? [];
        folders['courseFolder_${folder.key}'] = value;
        for (final raw in children) {
          final note = Map<String, dynamic>.from(raw as Map),
              id = note['id'] as String;
          notes['courseNote_$id'] = {...note, 'folderId': folder.key};
          if (!_baseNotes.containsKey('courseNote_$id')) {
            await _uploadMedia(note);
          }
        }
      }
      await _cloud.reconcile('courseFolder', _baseFolders, folders);
      await _cloud.reconcile('courseNote', _baseNotes, notes);
      for (final removed in _baseNotes.entries.where(
        (entry) => !notes.containsKey(entry.key),
      )) {
        final note = removed.value;
        if (note['image'] is String) {
          await _cloud.removeFile('course_image_${note['image']}');
        }
        if (courseFileKinds.contains(note['kind'])) {
          await _cloud.removeFile('course_media_${note['id']}');
        }
      }
      _baseFolders = folders;
      _baseNotes = notes;
    }
    final target = File('${(await directory()).path}/courses.json');
    final temp = File('${target.path}.tmp');
    await temp.writeAsString(jsonEncode(data), flush: true);
    await temp.rename(target.path);
  }

  Future<void> _uploadMedia(Map<String, dynamic> note) async {
    final image = note['image'];
    if (image is String) {
      final file = File('${(await directory()).path}/$image.jpg');
      if (!await file.exists()) {
        throw StateError('Ders görseli bulunamadı; aktarım tamamlanamadı.');
      }
      await _cloud!.saveFile('course_image_$image', file);
    }
    if (courseFileKinds.contains(note['kind'])) {
      // Kisisel belgeler kalicidir; video ve ses 1 hafta saklanir.
      final expiry = note['kind'] == 'document'
          ? null
          : DateTime.parse(
              note['created'] as String,
            ).add(const Duration(days: 7));
      if (expiry != null && !expiry.isAfter(DateTime.now())) return;
      final extension = courseMediaExtension(note);
      final file = File('${(await directory()).path}/${note['id']}.$extension');
      if (!await file.exists()) {
        throw StateError('Ders dosyası bulunamadı; aktarım tamamlanamadı.');
      }
      await _cloud!.saveFile(
        'course_media_${note['id']}',
        file,
        expiresAt: expiry,
      );
    }
  }

  Future<void> restoreMedia(LessonNote note, File file) async {
    if (_cloud != null && !await file.exists()) {
      await _cloud.restoreFile('course_media_${note.id}', file);
    }
  }

  List<LessonFolder> _foldersFrom(Map<String, dynamic> data, String? parent) =>
      data.entries
          .where((e) => e.value is Map && (e.value as Map)['parent'] == parent)
          .map((e) {
            final row = e.value as Map;
            final title = row['title'];
            if (title is! String) return null;
            return LessonFolder(
              e.key,
              title,
              pinned: row['pinned'] == true,
              color: row['color'] as String?,
            );
          })
          .whereType<LessonFolder>()
          .toList();

  List<LessonNote> _notesFrom(Map<String, dynamic> data, String course) {
    final row = data[course];
    if (row is! Map) return const [];
    final notes = <LessonNote>[];
    for (final item in (row['notes'] as List?) ?? const []) {
      if (item is! Map) continue;
      try {
        notes.add(LessonNote.fromJson(Map<String, dynamic>.from(item)));
      } catch (_) {}
    }
    return notes;
  }

  Future<Map<String, dynamic>> _fileData() async {
    final file = File('${(await directory()).path}/courses.json');
    if (!await file.exists()) return {};
    final decoded = jsonDecode(await file.readAsString());
    return decoded is Map<String, dynamic> ? decoded : {};
  }

  Future<Map<String, dynamic>>? _cloudRead;
  DateTime? _cloudReadAt;

  /// Ekranlar ayni anda acildiginda buluttan tek okuma yapilir; 20 saniye
  /// icindeki tekrar acilislar ayni sonucu kullanir. Bulutun son hali
  /// telefondaki dosyaya da yazilir, bir sonraki acilis aninda gorunur.
  Future<Map<String, dynamic>> _readForView() {
    final at = _cloudReadAt;
    final current = _cloudRead;
    if (current != null &&
        (at == null ||
            DateTime.now().difference(at) < const Duration(seconds: 20))) {
      return current;
    }
    _cloudReadAt = null;
    final future = _read().then((data) async {
      _cloudReadAt = DateTime.now();
      if (_cloud != null) await _saveLocal(data);
      return data;
    });
    _cloudRead = future;
    future.catchError((Object _) {
      if (identical(_cloudRead, future)) _cloudRead = null;
      return <String, dynamic>{};
    });
    return future;
  }

  Future<void> _saveLocal(Map<String, dynamic> data) async {
    try {
      final target = File('${(await directory()).path}/courses.json');
      final temp = File('${target.path}.view.tmp');
      await temp.writeAsString(jsonEncode(data), flush: true);
      await temp.rename(target.path);
    } catch (_) {}
  }

  @override
  Stream<List<LessonFolder>> folders({String? parent}) async* {
    try {
      yield _foldersFrom(await _fileData(), parent);
    } catch (_) {
      yield const [];
    }
    try {
      yield _foldersFrom(
        await _readForView().timeout(const Duration(seconds: 6)),
        parent,
      );
    } catch (_) {}
  }

  @override
  Stream<List<LessonNote>> notes(String course) async* {
    try {
      yield _notesFrom(await _fileData(), course);
    } catch (_) {
      yield const [];
    }
    try {
      yield _notesFrom(
        await _readForView().timeout(const Duration(seconds: 6)),
        course,
      );
    } catch (_) {}
  }

  @override
  Future<void> create(String title, {String? parent}) async {
    if (title.trim().isEmpty || title.length > 100) {
      throw Exception('Ders adı 1–100 karakter olmalı.');
    }
    final data = await _read();
    if (parent != null && !data.containsKey(parent)) {
      throw Exception('Üst klasör bulunamadı.');
    }
    data[const Uuid().v4()] = {
      'title': title.trim(),
      'notes': [],
      'parent': parent,
    };
    await _write(data);
  }

  @override
  Future<void> add(String course, LessonNote note) async {
    final data = await _read();
    final row = data[course] as Map?;
    if (row == null) throw Exception('Ders klasörü bulunamadı.');
    (row['notes'] as List).add(note.toJson());
    await _write(data);
  }

  @override
  Future<void> pinFolder(String id, bool pinned) async {
    final data = await _read();
    final folder = data[id] as Map?;
    if (folder == null) throw Exception('Klasör bulunamadı.');
    folder['pinned'] = pinned;
    await _write(data);
  }

  @override
  Future<void> renameFolder(String id, String title) async {
    final clean = title.trim();
    if (clean.isEmpty || clean.length > 100) {
      throw Exception('Klasör adı 1–100 karakter olmalı.');
    }
    final data = await _read();
    final folder = data[id] as Map?;
    if (folder == null) throw Exception('Klasör bulunamadı.');
    folder['title'] = clean;
    await _write(data);
  }

  @override
  Future<void> colorFolder(String id, String? color) async {
    final data = await _read();
    final folder = data[id] as Map?;
    if (folder == null) throw Exception('Klasör bulunamadı.');
    folder['color'] = color;
    await _write(data);
  }

  @override
  Future<void> editText(String course, String note, String text) async {
    if (text.length > 50000) {
      throw Exception('Not en fazla 50.000 karakter olabilir.');
    }
    final data = await _read();
    final rows = ((data[course] as Map?)?['notes'] as List?) ?? [];
    final matches = rows.where((row) => (row as Map)['id'] == note);
    if (matches.isEmpty) throw Exception('Not bulunamadı.');
    (matches.first as Map)['text'] = text;
    await _write(data);
  }

  @override
  Future<void> pinNote(String course, String note, bool pinned) async {
    final data = await _read();
    final rows = ((data[course] as Map?)?['notes'] as List?) ?? [];
    final matches = rows.where((row) => (row as Map)['id'] == note);
    if (matches.isEmpty) throw Exception('Not bulunamadı.');
    (matches.first as Map)['pinned'] = pinned;
    await _write(data);
  }

  Future<Uint8List> exportBackup() async {
    final data = await _read();
    for (final folder in data.values) {
      for (final note in (folder as Map)['notes'] as List) {
        if ((note as Map)['image'] is String) {
          await imageFile(note['image'] as String);
        }
      }
    }
    return compute(_personalBackup, {
      'data': data,
      'directory': (await directory()).path,
    });
  }

  @override
  Future<void> removeNote(String course, String note) async {
    final data = await _read();
    final row = data[course] as Map?;
    if (row == null) return;
    final old = (row['notes'] as List)
        .where((e) => (e as Map)['id'] == note)
        .toList();
    (row['notes'] as List).removeWhere((e) => (e as Map)['id'] == note);
    await _write(data);
    for (final entry in old) {
      if (courseFileKinds.contains((entry as Map)['kind']) &&
          RegExp(r'^[a-f0-9-]{36}$').hasMatch(note)) {
        final ext = courseMediaExtension(entry);
        final video = File('${(await directory()).path}/$note.$ext');
        if (await video.exists()) await video.delete();
      }
      final image = entry['image'];
      if (image is String) {
        final file = await imageFile(image);
        if (await file.exists()) await file.delete();
      }
    }
  }

  @override
  Future<void> removeCourse(String course) async {
    final data = await _read();
    final ids = <String>{course};
    bool changed;
    do {
      changed = false;
      for (final entry in data.entries) {
        if (ids.contains((entry.value as Map)['parent']) &&
            ids.add(entry.key)) {
          changed = true;
        }
      }
    } while (changed);
    final removed = [for (final id in ids) data.remove(id) as Map?];
    await _write(data);
    for (final old in removed) {
      for (final note in (old?['notes'] as List?) ?? []) {
        if (courseFileKinds.contains((note as Map)['kind']) &&
            RegExp(r'^[a-f0-9-]{36}$').hasMatch(note['id'] as String)) {
          final ext = courseMediaExtension(note);
          final video = File('${(await directory()).path}/${note['id']}.$ext');
          if (await video.exists()) await video.delete();
        }
        final image = note['image'];
        if (image is String) {
          final file = await imageFile(image);
          if (await file.exists()) await file.delete();
        }
      }
    }
  }
}

class SharedCourseRepository extends CourseRepository {
  final String coupleId, secret;
  SharedCourseRepository(this.coupleId, this.secret);
  @override
  bool get shared => true;
  CollectionReference<Map<String, dynamic>> get _courses => FirebaseFirestore
      .instance
      .collection('couples')
      .doc(coupleId)
      .collection('courses');
  String _seal(String text) => CoupleService.encodePrivateText(text, secret);
  String _open(String text) => CoupleService.decodePrivateText(text, secret);
  LessonFolder? _folder(String id, Map data) {
    try {
      return LessonFolder(
        id,
        _open(data['titleCipher'] as String),
        pinned: data['pinned'] == true,
        color: data['color'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  LessonNote? _note(Map data) {
    try {
      final keep = data['keepDays'];
      final added = data['added'] ?? data['createdAt'];
      return LessonNote.fromJson(
        {
          ...jsonDecode(_open(data['cipher'] as String))
              as Map<String, dynamic>,
          // Sunucunun baktigi alan esas alinir.
          if (keep is int) 'keepDays': keep,
        },
        owner: data['owner'] as String?,
        added: added is Timestamp
            ? added.toDate()
            : added is int
            ? DateTime.fromMillisecondsSinceEpoch(added)
            : null,
      );
    } catch (_) {
      return null;
    }
  }

  Future<CourseOffline?> get offline => CourseOffline.open(coupleId);

  Future<List<LessonFolder>?> _savedFolders(String? parent) async {
    final store = await offline;
    if (store == null) return null;
    final folders = [
      for (final index in await store.all())
        if (index['parent'] == parent) ?_folder(index['id'] as String, index),
    ];
    return folders.isEmpty ? null : folders;
  }

  Future<List<LessonNote>?> _savedNotes(String course) async {
    final store = await offline;
    if (store == null) return null;
    await store.purgeExpired();
    final index = await store.read(course);
    if (index == null) return null;
    return [for (final row in index['rows'] as List) ?_note(row as Map)];
  }

  @override
  Stream<List<LessonFolder>> folders({String? parent}) {
    List<LessonFolder>? saved;
    return openStreamAfter(
      CoupleService.ensureReady,
      () => _courses.orderBy('createdAt').snapshots().map((s) {
        // İnternet yokken boş önbellek, indirilen kopyayı silmiş gibi görünmesin.
        if (s.docs.isEmpty && s.metadata.isFromCache && saved != null) {
          return saved!;
        }
        if (!s.metadata.isFromCache) {
          _dropSaved({for (final document in s.docs) document.id}).catchError((
            Object error,
          ) {
            debugPrint('Offline course cleanup failed: $error');
          });
        }
        return [
          for (final document in s.docs)
            if (document.data()['parent'] == parent &&
                document.data()['titleCipher'] is String)
              ?_folder(document.id, document.data()),
        ];
      }),
      cached: () async => saved = await _savedFolders(parent),
      message: 'Dersler yüklenemedi.',
    );
  }

  @override
  Stream<List<LessonNote>> notes(String course) {
    List<LessonNote>? saved;
    return openStreamAfter(
      CoupleService.ensureReady,
      () => _courses
          .doc(course)
          .collection('entries')
          .orderBy('createdAt')
          .snapshots()
          .map((s) {
            if (s.docs.isEmpty && s.metadata.isFromCache && saved != null) {
              return saved!;
            }
            if (!s.metadata.isFromCache) {
              _refreshSaved(course, s.docs).catchError((Object error) {
                debugPrint('Offline course refresh failed: $error');
              });
            }
            return [
              for (final document in s.docs)
                if (document.data()['cipher'] is String)
                  ?_note(document.data()),
            ];
          }),
      cached: () async => saved = await _savedNotes(course),
      message: 'Notlar yüklenemedi.',
    );
  }

  /// Sunucuda artık olmayan klasörlerin kopyası cihazda kalmasın.
  Future<void> _dropSaved(Set<String> existing) async {
    final store = await offline;
    if (store == null) return;
    for (final index in await store.all()) {
      if (!existing.contains(index['id'])) {
        await store.remove(index['id'] as String);
      }
    }
  }

  Map<String, dynamic> _savedRow(String id, Map<String, dynamic> data) {
    final note = _note(data);
    return {
      'id': id,
      'cipher': data['cipher'],
      'owner': data['owner'],
      'added': note?.added?.millisecondsSinceEpoch,
      if (data['keepDays'] is int) 'keepDays': data['keepDays'],
      'expires': note == null
          ? null
          : courseExpiresAt(note, shared: true)?.millisecondsSinceEpoch,
      'chunks': note?.videoChunks ?? 0,
    };
  }

  /// İndirilmiş klasörde sunucudan gelen not değişikliklerini kopyaya yazar.
  Future<void> _refreshSaved(
    String course,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    final store = await offline;
    final index = await store?.read(course);
    if (store == null || index == null) return;
    index['rows'] = [
      for (final document in docs)
        if (document.data()['cipher'] is String)
          _savedRow(document.id, document.data()),
    ];
    await store.save(index);
  }

  /// Klasörü ve konularını cihaza indirir: notlar, görseller ve belgeler.
  /// Video ve ses indirilmez.
  Future<void> download(String course) async {
    await CoupleService.ensureReady();
    final store = await offline;
    if (store == null) throw Exception('Cihaz depolaması açılamadı.');
    final existed = await store.read(course) != null;
    try {
      await _downloadFolder(store, course, <String>{});
    } catch (_) {
      // Yarım kalan ilk indirme "hazır" görünmesin.
      if (!existed) await store.remove(course);
      rethrow;
    }
  }

  Future<void> _downloadFolder(
    CourseOffline store,
    String course,
    Set<String> visited,
  ) async {
    if (!visited.add(course)) return;
    const server = GetOptions(source: Source.server);
    final ref = _courses.doc(course);
    final folder = (await ref.get(server)).data();
    if (folder == null) throw Exception('Ders klasörü bulunamadı.');
    final entries = await ref
        .collection('entries')
        .orderBy('createdAt')
        .get(server);
    final rows = <Map<String, dynamic>>[];
    for (final document in entries.docs) {
      final data = document.data();
      if (data['cipher'] is! String) continue;
      rows.add(_savedRow(document.id, data));
      final note = _note(data);
      if (note == null || note.kind != 'document') continue;
      final expires = courseExpiresAt(note, shared: true);
      if (expires != null && !expires.isAfter(DateTime.now())) continue;
      final chunks = document.reference.collection('chunks');
      final missing = [
        for (var i = 0; i < note.videoChunks && i < 300; i++)
          if (!await store.hasChunk(course, document.id, i)) i,
      ];
      for (var start = 0; start < missing.length; start += 16) {
        final part = missing.skip(start).take(16).toList();
        final batch = await readOracleMediaChunks([
          for (final i in part) chunks.doc('$i').path,
        ]);
        for (var k = 0; k < part.length; k++) {
          final chunk = batch == null
              ? (await chunks.doc('${part[k]}').get()).data()
              : batch[k];
          if (chunk == null) throw Exception('Dosya eksik veya silinmiş.');
          await store.writeChunk(
            course,
            document.id,
            part[k],
            (chunk['iv'] as Blob).bytes,
            (chunk['bytes'] as Blob).bytes,
          );
        }
      }
    }
    await store.save({
      'id': course,
      'parent': folder['parent'],
      'titleCipher': folder['titleCipher'],
      'pinned': folder['pinned'] == true,
      'color': folder['color'],
      'rows': rows,
    });
    final children = await _courses
        .where('parent', isEqualTo: course)
        .get(server);
    for (final child in children.docs) {
      await _downloadFolder(store, child.id, visited);
    }
  }

  String _seenKey(String course) => 'course_seen_$course';

  @override
  Future<DateTime?> seenMark(String course) async {
    final prefs = await SharedPreferences.getInstance();
    // İlk kullanımda eski notların tümü "Yeni" görünmesin.
    final baseKey = 'course_seen_since_$coupleId';
    var base = prefs.getInt(baseKey);
    if (base == null) {
      base = DateTime.now().millisecondsSinceEpoch;
      await prefs.setInt(baseKey, base);
    }
    return DateTime.fromMillisecondsSinceEpoch(
      prefs.getInt(_seenKey(course)) ?? base,
    );
  }

  @override
  Future<void> markSeen(String course, DateTime latest) async {
    final prefs = await SharedPreferences.getInstance();
    final value = latest.millisecondsSinceEpoch;
    if (value > (prefs.getInt(_seenKey(course)) ?? 0)) {
      await prefs.setInt(_seenKey(course), value);
    }
  }

  @override
  bool isNew(LessonNote note, DateTime? mark) {
    final me = CoupleService.uid;
    return mark != null &&
        me != null &&
        note.owner != null &&
        note.owner != me &&
        (note.added?.millisecondsSinceEpoch ?? 0) > mark.millisecondsSinceEpoch;
  }

  @override
  Future<bool> hasUnseen(String course) => _hasUnseen(course, <String>{});

  Future<bool> _hasUnseen(String course, Set<String> visited) async {
    if (!visited.add(course)) return false;
    await CoupleService.ensureReady();
    final mark = await seenMark(course);
    // En yeni 50 kayıt yeterli; eskiler zaten görülmüş sayılır.
    final latest = await _courses
        .doc(course)
        .collection('entries')
        .orderBy('createdAt', descending: true)
        .limit(50)
        .get();
    final notes = [
      for (final document in latest.docs)
        if (document.data()['cipher'] is String) ?_note(document.data()),
    ];
    final fresh = notes.where((note) => isNew(note, mark)).toList();
    // Açılmamış klasöre eklenen dosyanın da süre hatırlatıcısı kurulsun.
    await CourseExpiry.sync(course, fresh, shared: true, complete: false);
    if (fresh.isNotEmpty) return true;
    final children = await _courses.where('parent', isEqualTo: course).get();
    for (final child in children.docs) {
      if (await _hasUnseen(child.id, visited)) return true;
    }
    return false;
  }

  @override
  Future<void> create(String title, {String? parent}) async {
    if (title.trim().isEmpty || title.length > 100) {
      throw Exception('Ders adı 1–100 karakter olmalı.');
    }
    await CoupleService.ensureReady();
    final ref = _courses.doc();
    await FirebaseFirestore.instance.runTransaction((transaction) async {
      if (parent != null) {
        final folder = await transaction.get(_courses.doc(parent));
        if (!folder.exists || folder.data()?['deleting'] == true) {
          throw Exception('Üst klasör silinmiş veya siliniyor.');
        }
      }
      transaction.set(ref, {
        'owner': CoupleService.uid,
        'titleCipher': _seal(title.trim()),
        'createdAt': FieldValue.serverTimestamp(),
        'parent': parent,
      });
    });
  }

  @override
  Future<void> add(String course, LessonNote note) async {
    await CoupleService.ensureReady();
    final cipher = _seal(jsonEncode(note.toJson()));
    if (utf8.encode(cipher).length > 1000000) {
      throw Exception(
        'Görsel ve açıklama birlikte çok büyük. Açıklamayı kısalt veya daha küçük bir görsel seç.',
      );
    }
    await FirebaseFirestore.instance.runTransaction((transaction) async {
      final parent = await transaction.get(_courses.doc(course));
      if (!parent.exists || parent.data()?['deleting'] == true) {
        throw Exception('Ders klasörü silinmiş veya siliniyor.');
      }
      transaction.set(_courses.doc(course).collection('entries').doc(note.id), {
        'owner': CoupleService.uid,
        'cipher': cipher,
        'createdAt': FieldValue.serverTimestamp(),
        // server/sql/021_course_retention.sql bu alani okur.
        if (note.keepDays != 7) 'keepDays': note.keepDays,
      });
    });
  }

  @override
  Future<void> removeNote(String course, String note) async {
    await CoupleService.ensureReady();
    final entry = _courses.doc(course).collection('entries').doc(note);
    await _deleteCourseVideoChunks(entry);
    await entry.delete();
  }

  @override
  Future<void> pinFolder(String id, bool pinned) async {
    await CoupleService.ensureReady();
    await _courses.doc(id).update({'pinned': pinned});
  }

  @override
  Future<void> renameFolder(String id, String title) async {
    final clean = title.trim();
    if (clean.isEmpty || clean.length > 100) {
      throw Exception('Klasör adı 1–100 karakter olmalı.');
    }
    await CoupleService.ensureReady();
    final ref = _courses.doc(id);
    await FirebaseFirestore.instance.runTransaction((transaction) async {
      final folder = await transaction.get(ref);
      if (!folder.exists || folder.data()?['deleting'] == true) {
        throw Exception('Klasör bulunamadı veya siliniyor.');
      }
      transaction.update(ref, {'titleCipher': _seal(clean)});
    });
  }

  @override
  Future<void> pinNote(String course, String note, bool pinned) async {
    await CoupleService.ensureReady();
    final ref = _courses.doc(course).collection('entries').doc(note);
    await FirebaseFirestore.instance.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) throw Exception('Not bulunamadı.');
      final data =
          jsonDecode(_open(snapshot.data()!['cipher'] as String))
              as Map<String, dynamic>;
      data['pinned'] = pinned;
      final cipher = _seal(jsonEncode(data));
      if (utf8.encode(cipher).length > 1000000) {
        throw Exception('Bu not çok büyük; sabitlenemedi.');
      }
      transaction.update(ref, {'cipher': cipher});
    });
  }

  @override
  Future<void> colorFolder(String id, String? color) async {
    await CoupleService.ensureReady();
    await _courses.doc(id).update({'color': color});
  }

  @override
  Future<void> editText(String course, String note, String text) async {
    if (text.length > 50000) {
      throw Exception('Not en fazla 50.000 karakter olabilir.');
    }
    await CoupleService.ensureReady();
    final ref = _courses.doc(course).collection('entries').doc(note);
    await FirebaseFirestore.instance.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) throw Exception('Not bulunamadı.');
      final data =
          jsonDecode(_open(snapshot.data()!['cipher'] as String))
              as Map<String, dynamic>;
      data['text'] = text;
      final cipher = _seal(jsonEncode(data));
      if (utf8.encode(cipher).length > 1000000) {
        throw Exception('Not çok büyük. Metni biraz kısalt.');
      }
      transaction.update(ref, {'cipher': cipher});
    });
  }

  @override
  Future<void> removeCourse(String course) async {
    await CoupleService.ensureReady();
    // Paginate so a large course never exceeds a Firestore batch limit.
    final ref = _courses.doc(course);
    await ref.update({'deleting': true});
    // Mark the parent first: no new direct children can race this deletion.
    final children = await _courses.where('parent', isEqualTo: course).get();
    for (final child in children.docs) {
      await removeCourse(child.id);
    }
    while (true) {
      final entries = await ref.collection('entries').limit(100).get();
      if (entries.docs.isEmpty) break;
      final batch = FirebaseFirestore.instance.batch();
      for (final entry in entries.docs) {
        await _deleteCourseVideoChunks(entry.reference);
        batch.delete(entry.reference);
      }
      await batch.commit();
    }
    await ref.delete();
  }
}

/// Suresi uzatilmis dosyanin parcalarini sunucu, kayit once 'deleting'
/// isaretlenmeden sildirmez.
Future<void> markCourseEntryDeleting(
  DocumentReference<Map<String, dynamic>> entry,
) async {
  if ((await entry.get()).data()?['keepDays'] != null) {
    await entry.update({'deleting': true});
  }
}

Future<void> _deleteCourseVideoChunks(
  DocumentReference<Map<String, dynamic>> entry,
) async {
  final chunks = await entry.collection('chunks').get();
  if (chunks.docs.isEmpty) return;
  await markCourseEntryDeleting(entry);
  final batch = FirebaseFirestore.instance.batch();
  for (final chunk in chunks.docs) {
    batch.delete(chunk.reference);
  }
  await batch.commit();
}

Uint8List _personalBackup(Map<String, dynamic> input) {
  final data = input['data'] as Map<String, dynamic>;
  final photos = <String, String>{};
  var size = 0;
  for (final folder in data.values) {
    for (final note in ((folder as Map)['notes'] as List?) ?? []) {
      final image = (note as Map)['image'];
      if (image is! String || photos.containsKey(image)) continue;
      if (!RegExp(r'^[a-f0-9-]{36}$').hasMatch(image)) {
        throw Exception('Yedekte geçersiz görsel kaydı var.');
      }
      final file = File('${input['directory']}/$image.jpg');
      if (!file.existsSync()) {
        throw Exception(
          'Bir notun görseli bulunamadı; eksiksiz yedek oluşturulamadı.',
        );
      }
      size += file.lengthSync();
      if (size > 50 * 1024 * 1024) {
        throw Exception(
          'Görseller toplamda 50 MB sınırını aştı. Yedek çok büyük.',
        );
      }
      photos[image] = base64Encode(file.readAsBytesSync());
    }
  }
  return Uint8List.fromList(
    utf8.encode(
      jsonEncode({
        'format': 'neural-personal-courses',
        'version': 1,
        'exportedAt': DateTime.now().toIso8601String(),
        'folders': data,
        'images': photos,
      }),
    ),
  );
}
