// Gizli resim kasasinin telefondaki onbellegi.
//
// Sunucudaki sifreli metin (cift gizli kelimesiyle sifreli) oldugu gibi saklanir;
// telefonda acik resim tutulmaz. Kasa acilinca bu kopyalar hemen gosterilir,
// sunucudan tazeleme arka planda yapilir. Cozulmus resimler yalnizca bellekte,
// sinirli sayida tutulur.
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class VaultEntry {
  const VaultEntry({
    required this.id,
    required this.from,
    required this.cipher,
    this.reactions = const {},
  });
  final String id, from, cipher;
  final Map<String, String> reactions;
}

class HiddenVaultCache {
  /// Telefonda saklanan en yeni resim sayisi (ilk sayfalar).
  static const maxEntries = 24;
  static const _maxMemory = 48;

  @visibleForTesting
  static Future<Directory> Function() root = getApplicationSupportDirectory;

  static final _memory = <String, Uint8List>{};

  static String _scope(String uid, String coupleId) =>
      sha256.convert(utf8.encode('$uid/$coupleId')).toString().substring(0, 24);

  static Future<Directory> _dir(String uid, String coupleId) async => Directory(
    '${(await root()).path}/hidden_vault_v1/${_scope(uid, coupleId)}',
  );

  static bool _safeId(String id) =>
      RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id);

  /// Son kaydedilen ilk sayfayi sirasiyla dondurur; yoksa bos liste.
  static Future<List<VaultEntry>> load(String uid, String coupleId) async {
    try {
      final dir = await _dir(uid, coupleId);
      final index = File('${dir.path}/index.json');
      if (!await index.exists()) return const [];
      final rows = jsonDecode(await index.readAsString());
      if (rows is! List) return const [];
      final result = <VaultEntry>[];
      for (final row in rows) {
        if (row is! Map || row['id'] is! String || !_safeId(row['id'])) {
          continue;
        }
        final file = File('${dir.path}/${row['id']}.c');
        if (!await file.exists()) continue;
        result.add(
          VaultEntry(
            id: row['id'] as String,
            from: (row['from'] ?? '').toString(),
            cipher: await file.readAsString(),
            reactions: {
              for (final e in ((row['reactions'] as Map?) ?? const {}).entries)
                e.key.toString(): e.value.toString(),
            },
          ),
        );
      }
      return result;
    } catch (error) {
      debugPrint('Hidden vault cache read failed: $error');
      return const [];
    }
  }

  /// Sunucudan gelen ilk sayfayi saklar; listede olmayan eski kopyalari siler.
  static Future<void> save(
    String uid,
    String coupleId,
    List<VaultEntry> entries,
  ) async {
    try {
      final dir = await _dir(uid, coupleId);
      await dir.create(recursive: true);
      final keep = entries
          .where((e) => _safeId(e.id))
          .take(maxEntries)
          .toList();
      for (final entry in keep) {
        final file = File('${dir.path}/${entry.id}.c');
        if (!await file.exists() ||
            await file.length() != entry.cipher.length) {
          await file.writeAsString(entry.cipher, flush: true);
        }
      }
      await File('${dir.path}/index.json').writeAsString(
        jsonEncode([
          for (final e in keep)
            {'id': e.id, 'from': e.from, 'reactions': e.reactions},
        ]),
        flush: true,
      );
      final ids = {for (final e in keep) '${e.id}.c'};
      await for (final file in dir.list()) {
        final name = file.uri.pathSegments.last;
        if (name.endsWith('.c') && !ids.contains(name)) await file.delete();
      }
    } catch (error) {
      debugPrint('Hidden vault cache write failed: $error');
    }
  }

  /// Silinen resmi telefondan da hemen kaldirir.
  static Future<void> remove(String uid, String coupleId, String id) async {
    _memory.removeWhere((key, _) => key.startsWith('$id:'));
    if (!_safeId(id)) return;
    try {
      final dir = await _dir(uid, coupleId);
      final file = File('${dir.path}/$id.c');
      if (await file.exists()) await file.delete();
      final index = File('${dir.path}/index.json');
      if (await index.exists()) {
        final rows = jsonDecode(await index.readAsString());
        if (rows is List) {
          await index.writeAsString(
            jsonEncode(rows.where((r) => r is Map && r['id'] != id).toList()),
            flush: true,
          );
        }
      }
    } catch (_) {}
  }

  /// Bu cihazdaki tum kasa kopyalarini siler (eslesme kaldirilinca).
  static Future<void> clearAll() async {
    _memory.clear();
    try {
      final dir = Directory('${(await root()).path}/hidden_vault_v1');
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  static String memoryKey(String id, String cipher, String secret) =>
      '$id:${cipher.length}:${cipher.hashCode}:${secret.hashCode}';

  static Uint8List? decoded(String id, String cipher, String secret) =>
      _memory[memoryKey(id, cipher, secret)];

  static void remember(
    String id,
    String cipher,
    String secret,
    Uint8List bytes,
  ) {
    final key = memoryKey(id, cipher, secret);
    _memory.remove(key);
    _memory[key] = bytes;
    while (_memory.length > _maxMemory) {
      _memory.remove(_memory.keys.first);
    }
  }
}
