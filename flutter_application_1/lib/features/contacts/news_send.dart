// Karsi tarafi haber sayfasina gonderme (izinli).
// Arkadasin uygulamasindaki "hesap makinesine gonder" mantigi bize uyarlandi:
// - Her kisi kendi iznini verir: "Beni haberlere gonderebilir" (kisi ayrintilari).
// - Buton yalnizca karsi taraf bu izni verdiyse gorunur.
// - Basilinca karsi tarafin uygulamasi gizli alandan cikip haber sayfasina doner.
// Izin ve sinyal birebir sohbet kaydinda tutulur; sunucu kurali yalnizca
// sahibinin kendi iznini yazmasina ve izin verilmisse sinyal gonderilmesine izin verir.
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../calls/voice_call.dart';
import '../pair/couple_service.dart';

class NewsSend {
  static const seenKey = 'news_send_seen_ms';

  /// Birebir sohbet kimligi; grup ve cift alani icin null.
  static String? chatIdOf(String sourceKey, {bool group = false}) =>
      !group && sourceKey.startsWith('chat/')
      ? sourceKey.substring('chat/'.length)
      : null;

  static DocumentReference<Map<String, dynamic>> _chat(String chatId) =>
      FirebaseFirestore.instance.collection('chats').doc(chatId);

  /// (benim iznim, karsi tarafin bana verdigi izin)
  static Stream<({bool mine, bool theirs})> permissions(
    String chatId,
    String? peer,
  ) => _chat(chatId).snapshots().map((doc) {
    final allow = doc.data()?['newsSendAllow'];
    final uid = CoupleService.uid;
    return (
      mine: allow is Map && allow[uid] == true,
      theirs: peer != null && allow is Map && allow[peer] == true,
    );
  });

  static Future<void> setAllowed(String chatId, bool allow) async {
    await CoupleService.ensureReady();
    await _chat(chatId).update({'newsSendAllow.${CoupleService.uid}': allow});
  }

  static Future<void> send(String chatId, String peer) async {
    await CoupleService.ensureReady();
    await _chat(
      chatId,
    ).update({'newsSend.$peer': FieldValue.serverTimestamp()});
  }

  /// Gelen sinyalin uygulanip uygulanmayacagi. [seen] en son islenen sinyal
  /// zamanidir; hic yoksa (ilk kurulum) yalnizca son 2 dakikadakiler sayilir,
  /// boylece eski bir sinyal yeni kurulumda kullaniciyi atmaz.
  @visibleForTesting
  static bool shouldTrip({
    required DateTime sentAt,
    required bool allowed,
    required int? seen,
    required DateTime now,
  }) {
    if (!allowed) return false;
    final ms = sentAt.millisecondsSinceEpoch;
    if (seen != null) return ms > seen;
    return now.difference(sentAt) <= const Duration(minutes: 2);
  }

  /// Gizli alan acikken birebir sohbetleri dinler; izinli yeni bir sinyal
  /// gelince [onTrip] cagrilir. Arama surerken arama bitene kadar beklenir.
  /// Donen fonksiyon dinlemeyi kapatir.
  static Future<void> Function() watch(VoidCallback onTrip) {
    Timer? waitForCall;
    final subscription = Stream.fromFuture(CoupleService.ensureReady())
        .asyncExpand(
          (_) => FirebaseFirestore.instance
              .collection('chats')
              .where('members', arrayContains: CoupleService.uid)
              .snapshots(),
        )
        .asyncMap((snapshot) async {
          final uid = CoupleService.uid;
          if (uid == null) return;
          final prefs = await SharedPreferences.getInstance();
          final seen = prefs.getInt(seenKey);
          var latest = seen ?? 0;
          var trip = false;
          for (final doc in snapshot.docs) {
            final data = doc.data();
            if (data['group'] == true) continue;
            final stamp = data['newsSend'];
            final at = stamp is Map ? stamp[uid] : null;
            if (at is! Timestamp) continue;
            final allow = data['newsSendAllow'];
            final sentAt = at.toDate();
            if (shouldTrip(
              sentAt: sentAt,
              allowed: allow is Map && allow[uid] == true,
              seen: seen,
              now: DateTime.now(),
            )) {
              trip = true;
            }
            if (sentAt.millisecondsSinceEpoch > latest) {
              latest = sentAt.millisecondsSinceEpoch;
            }
          }
          if (latest != (seen ?? 0)) await prefs.setInt(seenKey, latest);
          if (!trip) return;
          if (!VoiceCalls.active) return onTrip();
          waitForCall?.cancel();
          waitForCall = Timer.periodic(const Duration(seconds: 1), (timer) {
            if (VoiceCalls.active) return;
            timer.cancel();
            onTrip();
          });
        })
        .listen((_) {}, onError: (Object _) {});
    return () {
      waitForCall?.cancel();
      return subscription.cancel();
    };
  }
}

/// Kisi ayrintilari: kendi iznim (anahtar) ve karsi taraf izin verdiyse buton.
class NewsSendTiles extends StatelessWidget {
  final String chatId;
  final String? peer;
  const NewsSendTiles({super.key, required this.chatId, this.peer});

  void _notice(BuildContext context, String text) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(
    BuildContext context,
  ) => StreamBuilder<({bool mine, bool theirs})>(
    stream: NewsSend.permissions(chatId, peer),
    builder: (context, snapshot) {
      final state = snapshot.data;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            key: const Key('news-send-allow'),
            secondary: const Icon(Icons.newspaper_outlined),
            title: const Text('Beni haberlere gönderebilir'),
            subtitle: const Text(
              'Açıksa bu kişi bir dokunuşla seni haber sayfasına gönderebilir.',
            ),
            value: state?.mine ?? false,
            onChanged: state == null
                ? null
                : (value) async {
                    try {
                      await NewsSend.setAllowed(chatId, value);
                    } catch (_) {
                      if (context.mounted) {
                        _notice(context, 'İzin kaydedilemedi.');
                      }
                    }
                  },
          ),
          if (state?.theirs == true && peer != null)
            ListTile(
              key: const Key('news-send-button'),
              leading: const Icon(Icons.newspaper),
              title: const Text('Haberlere gönder'),
              subtitle: const Text(
                'Karşı tarafın uygulaması haber sayfasına döner.',
              ),
              onTap: () async {
                try {
                  await NewsSend.send(chatId, peer!);
                  if (context.mounted) {
                    _notice(context, 'Haberlere gönderildi.');
                  }
                } catch (_) {
                  if (context.mounted) {
                    _notice(
                      context,
                      'Gönderilemedi. Karşı taraf izni kapatmış olabilir.',
                    );
                  }
                }
              },
            ),
        ],
      );
    },
  );
}
