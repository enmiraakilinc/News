// Uygulama penceresini, temayı ve ilk ekranı kurar.
import 'package:flutter/material.dart';
import '../features/account/ban_gate.dart';
import '../features/account/chat_account.dart';
import '../core/theme/chat_theme.dart';
import '../features/calls/voice_call.dart';
import '../features/contacts/chat_presence.dart';
import '../features/location/location_share.dart';
import '../features/startup/startup_gate.dart';

import 'app_runtime.dart';
import '../features/home/entry_screen.dart';

class SystemGalleryApp extends StatelessWidget {
  const SystemGalleryApp({super.key});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: ChatThemes.selected,
      builder: (_, value, child) => ValueListenableBuilder<int>(
        valueListenable: ChatAccount.revision,
        builder: (_, revision, child) => MaterialApp(
          key: ValueKey(revision),
          navigatorKey: appNavigatorKey,
          builder: (context, child) => BanGate(
            onLeave: EntryScreen.leavePrivateArea,
            child: ChatPresenceSession(
              child: VoiceCallInbox(
                navigator: appNavigatorKey,
                child: BottomSystemBarGuard(
                  child: LiveLocationBanner(child: child!),
                ),
              ),
            ),
          ),
          debugShowCheckedModeBanner: false,
          title: 'Neural Haber',
          theme: ChatThemes.theme(value),
          home: StartupGate(
            initialize: initializeLocalNotifications,
            child: const EntryScreen(),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────
//  ANA SAYFA
// ─────────────────────────────────────────

/// Android 15+ uygulamayi ekranin en altina kadar cizer; kendi kenar boslugunu
/// vermeyen sayfalarda son satirlar alttaki uc dugmeli menunun altinda kalir.
/// Tum sayfalar menunun ustunde tutulur; menu alani koyu renkle doldurulur.
class BottomSystemBarGuard extends StatelessWidget {
  const BottomSystemBarGuard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: SafeArea(top: false, left: false, right: false, child: child),
  );
}
