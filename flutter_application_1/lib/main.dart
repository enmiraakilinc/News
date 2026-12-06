// Uygulamanın giriş noktasıdır. Pencereyi açar ve arka plan işini başlatır.
import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'app/app_shell.dart';
import 'app/app_runtime.dart';
import 'core/data/oracle_firestore_bridge.dart';
import 'core/diagnostics/error_log.dart';
export 'app/app_shell.dart';
export 'app/app_runtime.dart';
export 'features/home/entry_screen.dart';
export 'features/home/private_home.dart';
export 'features/media/full_image_screen.dart';

// Keep this library/name stable for existing WorkManager callback handles.
@pragma('vm:entry-point')
void callbackDispatcher() => runBackgroundDispatcher();
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorLog.install();
  FirebaseMessaging.onBackgroundMessage(handleFirebaseBackgroundMessage);
  // Köprü açılışta kurulur: ilk karede Firestore'a dokunulan hiçbir yol
  // native Firestore'a okuma veya yazma yapmaz.
  unawaited(
    ensureOracleBridge().catchError((Object error) {
      debugPrint('Oracle bridge install failed: $error');
    }),
  );
  runApp(const SystemGalleryApp());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(initializeBackground(callbackDispatcher));
  });
}
