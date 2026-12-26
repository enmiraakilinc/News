// Bildirim anahtarlarını ve Morse titreşimini yönetir.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'notification_permission.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../../features/chat/chat_notification_service.dart';
import '../../features/study/course_expiry.dart';
import '../data/neural_endpoint.dart';

const kChatNotificationsKey = 'chat_notifications_enabled';
const kMorseVibrationKey = 'morse_vibration_notifications';
const _morseChannel = MethodChannel('app/morse');

Future<bool> morseVibrationEnabled() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  return prefs.getBool(kMorseVibrationKey) ?? false;
}

/// Bildirim gostermeden yalnizca kisa titresim verir (yerel kanal yoksa
/// Flutter titresimine duser; hicbir durumda bildirim gostermez).
Future<void> playMorseVibration() async {
  try {
    await _morseChannel.invokeMethod('play');
  } catch (_) {
    for (var i = 0; i < 6; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 70));
      await HapticFeedback.lightImpact();
    }
  }
}

/// Uygulama ekrani su an acik mi? Android tarafi (MainActivity onStart/onStop)
/// 'app_visible_since' ayarini yazar; arka plan izolati da okuyabilir.
/// Uygulama cokup kayit kalirsa 12 saat sonra yok sayilir, bildirimler susmaz.
Future<bool> appVisibleNow() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final since = prefs.getInt('app_visible_since');
    if (since == null) return false;
    final age = DateTime.now().millisecondsSinceEpoch - since;
    return age >= 0 && age < const Duration(hours: 12).inMilliseconds;
  } catch (_) {
    return false;
  }
}

Future<void> migrateNotificationPreferences() async {
  final p = await SharedPreferences.getInstance();
  await p.reload();
  if (neuralPostgresPrimary) {
    await applyPrivateContentDefaults(p);
  }
  final legacy = p.getBool(kPushBarKey) ?? false;
  final chats = p.getBool(kChatNotificationsKey) ?? legacy;
  for (final kind in [
    kNotifChats,
    ...kAllContentNotifs,
    kNotifNews,
    kNotifUpdates,
    kNotifStorage,
  ]) {
    final key = 'content_notification_${kind.collection}';
    if (!p.containsKey(key)) {
      await p.setBool(
        key,
        (kind == kNotifChats || kind == kNotifLetters) ? chats : legacy,
      );
    }
  }
  // Sesli ve goruntulu arama kendi anahtarlarini kullanir; eski ortak
  // 'call_notifications_enabled' secimi bir kez tasinir, sonra hic okunmaz.
  final legacyCalls = p.getBool('call_notifications_enabled') ?? true;
  for (final key in [
    'voice_call_notifications_enabled',
    'video_call_notifications_enabled',
  ]) {
    if (!p.containsKey(key)) await p.setBool(key, legacyCalls);
  }
}

/// One-time requested privacy default; explicit later choices remain intact.
/// Call/alarm OS notices are separate from ordinary content notifications.
Future<void> applyPrivateContentDefaults(SharedPreferences p) async {
  const marker = 'private_content_defaults_v2';
  if (p.getBool(marker) == true) return;
  for (final kind in [
    kNotifChats,
    ...kAllContentNotifs,
    kNotifNews,
    kNotifUpdates,
    kNotifStorage,
  ]) {
    await p.setBool('content_notification_${kind.collection}', false);
  }
  await p.setBool(kChatNotificationsKey, false);
  await p.setBool(kPushBarKey, false);
  await p.setBool('notif_active', false);
  await p.setBool(marker, true);
}

Future<bool> chatNotificationsEnabled() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  // Mesaj bildirimi yalnizca kendi anahtarini okur (tasima yukarida yapilir).
  return prefs.getBool('content_notification_chats') ?? false;
}

/// Bildirimi kapali tutulan turler. Kod silinmedi: ileride gerekirse bu
/// listeden cikarilinca ayar dugmesi ve bildirim yeniden calisir. Uygulama
/// icindeki kirmizi "+N" isaretleri bundan etkilenmez.
const Set<String> kSuspendedContentNotifs = {'wishes', 'hiddenimages', 'notes'};

bool contentNotificationSuspended(ContentNotif kind) =>
    kSuspendedContentNotifs.contains(kind.collection);

