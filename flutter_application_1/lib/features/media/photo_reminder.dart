// Kişinin seçtiği fotoğraf için hatırlatma ve süre uzatma isteği.
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/notifications/notification_permission.dart';
import '../../core/utils/user_errors.dart';
import '../pair/couple_service.dart';
import '../study/course_expiry.dart';
import 'chat_media.dart';
import 'media_expiry_dialog.dart';
import 'media_viewer.dart';

const _registryKey = 'photo_expiry_registry';

int _notificationId(String id) => courseExpiryId('photo:$id');

/// Yalnızca kişinin tek tek seçtiği fotoğraflar kaydedilir; otomatik kurulum yok.
/// Bildirimin yazısı ders hatırlatmasıyla aynıdır, fotoğraftan söz etmez.
class PhotoReminder {
  static Map<String, dynamic> _read(SharedPreferences prefs) {
    try {
      return jsonDecode(prefs.getString(_registryKey) ?? '{}')
          as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  static Future<void> _write(SharedPreferences prefs, Map<String, dynamic> all) =>
      prefs.setString(_registryKey, jsonEncode(all));

  static Future<bool> isSet(String id) async =>
      _read(await SharedPreferences.getInstance()).containsKey(id);

  /// Silinmeye 1 günden az kaldıysa kurulamaz ve false döner.
  static Future<bool> add(String id, String source, DateTime expires) async {
    final at = expires.subtract(const Duration(days: 1));
    if (!at.isAfter(DateTime.now())) return false;
    await CourseExpiry.schedule(_notificationId(id), at);
    final prefs = await SharedPreferences.getInstance();
    final all = _read(prefs);
    all[id] = {'s': source, 'at': expires.millisecondsSinceEpoch};
    await _write(prefs, all);
    return true;
  }

  static Future<void> remove(String id) async {
    await CourseExpiry.unschedule(_notificationId(id));
    final prefs = await SharedPreferences.getInstance();
    await _write(prefs, _read(prefs)..remove(id));
  }

  /// Süresi uzatılan fotoğrafın hatırlatmasını yeni tarihe taşır.
  static Future<void> sync(Map<String, DateTime> dates) async {
    final prefs = await SharedPreferences.getInstance();
    final all = _read(prefs);
    for (final entry in dates.entries) {
      final row = all[entry.key] as Map?;
      if (row == null || row['at'] == entry.value.millisecondsSinceEpoch) {
        continue;
      }
      await CourseExpiry.unschedule(_notificationId(entry.key));
      if (chatMediaUnlimited(entry.value) ||
          !await add(entry.key, row['s'] as String, entry.value)) {
        await remove(entry.key);
      }
    }
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    for (final id in _read(prefs).keys) {
      await CourseExpiry.unschedule(_notificationId(id));
    }
    await prefs.remove(_registryKey);
  }
}

/// Açık fotoğraftaki saat simgesinin penceresi.
Future<void> showPhotoOptions(BuildContext context, String message) async {
  try {
    final id = ChatMedia.idFrom(message);
    final data = await ChatMedia.expiryInfo(id);
    final expires = chatMediaExpiresAt(data);
    final set = await PhotoReminder.isSet(id);
    if (!context.mounted) return;
    if (!expires.isAfter(DateTime.now())) {
      throw Exception('Dosyanın süresi dolmuş.');
    }
    if (chatMediaUnlimited(expires)) {
      throw Exception('Bu dosyanın süresi zaten sınırsız.');
    }
    final mine = data['owner'] == CoupleService.uid;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Süre ve hatırlatma'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'remind'),
            child: ListTile(
              leading: Icon(set ? Icons.alarm_off : Icons.alarm_add),
              title: Text(
                set ? 'Hatırlatmayı kaldır' : '1 gün önce hatırlat',
              ),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'extend'),
            child: ListTile(
              leading: const Icon(Icons.more_time),
              title: Text(mine ? 'Süreyi uzat' : 'Süre uzatma iste'),
            ),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    String? done;
    if (choice == 'remind') {
      if (set) {
        await PhotoReminder.remove(id);
        done = 'Hatırlatma kaldırıldı.';
      } else {
        if (!await ensureNotificationPermission(context)) return;
        final source = data['chatId'] != null
            ? 'chat/${data['chatId']}'
            : 'couple/${data['coupleId']}';
        done = await PhotoReminder.add(id, source, expires)
            ? 'Silinmeden 1 gün önce hatırlatılacak.'
            : 'Silinmesine 1 günden az kaldı, hatırlatma kurulamadı.';
      }
    } else if (mine) {
      await extendChatAttachment(context, message);
    } else {
      final asked = data['extendRequestedFor'];
      if (asked is Timestamp && asked.toDate().isAtSameMomentAs(expires)) {
        done = 'Uzatma isteğin zaten iletildi.';
      } else {
        await FirebaseFirestore.instance.doc('chatMedia/$id').update({
          'extendRequestedFor': Timestamp.fromDate(expires),
        });
        done = 'İsteğin gönderildi. Sohbete girince görecek.';
      }
    }
    if (done != null && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(done)));
    }
  } catch (error) {
    if (context.mounted) {
      showUserError(
        context,
        error,
        fallback: 'İşlem yapılamadı. Yeniden dene.',
      );
    }
  }
}

