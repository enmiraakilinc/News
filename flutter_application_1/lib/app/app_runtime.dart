// Bildirim, Morse titreşimi ve açılışta sürüm geri alma kontrolünü çalıştırır.
import 'package:flutter/material.dart';
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../core/data/oracle_firestore_bridge.dart';
import '../features/account/admin_only.dart';
import '../features/pair/couple_service.dart';
import '../core/notifications/notif_prefs.dart';
import '../features/updates/update_service.dart';
import '../features/updates/update_dialog.dart';
import '../features/pair/badge_service.dart';
import '../features/location/location_share.dart';
import '../features/media/chat_media.dart';
import '../features/chat/chat_notification_service.dart';
import '../features/chat/chat_service.dart';
import '../features/chat/chat_unread.dart';
import '../features/wakeup/wakeup_service.dart';
import '../features/storage/storage_monitor.dart';
export '../core/utils/date_format.dart';

final appNavigatorKey = GlobalKey<NavigatorState>();

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

/// İlişkinin başlangıç tarihi. Hem uygulama hem de arka plan görevi buraya bakar.
final DateTime kBaslangicTarihi = DateTime.now();

/// Arka plan görevinin adı — gün değişince bildirimi kendi kendine tazeler.
const String kNotifTaskName = 'refresh_counter_notification';

/// Gun donumunde (00.01) yalnizca sayac bildirimini yenileyen tek seferlik gorev.
const String kCounterDayTaskName = 'counter_day_change';

Duration _untilNextDayChange([DateTime? from]) {
  final now = from ?? DateTime.now();
  return DateTime(now.year, now.month, now.day + 1, 0, 1).difference(now);
}

Future<void> _scheduleCounterDayChange() => Workmanager().registerOneOffTask(
  'counter-day-change',
  kCounterDayTaskName,
  initialDelay: _untilNextDayChange(),
  existingWorkPolicy: ExistingWorkPolicy.replace,
);

/// Sayac bildirimini gunde bir kez yeniler; ayni gun icinde tekrar cizmez.
Future<void> _refreshCounterIfDayChanged() async {
  final prefs = await SharedPreferences.getInstance();
  final now = DateTime.now();
  final today = '${now.year}-${now.month}-${now.day}';
  if (prefs.getString('counter_notification_day') == today) return;
  await showCounterNotification();
  await prefs.setString('counter_notification_day', today);
}

const int kNotifId = 888;

/// Gerçek mod bildirim yazısının varsayılanı. Kullanıcı değiştirebilir.
/// "{gun}" yazdığı yere güncel gün sayısı gelir.
const String kDefaultNotifTemplate = '{gun} gün geçti.';

/// Gizleme modu bildiriminin varsayılanı. Masum görünsün ama sayı içersin.
const String kDefaultDisguisedTemplate =
    'Son güncelleme {gun} gün önce yapıldı.';

/// Yeni mektup gelince gösterilen (gizli) bildirimin varsayılanı. Kullanıcı
/// değiştirebilir. Masum görünmeli — sıradan bir güncelleme gibi.
const String kDefaultIncomingTemplate = 'Yeni bir güncelleme mevcut.';
const int kIncomingNotifId = 889;

/// Arka planda yeni sürüm bulununca gösterilen güncelleme bildiriminin ID'si.
const int kUpdateNotifId = 890;

