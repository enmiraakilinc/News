// Mesaj gönderme, okuma ve birebir sohbeti silmeyi yapar.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../pair/couple_service.dart';
import '../../core/utils/open_stream.dart';
import 'chat_offline_cache.dart';
import 'pinned_messages.dart';
import '../../core/utils/refresh_stream.dart';
import '../media/chat_media.dart';
import '../../core/data/oracle_client.dart';
import '../../core/utils/random_id.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import '../../core/data/neural_endpoint.dart';

class ChatProfile {
  final String name;
  final String emoji;
  final Uint8List? photo;
  ChatProfile({required this.name, this.emoji = '👤', this.photo});
  factory ChatProfile.fromData(Map<String, dynamic> data) {
    // Yönetim gizlediyse fotoğraf ve emoji hiç gösterilmez.
    final hidden = data['photoHidden'] == true;
    Uint8List? photo;
    final encoded = hidden ? null : data['photo'];
    if (encoded is String && encoded.length <= 32768 && encoded.isNotEmpty) {
      try {
        photo = base64Decode(encoded);
      } catch (_) {}
    }
    return ChatProfile(
      name: data['name'] as String? ?? '',
      emoji: hidden ? '👤' : data['emoji'] as String? ?? '👤',
      photo: photo,
    );
  }
}

class Conversation {
  final String id;
  final bool group;
  final String title;
  final List<String> members;
  final Map<String, String> names;
  final DateTime? updatedAt;
  Conversation({
    required this.id,
    required this.group,
    required this.title,
    required this.members,
    required this.names,
    this.updatedAt,
  });
  String get displayTitle => group
      ? title
      : names.entries
                .where((e) => e.key != CoupleService.uid)
                .map((e) => e.value)
                .firstOrNull ??
            'Sohbet';
}

class ChatMessage {
  final String id;
  final Map<String, String> reactions;
  final bool edited;
  final String sender;
  final String text;
  final DateTime sentAt;
  final DateTime openAt;
  final String? replyTo;
  final List<String> readBy;
  final bool scheduled;
  final bool pending;
  final Map<String, DateTime> readAt;
  final Map<String, DateTime> deliveredAt;
  ChatMessage({
    required this.id,
    this.reactions = const {},
    this.edited = false,
    required this.sender,
    required this.text,
    required this.sentAt,
    required this.openAt,
    required this.readBy,
    this.replyTo,
    this.scheduled = true,
    this.pending = false,
    this.readAt = const {},
    this.deliveredAt = const {},
  });
  bool get mine => sender == CoupleService.uid;
  bool get unlocked => !scheduled || !openAt.isAfter(DateTime.now());
}

class ChatReadMemory {
  static final seen = ValueNotifier<int>(0);
  static final ids = <String>{};
  static var _loaded = false;

  static Future<void> ensure() async {
    if (_loaded) return;
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();
    ids.addAll(prefs.getStringList('chat_read_ids') ?? const []);
    seen.value++;
  }

  static Future<void> mark(String chatId, String messageId) async {
    await ensure();
    if (!ids.add('$chatId/$messageId')) return;
    while (ids.length > 300) {
      ids.remove(ids.first);
    }
    seen.value++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('chat_read_ids', ids.toList());
  }

  static bool contains(String chatId, String messageId) =>
      ids.contains('$chatId/$messageId');
}