Future<bool> contentNotificationEnabled(ContentNotif kind) async {
  if (contentNotificationSuspended(kind)) return false;
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  return prefs.getBool('content_notification_${kind.collection}') ??
      ((kind == kNotifLetters || kind == kNotifChats)
          ? await chatNotificationsEnabled()
          : await pushBarEnabled());
}

const kNotifNews = ContentNotif(
  collection: 'news',
  id: 903,
  seenKey: 'seen_news',
  templateKey: 'tmpl_news',
  label: 'Haberler',
  defaultText: 'Yeni haberler eklendi.',
);

/// "Aklımdasın" kalbi. Sayacı yoktur, bu yüzden kAllContentNotifs'te değildir.
const kNotifHeart = ContentNotif(
  collection: 'heart',
  id: 904,
  seenKey: 'seen_heart',
  templateKey: 'tmpl_heart',
  label: 'Aklımdasın',
  defaultText: 'Aklımdasın ❤️',
);

/// Gizli modda düzenleme penceresi de masum yazıyı önerir.
Future<ContentNotif> heartNotif() async {
  final prefs = await SharedPreferences.getInstance();
  if (!(prefs.getBool('notif_disguised') ?? false)) return kNotifHeart;
  return ContentNotif(
    collection: kNotifHeart.collection,
    id: kNotifHeart.id,
    seenKey: kNotifHeart.seenKey,
    templateKey: kNotifHeart.templateKey,
    label: kNotifHeart.label,
    defaultText: kNotifUpdates.defaultText,
  );
}

/// Canlı konum sürerken duran bildirimin yazısı. İkinci kayıt yalnızca eski
/// sürümde yazılmış gizleme metni için okunur.
const kNotifLiveLocation = ContentNotif(
  collection: 'live_location',
  id: 1850,
  seenKey: 'seen_live_location',
  templateKey: 'tmpl_live_location',
  label: 'Konum paylaşımı',
  defaultText: 'Haberler güncel tutuluyor.',
);
const kNotifLiveLocationDisguised = ContentNotif(
  collection: 'live_location',
  id: 1850,
  seenKey: 'seen_live_location',
  templateKey: 'tmpl_live_location_disguised',
  label: 'Konum paylaşımı',
  defaultText: 'Haberler güncel tutuluyor.',
);

class ContentNotificationSettings extends StatelessWidget {
  const ContentNotificationSettings({super.key, this.newsOnly = false});
  final bool newsOnly;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final kind
          in newsOnly
              ? [kNotifNews]
              : [
                  ...kAllContentNotifs.where(
                    (kind) => !contentNotificationSuspended(kind),
                  ),
                  kNotifUpdates,
                  kNotifStorage,
                  kNotifHeart,
                ])
        FeatureNotificationSwitch(kind: kind),
      if (!newsOnly) const CourseExpirySwitch(),
      if (!newsOnly)
        ListTile(
          leading: const Icon(Icons.edit_notifications_outlined),
          title: const Text('Bildirim yazısı'),
          subtitle: const Text('Aklımdasın'),
          onTap: () async {
            final kind = await heartNotif();
            if (!context.mounted) return;
            await editNotifText(
              context,
              kind,
              hint: 'Karşı taraf kalp yolladığında telefonda çıkacak yazı.',
            );
          },
        ),
      if (!newsOnly)
        ListTile(
          leading: const Icon(Icons.edit_notifications_outlined),
          title: const Text('Bildirim yazısı'),
          subtitle: const Text('Canlı konum paylaşımı'),
          onTap: () => editLiveLocationText(context),
        ),
    ],
  );
}

/// Canlı konum bildiriminde kullanılacak yazı. Eski sürümde ayrı bir gizleme
/// yazısı yazmış olan, yeni ayarı kaydedene kadar gizli modda onu görmeye
/// devam eder; kaydedince iki anahtar aynı yazıyı taşır.
Future<ContentNotif> liveLocationNotif() async {
  final prefs = await SharedPreferences.getInstance();
  final old =
      prefs.getString(kNotifLiveLocationDisguised.templateKey)?.trim() ?? '';
  return (prefs.getBool('notif_disguised') ?? false) && old.isNotEmpty
      ? kNotifLiveLocationDisguised
      : kNotifLiveLocation;
}