/// Sohbet açılınca fotoğrafın sahibine gelen uzatma isteklerini gösterir.
class PhotoExtendRequests extends StatefulWidget {
  final String sourceKey;
  const PhotoExtendRequests({super.key, required this.sourceKey});
  @override
  State<PhotoExtendRequests> createState() => _PhotoExtendRequestsState();
}

class _PhotoExtendRequestsState extends State<PhotoExtendRequests> {
  Stream<QuerySnapshot<Map<String, dynamic>>>? _stream;

  @override
  void initState() {
    super.initState();
    final parts = widget.sourceKey.split('/');
    _stream = FirebaseFirestore.instance
        .collection('chatMedia')
        .where(
          parts.first == 'chat' ? 'chatId' : 'coupleId',
          isEqualTo: parts.last,
        )
        .orderBy('createdAt', descending: true)
        .limit(500)
        .snapshots()
        .map((snapshot) {
          PhotoReminder.sync({
            for (final doc in snapshot.docs)
              if (doc.data()['createdAt'] is Timestamp)
                doc.id: chatMediaExpiresAt(doc.data()),
          }).catchError((Object error) {
            debugPrint('Photo reminder sync failed: $error');
          });
          return snapshot;
        });
  }

  Future<void> _view(String id) async {
    try {
      final bytes = await ChatMedia.download(id);
      if (mounted) await showPrivatePhoto(context, bytes);
    } catch (error) {
      if (mounted) showUserError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _stream,
        builder: (context, snapshot) {
          final docs = (snapshot.data?.docs ?? []).where((doc) {
            final d = doc.data();
            final asked = d['extendRequestedFor'];
            if (d['owner'] != CoupleService.uid ||
                asked is! Timestamp ||
                d['createdAt'] is! Timestamp) {
              return false;
            }
            // Süre uzatılınca tarih değişir ve istek kendiliğinden kalkar.
            final expires = chatMediaExpiresAt(d);
            return asked.toDate().isAtSameMomentAs(expires) &&
                expires.isAfter(DateTime.now());
          }).toList();
          if (docs.isEmpty) return const SizedBox.shrink();
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final doc in docs)
                ListTile(
                  dense: true,
                  title: const Text('Fotoğrafın süresini uzatman isteniyor.'),
                  trailing: Wrap(
                    children: [
                      IconButton(
                        tooltip: 'İstenen fotoğrafı gör',
                        onPressed: () => _view(doc.id),
                        icon: const Icon(Icons.visibility_outlined),
                      ),
                      TextButton(
                        onPressed: () => extendChatAttachment(
                          context,
                          '$mediaPrefix${jsonEncode({'id': doc.id})}',
                        ),
                        child: const Text('Süreyi uzat'),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      );
}
