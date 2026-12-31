// Uzun videoyu parçalara böler.
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/services.dart';
import 'chat_media.dart';

class VideoParts {
  static const partBytes = maxChatVideoBytes;
  static const _channel = MethodChannel('app/video_parts');
  static const shrinkFrom = 8 * 1024 * 1024;

  /// Yuksek bit hizli videoyu telefonun kodlayicisiyla yeniden sikistirir.
  /// Olmazsa veya kazanc %10'un altindaysa orijinal doner.
  static Future<XFile> shrink(XFile source) async {
    try {
      final before = await source.length();
      if (before <= shrinkFrom) return source;
      final path = await _channel.invokeMethod<String>('shrink', {
        'path': source.path,
      });
      if (path == null || path == source.path) return source;
      final after = await File(path).length();
      if (after > 0 && after < before * .9) return XFile(path);
      await File(path).delete();
    } catch (_) {}
    return source;
  }

  /// Once kucultur, hala sinirdan buyukse parcalara ayirir.
  static Future<List<XFile>> prepareForSend(XFile source) async {
    final small = await shrink(source);
    var parts = <XFile>[];
    try {
      return parts = await prepare(small);
    } finally {
      if (!parts.any((part) => part.path == small.path)) {
        await cleanup([small], source.path);
      }
    }
  }

  static Future<List<XFile>> prepare(XFile source) async {
    if (await source.length() <= partBytes) return [source];
    final paths = await _channel.invokeListMethod<String>('split', {
      'path': source.path,
      'maxBytes': partBytes,
    });
    if (paths == null || paths.length < 2) {
      throw Exception('Video parçalara ayrılamadı. Yeniden dene.');
    }
    final parts = paths.map(XFile.new).toList();
    try {
      for (final part in parts) {
        final size = await part.length();
        if (part.path == source.path || size == 0 || size > partBytes) {
          throw Exception('Video parçaları hazırlanamadı. Yeniden dene.');
        }
      }
      return parts;
    } catch (_) {
      await cleanup(parts, source.path);
      rethrow;
    }
  }

  static Future<void> cleanup(List<XFile> parts, String originalPath) async {
    for (final part in parts) {
      if (part.path != originalPath) {
        try {
          await File(part.path).delete();
        } catch (_) {}
      }
    }
  }
}