Future<void> editLiveLocationText(BuildContext context) async {
  final kind = await liveLocationNotif();
  if (!context.mounted) return;
  final saved = await editNotifText(
    context,
    kind,
    hint: 'Canlı konum paylaşırken bildirim çubuğunda duran yazı.',
  );
  if (!saved) return;
  final prefs = await SharedPreferences.getInstance();
  final text = prefs.getString(kind.templateKey)!;
  await prefs.setString(kNotifLiveLocation.templateKey, text);
  await prefs.setString(kNotifLiveLocationDisguised.templateKey, text);
}

/// Mesaj bildirimleri arama ve uyandirmadan ayri tutulur: kendi anahtari,
/// kendi Android kanali (chat_messages_v3) ve kendi yazisi vardir.
class MessageNotificationSettings extends StatelessWidget {
  const MessageNotificationSettings({super.key});
  @override
  Widget build(BuildContext context) => Column(
    children: [
      const FeatureNotificationSwitch(kind: kNotifChats),
      ListTile(
        leading: const Icon(Icons.edit_notifications_outlined),
        title: const Text('Mesaj bildirimi yazısı'),
        subtitle: const Text(
          'Bildirimde mesajın içeriği hiçbir zaman gösterilmez.',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => editNotifText(context, kNotifChats),
      ),
      const MorseNotificationSwitch(),
    ],
  );
}

class FeatureNotificationSwitch extends StatefulWidget {
  const FeatureNotificationSwitch({super.key, required this.kind});
  final ContentNotif kind;
  @override
  State<FeatureNotificationSwitch> createState() =>
      _FeatureNotificationSwitchState();
}

class _FeatureNotificationSwitchState extends State<FeatureNotificationSwitch> {
  bool? _enabled;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    contentNotificationEnabled(widget.kind).then((v) {
      if (mounted) setState(() => _enabled = v);
    });
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    title: Text(widget.kind.label),
    subtitle: const Text('Açıkken bildirim çubuğunda görünür.'),
    value: _enabled ?? false,
    onChanged: _enabled == null || _busy
        ? null
        : (value) async {
            setState(() => _busy = true);
            try {
              if (value) {
                if (!await ensureNotificationPermission(context)) return;
              }
              final prefs = await SharedPreferences.getInstance();
              if (widget.kind == kNotifChats) {
                await setChatNotifications(value);
              } else {
                await prefs.setBool(
                  'content_notification_${widget.kind.collection}',
                  value,
                );
              }
              if (mounted) setState(() => _enabled = value);
              // Kalp ve "sıra sende" push ile gelir: cihaz kaydı gerekir.
              if (widget.kind == kNotifHeart ||
                  widget.kind == kNotifQuestions) {
                ChatNotificationService.pushWanted()
                    .then(ChatNotificationService.sync)
                    .catchError((Object error) {
                      debugPrint('Chat notification device sync failed: $error');
                    });
              }
              // Platform cleanup must never undo a successfully saved choice.
              try {
                if (!value) {
                  await FlutterLocalNotificationsPlugin()
                      .cancel(widget.kind.id)
                      .timeout(const Duration(seconds: 3));
                }
                if (widget.kind == kNotifUpdates) {
                  if (value) {
                    await FirebaseMessaging.instance
                        .subscribeToTopic('updates')
                        .timeout(const Duration(seconds: 3));
                  } else {
                    await FirebaseMessaging.instance
                        .unsubscribeFromTopic('updates')
                        .timeout(const Duration(seconds: 3));
                  }
                }
              } catch (_) {
                /* The saved preference still gates delivery. */
              }
            } catch (_) {
              if (context.mounted && _enabled != value) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Bildirim tercihi telefona yazılamadı. Yeniden dene.',
                    ),
                  ),
                );
              }
            } finally {
              if (mounted) setState(() => _busy = false);
            }
          },
  );
}

Future<void> setChatNotifications(bool value) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  await prefs.setBool(kChatNotificationsKey, value);
  await prefs.setBool('content_notification_chats', value);
  if (!value) {
    await FlutterLocalNotificationsPlugin().cancel(kNotifChats.id);
  }
  // Sunucu kaydı arka planda yapılır; yavaşlığı ayarı geri çevirmez.
  ChatNotificationService.sync(
    await ChatNotificationService.pushWanted(),
  ).catchError((Object error) {
    debugPrint('Chat notification device sync failed: $error');
  });
}

class MorseNotificationSwitch extends StatefulWidget {
  const MorseNotificationSwitch({super.key});
  @override
  State<MorseNotificationSwitch> createState() =>
      _MorseNotificationSwitchState();
}