/// Karşı taraftan yeni mektup gelip gelmediğini kontrol eder; geldiyse gizli
/// bir bildirim gösterir. Hem uygulama açılışında hem arka plan görevinde
/// çalışır (uygulama kapalıyken bile ~saatlik kontrol).
Future<void> checkIncomingContent() async {
  final prefs = await SharedPreferences.getInstance();
  // Arka plan görevi ile uygulama ayrı önbellek tutar; diskten tazele ki
  // aynı bildirim tekrar tekrar gösterilmesin.
  try {
    await prefs.reload();
  } catch (_) {}

  final cid = prefs.getString('couple_id');
  if (cid == null) return; // eşleşme yoksa kontrol edilecek bir şey yok

  final myUid = prefs.getString('my_uid');
  // Kendi kimliğimizi bilmiyorsak "eşinden geldi" diyemeyiz — yoksa kendi
  // eklediklerimiz de eşten gelmiş sayılıp yanlış bildirim çıkar.
  if (myUid == null || myUid.isEmpty) return;

  try {
    // Eşin eklediklerinin sayısı. Sayım BadgeService'te tek yerde yapılır:
    // belgeler indirilmez, sunucuya yalnızca adet sorulur.
    //
    // Burada eskiden her koleksiyon `.get()` ile TAMAMEN indiriliyordu.
    // Resim ve sesler Firestore'da base64 durduğu için bu, her açılışta ve
    // her saatlik arka plan görevinde onlarca MB indirip belleğe açmak
    // demekti; çöp toplayıcı sürekli çalışıp arayüzü kilitliyordu.
    final counts = await BadgeService.partnerCounts();
    if (counts.isEmpty) return; // eş yok / eşleşme yok / internet yok

    const AndroidNotificationDetails incomingDetails =
        AndroidNotificationDetails(
          'updates',
          'Güncellemeler',
          channelDescription: 'Uygulama güncelleme bildirimi',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          autoCancel: true,
        );

    // Bildirim çubuğuna yazma izni. Kapalıysa sayaçlar yine güncellenir
    // (gizli bölümdeki kırmızı rozet ayrı sayaç kullanır) ama telefonda
    // hiçbir bildirim görünmez.

    // HER TÜR AYRI: kendi sayacı, kendi bildirimi, kendi yazısı.
    for (final kind in kAllContentNotifs) {
      final int? partnerCount = counts[kind.collection];
      if (partnerCount == null) continue;

      final int? seen = prefs.getInt(kind.seenKey);
      if (seen == null) {
        // İlk kez: mevcut sayıyı temel al, bildirim gösterme.
        await prefs.setInt(kind.seenKey, partnerCount);
        continue;
      }
      // Uygulama aciksa yeni icerik ekranda gorulur: bildirim/titresim yok.
      final allowed = kind.id == kNotifChats.id || await appVisibleNow()
          ? false
          : await contentNotificationEnabled(kind);
      if (allowed && partnerCount > seen) {
        if (await morseVibrationEnabled()) {
          await playMorseVibration();
        } else {
          await flutterLocalNotificationsPlugin.show(
            kind.id,
            'Güncelleme',
            await notifText(kind),
            const NotificationDetails(android: incomingDetails),
          );
        }
      }
      await prefs.setInt(kind.seenKey, partnerCount);
    }
  } catch (_) {
    // İnternet yok / hata — sessizce geç.
  }
}

/// Arka planda yeni sürüm var mı kontrol eder; varsa (ve o sürüm için daha önce
/// bildirilmediyse) masum bir güncelleme bildirimi gösterir. Uygulama kapalıyken
/// bile çalışır — kullanıcının güncellemeyi görmek için uygulamayı açması gerekmez.
Future<void> checkUpdateAndNotify() async {
  try {
    // Bildirim çubuğu kapalıysa buradan da hiçbir şey gönderilmez.
    if (!await contentNotificationEnabled(kNotifUpdates)) return;
    final info = await UpdateService.checkForUpdate();
    if (info == null) return; // güncel — bildirilecek bir şey yok

    final prefs = await SharedPreferences.getInstance();
    final int notified = prefs.getInt('notified_update_code') ?? 0;
    if (info.code <= notified) {
      return; // bu sürüm için zaten bildirildi (spam yok)
    }

    const AndroidNotificationDetails details = AndroidNotificationDetails(
      'updates',
      'Güncellemeler',
      channelDescription: 'Uygulama güncelleme bildirimi',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      autoCancel: true,
    );
    if (await morseVibrationEnabled()) {
      await playMorseVibration();
    } else {
      await flutterLocalNotificationsPlugin.show(
        kUpdateNotifId,
        'Güncelleme',
        'Yeni bir güncelleme mevcut. Uygulamayı güncelleyin.',
        const NotificationDetails(android: details),
      );
    }
    await prefs.setInt('notified_update_code', info.code);
  } catch (_) {
    // İnternet yok / hata — sessizce geç.
  }
}

