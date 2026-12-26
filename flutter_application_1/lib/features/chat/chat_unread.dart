// Okunmamış mesaj sayısını tutar.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat_service.dart';
import '../pair/couple_service.dart';
import '../pair/badge_service.dart';

/// Mesaj "goruldu" sayilabilir mi? Yalnizca sohbet sayfasi en ustteyse
/// (ustunde tarayici, baglanti, profil gibi bir sayfa yoksa), sayfa gizli
/// degilse ve uygulama on plandaysa. Aksi halde gelen mesaj okunmamis kalir;
/// sohbete donulunce sayfa yeniden cizilir ve o zaman isaretlenir.
/// Build icinde cagrilmasi, sayfa yeniden en uste gelince yeniden cizimi saglar.
bool chatVisibleForReading(BuildContext context) {
  final lifecycle = WidgetsBinding.instance.lifecycleState;
  return (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
      ModalRoute.isCurrentOf(context) != false &&
      TickerMode.valuesOf(context).enabled;
}

/// The conversation currently on screen. Cleared when the app leaves the foreground
/// so a background message can still notify.
class ActiveConversation {
  static String? sourceKey;
  static final liveRefresh = ValueNotifier<int>(0);
  static Timer? _beat;

  static void noteIncomingMessage() {
    liveRefresh.value = liveRefresh.value + 1;
  }

  static Future<void> set(String? key) async {
    sourceKey = key;
    if (key == null) {
      _beat?.cancel();
      _beat = null;
    }
    final prefs = await SharedPreferences.getInstance();
    if (key == null) {
      await prefs.remove('active_chat_source');
      await prefs.remove('active_chat_at');
    } else {
      await prefs.setString('active_chat_source', key);
      await prefs.setInt(
        'active_chat_at',
        DateTime.now().millisecondsSinceEpoch,
      );
      _beat ??= Timer.periodic(const Duration(seconds: 8), (_) {
        final current = sourceKey;
        if (current != null) unawaited(set(current));
      });
    }
  }

  static bool matches(String? chatId) {
    final active = sourceKey;
    if (active == null || chatId == null || chatId.isEmpty) return false;
    return active == chatId ||
        active == 'chat/$chatId' ||
        active == 'couple/$chatId';
  }
}

/// Sabitlenen ve gizlenen sohbetler; yalnizca bu telefonda, hesap basina
/// tutulur. Gizli kimlikler virgullu tek metindir, Android bildirim servisi de
/// ayni anahtari okur.
class ChatFlags {
  static final changes = ValueNotifier<int>(0);
  static Set<String> pinned = {};
  static Set<String> hidden = {};
  static String? codeHash;
  static String _uid = '';

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    // Oturum henuz yuklenmediyse son hesap: gizli sohbet bir an bile gorunmesin.
    _uid = CoupleService.uid ?? prefs.getString('my_uid') ?? '';
    Set<String> ids(String key) =>
        (prefs.getString(key) ?? '').split(',').where((id) => id != '').toSet();
    pinned = ids('chat_pinned_ids_$_uid');
    hidden = ids('chat_hidden_ids_$_uid');
    codeHash = prefs.getString('chat_hidden_code_$_uid');
    changes.value++;
  }

  static Future<void> setCode(String hash) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('chat_hidden_code_$_uid', hash);
    codeHash = hash;
  }

  static Future<void> togglePinned(String id) =>
      _toggle(pinned, 'chat_pinned_ids_$_uid', id);

  static Future<void> toggleHidden(String id) =>
      _toggle(hidden, 'chat_hidden_ids_$_uid', id);

  static Future<void> _toggle(Set<String> set, String key, String id) async {
    if (!set.remove(id)) set.add(id);
    changes.value++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, set.join(','));
  }
}