class _MorseNotificationSwitchState extends State<MorseNotificationSwitch> {
  bool? _enabled;
  @override
  void initState() {
    super.initState();
    morseVibrationEnabled().then((value) {
      if (mounted) setState(() => _enabled = value);
    });
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    title: const Text('Sadece titreşim'),
    subtitle: const Text(
      'Yeni mesaj ve içerikte bildirim göstermez, yalnızca kısa titreşim verir. '
      'Telefon sessizdeyse titremez.',
    ),
    value: _enabled ?? false,
    onChanged: _enabled == null
        ? null
        : (value) async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool(kMorseVibrationKey, value);
            if (mounted) setState(() => _enabled = value);
            // Titresim push ile gelir: cihaz kaydi buna gore acilir/kapanir.
            ChatNotificationService.sync(
              await ChatNotificationService.pushWanted(),
            ).catchError((Object error) {
              debugPrint('Chat notification device sync failed: $error');
            });
            if (value) await playMorseVibration();
          },
  );
}

class ChatNotificationsSwitch extends StatefulWidget {
  const ChatNotificationsSwitch({super.key});
  @override
  State<ChatNotificationsSwitch> createState() =>
      _ChatNotificationsSwitchState();
}

class _ChatNotificationsSwitchState extends State<ChatNotificationsSwitch> {
  bool? _enabled;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    chatNotificationsEnabled().then((v) {
      if (mounted) setState(() => _enabled = v);
    });
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    title: const Text('Sohbet bildirimleri'),
    subtitle: const Text(
      'Kapalıyken sohbet yenilikleri yalnızca uygulamada görünür. Uyandırma izinleri ayrıdır.',
    ),
    value: _enabled ?? false,
    onChanged: _enabled == null || _busy
        ? null
        : (value) async {
            setState(() => _busy = true);
            try {
              if (value) {
                final granted = await FlutterLocalNotificationsPlugin()
                    .resolvePlatformSpecificImplementation<
                      AndroidFlutterLocalNotificationsPlugin
                    >()
                    ?.requestNotificationsPermission();
                if (granted == false) return;
              }
              if (mounted) setState(() => _enabled = value);
              await setChatNotifications(value);
            } catch (_) {
              if (mounted) setState(() => _enabled = !value);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Bildirim ayarı kaydedilemedi. Yeniden dene.',
                    ),
                  ),
                );
              }
            } finally {
              if (mounted) setState(() => _busy = false);
            }
          },
  );
}

/// Gizli bölümdeki her içerik türünün KENDİ bildirimi vardır: kendi sayacı,
/// kendi bildirim kimliği ve kendi (kullanıcı tarafından değiştirilebilen)
/// yazısı. Varsayılan yazı özelliğin adıdır (ör. "Sesli Notlar"); gizlilik
/// isteyen kullanıcı her birini kendi sayfasından masum bir metinle değiştirebilir.
class ContentNotif {
  /// Firestore alt koleksiyonu ('questions' özel: answers haritası).
  final String collection;

  /// Bildirim kimliği (her tür ayrı ki üst üste binmesin).
  final int id;

  /// "Şu ana kadar görülen" sayacının anahtarı.
  final String seenKey;

  /// Kullanıcının yazdığı metnin anahtarı.
  final String templateKey;

  /// Ayar ekranında görünen ad.
  final String label;

  /// Kullanıcı bir şey yazmadıysa kullanılacak masum metin.
  final String defaultText;

  const ContentNotif({
    required this.collection,
    required this.id,
    required this.seenKey,
    required this.templateKey,
    required this.label,
    required this.defaultText,
  });
}

const ContentNotif kNotifLetters = ContentNotif(
  collection: 'letters',
  id: 891,
  seenKey: 'seen_letters',
  // Eski sürümdeki anahtar — kullanıcının yazdığı metin korunsun.
  templateKey: 'notif_template_incoming',
  label: 'Mektuplar',
  defaultText: 'Mektuplar',
);

/// Legacy preference kept so upgrades can read old settings; no screen uses it.
const ContentNotif kNotifTimeline = ContentNotif(
  collection: 'timeline',
  id: 893,
  seenKey: 'seen_timeline',
  templateKey: 'tmpl_timeline',
  label: 'Anılar',
  defaultText: 'Anılar',
);

