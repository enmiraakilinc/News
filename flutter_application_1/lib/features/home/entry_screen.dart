// Uygulama açılınca görünen karşılama ekranıdır.
import 'package:flutter/material.dart';
import '../news/news_screen.dart';
import 'private_home.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../pair/couple_service.dart';
import '../contacts/chat_presence.dart';
import '../../core/theme/chat_theme.dart';

import '../../app/app_runtime.dart';

class EntryScreen extends StatefulWidget {
  const EntryScreen({super.key});
  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen> {
  final DateTime _baslangicTarihi = kBaslangicTarihi;

  String _gercekSifre = "1703";
  bool _counterOpen = false;

  bool _isNotificationActive = false;
  bool _isDisguised = false;

  @override
  void initState() {
    super.initState();
    _loadData();
    ChatThemes.load();
    // Haber sayfasi acikken karsi taraf "Giriste" gorur.
    ChatPresence.setEntry(true);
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
        onBack: () {
          _loadData();
          ChatPresence.setEntry(true);
          setState(() => _counterOpen = false);
        },
      );
    }
    return NewsScreen(
      onComment: (value) {
        if (value == _gercekSifre) {
          ChatPresence.setEntry(false);
          setState(() => _counterOpen = true);
          return true;
        }
        return false;
      },
    );
  }
}

// ─────────────────────────────────────────
//  GİZLİ EKRAN
// ─────────────────────────────────────────
