// Uygulama açılınca görünen karşılama ekranıdır.
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import '../news/news_screen.dart';
import '../games/sudoku_screen.dart';
import '../games/sliding_puzzle_screen.dart';
import '../games/block_blast_screen.dart';
import 'private_home.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../pair/couple_service.dart';
import '../contacts/chat_presence.dart';
import '../contacts/news_send.dart';
import '../../core/theme/chat_theme.dart';

import '../../app/app_runtime.dart';

class EntryScreen extends StatefulWidget {
  const EntryScreen({super.key});

  static void leavePrivateArea() => _EntryScreenState._live?._backToNews();

  @visibleForTesting
  static void resetForTesting() {
    _EntryScreenState._unlockedThisRun = false;
    privateAreaOpen.value = false;
  }

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen> {
  /// Hesaba sifreyle giris/cikis yapilinca uygulama agaci yeniden kurulur
  /// (ChatAccount.revision). Kullanici o sirada gizli alandaysa haber
  /// sayfasina atilmaz; uygulama yeniden baslatilinca bu bilgi sifirlanir.
  static bool _unlockedThisRun = false;

  final DateTime _baslangicTarihi = kBaslangicTarihi;

  String _gercekSifre = "1703";
  late bool _counterOpen = _unlockedThisRun;

  bool _isNotificationActive = false;
  bool _isDisguised = false;

  /// Ekranda olan giris ekrani (uygulama yeniden kurulursa yenisi).
  static _EntryScreenState? _live;

  /// Gizli alan acikken "Haberlere gonder" sinyalini dinler.
  Future<void> Function()? _stopNewsSend;

  void _watchNewsSend() {
    _stopNewsSend ??= NewsSend.watch((target) {
      if (!mounted || !_counterOpen) return;
      _backToNews();
      // Gizli alan kapandiktan sonra secilen oyun haber sayfasinin ustune acilir.
      final Widget? game = switch (target) {
        'sudoku' => const SudokuScreen(),
        'puzzle' => const SlidingPuzzleScreen(),
        'blocks' => const BlockBlastScreen(),
        _ => null,
      };
      if (game == null) return;
      (appNavigatorKey.currentState ?? Navigator.maybeOf(context))?.push(
        MaterialPageRoute<void>(builder: (_) => game),
      );
    });
  }

  void _stopWatchingNewsSend() {
    _stopNewsSend?.call();
    _stopNewsSend = null;
  }

  @override
  void dispose() {
    _stopWatchingNewsSend();
    if (identical(_live, this)) _live = null;
    super.dispose();
  }

  /// Gizli alandan cikip haber sayfasina doner (geri tusu veya karsi
  /// tarafin izinli "Haberlere gonder" istegi). Ustteki tum sayfalar kapanir.
  void _backToNews() {
    _stopWatchingNewsSend();
    final navigator =
        appNavigatorKey.currentState ??
        (mounted ? Navigator.maybeOf(context) : null);
    navigator?.popUntil((route) => route.isFirst);
    _loadData();
    ChatPresence.setEntry(true);
    _unlockedThisRun = false;
    privateAreaOpen.value = false;
    if (mounted) setState(() => _counterOpen = false);
  }

  @override
  void initState() {
    super.initState();
    _live = this;
    _loadData();
    ChatThemes.load();
    // Haber sayfasi acikken karsi taraf "Giriste" gorur.
    ChatPresence.setEntry(!_counterOpen);
    privateAreaOpen.value = _counterOpen;
    if (_counterOpen) _watchNewsSend();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _gercekSifre = prefs.getString('real_pin') ?? "1703";
      _isNotificationActive = prefs.getBool('notif_active') ?? false;
      _isDisguised = prefs.getBool('notif_disguised') ?? false;
    });
    _updateNotification();
    // Eski surumden kalan duz PIN ozete cevrilir.
    if (isValidPin(_gercekSifre) && prefs.containsKey('real_pin')) {
      prefs.setString('real_pin', hashPin(_gercekSifre));
    }
    CoupleService.enableSecretLogin().catchError((Object _) {});
  }

  // Ayarlar prefs'e yazıldıktan sonra bildirimi ortak fonksiyonla tazeler.
  Future<void> _updateNotification() => showCounterNotification();

  @override
  Widget build(BuildContext context) {
    if (_counterOpen) {
      return CounterScreen(
        startDate: _baslangicTarihi,
        isNotifActive: _isNotificationActive,
        isDisguised: _isDisguised,
        onSettingsChanged: (active, disguised) async {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool('notif_active', active);
          await prefs.setBool('notif_disguised', disguised);
          setState(() {
            _isNotificationActive = active;
            _isDisguised = disguised;
          });
          _updateNotification();
        },
        onBack: _backToNews,
      );
    }
    // Yorum sayfasi eski bir giris ekranina bagli kalmis olsa bile PIN her
    // zaman ekrandaki (canli) giris ekranina iletilir.
    return NewsScreen(onComment: (value) => (_live ?? this)._unlock(value));
  }

  bool _unlock(String value) {
    if (!pinMatches(value, _gercekSifre)) return false;
    ChatPresence.setEntry(false);
    _unlockedThisRun = true;
    // Gecisi giris ekrani yapar: PIN hangi haber sayfasindan (detay, yorum
    // duzenleme) yazilirsa yazilsin ustteki tum sayfalar kapanir. Uygulamanin
    // ana gezgini kullanilir; eski bir sayfanin baglamina guvenilmez.
    final navigator =
        appNavigatorKey.currentState ??
        (mounted ? Navigator.maybeOf(context) : null);
    navigator?.popUntil((route) => route.isFirst);
    privateAreaOpen.value = true;
    _watchNewsSend();
    if (mounted) setState(() => _counterOpen = true);
    return true;
  }
}

// ─────────────────────────────────────────
//  GİZLİ EKRAN
// ─────────────────────────────────────────

/// PIN diske duz yazilmaz. 4 haneli PIN ozetten denenerek bulunabilir; bu
/// yalnizca dosyayi acanin dogrudan okumasini engeller.
String hashPin(String pin, [String? salt]) {
  salt ??= base64Encode(
    List.generate(16, (_) => Random.secure().nextInt(256)),
  );
  return 'v1:$salt:${sha256.convert(utf8.encode('$salt:$pin'))}';
}

/// Yorum kutusuna yazilan PIN'i karsilastirir. Bazi klavyeler gorunmez
/// karakter (bosluk, sifir genislikli karakter) veya farkli rakam bicimi
/// (Arapca-Hint, tam genislik) ekler; bunlar PIN'i bozmasin.
bool pinMatches(String typed, String pin) {
  final buffer = StringBuffer();
  for (final rune in typed.runes) {
    if (rune >= 0x30 && rune <= 0x39) {
      buffer.writeCharCode(rune);
    } else if (rune >= 0x660 && rune <= 0x669) {
      buffer.writeCharCode(0x30 + rune - 0x660);
    } else if (rune >= 0x6F0 && rune <= 0x6F9) {
      buffer.writeCharCode(0x30 + rune - 0x6F0);
    } else if (rune >= 0xFF10 && rune <= 0xFF19) {
      buffer.writeCharCode(0x30 + rune - 0xFF10);
    } else if (RegExp(
      r'[\s\u200B-\u200F\u2060\uFEFF]',
    ).hasMatch(String.fromCharCode(rune))) {
      continue;
    } else {
      return false;
    }
  }
  final value = buffer.toString();
  if (value.isEmpty) return false;
  final parts = pin.split(':');
  return parts.length == 3 ? hashPin(value, parts[1]) == pin : value == pin;
}
