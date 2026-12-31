// Kişi listesi ve kalıcı kişi silmedir.
import '../chat/delivery_status.dart';
import '../../core/utils/date_format.dart';
import 'contact_names.dart';
import '../chat/search/message_search.dart';
import '../chat/letters_screen.dart';
import '../chat/report_flow.dart';
import '../../core/theme/chat_theme.dart';
import '../media/message_content.dart';

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/chat_service.dart';
import '../chat/chat_widgets.dart';
import '../chat/message_info.dart';
import '../chat/chat_unread.dart';
import '../chat/pinned_messages.dart';
import '../pair/couple_service.dart';
import '../../core/utils/sync_state.dart';
import 'profile_avatar.dart';
import '../location/location_share.dart';
import '../media/chat_media.dart';
import 'contact_details_screen.dart';
import '../../core/utils/user_errors.dart';
import '../account/blocked.dart';
import '../account/admin_only.dart' show adminProbe;
import '../settings/admin_screen.dart' show grantUser;
import '../account/profile_screen.dart';
import '../../core/widgets/above_menu.dart';
import '../../core/utils/search_text.dart';
import '../chat/secret_code.dart';
import 'news_send.dart';

class _UnreadMessagesDivider extends StatelessWidget {
  const _UnreadMessagesDivider();

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('unread-messages-divider'),
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(
          child: Divider(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            'Okunmamış mesajlar',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Divider(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ],
    ),
  );
}

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({
    super.key,
    this.profileLoader,
    this.conversationsLoader,
    this.contactLoader,
  });
  final Future<String?> Function()? profileLoader;
  final Stream<List<Conversation>> Function()? conversationsLoader;
  final Future<void> Function()? contactLoader;
  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen>
    with WidgetsBindingObserver {
  final _query = TextEditingController();
  bool _flagsReady = false;

  Future<void> _loadFlags() async {
    await ChatFlags.load();
    if (mounted) setState(() => _flagsReady = true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Arka plana gecince gizli kod arama kutusunda kalmasin.
    if (state != AppLifecycleState.resumed && _query.text.isNotEmpty) {
      setState(_query.clear);
    }
  }

  bool get _codeTyped =>
      ChatFlags.codeHash != null &&
      secretCodeMatches(_query.text, ChatFlags.codeHash!);

  /// Kod yazilinca yalnizca gizliler; yoksa gizliler disindakiler, sabitler once.
  List<Conversation> _visible() {
    if (_codeTyped) {
      return _conversations
          .where((chat) => ChatFlags.hidden.contains(chat.id))
          .toList();
    }
    final query = searchText(_query.text.trim());
    final shown = _conversations.where(
      (chat) =>
          !ChatFlags.hidden.contains(chat.id) &&
          searchText(
            ContactNames.name(chat.id, chat.displayTitle),
          ).contains(query),
    );
    return [
      ...shown.where((chat) => ChatFlags.pinned.contains(chat.id)),
      ...shown.where((chat) => !ChatFlags.pinned.contains(chat.id)),
    ];
  }

  Future<void> _hide(Conversation chat) async {
    if (ChatFlags.codeHash == null) {
      if (!await changeSecretCode(context) || !mounted) return;
    }
    await ChatFlags.toggleHidden(chat.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Gizlendi. Görmek için arama kutusuna gizli kodunu yaz.'),
      ),
    );
  }

  late Stream<List<Conversation>> _stream;
  late Future<String?> _profile;
  String? _profileName;
  List<Conversation> _conversations = [];

  static const _profileRetryDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
  ];

  static String _nameKey(String uid) => 'chat_profile_name_$uid';

  Future<void> _remember(String uid, String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_nameKey(uid), name);
  }

  Future<String?> _fetchName(String? uid) async {
    final name = await ChatService.myName().timeout(
      const Duration(seconds: 20),
    );
    if (name != null && uid != null) await _remember(uid, name);
    if (mounted && CoupleService.uid == uid && name != null) {
      setState(() => _profileName = name);
    }
    return name;
  }

  Future<String?> _loadProfile() async {
    if (widget.profileLoader != null) return widget.profileLoader!();
    final prefs = await SharedPreferences.getInstance();
    try {
      await CoupleService.ensureReady().timeout(
        Duration(seconds: CoupleService.uid == null ? 25 : 8),
      );
    } catch (_) {
      // Oturum gec geri yukleniyorsa bu cihazin son bilinen adi gosterilir.
      final saved = prefs.getString('my_uid');
      final offline = saved == null ? null : prefs.getString(_nameKey(saved));
      if (offline != null) return offline;
      rethrow;
    }
    final uid = CoupleService.uid;
    final local = uid == null ? null : prefs.getString(_nameKey(uid));
    if (local != null) {
      unawaited(_fetchName(uid).catchError((_) => null));
      return local;
    }
    final cached = await ChatService.myName(
      cacheOnly: true,
    ).catchError((Object _) => null);
    if (cached != null) {
      unawaited(_fetchName(uid).catchError((_) => null));
      return cached;
    }
    for (var attempt = 0; ; attempt++) {
      try {
        return await _fetchName(uid);
      } catch (_) {
        if (attempt >= _profileRetryDelays.length) rethrow;
        await Future<void>.delayed(_profileRetryDelays[attempt]);
        if (!mounted) rethrow;
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _stream = (widget.conversationsLoader ?? ChatService.conversations)();
    _profile = _loadProfile();
    ContactNames.changes.addListener(_contactsChanged);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadFlags());
    if (widget.contactLoader == null) {
      unawaited(adminProbe().then((admin) => _isFounder = admin));
    }
    _refreshContacts();
  }

  void _contactsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _refreshContacts() async {
    try {
      if (widget.contactLoader != null) {
        await widget.contactLoader!();
        return;
      }
      await CoupleService.ensureReady().timeout(const Duration(seconds: 8));
      await ContactNames.load();
    } catch (_) {
      /* Keep the visible list and local contact metadata. */
    }
  }

  @override
  void dispose() {
    ContactNames.changes.removeListener(_contactsChanged);
    WidgetsBinding.instance.removeObserver(this);
    _query.dispose();
    super.dispose();
  }

  Future<String?> _pick(List<(String, IconData, String, String?)> items) =>
      showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final (value, icon, title, subtitle) in items)
                ListTile(
                  leading: Icon(icon),
                  title: Text(title),
                  subtitle: subtitle == null ? null : Text(subtitle),
                  onTap: () => Navigator.pop(sheet, value),
                ),
            ],
          ),
        ),
      );

  /// Yalnızca menüde "Yetkilendir" göstermek için; yetkiyi sunucu denetler.
  bool _isFounder = false;

  String? _peerId(Conversation chat) => chat.group
      ? null
      : chat.members.where((id) => id != CoupleService.uid).firstOrNull;

  Future<void> _chatMenu(Conversation chat) async {
    final hidden = ChatFlags.hidden.contains(chat.id);
    final choice = await _pick([
      if (!hidden)
        (
          'pin',
          Icons.push_pin_outlined,
          ChatFlags.pinned.contains(chat.id) ? 'Sabitlemeyi kaldır' : 'Sabitle',
          null,
        ),
      (
        'hide',
        hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        hidden ? 'Gizlemeyi kaldır' : 'Gizle',
        null,
      ),
      ('rename',Icons.edit_outlined, 'Adını değiştir', null),
      if (_isFounder && _peerId(chat) != null)
        ('grant', Icons.verified_user_outlined, 'Yetkilendir', null),
      if (!chat.group) ('delete', Icons.delete_outline, 'Kişiyi sil', null),
      ('report', Icons.flag_outlined, 'Şikâyet et ve engelle', null),
    ]);
    if (!mounted || choice == null) return;
    if (choice == 'grant') {
      await grantUser(context, _peerId(chat)!);
    } else if (choice == 'delete') {
      await _remove(chat);
    } else if (choice == 'report') {
      await _report(chat);
    } else if (choice == 'pin') {
      await ChatFlags.togglePinned(chat.id);
      if (mounted) setState(() {});
    } else if (choice == 'hide') {
      if (hidden) {
        await ChatFlags.toggleHidden(chat.id);
      } else {
        await _hide(chat);
      }
      if (mounted) setState(() {});
    } else {
      await ContactNames.rename(context, chat.id, chat.displayTitle);
      if (mounted) setState(() {});
    }
  }

  Future<void> _posniMenu() async {
    final choice = await _pick(const [
      ('rename', Icons.edit_outlined, 'Sohbet adını değiştir', null),
      ('delete', Icons.delete_outline, 'Kişiyi sil', null),
    ]);
    if (!mounted || choice == null) return;
    if (choice == 'delete') {
      await _removeId(ContactNames.posniId);
    } else {
      await ContactNames.rename(context, ContactNames.posniId, 'Posni');
    }
    if (mounted) setState(() {});
  }

  /// Profil adi yoksa once ad sorulur; davet kodu ad olmadan calismaz.
  Future<String?> _knownName() async {
    try {
      return _profileName ?? await _profile;
    } catch (_) {
      return null;
    }
  }

  /// Alttaki + menusunun uc secenegi de once profil adi ister.
  Future<void> _add(Future<void> Function() action) async {
    if (await _knownName() == null) {
      if (mounted) await _name();
      if (!mounted || _profileName == null) return;
    }
    if (mounted) await action();
  }

  Future<void> _openProfile() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ProfileScreen()),
    );
    if (mounted) _retry();
  }

  Future<void> _remove(Conversation chat) async {
    if (chat.group) return;
    await _removeId(chat.id);
  }

  /// Engelleme kişiyi iki taraftan siler; yeniden yazmak yeni davet ister.
  Future<void> _report(Conversation chat) async {
    final block = await reportChat(context, chatId: chat.id, group: chat.group);
    if (block && mounted) await _deleteContact(chat.id);
  }

  Future<void> _removeId(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kişiyi silmek istediğine emin misin?'),
        content: Text(
          id == ContactNames.posniId
              ? 'Bu telefondaki bağ kaldırılır. Ortak alanda başka üye varsa '
                    'içerik silinmez.'
              : 'Bu kişi her iki taraftan da silinir. Yeniden konuşmak için yeni bir davet kodu gerekir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _deleteContact(id);
  }

  Future<void> _deleteContact(String id) async {
    // Kişi listeden anında kalkar; sunucu yanıtı (200/204/404) beklenmez.
    if (id != ContactNames.posniId && mounted) {
      setState(() {
        _removed.add(id);
        _conversations.removeWhere((chat) => chat.id == id);
      });
    }
    try {
      if (id == ContactNames.posniId) {
        await CoupleService.severPair();
      } else {
        await ChatService.deleteDirect(id);
      }
    } catch (error) {
      if (id == ContactNames.posniId) {
        // Ortak alan silme/ayrılma sunucu yanıtı olmadan yapılmaz.
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isServerUnreachable(error)
                    ? kServerUnreachable
                    : userError(error),
              ),
            ),
          );
        }
      } else {
        unawaited(
          Future<void>.delayed(const Duration(seconds: 5), () async {
            try {
              await ChatService.deleteDirect(id);
            } catch (_) {}
          }),
        );
      }
    }
    if (mounted) setState(() {});
  }

  final Set<String> _removed = {};

  bool _busy = false;

  void _retry() {
    CoupleService.resetConnection();
    setState(() {
      _profileName = null;
      _stream = (widget.conversationsLoader ?? ChatService.conversations)();
      _profile = _loadProfile();
    });
    // Hesap degismis olabilir.
    unawaited(_loadFlags());
    _refreshContacts();
  }

  Future<String?> _ask(
    String title,
    String hint, {
    bool numeric = false,
    String? initial,
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: numeric ? 8 : 40,
          keyboardType: numeric ? TextInputType.number : TextInputType.text,
          inputFormatters: numeric
              ? [FilteringTextInputFormatter.digitsOnly]
              : [],
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                Navigator.pop(ctx, controller.text.trim());
              }
            },
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    // The dialog's closing animation may still refer to its controller.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    return result;
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await operation();
    } catch (error) {
      if (mounted) {
        showUserError(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _name([String? initial]) async {
    final name = await _ask(
      'Kendi profil adın',
      'Senin adın; kişiye verdiğin kayıt adından ayrıdır',
      initial: initial,
    );
    if (name == null) return;
    await _run(() async {
      await ChatService.saveName(name);
      final uid = CoupleService.uid;
      if (uid != null) await _remember(uid, name);
      if (mounted) {
        setState(() {
          _profileName = name;
          _profile = Future.value(name);
        });
      }
    });
  }

  Future<void> _invite() => _run(() async {
    final code = await ChatService.createInvite();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kişi ekleme kodun'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(
              code,
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                letterSpacing: 4,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Bu kod 1 saat geçerli ve tek kişi için kullanılabilir. Diğer kişi “Kod gir” bölümüne yazınca ikinizde de birebir sohbet açılır. Bu davet yalnızca sohbet içindir; özel alana üyelik vermez. Gizli kelimeni paylaşma.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: code));
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Kopyala'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tamam'),
          ),
        ],
      ),
    );
  });

  Future<void> _join() async {
    final code = await _ask('Davet kodu gir', '8 haneli kod', numeric: true);
    if (code == null) return;
    final alias = await _ask(
      'Kişiyi hangi adla kaydedelim?',
      'Yalnızca senin hesabında görünür',
    );
    if (alias == null) return;
    await _run(() async {
      final id = await ChatService.acceptInvite(code);
      await ContactNames.save(id, alias);
      if (mounted) {
        setState(() {
          _removed.remove(id);
          _stream = (widget.conversationsLoader ?? ChatService.conversations)();
        });
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Kişi eklendi. Sohbetiniz listede görünecek.'),
          ),
        );
      }
    });
  }

  Future<void> _group() async {
    final contacts = <String, String>{};
    // Gruba yalnizca birebir sohbet kisileri eklenir; grup sohbetleri taranmaz.
    for (final chat in _conversations.where(
      (c) => !c.group && !ChatFlags.hidden.contains(c.id),
    )) {
      for (final entry in chat.names.entries) {
        if (entry.key != CoupleService.uid) contacts[entry.key] = entry.value;
      }
    }
    if (contacts.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Grup kurmak için önce en az iki kişi ekle.'),
        ),
      );
      return;
    }
    final title = TextEditingController();
    final selected = <String, String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Yeni grup'),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: title,
                    maxLength: 60,
                    decoration: const InputDecoration(hintText: 'Grup adı'),
                  ),
                  for (final entry in contacts.entries)
                    CheckboxListTile(
                      title: Text(entry.value),
                      value: selected.containsKey(entry.key),
                      onChanged: (value) => update(() {
                        if (value == true) {
                          selected[entry.key] = entry.value;
                        } else {
                          selected.remove(entry.key);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () {
                if (title.text.trim().isNotEmpty && selected.length >= 2) {
                  Navigator.pop(ctx, true);
                }
              },
              child: const Text('Grup kur'),
            ),
          ],
        ),
      ),
    );
    final name = title.text.trim();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    title.dispose();
    if (ok != true) return;
    await _run(() async {
      await ChatService.createGroup(name, selected);
      if (mounted) {
        setState(
          () => _stream =
              (widget.conversationsLoader ?? ChatService.conversations)(),
        );
      }
    });
  }

  Future<void> _openChat(Conversation chat) async {
    if (!chat.group && !ContactNames.hasAlias(chat.id)) {
      final name = await _ask(
        'Kişiyi hangi adla kaydedelim?',
        'Yalnızca senin hesabında görünür',
        initial: chat.displayTitle,
      );
      if (name == null) return;
      await ContactNames.save(chat.id, name);
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ConversationScreen(conversation: chat)),
    );
    if (mounted) {
      setState(() {
        _query.clear();
        _stream = (widget.conversationsLoader ?? ChatService.conversations)();
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).colorScheme.surface,
    appBar: AppBar(
      title: const Text('Sohbetler'),
      actions: [
        IconButton(
          tooltip: 'Profilim ve hesabım',
          onPressed: _busy ? null : _openProfile,
          // Avatarın kendi dokunması resmi büyütüyordu ve hesap sayfasına
          // ulaşılamıyordu; burada o da profili açar.
          icon: CoupleService.uid == null
              ? const Icon(Icons.account_circle_outlined)
              : ProfileAvatar(
                  userId: CoupleService.uid!,
                  onTap: _busy ? null : _openProfile,
                ),
        ),
      ],
    ),
    floatingActionButton: Builder(
      builder: (context) => FloatingActionButton(
        tooltip: 'Ekle',
        onPressed: _busy
            ? null
            : () async {
                final action = await showMenuAbove(context, [
                  for (final (icon, title, action) in [
                    (Icons.qr_code_2, 'Kod üret', _invite),
                    (Icons.pin_outlined, 'Kod gir', _join),
                    (Icons.group_add_outlined, 'Grup kur', _group),
                  ])
                    PopupMenuItem(
                      value: action,
                      child: Row(
                        children: [
                          Icon(icon),
                          const SizedBox(width: 12),
                          Text(title),
                        ],
                      ),
                    ),
                ]);
                if (mounted && !_busy && action != null) await _add(action);
              },
        child: const Icon(Icons.add),
      ),
    ),
    body: Column(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 8,
          ),
          leading: const ContactAvatar(contactId: ContactNames.posniId),
          title: Text(
            ContactNames.name(ContactNames.posniId, 'Posni'),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: const Text('Mektuplar ve sohbet'),
          onLongPress: _posniMenu,
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const LettersScreen()),
            );
            if (mounted) setState(() {});
          },
        ),
        // Mektuplar girisi diger sohbetlerden kalin cizgiyle ayrilir.
        Divider(
          key: const ValueKey('letters-divider'),
          height: 6,
          thickness: 6,
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
          child: TextField(
            key: const ValueKey('chat-search'),
            controller: _query,
            // Klavye gizli kodu ogrenip onermesin.
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Sohbet ara',
              prefixIcon: Icon(Icons.search),
              isDense: true,
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<String?>(
            future: _profile,
            builder: (context, profile) {
              final profileName = _profileName ?? profile.data;
              final profileLoading =
                  profile.connectionState == ConnectionState.waiting &&
                  profileName == null;
              return Column(
                children: [
                  if (profileLoading) const LinearProgressIndicator(),
                  if (profile.hasError)
                    ListTile(
                      title: const Text(
                        'Profil bilgisi alınamadı; sohbetlerini yine de açabilirsin.',
                      ),
                      trailing: TextButton(
                        onPressed: _retry,
                        child: const Text('Yeniden dene'),
                      ),
                    ),
                  if (!profileLoading &&
                      !profile.hasError &&
                      profileName == null)
                    TextButton(
                      onPressed: _busy ? null : () => _name(),
                      child: const Text('Kendi profil adını belirle'),
                    ),
                  if (_busy) const LinearProgressIndicator(),
                  Expanded(
                    child: StreamBuilder<List<Conversation>>(
                      stream: _stream,
                      builder: (context, snapshot) {
                        if (snapshot.hasData) {
                          _conversations = snapshot.data!
                              .where((chat) => !_removed.contains(chat.id))
                              .toList();
                        }
                        if (snapshot.hasError && _conversations.isEmpty) {
                          return SyncError(
                            label: 'Sohbetler',
                            onRetry: _retry,
                            error: snapshot.error,
                          );
                        }
                        if (!_flagsReady ||
                            !snapshot.hasData && _conversations.isEmpty) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (_conversations.isEmpty) {
                          return const Center(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'Henüz kişi yok. Alttaki + düğmesinden davet kodu üret veya arkadaşının kodunu gir.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          );
                        }
                        final chats = _visible();
                        return ListView.separated(
                          itemCount: chats.length,
                          separatorBuilder: (_, _) =>
                              const Divider(height: 1, indent: 76),
                          itemBuilder: (context, index) {
                            final chat = chats[index];
                            return ListTile(
                              key: ValueKey('chat-row-${chat.id}'),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 8,
                              ),
                              leading: chat.group
                                  ? ContactAvatar(
                                      contactId: chat.id,
                                      key: ValueKey(chat.id),
                                    )
                                  : ContactAvatar(
                                      contactId: chat.id,
                                      key: ValueKey(chat.id),
                                      userId: chat.members
                                          .where(
                                            (id) => id != CoupleService.uid,
                                          )
                                          .firstOrNull,
                                    ),
                              title: Text(
                                ContactNames.name(chat.id, chat.displayTitle),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                chat.group
                                    ? '${chat.members.length} kişi • Grup sohbeti'
                                    : 'Birebir sohbet',
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (ChatFlags.pinned.contains(chat.id))
                                    const Icon(Icons.push_pin, size: 16),
                                  ChatUnreadBadge(chatId: chat.id),
                                ],
                              ),
                              onLongPress: () => _chatMenu(chat),
                              onTap: () => _openChat(chat),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class ConversationScreen extends StatefulWidget {
  final Conversation conversation;
  const ConversationScreen({super.key, required this.conversation});
  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen>
    with WidgetsBindingObserver {
  final _messageKeys = <String, GlobalKey>{};
  String? _highlightId;
  GlobalKey _messageKey(String id) =>
      _messageKeys.putIfAbsent(id, GlobalKey.new);

  late final _search = ChatSearch(
    () => MessageSearchPager('chat/${widget.conversation.id}'),
  )..addListener(() => setState(() {}));

  void _showResult(SearchMessage found) => unawaited(
    revealSearchResult(
      context,
      _search,
      found,
      source: 'chat/${widget.conversation.id}',
      loaded: () => _visibleMessages.any((m) => m.id == found.id),
      loadUpTo: (limit) {
        if (limit <= _messageLimit) return;
        setState(() {
          _messageLimit = limit;
          _stream = ChatService.messages(widget.conversation.id, limit: limit);
        });
      },
      scroll: _listScroll,
      key: _messageKey(found.id),
      highlight: () => _highlight(found.id),
    ),
  );

  void _highlight(String id) {
    setState(() => _highlightId = id);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted && _highlightId == id) setState(() => _highlightId = null);
    });
  }

  void _watchConversation() {
    final resumed =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    unawaited(
      ActiveConversation.set(resumed ? 'chat/${widget.conversation.id}' : null),
    );
  }

  void _showQuoted(String? id) {
    if (id == null) return;
    final target = _messageKey(id).currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 280),
        alignment: 0.35,
      );
    }
    setState(() => _highlightId = id);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted && _highlightId == id) setState(() => _highlightId = null);
    });
  }

  List<String> _pins = const [];
  StreamSubscription<List<String>>? _pinWatch;

  /// Karsi taraf izin verdiyse kimligi; menude "Haberlere gonder" cikar.
  String? _newsPeer;
  StreamSubscription<({bool mine, bool theirs})>? _newsWatch;

  void _watchNewsPermission() {
    final peer = widget.conversation.members
        .where((id) => id != CoupleService.uid)
        .firstOrNull;
    try {
      _newsWatch = NewsSend.permissions(widget.conversation.id, peer).listen((
        state,
      ) {
        if (mounted) setState(() => _newsPeer = state.theirs ? peer : null);
      }, onError: (Object _) {});
    } catch (_) {
      // Sunucu hazir degilse menude dugme gorunmez.
    }
  }

  Future<void> _sendToNews() async {
    var text = 'Haberlere gönderildi.';
    try {
      await NewsSend.send(widget.conversation.id, _newsPeer!);
    } catch (_) {
      text = 'Gönderilemedi. Karşı taraf izni kapatmış olabilir.';
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _jumpToPinned(String id, String text) async {
    bool loaded() => _visibleMessages.any((m) => m.id == id);
    // Sunucu tek listede en fazla 500 mesaj verir.
    if (!loaded() && _messageLimit < 500) {
      setState(() {
        _messageLimit = 500;
        _stream = ChatService.messages(widget.conversation.id, limit: 500);
      });
      for (var i = 0; i < 80 && mounted && !loaded(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    if (!mounted) return;
    if (!loaded()) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Sabit mesaj'),
          content: SingleChildScrollView(child: Text(messagePreview(text))),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Kapat'),
            ),
          ],
        ),
      );
      return;
    }
    await scrollToMessage(_listScroll, _messageKey(id), stale: () => !mounted);
    if (mounted) _highlight(id);
  }

  @override
  void initState() {
    super.initState();
    _pinWatch = ChatService.pins(widget.conversation.id).listen((pins) {
      if (mounted) setState(() => _pins = pins);
    }, onError: (Object _) {});
    if (!widget.conversation.group) _watchNewsPermission();
    WidgetsBinding.instance.addObserver(this);
    ActiveConversation.liveRefresh.addListener(_reconnect);
    _listScroll.addListener(_onListScroll);
    _watchConversation();
  }

  DateTime? _reconnectAt;

  Timer? _errorReconnect;
  void _scheduleErrorReconnect() {
    if (_errorReconnect?.isActive == true) return;
    _errorReconnect = Timer(const Duration(seconds: 5), _reconnect);
  }

  void _reconnect() {
    if (!mounted) return;
    final now = DateTime.now();
    if (_reconnectAt != null && now.isBefore(_reconnectAt!)) return;
    _reconnectAt = now.add(const Duration(seconds: 2));
    setState(() {
      _stream = ChatService.messages(
        widget.conversation.id,
        limit: _messageLimit,
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _watchConversation();
    if (state == AppLifecycleState.resumed) _reconnect();
    // Arka planda gelenler okunmamis kaldi; donunce gorunenler isaretlenir.
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ActiveConversation.liveRefresh.removeListener(_reconnect);
    unawaited(ActiveConversation.set(null));
    _errorReconnect?.cancel();
    _pinWatch?.cancel();
    _newsWatch?.cancel();
    _search.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  // Son 200 mesaj acilir ve telefona yazilir: internetsiz de gorunur.
  int _messageLimit = 200;
  List<ChatMessage> _visibleMessages = [];
  List<ChatMessage>? _derivedFor;
  List<String> _photoMessages = const [];
  Map<String, ChatMessage> _byId = const {};
  int? _unreadDivider;
  final _listScroll = ScrollController();
  bool _showJumpDown = false;
  void _onListScroll() {
    final show = _listScroll.hasClients && _listScroll.offset > 600;
    if (show != _showJumpDown && mounted) setState(() => _showJumpDown = show);
  }

  late Stream<List<ChatMessage>> _stream = ChatService.messages(
    widget.conversation.id,
  );
  Future<void> _action(Future<void> Function() operation) async {
    try {
      await operation();
    } catch (error) {
      if (mounted) {
        showUserError(context, error);
      }
    }
  }

  ChatMessage? _reply;
  Future<void> Function(String, DateTime?) get _sendHandler {
    final replyTo = _reply?.id;
    final chatId = widget.conversation.id;
    return (text, openAt) =>
        ChatService.send(chatId, text, openAt, replyTo: replyTo);
  }

  ChatTextSender get _sendWithIdHandler {
    final replyTo = _reply?.id;
    final chatId = widget.conversation.id;
    return (text, openAt, messageId) => ChatService.send(
      chatId,
      text,
      openAt,
      replyTo: replyTo,
      messageId: messageId,
    );
  }

  final Set<String> _pendingReads = {};
  void _retry() {
    CoupleService.resetConnection();
    setState(
      () => _stream = ChatService.messages(
        widget.conversation.id,
        limit: _messageLimit,
      ),
    );
  }

  void _read(ChatMessage message) {
    if (message.mine ||
        !message.unlocked ||
        message.readBy.contains(CoupleService.uid) ||
        !_pendingReads.add(message.id)) {
      return;
    }
    ChatService.markRead(widget.conversation.id, message)
        .catchError((Object _) {})
        .whenComplete(() => _pendingReads.remove(message.id));
  }

  Future<void> _delete(ChatMessage message, {required bool forMe}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          forMe ? 'Kendinden silinsin mi?' : 'Herkesten silinsin mi?',
        ),
        content: Text(
          forMe
              ? 'Bu mesaj yalnızca senin sohbet görünümünden kaldırılacak.'
              : 'Bu mesaj sohbetin tüm katılımcılarından silinecek.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(forMe ? 'Kendimden sil' : 'Herkesten sil'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        if (forMe) {
          await ChatService.deleteMessageForMe(
            widget.conversation.id,
            message.id,
          );
        } else {
          await ChatService.deleteMessage(widget.conversation.id, message.id);
        }
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Silinemedi. Tekrar dene.')),
          );
        }
      }
    }
  }

  Future<void> _reportConversation() async {
    final id = widget.conversation.id;
    final block = await reportChat(
      context,
      chatId: id,
      group: widget.conversation.group,
    );
    if (!block || !mounted) return;
    await _action(() async {
      await ChatService.deleteDirect(id);
      if (mounted) Navigator.pop(context);
    });
  }

  Future<void> _blockConversation() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bu kişi engellensin mi?'),
        content: const Text(
          'Kişi ve sohbet iki taraftan da silinir. Engeli profilinden '
          'kaldırmadan seninle yeniden sohbet kuramaz.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Engelle'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final id = widget.conversation.id;
    // Engel yazılamazsa sohbet de silinmez.
    await _action(() async {
      await BlockList.blockChat(id);
      await ChatService.deleteDirect(id);
      if (mounted) Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_search.isOpen,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _search.close();
    },
    child: _scaffold(context),
  );

  Widget _scaffold(BuildContext context) => ChatScaffold(
    starsSource: 'chat/${widget.conversation.id}',
    appBar: _search.isOpen
        ? ChatSearchBar(search: _search, onSelect: _showResult)
        : AppBar(
      titleSpacing: 0,
      actions: [
        if (widget.conversation.group)
          IconButton(
            tooltip: 'Mesajlarda ara',
            icon: const Icon(Icons.search),
            onPressed: _search.open,
          ),
        AboveMenuButton<String>(
          tooltip: 'Sohbet seçenekleri',
          onSelected: (value) => switch (value) {
            'news' => _sendToNews(),
            'search' => _search.open(),
            'block' => _blockConversation(),
            _ => _reportConversation(),
          },
          itemBuilder: (_) => [
            if (_newsPeer != null)
              const PopupMenuItem(
                key: Key('news-send-button'),
                value: 'news',
                child: Text('Haberlere gönder'),
              ),
            if (!widget.conversation.group)
              const PopupMenuItem(
                value: 'search',
                child: Text('Mesajlarda ara'),
              ),
            const PopupMenuItem(value: 'report', child: Text('Şikâyet et')),
            if (!widget.conversation.group)
              const PopupMenuItem(value: 'block', child: Text('Engelle')),
          ],
        ),
      ],
      title: ContactChatHeader(
        contactId: widget.conversation.id,
        fallbackName: widget.conversation.displayTitle,
        sourceKey: 'chat/${widget.conversation.id}',
        userId: widget.conversation.group
            ? null
            : widget.conversation.members
                  .where((id) => id != CoupleService.uid)
                  .firstOrNull,
        members: widget.conversation.group ? widget.conversation.names : null,
      ),
    ),
    bottomNavigationBar: ChatComposer(
      chatId: widget.conversation.id,
      onTyping: (typing) =>
          ChatService.setTyping(widget.conversation.id, typing),
      onShareLocation: () => LocationShares.send(
        context,
        chatId: widget.conversation.id,
        onSend: (text, date) =>
            ChatService.send(widget.conversation.id, text, date),
      ),
      replyPreview: _reply?.text,
      onCancelReply: () => setState(() => _reply = null),
      onSend: _sendHandler,
      onSendWithId: _sendWithIdHandler,
    ),
    body: ChatSearchBody(
      search: _search,
      onSelect: _showResult,
      child: StreamBuilder<List<ChatMessage>>(
      stream: _stream,
      builder: (context, snapshot) {
        final incoming = snapshot.data;
        if (incoming != null) _visibleMessages = incoming;
        final messages = incoming ?? _visibleMessages;
        // Hata olunca akisi her karede bastan kurmak ekrani surekli
        // yeniden yukletiyordu; tek bir gecikmeli deneme yeterli.
        if (snapshot.hasError) _scheduleErrorReconnect();
        if (snapshot.hasError && messages.isEmpty) {
          return SyncError(
            label: 'Sohbet',
            onRetry: _retry,
            error: snapshot.error,
          );
        }
        if (messages.isEmpty && !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        // Klavye/yazma kutusu yuzunden yeniden cizimde ayni liste icin
        // bu hesaplar tekrarlanmaz; yalnizca yeni mesaj listesi gelince yapilir.
        if (!identical(messages, _derivedFor)) {
          _derivedFor = messages;
          _photoMessages = [
            for (final message in messages.reversed)
              if (message.unlocked) message.text,
          ];
          _byId = {for (final message in messages) message.id: message};
          _unreadDivider = unreadDividerIndex(messages);
        }
        final photoMessages = _photoMessages;
        final byId = _byId;
        final unreadDivider = _unreadDivider;
        final hasMoreMessages = messages.length >= _messageLimit;
        if (messages.isEmpty) {
          return const Center(child: Text('İlk mesajını aşağıdan gönder.'));
        }
        // Yukari kaydirinca "en alta in" dugmesi cikar (arkadasin
        // uygulamasindaki kolayliktan uyarlandi).
        final list = Stack(
          children: [
            ListView.builder(
              controller: _listScroll,
              reverse: true,
              padding: const EdgeInsets.all(12),
              itemCount:
                  messages.length +
                  (hasMoreMessages ? 1 : 0) +
                  (unreadDivider == null ? 0 : 1),
              findChildIndexCallback: (key) {
                if (key is! ValueKey<String> ||
                    !key.value.startsWith('chat-message-')) {
                  return null;
                }
                final id = key.value.substring('chat-message-'.length);
                final index = messages.indexWhere(
                  (message) => message.id == id,
                );
                if (index < 0) return null;
                return index +
                    (unreadDivider != null && index >= unreadDivider ? 1 : 0);
              },
              itemBuilder: (context, index) {
                if (index == unreadDivider) {
                  return const _UnreadMessagesDivider();
                }
                final messageIndex =
                    unreadDivider != null && index > unreadDivider
                    ? index - 1
                    : index;
                if (messageIndex == messages.length) {
                  return TextButton.icon(
                    onPressed: () => setState(() {
                      _messageLimit += 100;
                      _stream = ChatService.messages(
                        widget.conversation.id,
                        limit: _messageLimit,
                      );
                    }),
                    icon: const Icon(Icons.history),
                    label: const Text('Eski mesajları yükle'),
                  );
                }
                final message = messages[messageIndex];
                if (message.unlocked &&
                    !message.mine &&
                    !message.readBy.contains(CoupleService.uid) &&
                    chatVisibleForReading(context)) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && chatVisibleForReading(this.context)) {
                      _read(message);
                    }
                  });
                }
                final original = byId[message.replyTo];
                final date = message.sentAt;
                final previous = messageIndex + 1 < messages.length
                    ? messages[messageIndex + 1].sentAt
                    : null;
                final dateLabel =
                    previous == null ||
                    previous.day != date.day ||
                    previous.month != date.month ||
                    previous.year != date.year;
                return Column(
                  key: ValueKey('chat-message-${message.id}'),
                  children: [
                    KeyedSubtree(
                      key: _messageKey(message.id),
                      child: const SizedBox.shrink(),
                    ),
                    if (dateLabel)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Chip(
                          label: Text(
                            chatDayLabel(date),
                            style: const TextStyle(fontSize: 11),
                          ),
                          side: BorderSide.none,
                        ),
                      ),
                    MessageBubble(
                      messageId: message.id,
                      highlighted: _highlightId == message.id,
                      onQuoteTap: original == null
                          ? null
                          : () => _showQuoted(original.id),
                      copyOrder: date.millisecondsSinceEpoch,
                      photoMessages: photoMessages,
                      starMessageId: message.unlocked ? message.id : null,
                      mine: message.mine,
                      author: message.mine
                          ? null
                          : widget.conversation.group
                          ? ContactNames.name(
                              ChatService.directId(
                                CoupleService.uid!,
                                message.sender,
                              ),
                              widget.conversation.names[message.sender] ??
                                  'Katılımcı',
                            )
                          : ContactNames.name(
                              widget.conversation.id,
                              widget.conversation.displayTitle,
                            ),
                      text: message.unlocked
                          ? message.text
                          : 'Geleceğe bırakılmış bir mektup',
                      sentAt: message.sentAt,
                      quoted: original == null
                          ? null
                          : original.unlocked
                          ? original.text
                          : 'Kilitli mektup',
                      time: message.unlocked
                          ? '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}'
                          : 'Açılış: ${message.openAt.day}.${message.openAt.month}.${message.openAt.year} ${message.openAt.hour.toString().padLeft(2, '0')}:${message.openAt.minute.toString().padLeft(2, '0')}',
                      status: chatDeliveryStatus(
                        pending: message.pending,
                        mine: message.mine,
                        edited: message.edited,
                        read: widget.conversation.members.every(
                          message.readBy.contains,
                        ),
                        delivered: widget.conversation.members.every(
                          (member) =>
                              member == message.sender ||
                              message.readBy.contains(member) ||
                              message.deliveredAt.containsKey(member),
                        ),
                      ),
                      info: message.mine && !message.pending
                          ? MessageInfo(
                              sentAt: message.sentAt,
                              rows: [
                                for (final member
                                    in widget.conversation.members)
                                  if (member != message.sender)
                                    MessageInfoRow(
                                      widget.conversation.group
                                          ? ContactNames.name(
                                              ChatService.directId(
                                                CoupleService.uid!,
                                                member,
                                              ),
                                              widget
                                                      .conversation
                                                      .names[member] ??
                                                  'Katılımcı',
                                            )
                                          : ContactNames.name(
                                              widget.conversation.id,
                                              widget.conversation.displayTitle,
                                            ),
                                      deliveredAt: message.deliveredAt[member],
                                      readAt: message.readAt[member],
                                    ),
                              ],
                            )
                          : null,
                      reactions: message.reactions,
                      onReport: message.mine ? null : _reportConversation,
                      onReact: message.unlocked
                          ? (emoji) => _action(
                              () => ChatService.react(
                                widget.conversation.id,
                                message.id,
                                emoji,
                                message.reactions[CoupleService.uid],
                              ),
                            )
                          : null,
                      onEdit:
                          message.mine &&
                              message.unlocked &&
                              !message.text.startsWith(locationPrefix) &&
                              !message.text.startsWith(attachmentPrefix) &&
                              !message.text.startsWith(mediaPrefix)
                          ? () async {
                              final text = await editMessage(
                                context,
                                message.text,
                              );
                              if (text != null) {
                                await _action(
                                  () => ChatService.edit(
                                    widget.conversation.id,
                                    message.id,
                                    text,
                                  ),
                                );
                              }
                            }
                          : null,
                      scheduled: !message.unlocked,
                      onReply: message.unlocked
                          ? () => setState(() => _reply = message)
                          : null,
                      onDelete: message.mine
                          ? () => _delete(message, forMe: false)
                          : null,
                      // Kilitli ya da gonderilmemis mesaj sunucuda gizlenemez.
                      onDeleteForMe: message.unlocked && !message.pending
                          ? () => _delete(message, forMe: true)
                          : null,
                      pinned: _pins.contains(message.id),
                      onPin: message.unlocked && !message.pending
                          ? () => _action(
                              () => ChatService.togglePin(
                                widget.conversation.id,
                                message.id,
                              ),
                            )
                          : null,
                    ),
                  ],
                );
              },
            ),
            if (_showJumpDown)
              Positioned(
                right: 12,
                bottom: 12,
                child: FloatingActionButton.small(
                  heroTag: null,
                  tooltip: 'En yeni mesajlara in',
                  onPressed: () => _listScroll.animateTo(
                    0,
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOut,
                  ),
                  child: const Icon(Icons.keyboard_double_arrow_down),
                ),
              ),
          ],
        );
        // Liste her zaman ayni yerde kalir; serit gelince kaydirma sifirlanmaz.
        return Column(
          children: [
            PinnedStrip(
              ids: _pins,
              loaded: (id) {
                final message = byId[id];
                return message != null && message.unlocked
                    ? message.text
                    : null;
              },
              fetch: (id) =>
                  ChatService.pinnedText(widget.conversation.id, id),
              onTap: _jumpToPinned,
              onUnpin: (id) => _action(
                () => ChatService.togglePin(widget.conversation.id, id),
              ),
            ),
            Expanded(child: list),
          ],
        );
      },
    ),
    ),
  );
}
