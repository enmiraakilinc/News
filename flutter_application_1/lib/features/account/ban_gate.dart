// Engellenen hesabın gizli alanını kapatır. Haber sayfası açık kalır.
import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../location/location_share.dart';
import '../news/news_screen.dart' show privateAreaOpen;
import '../wakeup/wakeup_service.dart';
import 'chat_account.dart';

/// [until] boşsa ban kalıcıdır.
typedef BanRecord = ({bool banned, String reason, DateTime? until});
typedef BanUser = ({String uid, bool hasPassword});

/// Kişinin kendi kaydı. Sunucuya ulaşılamazsa null döner, son bilinen durum
/// korunur.
Future<BanRecord?> Function() banProbe = () async {
  try {
    final endpoint = await WakeupService.endpoint();
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (endpoint == null || token == null) return null;
    final response = await http
        .get(
          Uri.parse('$endpoint/account/ban'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) return null;
    final data = jsonDecode(response.body) as Map;
    return (
      banned: data['banned'] == true,
      reason: '${data['reason'] ?? ''}',
      until: DateTime.tryParse('${data['until'] ?? ''}')?.toLocal(),
    );
  } catch (_) {
    return null;
  }
};

String banDurationLabel(DateTime? until) {
  if (until == null) return 'Hesap kalıcı olarak kapatıldı.';
  String two(int value) => value.toString().padLeft(2, '0');
  return 'Hesap ${two(until.day)}.${two(until.month)} '
      '${two(until.hour)}:${two(until.minute)} tarihine kadar askıda.';
}

BanUser? Function() banUser = () {
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    return (uid: user.uid, hasPassword: user.email != null);
  } catch (_) {
    return null;
  }
};

Future<void> Function(String password) banDelete = ChatAccount.deleteAccount;

/// Uygulamanın tüm sayfalarının üstünde durur; engel sohbetin ortasında gelse
/// de, sonradan açılan sayfalar da altta kalır.
class BanGate extends StatefulWidget {
  const BanGate({super.key, required this.onLeave, required this.child});
  final VoidCallback onLeave;
  final Widget child;

  @override
  State<BanGate> createState() => _BanGateState();
}

class _BanGateState extends State<BanGate> {
  Timer? _timer;

  /// null: engel yok.
  String? _reason;
  DateTime? _until;
  bool _hasPassword = false;

  @override
  void initState() {
    super.initState();
    privateAreaOpen.addListener(_areaChanged);
    _sync();
  }

  @override
  void dispose() {
    privateAreaOpen.removeListener(_areaChanged);
    _timer?.cancel();
    super.dispose();
  }

  // Sinyal bir sayfa kurulurken de gelebilir; yeniden çizim sonraya bırakılır.
  void _areaChanged() => scheduleMicrotask(() {
    if (!mounted) return;
    setState(() {});
    _sync();
  });

  void _sync() {
    if (!privateAreaOpen.value) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(const Duration(seconds: 20), (_) {
      // Arka planda sunucu yoklanmaz; öne dönünce sıradaki tur bakar.
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.hidden) {
        return;
      }
      _check();
    });
    _check();
  }

  Future<void> _check() async {
    final user = banUser();
    if (user == null) return;
    final prefs = await SharedPreferences.getInstance();
    final key = 'ban_reason_${user.uid}';
    final known = prefs.getString(key);
    final untilKey = 'ban_until_${user.uid}';
    final knownUntil = DateTime.tryParse(prefs.getString(untilKey) ?? '');
    // İnternet yokken de engel geçerli kalsın; süresi dolan askı gösterilmez.
    if (known != null &&
        (knownUntil == null || knownUntil.isAfter(DateTime.now()))) {
      _show(known, knownUntil, user);
    }
    final record = await banProbe();
    if (!mounted || record == null || banUser()?.uid != user.uid) return;
    if (record.banned) {
      await prefs.setString(key, record.reason);
      final until = record.until;
      if (until == null) {
        await prefs.remove(untilKey);
      } else {
        await prefs.setString(untilKey, until.toIso8601String());
      }
      _show(record.reason, until, user);
    } else if (_reason != null) {
      await prefs.remove(key);
      await prefs.remove(untilKey);
      if (!mounted) return;
      setState(() => _reason = null);
      // Açık akışlar engel sırasında koptu; sayfalar yeniden kurulur.
      ChatAccount.revision.value++;
    }
  }

  void _show(String reason, DateTime? until, BanUser user) {
    if (!mounted || (_reason == reason && _until == until)) return;
    unawaited(LocationShares.shutdown());
    setState(() {
      _reason = reason;
      _until = until;
      _hasPassword = user.hasPassword;
    });
  }

  @override
  Widget build(BuildContext context) {
    final reason = _reason;
    final show = reason != null && privateAreaOpen.value;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: show,
          child: ExcludeSemantics(excluding: show, child: widget.child),
        ),
        if (show)
          HeroControllerScope.none(
            child: Navigator(
              key: ValueKey((reason, _until)),
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => BannedScreen(
                  reason: reason,
                  until: _until,
                  hasPassword: _hasPassword,
                  onLeave: widget.onLeave,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class BannedScreen extends StatefulWidget {
  const BannedScreen({
    super.key,
    required this.reason,
    required this.hasPassword,
    required this.onLeave,
    this.until,
  });
  final DateTime? until;
  final String reason;
  final bool hasPassword;
  final VoidCallback onLeave;

  @override
  State<BannedScreen> createState() => _BannedScreenState();
}

class _BannedScreenState extends State<BannedScreen> {
  final _password = TextEditingController();
  bool _confirming = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final leave = widget.onLeave;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await banDelete(_password.text);
      leave();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = ChatAccount.errorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        tooltip: 'Haberlere dön',
        onPressed: widget.onLeave,
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(Icons.block, size: 56),
        const SizedBox(height: 16),
        Text(
          'Hesabın engellendi',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        Text(
          banDurationLabel(widget.until),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          widget.reason.isEmpty
              ? 'Sebep belirtilmedi.'
              : 'Sebep: ${widget.reason}',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 32),
        if (!_confirming)
          TextButton(
            onPressed: () => setState(() => _confirming = true),
            child: const Text('Hesabımı sil'),
          )
        else ...[
          const Text(
            'Hesabın ve sunucudaki verilerin kalıcı olarak silinir. Bu işlem geri alınamaz.',
            textAlign: TextAlign.center,
          ),
          if (widget.hasPassword)
            TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Şifren'),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _delete,
            child: const Text('Kalıcı olarak sil'),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() => _confirming = false),
            child: const Text('Vazgeç'),
          ),
        ],
        if (_error != null)
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
  );
}
