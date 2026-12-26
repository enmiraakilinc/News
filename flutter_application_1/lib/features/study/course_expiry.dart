// Süresi dolacak ders dosyaları için 1 gün önce yerel bildirim.
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import '../../core/notifications/notif_prefs.dart';
import '../../core/notifications/notification_permission.dart';
import 'course_repository.dart';

const kCourseExpiryEnabledKey = 'course_expiry_notifications';
const _registryKey = 'course_expiry_registry';

/// Dosyanın silineceği an; süresiz dosyalar ve yazılar için null.
DateTime? courseExpiresAt(LessonNote note, {required bool shared}) {
  if (!courseFileKinds.contains(note.kind) || note.keepDays == 0) return null;
  if (note.kind == 'document' && !shared) return null;
  return note.created.add(Duration(days: note.keepDays == 30 ? 30 : 7));
}

/// Her not için sabit ve diğer bildirimlerle çakışmayan kimlik.
int courseExpiryId(String noteId) {
  final b = sha256.convert(utf8.encode(noteId)).bytes;
  return 0x40000000 | ((b[0] & 0x3f) << 24) | (b[1] << 16) | (b[2] << 8) | b[3];
}

class CourseExpiry {
  /// Testlerde değiştirilir.
  static Future<void> Function(int id, DateTime at) schedule = _schedule;
  static Future<void> Function(int id) unschedule = (id) =>
      FlutterLocalNotificationsPlugin().cancel(id);

  static Future<void> _queue = Future.value();

  /// Kayıtlar sırayla işlenir; hata ders ekranını etkilemez.
  static Future<void> _run(Future<void> Function() job) =>
      _queue = _queue.then((_) => job()).catchError((Object error) {
        debugPrint('Course expiry reminder failed: $error');
      });

  static Map<String, dynamic> _read(SharedPreferences prefs) {
    try {
      return jsonDecode(prefs.getString(_registryKey) ?? '{}')
          as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  static Future<void> _plan(String id, int expiresAt) async {
    final at = DateTime.fromMillisecondsSinceEpoch(
      expiresAt,
    ).subtract(const Duration(days: 1));
    if (at.isAfter(DateTime.now())) await schedule(courseExpiryId(id), at);
  }

  /// [complete] true ise klasörün tüm notları verilmiştir: listede olmayanların
  /// hatırlatıcısı kaldırılır.
  static Future<void> sync(
    String folder,
    List<LessonNote> notes, {
    required bool shared,
    bool complete = true,
  }) => _run(() async {
    final prefs = await SharedPreferences.getInstance();
    final registry = _read(prefs);
    final enabled = prefs.getBool(kCourseExpiryEnabledKey) ?? false;
    final now = DateTime.now().millisecondsSinceEpoch;
    final present = <String>{};
    for (final note in notes) {
      // Yükleme sürerken kayıt geçicidir.
      if (shared && note.videoChunks == 0) continue;
      final expires = courseExpiresAt(
        note,
        shared: shared,
      )?.millisecondsSinceEpoch;
      if (expires == null || expires <= now) continue;
      present.add(note.id);
      if ((registry[note.id] as Map?)?['at'] == expires) continue;
      registry[note.id] = {'f': folder, 'at': expires};
      if (enabled) await _plan(note.id, expires);
    }
    for (final id in registry.keys.toList()) {
      final row = registry[id] as Map;
      final gone = complete && row['f'] == folder && !present.contains(id);
      if (gone) await unschedule(courseExpiryId(id));
      if (gone || (row['at'] as int) <= now) registry.remove(id);
    }
    await prefs.setString(_registryKey, jsonEncode(registry));
  });

  static Future<void> _forget(bool Function(String id, Map row) test) =>
      _run(() async {
        final prefs = await SharedPreferences.getInstance();
        final registry = _read(prefs);
        for (final id in registry.keys.toList()) {
          if (!test(id, registry[id] as Map)) continue;
          await unschedule(courseExpiryId(id));
          registry.remove(id);
        }
        await prefs.setString(_registryKey, jsonEncode(registry));
      });

  static Future<void> cancel(String noteId) =>
      _forget((id, _) => id == noteId);
  static Future<void> cancelFolders(Set<String> folders) =>
      _forget((_, row) => folders.contains(row['f']));
  static Future<void> clear() => _forget((_, _) => true);

  static Future<void> setEnabled(bool value) => _run(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kCourseExpiryEnabledKey, value);
    for (final entry in _read(prefs).entries) {
      if (value) {
        await _plan(entry.key, (entry.value as Map)['at'] as int);
      } else {
        await unschedule(courseExpiryId(entry.key));
      }
    }
  });

  static Future<void> _schedule(int id, DateTime at) async {
    final utc = at.toUtc();
    // Yazı her modda masumdur: ders veya dosya adı bildirimde görünmez.
    await FlutterLocalNotificationsPlugin().zonedSchedule(
      id,
      'Neural Haber',
      kNotifUpdates.defaultText,
      tz.TZDateTime.utc(
        utc.year,
        utc.month,
        utc.day,
        utc.hour,
        utc.minute,
        utc.second,
      ),
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'course_expiry',
          'Hatırlatmalar',
          icon: '@drawable/ic_stat_neural',
          visibility: NotificationVisibility.secret,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }
}

class CourseExpirySwitch extends StatefulWidget {
  const CourseExpirySwitch({super.key});
  @override
  State<CourseExpirySwitch> createState() => _CourseExpirySwitchState();
}

class _CourseExpirySwitchState extends State<CourseExpirySwitch> {
  bool? _enabled;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) {
        setState(
          () => _enabled = prefs.getBool(kCourseExpiryEnabledKey) ?? false,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    key: const Key('course-expiry-switch'),
    title: const Text('Ders dosyası hatırlatması'),
    subtitle: const Text(
      'Video, ses veya belge silinmeden 1 gün önce bildirim gelir. '
      'Bildirimde ders adı yazmaz.',
    ),
    value: _enabled ?? false,
    onChanged: _enabled == null || _busy
        ? null
        : (value) async {
            setState(() => _busy = true);
            try {
              if (value && !await ensureNotificationPermission(context)) return;
              await CourseExpiry.setEnabled(value);
              if (mounted) setState(() => _enabled = value);
            } finally {
              if (mounted) setState(() => _busy = false);
            }
          },
  );
}