/// Notların/özel günlerin başına konabilecek simgeler.
const List<String> kNotEmojileri = [
  '🖤',
  '💜',
  '❤️',
  '💍',
  '🌹',
  '🎂',
  '🎁',
  '✈️',
  '🎵',
  '⭐',
  '📌',
  '🔒',
];

/// Bildirim eklentisini başlatır (hem ön planda hem arka plan izolatında çağrılır).
Future<void> initializeLocalNotifications() async {
  const AndroidInitializationSettings androidInit =
      AndroidInitializationSettings('@drawable/ic_stat_neural');
  const InitializationSettings settings = InitializationSettings(
    android: androidInit,
  );
  await flutterLocalNotificationsPlugin.initialize(settings);
  await migrateNotificationPreferences();
}

/// Ayarları SharedPreferences'ten okuyup güncel gün sayısıyla kalıcı bildirimi
/// gösterir. Kapalıysa bildirimi kaldırır. Ön plan ve arka plan tarafından
/// ortak kullanılır ki metin tek bir yerde üretilsin.
Future<void> showCounterNotification() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final bool active = prefs.getBool('notif_active') ?? false;
  final bool disguised = prefs.getBool('notif_disguised') ?? false;

  if (!active) {
    await flutterLocalNotificationsPlugin.cancel(kNotifId);
    return;
  }

  // WorkManager background isolates may not have FirebaseAuth initialized;
  // the application stores the active UID in preferences at sign-in.
  final uid = prefs.getString('my_uid');
  final start = uid == null
      ? null
      : DateTime.tryParse(prefs.getString('counter_start_$uid') ?? '');
  if (start == null) {
    await flutterLocalNotificationsPlugin.cancel(kNotifId);
    return;
  }
  final now = DateTime.now();
  final int gun = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
  final String tmpl = (prefs.getString('notif_template') ?? '').trim();
  final String realBody = (tmpl.isEmpty ? kDefaultNotifTemplate : tmpl)
      .replaceAll('{gun}', '$gun');
  final String dTmpl = (prefs.getString('notif_template_disguised') ?? '')
      .trim();
  final String disguisedBody =
      (dTmpl.isEmpty ? kDefaultDisguisedTemplate : dTmpl).replaceAll(
        '{gun}',
        '$gun',
      );
  final String title = disguised ? "Sistem Güncellemesi" : "Sayaç";
  final String body = disguised ? disguisedBody : realBody;

  const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
    'system_status',
    'Sistem Durumu',
    channelDescription: 'Sistem bildirimi',
    importance: Importance.low,
    priority: Priority.low,
    ongoing: true,
    autoCancel: false,
    showWhen: false,
  );
  const NotificationDetails details = NotificationDetails(
    android: androidDetails,
  );

  await flutterLocalNotificationsPlugin.show(kNotifId, title, body, details);
}

/// Arka plan izolatının giriş noktası. WorkManager periyodik olarak burayı
/// çağırır; uygulama kapalı olsa bile bildirimi güncel tutar.
@pragma('vm:entry-point')
void runBackgroundDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    await initializeLocalNotifications();
    if (task == kCounterDayTaskName) {
      // Gun donumu: yalnizca sayac yenilenir, internete cikilmaz.
      await showCounterNotification();
      final now = DateTime.now();
      await (await SharedPreferences.getInstance()).setString(
        'counter_notification_day',
        '${now.year}-${now.month}-${now.day}',
      );
      try {
        await _scheduleCounterDayChange();
      } catch (_) {}
      return true;
    }
    await _refreshCounterIfDayChanged();
    // Uygulama kapalıyken bile yeni mektup + güncelleme kontrolü.
    try {
      await CoupleService.ensureReady();
      await ChatService.flushPushDeliveryQueue();
      await LocationShares.cleanupExpired();
      await ChatMedia.cleanupExpired().catchError((Object _) {});
      await checkIncomingContent();
      await checkUpdateAndNotify();
    } catch (_) {}
    return true;
  });
}