int unreadMessageCount(
  Iterable<ChatMessage> messages, {
  String? userId,
  String? chatId,
}) {
  final uid = userId ?? CoupleService.uid;
  if (uid == null) return 0;
  return messages
      .where(
        (message) =>
            message.sender != uid &&
            message.unlocked &&
            !message.readBy.contains(uid) &&
            message.readAt[uid] == null &&
            (chatId == null || !ChatReadMemory.contains(chatId, message.id)),
      )
      .length;
}

int? unreadDividerIndex(List<ChatMessage> messages, {String? userId}) {
  final uid = userId ?? CoupleService.uid;
  if (uid == null) return null;
  var oldestUnread = -1;
  for (var index = 0; index < messages.length; index++) {
    final message = messages[index];
    if (message.sender != uid &&
        message.unlocked &&
        !message.readBy.contains(uid) &&
        message.readAt[uid] == null) {
      oldestUnread = index;
    }
  }
  return oldestUnread < 0 ? null : oldestUnread + 1;
}

class ChatTotalBadge extends StatefulWidget {
  final int baseCount;
  const ChatTotalBadge({super.key, this.baseCount = 0});
  @override
  State<ChatTotalBadge> createState() => _ChatTotalBadgeState();
}

class _ChatTotalBadgeState extends State<ChatTotalBadge> {
  StreamSubscription<List<Conversation>>? _chats;
  final _subscriptions = <String, StreamSubscription<List<ChatMessage>>>{};
  final _latest = <String, List<ChatMessage>>{};
  final _counts = <String, int>{};

  void _recount() {
    for (final entry in _latest.entries) {
      _counts[entry.key] = unreadMessageCount(entry.value, chatId: entry.key);
    }
    if (mounted) setState(() {});
  }

  // Gizli liste okunmadan sayi gosterilmez.
  bool _flagsReady = false;

  @override
  void initState() {
    super.initState();
    ChatFlags.changes.addListener(_recount);
    unawaited(
      ChatFlags.load().then((_) {
        _flagsReady = true;
        if (mounted) setState(() {});
      }),
    );
    ChatReadMemory.seen.addListener(_recount);
    unawaited(ChatReadMemory.ensure());
    _chats = ChatService.conversations().listen((chats) {
      final ids = chats.map((chat) => chat.id).toSet();
      for (final id
          in _subscriptions.keys.where((id) => !ids.contains(id)).toList()) {
        _subscriptions.remove(id)?.cancel();
        _counts.remove(id);
        _latest.remove(id);
      }
      for (final id in ids) {
        _subscriptions.putIfAbsent(
          id,
          () => ChatService.messages(id).listen((messages) {
            _latest[id] = messages;
            _recount();
          }, onError: (Object _) {}),
        );
      }
      if (mounted) setState(() {});
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    ChatReadMemory.seen.removeListener(_recount);
    ChatFlags.changes.removeListener(_recount);
    _chats?.cancel();
    for (final sub in _subscriptions.values) {
      sub.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => YeniRozet(
    widget.baseCount +
        _counts.entries
            .where((e) => _flagsReady && !ChatFlags.hidden.contains(e.key))
            .fold<int>(0, (total, e) => total + e.value),
  );
}

class ChatUnreadBadge extends StatefulWidget {
  final String chatId;
  const ChatUnreadBadge({super.key, required this.chatId});
  @override
  State<ChatUnreadBadge> createState() => _ChatUnreadBadgeState();
}

class _ChatUnreadBadgeState extends State<ChatUnreadBadge> {
  late Stream<List<ChatMessage>> _stream = ChatService.messages(widget.chatId);
  @override
  void initState() {
    super.initState();
    unawaited(ChatReadMemory.ensure());
  }

  @override
  void didUpdateWidget(covariant ChatUnreadBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chatId != widget.chatId) {
      _stream = ChatService.messages(widget.chatId);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: ChatReadMemory.seen,
    builder: (_, _, _) => StreamBuilder<List<ChatMessage>>(
      stream: _stream,
      builder: (_, snapshot) => YeniRozet(
        unreadMessageCount(
          snapshot.data ?? const <ChatMessage>[],
          chatId: widget.chatId,
        ),
      ),
    ),
  );
}
