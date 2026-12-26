// Profil resmine basınca açılan hesap sayfasıdır.
import 'package:flutter/material.dart';

import '../../core/utils/user_errors.dart';
import '../chat/chat_service.dart';
import '../contacts/chat_presence.dart';
import '../contacts/profile_avatar.dart';
import '../pair/couple_service.dart';
import 'blocked.dart';
import 'chat_account.dart';
import 'chat_account_screen.dart';

typedef ProfileInfo = ({
  String uid,
  bool active,
  String? username,
  String? email,
});

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    this.loader,
    this.profiles,
    this.blocked,
    this.lastSeen,
    this.extraTiles = const [],
    this.changeUsername,
  });
  final Future<ProfileInfo> Function()? loader;
  final Future<void> Function(String name)? changeUsername;
  final Stream<ChatProfile?> Function(String uid)? profiles;
  final Stream<List<String>> Function(String uid)? blocked;
  final Widget? lastSeen;

  /// Yönetici girişi gibi ek satırlar buraya verilir.
  final List<Widget> extraTiles;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  ProfileInfo? _info;
  Object? _error;
  Stream<ChatProfile?>? _profile;
  Stream<List<String>>? _blocked;
  final _peerProfiles = <String, Stream<ChatProfile?>>{};
  bool _busy = false;

  Stream<ChatProfile?> _profileOf(String uid) =>
      (widget.profiles ?? ChatService.profileStream)(uid);

  @override
  void initState() {
    super.initState();
    _load();
  }

  static Future<ProfileInfo> _read() async {
    await CoupleService.ensureReady().timeout(const Duration(seconds: 12));
    final active = ChatAccount.currentCode != null;
    String? username, email;
    if (active) {
      // Ad veya e-posta okunamazsa sayfanın geri kalanı yine açılır.
      try {
        username = await ChatAccount.savedUsername();
      } catch (_) {}
      try {
        email = await ChatAccount.savedEmail();
      } catch (_) {}
    }
    return (
      uid: CoupleService.uid!,
      active: active,
      username: username,
      email: email,
    );
  }

  Future<void> _load() async {
    try {
      final info = await (widget.loader ?? _read)();
      if (!mounted) return;
      setState(() {
        _error = null;
        if (_info?.uid != info.uid) {
          _peerProfiles.clear();
          _profile = _profileOf(info.uid);
          _blocked = (widget.blocked ?? BlockList.watch)(info.uid);
        }
        _info = info;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        if (error is FormatException) {
          _say(error.message);
        } else {
          showUserError(context, error);
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<String?> _ask(String title, {String initial = ''}) {
    var value = initial;
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          autocorrect: false,
          onChanged: (text) => value = text,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, value.trim()),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
  }

  Future<void> _editName(String current) async {
    final name = await _ask('Profil adın', initial: current);
    if (name == null || name.isEmpty) return;
    await _run(() => ChatService.saveName(name));
  }

  Future<void> _editUsername(String current) async {
    final name = await _ask('Kullanıcı adı', initial: current);
    if (name == null || name.isEmpty || !mounted) return;
    await _run(() async {
      try {
        await (widget.changeUsername ??
            (value) => ChatAccount.claimUsername(value, change: true))(name);
      } catch (error) {
        throw FormatException(ChatAccount.errorMessage(error));
      }
      await _load();
    });
  }

  Future<void> _openAccount() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ChatAccountScreen()),
    );
    if (mounted) await _load();
  }

  Future<void> _deleteAccount() async {
    final password = await askDeletePassword(context);
    if (password == null || !mounted) return;
    await _run(() async {
      try {
        await ChatAccount.deleteAccount(password);
      } catch (error) {
        throw FormatException(ChatAccount.errorMessage(error));
      }
      if (mounted) Navigator.pop(context);
    });
  }

  static Future<List<String>> _contactIds() async {
    final chats = await ChatService.conversations().first.timeout(
      const Duration(seconds: 12),
    );
    return [
      for (final chat in chats)
        if (!chat.group) ...chat.members.where((id) => id != CoupleService.uid),
    ];
  }

  Widget _header(ChatProfile? profile) => Center(
    child: Stack(
      children: [
        CircleAvatar(
          radius: 60,
          backgroundImage: profile?.photo == null
              ? null
              : MemoryImage(profile!.photo!),
          child: profile?.photo != null
              ? null
              : Text(
                  profile?.emoji.isNotEmpty == true ? profile!.emoji : '👤',
                  style: const TextStyle(fontSize: 56),
                ),
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: IconButton.filled(
            tooltip: 'Profil resmini değiştir',
            icon: const Icon(Icons.edit),
            onPressed: _busy
                ? null
                : () => _run(() => editProfileAvatar(context)),
          ),
        ),
      ],
    ),
  );

  Widget _blockedPerson(String uid) => StreamBuilder<ChatProfile?>(
    key: ValueKey(uid),
    stream: _peerProfiles.putIfAbsent(uid, () => _profileOf(uid)),
    builder: (_, snapshot) {
      final name = snapshot.data?.name;
      return ListTile(
        leading: const Icon(Icons.block),
        title: Text(name == null || name.isEmpty ? 'Kişi' : name),
        trailing: TextButton(
          onPressed: _busy
              ? null
              : () => _run(() async {
                  await BlockList.set(uid, false);
                  if (mounted) {
                    _say(
                      'Engel kaldırıldı. Yeniden konuşmak için yeni davet '
                      'kodu gerekir.',
                    );
                  }
                }),
          child: const Text('Engeli kaldır'),
        ),
      );
    },
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: info == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Profil açılamadı.'),
                        TextButton(
                          onPressed: _load,
                          child: const Text('Yeniden dene'),
                        ),
                      ],
                    ),
            )
          : StreamBuilder<ChatProfile?>(
              stream: _profile,
              builder: (context, snapshot) {
                final profile = snapshot.data;
                final name = profile?.name ?? '';
                return SafeArea(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    children: [
                      if (_busy) const LinearProgressIndicator(),
                      _header(profile),
                      const SizedBox(height: 8),
                      ListTile(
                        leading: const Icon(Icons.person_outline),
                        title: const Text('Ad'),
                        subtitle: Text(name.isEmpty ? 'Belirlenmedi' : name),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: _busy ? null : () => _editName(name),
                      ),
                      if (info.active) ...[
                        ListTile(
                          leading: const Icon(Icons.alternate_email),
                          title: const Text('Kullanıcı adı'),
                          subtitle: Text(info.username ?? 'Kayıtlı değil'),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: _busy
                              ? null
                              : () => _editUsername(info.username ?? ''),
                        ),
                        ListTile(
                          leading: const Icon(Icons.mail_outline),
                          title: const Text('E-posta'),
                          subtitle: Text(info.email ?? 'Kayıtlı değil'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: _busy ? null : _openAccount,
                        ),
                      ],
                      ListTile(
                        leading: const Icon(Icons.lock_outline),
                        title: Text(
                          info.active
                              ? 'Şifre ve giriş'
                              : 'Giriş yap veya hesap oluştur',
                        ),
                        subtitle: Text(
                          info.active
                              ? 'Şifre değiştir, çıkış yap, başka hesaba geç'
                              : 'Kullanıcı adı, e-posta ve şifre',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _busy ? null : _openAccount,
                      ),
                      _heading('Gizlilik'),
                      widget.lastSeen ??
                          const LastSeenSwitch(
                            source: '',
                            loadPeers: _contactIds,
                          ),
                      StreamBuilder<List<String>>(
                        stream: _blocked,
                        builder: (_, blocked) {
                          final peers = blocked.data ?? const <String>[];
                          return ExpansionTile(
                            leading: const Icon(Icons.block),
                            title: const Text('Engellediklerim'),
                            subtitle: Text(
                              blocked.hasError
                                  ? 'Liste alınamadı.'
                                  : peers.isEmpty
                                  ? 'Kimseyi engellemedin.'
                                  : '${peers.length} kişi',
                            ),
                            children: [
                              for (final uid in peers) _blockedPerson(uid),
                            ],
                          );
                        },
                      ),
                      ...widget.extraTiles,
                      if (info.active) ...[
                        const Divider(),
                        ListTile(
                          leading: Icon(
                            Icons.delete_forever_outlined,
                            color: Theme.of(context).colorScheme.error,
                          ),
                          title: Text(
                            'Hesabımı sil',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                          onTap: _busy ? null : _deleteAccount,
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }
}