Future<void> _offerRollback() async {
  final info = await UpdateService.checkForUpdate();
  if (info == null || !info.rollback) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final context = appNavigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => UpdateDialog(info: info),
    );
  });
}

/// Hesap kapatıldıysa yalnızca bunu söyler; sebep istemciye hiç gelmez.
Future<void> _showAccountClosed() async {
  try {
    await FirebaseAuth.instance.currentUser?.reload();
    return;
  } on FirebaseAuthException catch (e) {
    if (e.code != 'user-disabled') return;
  } catch (_) {
    return;
  }
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final context = appNavigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hesabın kapatıldı'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tamam'),
          ),
        ],
      ),
    );
  });
}

/// Firebase, izinler ve arka plan görevi — UI açıldıktan sonra, bloklamadan.
Future<void> initializeBackground(void Function() dispatcher) async {
  try {
    // Oturumu tek bir yerden aç: CoupleService de aynı future'ı bekler.
    // İki ayrı signInAnonymously() çağrısı yarışırsa iki farklı anonim
    // hesap açılır ve çift "üçüncü bir üye" kazanır.
    await CoupleService.ensureReady();
    unawaited(LocationShares.cleanupExpired().catchError((Object _) {}));
    unawaited(ChatMedia.cleanupExpired().catchError((Object _) {}));
    unawaited(_checkStorageWarning());
    final u = CoupleService.uid;
    if (u != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('my_uid', u);
    }
    await checkIncomingContent();
    unawaited(_offerRollback());
  } catch (_) {}
  unawaited(_showAccountClosed());

  try {
    await Workmanager().initialize(dispatcher);
    await Workmanager().registerPeriodicTask(
      'counter-update',
      kNotifTaskName,
      frequency: const Duration(hours: 1),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
    await _scheduleCounterDayChange();
  } catch (_) {}

  // FCM: yeni sürüm yayınlanınca anlık "güncelleme var" push'u için. Herkes
  // "updates" konusuna abone olur; yayınlarken o konuya tek push gönderilir.
  await _initFcm();
}

Future<void> _checkStorageWarning() async {
  try {
    if (!await adminProbe()) return;
    final report = await StorageMonitor.check();
    if (report?['warning'] != true ||
        report?['stale'] == true ||
        !await contentNotificationEnabled(kNotifStorage)) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final day = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    if (prefs.getString('storage_warning_day') == day) return;
    await flutterLocalNotificationsPlugin.show(
      902,
      'Depolama uyarısı',
      'Uygulamanın ücretsiz depolama alanı dolmaya yaklaşıyor.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'storage_capacity',
          'Depolama uyarıları',
          importance: Importance.defaultImportance,
        ),
      ),
    );
    await prefs.setString('storage_warning_day', day);
  } catch (_) {}
}

@pragma('vm:entry-point')
Future<void> handleFirebaseBackgroundMessage(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  await ensureOracleBridge();
  await initializeLocalNotifications();
  if (message.data['type'] != 'chat') return;
  final recipient = message.data['recipientUid'];
  final chatId = message.data['chatId'];
  final messageId = message.data['messageId'];
  if (recipient is! String || chatId is! String || messageId is! String) return;
  final receivedAt = await _pushReceiptTime(message);
  final user = await FirebaseAuth.instance.authStateChanges().first.timeout(
    const Duration(seconds: 5),
    onTimeout: () => FirebaseAuth.instance.currentUser,
  );
  if (user?.uid != recipient) return;
  await ChatService.recordPushDelivery(
    recipientUid: recipient,
    chatId: chatId,
    messageId: messageId,
    receivedAt: receivedAt,
  );
  await _clearPushReceiptTime(message);
  // AppMessagingService displays chat notices for both foreground and
  // background delivery; this isolate only records delivery to avoid doubles.
}

