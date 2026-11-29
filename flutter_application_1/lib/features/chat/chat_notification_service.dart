// Sohbet bildirimini cihaza yazar.
import 'dart:async';

import '../../core/utils/random_id.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/notifications/notif_prefs.dart';
import '../pair/couple_service.dart';

class ChatNotificationService {
  static const _deviceKey = 'chat_notification_device_id';
  static StreamSubscription<String>? _tokenRefresh;
  static StreamSubscription<User?>? _sessionChanges;
  static Timer? _retryTimer;
  static String? _registeredFor;
  static bool _syncing = false;
  static int _retryAttempt = 0;

  /// Oturum değişimini dinler; düzenli ağ yoklaması yapmaz.
  static void watchSession() {
    if (_sessionChanges != null) return;
    _sessionChanges = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user?.uid == _registeredFor) return;
      _registeredFor = null;
      if (user == null) {
        _retryTimer?.cancel();
        _retryTimer = null;
        unawaited(_tokenRefresh?.cancel());
        _tokenRefresh = null;
        return;
      }
      unawaited(ensureRegistered());
    });
  }

  static void _scheduleRetry(String uid) {
    if (CoupleService.uid != uid || _retryTimer?.isActive == true) return;
    final seconds = 5 << _retryAttempt;
    if (_retryAttempt < 6) _retryAttempt++;
    _retryTimer = Timer(Duration(seconds: seconds), () {
      _retryTimer = null;
      unawaited(ensureRegistered());
    });
  }

  /// Oturum açılınca veya ilk deneme başarısız olunca bildirim kaydını
  /// sessizce yeniden dener; uygulamayı yeniden başlatmak gerekmez.
  static Future<void> ensureRegistered() async {
    final uid = CoupleService.uid;
    if (_syncing || uid == null || uid == _registeredFor) return;
    _syncing = true;
    try {
      await sync(await chatNotificationsEnabled());
    } catch (error) {
      debugPrint('Chat notification registration retry failed: $error');
      _scheduleRetry(uid);
    } finally {
      _syncing = false;
      if (CoupleService.uid != uid) {
        _registeredFor = null;
        unawaited(ensureRegistered());
      }
    }
  }

  static Future<void> sync(bool enabled) async {
    if (!enabled) {
      _retryTimer?.cancel();
      _retryTimer = null;
      _retryAttempt = 0;
      await _tokenRefresh?.cancel();
      _tokenRefresh = null;
    }
    await CoupleService.ensureReady();
    final uid = CoupleService.uid;
    if (uid == null) return;
    final prefs = await SharedPreferences.getInstance();
    // Native FCM display checks this UID before it shows a notification.
    // Persist it before registering a token, especially during account switch.
    await prefs.setString('my_uid', uid);
    final deviceId = prefs.getString(_deviceKey);
    if (!enabled) {
      if (deviceId != null) {
        await FirebaseFirestore.instance
            .doc('chatAccounts/$uid/chatDevices/$deviceId')
            .delete();
      }
      _registeredFor = uid;
      return;
    }

    _registeredFor = null;
    final device = deviceId ?? _newDeviceId();
    if (deviceId == null) await prefs.setString(_deviceKey, device);
    final messaging = FirebaseMessaging.instance;
    try {
      final token = await messaging.getToken();
      if (token == null) {
        throw StateError('Bildirim bağlantısı kurulamadı. Yeniden dene.');
      }

      Future<void> save(String value) async {
        if (CoupleService.uid != uid) return;
        await FirebaseFirestore.instance
            .doc('chatAccounts/$uid/chatDevices/$device')
            .set({'token': value, 'updatedAt': FieldValue.serverTimestamp()});
      }

      await save(token);
      _retryTimer?.cancel();
      _retryTimer = null;
      _retryAttempt = 0;
      _registeredFor = uid;
      await _tokenRefresh?.cancel();
      _tokenRefresh = messaging.onTokenRefresh.listen(
        (value) => save(value).catchError((Object error) {
          debugPrint('Chat notification token refresh failed: $error');
          _registeredFor = null;
          _scheduleRetry(uid);
        }),
      );
    } catch (_) {
      _scheduleRetry(uid);
      rethrow;
    }
  }

  static String _newDeviceId() => randomHex(16);
}
