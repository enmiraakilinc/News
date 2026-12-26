// İndirilen ortak ders klasörlerinin cihazdaki şifreli kopyası.
//
// Notlar sunucudaki şifreli metinle, belge parçaları da IV + şifreli veri
// olarak saklanır; diske açık içerik yazılmaz.
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class CourseOffline {
  final Directory root;
  CourseOffline(this.root);

  static Future<Directory> _base() async => Directory(
    '${(await getApplicationSupportDirectory()).path}/course_offline',
  );

  /// Eklenti yoksa (test ortamı) veya depolama açılamazsa null döner.
  static Future<CourseOffline?> open(String coupleId) async {
    try {
      final scope = sha256.convert(utf8.encode(coupleId)).toString();
      return CourseOffline(Directory('${(await _base()).path}/$scope'));
    } catch (_) {
      return null;
    }
  }

  /// Eşleşme kaldırılınca tüm kopyalar silinir.
  static Future<void> clearAll() async {
    try {
      final base = await _base();
      if (await base.exists()) await base.delete(recursive: true);
    } catch (error) {
      debugPrint('Offline course cleanup failed: $error');
    }
  }

  static final _safe = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  Directory _dir(String id) {
    if (!_safe.hasMatch(id)) throw const FormatException('Geçersiz kayıt.');
    return Directory('${root.path}/$id');
  }

  File _chunk(String folder, String note, int index) {
    if (!_safe.hasMatch(note)) throw const FormatException('Geçersiz kayıt.');
    return File('${_dir(folder).path}/$note.$index');
  }

  Future<Map<String, dynamic>?> read(String folder) async {
    try {
      final file = File('${_dir(folder).path}/index.json');
      return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> all() async {
    if (!await root.exists()) return [];
    final result = <Map<String, dynamic>>[];
    await for (final entry in root.list()) {
      if (entry is! Directory) continue;
      final index = await read(entry.uri.pathSegments.lastWhere(
        (part) => part.isNotEmpty,
      ));
      if (index != null) result.add(index);
    }
    return result;
  }

  /// Klasörün ve altındaki konu klasörlerinin kimlikleri.
  Future<Set<String>> tree(String folder) async {
    final rows = await all();
    final ids = <String>{folder};
    var changed = true;
    while (changed) {
      changed = false;
      for (final row in rows) {
        if (ids.contains(row['parent']) && ids.add(row['id'] as String)) {
          changed = true;
        }
      }
    }
    return ids;
  }

  /// Klasör dizinini yazar; listeden çıkan notların dosyalarını siler.
  Future<void> save(Map<String, dynamic> index) async {
    final folder = index['id'] as String;
    final directory = await _dir(folder).create(recursive: true);
    final keep = {for (final row in index['rows'] as List) (row as Map)['id']};
    await for (final entry in directory.list()) {
      if (entry is! File) continue;
      final name = entry.uri.pathSegments.last;
      if (name.startsWith('index.')) continue;
      if (!keep.contains(name.split('.').first)) await entry.delete();
    }
    final temp = File('${directory.path}/index.tmp');
    await temp.writeAsString(jsonEncode(index), flush: true);
    await temp.rename('${directory.path}/index.json');
  }

  Future<bool> hasChunk(String folder, String note, int index) =>
      _chunk(folder, note, index).exists();

  Future<void> writeChunk(
    String folder,
    String note,
    int index,
    Uint8List iv,
    Uint8List bytes,
  ) async {
    await _dir(folder).create(recursive: true);
    final target = _chunk(folder, note, index);
    final temp = File('${target.path}.tmp');
    await temp.writeAsBytes([...iv, ...bytes], flush: true);
    await temp.rename(target.path);
  }

  /// Tüm parçalar indirilmişse IV ve veri olarak verir; eksikse null.
  Future<List<(Uint8List, Uint8List)>?> chunks(
    String folder,
    String note,
    int count,
  ) async {
    final result = <(Uint8List, Uint8List)>[];
    for (var i = 0; i < count; i++) {
      final file = _chunk(folder, note, i);
      if (!await file.exists()) return null;
      final data = await file.readAsBytes();
      if (data.length <= 16) return null;
      result.add((data.sublist(0, 16), data.sublist(16)));
    }
    return count > 0 ? result : null;
  }

  Future<void> remove(String folder) async {
    for (final id in await tree(folder)) {
      final directory = _dir(id);
      if (await directory.exists()) await directory.delete(recursive: true);
    }
  }

  /// Bayt olarak kapladığı yer (konu klasörleri dahil).
  Future<int> size(String folder) async {
    var total = 0;
    for (final id in await tree(folder)) {
      final directory = _dir(id);
      if (!await directory.exists()) continue;
      await for (final entry in directory.list()) {
        if (entry is File) total += await entry.length();
      }
    }
    return total;
  }

  /// Süresi dolan dosyaları cihazdan siler.
  Future<void> purgeExpired([DateTime? now]) async {
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    for (final index in await all()) {
      for (final row in index['rows'] as List) {
        final expires = (row as Map)['expires'];
        if (expires is! int || expires > at) continue;
        for (var i = 0; i < ((row['chunks'] as int?) ?? 0); i++) {
          final file = _chunk(index['id'] as String, row['id'] as String, i);
          if (await file.exists()) await file.delete();
        }
      }
    }
  }
}

String courseSizeLabel(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).ceil()} KB'
    : '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