Future<DateTime> _pushReceiptTime(RemoteMessage message) async {
  final eventId = message.data['eventId'];
  if (eventId is String && eventId.isNotEmpty) {
    try {
      final prefs = await SharedPreferences.getInstance();
      final normalized = eventId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final safeId = normalized.length > 128
          ? normalized.substring(0, 128)
          : normalized;
      final key = 'chat_push_received_$safeId';
      final millis = prefs.getInt(key);
      if (millis != null) {
        return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
      }
    } catch (error, stack) {
      debugPrint('Could not read native push receipt time: $error\n$stack');
    }
  }
  return DateTime.now().toUtc();
}

Future<void> _clearPushReceiptTime(RemoteMessage message) async {
  final eventId = message.data['eventId'];
  if (eventId is! String || eventId.isEmpty) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    final normalized = eventId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final safeId = normalized.length > 128
        ? normalized.substring(0, 128)
        : normalized;
    await prefs.remove('chat_push_received_$safeId');
  } catch (error, stack) {
    debugPrint('Could not clear native push receipt time: $error\n$stack');
  }
}

/// Firebase Cloud Messaging kurulumu — anlık güncelleme bildirimleri için.
Future<void> _initFcm() async {
  try {
    final messaging = FirebaseMessaging.instance;
    unawaited(ChatService.flushPushDeliveryQueue());
    unawaited(WakeupService.restoreRegistration());
    ChatNotificationService.watchSession();
    try {
      await ChatNotificationService.ensureRegistered();
    } catch (error) {
      debugPrint('Chat notification registration failed: $error');
    }
    if (await contentNotificationEnabled(kNotifUpdates)) {
      await messaging.subscribeToTopic('updates');
    } else {
      await messaging.unsubscribeFromTopic('updates');
    }
    // Uygulama ön plandayken push gelirse Android otomatik göstermez → elle göster.
    FirebaseMessaging.onMessage.listen((RemoteMessage m) async {
      if (m.data['type'] == 'chat') {
        final recipient = m.data['recipientUid'];
        final chatId = m.data['chatId'];
        final messageId = m.data['messageId'];
        if (recipient is String &&
            chatId is String &&
            messageId is String &&
            recipient == CoupleService.uid) {
          await ChatService.recordPushDelivery(
            recipientUid: recipient,
            chatId: chatId,
            messageId: messageId,
            receivedAt: await _pushReceiptTime(m),
          );
          await _clearPushReceiptTime(m);
        }
        if (m.data['recipientUid'] == CoupleService.uid) {
          ActiveConversation.noteIncomingMessage();
        }
        // The native FCM service owns chat notification display, preventing a
        // second local notification for the same data push.
        return;
      }
      final n = m.notification;
      if (n == null) return;
      // Kullanıcı bildirim çubuğunu kapattıysa push de gösterilmez.
      if (!await contentNotificationEnabled(kNotifUpdates)) return;
      const AndroidNotificationDetails details = AndroidNotificationDetails(
        'updates',
        'Güncellemeler',
        channelDescription: 'Uygulama güncelleme bildirimi',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        autoCancel: true,
      );
      if (await morseVibrationEnabled()) {
        await playMorseVibration();
      } else {
        flutterLocalNotificationsPlugin.show(
          kUpdateNotifId,
          n.title ?? 'Güncelleme',
          n.body ?? 'Yeni bir güncelleme mevcut.',
          const NotificationDetails(android: details),
        );
      }
    });
  } catch (error, stack) {
    // Bildirim kurulumu başarısız olsa da uygulama çalışmaya devam eder;
    // hata tanı için loglanır.
    debugPrint('FCM setup failed (app continues): $error\n$stack');
  }
}