class ChatService {
  static bool get _primarySource => neuralPostgresPrimary;
  static final Map<String, Future<void>> _inflightSends = {};
  static final Map<String, DateTime> _recentSendAt = {};
  static Future<void> setTyping(String id, bool typing) async {
    await CoupleService.ensureReady();
    await _db.collection('chats').doc(id).collection('typing').doc(_uid).set({
      'typing': typing,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> edit(String id, String messageId, String text) async {
    await _db
        .collection('chats')
        .doc(id)
        .collection('messages')
        .doc(messageId)
        .update({'text': text, 'editedAt': FieldValue.serverTimestamp()});
  }

  static List<String> _pinIds(Map<String, dynamic>? chat) =>
      (chat?['pins'] as List?)?.whereType<String>().toList() ?? const [];

  static Stream<List<String>> pins(String id) => _ready(
    () => _db
        .collection('chats')
        .doc(id)
        .snapshots()
        .map((doc) => _pinIds(doc.data())),
  );

  /// Sabit mesajin yazisi; silinmis, benden gizli veya kilitliyse null.
  static Future<String?> pinnedText(String id, String messageId) async {
    final data = (await _db
            .collection('chats')
            .doc(id)
            .collection('messages')
            .doc(messageId)
            .get())
        .data();
    if (data == null) return null;
    final hidden = data['hiddenFor'];
    if (hidden is List && hidden.contains(_uid)) return null;
    final open = data['openAt'];
    if (data['scheduled'] != false &&
        open is Timestamp &&
        open.toDate().isAfter(DateTime.now())) {
      return null;
    }
    return data['text'] as String?;
  }

  /// Sabitler veya kaldirir. Silinmis mesajlarin sabitleri de temizlenir.
  static Future<void> togglePin(String id, String messageId) async {
    await CoupleService.ensureReady();
    final chat = _db.collection('chats').doc(id);
    await _db.runTransaction((tx) async {
      final alive = <String>[];
      for (final pin in _pinIds((await tx.get(chat)).data())) {
        if ((await tx.get(chat.collection('messages').doc(pin))).exists) {
          alive.add(pin);
        }
      }
      tx.update(chat, {'pins': nextPins(alive, messageId)});
    });
  }

  static Future<void> react(
    String id,
    String messageId,
    String emoji,
    String? current,
  ) async {
    await _db
        .collection('chats')
        .doc(id)
        .collection('messages')
        .doc(messageId)
        .update({
          'reactions.$_uid': current == emoji ? FieldValue.delete() : emoji,
        });
  }

  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static String get _uid {
    final uid = CoupleService.uid;
    if (uid == null) {
      throw StateError('Sohbet için hesap oturumu hazır değil. Tekrar dene.');
    }
    return uid;
  }

  /// Ilk sunucu yanitindan once eski disk kopyasi gosterilmez. Ama bir kez
  /// sunucudan veri geldiyse, akis yeniden baglanirken gelen guncellemeler ve
  /// bekleyen kendi yazmalarimiz da gecer; yoksa mesaj ancak sohbetten cikip
  /// girince gorunuyordu.
  static bool Function(QuerySnapshot<Map<String, dynamic>>) _liveOrLocal() {
    var seenServer = false;
    return (snapshot) {
      if (!snapshot.metadata.isFromCache) {
        seenServer = true;
        return true;
      }
      return seenServer || snapshot.metadata.hasPendingWrites;
    };
  }

  /// Sunucudan henüz yanıt gelmeden yayınlanan (bekleyen yazmalı) liste eksik
  /// olabilir; telefondaki kopyanın yerine geçmez, üstüne eklenir.
  @visibleForTesting
  static List<T> keepKnown<T>(
    List<T>? known,
    List<T> fresh,
    String Function(T) id, {
    Set<String> hidden = const {},
  }) {
    if (known == null) return fresh;
    final ids = {...fresh.map(id), ...hidden};
    return [...fresh, ...known.where((item) => !ids.contains(id(item)))];
  }

  static Stream<T> _ready<T>(
    Stream<T> Function() source, {
    Future<T?> Function()? cached,
  }) => openStreamAfter(
    CoupleService.ensureReady,
    source,
    cached: cached,
    message: 'Sohbet yüklenemedi.',
  );

  /// Yerel onbellek hesaba ozeldir; soguk acilista oturum birkac yuz ms
  /// sonra hazir olur. Kisa bekleyip okur, ag beklemez.
  static Future<T?> _cachedSoon<T>(Future<T?> Function() read) async {
    if (CoupleService.uid == null) {
      try {
        await CoupleService.ensureReady().timeout(
          const Duration(milliseconds: 2500),
        );
      } catch (_) {}
    }
    if (CoupleService.uid == null) return null;
    return read();
  }

  static Map<String, DateTime> _timeMap(Object? raw) => {
    if (raw is Map)
      for (final entry in raw.entries)
        if (entry.key is String && entry.value is Timestamp)
          entry.key as String: (entry.value as Timestamp).toDate(),
  };

  static final _delivered = <String>{};
  static final _deliveryWrites = <String>{};
  static void _markDelivered(String chatId, List<ChatMessage> list) {
    final uid = CoupleService.uid;
    if (uid == null) return;
    for (final m in list) {
      if (m.mine ||
          m.pending ||
          !m.unlocked ||
          m.readBy.contains(uid) ||
          m.deliveredAt.containsKey(uid) ||
          m.readAt.containsKey(uid) ||
          _delivered.contains('$chatId/${m.id}') ||
          !_deliveryWrites.add('$chatId/${m.id}')) {
        continue;
      }
      unawaited(_writeDelivered(chatId, m.id, uid));
    }
  }

  static Future<void> _writeDelivered(
    String chatId,
    String messageId,
    String uid,
  ) async {
    final key = '$chatId/$messageId';
    try {
      await _db
          .collection('chats')
          .doc(chatId)
          .collection('messages')
          .doc(messageId)
          .update({'deliveredAt.$uid': FieldValue.serverTimestamp()});
      _delivered.add(key);
    } catch (error, stack) {
      debugPrint('Chat delivered receipt failed ($key): $error\n$stack');
    } finally {
      _deliveryWrites.remove(key);
    }
  }

  static const _deliveryQueueKey = 'chat_push_delivery_queue_v1';
  static const _deliveredPushIdsKey = 'chat_push_delivered_ids_v1';
  static Future<void>? _deliveryQueueFlush;

  /// Stores the time the push reached this device, then tries the authorized
  /// client write. Failed writes remain on-device for the next app/push wake.
  static Future<void> recordPushDelivery({
    required String recipientUid,
    required String chatId,
    required String messageId,
    required DateTime receivedAt,
  }) async {
    if (chatId.isEmpty || messageId.isEmpty || recipientUid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final queue = _readDeliveryQueue(prefs);
      final key = '$chatId/$messageId';
      final completed = prefs.getStringList(_deliveredPushIdsKey) ?? const [];
      if (completed.contains('$recipientUid/$key')) return;
      final existing = queue
          .where((item) => '${item['chatId']}/${item['messageId']}' == key)
          .firstOrNull;
      if (existing == null) {
        queue.add({
          'recipientUid': recipientUid,
          'chatId': chatId,
          'messageId': messageId,
          'receivedAt': receivedAt.toUtc().toIso8601String(),
        });
      }
      if (queue.length > 500) queue.removeRange(0, queue.length - 500);
      await prefs.setString(_deliveryQueueKey, jsonEncode(queue));
      await flushPushDeliveryQueue();
    } catch (error, stack) {
      debugPrint('Could not queue push delivery receipt: $error\n$stack');
    }
  }

  static List<Map<String, dynamic>> _readDeliveryQueue(
    SharedPreferences prefs,
  ) {
    try {
      final raw = prefs.getString(_deliveryQueueKey);
      if (raw == null) return [];
      return (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> flushPushDeliveryQueue() {
    final active = _deliveryQueueFlush;
    if (active != null) return active;
    final future = _flushPushDeliveryQueue();
    _deliveryQueueFlush = future;
    return future.whenComplete(() => _deliveryQueueFlush = null);
  }

  static Future<void> _flushPushDeliveryQueue() async {
    try {
      await CoupleService.ensureReady().timeout(const Duration(seconds: 12));
      final uid = CoupleService.uid;
      if (uid == null) return;
      final prefs = await SharedPreferences.getInstance();
      final queue = _readDeliveryQueue(prefs);
      final completed = (prefs.getStringList(_deliveredPushIdsKey) ?? const [])
          .toSet();
      final remaining = <Map<String, dynamic>>[];
      for (final item in queue) {
        if (item['recipientUid'] != uid) continue;
        final chatId = item['chatId'];
        final messageId = item['messageId'];
        final rawTime = item['receivedAt'];
        if (chatId is! String || messageId is! String || rawTime is! String) {
          continue;
        }
        try {
          final receivedAt = DateTime.parse(rawTime).toUtc();
          await _db
              .collection('chats')
              .doc(chatId)
              .collection('messages')
              .doc(messageId)
              .update({'deliveredAt.$uid': Timestamp.fromDate(receivedAt)})
              .timeout(const Duration(seconds: 12));
          final deliveredKey = '$uid/$chatId/$messageId';
          completed.add(deliveredKey);
          _delivered.add('$chatId/$messageId');
        } catch (error, stack) {
          debugPrint('Queued push receipt still pending: $error\n$stack');
          remaining.add(item);
        }
      }
      await prefs.setString(_deliveryQueueKey, jsonEncode(remaining));
      final completedList = completed.toList();
      if (completedList.length > 500) {
        completedList.removeRange(0, completedList.length - 500);
      }
      await prefs.setStringList(_deliveredPushIdsKey, completedList);
      if (remaining.isNotEmpty) await _scheduleDeliveryQueueRetry();
    } catch (error, stack) {
      debugPrint('Push delivery queue flush failed: $error\n$stack');
      await _scheduleDeliveryQueueRetry();
    }
  }

  static Future<void> _scheduleDeliveryQueueRetry() async {
    try {
      await Workmanager().registerOneOffTask(
        'chat-delivery-retry',
        'retry_chat_delivered_pushes',
        initialDelay: const Duration(seconds: 30),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingWorkPolicy.replace,
      );
    } catch (error, stack) {
      debugPrint('Could not schedule push receipt retry: $error\n$stack');
    }
  }

  static Map<String, String> _stringMap(Object? raw) {
    if (raw is! Map) return {};
    return {
      for (final entry in raw.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    };
  }

  static Future<String?> myName({bool cacheOnly = false}) async {
    await CoupleService.ensureReady();
    final doc = await _db
        .collection('chatProfiles')
        .doc(_uid)
        .get(
          cacheOnly
              ? const GetOptions(source: Source.cache)
              : const GetOptions(),
        );
    return doc.data()?['name'] as String?;
  }

  static Stream<ChatProfile?> profileStream(String userId) => _ready(
    () => _db
        .collection('chatProfiles')
        .doc(userId)
        .snapshots()
        .map((doc) => doc.exists ? ChatProfile.fromData(doc.data()!) : null),
  );

  static Future<void> saveAvatar({String? emoji, Uint8List? photo}) async {
    if ((emoji == null) == (photo == null) ||
        (emoji != null && (emoji.isEmpty || utf8.encode(emoji).length > 64)) ||
        (photo != null && (photo.isEmpty || photo.length > 24576))) {
      throw Exception('Profil resmi en fazla 24 KB olabilir.');
    }
    await CoupleService.ensureReady();
    await _db.collection('chatProfiles').doc(_uid).set({
      'name': await myName() ?? 'Kullanıcı',
      'emoji': emoji ?? '',
      'photo': photo == null ? '' : base64Encode(photo),
    }, SetOptions(merge: true));
  }

  static Future<void> saveName(String name) async {
    final clean = name.trim();
    if (clean.isEmpty || clean.length > 40) {
      throw Exception('1–40 karakterlik bir ad yaz.');
    }
    await CoupleService.ensureReady();
    await _db.collection('chatProfiles').doc(_uid).set({
      'name': clean,
    }, SetOptions(merge: true));
  }

  /// The owner is already attached to the generated code; entering it on the
  /// second device creates the shared direct conversation for both people.
  static Future<String> createInvite() async {
    await CoupleService.ensureReady();
    final name = await myName();
    if (name == null) throw Exception('Önce sohbet adını kaydet.');
    final random = Random.secure();
    for (var attempt = 0; attempt < 5; attempt++) {
      final code = List.generate(8, (_) => random.nextInt(10)).join();
      final ref = _db.collection('chatInvites').doc(code);
      final created = await _db.runTransaction((tx) async {
        if ((await tx.get(ref)).exists) return false;
        tx.set(ref, {
          'owner': _uid,
          'name': name,
          'expiresAt': Timestamp.fromDate(
            DateTime.now().add(const Duration(hours: 1)),
          ),
          'usedBy': null,
          'createdAt': FieldValue.serverTimestamp(),
        });
        return true;
      });
      if (created) return code;
    }
    throw Exception('Kod üretilemedi. Tekrar dene.');
  }

  static String directId(String first, String second) {
    final ids = [first, second]..sort();
    return 'direct_${ids.join('_')}';
  }

  static String normalizeInviteCode(String code) =>
      code.replaceAll(RegExp(r'[\s\-]'), '');

  static Future<String> acceptInvite(String code) async {
    code = normalizeInviteCode(code);
    if (!RegExp(r'^\d{8}$').hasMatch(code)) {
      throw Exception('8 haneli davet kodunu gir.');
    }
    await CoupleService.ensureReady().timeout(const Duration(seconds: 12));
    final name = await myName().timeout(const Duration(seconds: 12));
    if (name == null) throw Exception('Önce sohbet adını kaydet.');
    final accepted = await _db
        .runTransaction((tx) async {
          final ref = _db.collection('chatInvites').doc(code.trim());
          final invite = await tx.get(ref);
          final data = invite.data();
          if (data == null) throw Exception('Davet kodu bulunamadı.');
          // Server rules enforce expiry independently of the phone clock.
          final owner = data['owner'] as String;
          if (owner == _uid) {
            throw Exception(
              'Bu senin kodun. Diğer kişi bu kodu girince ikinizde de sohbet açılır.',
            );
          }
          if (data['usedBy'] != null && data['usedBy'] != _uid) {
            throw Exception('Bu kod kullanılmış.');
          }
          final id = directId(owner, _uid);
          final conversation = _db.collection('chats').doc(id);
          final existing = await tx.get(conversation);
          if (!existing.exists) {
            tx.set(conversation, {
              'group': false,
              'title': '',
              'members': [owner, _uid],
              'names': {owner: data['name'], _uid: name},
              'createdBy': _uid,
              'updatedAt': FieldValue.serverTimestamp(),
              'inviteCode': code.trim(),
            });
          }
          if (data['usedBy'] == null) tx.update(ref, {'usedBy': _uid});
          return (id: id, owner: owner, ownerName: data['name'] as String);
        })
        .timeout(const Duration(seconds: 20));
    await ChatOfflineCache.restoreConversation(
      Conversation(
        id: accepted.id,
        group: false,
        title: '',
        members: [accepted.owner, _uid],
        names: {accepted.owner: accepted.ownerName, _uid: name},
        updatedAt: DateTime.now(),
      ),
    );
    return accepted.id;
  }

  static Future<void> deleteDirect(String chatId) async {
    await CoupleService.ensureReady();
    final ref = _db.collection('chats').doc(chatId);
    final doc = await ref.get();
    final data = doc.data();
    if (data == null) {
      await ChatOfflineCache.removeConversation(chatId);
      return;
    }
    final members = List<String>.from(data['members'] ?? const []);
    if (data['group'] == true ||
        members.length != 2 ||
        !members.contains(_uid)) {
      throw Exception('Bu bağlantı bulunamadı.');
    }
    final peer = members.firstWhere((id) => id != _uid);
    while (true) {
      final page = await ref.collection('messages').limit(400).get();
      if (page.docs.isEmpty) break;
      final batch = _db.batch();
      for (final message in page.docs) {
        batch.delete(message.reference);
      }
      await batch.commit();
      if (page.docs.length < 400) break;
    }
    final batch = _db.batch();
    final code = data['inviteCode'];
    if (code is String && code.isNotEmpty) {
      final invite = await _db.collection('chatInvites').doc(code).get();
      if (invite.exists) batch.delete(invite.reference);
    }
    batch.delete(
      _db
          .collection('chatAccounts')
          .doc(_uid)
          .collection('contacts')
          .doc(chatId),
    );
    batch.delete(
      _db
          .collection('chatAccounts')
          .doc(peer)
          .collection('contacts')
          .doc(chatId),
    );
    batch.delete(ref);
    try {
      await batch.commit();
    } on FirebaseException catch (error) {
      if (error.code != 'not-found') rethrow;
    } on OracleApiException catch (error) {
      if (error.status != 404 && error.code != 'not-found') rethrow;
    }
    await ChatOfflineCache.removeConversation(chatId);
  }

  static Stream<List<Conversation>> conversations() {
    if (!_primarySource) {
      return Stream.error(
        StateError('Sohbet listesi için PostgreSQL birincil modu gerekli.'),
      );
    }
    var synced = false;
    return _ready(
      () => _db
          .collection('chats')
          .where('members', arrayContains: _uid)
          .snapshots()
          .where(_liveOrLocal())
          .asyncMap((snapshot) async {
            var result = snapshot.docs
                .map(_conversation)
                .whereType<Conversation>()
                .toList();
            synced = synced || !snapshot.metadata.isFromCache;
            if (!synced) {
              result = keepKnown(
                await ChatOfflineCache.conversations(),
                result,
                (c) => c.id,
                hidden: await ChatOfflineCache.removedConversationIds(),
              );
            }
            result.sort(
              (a, b) => (b.updatedAt ?? DateTime(2000)).compareTo(
                a.updatedAt ?? DateTime(2000),
              ),
            );
            if (!snapshot.metadata.isFromCache) {
              ChatOfflineCache.saveConversations(result);
            }
            return result;
          }),
      // Liste, bu hesabin yalnizca Oracle yanitlarindan yazilan yerel
      // kopyasiyla aninda acilir; sunucu yaniti gelince guncellenir.
      cached: () => _cachedSoon(ChatOfflineCache.conversations),
    );
  }

  static Conversation? _conversation(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    if (data == null || data['title'] is! String || data['members'] is! List) {
      return null;
    }
    final members = (data['members'] as List).whereType<String>().toList();
    if (members.isEmpty) return null;
    final updated = data['updatedAt'];
    return Conversation(
      id: doc.id,
      group: data['group'] == true,
      title: data['title'] as String,
      members: members,
      names: _stringMap(data['names']),
      updatedAt: updated is Timestamp ? updated.toDate() : null,
    );
  }

  static Future<String> createGroup(
    String title,
    Map<String, String> selected,
  ) async {
    await CoupleService.ensureReady();
    final name = await myName();
    if (name == null ||
        title.trim().isEmpty ||
        title.trim().length > 60 ||
        selected.length < 2 ||
        selected.length > 19) {
      throw Exception('Grup adı yaz ve 2–19 kişi seç.');
    }
    final ref = _db.collection('chats').doc();
    await ref.set({
      'group': true,
      'title': title.trim(),
      'members': [_uid, ...selected.keys],
      'names': {_uid: name, ...selected},
      'createdBy': _uid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await ChatOfflineCache.restoreConversation(
      Conversation(
        id: ref.id,
        group: true,
        title: title.trim(),
        members: [_uid, ...selected.keys],
        names: {_uid: name, ...selected},
        updatedAt: DateTime.now(),
      ),
    );
    return ref.id;
  }

  static Stream<List<ChatMessage>> messages(String id, {int limit = 200}) {
    if (!_primarySource) {
      return Stream.error(
        StateError('Mesajlar için PostgreSQL birincil modu gerekli.'),
      );
    }
    // Uygulama kapaliyken silinen mesajlari da yakalamak icin son bilinen
    // liste, ilk sunucu yanitindan once okunmaya baslanir.
    final lastKnown = _cachedSoon(
      () => ChatOfflineCache.messages(id),
    ).catchError((Object _) => null);
    List<ChatMessage>? previous;
    var synced = false;
    return _ready(
      () =>
          refreshStream(
            _db
                .collection('chats')
                .doc(id)
                .collection('messages')
                .orderBy('sentAt', descending: true)
                .limit(limit)
                .snapshots()
                .where(_liveOrLocal()),
            nextRefreshAt: (snapshot) {
              final now = DateTime.now();
              DateTime? next;
              for (final document in snapshot.docs) {
                if (document.data()['scheduled'] == false) continue;
                final date =
                    (document.data()['openAt'] as Timestamp?)?.toDate() ??
                    DateTime.now();
                if (date.isAfter(now) &&
                    (next == null || date.isBefore(next))) {
                  next = date;
                }
              }
              return next;
            },
          ).asyncMap((snapshot) async {
            var result = snapshot.docs
                .where((doc) {
                  final hiddenFor = doc.data()['hiddenFor'];
                  return hiddenFor is! List ||
                      !hiddenFor.whereType<String>().contains(_uid);
                })
                .map((doc) {
                  final data = doc.data();
                  if (data['sender'] is! String || data['text'] is! String) {
                    return null;
                  }
                  final sent = data['sentAt'];
                  final open = data['openAt'];
                  final readBy = data['readBy'];
                  return ChatMessage(
                    id: doc.id,
                    reactions: _stringMap(data['reactions']),
                    edited: data['editedAt'] != null,
                    scheduled: data['scheduled'] != false,
                    pending: doc.metadata.hasPendingWrites && sent == null,
                    sender: data['sender'] as String,
                    text: data['text'] as String,
                    sentAt: sent is Timestamp
                        ? sent.toDate()
                        : open is Timestamp
                        ? open.toDate()
                        : DateTime.now(),
                    openAt: open is Timestamp ? open.toDate() : DateTime.now(),
                    replyTo: data['replyTo'] is String
                        ? data['replyTo'] as String
                        : null,
                    readBy: readBy is List
                        ? readBy.whereType<String>().toList()
                        : const [],
                    readAt: _timeMap(data['readAt']),
                    deliveredAt: _timeMap(data['deliveredAt']),
                  );
                })
                .whereType<ChatMessage>()
                .toList();
            synced = synced || !snapshot.metadata.isFromCache;
            if (!synced) {
              result = keepKnown(
                await lastKnown,
                result,
                (m) => m.id,
                // "Benden sil" ile gizlenenler eski kopyadan geri gelmesin.
                hidden: {
                  for (final doc in snapshot.docs)
                    if (doc.data()['hiddenFor'] case final List hidden
                        when hidden.contains(_uid))
                      doc.id,
                },
              );
            }
            result.sort((a, b) => b.sentAt.compareTo(a.sentAt));
            if (!snapshot.metadata.isFromCache) {
              final before = previous;
              previous = result;
              if (before != null) {
                forgetRemovedMedia(before, result, limit);
              } else {
                unawaited(
                  lastKnown.then((old) {
                    if (old != null) forgetRemovedMedia(old, result, limit);
                  }),
                );
              }
              ChatOfflineCache.saveMessages(id, result);
            }
            _markDelivered(id, result);
            return result;
          }),
      // Son bilinen liste aninda gosterilir; sunucu yaniti gelince yalnizca
      // degisen mesajlar guncellenir (silinenler de o anda kalkar).
      cached: () => lastKnown,
    );
  }

  /// Sunucudan silinen (veya benim icin gizlenen) medya mesajlarinin yerel
  /// kopyalarini aninda kaldirir. Yalnizca son [limit] mesajlik pencereden
  /// tasan eski mesajlar silinmis sayilmaz.
  @visibleForTesting
  static List<String> forgetRemovedMedia(
    List<ChatMessage> before,
    List<ChatMessage> after,
    int limit, {
    Future<void> Function(String id)? forget,
  }) {
    final alive = {for (final m in after) m.id};
    final oldest = after.length >= limit && after.isNotEmpty
        ? after.map((m) => m.sentAt).reduce((a, b) => a.isBefore(b) ? a : b)
        : null;
    final removed = <String>[];
    for (final m in before) {
      if (m.pending ||
          alive.contains(m.id) ||
          !m.text.startsWith(mediaPrefix)) {
        continue;
      }
      if (oldest != null && m.sentAt.isBefore(oldest)) continue;
      final String mediaId;
      try {
        mediaId = ChatMedia.idFrom(m.text);
      } catch (_) {
        continue;
      }
      removed.add(mediaId);
      unawaited((forget ?? ChatMedia.forget)(mediaId));
    }
    return removed;
  }

  static Future<void> send(
    String id,
    String text,
    DateTime? openAt, {
    String? replyTo,
    String? messageId,
  }) async {
    await CoupleService.ensureReady().timeout(const Duration(seconds: 10));
    if (openAt != null) {
      throw StateError('Sohbet mesajları ileri bir tarihe zamanlanamaz.');
    }
    final trimmed = text.trim();
    if (trimmed.isEmpty || text.length > 800000) {
      throw Exception('Mesaj çok uzun.');
    }
    final stableMessageId = messageId ?? randomHex(16);
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(stableMessageId)) {
      throw ArgumentError.value(
        messageId,
        'messageId',
        'Geçersiz mesaj kimliği.',
      );
    }
    final key = '$id/$stableMessageId';
    final inflight = _inflightSends[key];
    if (inflight != null) {
      await inflight;
      return;
    }
    final lastAt = _recentSendAt[key];
    if (lastAt != null) return;
    final future = () async {
      final ref = _db.collection('chats').doc(id);
      final batch = _db.batch();
      batch.set(ref.collection('messages').doc(stableMessageId), {
        'sender': _uid,
        'text': trimmed,
        'sentAt': FieldValue.serverTimestamp(),
        'openAt': openAt == null
            ? FieldValue.serverTimestamp()
            : Timestamp.fromDate(openAt),
        'scheduled': openAt != null,
        'readBy': [_uid],
        'replyTo': replyTo,
      });
      batch.update(ref, {'updatedAt': FieldValue.serverTimestamp()});
      final commit = batch.commit();
      try {
        await commit.timeout(const Duration(seconds: 12));
      } on TimeoutException {
        // Mesaj telefondaki kalici gonderim kuyrugunda duruyor ve baglanti
        // gelince kendiliginden gider; "gonderilemedi" sayilmaz. Balon
        // "Gonderiliyor..." olarak kalir, iletilince isaretlenir.
        unawaited(commit.catchError((Object _) {}));
      }
      _recentSendAt[key] = DateTime.now();
    }();
    _inflightSends[key] = future;
    try {
      await future;
    } finally {
      if (identical(_inflightSends[key], future)) {
        _inflightSends.remove(key);
      }
    }
  }

  static Future<void> recordCallEvent(
    String id,
    String callId,
    String text,
  ) async {
    await CoupleService.ensureReady();
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(callId) ||
        text.trim().isEmpty ||
        text.length > 200) {
      throw ArgumentError('Geçersiz arama bildirimi.');
    }
    final chat = _db.collection('chats').doc(id);
    final message = chat.collection('messages').doc('call_$callId');
    await _db.runTransaction((transaction) async {
      if ((await transaction.get(message)).exists) return;
      transaction.set(message, {
        'sender': _uid,
        'text': text.trim(),
        'sentAt': FieldValue.serverTimestamp(),
        'openAt': FieldValue.serverTimestamp(),
        'scheduled': false,
        'readBy': [_uid],
        'replyTo': null,
      });
      transaction.update(chat, {'updatedAt': FieldValue.serverTimestamp()});
    });
  }

  static Future<void> markRead(String id, ChatMessage message) async {
    if (message.mine || !message.unlocked || message.readBy.contains(_uid)) {
      return;
    }
    await ChatReadMemory.mark(id, message.id);
    await _db
        .collection('chats')
        .doc(id)
        .collection('messages')
        .doc(message.id)
        .update({
          'readBy': FieldValue.arrayUnion([_uid]),
          'readAt.$_uid': FieldValue.serverTimestamp(),
        });
    try {
      await _db.collection('chats').doc(id).update({
        'lastReadAt': {_uid: FieldValue.serverTimestamp()},
      });
    } catch (_) {}
  }

  static Future<void> deleteMessage(String id, String messageId) async {
    final ref = _db
        .collection('chats')
        .doc(id)
        .collection('messages')
        .doc(messageId);
    final text = (await ref.get()).data()?['text'] as String?;
    if (text != null && text.startsWith(mediaPrefix)) {
      await ChatMedia.remove(ChatMedia.idFrom(text), explicitly: true);
    }
    await ref.delete();
  }

  static Future<void> deleteMessageForMe(String id, String messageId) async {
    await _db
        .collection('chats')
        .doc(id)
        .collection('messages')
        .doc(messageId)
        .update({
          'hiddenFor': FieldValue.arrayUnion([_uid]),
        });
  }

  static Future<void> clearMessages(String id) async {
    await CoupleService.ensureReady();
    final messages = _db.collection('chats').doc(id).collection('messages');
    while (true) {
      final snapshot = await messages
          .limit(400)
          .get(const GetOptions(source: Source.server));
      if (snapshot.docs.isEmpty) break;

      // Delete attachment metadata, previews and chunks on the backing store
      // before removing message references. A repeated clear is safe because
      // ChatMedia.remove treats an already-removed attachment as complete.
      final mediaIds = <String>{};
      for (final message in snapshot.docs) {
        final text = message.data()['text'];
        if (text is String && text.startsWith(mediaPrefix)) {
          mediaIds.add(ChatMedia.idFrom(text));
        }
      }
      for (final mediaId in mediaIds) {
        await ChatMedia.remove(mediaId, explicitly: true);
      }

      final batch = _db.batch();
      for (final message in snapshot.docs) {
        batch.delete(message.reference);
      }
      await batch.commit();
    }
    ChatMedia.clearCache();
    // Sunucu (ve canlı akış üzerinden karşı taraf) temizlendi; bu cihazdaki
    // sohbet önbelleği de boşaltılır ki eski mesajlar geri görünmesin.
    ChatOfflineCache.saveMessages(id, const []);
  }
}
