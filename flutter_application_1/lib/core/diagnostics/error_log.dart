// Uygulamada olusan hatalarin son birkacini telefonda saklar. Hicbir yere
// gonderilmez; Ayarlar > "Son kapanma nedenleri" penceresinde gosterilir.
// Telefon bilgisayara bagli olmadan da bir dugmenin neden calismadigini
// gorebilmek icindir.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ErrorLog {
  static const key = 'error_log_v1';
  static const maxEntries = 10;
  static Future<void> _queue = Future<void>.value();

  /// Flutter ve Dart hatalarini yakalar; mevcut davranisi (konsola yazma)
  /// degistirmez.
  static void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      record(
        details.exception,
        details.stack,
        where: details.context?.toString(),
      );
      if (previous != null) {
        previous(details);
      } else {
        FlutterError.presentError(details);
      }
    };
    final platformPrevious = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      record(error, stack, where: 'async');
      return platformPrevious?.call(error, stack) ?? false;
    };
  }

  static Future<void> record(Object error, StackTrace? stack, {String? where}) {
    final entry = {
      'time': DateTime.now().millisecondsSinceEpoch,
      'error': error.toString().split('\n').first,
      'where': ?where,
      'stack': (stack?.toString() ?? '')
          .split('\n')
          .where((line) => line.trim().isNotEmpty)
          .take(6)
          .join('\n'),
    };
    return _queue = _queue.catchError((Object _) {}).then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final list = prefs.getStringList(key) ?? <String>[];
        list.insert(0, jsonEncode(entry));
        await prefs.setStringList(key, list.take(maxEntries).toList());
      } catch (_) {}
    });
  }

  static Future<List<Map<String, dynamic>>> entries() async {
    final prefs = await SharedPreferences.getInstance();
    final result = <Map<String, dynamic>>[];
    for (final raw in prefs.getStringList(key) ?? const <String>[]) {
      try {
        final value = jsonDecode(raw);
        if (value is Map<String, dynamic>) result.add(value);
      } catch (_) {}
    }
    return result;
  }
}