const ContentNotif kNotifWishes = ContentNotif(
  collection: 'wishes',
  id: 894,
  seenKey: 'seen_wishes',
  templateKey: 'tmpl_wishes',
  label: 'Ortak Dilekler',
  defaultText: 'Ortak Dilekler',
);

const ContentNotif kNotifHidden = ContentNotif(
  collection: 'hiddenimages',
  id: 895,
  seenKey: 'seen_hiddenimages',
  templateKey: 'tmpl_hiddenimages',
  label: 'Gizli Resimler',
  defaultText: 'Gizli Resimler',
);

const ContentNotif kNotifNotes = ContentNotif(
  collection: 'notes',
  id: 896,
  seenKey: 'seen_notes',
  templateKey: 'tmpl_notes',
  label: 'Özel Günler & Notlar',
  defaultText: 'Özel Günler & Notlar',
);

const ContentNotif kNotifQuestions = ContentNotif(
  collection: 'questions',
  id: 897,
  seenKey: 'seen_questions',
  templateKey: 'tmpl_questions',
  label: 'Günün Sorusu',
  defaultText: 'Günün Sorusu',
);

const ContentNotif kNotifChats = ContentNotif(
  collection: 'chats',
  id: 898,
  seenKey: 'seen_chat_messages',
  templateKey: 'tmpl_chat_messages',
  label: 'Sohbetler',
  defaultText: 'Yeni bir güncelleme mevcut.',
);

/// Kontrol edilen tüm türler.
const List<ContentNotif> kAllContentNotifs = [
  kNotifLetters,
  kNotifWishes,
  kNotifHidden,
  kNotifNotes,
  kNotifQuestions,
];

/// Telefonun bildirim çubuğuna bildirim gönderilsin mi.
/// VARSAYILAN: KAPALI. Yeni içerik uygulamanın içinde kırmızı "+N" rozetiyle
/// gösterilir; telefonda hiçbir iz bırakmaz. İsteyen bu anahtarı açabilir.
const String kPushBarKey = 'push_bar_enabled';

Future<bool> pushBarEnabled() async {
  final prefs = await SharedPreferences.getInstance();
  // Arka plan görevi ayrı önbellek tutar; diskten tazele.
  try {
    await prefs.reload();
  } catch (_) {}
  return prefs.getBool(kPushBarKey) ?? false;
}

/// Bu tür için gösterilecek metni döndürür (kullanıcı yazdıysa onu).
Future<String> notifText(ContentNotif n) async {
  final prefs = await SharedPreferences.getInstance();
  final t = (prefs.getString(n.templateKey) ?? '').trim();
  return t.isEmpty ? n.defaultText : t;
}

/// Bu türün bildirim yazısını düzenleme penceresi. Her özellik kendi
/// sayfasından çağırır.
/// Kullanıcı "Kaydet"e bastıysa true döner.
Future<bool> editNotifText(
  BuildContext context,
  ContentNotif n, {
  String? hint,
}) async {
  final prefs = await SharedPreferences.getInstance();
  final mevcut = (prefs.getString(n.templateKey) ?? '').trim();
  final c = TextEditingController(
    text: mevcut.isEmpty ? n.defaultText : mevcut,
  );
  if (!context.mounted) return false;

  final kaydet = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text("${n.label} bildirimi"),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hint ??
                "Bu bölüme yeni bir şey eklenince telefonda çıkacak yazı. "
                    "Gizli kalsın istersen masum bir metin yazabilirsin.",
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: c,
            autofocus: true,
            maxLines: 2,
            minLines: 1,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              hintText: n.defaultText,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text("İptal"),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text("Kaydet"),
        ),
      ],
    ),
  );

  if (kaydet == true) {
    final yeni = c.text.trim();
    await prefs.setString(n.templateKey, yeni.isEmpty ? n.defaultText : yeni);
  }
  return kaydet == true;
}

const kNotifUpdates = ContentNotif(
  collection: 'app_updates',
  id: 890,
  seenKey: 'seen_app_updates',
  templateKey: 'tmpl_app_updates',
  label: 'Uygulama güncellemeleri',
  defaultText: 'Yeni bir güncelleme mevcut.',
);
const kNotifStorage = ContentNotif(
  collection: 'storage',
  id: 902,
  seenKey: 'seen_storage',
  templateKey: 'tmpl_storage',
  label: 'Depolama uyarıları',
  defaultText: 'Depolama dolmaya yaklaşıyor.',
);
